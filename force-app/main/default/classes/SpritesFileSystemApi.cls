/**
 * @description File system operations: read, write, list, delete, rename, copy, chmod, chown.
 */
public with sharing class SpritesFileSystemApi {
    private static final String OCTET_STREAM = 'application/octet-stream';
    private final SpritesHttp http;

    /**
     * @description Makes the API.
     * @param http The transport.
     */
    public SpritesFileSystemApi(SpritesHttp http) {
        this.http = http;
    }

    /**
     * @description Reads a file. `GET /v1/sprites/{name}/fs/read`.
     * @param name Sprite name.
     * @param path File path.
     * @return The file bytes.
     */
    public Blob readFile(String name, String path) {
        return readFile(name, new SpritesFileSystemModels.ReadFileRequest(path));
    }

    /**
     * @description Reads a file or a byte range. `GET /v1/sprites/{name}/fs/read`.
     * @param name Sprite name.
     * @param request Read settings.
     * @return The bytes.
     */
    public Blob readFile(String name, SpritesFileSystemModels.ReadFileRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.path, 'path');
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}/fs/read')
            .pathParam('name', name)
            .queryParam('path', request.path)
            .queryParam('workingDir', request.workingDir)
            .accept(OCTET_STREAM);
        String range = request.getRangeHeader();
        if (range != null) {
            req.header('Range', range);
        }
        return http.send(req).getBodyAsBlob();
    }

    /**
     * @description Writes a file. `PUT /v1/sprites/{name}/fs/write`.
     * @param name Sprite name.
     * @param request Write settings and bytes.
     * @return The result.
     */
    public SpritesFileSystemModels.WriteResult writeFile(
        String name,
        SpritesFileSystemModels.WriteFileRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.path, 'path');
        SpritesValidator.requireValue(request.content, 'content');
        SpritesRequest req = new SpritesRequest('PUT', '/v1/sprites/{name}/fs/write')
            .pathParam('name', name)
            .queryParam('path', request.path)
            .queryParam('workingDir', request.workingDir)
            .queryParam('mode', request.mode)
            .queryParam('mkdirParents', request.mkdirParents)
            .queryParam('asRoot', request.asRoot)
            .blobBody(request.content, OCTET_STREAM);
        return new SpritesFileSystemModels.WriteResult(http.sendForObject(req));
    }

    /**
     * @description Lists a directory. `GET /v1/sprites/{name}/fs/list`.
     * @param name Sprite name.
     * @param request List settings.
     * @return The listing.
     */
    public SpritesFileSystemModels.DirectoryListing listDirectory(
        String name,
        SpritesFileSystemModels.ListDirectoryRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        SpritesRequest req = new SpritesRequest('GET', '/v1/sprites/{name}/fs/list')
            .pathParam('name', name)
            .queryParam('path', request.path)
            .queryParam('workingDir', request.workingDir)
            .queryParam('pattern', request.pattern)
            .queryParam('recursive', request.recursive);
        return new SpritesFileSystemModels.DirectoryListing(http.sendForObject(req));
    }

    /**
     * @description Deletes a file or directory. `DELETE /v1/sprites/{name}/fs/delete`.
     * The client sends query parameters, not a JSON body.
     * @param name Sprite name.
     * @param request Delete settings.
     * @return The result.
     */
    public SpritesFileSystemModels.DeleteResult deleteFile(
        String name,
        SpritesFileSystemModels.DeleteFileRequest request
    ) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.path, 'path');
        SpritesRequest req = new SpritesRequest('DELETE', '/v1/sprites/{name}/fs/delete')
            .pathParam('name', name)
            .queryParam('path', request.path)
            .queryParam('workingDir', request.workingDir)
            .queryParam('recursive', request.recursive)
            .queryParam('asRoot', request.asRoot);
        return new SpritesFileSystemModels.DeleteResult(http.sendForObject(req));
    }

    /**
     * @description Renames or moves a path. `POST /v1/sprites/{name}/fs/rename`.
     * @param name Sprite name.
     * @param request Rename settings.
     * @return The result.
     */
    public SpritesFileSystemModels.RenameResult renameFile(String name, SpritesFileSystemModels.RenameRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.source, 'source');
        SpritesValidator.requireText(request.dest, 'dest');
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/fs/rename')
            .pathParam('name', name)
            .jsonBody(request.toMap());
        return new SpritesFileSystemModels.RenameResult(http.sendForObject(req));
    }

    /**
     * @description Copies a path. `POST /v1/sprites/{name}/fs/copy`.
     * @param name Sprite name.
     * @param request Copy settings.
     * @return The result.
     */
    public SpritesFileSystemModels.CopyResult copyFile(String name, SpritesFileSystemModels.CopyRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.source, 'source');
        SpritesValidator.requireText(request.dest, 'dest');
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/fs/copy')
            .pathParam('name', name)
            .jsonBody(request.toMap());
        return new SpritesFileSystemModels.CopyResult(http.sendForObject(req));
    }

    /**
     * @description Changes the mode of a path. `POST /v1/sprites/{name}/fs/chmod`.
     * @param name Sprite name.
     * @param request Mode settings.
     * @return The result.
     */
    public SpritesFileSystemModels.ChmodResult changeMode(String name, SpritesFileSystemModels.ChmodRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.path, 'path');
        SpritesValidator.requireText(request.mode, 'mode');
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/fs/chmod')
            .pathParam('name', name)
            .jsonBody(request.toMap());
        return new SpritesFileSystemModels.ChmodResult(http.sendForObject(req));
    }

    /**
     * @description Changes the owner of a path. `POST /v1/sprites/{name}/fs/chown`.
     * @param name Sprite name.
     * @param request Owner settings.
     * @return The result.
     */
    public SpritesFileSystemModels.ChownResult changeOwner(String name, SpritesFileSystemModels.ChownRequest request) {
        SpritesValidator.requireValue(request, 'request');
        SpritesValidator.requireText(request.path, 'path');
        SpritesRequest req = new SpritesRequest('POST', '/v1/sprites/{name}/fs/chown')
            .pathParam('name', name)
            .jsonBody(request.toMap());
        return new SpritesFileSystemModels.ChownResult(http.sendForObject(req));
    }
}
