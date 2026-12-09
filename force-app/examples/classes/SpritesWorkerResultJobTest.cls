@IsTest
private class SpritesWorkerResultJobTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/worker-1';
    private static final String ROOT = '/var/tmp/salesforce-worker';
    private static final String ROOT_ENCODED = '%2Fvar%2Ftmp%2Fsalesforce-worker';
    private static final String NOT_FOUND = '{"error":"not found"}';
    private static final String KEY = 'key-1';

    /** @description Test handler. It fails for each job. */
    public class FailingHandler implements SpritesOffloadHandler {
        /** @description Fails. @param spec The job settings. @param output The output. */
        public void onComplete(SpritesOffloadSpec spec, Blob output) {
            throw new SpritesException('The handler cannot save the output.');
        }

        /** @description Fails. @param spec The job settings. @param message The reason. */
        public void onFailure(SpritesOffloadSpec spec, String message) {
            throw new SpritesException('The handler cannot save the failure.');
        }
    }

    /** @description Test handler. It makes a callout, then saves a file. */
    public class CalloutHandler implements SpritesOffloadHandler {
        /** @description Calls the API, then saves. @param spec The job settings. @param output The output. */
        public void onComplete(SpritesOffloadSpec spec, Blob output) {
            new SpritesClient().sprites().getSprite('worker-1');
            new SpritesSaveAsFileHandler().onComplete(spec, output);
        }

        /** @description Saves the failure. @param spec The job settings. @param message The reason. */
        public void onFailure(SpritesOffloadSpec spec, String message) {
            new SpritesSaveAsFileHandler().onFailure(spec, message);
        }
    }

    private static Account account() {
        Account a = new Account(Name = 'Acme');
        insert a;
        return a;
    }

    private static SpritesOffloadSpec spec(String jobId, Id recordId, String handler) {
        return new SpritesOffloadSpec(jobId, new List<String>{ 'count.sh', 'in.txt', 'out.txt' }, 'out.txt', handler)
            .withSprite('worker-1')
            .withWorkRoot(ROOT + '/jobs')
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, recordId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Count ' + jobId);
    }

    private static Sprites_Job__c job(SpritesOffloadSpec spec, Datetime deadline) {
        Sprites_Job__c record = new Sprites_Job__c(
            Job_Id__c = spec.jobId,
            Sprite__c = spec.getSpriteName(),
            Spec__c = JSON.serialize(spec.toMap()),
            Status__c = 'Completing',
            Deadline__c = deadline,
            Claimed_At__c = Datetime.now().addMinutes(-30),
            Claim_Key__c = KEY
        );
        insert record;
        return record;
    }

    private static Sprites_Job__c job(String jobId, Id recordId, Datetime deadline) {
        return job(spec(jobId, recordId, 'SpritesSaveAsFileHandler'), deadline);
    }

    private static String result(String jobId, String status, Integer exitCode) {
        return JSON.serialize(
            new Map<String, Object>{
                'id' => jobId,
                'task' => 'count.sh',
                'status' => status,
                'exitCode' => exitCode,
                'error' => null,
                'stderrTail' => 'bad row'
            }
        );
    }

    private static Sprites_Job__c saved(Id recordId) {
        return [
            SELECT Status__c, Message__c, Claim_Key__c, Claimed_At__c
            FROM Sprites_Job__c
            WHERE Id = :recordId
        ];
    }

    private static List<String> titles(Id recordId) {
        List<String> result = new List<String>();
        for (ContentVersion version : [
            SELECT Title, VersionData
            FROM ContentVersion
            WHERE FirstPublishLocationId = :recordId
            ORDER BY Title
        ]) {
            result.add(version.Title + ': ' + version.VersionData.toString());
        }
        return result;
    }

    private static SpritesWorkerResultJob step(Sprites_Job__c record) {
        return new SpritesWorkerResultJob(record.Id, KEY);
    }

    @IsTest
    static void succeededJobReadsTheOutputCleansUpAndCallsTheHandler() {
        Account a = account();
        Sprites_Job__c record = job('w1', a.Id, Datetime.now().addHours(1));
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueueBlob(200, Blob.valueOf(result('w1', 'succeeded', 0)), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('2 in.txt'), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}');

        Test.startTest();
        SpritesWorkerResultJob next = step(record).runStep();
        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(4, mock.requests.size());
        Assert.areEqual(BASE + '/fs/read?path=' + ROOT_ENCODED + '%2Fdone%2Fw1.json', mock.requests[0].getEndpoint());
        Assert.areEqual(
            BASE + '/fs/read?path=' + ROOT_ENCODED + '%2Fjobs%2Fw1%2Fout.txt',
            mock.requests[1].getEndpoint()
        );
        Assert.areEqual(
            BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Fjobs%2Fw1&recursive=true',
            mock.requests[2].getEndpoint()
        );
        Assert.areEqual(BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Fdone%2Fw1.json', mock.requests[3].getEndpoint());
        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Succeeded', after.Status__c);
        Assert.isNull(after.Claim_Key__c);
        Assert.areEqual(new List<String>{ 'Count w1: 2 in.txt' }, titles(a.Id));
    }

    @IsTest
    static void failedJobSavesTheReason() {
        Account a = account();
        Sprites_Job__c record = job('w1', a.Id, Datetime.now().addHours(1));
        SpritesHttpMock.install()
            .enqueueBlob(200, Blob.valueOf(result('w1', 'failed', 3)), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}');

        Test.startTest();
        step(record).runStep();
        Test.stopTest();

        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Failed', after.Status__c);
        Assert.isTrue(after.Message__c.contains('count.sh failed with exit code 3'), after.Message__c);
        Assert.isTrue(titles(a.Id)[0].startsWith('Count w1 (failed): '), titles(a.Id)[0]);
    }

    @IsTest
    static void noResultBeforeTheDeadlineWaitsForTheNextEvent() {
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(404, NOT_FOUND);

        Test.startTest();
        SpritesWorkerResultJob next = step(record).runStep();
        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(1, mock.requests.size());
        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Submitted', after.Status__c);
        Assert.isNull(after.Claim_Key__c);
    }

    @IsTest
    static void noResultAfterTheDeadlineWithdrawsTheJob() {
        Account a = account();
        Sprites_Job__c record = job('w1', a.Id, Datetime.now().addMinutes(-10));
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, NOT_FOUND)
            .enqueue(200, '{"count":1,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}')
            .enqueue(404, NOT_FOUND);

        Test.startTest();
        step(record).runStep();
        Test.stopTest();

        Assert.areEqual(4, mock.requests.size());
        Assert.areEqual(
            BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Finbox%2Fw1.json',
            mock.requests[1].getEndpoint()
        );
        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Failed', after.Status__c);
        Assert.isTrue(after.Message__c.contains('deadline'), after.Message__c);
        Assert.areEqual(1, titles(a.Id).size());
    }

    @IsTest
    static void temporaryErrorTriesAgainAndKeepsTheClaim() {
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        SpritesHttpMock.install().enqueue(503, '{"error":"busy"}');

        Test.startTest();
        SpritesWorkerResultJob next = step(record).runStep();
        Test.stopTest();

        Assert.areEqual(record.Id, next.recordId);
        Assert.areEqual(1, next.retries);
        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Completing', after.Status__c);
        Assert.areEqual(KEY, after.Claim_Key__c);
        // A new claim time: the sweeper does not start a second step while this one tries again.
        Assert.isTrue(after.Claimed_At__c > Datetime.now().addMinutes(-1), 'Claimed_At__c ' + after.Claimed_At__c);
    }

    @IsTest
    static void temporaryErrorStopsAfterTheLastRetry() {
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        SpritesHttpMock.install().enqueue(503, '{"error":"busy"}');

        Test.startTest();
        SpritesWorkerResultJob next = new SpritesWorkerResultJob(record.Id, KEY, SpritesWorkerResultJob.MAX_RETRIES)
            .runStep();
        Test.stopTest();

        Assert.isNull(next);
        // The sweeper takes the job again after 60 minutes.
        Assert.areEqual('Completing', saved(record.Id).Status__c);
    }

    @IsTest
    static void stepWithAnOldClaimKeyDoesNothing() {
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();
        SpritesWorkerResultJob next = new SpritesWorkerResultJob(record.Id, 'old-key').runStep();
        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual('Completing', saved(record.Id).Status__c);
    }

    @IsTest
    static void handlerErrorGoesToTheFinalizer() {
        Sprites_Job__c record = job(
            spec('w1', null, 'SpritesWorkerResultJobTest.FailingHandler'),
            Datetime.now().addHours(1)
        );
        SpritesHttpMock.install()
            .enqueueBlob(200, Blob.valueOf(result('w1', 'succeeded', 0)), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('one'), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}');

        Test.startTest();
        try {
            step(record).runStep();
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('cannot save the output'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void handlerCanMakeCallouts() {
        Account a = account();
        Sprites_Job__c record = job(
            spec('w1', a.Id, 'SpritesWorkerResultJobTest.CalloutHandler'),
            Datetime.now().addHours(1)
        );
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueueBlob(200, Blob.valueOf(result('w1', 'succeeded', 0)), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('one'), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}')
            .enqueue(200, '{"name":"worker-1"}');

        Test.startTest();
        step(record).runStep();
        Test.stopTest();

        Assert.areEqual(5, mock.requests.size());
        Assert.areEqual(BASE, mock.lastRequest().getEndpoint());
        Assert.areEqual('Succeeded', saved(record.Id).Status__c);
        Assert.areEqual(new List<String>{ 'Count w1: one' }, titles(a.Id));
    }

    @IsTest
    static void badSpecFailsTheJob() {
        Sprites_Job__c record = new Sprites_Job__c(
            Job_Id__c = 'w1',
            Spec__c = '{"jobId":',
            Status__c = 'Completing',
            Deadline__c = Datetime.now().addHours(1),
            Claim_Key__c = KEY
        );
        insert record;
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();
        step(record).runStep();
        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Failed', after.Status__c);
        Assert.isTrue(after.Message__c.contains('spec'), after.Message__c);
    }

    @IsTest
    static void executeChainsTheRetryWithADelay() {
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        // A temporary error, then no result yet in the chained step that Test.stopTest runs.
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(503, '{"error":"busy"}').enqueue(404, NOT_FOUND);

        Test.startTest();
        step(record).execute(null);
        Assert.areEqual(1, Limits.getQueueableJobs());
        Test.stopTest();

        Assert.areEqual(2, mock.requests.size());
        Assert.areEqual('Submitted', saved(record.Id).Status__c);
    }

    @IsTest
    static void startForGivesEachJobItsOwnStepAndKey() {
        List<Sprites_Job__c> records = new List<Sprites_Job__c>();
        for (Integer i = 0; i < 3; i++) {
            records.add(new Sprites_Job__c(Job_Id__c = 'w' + i, Status__c = 'Submitted'));
        }
        insert records;

        Integer claimed = SpritesWorkerResultJob.startFor(records);

        Assert.areEqual(3, claimed);
        Assert.areEqual(3, Limits.getQueueableJobs());
        Set<String> keys = new Set<String>();
        for (Sprites_Job__c record : [
            SELECT Status__c, Claim_Key__c, Claimed_At__c
            FROM Sprites_Job__c
            WHERE Id IN :records
        ]) {
            Assert.areEqual('Completing', record.Status__c);
            Assert.areEqual(32, record.Claim_Key__c.length());
            Assert.isNotNull(record.Claimed_At__c);
            keys.add(record.Claim_Key__c);
        }
        Assert.areEqual(3, keys.size());
    }

    @IsTest
    static void startForClaimsAtMostTwentyJobs() {
        List<Sprites_Job__c> records = new List<Sprites_Job__c>();
        for (Integer i = 0; i < 25; i++) {
            records.add(new Sprites_Job__c(Job_Id__c = 'w' + i, Status__c = 'Submitted'));
        }
        insert records;

        Integer claimed = SpritesWorkerResultJob.startFor(records);

        Assert.areEqual(SpritesWorkerResultJob.MAX_STEPS, claimed);
        Assert.areEqual(SpritesWorkerResultJob.MAX_STEPS, Limits.getQueueableJobs());
        Assert.areEqual(5, [SELECT COUNT() FROM Sprites_Job__c WHERE Status__c = 'Submitted']);
    }
}
