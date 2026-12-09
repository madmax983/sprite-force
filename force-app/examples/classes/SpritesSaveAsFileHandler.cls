/**
 * @description Example handler. Saves the job output as a Salesforce File. If the job fails, saves the error text.
 *
 * Context keys:
 * - `recordId`: the record that gets the file. If not set, the file goes to the library of the user.
 * - `title`: the file title. The default is `Sprites job <jobId>`.
 */
public with sharing class SpritesSaveAsFileHandler implements SpritesOffloadHandler {
    /** @description Context key of the record ID. */
    public static final String CONTEXT_RECORD_ID = 'recordId';
    /** @description Context key of the file title. */
    public static final String CONTEXT_TITLE = 'title';
    private static final String EMPTY_NOTE = 'The job finished. The output file is empty.';

    /**
     * @description Saves the output file.
     * @param spec The job settings.
     * @param output The output bytes.
     */
    public void onComplete(SpritesOffloadSpec spec, Blob output) {
        if (output == null || output.size() == 0) {
            // A Salesforce File cannot be empty. Save a note.
            save(spec, title(spec) + ' (empty)', spec.jobId + '-empty.txt', Blob.valueOf(EMPTY_NOTE));
            return;
        }
        save(spec, title(spec), spec.outputFile.substringAfterLast('/'), output);
    }

    /**
     * @description Saves the error text as a file.
     * @param spec The job settings.
     * @param message The reason.
     */
    public void onFailure(SpritesOffloadSpec spec, String message) {
        save(spec, title(spec) + ' (failed)', spec.jobId + '-error.txt', Blob.valueOf(message));
    }

    private static String title(SpritesOffloadSpec spec) {
        String value = spec.context.get(CONTEXT_TITLE);
        return String.isBlank(value) ? 'Sprites job ' + spec.jobId : value;
    }

    private static void save(SpritesOffloadSpec spec, String title, String fileName, Blob content) {
        String recordId = spec.context.get(CONTEXT_RECORD_ID);
        ContentVersion version = new ContentVersion(
            Title = title,
            PathOnClient = String.isBlank(fileName) ? spec.outputFile : fileName,
            VersionData = content,
            FirstPublishLocationId = String.isBlank(recordId) ? null : Id.valueOf(recordId)
        );
        Database.insert(version, AccessLevel.USER_MODE);
    }
}
