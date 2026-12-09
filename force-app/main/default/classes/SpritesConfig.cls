/**
 * @description Settings of the Sprites client: base URL, token, and timeout.
 * The default base URL is the Named Credential `callout:Sprites`.
 */
public with sharing class SpritesConfig {
    /** @description Default base URL. The Named Credential adds the token. */
    public static final String DEFAULT_BASE_URL = 'callout:Sprites';
    /** @description Maximum Apex callout timeout in milliseconds. */
    public static final Integer MAX_TIMEOUT_MS = 120000;

    private final String baseUrl;
    private Integer timeoutMs = MAX_TIMEOUT_MS;
    private String bearerToken;

    /**
     * @description Makes a config that uses the Named Credential `callout:Sprites`.
     */
    public SpritesConfig() {
        this(DEFAULT_BASE_URL);
    }

    /**
     * @description Makes a config with a base URL, for example `https://api.sprites.dev`.
     * @param baseUrl The base URL. The config removes a trailing slash.
     */
    public SpritesConfig(String baseUrl) {
        String value = baseUrl == null ? '' : baseUrl.trim();
        while (value.endsWith('/')) {
            value = value.removeEnd('/');
        }
        if (String.isBlank(value)) {
            throw new SpritesException('Sprites: baseUrl is required.');
        }
        this.baseUrl = value;
    }

    /**
     * @description Sets a bearer token. Use it only with a direct URL. Do not put a token in code.
     * @param token The organization token.
     * @return This config.
     */
    public SpritesConfig withBearerToken(String token) {
        if (String.isBlank(token)) {
            throw new SpritesException('Sprites: token is required.');
        }
        if (baseUrl.startsWithIgnoreCase('callout:')) {
            throw new SpritesException(
                'Sprites: do not set a token with a Named Credential. The Named Credential sends the token.'
            );
        }
        this.bearerToken = token.trim();
        return this;
    }

    /**
     * @description Sets the callout timeout.
     * @param timeoutMs Milliseconds, from 1 to 120000.
     * @return This config.
     */
    public SpritesConfig withTimeout(Integer timeoutMs) {
        if (timeoutMs == null || timeoutMs < 1 || timeoutMs > MAX_TIMEOUT_MS) {
            throw new SpritesException('Sprites: timeout must be from 1 to ' + MAX_TIMEOUT_MS + ' ms.');
        }
        this.timeoutMs = timeoutMs;
        return this;
    }

    /**
     * @description Gives the base URL.
     * @return The base URL, with no trailing slash.
     */
    public String getBaseUrl() {
        return baseUrl;
    }

    /**
     * @description Gives the callout timeout.
     * @return Milliseconds.
     */
    public Integer getTimeoutMs() {
        return timeoutMs;
    }

    /**
     * @description Tells if the config has a bearer token.
     * @return True if a token is set.
     */
    public Boolean hasBearerToken() {
        return bearerToken != null;
    }

    /**
     * @description Gives the `Authorization` header value.
     * @return `Bearer <token>`, or null if no token is set.
     */
    public String getAuthorizationHeader() {
        return bearerToken == null ? null : 'Bearer ' + bearerToken;
    }

    /**
     * @description Gives a text form that hides the token.
     * @return The text.
     */
    public override String toString() {
        return 'SpritesConfig[baseUrl=' +
            baseUrl +
            ', timeoutMs=' +
            timeoutMs +
            ', bearerToken=' +
            (bearerToken == null ? 'null' : '***') +
            ']';
    }
}
