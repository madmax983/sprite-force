/**
 * @description Service operations: list, get, create, logs, start, stop, restart.
 */
public with sharing class SpritesServiceApi {
    private static final String SERVICE_PATH = '/v1/sprites/{name}/services/{service_name}';
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesServiceApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Lists services. `GET /v1/sprites/{name}/services`.
     * @param name Sprite name.
     * @return The services. Never null.
     */
    public List<SpritesServiceModels.Service> listServices(String name) {
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}/services').pathParam('name', name);
        List<SpritesServiceModels.Service> result = new List<SpritesServiceModels.Service>();
        for (Map<String, Object> m : SpritesJson.toMapList(http.sendForArray(req))) {
            result.add(new SpritesServiceModels.Service(m));
        }
        return result;
    }

    /**
     * @description Gets a service. `GET /v1/sprites/{name}/services/{service_name}`.
     * @param name Sprite name.
     * @param serviceName Service name.
     * @return The service.
     */
    public SpritesServiceModels.Service getService(String name, String serviceName) {
        return new SpritesServiceModels.Service(http.sendForObject(serviceRequest('GET', '', name, serviceName)));
    }

    /**
     * @description Creates and starts a service. `PUT /v1/sprites/{name}/services/{service_name}`.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param name Sprite name.
     * @param serviceName Service name.
     * @param request Service settings.
     * @param duration Log watch time after the start, for example `5s`. Can be null.
     * @return The start events, or alreadyRunning = true.
     */
    public SpritesServiceModels.ServiceStartResult createService(
        String name,
        String serviceName,
        SpritesServiceModels.ServiceRequest request,
        String duration
    ) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.cmd, 'cmd');
        SpritesRequest req = serviceRequest('PUT', '', name, serviceName)
            .queryParam('duration', duration)
            .jsonBody(request.toMap())
            .accept('application/x-ndjson, application/json');
        HttpResponse res = http.send(req);
        String body = res.getBody();
        SpritesServiceModels.ServiceStartResult result = new SpritesServiceModels.ServiceStartResult();
        String contentType = res.getHeader('Content-Type');
        if (contentType == null || !contentType.containsIgnoreCase('ndjson')) {
            Map<String, Object> single = tryParseObject(body);
            if (single != null && !single.containsKey('type')) {
                result.alreadyRunning = true;
                result.name = SpritesJson.getString(single, 'name');
                result.message = SpritesJson.getString(single, 'message');
                return result;
            }
        }
        List<Map<String, Object>> events = SpritesJson.parseNdjson(body);
        SpritesHttp.throwOnErrorEvent(events);
        result.events = toEvents(events);
        return result;
    }

    /**
     * @description Reads service logs. `GET /v1/sprites/{name}/services/{service_name}/logs`.
     * This method returns error events. It does not throw them.
     * @param name Sprite name.
     * @param serviceName Service name.
     * @param lines Count of past lines. Can be null.
     * @param duration Watch time, for example `5s`. Can be null.
     * @return The events.
     */
    public List<SpritesServiceModels.ServiceEvent> getServiceLogs(
        String name,
        String serviceName,
        Integer lines,
        String duration
    ) {
        SpritesRequest req = serviceRequest('GET', '/logs', name, serviceName)
            .queryParam('lines', lines)
            .queryParam('duration', duration);
        return toEvents(http.sendForReadEvents(req));
    }

    /**
     * @description Starts a service. `POST /v1/sprites/{name}/services/{service_name}/start`.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param name Sprite name.
     * @param serviceName Service name.
     * @param duration Log watch time. Can be null.
     * @return The events.
     */
    public List<SpritesServiceModels.ServiceEvent> startService(String name, String serviceName, String duration) {
        return toEvents(
            http.sendForActionEvents(
                serviceRequest('POST', '/start', name, serviceName).queryParam('duration', duration)
            )
        );
    }

    /**
     * @description Stops a service. `POST /v1/sprites/{name}/services/{service_name}/stop`.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param name Sprite name.
     * @param serviceName Service name.
     * @param timeout Wait time before a kill, for example `10s`. Can be null.
     * @return The events.
     */
    public List<SpritesServiceModels.ServiceEvent> stopService(String name, String serviceName, String timeout) {
        return toEvents(
            http.sendForActionEvents(serviceRequest('POST', '/stop', name, serviceName).queryParam('timeout', timeout))
        );
    }

    /**
     * @description Restarts a service. `POST /v1/sprites/{name}/services/{service_name}/restart`.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param name Sprite name.
     * @param serviceName Service name.
     * @param duration Log watch time. Can be null.
     * @return The events.
     */
    public List<SpritesServiceModels.ServiceEvent> restartService(String name, String serviceName, String duration) {
        return toEvents(
            http.sendForActionEvents(
                serviceRequest('POST', '/restart', name, serviceName).queryParam('duration', duration)
            )
        );
    }

    private static SpritesRequest serviceRequest(String method, String suffix, String name, String serviceName) {
        return new SpritesRequest(method, SERVICE_PATH + suffix)
            .pathParam('name', name)
            .pathParam('service_name', serviceName);
    }

    private static List<SpritesServiceModels.ServiceEvent> toEvents(List<Map<String, Object>> maps) {
        List<SpritesServiceModels.ServiceEvent> events = new List<SpritesServiceModels.ServiceEvent>();
        for (Map<String, Object> m : maps) {
            events.add(new SpritesServiceModels.ServiceEvent(m));
        }
        return events;
    }

    private static Map<String, Object> tryParseObject(String body) {
        try {
            return SpritesJson.parseObject(body);
        } catch (SpritesException e) {
            return null;
        }
    }
}
