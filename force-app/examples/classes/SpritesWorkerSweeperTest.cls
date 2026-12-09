@IsTest
private class SpritesWorkerSweeperTest {
    private static Sprites_Job__c job(String jobId, String status, Datetime deadline, Datetime claimedAt) {
        return new Sprites_Job__c(
            Job_Id__c = jobId,
            Status__c = status,
            Deadline__c = deadline,
            Claimed_At__c = claimedAt
        );
    }

    private static Map<String, String> statusByJobId() {
        Map<String, String> result = new Map<String, String>();
        for (Sprites_Job__c record : [SELECT Job_Id__c, Status__c FROM Sprites_Job__c LIMIT 1000]) {
            result.put(record.Job_Id__c, record.Status__c);
        }
        return result;
    }

    @IsTest
    static void sweepFindsJobsWithNoEventAndStuckJobs() {
        Datetime now = Datetime.now();
        insert new List<Sprites_Job__c>{
            job('late-submitted', 'Submitted', now.addMinutes(-10), null),
            job('late-queued', 'Queued', now.addMinutes(-10), null),
            job('in-grace', 'Submitted', now.addMinutes(-2), null),
            job('on-time', 'Submitted', now.addHours(1), null),
            job('stuck', 'Completing', now.addHours(1), now.addHours(-2)),
            job('busy', 'Completing', now.addHours(1), now.addMinutes(-5)),
            job('ended', 'Failed', now.addHours(-5), null)
        };

        Integer claimed = SpritesWorkerSweeper.sweep();

        Assert.areEqual(3, claimed);
        Map<String, String> status = statusByJobId();
        Assert.areEqual('Completing', status.get('late-submitted'));
        Assert.areEqual('Completing', status.get('late-queued'));
        Assert.areEqual('Submitted', status.get('in-grace'));
        Assert.areEqual('Submitted', status.get('on-time'));
        Assert.areEqual('Completing', status.get('stuck'));
        Assert.areEqual('Failed', status.get('ended'));
        Assert.areEqual(3, Limits.getQueueableJobs());
        Datetime claimedAt = [SELECT Claimed_At__c FROM Sprites_Job__c WHERE Job_Id__c = 'stuck'].Claimed_At__c;
        Assert.isTrue(claimedAt > now.addMinutes(-1), 'The sweeper sets a new claim time.');
    }

    @IsTest
    static void sweepWithNothingToDoEnqueuesNothing() {
        insert job('on-time', 'Submitted', Datetime.now().addHours(1), null);

        Assert.areEqual(0, SpritesWorkerSweeper.sweep());
        Assert.areEqual(0, Limits.getQueueableJobs());
    }

    @IsTest
    static void scheduleRunsTheSweeperEachHour() {
        Test.startTest();
        Id cronId = SpritesWorkerSweeper.schedule('Sprites worker sweeper test');
        Test.stopTest();

        CronTrigger cron = [SELECT CronExpression FROM CronTrigger WHERE Id = :cronId];
        Assert.areEqual(SpritesWorkerSweeper.HOURLY, cron.CronExpression);
    }

    @IsTest
    static void executeSweeps() {
        insert job('late', 'Submitted', Datetime.now().addMinutes(-10), null);

        new SpritesWorkerSweeper().execute(null);

        Assert.areEqual('Completing', statusByJobId().get('late'));
    }
}
