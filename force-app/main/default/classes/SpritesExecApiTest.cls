@IsTest
private class SpritesExecApiTest {
    private static final String BASE = SpritesHttpMock.TEST_BASE_URL;

    private static Blob hex(String value) {
        return EncodingUtil.convertFromHex(value);
    }

    private static String hexOf(String text) {
        return EncodingUtil.convertToHex(Blob.valueOf(text));
    }

    @IsTest
    static void execCommandSendsQueryAndDecodesOutput() {
        Blob body = hex('01' + hexOf('hello\n') + '02' + hexOf('warn\n') + '0300');
        SpritesHttpMock mock = SpritesHttpMock.install().enqueueBlob(200, body, 'application/octet-stream');
        SpritesExecModels.ExecRequest req = new SpritesExecModels.ExecRequest(new List<String>{ 'ls', '-la' })
            .withEnv('A', '1 2')
            .withDir('/tmp');
        Test.startTest();
        SpritesExecModels.ExecResult result = SpritesHttpMock.client().exec().execCommand('s1', req);
        Test.stopTest();
        HttpRequest sent = mock.lastRequest();
        Assert.areEqual('POST', sent.getMethod());
        Assert.areEqual(BASE + '/v1/sprites/s1/exec?cmd=ls&cmd=-la&env=A%3D1%202&dir=%2Ftmp', sent.getEndpoint());
        Assert.areEqual('application/octet-stream', sent.getHeader('Accept'));
        Assert.areEqual('', sent.getBody());
        Assert.areEqual(0, result.getExitCode());
        Assert.isTrue(result.isSuccess());
        Assert.areEqual('hello\n', result.getStdout());
        Assert.areEqual('warn\n', result.getStderr());
        Assert.areEqual(body, result.getRawOutput());
    }

