@IsTest
private class SpritesWorkerTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/worker-1';
    private static final String ROOT_ENCODED = '%2Fvar%2Ftmp%2Fsalesforce-worker';

    private static Map<String, Blob> tasks() {
        return new Map<String, Blob>{ 'count.sh' => Blob.valueOf('wc -l "$1" > "$2"') };
    }

    @IsTest
    static void installCreatesSpriteWritesFilesAndStartsService() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, '{"error":"sprite not found"}')
            .enqueue(201, '{"id":"spr_1","name":"worker-1"}')
            .enqueue(200, '{"path":"/var/tmp/salesforce-worker/bin/worker.py","size":100}')
            .enqueue(200, '{"path":"/var/tmp/salesforce-worker/tasks/count.sh","size":20}')
            .enqueue(200, '{"path":"/var/tmp/salesforce-worker","mode":"777"}')
            .enqueue(200, '{"type":"started","timestamp":1}\n', 'application/x-ndjson');
        Test.startTest();
        String outcome = SpritesWorker.install('worker-1', tasks());
        Test.stopTest();

        Assert.areEqual(SpritesWorker.INSTALL_STARTED, outcome);
        Assert.areEqual(6, mock.requests.size());
        Assert.areEqual('POST', mock.requests[1].getMethod());
        Map<String, Object> created = (Map<String, Object>) JSON.deserializeUntyped(mock.requests[1].getBody());
        Assert.areEqual(new List<Object>{ SpritesOffloadSteps.SPRITE_LABEL }, created.get('labels'));

        HttpRequest script = mock.requests[2];
        Assert.areEqual('PUT', script.getMethod());
        Assert.isTrue(
            script.getEndpoint().startsWith(BASE + '/fs/write?path=' + ROOT_ENCODED + '%2Fbin%2Fworker.py'),
            script.getEndpoint()
        );
        Assert.isTrue(script.getBodyAsBlob().toString().contains('class Worker'));
        HttpRequest task = mock.requests[3];
        Assert.isTrue(
            task.getEndpoint().startsWith(BASE + '/fs/write?path=' + ROOT_ENCODED + '%2Ftasks%2Fcount.sh'),
            task.getEndpoint()
        );
        Assert.areEqual('wc -l "$1" > "$2"', task.getBodyAsBlob().toString());

        // The file system API and the service can use different Linux users. Both must write in the folders.
        HttpRequest chmod = mock.requests[4];
        Assert.areEqual('POST', chmod.getMethod());
        Assert.areEqual(BASE + '/fs/chmod', chmod.getEndpoint());
        Assert.areEqual(
            new Map<String, Object>{ 'path' => '/var/tmp/salesforce-worker', 'mode' => '777', 'recursive' => true },
            JSON.deserializeUntyped(chmod.getBody())
        );

        HttpRequest service = mock.lastRequest();
        Assert.areEqual('PUT', service.getMethod());
        Assert.areEqual(BASE + '/services/salesforce-worker?duration=1s', service.getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"cmd":"python3","args":["/var/tmp/salesforce-worker/bin/worker.py","/var/tmp/salesforce-worker",' +
                '"--max-parallel","2"],"dir":"/var/tmp/salesforce-worker"}'
            ),
            JSON.deserializeUntyped(service.getBody())
        );
    }

    @IsTest
    static void installRestartsARunningWorker() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"id":"spr_1","name":"worker-1"}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","mode":"777"}')
            .enqueue(200, '{"name":"salesforce-worker","message":"already running"}', 'application/json')
            .enqueue(200, '{"type":"restarted","timestamp":2}\n', 'application/x-ndjson');
        Test.startTest();
        String outcome = SpritesWorker.install(SpritesHttpMock.client(), 'worker-1', tasks(), 4);
        Test.stopTest();

        Assert.areEqual(SpritesWorker.INSTALL_RESTARTED, outcome);
        Assert.areEqual(6, mock.requests.size());
        Map<String, Object> service = (Map<String, Object>) JSON.deserializeUntyped(mock.requests[4].getBody());
        Assert.areEqual('4', ((List<Object>) service.get('args'))[3]);
        HttpRequest restart = mock.lastRequest();
        Assert.areEqual('POST', restart.getMethod());
        Assert.areEqual(
            SpritesHttpMock.TEST_BASE_URL + '/v1/sprites/worker-1/services/salesforce-worker/restart?duration=1s',
            restart.getEndpoint()
        );
    }

    @IsTest
    static void installReplacesAWorkerWithAnotherCommand() {
        // The API returns 409 when the service runs with another command, for example another maxParallel.
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"id":"spr_1","name":"worker-1"}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","mode":"777"}')
            .enqueue(409, '{"error":"service runs another command"}')
            .enqueue(200, '{"type":"stopped","timestamp":2}\n', 'application/x-ndjson')
            .enqueue(200, '{"type":"started","timestamp":3}\n', 'application/x-ndjson');
        Test.startTest();
        String outcome = SpritesWorker.install(SpritesHttpMock.client(), 'worker-1', tasks(), 3);
        Test.stopTest();

        Assert.areEqual(SpritesWorker.INSTALL_RESTARTED, outcome);
        Assert.areEqual(7, mock.requests.size());
        Assert.areEqual('POST', mock.requests[5].getMethod());
        Assert.isTrue(
            mock.requests[5]
                .getEndpoint()
                .startsWith(SpritesHttpMock.TEST_BASE_URL + '/v1/sprites/worker-1/services/salesforce-worker/stop'),
            mock.requests[5].getEndpoint()
        );
        Assert.areEqual('PUT', mock.lastRequest().getMethod());
        Assert.areEqual(mock.requests[4].getBody(), mock.lastRequest().getBody());
    }

    @IsTest
    static void installChecksArgumentsBeforeTheCallout() {
        SpritesHttpMock mock = SpritesHttpMock.install();
        List<Map<String, Blob>> badTasks = new List<Map<String, Blob>>{
            null,
            new Map<String, Blob>(),
            new Map<String, Blob>{ '../x.sh' => Blob.valueOf('x') },
            new Map<String, Blob>{ 'ok.sh' => null }
        };
        for (Map<String, Blob> bad : badTasks) {
            try {
                SpritesWorker.install('worker-1', bad);
                Assert.fail('Expected SpritesException for ' + bad);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('task'), e.getMessage());
            }
        }
        try {
            SpritesWorker.install(SpritesHttpMock.client(), 'worker-1', tasks(), 0);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('maxParallel'), e.getMessage());
        }
        try {
            SpritesWorker.install(' ', tasks());
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('spriteName'), e.getMessage());
        }
        Assert.areEqual(0, mock.requests.size());
    }

    @IsTest
    static void taskNames() {
        for (String good : new List<String>{ 'forecast.py', 'Run_2.sh', 'bin-tool' }) {
            SpritesWorker.checkTaskName(good);
        }
        for (String bad : new List<String>{ null, '', '.hidden', '../x', 'a/b', 'a b', 'x'.repeat(65) }) {
            try {
                SpritesWorker.checkTaskName(bad);
                Assert.fail('Expected SpritesException for ' + bad);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('task'), e.getMessage());
            }
        }
    }

    @IsTest
    static void isRunningReadsTheServiceState() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"name":"salesforce-worker","cmd":"python3","state":{"status":"running"}}')
            .enqueue(200, '{"name":"salesforce-worker","cmd":"python3","state":{"status":"stopped"}}')
            .enqueue(404, '{"error":"service not found"}');
        SpritesClient client = SpritesHttpMock.client();

        Assert.isTrue(SpritesWorker.isRunning(client, 'worker-1'));
        Assert.isFalse(SpritesWorker.isRunning(client, 'worker-1'));
        Assert.isFalse(SpritesWorker.isRunning(client, 'worker-1'));
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual(
            SpritesHttpMock.TEST_BASE_URL + '/v1/sprites/worker-1/services/salesforce-worker',
            mock.requests[0].getEndpoint()
        );
    }

    @IsTest
    static void isRunningRethrowsOtherErrors() {
        SpritesHttpMock.install().enqueue(500, '{"error":"internal"}');
        try {
            SpritesWorker.isRunning(SpritesHttpMock.client(), 'worker-1');
            Assert.fail('Expected SpritesApiException');
        } catch (SpritesApiException e) {
            Assert.areEqual(500, e.statusCode);
        }
    }
}
