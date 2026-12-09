/**
 * @description Steps that the offload jobs share: get or create the sprite, upload files, read files,
 * clean up, and call the handler. Each step except the handler call makes callouts.
 */
public with sharing class SpritesOffloadSteps {
    /** @description Label on each sprite that a job creates. */
    public static final String SPRITE_LABEL = 'salesforce-offload';
    private static final Integer MAX_ERROR_TEXT = 2000;

    /**
     * @description Gets the sprite. Creates it if it does not exist. If the sprite exists, deletes the old job
     * folder, so files of an earlier run with the same job ID do not change the result.
     * @param client The client.
     * @param spec The job settings.
     */
    public static void prepareSprite(SpritesClient client, SpritesOffloadSpec spec) {
        try {
            client.sprites().getSprite(spec.getSpriteName());
        } catch (SpritesApiException e) {
            if (e.statusCode != 404) {
                throw e;
            }
            client.sprites()
                .createSprite(
                    new SpritesSpriteModels.CreateSpriteRequest(spec.getSpriteName())
                        .withLabels(new List<String>{ SPRITE_LABEL })
                );
            return;
        }
        try {
            deleteWorkDir(client, spec);
        } catch (SpritesApiException e) {
            // 404: the folder does not exist. This is the usual case.
            if (e.statusCode != 404) {
                throw e;
            }
        }
    }

    /**
     * @description Uploads each input file to the job folder. Makes the parent folders.
     * @param client The client.
     * @param spec The job settings.
     */
    public static void uploadInputs(SpritesClient client, SpritesOffloadSpec spec) {
        for (String path : spec.inputFiles.keySet()) {
            writeFile(client, spec, path, spec.inputFiles.get(path));
        }
    }

    /**
     * @description Writes one file to the job folder.
     * @param client The client.
     * @param spec The job settings.
     * @param relativePath Path relative to the job folder.
     * @param content File bytes.
     */
    public static void writeFile(SpritesClient client, SpritesOffloadSpec spec, String relativePath, Blob content) {
        client.files()
            .writeFile(
                spec.getSpriteName(),
                new SpritesFileSystemModels.WriteFileRequest(spec.getWorkPath(relativePath), content)
                    .withMkdirParents(true)
            );
    }

    /**
     * @description Reads one file from the job folder.
     * @param client The client.
     * @param spec The job settings.
     * @param relativePath Path relative to the job folder.
     * @return The file bytes.
     */
    public static Blob readFile(SpritesClient client, SpritesOffloadSpec spec, String relativePath) {
        return client.files().readFile(spec.getSpriteName(), spec.getWorkPath(relativePath));
    }

    /**
     * @description Removes what the job made. Deletes the sprite, or stops the service and deletes the job folder.
     * A cleanup error does not stop the job. The method returns the error text.
     * @param client The client.
     * @param spec The job settings.
     * @param serviceName The service to stop when the sprite stays. Can be null.
     * @return Null, or the cleanup error text.
     */
    public static String cleanUp(SpritesClient client, SpritesOffloadSpec spec, String serviceName) {
        try {
            if (spec.deleteSprite) {
                client.sprites().deleteSprite(spec.getSpriteName());
                return null;
            }
            if (serviceName != null) {
                client.services().stopService(spec.getSpriteName(), serviceName, null);
            }
            deleteWorkDir(client, spec);
            return null;
        } catch (SpritesApiException e) {
            // The sprite or the folder is already gone.
            return e.statusCode == 404 ? null : 'Cleanup failed: ' + e.getMessage();
        } catch (SpritesException e) {
            return 'Cleanup failed: ' + e.getMessage();
        }
    }

    private static void deleteWorkDir(SpritesClient client, SpritesOffloadSpec spec) {
        client.files()
            .deleteFile(
                spec.getSpriteName(),
                new SpritesFileSystemModels.DeleteFileRequest(spec.getWorkDir()).withRecursive(true)
            );
    }

    /**
     * @description Calls the handler. Call it after the last callout, because the handler can do DML.
     * @param spec The job settings.
     * @param output The output bytes. Null if the job failed.
     * @param failure Null, or the failure text.
     * @param cleanupWarning Null, or the cleanup error text.
     */
    public static void finish(SpritesOffloadSpec spec, Blob output, String failure, String cleanupWarning) {
        SpritesOffloadHandler handler = spec.newHandler();
        if (failure == null) {
            handler.onComplete(spec, output);
            return;
        }
        String message = cleanupWarning == null ? failure : failure + '\n' + cleanupWarning;
        handler.onFailure(spec, message.abbreviate(MAX_ERROR_TEXT));
    }

    /**
     * @description Gives the end of a text. Error output is most useful at its end.
     * @param text The text. Can be null.
     * @param maxLength Maximum length.
     * @return The end of the text, or an empty string.
     */
    public static String tail(String text, Integer maxLength) {
        if (text == null) {
            return '';
        }
        return text.length() <= maxLength ? text : text.right(maxLength);
    }
}
