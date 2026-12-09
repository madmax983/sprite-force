/**
 * @description Sends a job to a worker sprite (see SpritesWorker). The worker service is already on the sprite,
 * so a job needs no new sprite and no new service.
 *
 * Poll mode (`start`):
 * Step 1 (submit): check that the worker runs, upload the inputs to `jobs/<jobId>`, write the job file to
 * `inbox/.<jobId>.json.tmp`, and rename it to `inbox/<jobId>.json`. The rename makes the job visible to the
 * worker in one step.
 * Step 2 to n (poll): read `done/<jobId>.json`. If it does not exist, wait `pollMinutes` and check again, up to
 * `maxPolls` times. When it exists, read the output, delete the job files, and call the handler.
 *
 * Event mode (`startWithEvents`): the job saves a `Sprites_Job__c` record and sends the job file with
 * `"notify": "event"`. It does not poll. The worker publishes `Sprites_Job_Event__e` when the job ends. Then
 * SpritesJobEvents and SpritesWorkerResultJob read the result and call the handler. `pollMinutes * maxPolls` is
 * the time limit of the job.
 *
 * Spec rules: `command[0]` is the task name. The other items are the task arguments. Call
 * `withSprite(workerSprite)`. The job sets the work root to `SpritesWorker.JOBS_ROOT`.
 */
