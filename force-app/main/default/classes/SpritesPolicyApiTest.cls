@IsTest
private class SpritesPolicyApiTest {
    private static final String POLICY_URL = SpritesHttpMock.TEST_BASE_URL + '/v1/sprites/s1/policy';

    @IsTest
    static void getNetworkPolicyMapsRules() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"rules":[{"action":"allow","domain":"*.github.com"},{"include":"defaults"}]}');
        Test.startTest();
        SpritesPolicyModels.NetworkPolicy policy = SpritesHttpMock.client().policies().getNetworkPolicy('s1');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(POLICY_URL + '/network', mock.lastRequest().getEndpoint());
        Assert.areEqual(2, policy.rules.size());
        Assert.areEqual('allow', policy.rules[0].action);
        Assert.areEqual('*.github.com', policy.rules[0].domain);
        Assert.areEqual('defaults', policy.rules[1].include);
    }

    @IsTest
    static void setNetworkPolicyPostsRules() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(204, '');
        SpritesPolicyModels.NetworkPolicy policy = new SpritesPolicyModels.NetworkPolicy()
            .addRule(SpritesPolicyModels.allowRule('*.github.com'))
            .addRule(SpritesPolicyModels.denyRule('evil.example'))
            .addRule(SpritesPolicyModels.presetRule('defaults'));
        Test.startTest();
        SpritesHttpMock.client().policies().setNetworkPolicy('s1', policy);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(POLICY_URL + '/network', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"rules":[{"action":"allow","domain":"*.github.com"},{"action":"deny","domain":"evil.example"},' +
                '{"include":"defaults"}]}'
            ),
            mock.lastJsonBody()
        );
    }

    @IsTest
    static void setNetworkPolicyEmptyRules() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(204, '');
        Test.startTest();
        SpritesHttpMock.client().policies().setNetworkPolicy('s1', new SpritesPolicyModels.NetworkPolicy());
        Test.stopTest();
        Assert.areEqual(JSON.deserializeUntyped('{"rules":[]}'), mock.lastJsonBody());
    }

    @IsTest
    static void setPoliciesValidate() {
        SpritesHttpMock mock = SpritesHttpMock.install();
        SpritesPolicyApi api = SpritesHttpMock.client().policies();
        try {
            api.setNetworkPolicy('s1', null);
            Assert.fail('Expected SpritesException for the network policy');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('policy'), e.getMessage());
        }
        try {
            api.setPrivilegesPolicy('s1', null);
            Assert.fail('Expected SpritesException for the privileges policy');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('policy'), e.getMessage());
        }
        try {
            api.setResourcesPolicy('s1', null);
            Assert.fail('Expected SpritesException for the resources policy');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('policy'), e.getMessage());
        }
        Assert.areEqual(0, mock.requests.size());
    }

    @IsTest
    static void setNetworkPolicyApiErrorThrows() {
        SpritesHttpMock.install()
            .enqueue(400, '{"error":"invalid rule","code":"invalid_policy","message":"Domain is not valid"}');
        Test.startTest();
        try {
            SpritesHttpMock.client()
                .policies()
                .setNetworkPolicy(
                    's1',
                    new SpritesPolicyModels.NetworkPolicy().addRule(SpritesPolicyModels.allowRule('bad domain'))
                );
            Assert.fail('Expected SpritesApiException');
        } catch (SpritesApiException e) {
            Assert.areEqual(400, e.statusCode);
            Assert.areEqual('invalid_policy', e.errorCode);
        }
        Test.stopTest();
    }

    @IsTest
    static void privilegesPolicyRoundTrip() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"profile":"minimal","noNewPrivileges":true,"devices":["/dev/fuse"]}')
            .enqueue(204, '')
            .enqueue(204, '');
        SpritesPolicyModels.PrivilegesPolicy desired = new SpritesPolicyModels.PrivilegesPolicy();
        desired.profile = SpritesPolicyModels.PROFILE_STANDARD;
        desired.noNewPrivileges = false;
        desired.devices = new List<String>{ '/dev/kvm' };
        Test.startTest();
        SpritesPolicyModels.PrivilegesPolicy current = SpritesHttpMock.client().policies().getPrivilegesPolicy('s1');
        SpritesHttpMock.client().policies().setPrivilegesPolicy('s1', desired);
        Map<String, Object> sentBody = mock.lastJsonBody();
        SpritesHttpMock.client().policies().deletePrivilegesPolicy('s1');
        Test.stopTest();
        Assert.areEqual('minimal', current.profile);
        Assert.isTrue(current.noNewPrivileges);
        Assert.areEqual(new List<String>{ '/dev/fuse' }, current.devices);
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual(POLICY_URL + '/privileges', mock.requests[0].getEndpoint());
        Assert.areEqual('POST', mock.requests[1].getMethod());
        Assert.areEqual(
            JSON.deserializeUntyped('{"profile":"standard","noNewPrivileges":false,"devices":["/dev/kvm"]}'),
            sentBody
        );
        Assert.areEqual('DELETE', mock.requests[2].getMethod());
        Assert.areEqual(POLICY_URL + '/privileges', mock.requests[2].getEndpoint());
    }

    @IsTest
    static void resourcesPolicyRoundTrip() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"memory":{"limit_mb":2048,"autoscale":true}}')
            .enqueue(200, '{}')
            .enqueue(204, '')
            .enqueue(204, '');
        Test.startTest();
        SpritesPolicyModels.ResourcesPolicy current = SpritesHttpMock.client().policies().getResourcesPolicy('s1');
        SpritesPolicyModels.ResourcesPolicy empty = SpritesHttpMock.client().policies().getResourcesPolicy('s1');
        SpritesHttpMock.client()
            .policies()
            .setResourcesPolicy('s1', new SpritesPolicyModels.ResourcesPolicy(4096, false));
        Map<String, Object> sentBody = mock.lastJsonBody();
        SpritesHttpMock.client().policies().deleteResourcesPolicy('s1');
        Test.stopTest();
        Assert.areEqual(2048, current.memoryLimitMb);
        Assert.isTrue(current.memoryAutoscale);
        Assert.isNull(empty.memoryLimitMb);
        Assert.isNull(empty.memoryAutoscale);
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual('GET', mock.requests[1].getMethod());
        Assert.areEqual('POST', mock.requests[2].getMethod());
        Assert.areEqual(POLICY_URL + '/resources', mock.requests[2].getEndpoint());
        Assert.areEqual(JSON.deserializeUntyped('{"memory":{"limit_mb":4096,"autoscale":false}}'), sentBody);
        Assert.areEqual('DELETE', mock.requests[3].getMethod());
    }

    @IsTest
    static void resourcesPolicyWithoutMemorySendsEmptyObject() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(204, '');
        Test.startTest();
        SpritesHttpMock.client()
            .policies()
            .setResourcesPolicy('s1', new SpritesPolicyModels.ResourcesPolicy(null, null));
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(new Map<String, Object>(), mock.lastJsonBody());
    }

    @IsTest
    static void resourcesPolicyRequiresLimit() {
        try {
            SpritesHttpMock.client()
                .policies()
                .setResourcesPolicy('s1', new SpritesPolicyModels.ResourcesPolicy(null, true));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('memoryLimitMb'), e.getMessage());
        }
    }
}
