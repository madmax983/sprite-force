/**
 * @description The file protocol of the worker queue (see the worker script). SpritesWorkerJob and
 * SpritesWorkerResultJob use these steps. Each step except `describeFailure` makes callouts.
 */
public inherited sharing class SpritesWorkerProtocol {
    /** @description Folder of the Salesforce settings on the worker sprite. */
    public static final String CONFIG_FOLDER = SpritesWorker.ROOT + '/config';
    /** @description File of the Salesforce settings. The worker needs it to publish events. */
    public static final String CONFIG_FILE = 'salesforce.json';
    /** @description Value of the job file field `notify` that asks for a Platform Event. */
    public static final String NOTIFY_EVENT = 'event';
    /** @description Result status of a job that ended with exit code 0. */
    public static final String SUCCEEDED = 'succeeded';
    private static final Integer STDERR_TAIL = 1000;
    private static final Integer MAX_TIMEOUT_SECONDS = 7 * 24 * 3600;
    // The job gives the worker a deadline this many seconds before the last poll. The deadline counts from the
    // submit, so time in the inbox counts too. The worker rejects a job after the deadline, and stops a task at it.
    // Then the last poll finds a result.
    private static final Integer TIMEOUT_MARGIN_SECONDS = 30;

    /**
     * @description Gives the task timeout that the job sends to the worker: the poll time of the spec, less a
     * margin.
     * @param spec The job settings.
     * @return Seconds. 30 to 604800.
     */
    public static Integer timeoutSeconds(SpritesOffloadSpec spec) {
        Long pollSeconds = (Long) spec.pollMinutes * spec.maxPolls * 60 - TIMEOUT_MARGIN_SECONDS;
        Long bounded = Math.min((Long) MAX_TIMEOUT_SECONDS, Math.max((Long) TIMEOUT_MARGIN_SECONDS, pollSeconds));
        return bounded.intValue();
    }

    /**
     * @description Makes sure that the worker service runs.
     * @param client The client.
     * @param spec The job settings.
     * @throws SpritesException If the service does not run.
     */
    public static void checkRunning(SpritesClient client, SpritesOffloadSpec spec) {
        String sprite = spec.getSpriteName();
        if (!SpritesWorker.isRunning(client, sprite)) {
            throw new SpritesException(
                'Sprites: the worker service does not run on sprite ' + sprite + '. Run SpritesWorker.install.'
            );
        }
    }

    /**
     * @description Makes sure that the worker has the Salesforce settings. Reads only the folder listing, never
     * the file: the file holds a secret.
     * @param client The client.
     * @param spec The job settings.
     * @throws SpritesException If the file does not exist.
     */
    public static void checkEventSettings(SpritesClient client, SpritesOffloadSpec spec) {
        Boolean found = false;
        try {
            SpritesFileSystemModels.DirectoryListing listing = client.files()
                .listDirectory(spec.getSpriteName(), new SpritesFileSystemModels.ListDirectoryRequest(CONFIG_FOLDER));
            for (SpritesFileSystemModels.Entry entry : listing.entries) {
                found = found || CONFIG_FILE.equals(entry.name);
            }
        } catch (SpritesApiException e) {
            if (e.statusCode != 404) {
                throw e;
            }
        }
        if (!found) {
            throw new SpritesException(
                'Sprites: the worker cannot publish events. Write ' + CONFIG_FOLDER + '/' + CONFIG_FILE + ' first.'
            );
        }
    }

    /**
     * @description Removes the files of an earlier run with the same job ID. Then uploads the inputs and clears
     * them in the spec, so the next steps do not keep them.
     * @param client The client.
     * @param spec The job settings.
     */
    public static void uploadInputs(SpritesClient client, SpritesOffloadSpec spec) {
        String sprite = spec.getSpriteName();
        SpritesOffloadSteps.deleteFolderIfExists(client, sprite, spec.getWorkDir());
        SpritesOffloadSteps.deleteFileIfExists(client, sprite, resultPath(spec));
        SpritesOffloadSteps.uploadInputs(client, spec);
        spec.inputFiles.clear();
    }

    /**
     * @description Makes the job file content. The deadline counts from now.
     * @param spec The job settings.
     * @return The job file fields.
     */
    public static Map<String, Object> newJobFile(SpritesOffloadSpec spec) {
        List<String> args = spec.command.clone();
        String task = args.remove(0);
        Integer timeout = timeoutSeconds(spec);
        return new Map<String, Object>{
            'id' => spec.jobId,
            'task' => task,
            'args' => args,
            'timeoutSeconds' => timeout,
            'deadline' => Datetime.now().getTime() / 1000 + timeout
        };
    }

    /**
     * @description Puts the job in the inbox. Writes `inbox/.<id>.json.tmp`, then renames it, so the worker never
     * reads a partial file.
     * @param client The client.
     * @param spec The job settings.
     * @param job The job file fields.
     */
    public static void sendJobFile(SpritesClient client, SpritesOffloadSpec spec, Map<String, Object> job) {
        String sprite = spec.getSpriteName();
        String tmpPath = SpritesWorker.ROOT + '/inbox/.' + spec.jobId + '.json.tmp';
        client.files()
            .writeFile(
                sprite,
                new SpritesFileSystemModels.WriteFileRequest(tmpPath, Blob.valueOf(JSON.serialize(job)))
                    .withMkdirParents(true)
            );
        client.files().renameFile(sprite, new SpritesFileSystemModels.RenameRequest(tmpPath, inboxPath(spec)));
    }

    /**
     * @description Reads the result file of the worker.
     * @param client The client.
     * @param spec The job settings.
     * @return The result fields. Null if the worker has not written the result yet.
     */
    public static Map<String, Object> readResult(SpritesClient client, SpritesOffloadSpec spec) {
        Blob body;
        try {
            body = client.files().readFile(spec.getSpriteName(), resultPath(spec));
        } catch (SpritesApiException e) {
            if (e.statusCode == 404) {
                return null;
            }
            throw e;
        }
        Object parsed;
        try {
            parsed = JSON.deserializeUntyped(body.toString());
        } catch (JSONException e) {
            throw new SpritesException('Sprites: the worker result is not valid JSON.', e);
        }
        if (!(parsed instanceof Map<String, Object>)) {
            throw new SpritesException('Sprites: the worker result is not a JSON object.');
        }
        return (Map<String, Object>) parsed;
    }

    /**
     * @description Makes the failure text of a result: task, status, exit code, error, and the end of stderr.
     * @param result The result fields.
     * @return The text.
     */
    public static String describeFailure(Map<String, Object> result) {
        String text =
            'The worker task ' +
            String.valueOf(result.get('task')) +
            ' ' +
            String.valueOf(result.get('status'));
        if (result.get('exitCode') != null) {
            text += ' with exit code ' + String.valueOf(result.get('exitCode'));
        }
        text += '.';
        if (result.get('error') != null) {
            text += ' ' + String.valueOf(result.get('error'));
        }
        Object stderr = result.get('stderrTail');
        String tail = SpritesOffloadSteps.tail(stderr == null ? null : String.valueOf(stderr), STDERR_TAIL);
        return String.isBlank(tail) ? text : text + '\n' + tail;
    }

    /**
     * @description Deletes the job folder and the result file. Use it after the worker wrote the result.
     * @param client The client.
     * @param spec The job settings.
     * @return Null, or the cleanup error text.
     */
    public static String cleanUp(SpritesClient client, SpritesOffloadSpec spec) {
        String warning = SpritesOffloadSteps.cleanUp(client, spec, null);
        return deleteFile(client, spec, resultPath(spec), warning);
    }

    /**
     * @description Takes the job back from the inbox, so the worker does not run a job that nobody waits for.
     * Then cleans up as `cleanUp`.
     * @param client The client.
     * @param spec The job settings.
     * @return Null, or the cleanup error text.
     */
    public static String withdraw(SpritesClient client, SpritesOffloadSpec spec) {
        String warning = deleteFile(client, spec, inboxPath(spec), null);
        String rest = cleanUp(client, spec);
        if (rest == null) {
            return warning;
        }
        return warning == null ? rest : warning + '\n' + rest;
    }

    private static String deleteFile(SpritesClient client, SpritesOffloadSpec spec, String path, String warning) {
        try {
            SpritesOffloadSteps.deleteFileIfExists(client, spec.getSpriteName(), path);
            return warning;
        } catch (SpritesException e) {
            String text = 'Cleanup failed: ' + e.getMessage();
            return warning == null ? text : warning + '\n' + text;
        }
    }

    /**
     * @description Gives the path of the job file in the inbox.
     * @param spec The job settings.
     * @return The absolute path.
     */
    public static String inboxPath(SpritesOffloadSpec spec) {
        return SpritesWorker.ROOT + '/inbox/' + spec.jobId + '.json';
    }

    /**
     * @description Gives the path of the result file.
     * @param spec The job settings.
     * @return The absolute path.
     */
    public static String resultPath(SpritesOffloadSpec spec) {
        return SpritesWorker.ROOT + '/done/' + spec.jobId + '.json';
    }
}
