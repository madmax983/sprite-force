/**
 * @description Reads the result of one event mode worker job (status Completing) and calls its handler.
 *
 * - Result succeeded: read the output, delete the job files, call `onComplete`. Status Succeeded.
 * - Other result: delete the job files, call `onFailure`. Status Failed.
 * - No result before the deadline: status Submitted. The next event or the sweeper starts a new step.
 * - No result after the deadline: take the job back from the inbox, call `onFailure`. Status Failed.
 * - Temporary error before the deadline: try again after 1 minute, up to 30 times. Then the sweeper takes the job
 *   again.
 *
 * Each step owns its job with a random claim key. A step stops if the key in the record changed (the sweeper gave
 * the job to a new step). After the callouts, the step locks the record and checks the key again. Then two steps
 * cannot both call the handler.
 *
 * The step makes all its callouts first. Then it calls the handler, then it saves the status. So the handler can
 * make callouts before its own DML. If the handler throws, all DML is rolled back, and SpritesWorkerResultFinalizer
 * marks the job Failed and calls `onFailure`, as in poll mode.
 *
 * Sharing: without sharing, as SpritesJobRecords. It runs as the user of the event trigger or of the sweeper.
 */
public without sharing class SpritesWorkerResultJob implements Queueable, Database.AllowsCallouts {
    /** @description Maximum steps that `startFor` enqueues in one transaction. */
    public static final Integer MAX_STEPS = 20;
    /** @description Maximum retries after temporary errors. */
    public static final Integer MAX_RETRIES = 30;
    private static final Integer RETRY_DELAY_MINUTES = 1;

    /** @description Steps that the chain would enqueue. Tests set it, because tests cannot chain jobs. */
    @TestVisible
    private static List<SpritesWorkerResultJob> chainedForTest;

    @TestVisible
    private final Id recordId;
    private final String claimKey;
    @TestVisible
    private final Integer retries;

    /**
     * @description Makes a step.
     * @param recordId The `Sprites_Job__c` record.
     * @param claimKey The claim key in the record.
     */
    public SpritesWorkerResultJob(Id recordId, String claimKey) {
        this(recordId, claimKey, 0);
    }

    @TestVisible
    private SpritesWorkerResultJob(Id recordId, String claimKey, Integer retries) {
        this.recordId = recordId;
        this.claimKey = claimKey;
        this.retries = retries;
    }

    /**
     * @description Claims at most `MAX_STEPS` jobs: sets Completing, a claim time and a new claim key. Then
     * enqueues one step for each job. The other jobs do not change. Call it with records that you locked with FOR
     * UPDATE.
     * @param records The records.
     * @return The number of claimed jobs.
     */
    public static Integer startFor(List<Sprites_Job__c> records) {
        Datetime now = Datetime.now();
        List<Sprites_Job__c> claimed = new List<Sprites_Job__c>();
        for (Sprites_Job__c record : records) {
            if (claimed.size() == MAX_STEPS) {
                break;
            }
            record.Status__c = SpritesJobRecords.COMPLETING;
            record.Claimed_At__c = now;
            record.Claim_Key__c = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
            claimed.add(record);
        }
        SpritesJobRecords.save(claimed);
        for (Sprites_Job__c record : claimed) {
            System.enqueueJob(new SpritesWorkerResultJob(record.Id, record.Claim_Key__c)); // NOPMD - at most 20 of 50.
        }
        return claimed.size();
    }

    /**
     * @description Runs the step. Enqueues a retry after a temporary error.
     * @param context The Queueable context. Null in a direct call. Then the step attaches no finalizer.
     */
    public void execute(QueueableContext context) {
        if (context != null) {
            System.attachFinalizer(new SpritesWorkerResultFinalizer(recordId, claimKey));
        }
        SpritesWorkerResultJob next = runStep();
        if (next == null) {
            return;
        }
        if (chainedForTest != null) {
            chainedForTest.add(next);
            return;
        }
        AsyncOptions options = new AsyncOptions();
        options.MinimumQueueableDelayInMinutes = RETRY_DELAY_MINUTES;
        System.enqueueJob(next, options);
    }

    @TestVisible
    private SpritesWorkerResultJob runStep() {
        Sprites_Job__c record = SpritesJobRecords.findClaim(recordId, claimKey);
        if (record == null) {
            return null;
        }
        Outcome outcome = gather(new SpritesClient(), record);
        // No callouts after this line, except in the handler.
        if (SpritesJobRecords.lockClaim(recordId, claimKey) == null) {
            return null;
        }
        if (outcome.retry) {
            if (retries >= MAX_RETRIES) {
                return null;
            }
            record.Claimed_At__c = Datetime.now();
            SpritesJobRecords.save(new List<Sprites_Job__c>{ record });
            return new SpritesWorkerResultJob(recordId, claimKey, retries + 1);
        }
        outcome.complete();
        return null;
    }

    // Makes all callouts of the job.
    private static Outcome gather(SpritesClient client, Sprites_Job__c record) {
        Outcome outcome = new Outcome(record);
        try {
            outcome.spec = parseSpec(record.Spec__c);
        } catch (SpritesException e) {
            outcome.failure = e.getMessage();
            return outcome;
        }
        Boolean late = record.Deadline__c == null || Datetime.now() > record.Deadline__c;
        Map<String, Object> result = null;
        try {
            result = SpritesWorkerProtocol.readResult(client, outcome.spec);
            if (result == null && !late) {
                outcome.waits = true;
                return outcome;
            }
            if (result == null) {
                outcome.failure = 'The worker did not end the job before the deadline ' + record.Deadline__c + '.';
            } else if (SpritesWorkerProtocol.SUCCEEDED.equals(result.get('status'))) {
                outcome.output = SpritesOffloadSteps.readFile(client, outcome.spec, outcome.spec.outputFile);
            } else {
                outcome.failure = SpritesWorkerProtocol.describeFailure(result);
            }
        } catch (SpritesException e) {
            if (!late && SpritesOffloadSteps.isTemporary(e)) {
                outcome.retry = true;
                return outcome;
            }
            outcome.failure = e.getMessage();
        }
        // No result: the job can still wait in the inbox. Take it back, so the worker does not run it.
        outcome.warning = result == null
            ? SpritesWorkerProtocol.withdraw(client, outcome.spec)
            : SpritesWorkerProtocol.cleanUp(client, outcome.spec);
        return outcome;
    }

    /**
     * @description Reads the spec of a job record.
     * @param text The JSON of `Spec__c`.
     * @return The spec.
     * @throws SpritesException If the text is not a spec.
     */
    public static SpritesOffloadSpec parseSpec(String text) {
        Object parsed;
        try {
            parsed = String.isBlank(text) ? null : JSON.deserializeUntyped(text);
        } catch (JSONException e) {
            throw new SpritesException('Sprites: the spec of the job record is not valid JSON.', e);
        }
        if (!(parsed instanceof Map<String, Object>)) {
            throw new SpritesException('Sprites: the spec of the job record is not a JSON object.');
        }
        return SpritesOffloadSpec.fromMap((Map<String, Object>) parsed);
    }

    private static String joinText(String first, String second) {
        String text = first == null ? second : (second == null ? first : first + '\n' + second);
        return text == null ? null : text.abbreviate(SpritesJobRecords.MAX_MESSAGE);
    }

    // What the callouts found. `complete` calls the handler and saves the status.
    private inherited sharing class Outcome {
        private final Sprites_Job__c record;
        private SpritesOffloadSpec spec;
        private Blob output;
        private String failure;
        private String warning;
        private Boolean waits = false;
        private Boolean retry = false;

        Outcome(Sprites_Job__c record) {
            this.record = record;
        }

        void complete() {
            record.Claim_Key__c = null;
            if (waits) {
                record.Status__c = SpritesJobRecords.SUBMITTED;
                record.Claimed_At__c = null;
            } else {
                record.Status__c = failure == null ? SpritesJobRecords.SUCCEEDED : SpritesJobRecords.FAILED;
                record.Message__c = joinText(failure, warning);
                if (spec != null) {
                    // The handler can make callouts: no DML came before it.
                    SpritesOffloadSteps.finish(spec, output, failure, warning);
                }
            }
            SpritesJobRecords.save(new List<Sprites_Job__c>{ record });
        }
    }
}
