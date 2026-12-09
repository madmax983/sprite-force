@IsTest
private class SpritesRequestTest {
    private static final String BASE = 'https://api.sprites.dev';

    @IsTest
    static void buildsPathWithEncodedParams() {
        SpritesRequest r = new SpritesRequest('GET', '/v1/sprites/{name}/services/{service_name}')
            .pathParam('name', 'my sprite')
            .pathParam('service_name', 'a/b?c');
        Assert.areEqual(BASE + '/v1/sprites/my%20sprite/services/a%2Fb%3Fc', r.buildEndpoint(BASE));
        Assert.areEqual('GET', r.getMethod());
        Assert.areEqual('application/json', r.getAccept());
    }

    @IsTest
    static void buildsQueryInOrderAndSkipsNull() {
        SpritesRequest r = new SpritesRequest('GET', '/v1/sprites')
            .queryParam('prefix', 'a b+c')
            .queryParam('skip', null)
            .queryParam('max_results', 10)
            .queryParam('flag', true)
            .queryParam('start', Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30))
            .queryParams('cmd', new List<String>{ 'ls', null, '-la' })
            .queryParams('empty', new List<String>())
            .queryParams('nil', null);
        Assert.areEqual(
            BASE +
            '/v1/sprites?prefix=a%20b%2Bc&max_results=10&flag=true&start=2026-01-09T10%3A20%3A30Z&cmd=ls&cmd=-la',
            r.buildEndpoint(BASE)
        );
    }

    @IsTest
    static void blankPathParamIsRejected() {
        for (String bad : new List<String>{ null, '', '  ' }) {
            try {
                new SpritesRequest('GET', '/v1/sprites/{name}').pathParam('name', bad);
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('name'), e.getMessage());
            }
        }
    }

    @IsTest
    static void dotSegmentPathParamIsRejected() {
        for (String bad : new List<String>{ '.', '..', ' .. ' }) {
            try {
                new SpritesRequest('GET', '/v1/sprites/{name}').pathParam('name', bad);
                Assert.fail('Expected SpritesException for: ' + bad);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('name'), e.getMessage());
            }
        }
        Assert.areEqual(
            BASE + '/v1/sprites/a..b',
            new SpritesRequest('GET', '/v1/sprites/{name}').pathParam('name', 'a..b').buildEndpoint(BASE)
        );
    }

    @IsTest
    static void unknownPathParamIsRejected() {
        try {
            new SpritesRequest('GET', '/v1/sprites/{name}').pathParam('other', 'x');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('other'), e.getMessage());
        }
    }

    @IsTest
    static void unresolvedPlaceholderIsRejected() {
        try {
            new SpritesRequest('GET', '/v1/sprites/{name}').buildEndpoint(BASE);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('{name}'), e.getMessage());
        }
    }

    @IsTest
    static void jsonBodySetsContentType() {
        SpritesRequest r = new SpritesRequest('POST', '/v1/sprites').jsonBody(new Map<String, Object>{ 'name' => 'x' });
        Assert.areEqual('{"name":"x"}', r.getBodyString());
        Assert.areEqual('application/json', r.getContentType());
        Assert.isNull(r.getBodyBlob());
    }

    @IsTest
    static void blobBodySetsContentType() {
        Blob b = Blob.valueOf('data');
        SpritesRequest r = new SpritesRequest('PUT', '/x').blobBody(b, 'application/octet-stream');
        Assert.areEqual(b, r.getBodyBlob());
        Assert.areEqual('application/octet-stream', r.getContentType());
        Assert.isNull(r.getBodyString());
    }

    @IsTest
    static void headersAndAccept() {
        SpritesRequest r = new SpritesRequest('GET', '/x').accept('text/plain').header('Range', 'bytes=0-9');
        Assert.areEqual('text/plain', r.getAccept());
        Assert.areEqual('bytes=0-9', r.getHeaders().get('Range'));
    }

    @IsTest
    static void invalidMethodIsRejected() {
        try {
            new SpritesRequest('FETCH', '/x');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('FETCH'), e.getMessage());
        }
    }
}
