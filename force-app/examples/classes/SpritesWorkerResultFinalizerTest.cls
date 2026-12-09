@IsTest
private class SpritesWorkerResultFinalizerTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/worker-1';
    private static final String ROOT_ENCODED = '%2Fvar%2Ftmp%2Fsalesforce-worker';
    private static final String KEY = 'key-1';

    private class StubContext implements FinalizerContext {
        private final ParentJobResult result;

        StubContext(ParentJobResult result) {
            this.result = result;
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
            return new StringException('Too many queueable jobs');
        }
    }

    private static Sprites_Job__c job(Id recordId, String status, String key) {
        SpritesOffloadSpec spec = new SpritesOffloadSpec(
                'w1',
                new List<String>{ 'count.sh' },
                'out.txt',
                'SpritesSaveAsFileHandler'
            )
            .withSprite('worker-1')
            .withWorkRoot('/var/tmp/salesforce-worker/jobs')
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, recordId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Count');
        Sprites_Job__c record = new Sprites_Job__c(
            Job_Id__c = 'w1',
            Spec__c = JSON.serialize(spec.toMap()),
            Status__c = status,
            Claim_Key__c = key
        );
        insert record;
        return record;
    }

    private static Sprites_Job__c saved(Id recordId) {
        return [SELECT Status__c, Message__c FROM Sprites_Job__c WHERE Id = :recordId];
    }

    @IsTest
    static void unhandledErrorWithdrawsFailsAndCallsTheHandler() {
        Account a = new Account(Name = 'Acme');
        insert a;
        Sprites_Job__c record = job(a.Id, 'Completing', KEY);
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"count":2,"deleted":[]}')
            .enqueue(404, '{"error":"not found"}');

        Test.startTest();
        new SpritesWorkerResultFinalizer(record.Id, KEY).execute(new StubContext(ParentJobResult.UNHANDLED_EXCEPTION));
        Test.stopTest();

        Assert.areEqual(3, mock.requests.size());
        Assert.areEqual(
            BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Finbox%2Fw1.json',
            mock.requests[0].getEndpoint()
        );
        Sprites_Job__c after = saved(record.Id);
        Assert.areEqual('Failed', after.Status__c);
        Assert.isTrue(after.Message__c.contains('Too many queueable jobs'), after.Message__c);
        Assert.areEqual(1, [SELECT COUNT() FROM ContentVersion WHERE FirstPublishLocationId = :a.Id]);
    }

    @IsTest
    static void finalizerDoesNothingForAJobOfAnotherStep() {
        Sprites_Job__c record = job(null, 'Completing', 'key-2');
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();
        new SpritesWorkerResultFinalizer(record.Id, KEY).execute(new StubContext(ParentJobResult.UNHANDLED_EXCEPTION));
        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual('Completing', saved(record.Id).Status__c);
    }

    @IsTest
    static void finalizerDoesNothingAfterSuccess() {
        Sprites_Job__c record = job(null, 'Completing', KEY);
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();
        new SpritesWorkerResultFinalizer(record.Id, KEY).execute(new StubContext(ParentJobResult.SUCCESS));
        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual('Completing', saved(record.Id).Status__c);
    }

    @IsTest
    static void finalizerFailsAJobWithABadSpec() {
        Sprites_Job__c record = new Sprites_Job__c(
            Job_Id__c = 'w1',
            Spec__c = 'not json',
            Status__c = 'Completing',
            Claim_Key__c = KEY
        );
        insert record;
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();
        new SpritesWorkerResultFinalizer(record.Id, KEY).execute(new StubContext(ParentJobResult.UNHANDLED_EXCEPTION));
        Test.stopTest();

        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual('Failed', saved(record.Id).Status__c);
    }
}
