/**
 * @description Usage operations of the organization and of sprites.
 */
public with sharing class SpritesUsageApi {
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesUsageApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Reads organization usage. `GET /v1/usage`.
     * @param request Period and grouping.
     * @return The report.
     */
    public SpritesUsageModels.UsageReport getUsage(SpritesUsageModels.UsageRequest request) {
        validate(request);
        SpritesRequest req = new SpritesRequest('GET', '/v1/usage')
            .queryParam('start', request.startTime)
            .queryParam('end', request.endTime)
            .queryParam('interval', request.interval)
            .queryParam('group_by', request.groupBy);
        return new SpritesUsageModels.UsageReport(http.sendForObject(req));
    }

    /**
     * @description Reads the usage of one sprite. `GET /v1/usage/{sprite}`. groupBy is ignored.
     * @param spriteRef Sprite reference.
     * @param request Period.
     * @return The report.
     */
    public SpritesUsageModels.UsageReport getSpriteUsage(String spriteRef, SpritesUsageModels.UsageRequest request) {
        validate(request);
        SpritesRequest req = new SpritesRequest('GET', '/v1/usage/{sprite}')
            .pathParam('sprite', spriteRef)
            .queryParam('start', request.startTime)
            .queryParam('end', request.endTime)
            .queryParam('interval', request.interval);
        return new SpritesUsageModels.UsageReport(http.sendForObject(req));
    }

    /**
     * @description Lists sprites with usage in a period. `GET /v1/usage/filters/sprites`.
     * @param startTime Start. Required.
     * @param endTime End. Can be null.
     * @return The sprite references.
     */
    public SpritesUsageModels.UsageSprites listUsageSprites(Datetime startTime, Datetime endTime) {
        SpritesValidator.requireValue(startTime, 'start');
        SpritesRequest req = new SpritesRequest('GET', '/v1/usage/filters/sprites')
            .queryParam('start', startTime)
            .queryParam('end', endTime);
        return new SpritesUsageModels.UsageSprites(http.sendForObject(req));
    }

    private static void validate(SpritesUsageModels.UsageRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireValue(request.startTime, 'start');
    }
}
