/**
 * @description The client throws this exception when the Sprites API returns a status that is not 2xx.
 * The parser reads all error shapes of the API. The parser never throws.
 */
public class SpritesApiException extends SpritesException {
    private static final Integer MAX_TEXT_LENGTH = 500;
    private static final Pattern CODE_PATTERN = Pattern.compile('^[a-z][a-z0-9]*(_[a-z0-9]+)+$');
    private static final Set<Integer> RETRYABLE_STATUS = new Set<Integer>{ 408, 429, 502, 503, 504 };

    /** @description HTTP status code. */
    public Integer statusCode { get; private set; }
    /** @description Machine-readable error code, or null. */
    public String errorCode { get; private set; }
    /** @description Retry flag from the API, or null. Use isRetryable(). */
    public Boolean retryable { get; private set; }
    /** @description Seconds to wait before a retry, or null. */
    public Integer retryAfterSeconds { get; private set; }
    /** @description Request ID, or null. */
    public String requestId { get; private set; }
    /** @description Full response body. Never null. */
    public String responseBody { get; private set; }
    /** @description Parsed JSON body, or null if the body is not a JSON object. */
    public Map<String, Object> errorData { get; private set; }
    /** @description `details` of the `Error` envelope, or null. */
    public Map<String, Object> details { get; private set; }

    /**
     * @description Tells if a retry can succeed.
     * If the API sets `retryable`, this method returns it. If not, the HTTP status sets the result.
     * @return True for a retryable error.
     */
    public Boolean isRetryable() {
        if (retryable != null) {
            return retryable;
        }
        return RETRYABLE_STATUS.contains(statusCode);
    }

    /**
     * @description Makes the exception from an HTTP response.
     * @param res The HTTP response.
     * @return The exception.
     */
    public static SpritesApiException fromResponse(HttpResponse res) {
        Integer status = res.getStatusCode();
        String body = res.getBody() == null ? '' : res.getBody();
        ParsedError parsed = parse(body);

        String text = parsed.text;
        if (String.isBlank(text)) {
            text = 'HTTP ' + status;
        }
        SpritesApiException e = new SpritesApiException(
            'Sprites API error ' + status + (parsed.code == null ? '' : ' (' + parsed.code + ')') + ': ' + text
        );
        e.statusCode = status;
        e.errorCode = parsed.code;
        e.retryable = parsed.retryable;
        e.retryAfterSeconds = parsed.retryAfter != null
            ? parsed.retryAfter
            : parseSeconds(res.getHeader('Retry-After'));
        e.requestId = parsed.requestId != null ? parsed.requestId : res.getHeader('X-Request-Id');
        e.responseBody = body;
        e.errorData = parsed.data;
        e.details = parsed.details;
        return e;
    }

    private static ParsedError parse(String body) {
        ParsedError result = new ParsedError();
        Object value = null;
        try {
            value = String.isBlank(body) ? null : JSON.deserializeUntyped(body);
        } catch (JSONException ex) {
            value = null;
        }
        try {
            if (value instanceof Map<String, Object>) {
                readMap((Map<String, Object>) value, result);
                return result;
            }
            if (value instanceof String) {
                result.text = ((String) value).abbreviate(MAX_TEXT_LENGTH);
                return result;
            }
        } catch (Exception ex) {
            // Fall back to the raw text. The parser must not hide the API error.
            result = new ParsedError();
        }
        result.text = body.trim().abbreviate(MAX_TEXT_LENGTH);
        return result;
    }

    private static void readMap(Map<String, Object> data, ParsedError result) {
        result.data = data;
        Object error = data.get('error');
        if (error instanceof Map<String, Object>) {
            Map<String, Object> envelope = (Map<String, Object>) error;
            result.code = SpritesJson.getString(envelope, 'code');
            result.text = SpritesJson.getString(envelope, 'message');
            result.requestId = SpritesJson.getString(envelope, 'request_id');
            result.details = SpritesJson.getMap(envelope, 'details');
            return;
        }
        result.code = SpritesJson.getString(data, 'code');
        String errorText = SpritesJson.getString(data, 'error');
        if (result.code == null && errorText != null && CODE_PATTERN.matcher(errorText).matches()) {
            result.code = errorText;
        }
        result.retryable = SpritesJson.getBoolean(data, 'retryable');
        result.retryAfter = safeInteger(data, 'retry_after_seconds');
        result.requestId = SpritesJson.getString(data, 'request_id');

        List<String> parts = new List<String>();
        addDistinct(parts, SpritesJson.getString(data, 'error'));
        addDistinct(parts, SpritesJson.getString(data, 'message'));
        addDistinct(parts, SpritesJson.getString(data, 'detail'));
        if (parts.isEmpty()) {
            addDistinct(parts, SpritesJson.getString(data, 'title'));
        }
        addDistinct(parts, describeErrors(data.get('errors')));
        String text = String.join(parts, ' - ');
        String path = SpritesJson.getString(data, 'path');
        if (path != null) {
            text += ' (path: ' + path + ')';
        }
        result.text = text.abbreviate(MAX_TEXT_LENGTH);
    }

    private static String describeErrors(Object errors) {
        if (errors instanceof List<Object>) {
            List<String> items = new List<String>();
            for (Object item : (List<Object>) errors) {
                items.add(String.valueOf(item));
            }
            return String.join(items, '; ');
        }
        if (errors instanceof Map<String, Object>) {
            List<String> items = new List<String>();
            Map<String, Object> byField = (Map<String, Object>) errors;
            for (String field : byField.keySet()) {
                Object messages = byField.get(field);
                String text = messages instanceof List<Object>
                    ? String.join((List<Object>) messages, ', ')
                    : String.valueOf(messages);
                items.add(field + ': ' + text);
            }
            return String.join(items, '; ');
        }
        return null;
    }

    private static void addDistinct(List<String> parts, String value) {
        if (String.isNotBlank(value) && !parts.contains(value)) {
            parts.add(value);
        }
    }

    private static Integer parseSeconds(String value) {
        if (String.isBlank(value) || !value.trim().isNumeric() || value.trim().length() > 9) {
            return null;
        }
        return Integer.valueOf(value.trim());
    }

    private static Integer safeInteger(Map<String, Object> data, String key) {
        try {
            return SpritesJson.getInteger(data, key);
        } catch (SpritesException e) {
            // A bad optional field must not hide the other fields. The value stays in errorData.
            return null;
        }
    }

    private class ParsedError {
        String text;
        String code;
        Boolean retryable;
        Integer retryAfter;
        String requestId;
        Map<String, Object> data;
        Map<String, Object> details;
    }
}
