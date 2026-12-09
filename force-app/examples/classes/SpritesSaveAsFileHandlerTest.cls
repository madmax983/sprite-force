@IsTest
private class SpritesSaveAsFileHandlerTest {
    private static SpritesOffloadSpec spec() {
        return new SpritesOffloadSpec('h1', new List<String>{ 'ls' }, 'reports/out.csv', 'SpritesSaveAsFileHandler');
    }

    @IsTest
    static void completeSavesOutputOnRecord() {
        Account a = new Account(Name = 'Acme');
        insert a;
        SpritesOffloadSpec value = spec()
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, a.Id)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Export');
        Test.startTest();
        new SpritesSaveAsFileHandler().onComplete(value, Blob.valueOf('a,b'));
        Test.stopTest();
        ContentVersion saved = [
            SELECT Title, PathOnClient, VersionData
            FROM ContentVersion
            WHERE FirstPublishLocationId = :a.Id
        ];
        Assert.areEqual('Export', saved.Title);
        Assert.areEqual('out.csv', saved.PathOnClient);
        Assert.areEqual('a,b', saved.VersionData.toString());
    }

    @IsTest
    static void failureWithoutContextUsesDefaults() {
        Test.startTest();
        new SpritesSaveAsFileHandler().onFailure(spec(), 'exit code 1');
        Test.stopTest();
        ContentVersion saved = [SELECT Title, PathOnClient, VersionData FROM ContentVersion LIMIT 1];
        Assert.areEqual('Sprites job h1 (failed)', saved.Title);
        Assert.areEqual('h1-error.txt', saved.PathOnClient);
        Assert.areEqual('exit code 1', saved.VersionData.toString());
    }

    @IsTest
    static void emptyOutputSavesNote() {
        Test.startTest();
        new SpritesSaveAsFileHandler().onComplete(spec(), Blob.valueOf(''));
        Test.stopTest();
        ContentVersion saved = [SELECT Title, VersionData FROM ContentVersion LIMIT 1];
        Assert.areEqual('Sprites job h1 (empty)', saved.Title);
        Assert.areEqual('The job finished. The output file is empty.', saved.VersionData.toString());
    }
}
