/**
 * @description Reads and writes the job records (`Sprites_Job__c`) of worker jobs that report with Platform Events.
 *
 * Status flow: Queued (in the Apex queue) > Submitted (in the worker inbox) > Completing (Salesforce reads the
 * result) > Succeeded or Failed. Completing can go back to Submitted when the result is not there yet.
 *
 * Access: `saveQueued` runs in user mode. Only a user with access to the object can start a job. The other methods
 * run in system mode, without sharing: the event trigger runs as the Automated Process user (or the user of the
 * PlatformEventSubscriberConfig), and it must see the jobs of all users. These methods change only the status
 * fields of jobs that a user started.
 */
public without sharing class SpritesJobRecords {
    /** @description Status: the submit step waits in the Apex queue. */
    public static final String QUEUED = 'Queued';
    /** @description Status: the job file is in the worker inbox. */
    public static final String SUBMITTED = 'Submitted';
    /** @description Status: a result step reads the result. */
    public static final String COMPLETING = 'Completing';
    /** @description Status: the handler got the output. */
    public static final String SUCCEEDED = 'Succeeded';
    /** @description Status: the handler got the failure text. */
    public static final String FAILED = 'Failed';
    /** @description Maximum length of `Message__c`. */
    public static final Integer MAX_MESSAGE = 32768;
    /** @description Statuses of a job that waits for the worker. */
    public static final Set<String> WAITING_STATUSES = new Set<String>{ QUEUED, SUBMITTED };
    private static final Set<String> WAITING = WAITING_STATUSES;
    private static final Set<String> ENDED = new Set<String>{ SUCCEEDED, FAILED };

    /**
     * @description Saves a new job with the status Queued. Uses the record of an ended job with the same job ID.
     * @param spec The job settings. The record does not hold the input files.
     * @param deadline The time after which the sweeper ends the job.
     * @return The record ID.
     * @throws SpritesException If a job with the same job ID has not ended.
     */
    public static Id saveQueued(SpritesOffloadSpec spec, Datetime deadline) {
        String jobId = spec.jobId;
        List<Sprites_Job__c> existing = [
            SELECT Id, Status__c
            FROM Sprites_Job__c
            WHERE Job_Id__c = :jobId
            WITH USER_MODE
            LIMIT 1
            FOR UPDATE
        ];
        if (!existing.isEmpty() && !ENDED.contains(existing[0].Status__c)) {
            throw new SpritesException(
                'Sprites: the job ' + jobId + ' has not ended. Wait for it, or use a new job ID.'
            );
        }
        Sprites_Job__c record = new Sprites_Job__c(
            Id = existing.isEmpty() ? null : existing[0].Id,
            Job_Id__c = jobId,
            Sprite__c = spec.getSpriteName(),
            Spec__c = JSON.serialize(spec.toMap()),
            Status__c = QUEUED,
            Deadline__c = deadline,
            Claimed_At__c = null,
            Message__c = null
        );
        try {
            if (record.Id == null) {
                Database.insert(record, AccessLevel.USER_MODE);
            } else {
                Database.update(record, AccessLevel.USER_MODE);
            }
        } catch (DmlException e) {
            // Two starts with the same job ID at the same time: the unique Job_Id__c refuses the second one.
            if (e.getDmlType(0) == StatusCode.DUPLICATE_VALUE) {
                throw new SpritesException('Sprites: the job ' + jobId + ' has not ended. Use a new job ID.', e);
            }
            throw e;
        }
        return record.Id;
    }

    /**
     * @description Tells if the job still waits for its submit step.
     * @param recordId The record ID.
     * @return True if the status is Queued.
     */
    public static Boolean isQueued(Id recordId) {
        List<Sprites_Job__c> records = [
            SELECT Status__c
            FROM Sprites_Job__c
            WHERE Id = :recordId
            WITH SYSTEM_MODE
        ];
        return !records.isEmpty() && QUEUED.equals(records[0].Status__c);
    }

    /**
     * @description Tells if the job waits for the worker (Queued or Submitted).
     * @param recordId The record ID.
     * @return True if the status is Queued or Submitted.
     */
    public static Boolean isWaiting(Id recordId) {
        List<Sprites_Job__c> records = [
            SELECT Status__c
            FROM Sprites_Job__c
            WHERE Id = :recordId
            WITH SYSTEM_MODE
        ];
        return !records.isEmpty() && WAITING.contains(records[0].Status__c);
    }

    /**
     * @description Sets the status Submitted and the deadline of the job file. Does nothing if the status is no
     * longer Queued: a fast event can come first.
     * @param recordId The record ID.
     * @param deadline The deadline of the job file.
     */
    public static void markSubmitted(Id recordId, Datetime deadline) {
        for (Sprites_Job__c record : lockById(recordId)) {
            if (QUEUED.equals(record.Status__c)) {
                record.Status__c = SUBMITTED;
                record.Deadline__c = deadline;
                save(new List<Sprites_Job__c>{ record });
            }
        }
    }

    /**
     * @description Sets the status Failed and the reason, but only if the job has one of the given statuses.
     * @param recordId The record ID.
     * @param message The reason.
     * @param fromStatuses The statuses that can change to Failed.
     * @return True if the status changed. Then the caller calls `onFailure`.
     */
    public static Boolean markFailed(Id recordId, String message, Set<String> fromStatuses) {
        for (Sprites_Job__c record : lockById(recordId)) {
            if (fromStatuses.contains(record.Status__c)) {
                record.Status__c = FAILED;
                record.Message__c = message == null ? null : message.abbreviate(MAX_MESSAGE);
                record.Claim_Key__c = null;
                save(new List<Sprites_Job__c>{ record });
                return true;
            }
        }
        return false;
    }

    /**
     * @description Reads a job in the status Completing that the given result step owns.
     * @param recordId The record ID.
     * @param claimKey The key of the result step.
     * @return The record, or null if another step owns the job or the job is not Completing.
     */
    public static Sprites_Job__c findClaim(Id recordId, String claimKey) {
        List<Sprites_Job__c> records = [
            SELECT Id, Job_Id__c, Spec__c, Status__c, Deadline__c, Claim_Key__c
            FROM Sprites_Job__c
            WHERE Id = :recordId AND Status__c = :COMPLETING AND Claim_Key__c = :claimKey
            WITH SYSTEM_MODE
        ];
        return records.isEmpty() ? null : records[0];
    }

    /**
     * @description Locks a job like `findClaim`. Call it after the callouts and before the handler. Then two steps
     * cannot both call the handler.
     * @param recordId The record ID.
     * @param claimKey The key of the result step.
     * @return The record, or null if another step owns the job or the job is not Completing.
     */
    public static Sprites_Job__c lockClaim(Id recordId, String claimKey) {
        List<Sprites_Job__c> records = [
            SELECT Id, Job_Id__c, Spec__c, Status__c, Deadline__c, Claim_Key__c
            FROM Sprites_Job__c
            WHERE Id = :recordId AND Status__c = :COMPLETING AND Claim_Key__c = :claimKey
            WITH SYSTEM_MODE
            FOR UPDATE
        ];
        return records.isEmpty() ? null : records[0];
    }

    /**
     * @description Locks the jobs that wait for the worker (Queued or Submitted).
     * @param jobIds The job IDs.
     * @return The records.
     */
    public static List<Sprites_Job__c> lockWaiting(Set<String> jobIds) {
        return [
            SELECT Id, Status__c, Claimed_At__c
            FROM Sprites_Job__c
            WHERE Job_Id__c IN :jobIds AND Status__c IN :WAITING
            WITH SYSTEM_MODE
            FOR UPDATE
        ];
    }

    /**
     * @description Locks the jobs that need the sweeper: waiting jobs after their deadline, and jobs that stay in
     * Completing too long.
     * @param lateBefore Waiting jobs with a deadline before this time.
     * @param stuckBefore Completing jobs claimed before this time.
     * @param maxJobs The maximum number of jobs.
     * @return The records.
     */
    public static List<Sprites_Job__c> lockOverdue(Datetime lateBefore, Datetime stuckBefore, Integer maxJobs) {
        return [
            SELECT Id, Status__c, Claimed_At__c
            FROM Sprites_Job__c
            WHERE
                (Status__c IN :WAITING
                AND Deadline__c < :lateBefore)
                OR (Status__c = :COMPLETING
                AND Claimed_At__c < :stuckBefore)
            WITH SYSTEM_MODE
            LIMIT :maxJobs
            FOR UPDATE
        ];
    }

    /**
     * @description Updates the records.
     * @param records The records.
     */
    public static void save(List<Sprites_Job__c> records) {
        if (!records.isEmpty()) {
            Database.update(records, AccessLevel.SYSTEM_MODE);
        }
    }

    private static List<Sprites_Job__c> lockById(Id recordId) {
        return [
            SELECT Id, Status__c
            FROM Sprites_Job__c
            WHERE Id = :recordId
            WITH SYSTEM_MODE
            FOR UPDATE
        ];
    }
}
