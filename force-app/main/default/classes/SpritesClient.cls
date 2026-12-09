/**
 * @description Entry point of the Sprites API client.
 * Example: `new SpritesClient().sprites().getSprite('my-sprite');`
 */
public with sharing class SpritesClient {
    private final SpritesHttp http;
    private SpritesSpriteApi spriteApi;
    private SpritesCheckpointApi checkpointApi;
    private SpritesExecApi execApi;
    private SpritesFileSystemApi fileSystemApi;
    private SpritesPolicyApi policyApi;
    private SpritesServiceApi serviceApi;
    private SpritesUsageApi usageApi;
    private SpritesConnectorApi connectorApi;

    /**
     * @description Makes a client that uses the Named Credential `callout:Sprites`.
     */
    public SpritesClient() {
        this(new SpritesConfig());
    }

    /**
     * @description Makes a client with a config.
     * @param config The config.
     */
    public SpritesClient(SpritesConfig config) {
        this.http = new SpritesHttp(config);
    }

    /** @description Gives the config. @return The config. */
    public SpritesConfig getConfig() {
        return http.getConfig();
    }

    /** @description Sprite operations. @return The API. */
    public SpritesSpriteApi sprites() {
        if (spriteApi == null) {
            spriteApi = new SpritesSpriteApi(http);
        }
        return spriteApi;
    }

    /** @description Checkpoint operations. @return The API. */
    public SpritesCheckpointApi checkpoints() {
        if (checkpointApi == null) {
            checkpointApi = new SpritesCheckpointApi(http);
        }
        return checkpointApi;
    }

    /** @description Command operations. @return The API. */
    public SpritesExecApi exec() {
        if (execApi == null) {
            execApi = new SpritesExecApi(http);
        }
        return execApi;
    }

    /** @description File system operations. @return The API. */
    public SpritesFileSystemApi files() {
        if (fileSystemApi == null) {
            fileSystemApi = new SpritesFileSystemApi(http);
        }
        return fileSystemApi;
    }

    /** @description Network, privileges, and resources policy operations. @return The API. */
    public SpritesPolicyApi policies() {
        if (policyApi == null) {
            policyApi = new SpritesPolicyApi(http);
        }
        return policyApi;
    }

    /** @description Service operations. @return The API. */
    public SpritesServiceApi services() {
        if (serviceApi == null) {
            serviceApi = new SpritesServiceApi(http);
        }
        return serviceApi;
    }

    /** @description Usage operations. @return The API. */
    public SpritesUsageApi usage() {
        if (usageApi == null) {
            usageApi = new SpritesUsageApi(http);
        }
        return usageApi;
    }

    /** @description Connector operations. @return The API. */
    public SpritesConnectorApi connectors() {
        if (connectorApi == null) {
            connectorApi = new SpritesConnectorApi(http);
        }
        return connectorApi;
    }
}