    @IsTest
    static void execCommandSendsStdinAndPath() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueueBlob(200, hex('0300'), 'application/octet-stream');
        Blob input = Blob.valueOf('echo hi\n');
        SpritesExecModels.ExecRequest req = new SpritesExecModels.ExecRequest(null)
            .withPath('/bin/sh')
            .withStdin(input);
        Test.startTest();
        SpritesHttpMock.client().exec().execCommand('s1', req);
        Test.stopTest();
        HttpRequest sent = mock.lastRequest();
        Assert.areEqual('POST', sent.getMethod());
        Assert.areEqual(BASE + '/v1/sprites/s1/exec?path=%2Fbin%2Fsh&stdin=true', sent.getEndpoint());
        Assert.areEqual(input, sent.getBodyAsBlob());
        Assert.areEqual('application/octet-stream', sent.getHeader('Content-Type'));
    }

    @IsTest
    static void execCommandValidates() {
        try {
            SpritesHttpMock.client().exec().execCommand('s1', null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('request'), e.getMessage());
        }
        for (String badKey : new List<String>{ null, ' ', 'A=B' }) {
            try {
                new SpritesExecModels.ExecRequest(null).withEnv(badKey, 'v');
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('env'), e.getMessage());
            }
        }
    }

    @IsTest
    static void execRequestToStringHidesSecrets() {
        SpritesExecModels.ExecRequest req = new SpritesExecModels.ExecRequest(new List<String>{ 'env' })
            .withEnv('API_KEY', 'secret-1')
            .withStdin(Blob.valueOf('secret-2'));
        String text = req.toString();
        Assert.isFalse(text.contains('secret-1'), text);
        Assert.isFalse(text.contains('secret-2'), text);
        Assert.isTrue(text.contains('API_KEY=***'), text);
        Assert.isTrue(text.contains('env'), text);
        req.env = null;
        Assert.isTrue(req.toString().contains('env=()'), req.toString());
    }

    @IsTest
    static void decodeNonZeroExit() {
        SpritesExecModels.ExecResult result = new SpritesExecModels.ExecResult(hex('02' + hexOf('not found') + '037f'));
        Assert.areEqual(127, result.getExitCode());
        Assert.isFalse(result.isSuccess());
        Assert.areEqual('', result.getStdout());
        Assert.areEqual('not found', result.getStderr());
    }

    @IsTest
    static void decodeHighExitCode() {
        Assert.areEqual(255, new SpritesExecModels.ExecResult(hex('03ff')).getExitCode());
    }

    @IsTest
    static void decodeMissingExitFrame() {
        SpritesExecModels.ExecResult result = new SpritesExecModels.ExecResult(hex('01' + hexOf('partial')));
        Assert.isNull(result.getExitCode());
        Assert.isFalse(result.isSuccess());
        Assert.areEqual('partial', result.getStdout());
    }

    @IsTest
    static void decodeEmptyBody() {
        for (Blob body : new List<Blob>{ null, Blob.valueOf('') }) {
            SpritesExecModels.ExecResult result = new SpritesExecModels.ExecResult(body);
            Assert.isNull(result.getExitCode());
            Assert.areEqual('', result.getStdout());
            Assert.areEqual('', result.getStderr());
        }
    }

    @IsTest
    static void decodeInterleavedFrames() {
        SpritesExecModels.ExecResult result = new SpritesExecModels.ExecResult(
            hex('01' + hexOf('a') + '01' + hexOf('b') + '02' + hexOf('c') + '01' + hexOf('d') + '0300')
        );
        Assert.areEqual('abd', result.getStdout());
        Assert.areEqual('c', result.getStderr());
        Assert.areEqual(0, result.getExitCode());
    }

    @IsTest
    static void decodeIgnoresOddAlignedMarkers() {
        // Byte 0x10 then 0x20 gives hex '1020'. The text '02' at an odd hex index is not a marker.
        SpritesExecModels.ExecResult result = new SpritesExecModels.ExecResult(hex('011020' + '0300'));
        Assert.areEqual(EncodingUtil.convertFromHex('1020'), result.getStdoutBlob());
        Assert.areEqual(0, result.getStderrBlob().size());
    }

    @IsTest
    static void decodeUnknownFrameTypeThrows() {
        SpritesExecModels.ExecResult result = new SpritesExecModels.ExecResult(hex('05ff0300'));
        Assert.areEqual(hex('05ff0300'), result.getRawOutput());
        try {
            result.getExitCode();
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('0x05'), e.getMessage());
        }
    }

    @IsTest
    static void decodeInvalidUtf8GivesNullText() {
        SpritesExecModels.ExecResult result = new SpritesExecModels.ExecResult(hex('01fffe0300'));
        Assert.isNull(result.getStdout());
        Assert.areEqual(hex('fffe'), result.getStdoutBlob());
    }

    @IsTest
    static void listExecSessionsMaps() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"count":1,"sessions":[{"id":"sess1","command":"sleep 100","created":"2026-01-09T10:20:30Z",' +
                    '"is_active":true,"tty":false,"workdir":"/home/sprite","bytes_per_second":1.5,' +
                    '"last_activity":"2026-01-09T10:21:30Z"}]}'
            );
        Test.startTest();
        SpritesExecModels.ExecSessionList sessionList = SpritesHttpMock.client().exec().listExecSessions('s1');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites/s1/exec', mock.lastRequest().getEndpoint());
        Assert.areEqual(1, sessionList.count);
        Assert.isNull(sessionList.error);
        SpritesExecModels.ExecSession s = sessionList.sessions[0];
        Assert.areEqual('sess1', s.id);
        Assert.areEqual('sleep 100', s.command);
        Assert.isTrue(s.isActive);
        Assert.isFalse(s.tty);
        Assert.areEqual('/home/sprite', s.workdir);
        Assert.areEqual(1.5, s.bytesPerSecond);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30), s.created);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 21, 30), s.lastActivity);
    }

    @IsTest
    static void listExecSessionsWithManagerError() {
        SpritesHttpMock.install().enqueue(200, '{"count":0,"sessions":null,"error":"manager unavailable"}');
        Test.startTest();
        SpritesExecModels.ExecSessionList sessionList = SpritesHttpMock.client().exec().listExecSessions('s1');
        Test.stopTest();
        Assert.areEqual('manager unavailable', sessionList.error);
        Assert.areEqual(0, sessionList.sessions.size());
    }

    @IsTest
    static void killExecSessionSendsSignal() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"type":"signal","signal":"SIGTERM","pid":42,"message":"sent"}\n{"type":"complete","exit_code":143}',
                'application/x-ndjson'
            );
        Test.startTest();
        List<SpritesExecModels.ExecKillEvent> events = SpritesHttpMock.client()
            .exec()
            .killExecSession('s1', 'sess1', 'SIGTERM', '10s');
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(
            BASE + '/v1/sprites/s1/exec/sess1/kill?signal=SIGTERM&timeout=10s',
            mock.lastRequest().getEndpoint()
        );
        Assert.areEqual(2, events.size());
        Assert.areEqual('signal', events[0].type);
        Assert.areEqual('SIGTERM', events[0].signal);
        Assert.areEqual(42, events[0].pid);
        Assert.areEqual('sent', events[0].message);
        Assert.areEqual(143, events[1].exitCode);
    }

    @IsTest
    static void killExecSessionErrorThrows() {
        SpritesHttpMock.install().enqueue(200, '{"type":"error","message":"no such session"}', 'application/x-ndjson');
        Test.startTest();
        try {
            SpritesHttpMock.client().exec().killExecSession('s1', 'sess1', null, null);
            Assert.fail('Expected SpritesStreamException');
        } catch (SpritesStreamException e) {
            Assert.isTrue(e.getMessage().contains('no such session'), e.getMessage());
        }
        Test.stopTest();
    }
}
