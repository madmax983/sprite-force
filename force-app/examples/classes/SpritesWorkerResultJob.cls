/**
 * @description Reads the results of event mode worker jobs (status Completing) and calls their handlers. One step
 * takes at most 10 jobs. It chains a step for the other jobs.
 *
 * For each job:
 * - Result succeeded: read the output, delete the job files, call `onComplete`. Status Succeeded.
 * - Other result: delete the job files, call `onFailure`. Status Failed.
 * - No result before the deadline: status Submitted. The next event or the sweeper starts a new step.
 * - No result after the deadline: take the job back from the inbox, call `onFailure`. Status Failed.
 * - Temporary error before the deadline: try again in a chained step after 1 minute.
 *
 * All callouts come first. Then the job calls the handlers. Each handler runs in a savepoint: if it fails, its DML
 * is rolled back and only its job gets the status Failed.
 *
 * Sharing: without sharing, as SpritesJobRecords. It runs as the user of the event trigger or of the sweeper.
 */
public without sharing class SpritesWorkerResultJob implements Queueable, Database.AllowsCallouts {
    /** @description Maximum jobs in one step. Each job needs up to 5 callouts. */
    public static final Integer JOBS_PER_STEP = 10;
    private static final Integer RETRY_DELAY_MINUTES = 1;
    // Steps that startFor enqueues at most. A trigger or a schedulable can enqueue 50 Queueables.
    private static final Integer MAX_PARALLEL_STEPS = 20;

    /** @description Steps that the chain would enqueue. Tests set it, because tests cannot chain jobs. */
    @TestVisible
    private static List<SpritesWorkerResultJob> chainedForTest;

    @TestVisible
    private final List<Id> recordIds;
    @TestVisible
    private Integer delayMinutes = 0;

    /**
     * @description Makes a step.
     * @param recordIds The `Sprites_Job__c` records. The step uses only records in the status Completing.
     */
    public SpritesWorkerResultJob(List<Id> recordIds) {
        this.recordIds = recordIds;
    }

    /**
     * @description Sets the jobs to Completing and enqueues one step for each 10 jobs, at most 20 steps. The last
     * step gets the jobs that remain, and chains. Call it with records that you locked with FOR UPDATE.
     * @param records The records.
     */
    public static void startFor(List<Sprites_Job__c> records) {
        Datetime now = Datetime.now();
        List<List<Id>> steps = new List<List<Id>>{ new List<Id>() };
        for (Sprites_Job__c record : records) {
            record.Status__c = SpritesJobRecords.COMPLETING;
            record.Claimed_At__c = now;
            List<Id> last = steps[steps.size() - 1];
            if (last.size() == JOBS_PER_STEP && steps.size() < MAX_PARALLEL_STEPS) {
                last = new List<Id>();
                steps.add(last);
            }
            last.add(record.Id);
        }
        SpritesJobRecords.save(records);
        for (List<Id> step : steps) {
            if (!step.isEmpty()) {
                System.enqueueJob(new SpritesWorkerResultJob(step)); // NOPMD - at most MAX_PARALLEL_STEPS (20) of 50.
            }
        }
    }

    /**
     * @description Runs one step. Enqueues the next step if jobs remain.
     * @param context The Queueable context. Can be null.
     */
    public void execute(QueueableContext context) {
        SpritesWorkerResultJob next = runStep();
        if (next == null) {
            return;
        }
        if (chainedForTest != null) {
            chainedForTest.add(next);
            return;
        }
        if (next.delayMinutes > 0) {
            AsyncOptions options = new AsyncOptions();
            options.MinimumQueueableDelayInMinutes = next.delayMinutes;
            System.enqueueJob(next, options);
        } else {
            System.enqueueJob(next);
        }
    }

    @TestVisible
    private SpritesWorkerResultJob runStep() {
        List<Id> batch = new List<Id>();
        List<Id> rest = new List<Id>();
        for (Id recordId : recordIds) {
            if (batch.size() < JOBS_PER_STEP) {
                batch.add(recordId);
            } else {
                rest.add(recordId);
            }
        }
        SpritesClient client = new SpritesClient();
        List<Outcome> outcomes = new List<Outcome>();
        List<Id> retry = new List<Id>();
        for (Sprites_Job__c record : SpritesJobRecords.completing(batch)) {
            Outcome outcome = gather(client, record);
            if (outcome.retry) {
                retry.add(record.Id);
            } else {
                outcomes.add(outcome);
            }
        }
        // No callouts after this line. The handlers and the record updates do DML.
        List<Sprites_Job__c> changed = new List<Sprites_Job__c>();
        for (Outcome outcome : outcomes) {
            changed.add(outcome.complete());
        }
        SpritesJobRecords.save(changed);
        rest.addAll(retry);
        if (rest.isEmpty()) {
            return null;
        }
        SpritesWorkerResultJob next = new SpritesWorkerResultJob(rest);
        // Only jobs to try again: wait, so a short outage can end.
        next.delayMinutes = rest.size() == retry.size() ? RETRY_DELAY_MINUTES : 0;
        return next;
    }

    // Makes all callouts of one job.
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

    private static SpritesOffloadSpec parseSpec(String text) {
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

    // What the callouts found for one job. `complete` does the DML part.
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

        Sprites_Job__c complete() {
            if (waits) {
                record.Status__c = SpritesJobRecords.SUBMITTED;
                record.Claimed_At__c = null;
                return record;
            }
            record.Status__c = failure == null ? SpritesJobRecords.SUCCEEDED : SpritesJobRecords.FAILED;
            record.Message__c = joinText(failure, warning);
            if (spec == null) {
                return record;
            }
            Savepoint beforeHandler = Database.setSavepoint();
            try {
                SpritesOffloadSteps.finish(spec, output, failure, warning);
            } catch (Exception e) {
                // Any handler error. Keep the other jobs of this step.
                Database.rollback(beforeHandler);
                record.Status__c = SpritesJobRecords.FAILED;
                record.Message__c = joinText(
                    'The handler failed: ' + e.getTypeName() + ': ' + e.getMessage(),
                    record.Message__c
                );
            }
            return record;
        }
    }
}
