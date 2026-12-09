@IsTest
private class SpritesConnectorApiTest {
    private static final String CONN = SpritesHttpMock.TEST_BASE_URL + '/v1/oauth/connections';
    private static final String CONNECTION_JSON =
        '{"id":"conn_1","provider":"openrouter","connection_type":"api_key","provider_account_id":"acct",' +
        '"provider_account_name":"Acme","scopes":"read,write","user_id":"u1","sprite_count":3,' +
        '"usage_snippet":"curl ...","token_expires_at":"2026-02-01T00:00:00Z",' +
        '"inserted_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-02T00:00:00Z",' +
        '"access_policy":{"allow_all":false,"allowed_endpoints":["/chat.*"],"blocked_endpoints":["/admin.*"],' +
        '"name_prefix":"prod-","sprite_labels":["api"]},' +
        '"provider_info":{"workspace_url":"https://x"},"notes":[{"title":"Tip","body":"Use `x`"}]}';
    private static final String RESPONSE_JSON = '{"connection":' + CONNECTION_JSON + '}';

    private static SpritesConnectorModels.AccessPolicy policy() {
        SpritesConnectorModels.AccessPolicy p = new SpritesConnectorModels.AccessPolicy();
        p.allowAll = false;
        p.allowedEndpoints = new List<String>{ '/chat.*' };
        p.blockedEndpoints = new List<String>{ '/admin.*' };
        p.namePrefix = 'prod-';
        p.spriteLabels = new List<String>{ 'api' };
        return p;
    }

    private static final String POLICY_JSON =
        '{"allow_all":false,"allowed_endpoints":["/chat.*"],"blocked_endpoints":["/admin.*"],' +
        '"name_prefix":"prod-","sprite_labels":["api"]}';

