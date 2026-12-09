@IsTest
private class SpritesApiExceptionTest {
    private static HttpResponse response(Integer status, String body, String contentType) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(status);
        if (body != null) {
            res.setBody(body);
        }
        if (contentType != null) {
            res.setHeader('Content-Type', contentType);
        }
        return res;
    }

    @IsTest
    static void parsesMessageError() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                404,
                '{"error":"sprite not found","code":"not_found","message":"No sprite named x","retryable":false}',
                'application/json'
            )
        );
        Assert.areEqual(404, e.statusCode);
        Assert.areEqual('not_found', e.errorCode);
        Assert.isTrue(e.getMessage().contains('404'), e.getMessage());
        Assert.isTrue(e.getMessage().contains('sprite not found'), e.getMessage());
        Assert.isTrue(e.getMessage().contains('No sprite named x'), e.getMessage());
        Assert.isFalse(e.isRetryable());
        Assert.areEqual('sprite not found', e.errorData.get('error'));
    }

    @IsTest
    static void parsesErrorEnvelope() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                400,
                '{"error":{"code":"invalid","message":"bad name","request_id":"req-1","details":{"field":"name"}}}',
                'application/json'
            )
        );
        Assert.areEqual('invalid', e.errorCode);
        Assert.areEqual('req-1', e.requestId);
        Assert.areEqual('name', e.details.get('field'));
        Assert.isTrue(e.getMessage().contains('bad name'), e.getMessage());
        Assert.isFalse(e.isRetryable());
    }

    @IsTest
    static void parsesProblem() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                402,
                '{"type":"about:blank","title":"Payment Required","status":402,"detail":"Add a card",' +
                    '"code":"billing","error":"payment_required","message":"Billing needed","retryable":true,' +
                    '"request_id":"r2","resolve_url":"https://fly.io/billing"}',
                'application/problem+json'
            )
        );
        Assert.areEqual('billing', e.errorCode);
        Assert.areEqual('r2', e.requestId);
        Assert.isTrue(e.isRetryable());
        Assert.isTrue(e.getMessage().contains('Add a card'), e.getMessage());
        Assert.areEqual('https://fly.io/billing', e.errorData.get('resolve_url'));
    }

    @IsTest
    static void parsesRateLimit() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                429,
                '{"error":"rate_limited","message":"slow down","retry_after_seconds":30,"limit":10,"window_seconds":60,"tier":"free"}',
                'application/json'
            )
        );
        Assert.areEqual(30, e.retryAfterSeconds);
        Assert.isTrue(e.isRetryable());
    }

    @IsTest
    static void concurrentLimitErrorGivesCode() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                429,
                '{"error":"concurrent_sprite_limit_exceeded","message":"Limit reached","current_count":5,' +
                '"limit":5,"upgrade_available":true,"upgrade_message":"Upgrade","upgrade_url":"https://x"}',
                'application/json'
            )
        );
        Assert.areEqual('concurrent_sprite_limit_exceeded', e.errorCode);
        Assert.areEqual(5, e.errorData.get('limit'));
        Assert.isTrue(e.getMessage().contains('Limit reached'), e.getMessage());
    }

    @IsTest
    static void creationRateLimitErrorGivesCodeAndRetry() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                429,
                '{"error":"sprite_creation_rate_limited","message":"Too fast","limit":10,' +
                '"window_seconds":60,"retry_after_seconds":12,"tier":"free"}',
                'application/json'
            )
        );
        Assert.areEqual('sprite_creation_rate_limited', e.errorCode);
        Assert.areEqual(12, e.retryAfterSeconds);
        Assert.isTrue(e.isRetryable());
    }

    @IsTest
    static void spriteStartErrorGivesCode() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                503,
                '{"error":"sprite_start_failed","sprite_id":"spr_1","message":"Cannot start","retry_after_seconds":5}',
                'application/json'
            )
        );
        Assert.areEqual('sprite_start_failed', e.errorCode);
        Assert.areEqual('spr_1', e.errorData.get('sprite_id'));
        Assert.areEqual(5, e.retryAfterSeconds);
    }

    @IsTest
    static void singleWordErrorIsNotCode() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(401, '{"error":"unauthorized"}', 'application/json')
        );
        Assert.isNull(e.errorCode);
        Assert.isTrue(e.getMessage().endsWith(': unauthorized'), e.getMessage());
    }

    @IsTest
    static void errorTextWithSpacesIsNotCode() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(404, '{"error":"sprite not found"}', 'application/json')
        );
        Assert.isNull(e.errorCode);
    }

    @IsTest
    static void hugeRetryAfterHeaderIsIgnored() {
        HttpResponse res = response(503, 'busy', 'text/plain');
        res.setHeader('Retry-After', '9999999999');
        SpritesApiException e = SpritesApiException.fromResponse(res);
        Assert.areEqual(503, e.statusCode);
        Assert.isNull(e.retryAfterSeconds);
        Assert.isTrue(e.isRetryable());
    }

    @IsTest
    static void badFieldKeepsOtherFields() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(
                429,
                '{"error":"rate limited","code":"rate_limited","retry_after_seconds":"soon","request_id":"r9"}',
                'application/json'
            )
        );
        Assert.areEqual('rate_limited', e.errorCode);
        Assert.areEqual('r9', e.requestId);
        Assert.isNull(e.retryAfterSeconds);
        Assert.areEqual('soon', e.errorData.get('retry_after_seconds'));
        Assert.isTrue(e.getMessage().contains('rate limited'), e.getMessage());
    }

    @IsTest
    static void titleIsFallbackText() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(403, '{"title":"Forbidden","status":403}', 'application/problem+json')
        );
        Assert.isTrue(e.getMessage().contains('Forbidden'), e.getMessage());
    }

    @IsTest
    static void plainTextUsesRetryAfterHeader() {
        HttpResponse res = response(503, 'busy\n', 'text/plain');
        res.setHeader('Retry-After', '5');
        SpritesApiException e = SpritesApiException.fromResponse(res);
        Assert.areEqual(5, e.retryAfterSeconds);
        Assert.isTrue(e.isRetryable());
        Assert.isTrue(e.getMessage().endsWith('busy'), e.getMessage());
        Assert.isNull(e.errorData);
    }

    @IsTest
    static void badRetryAfterHeaderIsIgnored() {
        HttpResponse res = response(503, '', null);
        res.setHeader('Retry-After', 'Wed, 21 Oct 2026 07:28:00 GMT');
        Assert.isNull(SpritesApiException.fromResponse(res).retryAfterSeconds);
    }

    @IsTest
    static void parsesFsError() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(404, '{"error":"no such file","code":"ENOENT","path":"/x"}', 'application/json')
        );
        Assert.areEqual('ENOENT', e.errorCode);
        Assert.isTrue(e.getMessage().contains('/x'), e.getMessage());
    }

    @IsTest
    static void parsesChangesetError() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(400, '{"errors":{"name":["can\'t be blank"]}}', 'application/json')
        );
        Assert.isTrue(e.getMessage().contains('name: can\'t be blank'), e.getMessage());
    }

    @IsTest
    static void parsesErrorList() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(400, '{"errors":["a","b"]}', 'application/json')
        );
        Assert.isTrue(e.getMessage().contains('a; b'), e.getMessage());
    }

    @IsTest
    static void emptyBodyUsesStatus() {
        SpritesApiException e = SpritesApiException.fromResponse(response(500, null, null));
        Assert.isTrue(e.getMessage().contains('HTTP 500'), e.getMessage());
        Assert.isFalse(e.isRetryable());
        Assert.areEqual('', e.responseBody);
    }

    @IsTest
    static void invalidJsonIsTreatedAsText() {
        SpritesApiException e = SpritesApiException.fromResponse(response(502, '{broken', 'application/json'));
        Assert.isTrue(e.getMessage().contains('{broken'), e.getMessage());
        Assert.isTrue(e.isRetryable());
    }

    @IsTest
    static void jsonStringBodyIsMessage() {
        SpritesApiException e = SpritesApiException.fromResponse(response(400, '"oops"', 'application/json'));
        Assert.isTrue(e.getMessage().endsWith('oops'), e.getMessage());
    }

    @IsTest
    static void longTextIsTruncatedInMessage() {
        String body = 'x'.repeat(2000);
        SpritesApiException e = SpritesApiException.fromResponse(response(500, body, 'text/plain'));
        Assert.isTrue(e.getMessage().length() < 600, String.valueOf(e.getMessage().length()));
        Assert.areEqual(body, e.responseBody);
    }

    @IsTest
    static void explicitRetryableFalseWins() {
        SpritesApiException e = SpritesApiException.fromResponse(
            response(503, '{"error":"down","retryable":false}', 'application/json')
        );
        Assert.isFalse(e.isRetryable());
    }

    @IsTest
    static void requestIdFromHeader() {
        HttpResponse res = response(500, '{"error":"x"}', 'application/json');
        res.setHeader('X-Request-Id', 'hdr-1');
        Assert.areEqual('hdr-1', SpritesApiException.fromResponse(res).requestId);
    }

    @IsTest
    static void isSpritesException() {
        SpritesApiException e = SpritesApiException.fromResponse(response(401, '{"error":"unauthorized"}', null));
        Assert.isInstanceOfType(e, SpritesException.class);
    }
}
