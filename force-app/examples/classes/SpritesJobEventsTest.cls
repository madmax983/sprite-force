@IsTest
private class SpritesJobEventsTest {
    private static Sprites_Job__c job(String jobId, String status) {
        return new Sprites_Job__c(
            Job_Id__c = jobId,
            Status__c = status,
            Sprite__c = 'worker-1',
            Deadline__c = Datetime.now().addHours(1)
        );
    }

    private static Sprites_Job_Event__e event(String jobId) {
        return new Sprites_Job_Event__e(Job_Id__c = jobId, Status__c = 'succeeded');
    }

    private static Map<String, Sprites_Job__c> byJobId() {
        Map<String, Sprites_Job__c> result = new Map<String, Sprites_Job__c>();
        for (Sprites_Job__c record : [SELECT Job_Id__c, Status__c, Claimed_At__c FROM Sprites_Job__c LIMIT 1000]) {
            result.put(record.Job_Id__c, record);
        }
        return result;
    }

    @IsTest
    static void eventClaimsTheJobAndEnqueuesTheResultStep() {
        insert new List<Sprites_Job__c>{ job('w1', 'Submitted'), job('w2', 'Queued'), job('w3', 'Submitted') };

        Integer used = SpritesJobEvents.process(new List<Sprites_Job_Event__e>{ event('w1'), event('w2') }, 200);

        Assert.areEqual(2, used);
        Map<String, Sprites_Job__c> saved = byJobId();
        Assert.areEqual('Completing', saved.get('w1').Status__c);
        Assert.isNotNull(saved.get('w1').Claimed_At__c);
        // The event can come before the submit step saves Submitted.
        Assert.areEqual('Completing', saved.get('w2').Status__c);
        Assert.areEqual('Submitted', saved.get('w3').Status__c);
        // One result step for each job.
        Assert.areEqual(2, Limits.getQueueableJobs());
    }

    @IsTest
    static void eventIgnoresUnknownEndedAndClaimedJobs() {
        insert new List<Sprites_Job__c>{ job('w1', 'Succeeded'), job('w2', 'Completing') };

        SpritesJobEvents.process(
            new List<Sprites_Job_Event__e>{ event('w1'), event('w2'), event('nobody'), event(null) },
            200
        );

        Map<String, Sprites_Job__c> saved = byJobId();
        Assert.areEqual('Succeeded', saved.get('w1').Status__c);
        Assert.areEqual('Completing', saved.get('w2').Status__c);
        Assert.areEqual(0, Limits.getQueueableJobs());
    }

    @IsTest
    static void oneRunUsesAtMostTheMaximumOfEvents() {
        List<Sprites_Job__c> jobs = new List<Sprites_Job__c>();
        List<Sprites_Job_Event__e> events = new List<Sprites_Job_Event__e>();
        for (Integer i = 0; i < SpritesJobEvents.MAX_EVENTS + 1; i++) {
            jobs.add(job('w' + i, 'Submitted'));
            events.add(event('w' + i));
        }
        insert jobs;

        Integer used = SpritesJobEvents.process(events, SpritesJobEvents.MAX_EVENTS);

        Assert.areEqual(SpritesJobEvents.MAX_EVENTS, used);
        Assert.areEqual(SpritesJobEvents.MAX_EVENTS, Limits.getQueueableJobs());
        Assert.areEqual('Submitted', byJobId().get('w' + SpritesJobEvents.MAX_EVENTS).Status__c);
    }

    @IsTest
    static void failedRunIsRetriedAFewTimes() {
        // A retry sends the same events again. After the last retry, the sweeper ends the jobs.
        Assert.isTrue(SpritesJobEvents.shouldRetry(0));
        Assert.isTrue(SpritesJobEvents.shouldRetry(SpritesJobEvents.MAX_RETRIES - 1));
        Assert.isFalse(SpritesJobEvents.shouldRetry(SpritesJobEvents.MAX_RETRIES));
    }

    @IsTest
    static void processStopsAtTheMaximum() {
        insert new List<Sprites_Job__c>{ job('w1', 'Submitted'), job('w2', 'Submitted') };

        Integer used = SpritesJobEvents.process(new List<Sprites_Job_Event__e>{ event('w1'), event('w2') }, 1);

        Assert.areEqual(1, used);
        Map<String, Sprites_Job__c> saved = byJobId();
        Assert.areEqual('Completing', saved.get('w1').Status__c);
        Assert.areEqual('Submitted', saved.get('w2').Status__c);
    }

    @IsTest
    static void triggerHandlesThePublishedEvent() {
        insert job('w1', 'Submitted');

        Database.SaveResult published = EventBus.publish(event('w1'));
        Test.getEventBus().deliver();

        Assert.isTrue(published.isSuccess());
        Assert.areEqual('Completing', byJobId().get('w1').Status__c);
    }
}
