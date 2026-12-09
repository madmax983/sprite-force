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
    static void namedSpriteIsKept() {
        // A job must not delete a sprite that it did not name for itself.
        SpritesOffloadSpec value = spec().withSprite('shared-worker');
        value.validate();
        Assert.areEqual('shared-worker', value.getSpriteName());
        Assert.isFalse(value.deleteSprite);
    }

    @IsTest
    static void keepSpriteKeepsTheJobSprite() {
        SpritesOffloadSpec value = spec().keepSprite();
        Assert.areEqual('sf-job-1', value.getSpriteName());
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
    static void rejectsReservedFileNames() {
        for (String reserved : SpritesOffloadSpec.RESERVED_FILES) {
            assertRejected(new SpritesOffloadSpec('job-1', new List<String>{ 'ls' }, reserved, HANDLER), 'reserved');
            assertRejected(spec().withInput(reserved, Blob.valueOf('x')), 'reserved');
        }
        Assert.isTrue(SpritesOffloadSpec.RESERVED_FILES.contains('.done'));
        // The same name in a subfolder is not reserved.
        spec().withInput('data/.done', Blob.valueOf('x')).validate();
    }

    @IsTest
    static void workRoot() {
        SpritesOffloadSpec value = spec().withWorkRoot('/var/tmp/worker/jobs');
        value.validate();
        Assert.areEqual('/var/tmp/worker/jobs/job-1', value.getWorkDir());
        Assert.areEqual(SpritesOffloadSpec.WORK_ROOT + '/job-1', spec().getWorkDir());
        for (String bad : new List<String>{ null, '', 'relative/dir', '/var/../etc', '/var/tmp/' }) {
            assertRejected(spec().withWorkRoot(bad), 'workRoot');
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

    @IsTest
    static void mapKeepsTheSettingsButNotTheInputs() {
        SpritesOffloadSpec value = spec()
            .withSprite('worker-1')
            .withWorkRoot('/var/tmp/w')
            .withInput('main.py', Blob.valueOf('print(1)'))
            .withContext('recordId', 'record-1')
            .withPolling(3, 7);

        Map<String, Object> data = value.toMap();
        Assert.isFalse(data.containsKey('inputFiles'));
        // The map goes through JSON, as in a record field.
        SpritesOffloadSpec copy = SpritesOffloadSpec.fromMap(
            (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(data))
        );

        Assert.areEqual('job-1', copy.jobId);
        Assert.areEqual(new List<String>{ 'python3', 'main.py' }, copy.command);
        Assert.areEqual('out/result.json', copy.outputFile);
        Assert.areEqual(HANDLER, copy.handlerClass);
        Assert.areEqual('worker-1', copy.getSpriteName());
        Assert.isFalse(copy.deleteSprite);
        Assert.areEqual('/var/tmp/w/job-1', copy.getWorkDir());
        Assert.areEqual(new Map<String, String>{ 'recordId' => 'record-1' }, copy.context);
        Assert.areEqual(3, copy.pollMinutes);
        Assert.areEqual(7, copy.maxPolls);
        Assert.areEqual(0, copy.inputFiles.size());
    }

    @IsTest
    static void mapOfTheDefaultSpriteKeepsTheDefault() {
        SpritesOffloadSpec copy = SpritesOffloadSpec.fromMap(spec().toMap());
        Assert.areEqual('sf-job-1', copy.getSpriteName());
        Assert.isTrue(copy.deleteSprite);
    }

    @IsTest
    static void fromMapRejectsBadData() {
        Map<String, Object> data = spec().toMap();
        data.put('command', 'python3');
        try {
            SpritesOffloadSpec.fromMap(data);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('spec'), e.getMessage());
        }
        try {
            SpritesOffloadSpec.fromMap(null);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('spec'), e.getMessage());
        }
    }
}
