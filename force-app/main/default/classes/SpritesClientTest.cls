@IsTest
private class SpritesClientTest {
    @IsTest
    static void defaultClientUsesNamedCredential() {
        SpritesClient client = new SpritesClient();
        Assert.areEqual(SpritesConfig.DEFAULT_BASE_URL, client.getConfig().getBaseUrl());
    }

    @IsTest
    static void accessorsReturnSameInstance() {
        SpritesClient client = SpritesHttpMock.client();
        Assert.isNotNull(client.sprites());
        Assert.areEqual(client.sprites(), client.sprites());
        Assert.areEqual(client.checkpoints(), client.checkpoints());
        Assert.areEqual(client.exec(), client.exec());
        Assert.areEqual(client.files(), client.files());
        Assert.areEqual(client.policies(), client.policies());
        Assert.areEqual(client.services(), client.services());
        Assert.areEqual(client.usage(), client.usage());
        Assert.areEqual(client.connectors(), client.connectors());
        Assert.areEqual(SpritesHttpMock.TEST_BASE_URL, client.getConfig().getBaseUrl());
    }

    @IsTest
    static void nullConfigIsRejected() {
        try {
            new SpritesClient(null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('config'), e.getMessage());
        }
    }
}
