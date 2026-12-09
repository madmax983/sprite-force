@IsTest
private class SpritesOffloadFinalizerTest {
    private static SpritesOffloadSpec spec(Id recordId) {
        return new SpritesOffloadSpec('fin1', new List<String>{ 'ls' }, 'out.txt', 'SpritesSaveAsFileHandler')
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, recordId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Job');
    }

    private class StubContext implements FinalizerContext {
        private final ParentJobResult result;
        private final Exception error;

        StubContext(ParentJobResult result, Exception error) {
            this.result = result;
            this.error = error;
        }

        public Id getAsyncApexJobId() {
            return null;
        }

        public String getRequestId() {
            return 'request-1';
        }

        public ParentJobResult getResult() {
            return result;
        }

        public Exception getException() {
            return error;
        }
    }

    @IsTest
    static void unhandledExceptionCleansUpAndReportsFailure() {
        Account a = new Account(Name = 'Acme');
        insert a;
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(204, '');
        Test.startTest();
        new SpritesOffloadFinalizer(spec(a.Id), null)
            .execute(
                new StubContext(ParentJobResult.UNHANDLED_EXCEPTION, new StringException('Blob is not a valid UTF-8'))
            );
        Test.stopTest();

        Assert.areEqual(1, mock.requests.size());
        Assert.areEqual('DELETE', mock.lastRequest().getMethod());
        Assert.areEqual('callout:Sprites/v1/sprites/sf-fin1', mock.lastRequest().getEndpoint());
        List<ContentVersion> saved = [
            SELECT Title, VersionData
            FROM ContentVersion
            WHERE FirstPublishLocationId = :a.Id
        ];
        Assert.areEqual(1, saved.size());
        Assert.areEqual('Job (failed)', saved[0].Title);
        String text = saved[0].VersionData.toString();
        Assert.isTrue(text.contains('System.StringException'), text);
        Assert.isTrue(text.contains('Blob is not a valid UTF-8'), text);
    }

    @IsTest
    static void keptSpriteStopsTheService() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"type":"stopped","timestamp":2}\n', 'application/x-ndjson')
            .enqueue(200, '{"count":1,"deleted":["/tmp/salesforce-jobs/fin1"]}');
        Test.startTest();
        new SpritesOffloadFinalizer(spec(null).withSprite('worker'), 'sf-fin1')
            .execute(new StubContext(ParentJobResult.UNHANDLED_EXCEPTION, null));
        Test.stopTest();

        Assert.areEqual(2, mock.requests.size());
        Assert.isTrue(
            mock.requests[0].getEndpoint().startsWith('callout:Sprites/v1/sprites/worker/services/sf-fin1/stop'),
            mock.requests[0].getEndpoint()
        );
        Assert.areEqual(1, [SELECT COUNT() FROM ContentVersion WHERE Title = 'Job (failed)']);
    }

    @IsTest
    static void successDoesNothing() {
        SpritesHttpMock mock = SpritesHttpMock.install();
        Test.startTest();
        new SpritesOffloadFinalizer(spec(null), null).execute(new StubContext(ParentJobResult.SUCCESS, null));
        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual(0, [SELECT COUNT() FROM ContentVersion]);
    }

    private static SpritesOffloadSpec workerSpec() {
        return new SpritesOffloadSpec('fin1', new List<String>{ 'count.sh' }, 'out.txt', 'SpritesSaveAsFileHandler')
            .withSprite('worker-1')
            .withWorkRoot('/var/tmp/salesforce-worker/jobs');
    }

    @IsTest
    static void unhandledExceptionWithdrawsTheEventJobAndMarksItFailed() {
        Sprites_Job__c job = new Sprites_Job__c(Job_Id__c = 'fin1', Status__c = 'Queued');
        insert job;
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"count":1,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}')
            .enqueue(404, '{"error":"not found"}');
        Test.startTest();
        new SpritesOffloadFinalizer(workerSpec(), null, job.Id)
            .execute(new StubContext(ParentJobResult.UNHANDLED_EXCEPTION, new StringException('Unable to lock row')));
        Test.stopTest();

        // The job file can be in the inbox. Take it back, so the worker does not run the job without its inputs.
        Assert.areEqual(3, mock.requests.size());
        Assert.areEqual(
            'callout:Sprites/v1/sprites/worker-1/fs/delete?path=%2Fvar%2Ftmp%2Fsalesforce-worker%2Finbox%2Ffin1.json',
            mock.requests[0].getEndpoint()
        );
        Sprites_Job__c saved = [SELECT Status__c, Message__c FROM Sprites_Job__c WHERE Id = :job.Id];
        Assert.areEqual('Failed', saved.Status__c);
        Assert.isTrue(saved.Message__c.contains('Unable to lock row'), saved.Message__c);
    }

    @IsTest
    static void unhandledExceptionLeavesAJobThatAResultStepOwns() {
        // The worker ended the job and the trigger claimed it before the submit step stopped.
        Sprites_Job__c job = new Sprites_Job__c(Job_Id__c = 'fin1', Status__c = 'Completing');
        insert job;
        SpritesHttpMock mock = SpritesHttpMock.install();
        Test.startTest();
        new SpritesOffloadFinalizer(workerSpec(), null, job.Id)
            .execute(new StubContext(ParentJobResult.UNHANDLED_EXCEPTION, new StringException('Unable to lock row')));
        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual('Completing', [SELECT Status__c FROM Sprites_Job__c WHERE Id = :job.Id].Status__c);
    }
}
