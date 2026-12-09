/**
 * @description Ends jobs that got no event: the worker did not publish it, or Salesforce lost it. Schedule it once
 * with `SpritesWorkerSweeper.schedule('Sprites worker sweeper')`.
 *
 * Each run claims at most 20 jobs (one Queueable for each job):
 * - Queued or Submitted jobs with a deadline more than 5 minutes ago.
 * - Completing jobs that a result step claimed more than 60 minutes ago. The step stopped, for example at a limit.
 * Then SpritesWorkerResultJob reads the result. If there is no result after the deadline, it takes the job back
 * and calls `onFailure`.
 *
 * Sharing: without sharing. It must find the jobs of all users.
 */
public without sharing class SpritesWorkerSweeper implements Schedulable {
    /** @description Cron expression: each hour, at minute 17. */
    public static final String HOURLY = '0 17 * * * ?';
    private static final Integer GRACE_MINUTES = 5;
    private static final Integer STUCK_MINUTES = 60;
    private static final Integer MAX_JOBS = SpritesWorkerResultJob.MAX_STEPS;

    /**
     * @description Schedules the sweeper each hour.
     * @param jobName The name of the scheduled job.
     * @return The ID of the scheduled job.
     */
    public static Id schedule(String jobName) {
        return System.schedule(jobName, HOURLY, new SpritesWorkerSweeper());
    }

    /**
     * @description Runs the sweep.
     * @param context The schedule context. Can be null.
     */
    public void execute(SchedulableContext context) {
        sweep();
    }

    /**
     * @description Claims the overdue jobs and starts their result steps.
     * @return The number of claimed jobs.
     */
    @TestVisible
    private static Integer sweep() {
        Datetime now = Datetime.now();
        List<Sprites_Job__c> records = SpritesJobRecords.lockOverdue(
            now.addMinutes(-GRACE_MINUTES),
            now.addMinutes(-STUCK_MINUTES),
            MAX_JOBS
        );
        return SpritesWorkerResultJob.startFor(records);
    }
}
