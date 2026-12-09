@IsTest
private class SpritesServiceApiTest {
    private static final String SERVICES_URL = SpritesHttpMock.TEST_BASE_URL + '/v1/sprites/s1/services';
    private static final String NDJSON = 'application/x-ndjson';
    private static final String SERVICE_JSON =
        '{"name":"web","cmd":"python","args":["-m","http.server"],"dir":"/app","env":{"PORT":"8080"},' +
        '"http_port":8080,"needs":["db"],"state":{"name":"web","status":"running","pid":77,"restart_count":1,' +
        '"started_at":"2026-01-09T10:20:30Z","next_restart_at":"2026-01-09T10:25:30Z","error":null}}';

    @IsTest
    static void listServicesMapsState() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '[' + SERVICE_JSON + ']');
        Test.startTest();
        List<SpritesServiceModels.Service> items = SpritesHttpMock.client().services().listServices('s1');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(SERVICES_URL, mock.lastRequest().getEndpoint());
        Assert.areEqual(1, items.size());
        SpritesServiceModels.Service svc = items[0];
        Assert.areEqual('web', svc.name);
        Assert.areEqual('python', svc.cmd);
        Assert.areEqual(new List<String>{ '-m', 'http.server' }, svc.args);
        Assert.areEqual('/app', svc.dir);
        Assert.areEqual('8080', svc.env.get('PORT'));
        Assert.areEqual(8080, svc.httpPort);
        Assert.areEqual(new List<String>{ 'db' }, svc.needs);
        Assert.areEqual(SpritesServiceModels.STATUS_RUNNING, svc.state.status);
        Assert.areEqual(77, svc.state.pid);
        Assert.areEqual(1, svc.state.restartCount);
        Assert.areEqual('web', svc.state.name);
        Assert.isNull(svc.state.error);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30), svc.state.startedAt);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 25, 30), svc.state.nextRestartAt);
    }

    @IsTest
    static void getServiceWithoutState() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"name":"web","cmd":"run","args":null,"needs":null}');
        Test.startTest();
        SpritesServiceModels.Service svc = SpritesHttpMock.client().services().getService('s1', 'web');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(SERVICES_URL + '/web', mock.lastRequest().getEndpoint());
        Assert.isNull(svc.state);
        Assert.isNull(svc.args);
    }

    @IsTest
    static void createServiceStreamsStart() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"type":"started","timestamp":1767954030000}\n{"type":"stdout","data":"listening","timestamp":1767954031000}\n' +
                '{"type":"complete","timestamp":1767954035000,"log_files":{"stdout":"/var/log/web.out"}}',
                NDJSON
            );
        SpritesServiceModels.ServiceRequest req = new SpritesServiceModels.ServiceRequest('python')
            .withArgs(new List<String>{ '-m', 'http.server' })
            .withDir('/app')
            .withEnv('PORT', '8080')
            .withHttpPort(8080)
            .withNeeds(new List<String>{ 'db' });
        Test.startTest();
        SpritesServiceModels.ServiceStartResult result = SpritesHttpMock.client()
            .services()
            .createService('s1', 'web', req, '10s');
        Test.stopTest();
        HttpRequest sent = mock.lastRequest();
        Assert.areEqual('PUT', sent.getMethod());
        Assert.areEqual(SERVICES_URL + '/web?duration=10s', sent.getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"cmd":"python","args":["-m","http.server"],"dir":"/app","env":{"PORT":"8080"},' +
                '"http_port":8080,"needs":["db"]}'
            ),
            mock.lastJsonBody()
        );
        Assert.isFalse(result.alreadyRunning);
        Assert.areEqual(3, result.events.size());
        Assert.areEqual('started', result.events[0].type);
        Assert.areEqual(1767954030000L, result.events[0].timestamp);
        Assert.areEqual('listening', result.events[1].data);
        Assert.areEqual('/var/log/web.out', result.events[2].logFiles.get('stdout'));
    }

    @IsTest
    static void createServiceAlreadyRunning() {
        SpritesHttpMock.install().enqueue(200, '{"name":"web","message":"already running"}', 'application/json');
        Test.startTest();
        SpritesServiceModels.ServiceStartResult result = SpritesHttpMock.client()
            .services()
            .createService('s1', 'web', new SpritesServiceModels.ServiceRequest('run'), null);
        Test.stopTest();
        Assert.isTrue(result.alreadyRunning);
        Assert.areEqual('already running', result.message);
        Assert.areEqual('web', result.name);
        Assert.areEqual(0, result.events.size());
    }

    @IsTest
    static void serviceModelsToStringHideEnv() {
        SpritesServiceModels.ServiceRequest req = new SpritesServiceModels.ServiceRequest('run')
            .withEnv('TOKEN', 'secret-1');
        SpritesServiceModels.Service svc = new SpritesServiceModels.Service(
            (Map<String, Object>) JSON.deserializeUntyped('{"name":"web","cmd":"run","env":{"TOKEN":"secret-2"}}')
        );
        for (String text : new List<String>{ req.toString(), svc.toString() }) {
            Assert.isFalse(text.contains('secret'), text);
            Assert.isTrue(text.contains('TOKEN=***'), text);
            Assert.isTrue(text.contains('run'), text);
        }
    }

    @IsTest
    static void createServiceReadsNdjsonWithJsonContentType() {
        SpritesHttpMock.install()
            .enqueue(200, '{"type":"started","timestamp":1}\n{"type":"complete","timestamp":2}\n', 'application/json');
        Test.startTest();
        SpritesServiceModels.ServiceStartResult result = SpritesHttpMock.client()
            .services()
            .createService('s1', 'web', new SpritesServiceModels.ServiceRequest('run'), null);
        Test.stopTest();
        Assert.isFalse(result.alreadyRunning);
        Assert.areEqual(2, result.events.size());
        Assert.areEqual('complete', result.events[1].type);
    }

    @IsTest
    static void createServiceSingleEventWithJsonContentType() {
        SpritesHttpMock.install().enqueue(200, '{"type":"started","timestamp":1}', 'application/json');
        Test.startTest();
        SpritesServiceModels.ServiceStartResult result = SpritesHttpMock.client()
            .services()
            .createService('s1', 'web', new SpritesServiceModels.ServiceRequest('run'), null);
        Test.stopTest();
        Assert.isFalse(result.alreadyRunning);
        Assert.areEqual(1, result.events.size());
        Assert.areEqual('started', result.events[0].type);
    }

    @IsTest
    static void createServiceContentTypeWithCharset() {
        SpritesHttpMock.install()
            .enqueue(200, '{"type":"started","timestamp":1}', 'application/x-ndjson; charset=utf-8');
        Test.startTest();
        SpritesServiceModels.ServiceStartResult result = SpritesHttpMock.client()
            .services()
            .createService('s1', 'web', new SpritesServiceModels.ServiceRequest('run'), null);
        Test.stopTest();
        Assert.isFalse(result.alreadyRunning);
        Assert.areEqual(1, result.events.size());
    }

    @IsTest
    static void createServiceErrorEventThrows() {
        SpritesHttpMock.install().enqueue(200, '{"type":"error","data":"exec failed","timestamp":1}', NDJSON);
        Test.startTest();
        try {
            SpritesHttpMock.client()
                .services()
                .createService('s1', 'web', new SpritesServiceModels.ServiceRequest('run'), null);
            Assert.fail('Expected SpritesStreamException');
        } catch (SpritesStreamException e) {
            Assert.isTrue(e.getMessage().contains('exec failed'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void createServiceValidates() {
        for (
            SpritesServiceModels.ServiceRequest bad : new List<SpritesServiceModels.ServiceRequest>{
                null,
                new SpritesServiceModels.ServiceRequest(' ')
            }
        ) {
            try {
                SpritesHttpMock.client().services().createService('s1', 'web', bad, null);
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('cmd') || e.getMessage().contains('request'), e.getMessage());
            }
        }
    }

    @IsTest
    static void getServiceLogsKeepsErrorEvents() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"type":"stderr","data":"oops","timestamp":1}\n{"type":"exit","exit_code":1,"timestamp":2}\n' +
                '{"type":"error","data":"crashed","timestamp":3}',
                NDJSON
            );
        Test.startTest();
        List<SpritesServiceModels.ServiceEvent> events = SpritesHttpMock.client()
            .services()
            .getServiceLogs('s1', 'web', 100, '5s');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(SERVICES_URL + '/web/logs?lines=100&duration=5s', mock.lastRequest().getEndpoint());
        Assert.areEqual(3, events.size());
        Assert.areEqual(1, events[1].exitCode);
        Assert.areEqual('error', events[2].type);
    }

    @IsTest
    static void startStopRestart() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"type":"started","timestamp":1}', NDJSON)
            .enqueue(200, '{"type":"stopping","timestamp":2}\n{"type":"stopped","exit_code":0,"timestamp":3}', NDJSON)
            .enqueue(200, '{"type":"started","timestamp":4}', NDJSON);
        Test.startTest();
        List<SpritesServiceModels.ServiceEvent> started = SpritesHttpMock.client()
            .services()
            .startService('s1', 'web', '3s');
        List<SpritesServiceModels.ServiceEvent> stopped = SpritesHttpMock.client()
            .services()
            .stopService('s1', 'web', '20s');
        List<SpritesServiceModels.ServiceEvent> restarted = SpritesHttpMock.client()
            .services()
            .restartService('s1', 'web', null);
        Test.stopTest();
        Assert.areEqual('POST', mock.requests[0].getMethod());
        Assert.areEqual(SERVICES_URL + '/web/start?duration=3s', mock.requests[0].getEndpoint());
        Assert.areEqual(SERVICES_URL + '/web/stop?timeout=20s', mock.requests[1].getEndpoint());
        Assert.areEqual(SERVICES_URL + '/web/restart', mock.requests[2].getEndpoint());
        Assert.areEqual(1, started.size());
        Assert.areEqual(0, stopped[1].exitCode);
        Assert.areEqual('started', restarted[0].type);
    }

    @IsTest
    static void serviceNameIsRequired() {
        try {
            SpritesHttpMock.client().services().startService('s1', '', null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('service_name'), e.getMessage());
        }
    }
}
