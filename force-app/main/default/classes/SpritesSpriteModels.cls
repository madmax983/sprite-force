/**
 * @description Models of the sprite operations.
 * Boolean setters copy API fields. They are not behavior flags.
 */
@SuppressWarnings('PMD.AvoidBooleanMethodParameters')
public with sharing class SpritesSpriteModels {
    /** @description Runtime `default`. */
    public static final String RUNTIME_DEFAULT = 'default';
    /** @description Runtime `dev`. */
    public static final String RUNTIME_DEV = 'dev';
    /** @description Runtime `dedicated`. */
    public static final String RUNTIME_DEDICATED = 'dedicated';
    /** @description Status `cold`. */
    public static final String STATUS_COLD = 'cold';
    /** @description Status `warm`. */
    public static final String STATUS_WARM = 'warm';
    /** @description Status `running`. */
    public static final String STATUS_RUNNING = 'running';
    /** @description Status `suspended`. */
    public static final String STATUS_SUSPENDED = 'suspended';
    /** @description Status `deleting`. */
    public static final String STATUS_DELETING = 'deleting';
    /** @description Status `error`. */
    public static final String STATUS_ERROR = 'error';
    /** @description URL auth `sprite`: only users with access. */
    public static final String URL_AUTH_SPRITE = 'sprite';
    /** @description URL auth `public`: all users. */
    public static final String URL_AUTH_PUBLIC = 'public';
    /** @description Private access for admins. */
    public static final String PRIVATE_ACCESS_ADMINS = 'admins';
    /** @description Private access for the organization. */
    public static final String PRIVATE_ACCESS_ORGANIZATION = 'organization';
    /** @description Backend `sprites_1`. */
    public static final String BACKEND_SPRITES_1 = 'sprites_1';
    /** @description Backend `sprites_2`. */
    public static final String BACKEND_SPRITES_2 = 'sprites_2';

    /**
     * @description URL access settings.
     */
    public class UrlSettings {
        /** @description `sprite` or `public`. */
        public String auth;
        /** @description `admins` or `organization`. */
        public String privateAccess;

        /**
         * @description Makes settings.
         * @param auth `sprite` or `public`.
         * @param privateAccess `admins`, `organization`, or null.
         */
        public UrlSettings(String auth, String privateAccess) {
            this.auth = auth;
            this.privateAccess = privateAccess;
        }

        /**
         * @description Reads settings from JSON.
         * @param m The JSON map.
         */
        public UrlSettings(Map<String, Object> m) {
            this(SpritesJson.getString(m, 'auth'), SpritesJson.getString(m, 'private_access'));
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'auth', auth);
            SpritesJson.putIfNotNull(m, 'private_access', privateAccess);
            return m;
        }
    }

    /**
     * @description A sprite.
     */
    public class Sprite {
        /** @description Sprite ID. */
        public String id;
        /** @description Name in the organization. */
        public String name;
        /** @description Organization slug. */
        public String organization;
        /** @description Runtime status. See the STATUS constants. */
        public String status;
        /** @description HTTP URL, or null. */
        public String url;
        /** @description Version, or null. */
        public String version;
        /** @description Environment image version, or null. */
        public String environmentVersion;
        /** @description `sprites_1` or `sprites_2`, or null. */
        public String backend;
        /** @description Labels, or null when empty. */
        public List<String> labels;
        /** @description URL access settings. */
        public UrlSettings urlSettings;
        /** @description Creation time. */
        public Datetime createdAt;
        /** @description Last update time. */
        public Datetime updatedAt;
        /** @description Last time seen running, or null. */
        public Datetime lastRunningAt;
        /** @description Last time seen warming, or null. */
        public Datetime lastWarmingAt;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a sprite from JSON.
         * @param m The JSON map.
         */
        public Sprite(Map<String, Object> m) {
            raw = m;
            id = SpritesJson.getString(m, 'id');
            name = SpritesJson.getString(m, 'name');
            organization = SpritesJson.getString(m, 'organization');
            status = SpritesJson.getString(m, 'status');
            url = SpritesJson.getString(m, 'url');
            version = SpritesJson.getString(m, 'version');
            environmentVersion = SpritesJson.getString(m, 'environment_version');
            backend = SpritesJson.getString(m, 'backend');
            labels = SpritesJson.getStringList(m, 'labels');
            Map<String, Object> settings = SpritesJson.getMap(m, 'url_settings');
            urlSettings = settings == null ? null : new UrlSettings(settings);
            createdAt = SpritesJson.getDatetime(m, 'created_at');
            updatedAt = SpritesJson.getDatetime(m, 'updated_at');
            lastRunningAt = SpritesJson.getDatetime(m, 'last_running_at');
            lastWarmingAt = SpritesJson.getDatetime(m, 'last_warming_at');
        }
    }

    /**
     * @description One page of sprites.
     */
    public class SpriteList {
        /** @description Sprites of this page. Never null. */
        public List<Sprite> sprites;
        /** @description True if more pages exist. */
        public Boolean hasMore;
        /** @description Token of the next page, or null. */
        public String nextContinuationToken;
        /** @description Organization slug. */
        public String organizationName;
        /** @description Count of running sprites on this page. */
        public Integer running;
        /** @description Count of warm sprites on this page. */
        public Integer warm;
        /** @description Count of cold sprites on this page. */
        public Integer cold;
        /** @description Count of suspended sprites on this page. */
        public Integer suspended;
        /** @description Organization active sprite limit, or null. */
        public Integer runningLimit;
        /** @description Organization warm sprite limit, or null. */
        public Integer warmLimit;
        /** @description Page size. */
        public Integer pageSize;
        /** @description Token of the next page from `pagination`, or null. */
        public String nextPageToken;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a page from JSON.
         * @param m The JSON map.
         */
        public SpriteList(Map<String, Object> m) {
            raw = m;
            sprites = new List<Sprite>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'sprites')) {
                sprites.add(new Sprite(item));
            }
            hasMore = SpritesJson.getBoolean(m, 'has_more') == true;
            nextContinuationToken = SpritesJson.getString(m, 'next_continuation_token');
            organizationName = SpritesJson.getString(m, 'name');
            running = SpritesJson.getInteger(m, 'running');
            warm = SpritesJson.getInteger(m, 'warm');
            cold = SpritesJson.getInteger(m, 'cold');
            suspended = SpritesJson.getInteger(m, 'suspended');
            runningLimit = SpritesJson.getInteger(m, 'running_limit');
            warmLimit = SpritesJson.getInteger(m, 'warm_limit');
            Map<String, Object> pagination = SpritesJson.getMap(m, 'pagination');
            pageSize = SpritesJson.getInteger(pagination, 'page_size');
            nextPageToken = SpritesJson.getString(pagination, 'next_page_token');
        }
    }

    /**
     * @description Filter and page settings of `listSprites`.
     */
    public class ListSpritesRequest {
        /** @description Name prefix filter. */
        public String prefix;
        /** @description Page size, 1 to 500. */
        public Integer maxResults;
        /** @description Token from the previous page. */
        public String continuationToken;
    }

    /**
     * @description Body of `createSprite`.
     */
    public class CreateSpriteRequest {
        /** @description Unique name. Required. */
        public String name;
        /** @description Labels. */
        public List<String> labels;
        /** @description Runtime. See the RUNTIME constants. */
        public String runtime;
        /** @description Start after create. The API default is true. */
        public Boolean start;
        /** @description Wait for capacity. The API default is false. */
        public Boolean waitForCapacity;
        /** @description URL access settings. */
        public UrlSettings urlSettings;

        /**
         * @description Makes a request.
         * @param name Unique name.
         */
        public CreateSpriteRequest(String name) {
            this.name = name;
        }

        /** @description Sets labels. @param labels Labels. @return This request. */
        public CreateSpriteRequest withLabels(List<String> labels) {
            this.labels = labels;
            return this;
        }

        /** @description Sets the runtime. @param runtime Runtime. @return This request. */
        public CreateSpriteRequest withRuntime(String runtime) {
            this.runtime = runtime;
            return this;
        }

        /** @description Sets the start flag. @param start Flag. @return This request. */
        public CreateSpriteRequest withStart(Boolean start) {
            this.start = start;
            return this;
        }

        /** @description Sets the capacity wait flag. @param waitForCapacity Flag. @return This request. */
        public CreateSpriteRequest withWaitForCapacity(Boolean waitForCapacity) {
            this.waitForCapacity = waitForCapacity;
            return this;
        }

        /** @description Sets URL settings. @param urlSettings Settings. @return This request. */
        public CreateSpriteRequest withUrlSettings(UrlSettings urlSettings) {
            this.urlSettings = urlSettings;
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>{ 'name' => name };
            SpritesJson.putIfNotNull(m, 'labels', labels);
            SpritesJson.putIfNotNull(m, 'runtime', runtime);
            SpritesJson.putIfNotNull(m, 'start', start);
            SpritesJson.putIfNotNull(m, 'wait_for_capacity', waitForCapacity);
            SpritesJson.putIfNotNull(m, 'url_settings', urlSettings == null ? null : urlSettings.toMap());
            return m;
        }
    }

    /**
     * @description Body of `updateSprite`.
     */
    public class UpdateSpriteRequest {
        /** @description Labels that replace the current labels. */
        public List<String> labels;
        /** @description URL access settings. */
        public UrlSettings urlSettings;

        /** @description Sets labels. @param labels Labels. @return This request. */
        public UpdateSpriteRequest withLabels(List<String> labels) {
            this.labels = labels;
            return this;
        }

        /** @description Sets URL settings. @param urlSettings Settings. @return This request. */
        public UpdateSpriteRequest withUrlSettings(UrlSettings urlSettings) {
            this.urlSettings = urlSettings;
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>();
            SpritesJson.putIfNotNull(m, 'labels', labels);
            SpritesJson.putIfNotNull(m, 'url_settings', urlSettings == null ? null : urlSettings.toMap());
            return m;
        }
    }
}
