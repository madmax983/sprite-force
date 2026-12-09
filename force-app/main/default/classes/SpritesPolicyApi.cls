/**
 * @description Policy operations: network, privileges, and resources.
 */
public with sharing class SpritesPolicyApi {
    private static final String NETWORK_PATH = '/v1/sprites/{name}/policy/network';
    private static final String PRIVILEGES_PATH = '/v1/sprites/{name}/policy/privileges';
    private static final String RESOURCES_PATH = '/v1/sprites/{name}/policy/resources';
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesPolicyApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Gets the network policy. `GET /v1/sprites/{name}/policy/network`.
     * @param name Sprite name.
     * @return The policy.
     */
    public SpritesPolicyModels.NetworkPolicy getNetworkPolicy(String name) {
        return new SpritesPolicyModels.NetworkPolicy(
            http.sendForObject(new SpritesRequest('GET', NETWORK_PATH).pathParam('name', name))
        );
    }

    /**
     * @description Replaces the network policy. `POST /v1/sprites/{name}/policy/network`.
     * @param name Sprite name.
     * @param policy The policy.
     */
    public void setNetworkPolicy(String name, SpritesPolicyModels.NetworkPolicy policy) {
        SpritesValidator.requireValue(policy, 'policy');
        http.sendForNoContent(
            new SpritesRequest('POST', NETWORK_PATH).pathParam('name', name).jsonBody(policy.toMap())
        );
    }

    /**
     * @description Gets the privileges policy. `GET /v1/sprites/{name}/policy/privileges`.
     * @param name Sprite name.
     * @return The policy.
     */
    public SpritesPolicyModels.PrivilegesPolicy getPrivilegesPolicy(String name) {
        return new SpritesPolicyModels.PrivilegesPolicy(
            http.sendForObject(new SpritesRequest('GET', PRIVILEGES_PATH).pathParam('name', name))
        );
    }

    /**
     * @description Replaces the privileges policy. `POST /v1/sprites/{name}/policy/privileges`.
     * @param name Sprite name.
     * @param policy The policy.
     */
    public void setPrivilegesPolicy(String name, SpritesPolicyModels.PrivilegesPolicy policy) {
        SpritesValidator.requireValue(policy, 'policy');
        http.sendForNoContent(
            new SpritesRequest('POST', PRIVILEGES_PATH).pathParam('name', name).jsonBody(policy.toMap())
        );
    }

    /**
     * @description Removes the privileges policy. `DELETE /v1/sprites/{name}/policy/privileges`.
     * @param name Sprite name.
     */
    public void deletePrivilegesPolicy(String name) {
        http.sendForNoContent(new SpritesRequest('DELETE', PRIVILEGES_PATH).pathParam('name', name));
    }

    /**
     * @description Gets the resources policy. `GET /v1/sprites/{name}/policy/resources`.
     * @param name Sprite name.
     * @return The policy.
     */
    public SpritesPolicyModels.ResourcesPolicy getResourcesPolicy(String name) {
        return new SpritesPolicyModels.ResourcesPolicy(
            http.sendForObject(new SpritesRequest('GET', RESOURCES_PATH).pathParam('name', name))
        );
    }

    /**
     * @description Replaces the resources policy. `POST /v1/sprites/{name}/policy/resources`.
     * @param name Sprite name.
     * @param policy The policy. If memoryAutoscale is set, memoryLimitMb is required.
     * If both are null, the body is an empty object.
     */
    public void setResourcesPolicy(String name, SpritesPolicyModels.ResourcesPolicy policy) {
        SpritesValidator.requireValue(policy, 'policy');
        if (policy.memoryAutoscale != null) {
            SpritesValidator.requireValue(policy.memoryLimitMb, 'memoryLimitMb');
        }
        http.sendForNoContent(
            new SpritesRequest('POST', RESOURCES_PATH).pathParam('name', name).jsonBody(policy.toMap())
        );
    }

    /**
     * @description Removes the resources policy. `DELETE /v1/sprites/{name}/policy/resources`.
     * @param name Sprite name.
     */
    public void deleteResourcesPolicy(String name) {
        http.sendForNoContent(new SpritesRequest('DELETE', RESOURCES_PATH).pathParam('name', name));
    }
}
