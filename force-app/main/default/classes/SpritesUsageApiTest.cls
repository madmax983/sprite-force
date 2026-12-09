@IsTest
private class SpritesUsageApiTest {
    private static final String BASE = SpritesHttpMock.TEST_BASE_URL;
    private static final Datetime START = Datetime.newInstanceGmt(2026, 1, 1, 0, 0, 0);
    private static final Datetime FINISH = Datetime.newInstanceGmt(2026, 1, 2, 0, 0, 0);
    private static final String USAGE_JSON =
        '{"start":"2026-01-01T00:00:00Z","end":"2026-01-02T00:00:00Z","interval":"1h","partial":true,' +
        '"usage":[{"start":"2026-01-01T00:00:00Z","end":"2026-01-01T01:00:00Z","sprite_ref":"spr_1",' +
        '"cpu_time_sec":12.5,"hot_storage_byte_sec":1,"network_egress_bytes":2,"network_ingress_bytes":3,' +
        '"reserved_memory_byte_sec":4,"storage_byte_sec":5,"storage_delete_requests":6,"storage_egress_bytes":7,' +
        '"storage_ingress_bytes":8,"storage_read_requests":9,"storage_request_attempts":10,' +
        '"storage_write_requests":11,"suspend_storage_byte_sec":null,"last_recorded_at":"2026-01-01T00:59:00Z"}]}';

    @IsTest
    static void getUsageSendsQueryAndMaps() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, USAGE_JSON);
        SpritesUsageModels.UsageRequest req = new SpritesUsageModels.UsageRequest(START)
            .withEndTime(FINISH)
            .withInterval('1h')
            .withGroupBy(SpritesUsageModels.GROUP_BY_SPRITE);
        Test.startTest();
        SpritesUsageModels.UsageReport report = SpritesHttpMock.client().usage().getUsage(req);
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(
            BASE + '/v1/usage?start=2026-01-01T00%3A00%3A00Z&end=2026-01-02T00%3A00%3A00Z&interval=1h&group_by=sprite',
            mock.lastRequest().getEndpoint()
        );
        Assert.isTrue(
            String.isBlank(mock.lastRequest().getBody()),
            'The query carries the values. The body must be empty.'
        );
        Assert.areEqual(START, report.startTime);
        Assert.areEqual(FINISH, report.endTime);
        Assert.areEqual('1h', report.interval);
        Assert.isTrue(report.partial);
        SpritesUsageModels.UsageBucket b = report.buckets[0];
        Assert.areEqual('spr_1', b.spriteRef);
        Assert.areEqual(12.5, b.cpuTimeSec);
        Assert.areEqual(Decimal.valueOf(1), b.hotStorageByteSec);
        Assert.areEqual(Decimal.valueOf(2), b.networkEgressBytes);
        Assert.areEqual(Decimal.valueOf(3), b.networkIngressBytes);
        Assert.areEqual(Decimal.valueOf(4), b.reservedMemoryByteSec);
        Assert.areEqual(Decimal.valueOf(5), b.storageByteSec);
        Assert.areEqual(Decimal.valueOf(6), b.storageDeleteRequests);
        Assert.areEqual(Decimal.valueOf(7), b.storageEgressBytes);
        Assert.areEqual(Decimal.valueOf(8), b.storageIngressBytes);
        Assert.areEqual(Decimal.valueOf(9), b.storageReadRequests);
        Assert.areEqual(Decimal.valueOf(10), b.storageRequestAttempts);
        Assert.areEqual(Decimal.valueOf(11), b.storageWriteRequests);
        Assert.isNull(b.suspendStorageByteSec);
        Assert.areEqual(START, b.startTime);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 1, 1, 0, 0), b.endTime);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 1, 0, 59, 0), b.lastRecordedAt);
    }

    @IsTest
    static void getUsageRateLimitThrows() {
        SpritesHttpMock.install().enqueue(429, '{"error":"slow down","retry_after_seconds":7}');
        Test.startTest();
        try {
            SpritesHttpMock.client().usage().getUsage(new SpritesUsageModels.UsageRequest(START));
            Assert.fail('Expected SpritesApiException');
        } catch (SpritesApiException e) {
            Assert.areEqual(429, e.statusCode);
            Assert.areEqual(7, e.retryAfterSeconds);
            Assert.isTrue(e.isRetryable());
        }
        Test.stopTest();
    }

    @IsTest
    static void getUsageValidatesStart() {
        for (
            SpritesUsageModels.UsageRequest bad : new List<SpritesUsageModels.UsageRequest>{
                null,
                new SpritesUsageModels.UsageRequest(null)
            }
        ) {
            try {
                SpritesHttpMock.client().usage().getUsage(bad);
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('start') || e.getMessage().contains('request'), e.getMessage());
            }
        }
    }

    @IsTest
    static void getSpriteUsageIgnoresGroupBy() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, USAGE_JSON);
        SpritesUsageModels.UsageRequest req = new SpritesUsageModels.UsageRequest(START).withGroupBy('sprite');
        Test.startTest();
        SpritesHttpMock.client().usage().getSpriteUsage('spr_1', req);
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/usage/spr_1?start=2026-01-01T00%3A00%3A00Z', mock.lastRequest().getEndpoint());
        Assert.isTrue(
            String.isBlank(mock.lastRequest().getBody()),
            'The query carries the values. The body must be empty.'
        );
    }

    @IsTest
    static void listUsageSprites() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"start":"2026-01-01T00:00:00Z","end":"2026-01-02T00:00:00Z","sprite_refs":["spr_1","spr_2"]}'
            );
        Test.startTest();
        SpritesUsageModels.UsageSprites result = SpritesHttpMock.client().usage().listUsageSprites(START, FINISH);
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(
            BASE + '/v1/usage/filters/sprites?start=2026-01-01T00%3A00%3A00Z&end=2026-01-02T00%3A00%3A00Z',
            mock.lastRequest().getEndpoint()
        );
        Assert.isTrue(
            String.isBlank(mock.lastRequest().getBody()),
            'The query carries the values. The body must be empty.'
        );
        Assert.areEqual(new List<String>{ 'spr_1', 'spr_2' }, result.spriteRefs);
        Assert.areEqual(START, result.startTime);
        Assert.areEqual(FINISH, result.endTime);
    }

    @IsTest
    static void listUsageSpritesValidatesStart() {
        try {
            SpritesHttpMock.client().usage().listUsageSprites(null, null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('start'), e.getMessage());
        }
    }
}
