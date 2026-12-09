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
    private static final Set<String> WAITING = new Set<String>{ QUEUED, SUBMITTED };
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
        if (record.Id == null) {
            Database.insert(record, AccessLevel.USER_MODE);
        } else {
            Database.update(record, AccessLevel.USER_MODE);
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
     * @description Sets the status Failed and the reason. Does nothing if the job has ended.
     * @param recordId The record ID.
     * @param message The reason.
     */
    public static void markFailed(Id recordId, String message) {
        for (Sprites_Job__c record : lockById(recordId)) {
            if (!ENDED.contains(record.Status__c)) {
                record.Status__c = FAILED;
                record.Message__c = message == null ? null : message.abbreviate(MAX_MESSAGE);
                save(new List<Sprites_Job__c>{ record });
            }
        }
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
     * @description Reads the jobs that a result step must process (status Completing).
     * @param recordIds The record IDs.
     * @return The records with the spec and the deadline.
     */
    public static List<Sprites_Job__c> completing(List<Id> recordIds) {
        return [
            SELECT Id, Job_Id__c, Spec__c, Status__c, Deadline__c
            FROM Sprites_Job__c
            WHERE Id IN :recordIds AND Status__c = :COMPLETING
            WITH SYSTEM_MODE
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
