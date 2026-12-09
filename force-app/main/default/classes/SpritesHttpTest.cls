@IsTest
private class SpritesHttpTest {
    private static SpritesHttp http() {
        return new SpritesHttp(
            new SpritesConfig(SpritesHttpMock.TEST_BASE_URL)
                .withBearerToken(SpritesHttpMock.TEST_TOKEN)
                .withTimeout(5000)
        );
    }

    @IsTest
    static void sendBuildsHttpRequest() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"ok":true}');
        Test.startTest();
        Map<String, Object> result = http()
            .sendForObject(
                new SpritesRequest('POST', '/v1/sprites').jsonBody(new Map<String, Object>{ 'name' => 'x' })
            );
        Test.stopTest();
        HttpRequest req = mock.lastRequest();
        Assert.areEqual('POST', req.getMethod());
        Assert.areEqual('https://api.sprites.dev/v1/sprites', req.getEndpoint());
        Assert.areEqual('Bearer ' + SpritesHttpMock.TEST_TOKEN, req.getHeader('Authorization'));
        Assert.areEqual('application/json', req.getHeader('Accept'));
        Assert.areEqual('application/json', req.getHeader('Content-Type'));
        Assert.areEqual('{"name":"x"}', req.getBody());
        Assert.areEqual(true, result.get('ok'));
    }

    @IsTest
    static void namedCredentialSendsNoAuthorizationHeader() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(204, '');
        Test.startTest();
        new SpritesHttp(new SpritesConfig()).sendForNoContent(new SpritesRequest('DELETE', '/v1/sprites/x'));
        Test.stopTest();
        Assert.isNull(mock.lastRequest().getHeader('Authorization'));
        Assert.areEqual('callout:Sprites/v1/sprites/x', mock.lastRequest().getEndpoint());
    }

    @IsTest
    static void emptyPostSendsEmptyBody() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{}');
        Test.startTest();
        http().sendForObject(new SpritesRequest('POST', '/v1/x'));
        Test.stopTest();
        Assert.areEqual('', mock.lastRequest().getBody());
    }

    @IsTest
    static void blobBodyIsSent() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{}');
        Blob b = Blob.valueOf('raw');
        Test.startTest();
        http().sendForObject(new SpritesRequest('PUT', '/v1/x').blobBody(b, 'application/octet-stream'));
        Test.stopTest();
        Assert.areEqual(b, mock.lastRequest().getBodyAsBlob());
        Assert.areEqual('application/octet-stream', mock.lastRequest().getHeader('Content-Type'));
    }

    @IsTest
    static void non2xxThrowsApiException() {
        SpritesHttpMock.install().enqueue(404, '{"error":"sprite not found"}');
        Test.startTest();
        try {
            http().sendForObject(new SpritesRequest('GET', '/v1/sprites/x'));
            Assert.fail('Expected SpritesApiException');
        } catch (SpritesApiException e) {
            Assert.areEqual(404, e.statusCode);
            Assert.isTrue(e.getMessage().contains('sprite not found'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void calloutFailureIsWrapped() {
        SpritesHttpMock.install().enqueueException(new CalloutException('Read timed out'));
        Test.startTest();
        try {
            http().sendForObject(new SpritesRequest('GET', '/v1/sprites'));
            Assert.fail('Expected SpritesException');
        } catch (SpritesApiException e) {
            Assert.fail('Must not be an API exception');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('Read timed out'), e.getMessage());
            Assert.isTrue(e.getMessage().contains('CalloutException'), e.getMessage());
            Assert.isNull(e.getCause(), 'The cause can hold the full endpoint. The client must not chain it.');
        }
        Test.stopTest();
    }

    @IsTest
    static void calloutFailureHidesQuery() {
        SpritesHttpMock.install()
            .enqueueException(
                new CalloutException(
                    'Unauthorized endpoint. endpoint = https://api.sprites.dev/v1/sprites/s/exec?cmd=env&env=KEY%3Dsecret'
                )
            );
        Test.startTest();
        try {
            http().sendForObject(new SpritesRequest('GET', '/v1/sprites'));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isFalse(e.getMessage().contains('secret'), e.getMessage());
            Assert.isTrue(e.getMessage().contains('/v1/sprites/s/exec?***'), e.getMessage());
            Assert.isNull(e.getCause());
        }
        Test.stopTest();
    }

    @IsTest
    static void sendForArrayHandlesNull() {
        SpritesHttpMock.install().enqueue(200, 'null').enqueue(200, '[1,2]');
        Test.startTest();
        Assert.areEqual(0, http().sendForArray(new SpritesRequest('GET', '/a')).size());
        Assert.areEqual(2, http().sendForArray(new SpritesRequest('GET', '/b')).size());
        Test.stopTest();
    }

    @IsTest
    static void actionStreamThrowsOnErrorEvent() {
        SpritesHttpMock.install()
            .enqueue(
                200,
                '{"type":"info","data":"working"}\n{"type":"error","error":"disk full","code":"ENOSPC"}\n',
                'application/x-ndjson'
            );
        Test.startTest();
        try {
            http().sendForActionEvents(new SpritesRequest('POST', '/v1/sprites/x/checkpoint'));
            Assert.fail('Expected SpritesStreamException');
        } catch (SpritesStreamException e) {
            Assert.areEqual('ENOSPC', e.errorCode);
            Assert.areEqual(2, e.events.size());
            Assert.isTrue(e.getMessage().contains('disk full'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void streamErrorTextFallsBackToDataAndMessage() {
        SpritesHttpMock.install()
            .enqueue(200, '{"type":"error","data":"start failed"}', 'application/x-ndjson')
            .enqueue(200, '{"type":"error","message":"no such process"}', 'application/x-ndjson');
        Test.startTest();
        for (String expected : new List<String>{ 'start failed', 'no such process' }) {
            try {
                http().sendForActionEvents(new SpritesRequest('POST', '/x'));
                Assert.fail('Expected SpritesStreamException');
            } catch (SpritesStreamException e) {
                Assert.isTrue(e.getMessage().contains(expected), e.getMessage());
                Assert.isNull(e.errorCode);
            }
        }
        Test.stopTest();
    }

    @IsTest
    static void readStreamReturnsErrorEvents() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"type":"stdout","data":"a"}\n{"type":"error","data":"b"}', 'application/x-ndjson');
        Test.startTest();
        List<Map<String, Object>> events = http().sendForReadEvents(new SpritesRequest('GET', '/logs'));
        Test.stopTest();
        Assert.areEqual(2, events.size());
        Assert.areEqual('application/x-ndjson', mock.lastRequest().getHeader('Accept'));
    }

    @IsTest
    static void mockWithoutResponseFails() {
        SpritesHttpMock.install();
        Test.startTest();
        try {
            http().send(new SpritesRequest('GET', '/x'));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('No mock response'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void configIsExposed() {
        SpritesConfig config = new SpritesConfig();
        Assert.areEqual(config, new SpritesHttp(config).getConfig());
    }

    @IsTest
    static void nullConfigIsRejected() {
        try {
            new SpritesHttp(null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('config'), e.getMessage());
        }
    }
}
