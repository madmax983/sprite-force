@IsTest
private class SpritesWorkerJobTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/worker-1';
    private static final String ROOT = '/var/tmp/salesforce-worker';
    private static final String ROOT_ENCODED = '%2Fvar%2Ftmp%2Fsalesforce-worker';
    private static final String RUNNING = '{"name":"salesforce-worker","cmd":"python3","state":{"status":"running"}}';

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

    private static String result(String status, Integer exitCode, String error, String tail) {
        return JSON.serialize(
            new Map<String, Object>{
                'id' => 'w1',
                'task' => 'count.sh',
                'status' => status,
                'exitCode' => exitCode,
                'error' => error,
                'stderrTail' => tail
            }
        );
    }

    private static String savedText(Id recordId) {
        List<ContentVersion> saved = [
            SELECT Title, VersionData
            FROM ContentVersion
            WHERE FirstPublishLocationId = :recordId
        ];
        Assert.areEqual(1, saved.size());
        return saved[0].Title + ': ' + saved[0].VersionData.toString();
    }

    @IsTest
    static void submitUploadsInputsAndMovesTheJobFileToTheInbox() {
        SpritesWorkerJob.chainedForTest = new List<SpritesWorkerJob>();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, RUNNING)
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"path":"' + ROOT + '/jobs/w1/in.txt","size":4}')
            .enqueue(200, '{"path":"' + ROOT + '/inbox/.w1.json.tmp","size":80}')
            .enqueue(200, '{"source":"' + ROOT + '/inbox/.w1.json.tmp","dest":"' + ROOT + '/inbox/w1.json"}');
        Test.startTest();
        Id jobId = SpritesWorkerJob.start(spec(null));
        Test.stopTest();

        Assert.isNotNull(jobId);
        Assert.areEqual(6, mock.requests.size());
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual(BASE + '/services/salesforce-worker', mock.requests[0].getEndpoint());
        Assert.areEqual(
            BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Fjobs%2Fw1&recursive=true',
            mock.requests[1].getEndpoint()
        );
        Assert.areEqual('DELETE', mock.requests[2].getMethod());
        Assert.areEqual(BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Fdone%2Fw1.json', mock.requests[2].getEndpoint());
        Assert.isTrue(
            mock.requests[3]
                .getEndpoint()
                .startsWith(BASE + '/fs/write?path=' + ROOT_ENCODED + '%2Fjobs%2Fw1%2Fin.txt'),
            mock.requests[3].getEndpoint()
        );

        HttpRequest manifest = mock.requests[4];
        Assert.areEqual('PUT', manifest.getMethod());
        Assert.isTrue(
            manifest.getEndpoint().startsWith(BASE + '/fs/write?path=' + ROOT_ENCODED + '%2Finbox%2F.w1.json.tmp'),
            manifest.getEndpoint()
        );
        Map<String, Object> job = (Map<String, Object>) JSON.deserializeUntyped(manifest.getBodyAsBlob().toString());
        // The deadline counts from the submit. The worker rejects a job that waits in the inbox past it.
        Long deadline = Long.valueOf(String.valueOf(job.remove('deadline')));
        Long expected = Datetime.now().getTime() / 1000 + 570;
        Assert.isTrue(Math.abs(deadline - expected) <= 60, 'deadline ' + deadline + ', expected about ' + expected);
        Assert.areEqual(
            JSON.deserializeUntyped('{"id":"w1","task":"count.sh","args":["in.txt","out.txt"],"timeoutSeconds":570}'),
            job
        );

        HttpRequest rename = mock.lastRequest();
        Assert.areEqual('POST', rename.getMethod());
        Assert.areEqual(BASE + '/fs/rename', rename.getEndpoint());
        Assert.areEqual(
            new Map<String, Object>{ 'source' => ROOT + '/inbox/.w1.json.tmp', 'dest' => ROOT + '/inbox/w1.json' },
            JSON.deserializeUntyped(rename.getBody())
        );

        Assert.areEqual(1, SpritesWorkerJob.chainedForTest.size());
        Assert.areEqual(1, SpritesWorkerJob.chainedForTest[0].pollCount);
        Assert.areEqual(0, SpritesWorkerJob.chainedForTest[0].spec.inputFiles.size());
    }

    @IsTest
    static void submitFailsWhenTheWorkerDoesNotRun() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, '{"error":"service not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}');
        Test.startTest();
        SpritesWorkerJob next = new SpritesWorkerJob(spec(a.Id)).runStep();
        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(4, mock.requests.size());
        String text = savedText(a.Id);
        Assert.isTrue(text.startsWith('Count (failed): '), text);
        Assert.isTrue(text.contains('SpritesWorker.install'), text);
    }

    @IsTest
    static void pollWithoutResultChainsNextPoll() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(404, '{"error":"not found"}');
        Test.startTest();
        SpritesWorkerJob next = new SpritesWorkerJob(spec(null), 1).runStep();
        Test.stopTest();

        Assert.areEqual(2, next.pollCount);
        Assert.areEqual(1, mock.requests.size());
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual(BASE + '/fs/read?path=' + ROOT_ENCODED + '%2Fdone%2Fw1.json', mock.requests[0].getEndpoint());
    }

    @IsTest
    static void succeededResultReadsOutputCleansUpAndSavesFile() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueueBlob(200, Blob.valueOf(result('succeeded', 0, null, '')), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('2 in.txt'), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":["' + ROOT + '/jobs/w1"]}')
            .enqueue(200, '{"count":1,"deleted":["' + ROOT + '/done/w1.json"]}');
        Test.startTest();
        SpritesWorkerJob next = new SpritesWorkerJob(spec(a.Id), 3).runStep();
        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(4, mock.requests.size());
        Assert.areEqual(
            BASE + '/fs/read?path=' + ROOT_ENCODED + '%2Fjobs%2Fw1%2Fout.txt',
            mock.requests[1].getEndpoint()
        );
        Assert.areEqual(
            BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Fjobs%2Fw1&recursive=true',
            mock.requests[2].getEndpoint()
        );
        Assert.areEqual(BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Fdone%2Fw1.json', mock.requests[3].getEndpoint());
        Assert.areEqual('Count: 2 in.txt', savedText(a.Id));
    }

    @IsTest
    static void failedResultReportsStatusExitCodeAndStderr() {
        Account a = account();
        SpritesHttpMock.install()
            .enqueueBlob(200, Blob.valueOf(result('failed', 3, null, 'Traceback: bad row')), 'application/octet-stream')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"count":1,"deleted":[]}');
        Test.startTest();
        new SpritesWorkerJob(spec(a.Id), 1).runStep();
        Test.stopTest();

        String text = savedText(a.Id);
        Assert.isTrue(text.contains('count.sh failed with exit code 3'), text);
        Assert.isTrue(text.contains('Traceback: bad row'), text);
        Assert.isFalse(text.contains('Cleanup failed'), text);
    }

    @IsTest
    static void rejectedResultReportsTheWorkerError() {
        Account a = account();
        SpritesHttpMock.install()
            .enqueueBlob(
                200,
                Blob.valueOf(result('rejected', null, 'The task count.sh is not installed on this worker.', '')),
                'application/octet-stream'
            )
            .enqueue(200, '{"count":0,"deleted":[]}')
            .enqueue(200, '{"count":1,"deleted":[]}');
        Test.startTest();
        new SpritesWorkerJob(spec(a.Id), 1).runStep();
        Test.stopTest();

        String text = savedText(a.Id);
        Assert.isTrue(text.contains('count.sh rejected'), text);
        Assert.isTrue(text.contains('not installed'), text);
    }

    @IsTest
    static void lastPollWithoutResultTimesOut() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"count":1,"deleted":["' + ROOT + '/inbox/w1.json"]}')
            .enqueue(200, '{"count":1,"deleted":[]}')
            .enqueue(404, '{"error":"not found"}');
        Test.startTest();
        SpritesWorkerJob next = new SpritesWorkerJob(spec(a.Id), 5).runStep();
        Test.stopTest();

        Assert.isNull(next);
        // The job takes back its job file, so the worker does not run a job that nobody waits for.
        Assert.areEqual(4, mock.requests.size());
        Assert.areEqual('DELETE', mock.requests[1].getMethod());
        Assert.areEqual(
            BASE + '/fs/delete?path=' + ROOT_ENCODED + '%2Finbox%2Fw1.json',
            mock.requests[1].getEndpoint()
        );
        String text = savedText(a.Id);
        Assert.isTrue(text.contains('did not finish the job after 5 polls'), text);
    }

    @IsTest
    static void retryableErrorPollsAgain() {
        SpritesHttpMock.install().enqueue(503, '{"error":"busy"}');
        Test.startTest();
        SpritesWorkerJob next = new SpritesWorkerJob(spec(null), 2).runStep();
        Test.stopTest();

        Assert.areEqual(3, next.pollCount);
    }

    @IsTest
    static void executeEnqueuesTheNextPollWithADelay() {
        SpritesHttpMock.install().enqueue(404, '{"error":"not found"}');
        new SpritesWorkerJob(spec(null), 1).execute(null);

        Assert.areEqual(1, Limits.getQueueableJobs());
    }

    @IsTest
    static void constructorChecksTheSpec() {
        Map<String, SpritesOffloadSpec> bad = new Map<String, SpritesOffloadSpec>{
            'withSprite' => new SpritesOffloadSpec(
                'w1',
                new List<String>{ 'count.sh' },
                'o',
                'SpritesSaveAsFileHandler'
            ),
            'task' => new SpritesOffloadSpec('w1', new List<String>{ '../x' }, 'o', 'SpritesSaveAsFileHandler')
                .withSprite('worker-1'),
            'jobId' => new SpritesOffloadSpec('W1', new List<String>{ 'count.sh' }, 'o', 'SpritesSaveAsFileHandler')
                .withSprite('worker-1')
        };
        for (String expected : bad.keySet()) {
            try {
                new SpritesWorkerJob(bad.get(expected));
                Assert.fail('Expected SpritesException for ' + expected);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains(expected), e.getMessage());
            }
        }
    }

    @IsTest
    static void constructorSetsTheWorkerJobFolder() {
        SpritesOffloadSpec value = spec(null);
        new SpritesWorkerJob(value);
        Assert.areEqual(ROOT + '/jobs/w1', value.getWorkDir());
    }

    @IsTest
    static void timeoutFitsInThePollTime() {
        Assert.areEqual(30, SpritesWorkerProtocol.timeoutSeconds(spec(null).withPolling(1, 1)));
        Assert.areEqual(570, SpritesWorkerProtocol.timeoutSeconds(spec(null)));
        Assert.areEqual(604800, SpritesWorkerProtocol.timeoutSeconds(spec(null).withPolling(10, 100000)));
    }
}
