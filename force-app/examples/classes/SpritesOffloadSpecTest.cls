@IsTest
private class SpritesOffloadSpecTest {
    private static final String HANDLER = 'SpritesSaveAsFileHandler';

    private static SpritesOffloadSpec spec() {
        return new SpritesOffloadSpec('job-1', new List<String>{ 'python3', 'main.py' }, 'out/result.json', HANDLER);
    }

    private static void assertRejected(SpritesOffloadSpec value, String field) {
        try {
            value.validate();
            Assert.fail('Expected SpritesException for ' + field);
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains(field), e.getMessage());
        }
    }

    @IsTest
    static void defaultsAndBuilders() {
        SpritesOffloadSpec value = spec()
            .withInput('main.py', Blob.valueOf('print(1)'))
            .withInput('data/in.csv', Blob.valueOf('a,b'))
            .withContext('recordId', 'record-1')
            .withPolling(2, 10);
        value.validate();
        Assert.areEqual('sf-job-1', value.getSpriteName());
        Assert.areEqual('sf-job-1', value.getServiceName());
        Assert.areEqual('/tmp/salesforce-jobs/job-1', value.getWorkDir());
        Assert.areEqual('/tmp/salesforce-jobs/job-1/out/result.json', value.getWorkPath(value.outputFile));
        Assert.isTrue(value.deleteSprite);
        Assert.areEqual(2, value.inputFiles.size());
        Assert.areEqual('record-1', value.context.get('recordId'));
        Assert.areEqual(2, value.pollMinutes);
        Assert.areEqual(10, value.maxPolls);
        Assert.isInstanceOfType(value.newHandler(), SpritesSaveAsFileHandler.class);
    }

    @IsTest
    static void sharedSprite() {
        SpritesOffloadSpec value = spec().withSprite('shared-worker').keepSprite();
        value.validate();
        Assert.areEqual('shared-worker', value.getSpriteName());
        Assert.isFalse(value.deleteSprite);
    }

    @IsTest
    static void rejectsBadJobId() {
        for (String bad : new List<String>{ null, '', 'Job-1', 'job_1', '-job', 'a'.repeat(41) }) {
            assertRejected(new SpritesOffloadSpec(bad, new List<String>{ 'ls' }, 'out.txt', HANDLER), 'jobId');
        }
    }

    @IsTest
    static void rejectsBadCommand() {
        assertRejected(new SpritesOffloadSpec('job-1', null, 'out.txt', HANDLER), 'command');
        assertRejected(new SpritesOffloadSpec('job-1', new List<String>(), 'out.txt', HANDLER), 'command');
    }

    @IsTest
    static void rejectsPathsOutsideTheWorkDir() {
        for (String bad : new List<String>{ null, '', '/etc/passwd', '../x', 'a/../../b', 'a/..' }) {
            assertRejected(new SpritesOffloadSpec('job-1', new List<String>{ 'ls' }, bad, HANDLER), 'outputFile');
            assertRejected(spec().withInput(bad, Blob.valueOf('x')), 'input path');
        }
    }

    @IsTest
    static void rejectsBadHandler() {
        assertRejected(new SpritesOffloadSpec('job-1', new List<String>{ 'ls' }, 'out.txt', null), 'handlerClass');
        assertRejected(
            new SpritesOffloadSpec('job-1', new List<String>{ 'ls' }, 'out.txt', 'NoSuchClass'),
            'handlerClass'
        );
        assertRejected(
            new SpritesOffloadSpec('job-1', new List<String>{ 'ls' }, 'out.txt', 'SpritesClient'),
            'SpritesOffloadHandler'
        );
    }

    @IsTest
    static void rejectsBadPolling() {
        assertRejected(spec().withPolling(0, 5), 'pollMinutes');
        assertRejected(spec().withPolling(11, 5), 'pollMinutes');
        assertRejected(spec().withPolling(1, 0), 'maxPolls');
    }

    @IsTest
    static void rejectsBlankSpriteName() {
        assertRejected(spec().withSprite(' '), 'spriteName');
    }
}
