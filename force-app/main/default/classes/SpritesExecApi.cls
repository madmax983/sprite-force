/**
 * @description Command operations: run, list sessions, kill.
 */
public with sharing class SpritesExecApi {
    private static final String OCTET_STREAM = 'application/octet-stream';
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesExecApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Runs a command and waits for it to end. `POST /v1/sprites/{name}/exec`.
     * The Apex callout timeout (maximum 120 s) limits the run time.
     * @param name Sprite name.
     * @param request The command settings.
     * @return The decoded output.
     */
    public SpritesExecModels.ExecResult execCommand(String name, SpritesExecModels.ExecRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/exec')
            .pathParam('name', name)
            .queryParams('cmd', request.command)
            .queryParam('path', request.path)
            .queryParam('stdin', request.stdin == null ? null : true)
            .queryParams('env', request.env)
            .queryParam('dir', request.dir)
            .accept(OCTET_STREAM);
        if (request.stdin != null) {
            req.blobBody(request.stdin, OCTET_STREAM);
        }
        return new SpritesExecModels.ExecResult(http.send(req).getBodyAsBlob());
    }

    /**
     * @description Lists active exec sessions. `GET /v1/sprites/{name}/exec`.
     * @param name Sprite name.
     * @return The sessions.
     */
    public SpritesExecModels.ExecSessionList listExecSessions(String name) {
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}/exec').pathParam('name', name);
        return new SpritesExecModels.ExecSessionList(http.sendForObject(req));
    }

    /**
     * @description Kills an exec session. `POST /v1/sprites/{name}/exec/{session_id}/kill`.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param name Sprite name.
     * @param sessionId Session ID.
     * @param signal Signal name, for example `SIGTERM`. Can be null.
     * @param timeout Wait time, for example `10s`. Can be null.
     * @return The events.
     */
    public List<SpritesExecModels.ExecKillEvent> killExecSession(
        String name,
        String sessionId,
        String signal,
        String timeout
    ) {
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/exec/{session_id}/kill')
            .pathParam('name', name)
            .pathParam('session_id', sessionId)
            .queryParam('signal', signal)
            .queryParam('timeout', timeout);
        List<SpritesExecModels.ExecKillEvent> events = new List<SpritesExecModels.ExecKillEvent>();
        for (Map<String, Object> m : http.sendForActionEvents(req)) {
            events.add(new SpritesExecModels.ExecKillEvent(m));
        }
        return events;
    }
}
