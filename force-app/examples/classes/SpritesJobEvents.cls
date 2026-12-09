/**
 * @description Handles `Sprites_Job_Event__e` from the worker sprites. The event is only a signal. It names a job.
 * The handler sets the job to Completing and starts SpritesWorkerResultJob, which reads the result file from the
 * sprite. An event for an unknown or ended job does nothing. So a false event cannot end a job with a false
 * result.
 *
 * Sharing: without sharing. The trigger runs as the Automated Process user, or as the user of the
 * PlatformEventSubscriberConfig. It must find the jobs of all users.
 */
public without sharing class SpritesJobEvents {
    // Each 10 jobs need one Queueable. 200 events need at most 20 of the 50 Queueables of a trigger.
    private static final Integer MAX_EVENTS = 200;

    /**
     * @description Handles the events of one trigger run. If there are more than 200, it sets a checkpoint. Then
     * the platform sends the other events in a new run.
     * @param events The events.
     */
    public static void handle(List<Sprites_Job_Event__e> events) {
        Integer used = process(events, MAX_EVENTS);
        if (used > 0 && used < events.size()) {
            EventBus.TriggerContext.currentContext().setResumeCheckpoint(events[used - 1].ReplayId);
        }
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
