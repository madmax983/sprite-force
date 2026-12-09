/**
 * @description Connector operations: API-key, custom API, provisioned, and OAuth connectors.
 */
public with sharing class SpritesConnectorApi {
    private static final String CONNECTIONS = '/v1/oauth/connections';
    private static final String CONNECTION = '/v1/oauth/connections/{id}';
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesConnectorApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Lists connectors. `GET /v1/oauth/connections`.
     * @param provider Provider filter. Can be null.
     * @return The connectors. Never null.
     */
    public List<SpritesConnectorModels.Connector> listConnectors(String provider) {
        Map<String, Object> res = http.sendForObject(
            new SpritesRequest('GET', CONNECTIONS).queryParam('provider', provider)
        );
        List<SpritesConnectorModels.Connector> result = new List<SpritesConnectorModels.Connector>();
        for (Map<String, Object> m : SpritesJson.getMapListOrEmpty(res, 'connections')) {
            result.add(new SpritesConnectorModels.Connector(m));
        }
        return result;
    }

    /**
     * @description Gets a connector. `GET /v1/oauth/connections/{id}`.
     * @param id Connector ID.
     * @return The connector.
     */
    public SpritesConnectorModels.Connector getConnector(String id) {
        return toConnector(http.sendForObject(new SpritesRequest('GET', CONNECTION).pathParam('id', id)));
    }

    /**
     * @description Creates an API-key connector. `POST /v1/oauth/connections/api_key`.
     * @param request Provider and key.
     * @return The connector.
     */
    public SpritesConnectorModels.Connector createApiKeyConnector(
        SpritesConnectorModels.ApiKeyConnectorRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.provider, 'provider');
        SpritesValidator.requireText(request.apiKey, 'apiKey');
        return toConnector(
            http.sendForObject(new SpritesRequest('POST', CONNECTIONS + '/api_key').jsonBody(request.toMap()))
        );
    }

    /**
     * @description Creates a custom API connector. `POST /v1/oauth/connections/custom_api`.
     * @param request Connector settings. name, baseApiUrl, and accessToken are required.
     * @return The connector.
     */
    public SpritesConnectorModels.Connector createCustomApiConnector(
        SpritesConnectorModels.CustomApiConnectorRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.name, 'name');
        SpritesValidator.requireText(request.baseApiUrl, 'baseApiUrl');
        SpritesValidator.requireText(request.accessToken, 'accessToken');
        return toConnector(
            http.sendForObject(new SpritesRequest('POST', CONNECTIONS + '/custom_api').jsonBody(request.toMap()))
        );
    }

    /**
     * @description Tests a custom API credential. `POST /v1/oauth/connections/custom_api/test`.
     * @param request Test settings.
     * @return The result.
     */
    public SpritesConnectorModels.CustomApiTestResult testCustomApiConnector(
        SpritesConnectorModels.CustomApiTestRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        Map<String, Object> res = http.sendForObject(
            new SpritesRequest('POST', CONNECTIONS + '/custom_api/test').jsonBody(request.toMap())
        );
        return new SpritesConnectorModels.CustomApiTestResult(requireMap(res, 'result'));
    }

    /**
     * @description Updates a custom API connector. `PUT /v1/oauth/connections/custom_api/{id}`.
     * The update body has no access policy. To change it, use updateConnectorAccessPolicy.
     * @throws SpritesException If request.accessPolicy is set.
     * @param id Connector ID.
     * @param request Fields to change.
     * @return The connector.
     */
    public SpritesConnectorModels.Connector updateCustomApiConnector(
        String id,
        SpritesConnectorModels.CustomApiConnectorRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        if (request.accessPolicy != null) {
            throw new SpritesException(
                'Sprites: an update cannot change the access policy. Use updateConnectorAccessPolicy.'
            );
        }
        Map<String, Object> body = request.toMap();
        SpritesRequest req = new SpritesRequest('PUT', CONNECTIONS + '/custom_api/{id}')
            .pathParam('id', id)
            .jsonBody(body);
        return toConnector(http.sendForObject(req));
    }

    /**
     * @description Provisions a managed connector. `POST /v1/oauth/connections/provision`.
     * @param provider Provider key.
     * @return The connector.
     */
    public SpritesConnectorModels.Connector provisionConnector(String provider) {
        SpritesValidator.requireText(provider, 'provider');
        SpritesRequest req = new SpritesRequest('POST', CONNECTIONS + '/provision')
            .jsonBody(new Map<String, Object>{ 'provider' => provider });
        return toConnector(http.sendForObject(req));
    }

    /**
     * @description Deletes a connector. `DELETE /v1/oauth/connections/{id}`.
     * @param id Connector ID.
     */
    public void deleteConnector(String id) {
        http.sendForNoContent(new SpritesRequest('DELETE', CONNECTION).pathParam('id', id));
    }

    /**
     * @description Updates the access policy. `PATCH /v1/oauth/connections/{id}`.
     * @param id Connector ID.
     * @param accessPolicy The new policy.
     * @return The connector.
     */
    public SpritesConnectorModels.Connector updateConnectorAccessPolicy(
        String id,
        SpritesConnectorModels.AccessPolicy accessPolicy
    ) {
        return sendAccessPolicy('PATCH', id, accessPolicy);
    }

    /**
     * @description Replaces the access policy. `PUT /v1/oauth/connections/{id}`.
     * @param id Connector ID.
     * @param accessPolicy The new policy.
     * @return The connector.
     */
    public SpritesConnectorModels.Connector replaceConnectorAccessPolicy(
        String id,
        SpritesConnectorModels.AccessPolicy accessPolicy
    ) {
        return sendAccessPolicy('PUT', id, accessPolicy);
    }

    /**
     * @description Gets the balance of a managed connector. `GET /v1/oauth/connections/{id}/balance`.
     * @param id Connector ID.
     * @return The balance.
     */
    public SpritesConnectorModels.ConnectorBalance getConnectorBalance(String id) {
        Map<String, Object> res = http.sendForObject(
            new SpritesRequest('GET', CONNECTION + '/balance').pathParam('id', id)
        );
        return new SpritesConnectorModels.ConnectorBalance(requireMap(res, 'balance'));
    }

    /**
     * @description Gets the gateway usage of a connector. `GET /v1/oauth/connections/{id}/usage`.
     * @param id Connector ID.
     * @return The usage.
     */
    public SpritesConnectorModels.ConnectorUsage getConnectorUsage(String id) {
        Map<String, Object> res = http.sendForObject(
            new SpritesRequest('GET', CONNECTION + '/usage').pathParam('id', id)
        );
        return new SpritesConnectorModels.ConnectorUsage(requireMap(res, 'usage'));
    }

    /**
     * @description Starts an OAuth flow. `GET /v1/oauth/{provider}/authorize`.
     * @param provider Provider key.
     * @param request Flow settings. Can be null.
     * @return The authorize URL and state.
     */
    public SpritesConnectorModels.OAuthAuthorization authorizeOAuthConnector(
        String provider,
        SpritesConnectorModels.OAuthAuthorizeRequest request
    ) {
        SpritesRequest req = new SpritesRequest('GET', '/v1/oauth/{provider}/authorize')
            .pathParam('provider', provider);
        if (request != null) {
            req.queryParam('scopes', request.scopes)
                .queryParam('add_scopes', request.addScopes)
                .queryParam('redirect_uri', request.redirectUri)
                .queryParam('state', request.state)
                .queryParam('site_url', request.siteUrl)
                .queryParam('application_name', request.applicationName)
                .queryParam('auth_redirect', request.authRedirect)
                .queryParam('user_id', request.userId);
        }
        return new SpritesConnectorModels.OAuthAuthorization(http.sendForObject(req));
    }

    /**
     * @description Completes an OAuth flow. `POST /v1/oauth/{provider}/callback`.
     * @param provider Provider key.
     * @param request Code or credential, and state.
     * @return The new connector.
     */
    public SpritesConnectorModels.Connector completeOAuthConnector(
        String provider,
        SpritesConnectorModels.OAuthCallbackRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        SpritesRequest req = new SpritesRequest('POST', '/v1/oauth/{provider}/callback')
            .pathParam('provider', provider)
            .jsonBody(request.toMap());
        return toConnector(http.sendForObject(req));
    }

    private SpritesConnectorModels.Connector sendAccessPolicy(
        String method,
        String id,
        SpritesConnectorModels.AccessPolicy accessPolicy
    ) {
        SpritesValidator.requireValue(accessPolicy, 'accessPolicy');
        SpritesRequest req = new SpritesRequest(method, CONNECTION)
            .pathParam('id', id)
            .jsonBody(new Map<String, Object>{ 'access_policy' => accessPolicy.toMap() });
        return toConnector(http.sendForObject(req));
    }

    private static SpritesConnectorModels.Connector toConnector(Map<String, Object> res) {
        return new SpritesConnectorModels.Connector(requireMap(res, 'connection'));
    }

    private static Map<String, Object> requireMap(Map<String, Object> res, String key) {
        Map<String, Object> value = SpritesJson.getMap(res, key);
        if (value == null) {
            throw new SpritesException('Sprites: the response has no ' + key + ' object.');
        }
        return value;
    }
}
