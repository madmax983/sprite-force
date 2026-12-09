/**
 * @description Checkpoint operations: create, list, get, restore.
 */
public with sharing class SpritesCheckpointApi {
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesCheckpointApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Creates a checkpoint. `POST /v1/sprites/{name}/checkpoint`.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param name Sprite name.
     * @param comment Comment. Can be null.
     * @return The stream events.
     */
    public SpritesCheckpointModels.CheckpointResult createCheckpoint(String name, String comment) {
        Map<String, Object> body = new Map<String, Object>();
        SpritesJson.putIfNotNull(body, 'comment', comment);
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/checkpoint')
            .pathParam('name', name)
            .jsonBody(body);
        return new SpritesCheckpointModels.CheckpointResult(http.sendForActionEvents(req));
    }

    /**
     * @description Lists checkpoints, newest first. `GET /v1/sprites/{name}/checkpoints`.
     * @param name Sprite name.
     * @param request Filters. Can be null.
     * @return The checkpoints. Never null.
     */
    public List<SpritesCheckpointModels.Checkpoint> listCheckpoints(
        String name,
        SpritesCheckpointModels.ListCheckpointsRequest request
    ) {
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}/checkpoints').pathParam('name', name);
        if (request != null) {
            req.queryParam('includeAuto', request.includeAuto).queryParam('includeUnhealthy', request.includeUnhealthy);
        }
        List<SpritesCheckpointModels.Checkpoint> result = new List<SpritesCheckpointModels.Checkpoint>();
        for (Map<String, Object> m : SpritesJson.toMapList(http.sendForArray(req))) {
            result.add(new SpritesCheckpointModels.Checkpoint(m));
        }
        return result;
    }

    /**
     * @description Finds the checkpoints that descend from a version.
     * `GET /v1/sprites/{name}/checkpoints?history=`.
     * @param name Sprite name.
     * @param history The version to match.
     * @return Matching checkpoint IDs.
     */
    public List<String> findCheckpointsByHistory(String name, String history) {
        SpritesValidator.requireText(history, 'history');
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}/checkpoints')
            .pathParam('name', name)
            .queryParam('history', history)
            .accept('text/plain');
        List<String> ids = new List<String>();
        String body = http.send(req).getBody();
        for (String line : (body == null ? '' : body).split('\n')) {
            if (String.isNotBlank(line)) {
                ids.add(line.trim());
            }
        }
        return ids;
    }

    /**
     * @description Gets a checkpoint. `GET /v1/sprites/{name}/checkpoints/{checkpoint_id}`.
     * @param name Sprite name.
     * @param checkpointId Checkpoint ID.
     * @return The checkpoint.
     */
    public SpritesCheckpointModels.Checkpoint getCheckpoint(String name, String checkpointId) {
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}/checkpoints/{checkpoint_id}')
            .pathParam('name', name)
            .pathParam('checkpoint_id', checkpointId);
        return new SpritesCheckpointModels.Checkpoint(http.sendForObject(req));
    }

    /**
     * @description Restores a checkpoint. `POST /v1/sprites/{name}/checkpoints/{checkpoint_id}/restore`.
     * @throws SpritesStreamException If the stream has an `error` event.
     * @param name Sprite name.
     * @param checkpointId Checkpoint ID.
     * @return The stream events.
     */
    public SpritesCheckpointModels.CheckpointResult restoreCheckpoint(String name, String checkpointId) {
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/checkpoints/{checkpoint_id}/restore')
            .pathParam('name', name)
            .pathParam('checkpoint_id', checkpointId);
        return new SpritesCheckpointModels.CheckpointResult(http.sendForActionEvents(req));
    }
}