public with sharing class SpritesWorkerJob implements Queueable, Database.AllowsCallouts {
    // Time that the submit step can wait in the Apex queue. The record deadline before the submit includes it.
    private static final Integer SUBMIT_WAIT_SECONDS = 3600;

    /** @description Jobs that the chain step would enqueue. Tests set it, because tests cannot chain jobs. */
    @TestVisible
    private static List<SpritesWorkerJob> chainedForTest;

    @TestVisible
    private final SpritesOffloadSpec spec;
    @TestVisible
    private final Integer pollCount;
    // The Sprites_Job__c record in event mode. Null in poll mode.
    private final Id trackingId;

    /**
     * @description Makes the submit step. Sets the work root of the spec to `SpritesWorker.JOBS_ROOT`.
     * @param spec The job settings.
     * @throws SpritesException If the settings are not valid.
     */
    public SpritesWorkerJob(SpritesOffloadSpec spec) {
        this(spec, 0, null);
        SpritesValidator.requireValue(spec, 'spec');
        if (spec.deleteSprite) {
            throw new SpritesException('Sprites: a worker job needs the worker sprite. Call withSprite(name).');
        }
        spec.validate();
        SpritesWorker.checkTaskName(spec.command[0]);
    }

    @TestVisible
    private SpritesWorkerJob(SpritesOffloadSpec spec, Integer pollCount) {
        this(spec, pollCount, null);
    }

    @TestVisible
    private SpritesWorkerJob(SpritesOffloadSpec spec, Integer pollCount, Id trackingId) {
        this.spec = spec;
        this.pollCount = pollCount;
        this.trackingId = trackingId;
        if (spec != null) {
            spec.withWorkRoot(SpritesWorker.JOBS_ROOT);
        }
    }

    /**
     * @description Puts the submit step in the Apex job queue.
     * @param spec The job settings.
     * @return The ID of the first Queueable job.
     */
    public static Id start(SpritesOffloadSpec spec) {
        return System.enqueueJob(new SpritesWorkerJob(spec));
    }

    /**
     * @description Starts a job that reports its end with a Platform Event. Saves a `Sprites_Job__c` record with
     * the status Queued, then puts the submit step in the Apex job queue. The user needs the permission set
     * Sprites_Job_User.
     * @param spec The job settings.
     * @return The ID of the `Sprites_Job__c` record.
     * @throws SpritesException If the settings are not valid, or a job with the same job ID has not ended.
     */
    public static Id startWithEvents(SpritesOffloadSpec spec) {
        new SpritesWorkerJob(spec);
        Datetime deadline = Datetime.now().addSeconds(SpritesWorkerProtocol.timeoutSeconds(spec) + SUBMIT_WAIT_SECONDS);
        // Save the record before the enqueue. Then an event always finds it.
        Id recordId = SpritesJobRecords.saveQueued(spec, deadline);
        System.enqueueJob(new SpritesWorkerJob(spec, 0, recordId));
        return recordId;
    }

    /**
     * @description Runs one step. Enqueues the next poll step if the worker has no result yet.
     * @param context The Queueable context. Null in a direct call. Then the job attaches no finalizer.
     */
    public void execute(QueueableContext context) {
        if (context != null) {
            System.attachFinalizer(new SpritesOffloadFinalizer(spec, null, trackingId));
        }
        SpritesWorkerJob next = runStep();
        if (next == null) {
            return;
        }
        if (chainedForTest != null) {
            chainedForTest.add(next);
            return;
        }
        AsyncOptions options = new AsyncOptions();
        options.MinimumQueueableDelayInMinutes = spec.pollMinutes;
        System.enqueueJob(next, options);
    }

    @TestVisible
    private SpritesWorkerJob runStep() {
        if (trackingId != null) {
            submitForEvent();
            return null;
        }
        SpritesClient client = new SpritesClient();
        Blob output = null;
        String failure = null;
        Map<String, Object> result = null;
        try {
            if (pollCount == 0) {
                submit(client);
                return nextPoll();
            }
            result = SpritesWorkerProtocol.readResult(client, spec);
            if (result == null) {
                if (pollCount < spec.maxPolls) {
                    return nextPoll();
                }
                failure = 'The worker did not finish the job after ' + pollCount + ' polls.';
            } else if (SpritesWorkerProtocol.SUCCEEDED.equals(result.get('status'))) {
                output = SpritesOffloadSteps.readFile(client, spec, spec.outputFile);
            } else {
                failure = SpritesWorkerProtocol.describeFailure(result);
            }
        } catch (SpritesException e) {
            if (pollCount > 0 && pollCount < spec.maxPolls && SpritesOffloadSteps.isTemporary(e)) {
                return nextPoll();
            }
            failure = e.getMessage();
        }
        // No result: the job can still wait in the inbox. Take it back, so the worker does not run it.
        String cleanupWarning = result == null
            ? SpritesWorkerProtocol.withdraw(client, spec)
            : SpritesWorkerProtocol.cleanUp(client, spec);
        SpritesOffloadSteps.finish(spec, output, failure, cleanupWarning);
        return null;
    }

    private void submit(SpritesClient client) {
        SpritesWorkerProtocol.checkRunning(client, spec);
        SpritesWorkerProtocol.uploadInputs(client, spec);
        SpritesWorkerProtocol.sendJobFile(client, spec, SpritesWorkerProtocol.newJobFile(spec));
    }

    // Event mode. All callouts come first, then the DML of the record and of the handler.
    private void submitForEvent() {
        if (!SpritesJobRecords.isQueued(trackingId)) {
            // The sweeper or a finalizer ended the job while this step waited in the queue.
            return;
        }
        SpritesClient client = new SpritesClient();
        Map<String, Object> job;
        try {
            SpritesWorkerProtocol.checkRunning(client, spec);
            SpritesWorkerProtocol.checkEventSettings(client, spec);
            SpritesWorkerProtocol.uploadInputs(client, spec);
            job = SpritesWorkerProtocol.newJobFile(spec);
            job.put('notify', SpritesWorkerProtocol.NOTIFY_EVENT);
            SpritesWorkerProtocol.sendJobFile(client, spec, job);
        } catch (SpritesException e) {
            String warning = SpritesWorkerProtocol.withdraw(client, spec);
            String message = warning == null ? e.getMessage() : e.getMessage() + '\n' + warning;
            // Call the handler only if this step ended the job. A sweeper can end it first.
            if (SpritesJobRecords.markFailed(trackingId, message, SpritesJobRecords.WAITING_STATUSES)) {
                SpritesOffloadSteps.finish(spec, null, e.getMessage(), warning);
            }
            return;
        }
        SpritesJobRecords.markSubmitted(trackingId, Datetime.newInstance((Long) job.get('deadline') * 1000));
    }

    private SpritesWorkerJob nextPoll() {
        return new SpritesWorkerJob(spec, pollCount + 1);
    }
}
