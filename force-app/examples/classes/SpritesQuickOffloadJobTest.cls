@IsTest
private class SpritesQuickOffloadJobTest {
    private static final String BASE = 'callout:Sprites/v1/sprites/';
    private static final String WORK = '%2Ftmp%2Fsalesforce-jobs%2Fq1';

    private static Account account() {
        Account a = new Account(Name = 'Acme');
        insert a;
        return a;
    }

    private static SpritesOffloadSpec spec(Id recordId) {
        return new SpritesOffloadSpec(
                'q1',
                new List<String>{ 'sh', 'count.sh', 'in.txt' },
                'out.txt',
                'SpritesSaveAsFileHandler'
            )
            .withInput('in.txt', Blob.valueOf('a\nb\n'))
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, recordId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Line count');
    }

    private static Blob frames(String hex) {
        return EncodingUtil.convertFromHex(hex);
    }

    private static List<ContentVersion> files(Id recordId) {
        return [
            SELECT Title, PathOnClient, VersionData
            FROM ContentVersion
            WHERE FirstPublishLocationId = :recordId
        ];
    }

    @IsTest
    static void createsSpriteRunsCommandAndSavesOutput() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, '{"error":"sprite not found"}')
            .enqueue(201, '{"id":"spr_1","name":"sf-q1"}')
            .enqueue(200, '{"path":"/tmp/salesforce-jobs/q1/in.txt","size":4}')
            // stdout "ok", exit code 0
            .enqueueBlob(200, frames('016f6b0300'), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('2'), 'application/octet-stream')
            .enqueue(204, '');
        Test.startTest();
        Id jobId = SpritesQuickOffloadJob.start(spec(a.Id));
        Test.stopTest();

        Assert.isNotNull(jobId);
        List<HttpRequest> sent = mock.requests;
        Assert.areEqual(6, sent.size());
        Assert.areEqual('GET', sent[0].getMethod());
        Assert.areEqual(BASE + 'sf-q1', sent[0].getEndpoint());
        Assert.areEqual('POST', sent[1].getMethod());
        Assert.areEqual('sf-q1', ((Map<String, Object>) JSON.deserializeUntyped(sent[1].getBody())).get('name'));
        Assert.areEqual('PUT', sent[2].getMethod());
        Assert.isTrue(sent[2].getEndpoint().contains('path=' + WORK + '%2Fin.txt'), sent[2].getEndpoint());
        Assert.isTrue(sent[2].getEndpoint().contains('mkdirParents=true'), sent[2].getEndpoint());
        Assert.areEqual('POST', sent[3].getMethod());
        Assert.areEqual(BASE + 'sf-q1/exec?cmd=sh&cmd=count.sh&cmd=in.txt&dir=' + WORK, sent[3].getEndpoint());
        Assert.areEqual('GET', sent[4].getMethod());
        Assert.isTrue(sent[4].getEndpoint().contains('path=' + WORK + '%2Fout.txt'), sent[4].getEndpoint());
        Assert.areEqual('DELETE', sent[5].getMethod());
        Assert.areEqual(BASE + 'sf-q1', sent[5].getEndpoint());

        List<ContentVersion> saved = files(a.Id);
        Assert.areEqual(1, saved.size());
        Assert.areEqual('Line count', saved[0].Title);
        Assert.areEqual('out.txt', saved[0].PathOnClient);
        Assert.areEqual('2', saved[0].VersionData.toString());
    }

    @IsTest
    static void nonZeroExitSavesErrorFile() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"id":"spr_1","name":"sf-q1"}')
            .enqueue(200, '{"count":1,"deleted":["/tmp/salesforce-jobs/q1"]}')
            .enqueue(200, '{"path":"/tmp/salesforce-jobs/q1/in.txt","size":4}')
            // stderr "boom", exit code 2
            .enqueueBlob(200, frames('02626f6f6d0302'), 'application/octet-stream')
            .enqueue(204, '');
        Test.startTest();
        new SpritesQuickOffloadJob(spec(a.Id)).execute(null);
        Test.stopTest();

        Assert.areEqual(5, mock.requests.size());
        Assert.areEqual('DELETE', mock.lastRequest().getMethod());
        List<ContentVersion> saved = files(a.Id);
        Assert.areEqual(1, saved.size());
        Assert.areEqual('Line count (failed)', saved[0].Title);
        String text = saved[0].VersionData.toString();
        Assert.isTrue(text.contains('exit code 2'), text);
        Assert.isTrue(text.contains('boom'), text);
    }

    @IsTest
    static void sharedSpriteKeepsSpriteAndDeletesWorkDir() {
        Account a = account();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"id":"spr_9","name":"worker"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"path":"/tmp/salesforce-jobs/q1/in.txt","size":4}')
            .enqueueBlob(200, frames('0300'), 'application/octet-stream')
            .enqueueBlob(200, Blob.valueOf('2'), 'application/octet-stream')
            .enqueue(200, '{"count":2,"deleted":["/tmp/salesforce-jobs/q1"]}');
        Test.startTest();
        // withSprite keeps the sprite. The job deletes only the job folder.
        new SpritesQuickOffloadJob(spec(a.Id).withSprite('worker')).execute(null);
        Test.stopTest();

        Assert.areEqual(6, mock.requests.size());
        Assert.areEqual('DELETE', mock.requests[1].getMethod());
        Assert.areEqual(BASE + 'worker/fs/delete?path=' + WORK + '&recursive=true', mock.requests[1].getEndpoint());
        Assert.areEqual('DELETE', mock.lastRequest().getMethod());
        Assert.areEqual(BASE + 'worker/fs/delete?path=' + WORK + '&recursive=true', mock.lastRequest().getEndpoint());
        Assert.areEqual(1, files(a.Id).size());
    }

    @IsTest
    static void apiErrorIsReportedWithCleanupWarning() {
        Account a = account();
        SpritesHttpMock.install().enqueue(500, '{"error":"internal error"}').enqueue(503, '{"error":"busy"}');
        Test.startTest();
        new SpritesQuickOffloadJob(spec(a.Id)).execute(null);
        Test.stopTest();

        String text = files(a.Id)[0].VersionData.toString();
        Assert.isTrue(text.contains('500'), text);
        Assert.isTrue(text.contains('Cleanup failed'), text);
    }

    @IsTest
    static void constructorValidatesSpec() {
        try {
            new SpritesQuickOffloadJob(new SpritesOffloadSpec('Bad', new List<String>{ 'ls' }, 'o', 'X'));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('jobId'), e.getMessage());
        }
    }
}
