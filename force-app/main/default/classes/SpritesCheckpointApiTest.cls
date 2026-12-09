@IsTest
private class SpritesCheckpointApiTest {
    private static final String BASE = SpritesHttpMock.TEST_BASE_URL;
    private static final String NDJSON = 'application/x-ndjson';

    @IsTest
    static void createCheckpointParsesEvents() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"type":"info","data":"Creating checkpoint","time":"2026-01-09T10:20:30Z"}\n' +
                    '{"type":"keepalive","time":"2026-01-09T10:20:31Z"}\n' +
                    '{"type":"complete","data":"Checkpoint v3 created","time":"2026-01-09T10:20:32Z"}\n',
                NDJSON
            );
        Test.startTest();
        SpritesCheckpointModels.CheckpointResult result = SpritesHttpMock.client()
            .checkpoints()
            .createCheckpoint('s1', 'before deploy');
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites/s1/checkpoint', mock.lastRequest().getEndpoint());
        Assert.areEqual(NDJSON, mock.lastRequest().getHeader('Accept'));
        Assert.areEqual(JSON.deserializeUntyped('{"comment":"before deploy"}'), mock.lastJsonBody());
        Assert.areEqual(2, result.events.size());
        Assert.areEqual('info', result.events[0].type);
        Assert.areEqual('Creating checkpoint', result.events[0].data);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30), result.events[0].eventTime);
        Assert.isTrue(result.isComplete());
        Assert.areEqual('Checkpoint v3 created', result.getCompleteMessage());
    }

    @IsTest
    static void createCheckpointWithoutComment() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"type":"info","data":"x"}', NDJSON);
        Test.startTest();
        SpritesCheckpointModels.CheckpointResult result = SpritesHttpMock.client()
            .checkpoints()
            .createCheckpoint('s1', null);
        Test.stopTest();
        Assert.areEqual('{}', mock.lastRequest().getBody());
        Assert.isFalse(result.isComplete());
        Assert.isNull(result.getCompleteMessage());
    }

    @IsTest
    static void createCheckpointErrorEventThrows() {
        SpritesHttpMock.install()
            .enqueue(
                200,
                '{"type":"error","error":"quota exceeded","code":"quota","time":"2026-01-09T10:20:30Z"}',
                NDJSON
            );
        Test.startTest();
        try {
            SpritesHttpMock.client().checkpoints().createCheckpoint('s1', null);
            Assert.fail('Expected SpritesStreamException');
        } catch (SpritesStreamException e) {
            Assert.areEqual('quota', e.errorCode);
        }
        Test.stopTest();
    }

    @IsTest
    static void listCheckpointsSendsFlagsAndMaps() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '[{"id":"v2","create_time":"2026-01-09T10:20:30Z","is_auto":false,"comment":"c","health":"",' +
                    '"source_id":"v1"},{"id":"v1","create_time":"2026-01-08T10:20:30Z","is_auto":true,' +
                    '"health":"mount_failed"}]'
            );
        SpritesCheckpointModels.ListCheckpointsRequest req = new SpritesCheckpointModels.ListCheckpointsRequest();
        req.includeAuto = true;
        req.includeUnhealthy = false;
        Test.startTest();
        List<SpritesCheckpointModels.Checkpoint> items = SpritesHttpMock.client()
            .checkpoints()
            .listCheckpoints('s1', req);
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(
            BASE + '/v1/sprites/s1/checkpoints?includeAuto=true&includeUnhealthy=false',
            mock.lastRequest().getEndpoint()
        );
        Assert.areEqual(2, items.size());
        Assert.areEqual('v2', items[0].id);
        Assert.areEqual('c', items[0].comment);
        Assert.areEqual('v1', items[0].sourceId);
        Assert.isFalse(items[0].isAuto);
        Assert.isTrue(items[0].isHealthy());
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30), items[0].createTime);
        Assert.isTrue(items[1].isAuto);
        Assert.isFalse(items[1].isHealthy());
    }

    @IsTest
    static void listCheckpointsNullIsEmpty() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, 'null');
        Test.startTest();
        List<SpritesCheckpointModels.Checkpoint> items = SpritesHttpMock.client()
            .checkpoints()
            .listCheckpoints('s1', null);
        Test.stopTest();
        Assert.areEqual(0, items.size());
        Assert.areEqual(BASE + '/v1/sprites/s1/checkpoints', mock.lastRequest().getEndpoint());
    }

    @IsTest
    static void findCheckpointsByHistoryReadsLines() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, 'v3\r\nv4\n\n', 'text/plain');
        Test.startTest();
        List<String> ids = SpritesHttpMock.client().checkpoints().findCheckpointsByHistory('s1', 'v2');
        Test.stopTest();
        Assert.areEqual(BASE + '/v1/sprites/s1/checkpoints?history=v2', mock.lastRequest().getEndpoint());
        Assert.areEqual('text/plain', mock.lastRequest().getHeader('Accept'));
        Assert.areEqual(new List<String>{ 'v3', 'v4' }, ids);
    }

    @IsTest
    static void findCheckpointsByHistoryValidates() {
        try {
            SpritesHttpMock.client().checkpoints().findCheckpointsByHistory('s1', ' ');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('history'), e.getMessage());
        }
    }

    @IsTest
    static void getCheckpointMapsHistory() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"id":"v2","create_time":"2026-01-09T10:20:30Z","is_auto":false,"history":["v1","v0"]}');
        Test.startTest();
        SpritesCheckpointModels.Checkpoint cp = SpritesHttpMock.client().checkpoints().getCheckpoint('s1', 'v2');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites/s1/checkpoints/v2', mock.lastRequest().getEndpoint());
        Assert.areEqual(new List<String>{ 'v1', 'v0' }, cp.history);
        Assert.isTrue(cp.isHealthy());
    }

    @IsTest
    static void restoreCheckpointPosts() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"type":"complete","data":"Restored","time":"2026-01-09T10:20:30Z"}', NDJSON);
        Test.startTest();
        SpritesCheckpointModels.CheckpointResult result = SpritesHttpMock.client()
            .checkpoints()
            .restoreCheckpoint('s1', 'v1');
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites/s1/checkpoints/v1/restore', mock.lastRequest().getEndpoint());
        Assert.areEqual('Restored', result.getCompleteMessage());
    }

    @IsTest
    static void restoreCheckpointValidatesId() {
        try {
            SpritesHttpMock.client().checkpoints().restoreCheckpoint('s1', null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('checkpoint_id'), e.getMessage());
        }
    }
}
