/**
 * @description Sends a job to a worker sprite (see SpritesWorker). The worker service is already on the sprite,
 * so a job needs no new sprite and no new service.
 *
 * Step 1 (submit): check that the worker runs, upload the inputs to `jobs/<jobId>`, write the job file to
 * `inbox/.<jobId>.json.tmp`, and rename it to `inbox/<jobId>.json`. The rename makes the job visible to the
 * worker in one step.
 * Step 2 to n (poll): read `done/<jobId>.json`. If it does not exist, wait `pollMinutes` and check again, up to
 * `maxPolls` times. When it exists, read the output, delete the job files, and call the handler.
 *
 * Spec rules: `command[0]` is the task name. The other items are the task arguments. Call
 * `withSprite(workerSprite)`. The job sets the work root to `SpritesWorker.JOBS_ROOT`.
 */
public with sharing class SpritesWorkerJob implements Queueable, Database.AllowsCallouts {
    private static final Integer STDERR_TAIL = 1000;
    private static final Integer MAX_TIMEOUT_SECONDS = 7 * 24 * 3600;
    // The job gives the worker a deadline this many seconds before the last poll. The deadline counts from the
    // submit, so time in the inbox counts too. The worker rejects a job after the deadline, and stops a task at it.
    // Then the last poll finds a result.
    private static final Integer TIMEOUT_MARGIN_SECONDS = 30;

    /** @description Jobs that the chain step would enqueue. Tests set it, because tests cannot chain jobs. */
    @TestVisible
    private static List<SpritesWorkerJob> chainedForTest;

    @TestVisible
    private final SpritesOffloadSpec spec;
    @TestVisible
    private final Integer pollCount;

    /**
     * @description Makes the submit step. Sets the work root of the spec to `SpritesWorker.JOBS_ROOT`.
     * @param spec The job settings.
     * @throws SpritesException If the settings are not valid.
     */
    public SpritesWorkerJob(SpritesOffloadSpec spec) {
        this(spec, 0);
        SpritesValidator.requireValue(spec, 'spec');
        if (spec.deleteSprite) {
            throw new SpritesException('Sprites: a worker job needs the worker sprite. Call withSprite(name).');
        }
        spec.withWorkRoot(SpritesWorker.JOBS_ROOT);
        spec.validate();
        SpritesWorker.checkTaskName(spec.command[0]);
    }

    @TestVisible
    private SpritesWorkerJob(SpritesOffloadSpec spec, Integer pollCount) {
        this.spec = spec;
        this.pollCount = pollCount;
    }

    /**
     * @description Puts the submit step in the Apex job queue.
     * @param spec The job settings.
     * @return The ID of the first Queueable job.
     */
    public static Id start(SpritesOffloadSpec spec) {
        return System.enqueueJob(new SpritesWorkerJob(spec));
    }

    /**
     * @description Runs one step. Enqueues the next poll step if the worker has no result yet.
     * @param context The Queueable context. Null in a direct call. Then the job attaches no finalizer.
     */
    public void execute(QueueableContext context) {
        if (context != null) {
            System.attachFinalizer(new SpritesOffloadFinalizer(spec, null));
        }
        SpritesWorkerJob next = runStep();
        if (next == null) {
            return;
        }
        if (chainedForTest != null) {
            chainedForTest.add(next);
            return;
        }
        AsyncOptions options = new AsyncOptions();
        options.MinimumQueueableDelayInMinutes = spec.pollMinutes;
        System.enqueueJob(next, options);
    }

    /**
     * @description Gives the task timeout that the job sends to the worker. The worker stops the task before
     * the last poll.
     * @param spec The job settings.
     * @return Seconds. 30 to 604800.
     */
    @TestVisible
    private static Integer timeoutSeconds(SpritesOffloadSpec spec) {
        Long pollSeconds = (Long) spec.pollMinutes * spec.maxPolls * 60 - TIMEOUT_MARGIN_SECONDS;
        Long bounded = Math.min((Long) MAX_TIMEOUT_SECONDS, Math.max((Long) TIMEOUT_MARGIN_SECONDS, pollSeconds));
        return bounded.intValue();
    }

    @TestVisible
    private SpritesWorkerJob runStep() {
        SpritesClient client = new SpritesClient();
        Blob output = null;
        String failure = null;
        Map<String, Object> result = null;
        try {
            if (pollCount == 0) {
                submit(client);
                return nextPoll();
            }
            result = readResult(client);
            if (result == null) {
                if (pollCount < spec.maxPolls) {
                    return nextPoll();
                }
                failure = 'The worker did not finish the job after ' + pollCount + ' polls.';
            } else if ('succeeded'.equals(result.get('status'))) {
                output = SpritesOffloadSteps.readFile(client, spec, spec.outputFile);
            } else {
                failure = describeFailure(result);
            }
        } catch (SpritesException e) {
            if (pollCount > 0 && pollCount < spec.maxPolls && SpritesOffloadSteps.isTemporary(e)) {
                return nextPoll();
            }
            failure = e.getMessage();
        }
        // No result: the job can still wait in the inbox. Take it back, so the worker does not run it.
        String cleanupWarning = cleanUp(client, result == null);
        SpritesOffloadSteps.finish(spec, output, failure, cleanupWarning);
        return null;
    }

    private void submit(SpritesClient client) {
        String sprite = spec.getSpriteName();
        if (!SpritesWorker.isRunning(client, sprite)) {
            throw new SpritesException(
                'Sprites: the worker service does not run on sprite ' + sprite + '. Run SpritesWorker.install.'
            );
        }
        // Remove files of an earlier run with the same job ID.
        SpritesOffloadSteps.deleteFolderIfExists(client, sprite, spec.getWorkDir());
        SpritesOffloadSteps.deleteFileIfExists(client, sprite, resultPath());
        SpritesOffloadSteps.uploadInputs(client, spec);
        // The poll steps do not need the inputs. Do not keep them in the queued job state.
        spec.inputFiles.clear();

        List<String> args = spec.command.clone();
        String task = args.remove(0);
        Map<String, Object> job = new Map<String, Object>{
            'id' => spec.jobId,
            'task' => task,
            'args' => args,
            'timeoutSeconds' => timeoutSeconds(spec),
            'deadline' => Datetime.now().getTime() / 1000 + timeoutSeconds(spec)
        };
        String tmpPath = SpritesWorker.ROOT + '/inbox/.' + spec.jobId + '.json.tmp';
        client.files()
            .writeFile(
                sprite,
                new SpritesFileSystemModels.WriteFileRequest(tmpPath, Blob.valueOf(JSON.serialize(job)))
                    .withMkdirParents(true)
            );
        client.files().renameFile(sprite, new SpritesFileSystemModels.RenameRequest(tmpPath, inboxPath()));
    }

    // Returns null when the worker has not written the result yet.
    private Map<String, Object> readResult(SpritesClient client) {
        Blob body;
        try {
            body = client.files().readFile(spec.getSpriteName(), resultPath());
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

    private static String describeFailure(Map<String, Object> result) {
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

    private String cleanUp(SpritesClient client, Boolean withdrawJob) {
        String warning = null;
        if (withdrawJob) {
            warning = deleteFile(client, inboxPath(), warning);
        }
        String folderWarning = SpritesOffloadSteps.cleanUp(client, spec, null);
        if (folderWarning != null) {
            warning = warning == null ? folderWarning : warning + '\n' + folderWarning;
        }
        return deleteFile(client, resultPath(), warning);
    }

    private String deleteFile(SpritesClient client, String path, String warning) {
        try {
            SpritesOffloadSteps.deleteFileIfExists(client, spec.getSpriteName(), path);
            return warning;
        } catch (SpritesException e) {
            String text = 'Cleanup failed: ' + e.getMessage();
            return warning == null ? text : warning + '\n' + text;
        }
    }

    private String inboxPath() {
        return SpritesWorker.ROOT + '/inbox/' + spec.jobId + '.json';
    }

    private String resultPath() {
        return SpritesWorker.ROOT + '/done/' + spec.jobId + '.json';
    }

    private SpritesWorkerJob nextPoll() {
        return new SpritesWorkerJob(spec, pollCount + 1);
    }
}
