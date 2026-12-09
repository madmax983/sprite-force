@IsTest
private class SpritesWorkerResultJobTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/worker-1';
    private static final String ROOT = '/var/tmp/salesforce-worker';
    private static final String ROOT_ENCODED = '%2Fvar%2Ftmp%2Fsalesforce-worker';
    private static final String NOT_FOUND = '{"error":"not found"}';

    /** @description Test handler. It fails for each job. */
    public class FailingHandler implements SpritesOffloadHandler {
        /** @description Fails. @param spec The job settings. @param output The output. */
        public void onComplete(SpritesOffloadSpec spec, Blob output) {
            insert new Account(Name = 'Partial work of ' + spec.jobId);
            throw new SpritesException('The handler cannot save the output.');
        }

        /** @description Fails. @param spec The job settings. @param message The reason. */
        public void onFailure(SpritesOffloadSpec spec, String message) {
            throw new SpritesException('The handler cannot save the failure.');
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
            Claimed_At__c = Datetime.now()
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
        return [SELECT Status__c, Message__c FROM Sprites_Job__c WHERE Id = :recordId];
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

    private static SpritesWorkerResultJob step(List<Sprites_Job__c> records) {
        return new SpritesWorkerResultJob(new List<Id>(new Map<Id, Sprites_Job__c>(records).keySet()));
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

        SpritesWorkerResultJob next = step(new List<Sprites_Job__c>{ record }).runStep();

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
        Assert.areEqual('Succeeded', saved(record.Id).Status__c);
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

        step(new List<Sprites_Job__c>{ record }).runStep();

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

        SpritesWorkerResultJob next = step(new List<Sprites_Job__c>{ record }).runStep();

        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(1, mock.requests.size());
        Assert.areEqual('Submitted', saved(record.Id).Status__c);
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

        step(new List<Sprites_Job__c>{ record }).runStep();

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
    static void temporaryErrorTriesAgainAfterADelay() {
        SpritesWorkerResultJob.chainedForTest = new List<SpritesWorkerResultJob>();
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        SpritesHttpMock.install().enqueue(503, '{"error":"busy"}');

        Test.startTest();

        SpritesWorkerResultJob next = step(new List<Sprites_Job__c>{ record }).runStep();

        Test.stopTest();

        Assert.areEqual(new List<Id>{ record.Id }, next.recordIds);
        Assert.areEqual(1, next.delayMinutes);
        Assert.areEqual('Completing', saved(record.Id).Status__c);
    }

    @IsTest
    static void failingHandlerFailsOnlyItsJob() {
        Account a = account();
        Sprites_Job__c bad = job(
            spec('w1', a.Id, 'SpritesWorkerResultJobTest.FailingHandler'),
            Datetime.now().addHours(1)
        );
        Sprites_Job__c good = job('w2', a.Id, Datetime.now().addHours(1));
        SpritesHttpMock.install()
            .enqueueBlob(200, Blob.valueOf(result('w1', 'succeeded', 0)), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('one'), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}')
            .enqueueBlob(200, Blob.valueOf(result('w2', 'succeeded', 0)), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('two'), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}');

        Test.startTest();

        step(new List<Sprites_Job__c>{ bad, good }).runStep();

        Test.stopTest();

        Sprites_Job__c badAfter = saved(bad.Id);
        Assert.areEqual('Failed', badAfter.Status__c);
        Assert.isTrue(badAfter.Message__c.contains('cannot save the output'), badAfter.Message__c);
        // The work of the failed handler is rolled back.
        Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Name = 'Partial work of w1']);
        Assert.areEqual('Succeeded', saved(good.Id).Status__c);
        Assert.areEqual(new List<String>{ 'Count w2: two' }, titles(a.Id));
    }

    @IsTest
    static void badSpecFailsTheJob() {
        Sprites_Job__c record = new Sprites_Job__c(
            Job_Id__c = 'w1',
            Spec__c = '{"jobId":',
            Status__c = 'Completing',
            Deadline__c = Datetime.now().addHours(1)
        );
        insert record;
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();

        step(new List<Sprites_Job__c>{ record }).runStep();

        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Failed', after.Status__c);
        Assert.isTrue(after.Message__c.contains('spec'), after.Message__c);
    }

    @IsTest
    static void stepTakesTenJobsAndChainsTheRest() {
        SpritesWorkerResultJob.chainedForTest = new List<SpritesWorkerResultJob>();
        List<Sprites_Job__c> records = new List<Sprites_Job__c>();
        SpritesHttpMock mock = SpritesHttpMock.install();
        for (Integer i = 0; i < 12; i++) {
            records.add(job('w' + i, null, Datetime.now().addHours(1)));
            mock.enqueue(404, NOT_FOUND);
        }

        Test.startTest();

        SpritesWorkerResultJob next = step(records).runStep();

        Test.stopTest();

        Assert.areEqual(10, mock.requests.size());
        Assert.areEqual(2, next.recordIds.size());
        Assert.areEqual(0, next.delayMinutes);
    }

    @IsTest
    static void stepSkipsJobsThatAreNotCompleting() {
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        record.Status__c = 'Succeeded';
        update record;
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();

        step(new List<Sprites_Job__c>{ record }).runStep();

        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual('Succeeded', saved(record.Id).Status__c);
    }

    @IsTest
    static void executeChainsTheNextStep() {
        List<Sprites_Job__c> records = new List<Sprites_Job__c>();
        SpritesHttpMock mock = SpritesHttpMock.install();
        // 10 jobs in this step, 1 in the chained step that Test.stopTest runs.
        for (Integer i = 0; i < 11; i++) {
            records.add(job('w' + i, null, Datetime.now().addHours(1)));
            mock.enqueue(404, NOT_FOUND);
        }

        Test.startTest();
        step(records).execute(null);
        Assert.areEqual(1, Limits.getQueueableJobs());
        Test.stopTest();

        Assert.areEqual(11, mock.requests.size());
        Assert.areEqual(11, [SELECT COUNT() FROM Sprites_Job__c WHERE Status__c = 'Submitted']);
    }

    @IsTest
    static void startForClaimsTheJobs() {
        Sprites_Job__c record = job('w1', null, Datetime.now().addHours(1));
        record.Status__c = 'Submitted';
        record.Claimed_At__c = null;
        update record;

        SpritesWorkerResultJob.startFor(new List<Sprites_Job__c>{ record });

        Sprites_Job__c after = [SELECT Status__c, Claimed_At__c FROM Sprites_Job__c WHERE Id = :record.Id];
        Assert.areEqual('Completing', after.Status__c);
        Assert.isNotNull(after.Claimed_At__c);
        Assert.areEqual(1, Limits.getQueueableJobs());
    }

    @IsTest
    static void startForEnqueuesAtMostTwentySteps() {
        List<Sprites_Job__c> records = new List<Sprites_Job__c>();
        for (Integer i = 0; i < 205; i++) {
            records.add(new Sprites_Job__c(Job_Id__c = 'w' + i, Status__c = 'Submitted'));
        }
        insert records;

        SpritesWorkerResultJob.startFor(records);

        Assert.areEqual(20, Limits.getQueueableJobs());
        Assert.areEqual(205, [SELECT COUNT() FROM Sprites_Job__c WHERE Status__c = 'Completing']);
    }
}
