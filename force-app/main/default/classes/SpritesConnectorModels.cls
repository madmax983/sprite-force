/**
 * @description Models of the connector operations. Request classes hide secrets in toString().
 */
public with sharing class SpritesConnectorModels {
    /** @description Auth method `header`. */
    public static final String AUTH_METHOD_HEADER = 'header';
    /** @description Auth method `url_path`. */
    public static final String AUTH_METHOD_URL_PATH = 'url_path';
    /** @description Auth method `query_param`. */
    public static final String AUTH_METHOD_QUERY_PARAM = 'query_param';
    /** @description Auth method `custom_header`. */
    public static final String AUTH_METHOD_CUSTOM_HEADER = 'custom_header';
    /** @description Test status `ok`. */
    public static final String TEST_STATUS_OK = 'ok';
    /** @description Test status `error`. */
    public static final String TEST_STATUS_ERROR = 'error';
    /** @description Connector type `oauth`. */
    public static final String TYPE_OAUTH = 'oauth';
    /** @description Connector type `api_key`. */
    public static final String TYPE_API_KEY = 'api_key';
    /** @description Connector type `provisioned`. */
    public static final String TYPE_PROVISIONED = 'provisioned';
    /** @description Connector type `internal`. */
    public static final String TYPE_INTERNAL = 'internal';
    /** @description Connector type `object_store`. */
    public static final String TYPE_OBJECT_STORE = 'object_store';
    /** @description Connector type `platform`. */
    public static final String TYPE_PLATFORM = 'platform';
    /** @description Connector type `network`. */
    public static final String TYPE_NETWORK = 'network';
    private static final String HIDDEN = '***';

    private static String hide(String value) {
        return value == null ? 'null' : HIDDEN;
    }

    /**
     * @description Access policy of a connector.
     */
    public class AccessPolicy {
        /** @description True to allow all sprites of the organization. */
        public Boolean allowAll;
        /** @description Provider paths that the connector can call. */
        public List<String> allowedEndpoints;
        /** @description Provider paths that the connector cannot call. */
        public List<String> blockedEndpoints;
        /** @description Required sprite name prefix. */
        public String namePrefix;
        /** @description Required sprite labels. */
        public List<String> spriteLabels;

        /** @description Makes an empty policy. An empty policy denies all sprites. */
        public AccessPolicy() {
            this.allowAll = null;
        }

        /**
         * @description Reads a policy from JSON.
         * @param m The JSON map.
         */
        public AccessPolicy(Map<String, Object> m) {
            allowAll = SpritesJson.getBoolean(m, 'allow_all');
            allowedEndpoints = SpritesJson.getStringList(m, 'allowed_endpoints');
            blockedEndpoints = SpritesJson.getStringList(m, 'blocked_endpoints');
            namePrefix = SpritesJson.getString(m, 'name_prefix');
            spriteLabels = SpritesJson.getStringList(m, 'sprite_labels');
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'allow_all', allowAll);
            SpritesJson.putIfNotNull(m, 'allowed_endpoints', allowedEndpoints);
            SpritesJson.putIfNotNull(m, 'blocked_endpoints', blockedEndpoints);
            SpritesJson.putIfNotNull(m, 'name_prefix', namePrefix);
            SpritesJson.putIfNotNull(m, 'sprite_labels', spriteLabels);
            return m;
        }
    }

    /**
     * @description A provider note.
     */
    public class ProviderNote {
        /** @description Title, or null. */
        public String title;
        /** @description Body. Backticks mark code. */
        public String body;

        /**
         * @description Reads a note from JSON.
         * @param m The JSON map.
         */
        public ProviderNote(Map<String, Object> m) {
            title = SpritesJson.getString(m, 'title');
            body = SpritesJson.getString(m, 'body');
        }
    }

    /**
     * @description A connector. The API never returns secrets.
     */
    public class Connector {
        /** @description Connector ID. */
        public String id;
        /** @description Provider key. */
        public String provider;
        /** @description How the connector was made, for example `oauth` or `api_key`. */
        public String connectionType;
        /** @description Provider account ID, or null. */
        public String providerAccountId;
        /** @description Provider account name, or null. */
        public String providerAccountName;
        /** @description Granted OAuth scopes, comma-separated, or null. */
        public String scopes;
        /** @description Owner user ID, or null. */
        public String userId;
        /** @description Count of sprites that the policy allows. Only in lists. */
        public Integer spriteCount;
        /** @description Example curl command. */
        public String usageSnippet;
        /** @description Token expiry time, or null. */
        public Datetime tokenExpiresAt;
        /** @description Creation time. */
        public Datetime insertedAt;
        /** @description Last update time. */
        public Datetime updatedAt;
        /** @description Access policy. */
        public AccessPolicy accessPolicy;
        /** @description Provider metadata. */
        public Map<String, Object> providerInfo;
        /** @description Provider notes. Never null. */
        public List<ProviderNote> notes;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a connector from JSON.
         * @param m The JSON map.
         */
        public Connector(Map<String, Object> m) {
            raw = m;
            id = SpritesJson.getString(m, 'id');
            provider = SpritesJson.getString(m, 'provider');
            connectionType = SpritesJson.getString(m, 'connection_type');
            providerAccountId = SpritesJson.getString(m, 'provider_account_id');
            providerAccountName = SpritesJson.getString(m, 'provider_account_name');
            scopes = SpritesJson.getString(m, 'scopes');
            userId = SpritesJson.getString(m, 'user_id');
            spriteCount = SpritesJson.getInteger(m, 'sprite_count');
            usageSnippet = SpritesJson.getString(m, 'usage_snippet');
            tokenExpiresAt = SpritesJson.getDatetime(m, 'token_expires_at');
            insertedAt = SpritesJson.getDatetime(m, 'inserted_at');
            updatedAt = SpritesJson.getDatetime(m, 'updated_at');
            Map<String, Object> policy = SpritesJson.getMap(m, 'access_policy');
            accessPolicy = policy == null ? null : new AccessPolicy(policy);
            providerInfo = SpritesJson.getMap(m, 'provider_info');
            notes = new List<ProviderNote>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'notes')) {
                notes.add(new ProviderNote(item));
            }
        }
    }

    /**
     * @description Body of `createApiKeyConnector`.
     */
    public class ApiKeyConnectorRequest {
        /** @description Provider key. Required. */
        public String provider;
        /** @description Provider API key. Required. Secret. */
        public String apiKey;
        /** @description Database REST URL, for Upstash Redis. */
        public String baseApiUrl;
        /** @description AWS region, for Amazon Bedrock. */
        public String region;
        /** @description Initial access policy. */
        public AccessPolicy accessPolicy;

        /**
         * @description Makes a request.
         * @param provider Provider key.
         * @param apiKey Provider API key.
         */
        public ApiKeyConnectorRequest(String provider, String apiKey) {
            this.provider = provider;
            this.apiKey = apiKey;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>{ 'provider' => provider, 'api_key' => apiKey };
            SpritesJson.putIfNotNull(m, 'base_api_url', baseApiUrl);
            SpritesJson.putIfNotNull(m, 'region', region);
            SpritesJson.putIfNotNull(m, 'access_policy', accessPolicy == null ? null : accessPolicy.toMap());
            return m;
        }

        /** @description Gives a text form that hides the API key. @return The text. */
        public override String toString() {
            return 'ApiKeyConnectorRequest[provider=' + provider + ', apiKey=' + hide(apiKey) + ']';
        }
    }

    /**
     * @description Body of `createCustomApiConnector` and `updateCustomApiConnector`.
     * For an update, set only the fields to change.
     */
    public class CustomApiConnectorRequest {
        /** @description Unique connector name. Required to create. */
        public String name;
        /** @description Base URL of the provider API. Required to create. */
        public String baseApiUrl;
        /** @description Credential. Required to create. Secret. */
        public String accessToken;
        /** @description Refresh token. Secret. */
        public String refreshToken;
        /** @description Where the credential goes. See the AUTH_METHOD constants. */
        public String authMethod;
        /** @description `Authorization` prefix, for `header`. */
        public String authHeaderPrefix;
        /** @description Path template, for `url_path`. */
        public String authUrlPathTemplate;
        /** @description Query parameter name, for `query_param`. */
        public String authQueryParamName;
        /** @description Header name, for `custom_header`. */
        public String authCustomHeaderName;
        /** @description URL for the connector test. */
        public String testUrl;
        /** @description Description. */
        public String description;
        /** @description Initial access policy. Create only. */
        public AccessPolicy accessPolicy;

        /** @description Gives the JSON map. Null fields are not sent. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'name', name);
            SpritesJson.putIfNotNull(m, 'base_api_url', baseApiUrl);
            SpritesJson.putIfNotNull(m, 'access_token', accessToken);
            SpritesJson.putIfNotNull(m, 'refresh_token', refreshToken);
            SpritesJson.putIfNotNull(m, 'auth_method', authMethod);
            SpritesJson.putIfNotNull(m, 'auth_header_prefix', authHeaderPrefix);
            SpritesJson.putIfNotNull(m, 'auth_url_path_template', authUrlPathTemplate);
            SpritesJson.putIfNotNull(m, 'auth_query_param_name', authQueryParamName);
            SpritesJson.putIfNotNull(m, 'auth_custom_header_name', authCustomHeaderName);
            SpritesJson.putIfNotNull(m, 'test_url', testUrl);
            SpritesJson.putIfNotNull(m, 'description', description);
            SpritesJson.putIfNotNull(m, 'access_policy', accessPolicy == null ? null : accessPolicy.toMap());
            return m;
        }

        /** @description Gives a text form that hides the tokens. @return The text. */
        public override String toString() {
            return 'CustomApiConnectorRequest[name=' +
                name +
                ', baseApiUrl=' +
                baseApiUrl +
                ', accessToken=' +
                hide(accessToken) +
                ', refreshToken=' +
                hide(refreshToken) +
                ']';
        }
    }

    /**
     * @description Body of `testCustomApiConnector`.
     */
    public class CustomApiTestRequest {
        /** @description Stored connector to test. Its values fill blank fields. */
        public String connectionId;
        /** @description Credential to test. Secret. */
        public String accessToken;
        /** @description URL to fetch. */
        public String testUrl;
        /** @description Base URL, for `url_path`. */
        public String baseApiUrl;
        /** @description Auth method. */
        public String authMethod;
        /** @description `Authorization` prefix. */
        public String authHeaderPrefix;
        /** @description Path template. */
        public String authUrlPathTemplate;
        /** @description Query parameter name. */
        public String authQueryParamName;
        /** @description Header name. */
        public String authCustomHeaderName;

        /** @description Gives the JSON map. Null fields are not sent. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'connection_id', connectionId);
            SpritesJson.putIfNotNull(m, 'access_token', accessToken);
            SpritesJson.putIfNotNull(m, 'test_url', testUrl);
            SpritesJson.putIfNotNull(m, 'base_api_url', baseApiUrl);
            SpritesJson.putIfNotNull(m, 'auth_method', authMethod);
            SpritesJson.putIfNotNull(m, 'auth_header_prefix', authHeaderPrefix);
            SpritesJson.putIfNotNull(m, 'auth_url_path_template', authUrlPathTemplate);
            SpritesJson.putIfNotNull(m, 'auth_query_param_name', authQueryParamName);
            SpritesJson.putIfNotNull(m, 'auth_custom_header_name', authCustomHeaderName);
            return m;
        }

        /** @description Gives a text form that hides the token. @return The text. */
        public override String toString() {
            return 'CustomApiTestRequest[connectionId=' +
                connectionId +
                ', testUrl=' +
                testUrl +
                ', accessToken=' +
                hide(accessToken) +
                ']';
        }
    }

    /**
     * @description Result of `testCustomApiConnector`.
     */
    public class CustomApiTestResult {
        /** @description `ok` or `error`. */
        public String status;
        /** @description Outcome text. */
        public String message;
        /** @description Round-trip time, or null. */
        public Integer latencyMs;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public CustomApiTestResult(Map<String, Object> m) {
            status = SpritesJson.getString(m, 'status');
            message = SpritesJson.getString(m, 'message');
            latencyMs = SpritesJson.getInteger(m, 'latency_ms');
        }

        /** @description Tells if the test passed. @return True for `ok`. */
        public Boolean isOk() {
            return status == TEST_STATUS_OK;
        }
    }

    /**
     * @description Balance of a managed connector.
     */
    public class ConnectorBalance {
        /** @description True if the provider disabled the key. */
        public Boolean disabled;
        /** @description Provider key ID. */
        public String keyHash;
        /** @description Spend limit in USD, or null. */
        public Decimal limitUsd;
        /** @description Remaining credit in USD, or null. */
        public Decimal remainingUsd;
        /** @description Spend in USD. */
        public Decimal usageUsd;

        /**
         * @description Reads the balance from JSON.
         * @param m The JSON map.
         */
        public ConnectorBalance(Map<String, Object> m) {
            disabled = SpritesJson.getBoolean(m, 'disabled');
            keyHash = SpritesJson.getString(m, 'key_hash');
            limitUsd = SpritesJson.getDecimal(m, 'limit_usd');
            remainingUsd = SpritesJson.getDecimal(m, 'remaining_usd');
            usageUsd = SpritesJson.getDecimal(m, 'usage_usd');
        }
    }

    /**
     * @description Spend in one time bucket.
     */
    public class UsagePoint {
        /** @description Bucket start, Unix seconds. */
        public Long ts;
        /** @description Spend in USD. */
        public Decimal usd;

        /**
         * @description Reads a point from JSON.
         * @param m The JSON map.
         */
        public UsagePoint(Map<String, Object> m) {
            ts = SpritesJson.getLong(m, 'ts');
            usd = SpritesJson.getDecimal(m, 'usd');
        }
    }

    /**
     * @description Spend of one model.
     */
    public class ModelSpend {
        /** @description Model ID. */
        public String model;
        /** @description Spend in USD. */
        public Decimal usd;

        /**
         * @description Reads the spend from JSON.
         * @param m The JSON map.
         */
        public ModelSpend(Map<String, Object> m) {
            model = SpritesJson.getString(m, 'model');
            usd = SpritesJson.getDecimal(m, 'usd');
        }
    }

    /**
     * @description Gateway usage of a connector.
     */
    public class ConnectorUsage {
        /** @description Spend today in USD, or null. */
        public Decimal dailyUsd;
        /** @description Spend this week in USD, or null. */
        public Decimal weeklyUsd;
        /** @description Spend this month in USD, or null. */
        public Decimal monthlyUsd;
        /** @description Spend per hour today. */
        public List<UsagePoint> dailySeries;
        /** @description Spend per six hours this week. */
        public List<UsagePoint> weeklySeries;
        /** @description Spend per day this month. */
        public List<UsagePoint> monthlySeries;
        /** @description Spend per model this month. */
        public List<ModelSpend> modelBreakdown;

        /**
         * @description Reads the usage from JSON.
         * @param m The JSON map.
         */
        public ConnectorUsage(Map<String, Object> m) {
            dailyUsd = SpritesJson.getDecimal(m, 'daily_usd');
            weeklyUsd = SpritesJson.getDecimal(m, 'weekly_usd');
            monthlyUsd = SpritesJson.getDecimal(m, 'monthly_usd');
            dailySeries = toPoints(SpritesJson.getMapListOrEmpty(m, 'daily_series'));
            weeklySeries = toPoints(SpritesJson.getMapListOrEmpty(m, 'weekly_series'));
            monthlySeries = toPoints(SpritesJson.getMapListOrEmpty(m, 'monthly_series'));
            modelBreakdown = new List<ModelSpend>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'model_breakdown')) {
                modelBreakdown.add(new ModelSpend(item));
            }
        }

        private List<UsagePoint> toPoints(List<Map<String, Object>> items) {
            List<UsagePoint> points = new List<UsagePoint>();
            for (Map<String, Object> item : items) {
                points.add(new UsagePoint(item));
            }
            return points;
        }
    }

    /**
     * @description Settings of `authorizeOAuthConnector`.
     */
    public class OAuthAuthorizeRequest {
        /** @description Scopes to request, comma-separated. */
        public String scopes;
        /** @description Scopes to add, comma-separated. */
        public String addScopes;
        /** @description OAuth callback URI. */
        public String redirectUri;
        /** @description State value. */
        public String state;
        /** @description Base URL of a self-hosted provider. */
        public String siteUrl;
        /** @description Application name for the consent page. */
        public String applicationName;
        /** @description Browser target after consent. */
        public String authRedirect;
        /** @description User for the connector. */
        public String userId;
    }

    /**
     * @description Result of `authorizeOAuthConnector`.
     */
    public class OAuthAuthorization {
        /** @description Provider URL where the user grants access. */
        public String authorizeUrl;
        /** @description State value to send to the callback. */
        public String state;
        /** @description URL expiry time, or null. */
        public Datetime expiresAt;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public OAuthAuthorization(Map<String, Object> m) {
            authorizeUrl = SpritesJson.getString(m, 'authorize_url');
            state = SpritesJson.getString(m, 'state');
            expiresAt = SpritesJson.getDatetime(m, 'expires_at');
        }
    }

    /**
     * @description Body of `completeOAuthConnector`.
     */
    public class OAuthCallbackRequest {
        /** @description Authorization code. Secret. */
        public String code;
        /** @description Credential, for flows with no code. Secret. */
        public String credential;
        /** @description Provider payload. Secret. */
        public String payload;
        /** @description Redirect URI of the authorize step. */
        public String redirectUri;
        /** @description State from the authorize step. */
        public String state;
        /** @description Initial access policy. */
        public AccessPolicy accessPolicy;
        /** @description User for the connector. */
        public String userId;

        /** @description Gives the JSON map. Null fields are not sent. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'code', code);
            SpritesJson.putIfNotNull(m, 'credential', credential);
            SpritesJson.putIfNotNull(m, 'payload', payload);
            SpritesJson.putIfNotNull(m, 'redirect_uri', redirectUri);
            SpritesJson.putIfNotNull(m, 'state', state);
            SpritesJson.putIfNotNull(m, 'user_id', userId);
            SpritesJson.putIfNotNull(m, 'access_policy', accessPolicy == null ? null : accessPolicy.toMap());
            return m;
        }

        /** @description Gives a text form that hides the secrets. @return The text. */
        public override String toString() {
            return 'OAuthCallbackRequest[state=' +
                state +
                ', code=' +
                hide(code) +
                ', credential=' +
                hide(credential) +
                ', payload=' +
                hide(payload) +
                ']';
        }
    }
}
