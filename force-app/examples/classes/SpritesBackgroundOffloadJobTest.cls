@IsTest
private class SpritesBackgroundOffloadJobTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/sf-bg1';
    private static final String WORK = '/tmp/salesforce-jobs/bg1';
    private static final String WORK_ENCODED = '%2Ftmp%2Fsalesforce-jobs%2Fbg1';

    private static Account account() {
        Account a = new Account(Name = 'Acme');
        insert a;
        return a;
    }

    private static SpritesOffloadSpec spec(Id recordId) {
        return new SpritesOffloadSpec(
                'bg1',
                new List<String>{ 'python3', 'main.py' },
                'result.json',
                'SpritesSaveAsFileHandler'
            )
            .withInput('main.py', Blob.valueOf('print(1)'))
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, recordId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Result')
            .withPolling(1, 3);
    }

    private static String listing(Boolean done) {
        String entries = '{"name":"main.py","path":"' + WORK + '/main.py","type":"file","isDir":false,"size":8}';
        if (done) {
            entries += ',{"name":".done","path":"' + WORK + '/.done","type":"file","isDir":false,"size":0}';
        }
        return '{"path":"' + WORK + '","count":2,"entries":[' + entries + ']}';
    }

    private static String service(String status, String error) {
        return '{"name":"sf-bg1","cmd":"sh","args":[],"needs":[],"state":{"name":"sf-bg1","status":"' +
            status +
            '","error":' +
            (error == null ? 'null' : '"' + error + '"') +
            '}}';
    }

    private static HttpRequest find(SpritesHttpMock mock, String method, String endpointPart) {
        for (HttpRequest req : mock.requests) {
            if (req.getMethod() == method && req.getEndpoint().contains(endpointPart)) {
                return req;
            }
        }
        Assert.fail('No request ' + method + ' ' + endpointPart);
        return null;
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
    static void submitUploadsFilesStartsServiceAndChainsPoll() {
        SpritesBackgroundOffloadJob.chainedForTest = new List<SpritesBackgroundOffloadJob>();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"id":"spr_1","name":"sf-bg1"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"path":"' + WORK + '/main.py","size":8}')
            .enqueue(200, '{"path":"' + WORK + '/.sprites-runner.sh","size":200}')
            .enqueue(200, '{"type":"started","timestamp":1}\n', 'application/x-ndjson');
        Test.startTest();
        Id jobId = SpritesBackgroundOffloadJob.start(spec(null));
        Test.stopTest();

        Assert.isNotNull(jobId);
        Assert.areEqual(5, mock.requests.size());
        // The sprite exists, so the job first removes old files of the same job ID.
        Assert.areEqual('DELETE', mock.requests[1].getMethod());
        Assert.areEqual(BASE + '/fs/delete?path=' + WORK_ENCODED + '&recursive=true', mock.requests[1].getEndpoint());
        HttpRequest runner = find(mock, 'PUT', 'path=' + WORK_ENCODED + '%2F.sprites-runner.sh');
        String script = runner.getBodyAsBlob().toString();
        Assert.isTrue(script.contains('.done'), script);
        Assert.isTrue(script.contains('.exit_code'), script);
        find(mock, 'PUT', 'path=' + WORK_ENCODED + '%2Fmain.py');

        HttpRequest start = mock.lastRequest();
        Assert.areEqual('PUT', start.getMethod());
        Assert.areEqual(BASE + '/services/sf-bg1?duration=1s', start.getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"cmd":"sh","args":["' + WORK + '/.sprites-runner.sh","python3","main.py"],"dir":"' + WORK + '"}'
            ),
            JSON.deserializeUntyped(start.getBody())
        );

        Assert.areEqual(1, SpritesBackgroundOffloadJob.chainedForTest.size());
        Assert.areEqual(1, SpritesBackgroundOffloadJob.chainedForTest[0].pollCount);
        Assert.areEqual(0, SpritesBackgroundOffloadJob.chainedForTest[0].spec.inputFiles.size());
    }

    @IsTest
    static void pollNotDoneChainsNextPoll() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, listing(false))
            .enqueue(200, service('running', null));
        Test.startTest();
        SpritesBackgroundOffloadJob next = new SpritesBackgroundOffloadJob(spec(null), 1).runStep();
        Test.stopTest();

        Assert.areEqual(2, next.pollCount);
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual(BASE + '/fs/list?path=' + WORK_ENCODED, mock.requests[0].getEndpoint());
        Assert.areEqual(BASE + '/services/sf-bg1', mock.requests[1].getEndpoint());
    }

    @IsTest
    static void pollDoneReadsOutputCleansUpAndSavesFile() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, listing(true))
            .enqueueBlob(200, Blob.valueOf('0\n'), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('{"p50":10}'), 'application/octet-stream')
            .enqueue(204, '');
        Test.startTest();
        SpritesBackgroundOffloadJob next = new SpritesBackgroundOffloadJob(spec(a.Id), 2).runStep();
        Test.stopTest();

        Assert.isNull(next);
        find(mock, 'GET', 'path=' + WORK_ENCODED + '%2F.exit_code');
        find(mock, 'GET', 'path=' + WORK_ENCODED + '%2Fresult.json');
        Assert.areEqual('DELETE', mock.lastRequest().getMethod());
        Assert.areEqual(BASE, mock.lastRequest().getEndpoint());
        Assert.areEqual('Result: {"p50":10}', savedText(a.Id));
    }

    @IsTest
    static void pollDoneWithErrorReportsStderr() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, listing(true))
            .enqueueBlob(200, Blob.valueOf('3'), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('Traceback: bad input'), 'application/octet-stream')
            .enqueue(204, '');
        Test.startTest();
        new SpritesBackgroundOffloadJob(spec(a.Id), 1).runStep();
        Test.stopTest();

        find(mock, 'GET', 'path=' + WORK_ENCODED + '%2F.stderr.log');
        String text = savedText(a.Id);
        Assert.isTrue(text.startsWith('Result (failed): '), text);
        Assert.isTrue(text.contains('exit code 3'), text);
        Assert.isTrue(text.contains('Traceback: bad input'), text);
    }

    @IsTest
    static void lastPollTimesOut() {
        Account a = account();
        SpritesHttpMock.install().enqueue(200, listing(false)).enqueue(200, service('running', null)).enqueue(204, '');
        Test.startTest();
        SpritesBackgroundOffloadJob next = new SpritesBackgroundOffloadJob(spec(a.Id), 3).runStep();
        Test.stopTest();

        Assert.isNull(next);
        String text = savedText(a.Id);
        Assert.isTrue(text.contains('did not finish after 3 polls'), text);
    }

    @IsTest
    static void failedServiceStopsPolling() {
        Account a = account();
        SpritesHttpMock.install()
            .enqueue(200, listing(false))
            .enqueue(200, service('failed', 'python3: not found'))
            .enqueue(204, '');
        Test.startTest();
        SpritesBackgroundOffloadJob next = new SpritesBackgroundOffloadJob(spec(a.Id), 1).runStep();
        Test.stopTest();

        Assert.isNull(next);
        String text = savedText(a.Id);
        Assert.isTrue(text.contains('python3: not found'), text);
    }

    @IsTest
    static void retryableErrorPollsAgain() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(503, '{"error":"busy"}');
        Test.startTest();
        SpritesBackgroundOffloadJob next = new SpritesBackgroundOffloadJob(spec(null), 1).runStep();
        Test.stopTest();

        Assert.areEqual(2, next.pollCount);
        Assert.areEqual(1, mock.requests.size());
    }

    @IsTest
    static void sharedSpriteStopsServiceAndDeletesWorkDir() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(403, '{"error":"forbidden","code":"forbidden_scope"}')
            .enqueue(200, '{"type":"stopped","timestamp":2}\n', 'application/x-ndjson')
            .enqueue(200, '{"count":1,"deleted":["' + WORK + '"]}');
        Test.startTest();
        SpritesBackgroundOffloadJob next = new SpritesBackgroundOffloadJob(
                spec(a.Id).withSprite('worker').keepSprite(),
                1
            )
            .runStep();
        Test.stopTest();

        Assert.isNull(next);
        Assert.areEqual(3, mock.requests.size());
        Assert.areEqual('POST', mock.requests[1].getMethod());
        Assert.isTrue(
            mock.requests[1].getEndpoint().startsWith('callout:Sprites/v1/sprites/worker/services/sf-bg1/stop'),
            mock.requests[1].getEndpoint()
        );
        Assert.areEqual('DELETE', mock.requests[2].getMethod());
        String text = savedText(a.Id);
        Assert.isTrue(text.contains('403'), text);
    }

    @IsTest
    static void submitFailsWhenServiceAlreadyRuns() {
        Account a = account();
        SpritesBackgroundOffloadJob.chainedForTest = new List<SpritesBackgroundOffloadJob>();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, '{"error":"sprite not found"}')
            .enqueue(201, '{"id":"spr_1","name":"sf-bg1"}')
            .enqueue(200, '{"path":"' + WORK + '/main.py","size":8}')
            .enqueue(200, '{"path":"' + WORK + '/.sprites-runner.sh","size":200}')
            .enqueue(200, '{"name":"sf-bg1","message":"service is already running"}', 'application/json')
            .enqueue(204, '');
        Test.startTest();
        new SpritesBackgroundOffloadJob(spec(a.Id)).execute(null);
        Test.stopTest();

        Assert.areEqual(0, SpritesBackgroundOffloadJob.chainedForTest.size());
        Assert.areEqual(6, mock.requests.size());
        Assert.areEqual('DELETE', mock.lastRequest().getMethod());
        Assert.areEqual(BASE, mock.lastRequest().getEndpoint());
        String text = savedText(a.Id);
        Assert.isTrue(text.contains('already runs'), text);
    }

    @IsTest
    static void pollReadsOnlyTheEndOfALargeStderr() {
        Account a = account();
        String entries =
            '{"name":".done","path":"' +
            WORK +
            '/.done","type":"file","isDir":false,"size":0},' +
            '{"name":".stderr.log","path":"' +
            WORK +
            '/.stderr.log","type":"file","isDir":false,"size":5000}';
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"path":"' + WORK + '","count":2,"entries":[' + entries + ']}')
            .enqueueBlob(200, Blob.valueOf('1'), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('MemoryError'), 'application/octet-stream')
            .enqueue(204, '');
        Test.startTest();
        new SpritesBackgroundOffloadJob(spec(a.Id), 1).runStep();
        Test.stopTest();

        HttpRequest stderr = find(mock, 'GET', 'path=' + WORK_ENCODED + '%2F.stderr.log');
        Assert.areEqual('bytes=1000-', stderr.getHeader('Range'));
        String text = savedText(a.Id);
        Assert.isTrue(text.contains('exit code 1'), text);
        Assert.isTrue(text.contains('MemoryError'), text);
    }

    @IsTest
    static void calloutErrorPollsAgain() {
        SpritesHttpMock.install().enqueueException(new CalloutException('Read timed out'));
        Test.startTest();
        SpritesBackgroundOffloadJob next = new SpritesBackgroundOffloadJob(spec(null), 1).runStep();
        Test.stopTest();

        Assert.areEqual(2, next.pollCount);
    }

    @IsTest
    static void onlyCalloutAndRetryableErrorsAreTemporary() {
        Assert.isTrue(
            SpritesBackgroundOffloadJob.isTemporary(
                new SpritesException('Sprites: callout failed (System.CalloutException): Read timed out')
            )
        );
        Assert.isFalse(SpritesBackgroundOffloadJob.isTemporary(new SpritesException('Sprites: field "size" is bad.')));
    }

    @IsTest
    static void executeEnqueuesTheNextPollWithADelay() {
        // No chainedForTest: execute takes the real enqueue path. The test does not run the queued job.
        SpritesHttpMock.install().enqueue(200, listing(false)).enqueue(200, service('running', null));
        new SpritesBackgroundOffloadJob(spec(null), 1).execute(null);

        Assert.areEqual(1, Limits.getQueueableJobs());
    }
}
