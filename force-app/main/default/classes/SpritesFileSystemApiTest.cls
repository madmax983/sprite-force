@IsTest
private class SpritesFileSystemApiTest {
    private static final String BASE = SpritesHttpMock.TEST_BASE_URL;
    private static final String FS = BASE + '/v1/sprites/s1/fs';

    @IsTest
    static void readFileReturnsBlob() {
        Blob content = Blob.valueOf('127.0.0.1 localhost\n');
        SpritesHttpMock mock = SpritesHttpMock.install().enqueueBlob(200, content, 'application/octet-stream');
        Test.startTest();
        Blob result = SpritesHttpMock.client().files().readFile('s1', '/etc/hosts');
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(FS + '/read?path=%2Fetc%2Fhosts', mock.lastRequest().getEndpoint());
        Assert.areEqual('application/octet-stream', mock.lastRequest().getHeader('Accept'));
        Assert.isNull(mock.lastRequest().getHeader('Range'));
        Assert.areEqual(content, result);
    }

    @IsTest
    static void readFileRangeSendsHeader() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueueBlob(206, Blob.valueOf('abc'), 'application/octet-stream')
            .enqueueBlob(206, Blob.valueOf('def'), 'application/octet-stream');
        SpritesFileSystemModels.ReadFileRequest full = new SpritesFileSystemModels.ReadFileRequest('a.txt')
            .withWorkingDir('/home/sprite')
            .withRange(0, 99);
        SpritesFileSystemModels.ReadFileRequest open = new SpritesFileSystemModels.ReadFileRequest('a.txt')
            .withRange(10, null);
        Test.startTest();
        SpritesHttpMock.client().files().readFile('s1', full);
        Assert.areEqual(FS + '/read?path=a.txt&workingDir=%2Fhome%2Fsprite', mock.lastRequest().getEndpoint());
        Assert.areEqual('bytes=0-99', mock.lastRequest().getHeader('Range'));
        SpritesHttpMock.client().files().readFile('s1', open);
        Assert.areEqual('bytes=10-', mock.lastRequest().getHeader('Range'));
        Test.stopTest();
    }

    @IsTest
    static void readFileValidates() {
        try {
            SpritesHttpMock.client().files().readFile('s1', ' ');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('path'), e.getMessage());
        }
        try {
            new SpritesFileSystemModels.ReadFileRequest('a').withRange(5, 1);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('range'), e.getMessage());
        }
        try {
            new SpritesFileSystemModels.ReadFileRequest('a').withRange(null, 1);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('range'), e.getMessage());
        }
    }

    @IsTest
    static void writeFileSendsBlob() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"path":"/home/sprite/app.py","size":12,"mode":"0644"}');
        Blob content = Blob.valueOf('print("hi")\n');
        SpritesFileSystemModels.WriteFileRequest req = new SpritesFileSystemModels.WriteFileRequest('app.py', content)
            .withWorkingDir('/home/sprite')
            .withMode('0644')
            .withMkdirParents(true)
            .withAsRoot(false);
        Test.startTest();
        SpritesFileSystemModels.WriteResult result = SpritesHttpMock.client().files().writeFile('s1', req);
        Test.stopTest();
        HttpRequest sent = mock.lastRequest();
        Assert.areEqual('PUT', sent.getMethod());
        Assert.areEqual(
            FS + '/write?path=app.py&workingDir=%2Fhome%2Fsprite&mode=0644&mkdirParents=true&asRoot=false',
            sent.getEndpoint()
        );
        Assert.areEqual(content, sent.getBodyAsBlob());
        Assert.areEqual('application/octet-stream', sent.getHeader('Content-Type'));
        Assert.areEqual('/home/sprite/app.py', result.path);
        Assert.areEqual(12L, result.size);
        Assert.areEqual('0644', result.mode);
    }

    @IsTest
    static void writeFileValidates() {
        for (
            SpritesFileSystemModels.WriteFileRequest bad : new List<SpritesFileSystemModels.WriteFileRequest>{
                null,
                new SpritesFileSystemModels.WriteFileRequest('', Blob.valueOf('x')),
                new SpritesFileSystemModels.WriteFileRequest('a', null)
            }
        ) {
            try {
                SpritesHttpMock.client().files().writeFile('s1', bad);
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().startsWith('Sprites:'), e.getMessage());
            }
        }
    }

    @IsTest
    static void listDirectoryMapsEntries() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(
                200,
                '{"path":"/home","count":2,"entries":[' +
                    '{"name":"a.txt","path":"/home/a.txt","type":"file","isDir":false,"size":5000000000,' +
                    '"mode":"-rw-r--r--","modTime":"2026-01-09T10:20:30Z"},' +
                    '{"name":"src","path":"/home/src","type":"directory","isDir":true,"size":4096,' +
                    '"mode":"drwxr-xr-x","modTime":"2026-01-09T10:20:30Z"}]}'
            );
        SpritesFileSystemModels.ListDirectoryRequest req = new SpritesFileSystemModels.ListDirectoryRequest('/home')
            .withWorkingDir('/')
            .withPattern('*.txt')
            .withRecursive(true);
        Test.startTest();
        SpritesFileSystemModels.DirectoryListing listing = SpritesHttpMock.client().files().listDirectory('s1', req);
        Test.stopTest();
        Assert.areEqual('GET', mock.lastRequest().getMethod());
        Assert.areEqual(
            FS + '/list?path=%2Fhome&workingDir=%2F&pattern=*.txt&recursive=true',
            mock.lastRequest().getEndpoint()
        );
        Assert.areEqual('/home', listing.path);
        Assert.areEqual(2, listing.count);
        SpritesFileSystemModels.Entry file = listing.entries[0];
        Assert.areEqual('a.txt', file.name);
        Assert.areEqual('/home/a.txt', file.path);
        Assert.areEqual('file', file.type);
        Assert.isFalse(file.isDir);
        Assert.areEqual(5000000000L, file.size);
        Assert.areEqual('-rw-r--r--', file.mode);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30), file.modTime);
        Assert.isTrue(listing.entries[1].isDir);
    }

    @IsTest
    static void listDirectoryNullEntries() {
        SpritesHttpMock.install().enqueue(200, '{"path":"/x","count":0,"entries":null}');
        Test.startTest();
        SpritesFileSystemModels.DirectoryListing listing = SpritesHttpMock.client()
            .files()
            .listDirectory('s1', new SpritesFileSystemModels.ListDirectoryRequest(null));
        Test.stopTest();
        Assert.areEqual(0, listing.entries.size());
    }

    @IsTest
    static void deleteFileUsesQuery() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"count":2,"deleted":["/tmp/x","/tmp/x/y"]}');
        SpritesFileSystemModels.DeleteFileRequest req = new SpritesFileSystemModels.DeleteFileRequest('/tmp/x')
            .withWorkingDir('/')
            .withRecursive(true)
            .withAsRoot(false);
        Test.startTest();
        SpritesFileSystemModels.DeleteResult result = SpritesHttpMock.client().files().deleteFile('s1', req);
        Test.stopTest();
        Assert.areEqual('DELETE', mock.lastRequest().getMethod());
        Assert.areEqual(
            FS + '/delete?path=%2Ftmp%2Fx&workingDir=%2F&recursive=true&asRoot=false',
            mock.lastRequest().getEndpoint()
        );
        Assert.isTrue(
            String.isBlank(mock.lastRequest().getBody()),
            'The query carries the values. The body must be empty.'
        );
        Assert.areEqual(2, result.count);
        Assert.areEqual(new List<String>{ '/tmp/x', '/tmp/x/y' }, result.deleted);
    }

    @IsTest
    static void deleteFileValidates() {
        try {
            SpritesHttpMock.client().files().deleteFile('s1', new SpritesFileSystemModels.DeleteFileRequest(null));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('path'), e.getMessage());
        }
    }

    @IsTest
    static void renameFilePostsJson() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"source":"/a","dest":"/b"}');
        SpritesFileSystemModels.RenameRequest req = new SpritesFileSystemModels.RenameRequest('/a', '/b')
            .withWorkingDir('/')
            .withAsRoot(true);
        Test.startTest();
        SpritesFileSystemModels.RenameResult result = SpritesHttpMock.client().files().renameFile('s1', req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(FS + '/rename', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped('{"source":"/a","dest":"/b","workingDir":"/","asRoot":true}'),
            mock.lastJsonBody()
        );
        Assert.areEqual('/a', result.source);
        Assert.areEqual('/b', result.dest);
    }

    @IsTest
    static void renameFileValidates() {
        try {
            SpritesHttpMock.client().files().renameFile('s1', new SpritesFileSystemModels.RenameRequest('/a', ''));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('dest'), e.getMessage());
        }
    }

    @IsTest
    static void copyFilePostsJson() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"count":1,"totalBytes":10,"copied":[{"source":"/a","dest":"/b"}]}');
        SpritesFileSystemModels.CopyRequest req = new SpritesFileSystemModels.CopyRequest('/a', '/b')
            .withRecursive(true)
            .withPreserveAttrs(true)
            .withWorkingDir('/')
            .withAsRoot(false);
        Test.startTest();
        SpritesFileSystemModels.CopyResult result = SpritesHttpMock.client().files().copyFile('s1', req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(FS + '/copy', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped(
                '{"source":"/a","dest":"/b","recursive":true,"preserveAttrs":true,"workingDir":"/","asRoot":false}'
            ),
            mock.lastJsonBody()
        );
        Assert.areEqual(1, result.count);
        Assert.areEqual(10L, result.totalBytes);
        Assert.areEqual('/b', result.copied[0].dest);
        Assert.areEqual('/a', result.copied[0].source);
    }

    @IsTest
    static void changeModePostsJson() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"count":1,"affected":[{"path":"/a","mode":"0755"}]}');
        SpritesFileSystemModels.ChmodRequest req = new SpritesFileSystemModels.ChmodRequest('/a', '0755')
            .withWorkingDir('/')
            .withRecursive(false)
            .withAsRoot(true);
        Test.startTest();
        SpritesFileSystemModels.ChmodResult result = SpritesHttpMock.client().files().changeMode('s1', req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(FS + '/chmod', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped('{"path":"/a","mode":"0755","workingDir":"/","recursive":false,"asRoot":true}'),
            mock.lastJsonBody()
        );
        Assert.areEqual(1, result.count);
        Assert.areEqual('0755', result.affected[0].mode);
        Assert.areEqual('/a', result.affected[0].path);
    }

    @IsTest
    static void changeModeValidates() {
        try {
            SpritesHttpMock.client().files().changeMode('s1', new SpritesFileSystemModels.ChmodRequest('/a', null));
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('mode'), e.getMessage());
        }
    }

    @IsTest
    static void changeOwnerPostsJson() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"count":1,"affected":[{"path":"/a","uid":1000,"gid":50}]}');
        SpritesFileSystemModels.ChownRequest req = new SpritesFileSystemModels.ChownRequest('/a')
            .withUid(1000)
            .withGroup('staff')
            .withAsRoot(true);
        Test.startTest();
        SpritesFileSystemModels.ChownResult result = SpritesHttpMock.client().files().changeOwner('s1', req);
        Test.stopTest();
        Assert.areEqual('POST', mock.lastRequest().getMethod());
        Assert.areEqual(FS + '/chown', mock.lastRequest().getEndpoint());
        Assert.areEqual(
            JSON.deserializeUntyped('{"path":"/a","uid":1000,"gid":"staff","asRoot":true}'),
            mock.lastJsonBody()
        );
        Assert.areEqual(1000, result.affected[0].uid);
        Assert.areEqual(50, result.affected[0].gid);
    }

    @IsTest
    static void changeOwnerUserNameAndGid() {
        SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{"count":0,"affected":[]}');
        SpritesFileSystemModels.ChownRequest req = new SpritesFileSystemModels.ChownRequest('/a')
            .withUser('sprite')
            .withGid(20)
            .withWorkingDir('/')
            .withRecursive(true);
        Test.startTest();
        SpritesHttpMock.client().files().changeOwner('s1', req);
        Test.stopTest();
        Assert.areEqual(
            JSON.deserializeUntyped('{"path":"/a","uid":"sprite","gid":20,"workingDir":"/","recursive":true}'),
            mock.lastJsonBody()
        );
    }

    @IsTest
    static void fsErrorIsParsed() {
        SpritesHttpMock.install().enqueue(404, '{"error":"no such file","code":"ENOENT","path":"/nope"}');
        Test.startTest();
        try {
            SpritesHttpMock.client().files().readFile('s1', '/nope');
            Assert.fail('Expected SpritesApiException');
        } catch (SpritesApiException e) {
            Assert.areEqual('ENOENT', e.errorCode);
        }
        Test.stopTest();
    }
}