    @IsTest
    static void listConnectorsMapsAllFields() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"connections":[' + CONNECTION_JSON + ']}');
        Test.startTest();
        List<SpritesConnectorModels.Connector> items = SpritesHttpMock.client()
            .connectors()
            .listConnectors('openrouter');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '?provider=openrouter', mock.lastRequest().getEndpoint());
        Assert.isTrue(
            String.isBlank(mock.lastRequest().getBody()),
            'The query carries the values. The body must be empty.'
        );
        SpritesConnectorModels.Connector c = items[0];
        Assert.areEqual('conn_1', c.id);
        Assert.areEqual('openrouter', c.provider);
        Assert.areEqual('api_key', c.connectionType);
        Assert.areEqual('acct', c.providerAccountId);
        Assert.areEqual('Acme', c.providerAccountName);
        Assert.areEqual('read,write', c.scopes);
        Assert.areEqual('u1', c.userId);
        Assert.areEqual(3, c.spriteCount);
        Assert.areEqual('curl ...', c.usageSnippet);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 2, 1, 0, 0, 0), c.tokenExpiresAt);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 1, 0, 0, 0), c.insertedAt);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 2, 0, 0, 0), c.updatedAt);
        Assert.isFalse(c.accessPolicy.allowAll);
        Assert.areEqual(new List<String>{ '/chat.*' }, c.accessPolicy.allowedEndpoints);
        Assert.areEqual(new List<String>{ '/admin.*' }, c.accessPolicy.blockedEndpoints);
        Assert.areEqual('prod-', c.accessPolicy.namePrefix);
        Assert.areEqual(new List<String>{ 'api' }, c.accessPolicy.spriteLabels);
        Assert.areEqual('https://x', c.providerInfo.get('workspace_url'));
        Assert.areEqual('Tip', c.notes[0].title);
        Assert.areEqual('Use `x`', c.notes[0].body);
    }

    @IsTest
    static void listConnectorsWithoutFilter() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"connections":[]}');
        Test.startTest();
        Assert.areEqual(0, SpritesHttpMock.client().connectors().listConnectors(null).size());
        Test.stopTest();
        Assert.areEqual(CONN, mock.lastRequest().getEndpoint());
    }

    @IsTest
    static void getAndDeleteConnector() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, RESPONSE_JSON).enqueue(204, '');
        Test.startTest();
        SpritesConnectorModels.Connector c = SpritesHttpMock.client().connectors().getConnector('conn_1');
        SpritesHttpMock.client().connectors().deleteConnector('conn_1');
        Test.stopTest();
        Assert.areEqual('conn_1', c.id);
        Assert.areEqual('GET', mock.requests[0].getMethod());
        Assert.areEqual(CONN + '/conn_1', mock.requests[0].getEndpoint());
        Assert.areEqual('DELETE', mock.requests[1].getMethod());
        Assert.areEqual(CONN + '/conn_1', mock.requests[1].getEndpoint());
    }

    @IsTest
    static void createApiKeyConnector() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(201, RESPONSE_JSON);
        SpritesConnectorModels.ApiKeyConnectorRequest req = new SpritesConnectorModels.ApiKeyConnectorRequest(
            'openrouter',
            'sk-secret'
        );
        req.region = 'us-west-2';
        req.baseApiUrl = 'https://db.upstash.io';
        req.accessPolicy = policy();
        Test.startTest();
        SpritesConnectorModels.Connector c = SpritesHttpMock.client().connectors().createApiKeyConnector(req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '/api_key', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"provider":"openrouter","api_key":"sk-secret","region":"us-west-2",' +
                    '"base_api_url":"https://db.upstash.io","access_policy":' +
                    POLICY_JSON +
                    '}'
            ),
            mock.lastJsonBody()
        );
        Assert.areEqual('conn_1', c.id);
        Assert.isFalse(req.toString().contains('sk-secret'), req.toString());
    }

    @IsTest
    static void createApiKeyConnectorValidates() {
        for (
            SpritesConnectorModels.ApiKeyConnectorRequest bad : new List<SpritesConnectorModels.ApiKeyConnectorRequest>{
                null,
                new SpritesConnectorModels.ApiKeyConnectorRequest('', 'k'),
                new SpritesConnectorModels.ApiKeyConnectorRequest('p', ' ')
            }
        ) {
            try {
                SpritesHttpMock.client().connectors().createApiKeyConnector(bad);
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().startsWith('Sprites:'), e.getMessage());
            }
        }
    }

    @IsTest
    static void createCustomApiConnector() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(201, RESPONSE_JSON);
        SpritesConnectorModels.CustomApiConnectorRequest req = new SpritesConnectorModels.CustomApiConnectorRequest();
        req.name = 'my-api';
        req.baseApiUrl = 'https://api.example.com';
        req.accessToken = 'tok-secret';
        req.refreshToken = 'refresh-secret';
        req.authMethod = SpritesConnectorModels.AUTH_METHOD_CUSTOM_HEADER;
        req.authHeaderPrefix = 'Token';
        req.authUrlPathTemplate = '/{token}';
        req.authQueryParamName = 'key';
        req.authCustomHeaderName = 'X-Key';
        req.testUrl = '/me';
        req.description = 'Example';
        req.accessPolicy = policy();
        Test.startTest();
        SpritesHttpMock.client().connectors().createCustomApiConnector(req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '/custom_api', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"name":"my-api","base_api_url":"https://api.example.com","access_token":"tok-secret",' +
                    '"refresh_token":"refresh-secret","auth_method":"custom_header","auth_header_prefix":"Token",' +
                    '"auth_url_path_template":"/{token}","auth_query_param_name":"key","auth_custom_header_name":"X-Key",' +
                    '"test_url":"/me","description":"Example","access_policy":' +
                    POLICY_JSON +
                    '}'
            ),
            mock.lastJsonBody()
        );
        Assert.isFalse(req.toString().contains('tok-secret'), req.toString());
        Assert.isFalse(req.toString().contains('refresh-secret'), req.toString());
    }

    @IsTest
    static void createCustomApiConnectorValidates() {
        SpritesConnectorModels.CustomApiConnectorRequest req = new SpritesConnectorModels.CustomApiConnectorRequest();
        req.name = 'n';
        req.baseApiUrl = 'https://x';
        try {
            SpritesHttpMock.client().connectors().createCustomApiConnector(req);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('accessToken'), e.getMessage());
        }
    }

    @IsTest
    static void updateCustomApiConnectorAllowsPartial() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, RESPONSE_JSON);
        SpritesConnectorModels.CustomApiConnectorRequest req = new SpritesConnectorModels.CustomApiConnectorRequest();
        req.description = 'New text';
        Test.startTest();
        SpritesHttpMock.client().connectors().updateCustomApiConnector('conn_1', req);
        Test.stopTest();
        Assert.areEqual('PUT', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '/custom_api/conn_1', mock.lastRequest().getEndpoint());
        Assert.areEqual(JSON.deserializeUntyped('{"description":"New text"}'), mock.lastJsonBody());
    }

    @IsTest
    static void updateCustomApiConnectorRejectsAccessPolicy() {
        SpritesHttpMock mock = SpritesHttpMock.install();
        SpritesConnectorModels.CustomApiConnectorRequest req = new SpritesConnectorModels.CustomApiConnectorRequest();
        req.accessPolicy = new SpritesConnectorModels.AccessPolicy();
        try {
            SpritesHttpMock.client().connectors().updateCustomApiConnector('conn_1', req);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('updateConnectorAccessPolicy'), e.getMessage());
        }
        Assert.areEqual(0, mock.requests.size());
    }

    @IsTest
    static void testCustomApiConnector() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"result":{"status":"ok","message":"HTTP 200","latency_ms":85}}');
        SpritesConnectorModels.CustomApiTestRequest req = new SpritesConnectorModels.CustomApiTestRequest();
        req.connectionId = 'conn_1';
        req.testUrl = '/me';
        Test.startTest();
        SpritesConnectorModels.CustomApiTestResult result = SpritesHttpMock.client()
            .connectors()
            .testCustomApiConnector(req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '/custom_api/test', mock.lastRequest().getEndpoint());
        Assert.areEqual(JSON.deserializeUntyped('{"connection_id":"conn_1","test_url":"/me"}'), mock.lastJsonBody());
        Assert.areEqual('ok', result.status);
        Assert.isTrue(result.isOk());
        Assert.areEqual('HTTP 200', result.message);
        Assert.areEqual(85, result.latencyMs);
    }

    @IsTest
    static void testCustomApiConnectorAllFields() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"result":{"status":"error","message":"401","latency_ms":null}}');
        SpritesConnectorModels.CustomApiTestRequest req = new SpritesConnectorModels.CustomApiTestRequest();
        req.accessToken = 'secret-x';
        req.baseApiUrl = 'https://x';
        req.authMethod = SpritesConnectorModels.AUTH_METHOD_HEADER;
        req.authHeaderPrefix = 'Bearer';
        req.authUrlPathTemplate = '/{token}';
        req.authQueryParamName = 'k';
        req.authCustomHeaderName = 'X-K';
        Test.startTest();
        SpritesConnectorModels.CustomApiTestResult result = SpritesHttpMock.client()
            .connectors()
            .testCustomApiConnector(req);
        Test.stopTest();
        Assert.areEqual(
            new Map<String, Object>{
                'access_token' => 'secret-x',
                'base_api_url' => 'https://x',
                'auth_method' => 'header',
                'auth_header_prefix' => 'Bearer',
                'auth_url_path_template' => '/{token}',
                'auth_query_param_name' => 'k',
                'auth_custom_header_name' => 'X-K'
            },
            mock.lastJsonBody()
        );
        Assert.isFalse(result.isOk());
        Assert.isNull(result.latencyMs);
        Assert.isFalse(req.toString().contains('secret-x'), req.toString());
    }

    @IsTest
    static void provisionConnector() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(201, RESPONSE_JSON);
        Test.startTest();
        SpritesHttpMock.client().connectors().provisionConnector('openrouter');
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '/provision', mock.lastRequest().getEndpoint());
        Assert.areEqual(JSON.deserializeUntyped('{"provider":"openrouter"}'), mock.lastJsonBody());
    }

    @IsTest
    static void provisionConnectorValidates() {
        try {
            SpritesHttpMock.client().connectors().provisionConnector(null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('provider'), e.getMessage());
        }
    }

    @IsTest
    static void updateAndReplaceAccessPolicy() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, RESPONSE_JSON).enqueue(200, RESPONSE_JSON);
        Test.startTest();
        SpritesHttpMock.client().connectors().updateConnectorAccessPolicy('conn_1', policy());
        Map<String, Object> patchBody = mock.lastJsonBody();
        SpritesHttpMock.client().connectors().replaceConnectorAccessPolicy('conn_1', policy());
        Test.stopTest();
        Assert.areEqual('PATCH', mock.requests[0].getMethod());
        Assert.areEqual('PUT', mock.requests[1].getMethod());
        Assert.areEqual(CONN + '/conn_1', mock.requests[0].getEndpoint());
        Assert.areEqual(CONN + '/conn_1', mock.requests[1].getEndpoint());
        Assert.areEqual(JSON.deserializeUntyped('{"access_policy":' + POLICY_JSON + '}'), patchBody);
        Assert.areEqual(patchBody, mock.lastJsonBody());
    }

    @IsTest
    static void accessPolicyIsRequired() {
        try {
            SpritesHttpMock.client().connectors().updateConnectorAccessPolicy('conn_1', null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('accessPolicy'), e.getMessage());
        }
    }

    @IsTest
    static void getConnectorBalance() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"balance":{"disabled":false,"key_hash":"h1","limit_usd":50.0,"remaining_usd":12.5,"usage_usd":37.5}}'
            );
        Test.startTest();
        SpritesConnectorModels.ConnectorBalance b = SpritesHttpMock.client().connectors().getConnectorBalance('conn_1');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '/conn_1/balance', mock.lastRequest().getEndpoint());
        Assert.isFalse(b.disabled);
        Assert.areEqual('h1', b.keyHash);
        Assert.areEqual(50.0, b.limitUsd);
        Assert.areEqual(12.5, b.remainingUsd);
        Assert.areEqual(37.5, b.usageUsd);
    }

    @IsTest
    static void getConnectorBalanceWithoutWrapperThrows() {
        SpritesHttpMock.install().enqueue(200, '{}');
        Test.startTest();
        try {
            SpritesHttpMock.client().connectors().getConnectorBalance('conn_1');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('no balance object'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void getConnectorNotFoundThrows() {
        SpritesHttpMock.install().enqueue(404, '{"error":"not found","code":"not_found"}');
        Test.startTest();
        try {
            SpritesHttpMock.client().connectors().getConnector('conn_x');
            Assert.fail('Expected SpritesApiException');
        } catch (SpritesApiException e) {
            Assert.areEqual(404, e.statusCode);
            Assert.areEqual('not_found', e.errorCode);
        }
        Test.stopTest();
    }

    @IsTest
    static void getConnectorUsage() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"usage":{"daily_usd":1.5,"weekly_usd":null,"monthly_usd":20,' +
                    '"daily_series":[{"ts":1767916800,"usd":0.5}],"weekly_series":[],"monthly_series":[],' +
                    '"model_breakdown":[{"model":"gpt-x","usd":20}]}}'
            );
        Test.startTest();
        SpritesConnectorModels.ConnectorUsage u = SpritesHttpMock.client().connectors().getConnectorUsage('conn_1');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(CONN + '/conn_1/usage', mock.lastRequest().getEndpoint());
        Assert.areEqual(1.5, u.dailyUsd);
        Assert.isNull(u.weeklyUsd);
        Assert.areEqual(Decimal.valueOf(20), u.monthlyUsd);
        Assert.areEqual(1767916800L, u.dailySeries[0].ts);
        Assert.areEqual(0.5, u.dailySeries[0].usd);
        Assert.areEqual(0, u.weeklySeries.size());
        Assert.areEqual(0, u.monthlySeries.size());
        Assert.areEqual('gpt-x', u.modelBreakdown[0].model);
        Assert.areEqual(Decimal.valueOf(20), u.modelBreakdown[0].usd);
    }

    @IsTest
    static void authorizeOAuthConnector() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"authorize_url":"https://github.com/login/oauth/authorize?x=1","state":"st-1",' +
                '"expires_at":"2026-01-09T10:30:00Z"}'
            );
        SpritesConnectorModels.OAuthAuthorizeRequest req = new SpritesConnectorModels.OAuthAuthorizeRequest();
        req.scopes = 'repo,read:user';
        req.addScopes = 'gist';
        req.redirectUri = 'https://example.com/cb';
        req.state = 'st-1';
        req.siteUrl = 'https://forum.example.com';
        req.applicationName = 'App';
        req.authRedirect = 'https://example.com/done';
        req.userId = 'u1';
        Test.startTest();
        SpritesConnectorModels.OAuthAuthorization auth = SpritesHttpMock.client()
            .connectors()
            .authorizeOAuthConnector('github', req);
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(
            SpritesHttpMock.TEST_BASE_URL +
                '/v1/oauth/github/authorize?scopes=repo%2Cread%3Auser&add_scopes=gist' +
                '&redirect_uri=https%3A%2F%2Fexample.com%2Fcb&state=st-1&site_url=https%3A%2F%2Fforum.example.com' +
                '&application_name=App&auth_redirect=https%3A%2F%2Fexample.com%2Fdone&user_id=u1',
            mock.lastRequest().getEndpoint()
        );
        Assert.isTrue(
            String.isBlank(mock.lastRequest().getBody()),
            'The query carries the values. The body must be empty.'
        );
        Assert.areEqual('https://github.com/login/oauth/authorize?x=1', auth.authorizeUrl);
        Assert.areEqual('st-1', auth.state);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 30, 0), auth.expiresAt);
    }

    @IsTest
    static void authorizeOAuthConnectorNullRequest() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"authorize_url":"https://x","state":"s"}');
        Test.startTest();
        SpritesConnectorModels.OAuthAuthorization auth = SpritesHttpMock.client()
            .connectors()
            .authorizeOAuthConnector('github', null);
        Test.stopTest();
        Assert.areEqual(SpritesHttpMock.TEST_BASE_URL + '/v1/oauth/github/authorize', mock.lastRequest().getEndpoint());
        Assert.isNull(auth.expiresAt);
    }

    @IsTest
    static void completeOAuthConnector() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(201, RESPONSE_JSON);
        SpritesConnectorModels.OAuthCallbackRequest req = new SpritesConnectorModels.OAuthCallbackRequest();
        req.code = 'code-secret';
        req.state = 'st-1';
        req.redirectUri = 'https://example.com/cb';
        req.credential = 'cred-secret';
        req.payload = 'payload-secret';
        req.userId = 'u1';
        req.accessPolicy = policy();
        Test.startTest();
        SpritesConnectorModels.Connector c = SpritesHttpMock.client()
            .connectors()
            .completeOAuthConnector('github', req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(SpritesHttpMock.TEST_BASE_URL + '/v1/oauth/github/callback', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"code":"code-secret","state":"st-1","redirect_uri":"https://example.com/cb",' +
                    '"credential":"cred-secret","payload":"payload-secret","user_id":"u1","access_policy":' +
                    POLICY_JSON +
                    '}'
            ),
            mock.lastJsonBody()
        );
        Assert.areEqual('conn_1', c.id);
        String text = req.toString();
        Assert.isFalse(
            text.contains('code-secret') || text.contains('cred-secret') || text.contains('payload-secret'),
            text
        );
    }

    @IsTest
    static void completeOAuthConnectorValidates() {
        try {
            SpritesHttpMock.client().connectors().completeOAuthConnector('github', null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('request'), e.getMessage());
        }
    }
}
