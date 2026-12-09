/**
 * @description Sprite operations: list, get, create, update, delete.
 */
public with sharing class SpritesSpriteApi {
    private static final Integer MAX_PAGE_SIZE = 500;
    @TestVisible
    private static Integer calloutsLeftForTest;
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesSpriteApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Lists one page of sprites. `GET /v1/sprites`.
     * @param request Filter and page settings. Can be null.
     * @return The page.
     */
    public SpritesSpriteModels.SpriteList listSprites(SpritesSpriteModels.ListSpritesRequest request) {
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites');
        if (request != null) {
            req.queryParam('prefix', request.prefix)
                .queryParam('max_results', request.maxResults)
                .queryParam('continuation_token', request.continuationToken);
        }
        return new SpritesSpriteModels.SpriteList(http.sendForObject(req));
    }

    /**
     * @description Lists all sprites. Follows continuation tokens. Each page uses one callout.
     * @param prefix Name prefix filter. Can be null.
     * @param maxPages Maximum pages to read. Must be 1 or more.
     * @return All sprites.
     * @throws SpritesException If more pages exist after maxPages, or if no callouts are left.
     */
    public List<SpritesSpriteModels.Sprite> listAllSprites(String prefix, Integer maxPages) {
        if (maxPages == null || maxPages < 1) {
            throw new SpritesException('Sprites: maxPages must be 1 or more.');
        }
        List<SpritesSpriteModels.Sprite> all = new List<SpritesSpriteModels.Sprite>();
        String token = null;
        for (Integer page = 0; page < maxPages; page++) {
            Integer calloutsLeft = calloutsLeftForTest == null
                ? Limits.getLimitCallouts() - Limits.getCallouts()
                : calloutsLeftForTest;
            if (calloutsLeft < 1) {
                throw new SpritesException('Sprites: the callout limit stops listSprites.');
            }
            SpritesSpriteModels.ListSpritesRequest request = new SpritesSpriteModels.ListSpritesRequest();
            request.prefix = prefix;
            request.maxResults = MAX_PAGE_SIZE;
            request.continuationToken = token;
            SpritesSpriteModels.SpriteList result = listSprites(request);
            all.addAll(result.sprites);
            token = result.nextContinuationToken;
            if (!result.hasMore || String.isBlank(token)) {
                return all;
            }
        }
        throw new SpritesException(
            'Sprites: more sprites exist after ' + maxPages + ' page(s). Increase maxPages or use listSprites.'
        );
    }

    /**
     * @description Gets a sprite. `GET /v1/sprites/{name}`.
     * @param name Sprite name.
     * @return The sprite.
     */
    public SpritesSpriteModels.Sprite getSprite(String name) {
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}').pathParam('name', name);
        return new SpritesSpriteModels.Sprite(http.sendForObject(req));
    }

    /**
     * @description Creates a sprite. `POST /v1/sprites`.
     * @param request The create settings.
     * @return The new sprite.
     */
    public SpritesSpriteModels.Sprite createSprite(SpritesSpriteModels.CreateSpriteRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.name, 'name');
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites').jsonBody(request.toMap());
        return new SpritesSpriteModels.Sprite(http.sendForObject(req));
    }

    /**
     * @description Updates labels and URL settings. `PUT /v1/sprites/{name}`.
     * @param name Sprite name.
     * @param request The update settings.
     * @return The updated sprite.
     */
    public SpritesSpriteModels.Sprite updateSprite(String name, SpritesSpriteModels.UpdateSpriteRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesRequest req = new SpritesRequest('PUT', '/v1/sprites/{name}')
            .pathParam('name', name)
            .jsonBody(request.toMap());
        return new SpritesSpriteModels.Sprite(http.sendForObject(req));
    }

    /**
     * @description Deletes a sprite. `DELETE /v1/sprites/{name}`.
     * @param name Sprite name.
     */
    public void deleteSprite(String name) {
        http.sendForNoContent(new SpritesRequest('DELETE', '/v1/sprites/{name}').pathParam('name', name));
    }
}
