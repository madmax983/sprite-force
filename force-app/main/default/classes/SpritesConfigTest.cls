@IsTest
private class SpritesConfigTest {
    @IsTest
    static void defaultConfigUsesNamedCredential() {
        SpritesConfig config = new SpritesConfig();
        Assert.areEqual('callout:Sprites', config.getBaseUrl());
        Assert.areEqual(SpritesConfig.MAX_TIMEOUT_MS, config.getTimeoutMs());
        Assert.isFalse(config.hasBearerToken());
        Assert.isNull(config.getAuthorizationHeader());
    }

    @IsTest
    static void customBaseUrlDropsTrailingSlash() {
        SpritesConfig config = new SpritesConfig('https://api.sprites.dev/');
        Assert.areEqual('https://api.sprites.dev', config.getBaseUrl());
    }

    @IsTest
    static void bearerTokenSetsAuthorizationHeader() {
        SpritesConfig config = new SpritesConfig('https://api.sprites.dev').withBearerToken('secret-123');
        Assert.isTrue(config.hasBearerToken());
        Assert.areEqual('Bearer secret-123', config.getAuthorizationHeader());
    }

    @IsTest
    static void toStringHidesToken() {
        SpritesConfig config = new SpritesConfig('https://api.sprites.dev').withBearerToken('secret-123');
        String text = config.toString();
        Assert.isFalse(text.contains('secret-123'), text);
        Assert.isTrue(text.contains('https://api.sprites.dev'), text);
        Assert.isTrue(text.contains('***'), text);
    }

    @IsTest
    static void blankBaseUrlIsRejected() {
        for (String bad : new List<String>{ null, '', '   ', '/' }) {
            try {
                new SpritesConfig(bad);
                Assert.fail('Expected SpritesException for: ' + bad);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('baseUrl'), e.getMessage());
            }
        }
    }

    @IsTest
    static void bearerTokenWithNamedCredentialIsRejected() {
        try {
            new SpritesConfig().withBearerToken('secret-123');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('Named Credential'), e.getMessage());
            Assert.isFalse(e.getMessage().contains('secret-123'), e.getMessage());
        }
    }

    @IsTest
    static void blankTokenIsRejected() {
        try {
            new SpritesConfig().withBearerToken(' ');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('token'), e.getMessage());
        }
    }

    @IsTest
    static void timeoutBoundaries() {
        Assert.areEqual(1, new SpritesConfig().withTimeout(1).getTimeoutMs());
        Assert.areEqual(120000, new SpritesConfig().withTimeout(120000).getTimeoutMs());
        for (Integer bad : new List<Integer>{ null, 0, -1, 120001 }) {
            try {
                new SpritesConfig().withTimeout(bad);
                Assert.fail('Expected SpritesException for: ' + bad);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('timeout'), e.getMessage());
            }
        }
    }
}
