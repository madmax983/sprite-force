@IsTest
private class SpritesSpriteApiTest {
    private static final String BASE = SpritesHttpMock.TEST_BASE_URL;
    private static final String SPRITE_JSON =
        '{"id":"spr_1","name":"my-sprite","organization":"acme","status":"running",' +
        '"url":"https://my-sprite.sprites.app","version":"v5","environment_version":"env-2",' +
        '"backend":"sprites_2","labels":["web","prod"],' +
        '"url_settings":{"auth":"sprite","private_access":"organization"},' +
        '"created_at":"2026-01-09T10:20:30Z","updated_at":"2026-01-10T10:20:30.123Z",' +
        '"last_running_at":"2026-01-11T10:20:30Z","last_warming_at":null,"extra_field":"x"}';

    private static String listJson(String spritesJson, Boolean hasMore, String token) {
        String tokenJson = token == null ? 'null' : '"' + token + '"';
        return '{"sprites":[' +
            spritesJson +
            '],"data":[],"has_more":' +
            hasMore +
            ',"next_continuation_token":' +
            tokenJson +
            ',"name":"acme","running":1,"warm":2,"cold":3,"suspended":4,"running_limit":10,"warm_limit":20,' +
            '"org":{"name":"acme","running_limit":10,"warm_limit":20},' +
            '"pagination":{"next_page_token":' +
            tokenJson +
            ',"page_size":50}}';
    }

    @IsTest
    static void createSpriteSendsBodyAndMapsResponse() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(201, SPRITE_JSON);
        SpritesSpriteModels.CreateSpriteRequest req = new SpritesSpriteModels.CreateSpriteRequest('my-sprite')
            .withLabels(new List<String>{ 'web', 'prod' })
            .withRuntime(SpritesSpriteModels.RUNTIME_DEV)
            .withStart(false)
            .withWaitForCapacity(true)
            .withUrlSettings(new SpritesSpriteModels.UrlSettings(SpritesSpriteModels.URL_AUTH_PUBLIC, null));

