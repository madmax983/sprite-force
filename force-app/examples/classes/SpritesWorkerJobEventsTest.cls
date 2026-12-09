@IsTest
private class SpritesWorkerJobEventsTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/worker-1';
    private static final String ROOT = '/var/tmp/salesforce-worker';
    private static final String ROOT_ENCODED = '%2Fvar%2Ftmp%2Fsalesforce-worker';
    private static final String RUNNING = '{"name":"salesforce-worker","cmd":"python3","state":{"status":"running"}}';
    private static final String CONFIG =
        '{"path":"' +
        ROOT +
        '/config","count":1,"entries":[{"name":"salesforce.json","path":"' +
        ROOT +
        '/config/salesforce.json","type":"file","isDir":false,"size":120}]}';

    private static Account account() {
        Account a = new Account(Name = 'Acme');
        insert a;
        return a;
    }

    private static SpritesOffloadSpec spec(Id recordId) {
        return new SpritesOffloadSpec(
                'w1',
                new List<String>{ 'count.sh', 'in.txt', 'out.txt' },
                'out.txt',
                'SpritesSaveAsFileHandler'
            )
            .withSprite('worker-1')
            .withInput('in.txt', Blob.valueOf('a\nb\n'))
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, recordId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Count')
            .withPolling(2, 5);
    }

    private static Sprites_Job__c tracking(String jobId) {
        return [
            SELECT Id, Job_Id__c, Sprite__c, Spec__c, Status__c, Deadline__c, Message__c
            FROM Sprites_Job__c
            WHERE Job_Id__c = :jobId
        ];
    }

    // Saves the record as startWithEvents does, with no enqueue.
    private static Id queued(SpritesOffloadSpec value) {
        return SpritesJobRecords.saveQueued(value, Datetime.now().addHours(1));
    }

    private static Long seconds(Datetime value) {
        return value.getTime() / 1000;
    }

    @IsTest
    static void startWithEventsSavesTheJobAndEnqueuesTheSubmit() {
        Long before = seconds(Datetime.now());
        Id recordId = SpritesWorkerJob.startWithEvents(spec(null));

        Sprites_Job__c job = tracking('w1');
        Assert.areEqual(job.Id, recordId);
        Assert.areEqual('Queued', job.Status__c);
        Assert.areEqual('worker-1', job.Sprite__c);
        Map<String, Object> saved = (Map<String, Object>) JSON.deserializeUntyped(job.Spec__c);
        Assert.areEqual('w1', saved.get('jobId'));
        Assert.isFalse(saved.containsKey('inputFiles'), 'The record must not hold the input files.');
        // Time for the submit step, then the task time.
        Long deadline = seconds(job.Deadline__c);
        Assert.isTrue(deadline >= before + 570 + 3600 - 5, 'deadline ' + deadline);
        Assert.isTrue(deadline <= seconds(Datetime.now()) + 570 + 3600 + 5, 'deadline ' + deadline);
        Assert.areEqual(1, Limits.getQueueableJobs());
    }

    @IsTest
    static void startWithEventsRefusesAJobIdThatRuns() {
        insert new Sprites_Job__c(Job_Id__c = 'w1', Status__c = 'Submitted');
        try {
            SpritesWorkerJob.startWithEvents(spec(null));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('w1'), e.getMessage());
        }
        Assert.areEqual(0, Limits.getQueueableJobs());
    }

    @IsTest
    static void startWithEventsUsesTheRecordOfAnEndedJob() {
        Sprites_Job__c old = new Sprites_Job__c(Job_Id__c = 'w1', Status__c = 'Failed', Message__c = 'old');
        insert old;

        Id recordId = SpritesWorkerJob.startWithEvents(spec(null));

        Assert.areEqual(old.Id, recordId);
        Sprites_Job__c job = tracking('w1');
        Assert.areEqual('Queued', job.Status__c);
        Assert.isNull(job.Message__c);
    }

    @IsTest
    static void eventSubmitAsksForAnEventAndDoesNotPoll() {
        SpritesWorkerJob.chainedForTest = new List<SpritesWorkerJob>();
        Id recordId = queued(spec(null));
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, RUNNING)
            .enqueue(200, CONFIG)
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"path":"' + ROOT + '/jobs/w1/in.txt","size":4}')
            .enqueue(200, '{"path":"' + ROOT + '/inbox/.w1.json.tmp","size":80}')
            .enqueue(200, '{"source":"' + ROOT + '/inbox/.w1.json.tmp","dest":"' + ROOT + '/inbox/w1.json"}');

        Test.startTest();

        SpritesWorkerJob next = new SpritesWorkerJob(spec(null), 0, recordId).runStep();

        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(0, SpritesWorkerJob.chainedForTest.size());
        Assert.areEqual(7, mock.requests.size());
        Assert.areEqual('GET', mock.requests[1].getMethod());
        Assert.areEqual(BASE + '/fs/list?path=' + ROOT_ENCODED + '%2Fconfig', mock.requests[1].getEndpoint());
        Map<String, Object> job = (Map<String, Object>) JSON.deserializeUntyped(
            mock.requests[5].getBodyAsBlob().toString()
        );
        Assert.areEqual('event', job.get('notify'));
        Assert.areEqual(BASE + '/fs/rename', mock.lastRequest().getEndpoint());

        Sprites_Job__c saved = tracking('w1');
        Assert.areEqual('Submitted', saved.Status__c);
        // The record has the same deadline as the job file.
        Assert.areEqual(Long.valueOf(String.valueOf(job.get('deadline'))), seconds(saved.Deadline__c));
    }

    @IsTest
    static void submittedStatusDoesNotReplaceALaterStatus() {
        // A fast task: the event came before the submit step saved its status.
        Sprites_Job__c job = new Sprites_Job__c(Job_Id__c = 'w1', Status__c = 'Completing');
        insert job;

        SpritesJobRecords.markSubmitted(job.Id, Datetime.now());

        Assert.areEqual('Completing', tracking('w1').Status__c);
    }

    @IsTest
    static void eventSubmitFailsWithoutTheSalesforceSettings() {
        Account a = account();
        Id recordId = queued(spec(a.Id));
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, RUNNING)
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}');

        Test.startTest();

        SpritesWorkerJob next = new SpritesWorkerJob(spec(a.Id), 0, recordId).runStep();

        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(5, mock.requests.size());
        Assert.areEqual(
            BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Finbox%2Fw1.json',
            mock.requests[2].getEndpoint()
        );
        Sprites_Job__c saved = tracking('w1');
        Assert.areEqual('Failed', saved.Status__c);
        Assert.isTrue(saved.Message__c.contains('salesforce.json'), saved.Message__c);
        List<ContentVersion> files = [SELECT Title FROM ContentVersion WHERE FirstPublishLocationId = :a.Id];
        Assert.areEqual(1, files.size());
        Assert.areEqual('Count (failed)', files[0].Title);
    }

    @IsTest
    static void eventSubmitFailsWhenTheConfigFolderHasNoSettings() {
        Id recordId = queued(spec(null));
        SpritesHttpMock.install()
            .enqueue(200, RUNNING)
            .enqueue(200, '{"path":"' + ROOT + '/config","count":0,"entries":[]}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}');

        Test.startTest();

        new SpritesWorkerJob(spec(null), 0, recordId).runStep();

        Test.stopTest();

        Assert.areEqual('Failed', tracking('w1').Status__c);
    }

    @IsTest
    static void eventSubmitSkipsAJobThatIsNotQueued() {
        Sprites_Job__c ended = new Sprites_Job__c(Job_Id__c = 'w1', Status__c = 'Failed');
        insert ended;
        SpritesHttpMock mock = SpritesHttpMock.install();

        Test.startTest();

        SpritesWorkerJob next = new SpritesWorkerJob(spec(null), 0, ended.Id).runStep();

        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(0, mock.requests.size());
        Assert.areEqual('Failed', tracking('w1').Status__c);
    }

    @IsTest
    static void markFailedSavesTheReason() {
        Id recordId = SpritesWorkerJob.startWithEvents(spec(null));

        Boolean changed = SpritesJobRecords.markFailed(
            recordId,
            'The Apex job stopped with an error: LimitException',
            SpritesJobRecords.WAITING_STATUSES
        );
        Assert.isTrue(changed);

        Sprites_Job__c saved = tracking('w1');
        Assert.areEqual('Failed', saved.Status__c);
        Assert.isTrue(saved.Message__c.contains('LimitException'), saved.Message__c);
        Assert.isFalse(SpritesJobRecords.markFailed(recordId, 'again', SpritesJobRecords.WAITING_STATUSES));
    }
}
