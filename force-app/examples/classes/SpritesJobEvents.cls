/**
 * @description Handles `Sprites_Job_Event__e` from the worker sprites. The event is only a signal. It names a job.
 * The handler sets the job to Completing and starts one SpritesWorkerResultJob for it. That step reads the result
 * file from the sprite. An event for an unknown or ended job does nothing. So a false event cannot end a job with a
 * false result.
 *
 * Sharing: without sharing. The trigger runs as the Automated Process user, or as the user of the
 * PlatformEventSubscriberConfig. It must find the jobs of all users.
 */
public without sharing class SpritesJobEvents {
    /** @description Events in one trigger run. Each job needs one Queueable, and a trigger can enqueue 50. */
    public static final Integer MAX_EVENTS = 20;
    /** @description Times that the platform sends a failed run again. Then the sweeper ends the jobs. */
    public static final Integer MAX_RETRIES = 4;

    /**
     * @description Handles the events of one trigger run. If there are more than `MAX_EVENTS`, it sets a
     * checkpoint. Then the platform sends the other events in a new run. If the run fails (for example, a record
     * lock), the platform sends the same events again, up to `MAX_RETRIES` times.
     * @param events The events.
     */
    public static void handle(List<Sprites_Job_Event__e> events) {
        EventBus.TriggerContext context = EventBus.TriggerContext.currentContext();
        Integer used;
        try {
            used = process(events, MAX_EVENTS);
        } catch (Exception e) {
            if (shouldRetry(context.retries)) {
                throw new EventBus.RetryableException(e.getTypeName() + ': ' + e.getMessage());
            }
            // Do not stop the trigger. The sweeper ends these jobs after their deadline.
            return;
        }
        if (used > 0 && used < events.size()) {
            context.setResumeCheckpoint(events[used - 1].ReplayId);
        }
    }

    /**
     * @description Tells if a failed run can try again.
     * @param retries The retries so far.
     * @return True if retries is less than `MAX_RETRIES`.
     */
    @TestVisible
    private static Boolean shouldRetry(Integer retries) {
        return retries < MAX_RETRIES;
    }

    /**
     * @description Claims the waiting jobs of the first events and starts their result steps.
     * @param events The events.
     * @param maxEvents The maximum number of events to use.
     * @return The number of events used.
     */
    @TestVisible
    private static Integer process(List<Sprites_Job_Event__e> events, Integer maxEvents) {
        Integer used = Math.min(events.size(), maxEvents);
        Set<String> jobIds = new Set<String>();
        for (Integer i = 0; i < used; i++) {
            if (String.isNotBlank(events[i].Job_Id__c)) {
                jobIds.add(events[i].Job_Id__c);
            }
        }
        if (!jobIds.isEmpty()) {
            SpritesWorkerResultJob.startFor(SpritesJobRecords.lockWaiting(jobIds));
        }
        return used;
    }
}