        Test.startTest();
        SpritesSpriteModels.Sprite s = SpritesHttpMock.client().sprites().createSprite(req);
        Test.stopTest();

        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"name":"my-sprite","labels":["web","prod"],"runtime":"dev","start":false,' +
                '"wait_for_capacity":true,"url_settings":{"auth":"public"}}'
            ),
            mock.lastJsonBody()
        );
        Assert.areEqual('spr_1', s.id);
        Assert.areEqual('my-sprite', s.name);
        Assert.areEqual('acme', s.organization);
        Assert.areEqual(SpritesSpriteModels.STATUS_RUNNING, s.status);
        Assert.areEqual('https://my-sprite.sprites.app', s.url);
        Assert.areEqual('v5', s.version);
        Assert.areEqual('env-2', s.environmentVersion);
        Assert.areEqual('sprites_2', s.backend);
        Assert.areEqual(new List<String>{ 'web', 'prod' }, s.labels);
        Assert.areEqual('sprite', s.urlSettings.auth);
        Assert.areEqual('organization', s.urlSettings.privateAccess);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30), s.createdAt);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 10, 10, 20, 30).getTime() + 123, s.updatedAt.getTime());
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 11, 10, 20, 30), s.lastRunningAt);
        Assert.isNull(s.lastWarmingAt);
        Assert.areEqual('x', s.raw.get('extra_field'));
    }

    @IsTest
    static void createSpriteMinimalBody() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(201, SPRITE_JSON);
        Test.startTest();
        SpritesHttpMock.client().sprites().createSprite(new SpritesSpriteModels.CreateSpriteRequest('a'));
        Test.stopTest();
        Assert.areEqual(JSON.deserializeUntyped('{"name":"a"}'), mock.lastJsonBody());
    }

    @IsTest
    static void createSpriteValidatesName() {
        SpritesHttpMock mock = SpritesHttpMock.install();
        Test.startTest();
        for (
            SpritesSpriteModels.CreateSpriteRequest bad : new List<SpritesSpriteModels.CreateSpriteRequest>{
                null,
                new SpritesSpriteModels.CreateSpriteRequest(' ')
            }
        ) {
            try {
                SpritesHttpMock.client().sprites().createSprite(bad);
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('name') || e.getMessage().contains('request'), e.getMessage());
            }
        }
        Test.stopTest();
        Assert.areEqual(0, mock.requests.size());
    }

    @IsTest
    static void getSpriteMapsMinimalResponse() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"id":"spr_2","name":"b","organization":"acme","status":"cold","url":null,"version":null,' +
                    '"environment_version":null,"url_settings":{"auth":"public"},' +
                    '"created_at":"2026-01-09T10:20:30Z","updated_at":"2026-01-09T10:20:30Z",' +
                    '"last_running_at":null,"last_warming_at":null}'
            );
        Test.startTest();
        SpritesSpriteModels.Sprite s = SpritesHttpMock.client().sprites().getSprite('b');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites/b', mock.lastRequest().getEndpoint());
        Assert.areEqual('cold', s.status);
        Assert.isNull(s.url);
        Assert.isNull(s.labels);
        Assert.isNull(s.backend);
        Assert.areEqual('public', s.urlSettings.auth);
        Assert.isNull(s.urlSettings.privateAccess);
    }

    @IsTest
    static void getSpriteNotFoundThrows() {
        SpritesHttpMock.install().enqueue(404, '{"error":"sprite not found"}');
        Test.startTest();
        try {
            SpritesHttpMock.client().sprites().getSprite('missing');
            Assert.fail('Expected SpritesApiException');
        } catch (SpritesApiException e) {
            Assert.areEqual(404, e.statusCode);
        }
        Test.stopTest();
    }

    @IsTest
    static void getSpriteValidatesName() {
        try {
            SpritesHttpMock.client().sprites().getSprite('');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('name'), e.getMessage());
        }
    }

    @IsTest
    static void listSpritesSendsQueryAndMapsPage() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, listJson(SPRITE_JSON, true, 'tok-2'));
        SpritesSpriteModels.ListSpritesRequest req = new SpritesSpriteModels.ListSpritesRequest();
        req.prefix = 'my';
        req.maxResults = 25;
        req.continuationToken = 'tok-1';

        Test.startTest();
        SpritesSpriteModels.SpriteList page = SpritesHttpMock.client().sprites().listSprites(req);
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());

        Assert.areEqual(
            BASE + '/v1/sprites?prefix=my&max_results=25&continuation_token=tok-1',
            mock.lastRequest().getEndpoint()
        );

        Assert.isTrue(
            String.isBlank(mock.lastRequest().getBody()),
            'The query carries the values. The body must be empty.'
        );
        Assert.areEqual('application/json', mock.lastRequest().getHeader('Accept'));
        Assert.areEqual(1, page.sprites.size());
        Assert.areEqual('my-sprite', page.sprites[0].name);
        Assert.isTrue(page.hasMore);
        Assert.areEqual('tok-2', page.nextContinuationToken);
        Assert.areEqual('acme', page.organizationName);
        Assert.areEqual(1, page.running);
        Assert.areEqual(2, page.warm);
        Assert.areEqual(3, page.cold);
        Assert.areEqual(4, page.suspended);
        Assert.areEqual(10, page.runningLimit);
        Assert.areEqual(20, page.warmLimit);
        Assert.areEqual(50, page.pageSize);
        Assert.areEqual('tok-2', page.nextPageToken);
    }

    @IsTest
    static void listSpritesNullRequestHasNoQuery() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, listJson(SPRITE_JSON, false, null));
        Test.startTest();
        SpritesSpriteModels.SpriteList page = SpritesHttpMock.client().sprites().listSprites(null);
        Test.stopTest();
        Assert.areEqual(BASE + '/v1/sprites', mock.lastRequest().getEndpoint());
        Assert.isFalse(page.hasMore);
        Assert.isNull(page.nextContinuationToken);
    }

    @IsTest
    static void listAllSpritesFollowsTokens() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, listJson(SPRITE_JSON, true, 'tok-2'))
            .enqueue(200, listJson(SPRITE_JSON, false, null));
        Test.startTest();
        List<SpritesSpriteModels.Sprite> all = SpritesHttpMock.client().sprites().listAllSprites('my', 5);
        Test.stopTest();
        Assert.areEqual(2, all.size());
        Assert.areEqual(2, mock.requests.size());
        Assert.areEqual(BASE + '/v1/sprites?prefix=my&max_results=500', mock.requests[0].getEndpoint());
        Assert.areEqual(
            BASE + '/v1/sprites?prefix=my&max_results=500&continuation_token=tok-2',
            mock.requests[1].getEndpoint()
        );
    }

    @IsTest
    static void listAllSpritesStopsAtPageLimit() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, listJson(SPRITE_JSON, true, 'tok-2'));
        Test.startTest();
        try {
            SpritesHttpMock.client().sprites().listAllSprites(null, 1);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('1 page'), e.getMessage());
        }
        Test.stopTest();
        Assert.areEqual(1, mock.requests.size());
    }

    @IsTest
    static void listAllSpritesStopsAtCalloutLimit() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, listJson(SPRITE_JSON, true, 'tok-2'));
        SpritesSpriteApi.calloutsLeftForTest = 0;
        Test.startTest();
        try {
            SpritesHttpMock.client().sprites().listAllSprites(null, 5);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('callout limit'), e.getMessage());
        }
        Test.stopTest();
        Assert.areEqual(0, mock.requests.size());
    }

    @IsTest
    static void listAllSpritesStopsWhenTokenMissing() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, listJson(SPRITE_JSON, true, null));
        Test.startTest();
        List<SpritesSpriteModels.Sprite> all = SpritesHttpMock.client().sprites().listAllSprites(null, 3);
        Test.stopTest();
        Assert.areEqual(1, all.size());
        Assert.areEqual(1, mock.requests.size());
    }

    @IsTest
    static void listAllSpritesValidatesPageLimit() {
        for (Integer bad : new List<Integer>{ null, 0 }) {
            try {
                SpritesHttpMock.client().sprites().listAllSprites(null, bad);
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('maxPages'), e.getMessage());
            }
        }
    }

    @IsTest
    static void updateSpriteSendsPut() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, SPRITE_JSON);
        SpritesSpriteModels.UpdateSpriteRequest req = new SpritesSpriteModels.UpdateSpriteRequest()
            .withLabels(new List<String>{ 'a' })
            .withUrlSettings(
                new SpritesSpriteModels.UrlSettings(
                    SpritesSpriteModels.URL_AUTH_SPRITE,
                    SpritesSpriteModels.PRIVATE_ACCESS_ORGANIZATION
                )
            );
        Test.startTest();
        SpritesSpriteModels.Sprite s = SpritesHttpMock.client().sprites().updateSprite('my-sprite', req);
        Test.stopTest();
        Assert.areEqual('PUT', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites/my-sprite', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"labels":["a"],"url_settings":{"auth":"sprite","private_access":"organization"}}'
            ),
            mock.lastJsonBody()
        );
        Assert.areEqual('my-sprite', s.name);
    }

    @IsTest
    static void updateSpriteRequiresRequest() {
        try {
            SpritesHttpMock.client().sprites().updateSprite('a', null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('request'), e.getMessage());
        }
    }

    @IsTest
    static void deleteSpriteSendsDelete() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(204, '');
        Test.startTest();
        SpritesHttpMock.client().sprites().deleteSprite('old');
        Test.stopTest();
        Assert.areEqual('DELETE', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + '/v1/sprites/old', mock.lastRequest().getEndpoint());
    }
}
