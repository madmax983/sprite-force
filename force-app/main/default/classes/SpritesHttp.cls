/**
 * @description Transport of the Sprites client. Only this class calls `Http.send`.
 */
public with sharing class SpritesHttp {
    private static final Set<String> BODY_METHODS = new Set<String>{ 'POST', 'PUT', 'PATCH' };
    private static final Pattern QUERY = Pattern.compile('\\?[^\\s]*');
    private final SpritesConfig config;

    /**
     * @description Makes the transport.
     * @param config The config.
     */
    public SpritesHttp(SpritesConfig config) {
        if (config == null) {
            throw new SpritesException('Sprites: config is required.');
        }
        this.config = config;
    }

    /** @description Gives the config. @return The config. */
    public SpritesConfig getConfig() {
        return config;
    }

    /**
     * @description Sends the request.
     * @param request The request.
     * @return The response. The status is 2xx.
     */
    public HttpResponse send(SpritesRequest request) {
        HttpRequest req = new HttpRequest();
        req.setMethod(request.getMethod());
        req.setEndpoint(request.buildEndpoint(config.getBaseUrl()));
        req.setTimeout(config.getTimeoutMs());
        req.setHeader('Accept', request.getAccept());
        String auth = config.getAuthorizationHeader();
        if (auth != null) {
            req.setHeader('Authorization', auth);
        }
        Map<String, String> headers = request.getHeaders();
        for (String name : headers.keySet()) {
            req.setHeader(name, headers.get(name));
        }
        if (request.getBodyBlob() != null) {
            req.setBodyAsBlob(request.getBodyBlob());
            req.setHeader('Content-Type', request.getContentType());
        } else if (request.getBodyString() != null) {
            req.setBody(request.getBodyString());
            req.setHeader('Content-Type', request.getContentType());
        } else if (BODY_METHODS.contains(request.getMethod())) {
            req.setBody('');
        }

        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (CalloutException e) {
            // Do not chain the cause. Its message can hold the full endpoint with secret query values.
            throw new SpritesException(
                'Sprites: callout failed (' + e.getTypeName() + '): ' + hideQuery(e.getMessage())
            );
        }
        Integer status = res.getStatusCode();
        if (status < 200 || status > 299) {
            throw SpritesApiException.fromResponse(res);
        }
        return res;
    }

    /**
     * @description Sends the request and parses a JSON object.
     * @param request The request.
     * @return The object.
     */
    public Map<String, Object> sendForObject(SpritesRequest request) {
        return SpritesJson.parseObject(send(request).getBody());
    }

    /**
     * @description Sends the request and parses a JSON array. `null` gives an empty list.
     * @param request The request.
     * @return The array.
     */
    public List<Object> sendForArray(SpritesRequest request) {
        return SpritesJson.parseArray(send(request).getBody());
    }

    /**
     * @description Sends the request and ignores the body.
     * @param request The request.
     */
    public void sendForNoContent(SpritesRequest request) {
        send(request);
    }

    /**
     * @description Sends an action request and parses NDJSON events.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param request The request.
     * @return The events. Keepalive events are removed.
     */
    public List<Map<String, Object>> sendForActionEvents(SpritesRequest request) {
        List<Map<String, Object>> events = sendForReadEvents(request);
        throwOnErrorEvent(events);
        return events;
    }

    /**
     * @description Sends a read request and parses NDJSON events. Does not throw on an `error` event.
     * @param request The request.
     * @return The events. Keepalive events are removed.
     */
    public List<Map<String, Object>> sendForReadEvents(SpritesRequest request) {
        request.accept('application/x-ndjson');
        return SpritesJson.parseNdjson(send(request).getBody());
    }

    /**
     * @description Throws SpritesStreamException if an event has type `error`.
     * @param events The events.
     */
    public static void throwOnErrorEvent(List<Map<String, Object>> events) {
        for (Map<String, Object> event : events) {
            if ('error'.equals(event.get('type'))) {
                throw SpritesStreamException.fromEvents(events, event);
            }
        }
    }

    /**
     * @description Removes query strings from text. Query values can hold secrets, for example exec env values.
     * @param text The text. Can be null.
     * @return The text with each query string replaced by `?***`.
     */
    private static String hideQuery(String text) {
        return text == null ? null : QUERY.matcher(text).replaceAll('?***');
    }
}
