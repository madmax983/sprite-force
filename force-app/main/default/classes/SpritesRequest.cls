/**
 * @description One HTTP request to the Sprites API. It encodes path and query values.
 */
public with sharing class SpritesRequest {
    private static final Set<String> METHODS = new Set<String>{ 'GET', 'POST', 'PUT', 'PATCH', 'DELETE' };
    private static final Pattern PLACEHOLDER = Pattern.compile('\\{[A-Za-z_]+\\}');
    private static final Set<String> DOT_SEGMENTS = new Set<String>{ '.', '..' };

    private final String method;
    private String path;
    private final List<String> queryParts = new List<String>();
    private final Map<String, String> headers = new Map<String, String>();
    private String bodyString;
    private Blob bodyBlob;
    private String contentType;
    private String acceptType = 'application/json';

    /**
     * @description Makes a request.
     * @param method GET, POST, PUT, PATCH, or DELETE.
     * @param pathTemplate The path, for example `/v1/sprites/{name}`.
     */
    public SpritesRequest(String method, String pathTemplate) {
        if (method == null || !METHODS.contains(method)) {
            throw new SpritesException('Sprites: HTTP method ' + method + ' is not supported.');
        }
        this.method = method;
        this.path = pathTemplate;
    }

    /**
     * @description Sets a path parameter. The value is encoded.
     * @param name The name in the template, with no braces.
     * @param value The value. It must not be blank.
     * @return This request.
     */
    public SpritesRequest pathParam(String name, String value) {
        String token = '{' + name + '}';
        if (!path.contains(token)) {
            throw new SpritesException('Sprites: unknown path parameter ' + name + '.');
        }
        if (String.isBlank(value)) {
            throw new SpritesException('Sprites: ' + name + ' is required.');
        }
        if (DOT_SEGMENTS.contains(value.trim())) {
            throw new SpritesException('Sprites: ' + name + ' must not be "." or "..".');
        }
        path = path.replace(token, encode(value));
        return this;
    }

    /**
     * @description Adds a query parameter. The request skips a null value.
     * @param key The key.
     * @param value Text, number, Boolean, or Datetime.
     * @return This request.
     */
    public SpritesRequest queryParam(String key, Object value) {
        if (value == null) {
            return this;
        }
        String text = value instanceof Datetime ? SpritesJson.formatDatetime((Datetime) value) : String.valueOf(value);
        queryParts.add(encode(key) + '=' + encode(text));
        return this;
    }

    /**
     * @description Adds one query parameter for each value. The request skips null values.
     * @param key The key.
     * @param values The values. Can be null.
     * @return This request.
     */
    public SpritesRequest queryParams(String key, List<String> values) {
        if (values == null) {
            return this;
        }
        for (String value : values) {
            queryParam(key, value);
        }
        return this;
    }

    /**
     * @description Sets a JSON body.
     * @param payload The value to serialize.
     * @return This request.
     */
    public SpritesRequest jsonBody(Object payload) {
        this.bodyString = JSON.serialize(payload);
        this.bodyBlob = null;
        this.contentType = 'application/json';
        return this;
    }

    /**
     * @description Sets a binary body.
     * @param body The bytes.
     * @param contentType The content type.
     * @return This request.
     */
    public SpritesRequest blobBody(Blob body, String contentType) {
        this.bodyBlob = body;
        this.bodyString = null;
        this.contentType = contentType;
        return this;
    }

    /**
     * @description Sets the `Accept` header.
     * @param acceptType The media type.
     * @return This request.
     */
    public SpritesRequest accept(String acceptType) {
        this.acceptType = acceptType;
        return this;
    }

    /**
     * @description Sets a header.
     * @param name The header name.
     * @param value The header value.
     * @return This request.
     */
    public SpritesRequest header(String name, String value) {
        headers.put(name, value);
        return this;
    }

    /**
     * @description Builds the full URL.
     * @param baseUrl The base URL.
     * @return The URL.
     */
    public String buildEndpoint(String baseUrl) {
        Matcher m = PLACEHOLDER.matcher(path);
        if (m.find()) {
            throw new SpritesException('Sprites: path parameter ' + m.group() + ' is not set.');
        }
        String url = baseUrl + path;
        if (!queryParts.isEmpty()) {
            url += '?' + String.join(queryParts, '&');
        }
        return url;
    }

    /** @description Gives the HTTP method. @return The method. */
    public String getMethod() {
        return method;
    }

    /** @description Gives the `Accept` value. @return The media type. */
    public String getAccept() {
        return acceptType;
    }

    /** @description Gives the extra headers. @return The headers. */
    public Map<String, String> getHeaders() {
        return headers;
    }

    /** @description Gives the text body. @return The body, or null. */
    public String getBodyString() {
        return bodyString;
    }

    /** @description Gives the binary body. @return The body, or null. */
    public Blob getBodyBlob() {
        return bodyBlob;
    }

    /** @description Gives the body content type. @return The content type, or null. */
    public String getContentType() {
        return contentType;
    }

    private static String encode(String value) {
        return EncodingUtil.urlEncode(value, 'UTF-8').replace('+', '%20');
    }
}
