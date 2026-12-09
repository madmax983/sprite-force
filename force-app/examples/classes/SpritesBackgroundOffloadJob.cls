/**
 * @description Runs a long command on a sprite. The command runs as a sprite service, so it does not depend on
 * an open callout. A chain of Queueable jobs checks the status until the command ends.
 *
 * Step 1 (submit): get or create the sprite, upload the inputs and a runner script, start the service.
 * Step 2 to n (poll): list the job folder. When the `.done` file exists, read the exit code and the output,
 * clean up, and call the handler. If not, wait `pollMinutes` and check again, up to `maxPolls` times.
 *
 * The runner script writes `.exit_code` and then `.done`. If the service starts again after the command ends,
 * the script sees `.done` and stops. So the command runs one time.
 */
public with sharing class SpritesBackgroundOffloadJob implements Queueable, Database.AllowsCallouts {
    /** @description Runner script in the job folder. */
    public static final String RUNNER_FILE = '.sprites-runner.sh';
    private static final String DONE_FILE = '.done';
    private static final String EXIT_CODE_FILE = '.exit_code';
    private static final String STDERR_FILE = '.stderr.log';
    private static final String START_LOG_DURATION = '1s';
    private static final Integer STDERR_TAIL = 1000;
    private static final String RUNNER_SCRIPT = String.join(
        new List<String>{
            '#!/bin/sh',
            '# Written by SpritesBackgroundOffloadJob. Runs the job command one time.',
            'cd "$(dirname "$0")" || exit 1',
            'if [ -f ' +
            DONE_FILE +
            ' ]; then',
            '    exit 0',
            'fi',
            '"$@" > .stdout.log 2> ' + STDERR_FILE,
            'echo $? > ' + EXIT_CODE_FILE,
            'touch ' + DONE_FILE,
            ''
        },
        '\n'
    );

    /** @description Jobs that the chain step would enqueue. Tests set it, because tests cannot chain jobs. */
    @TestVisible
    private static List<SpritesBackgroundOffloadJob> chainedForTest;

    @TestVisible
    private final SpritesOffloadSpec spec;
    @TestVisible
    private final Integer pollCount;

    /**
     * @description Makes the submit step.
     * @param spec The job settings.
     * @throws SpritesException If the settings are not valid.
     */
    public SpritesBackgroundOffloadJob(SpritesOffloadSpec spec) {
        this(spec, 0);
        SpritesValidator.requireValue(spec, 'spec');
        spec.validate();
    }

    @TestVisible
    private SpritesBackgroundOffloadJob(SpritesOffloadSpec spec, Integer pollCount) {
        this.spec = spec;
        this.pollCount = pollCount;
    }

    /**
     * @description Puts the submit step in the Apex job queue.
     * @param spec The job settings.
     * @return The ID of the first Queueable job.
     */
    public static Id start(SpritesOffloadSpec spec) {
        return System.enqueueJob(new SpritesBackgroundOffloadJob(spec));
    }

    /**
     * @description Runs one step. Enqueues the next poll step if the command has not ended.
     * @param context The Queueable context. Can be null.
     */
    public void execute(QueueableContext context) {
        SpritesBackgroundOffloadJob next = runStep();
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

    @TestVisible
    private SpritesBackgroundOffloadJob runStep() {
        SpritesClient client = new SpritesClient();
        Outcome outcome = new Outcome();
        try {
            if (pollCount == 0) {
                submit(client);
                return nextPoll();
            }
            if (!poll(client, outcome)) {
                return nextPoll();
            }
        } catch (SpritesException e) {
            if (pollCount > 0 && pollCount < spec.maxPolls && isTemporary(e)) {
                return nextPoll();
            }
            outcome.failure = e.getMessage();
        }
        String cleanupWarning = SpritesOffloadSteps.cleanUp(client, spec, spec.getServiceName());
        SpritesOffloadSteps.finish(spec, outcome.output, outcome.failure, cleanupWarning);
        return null;
    }

    private void submit(SpritesClient client) {
        SpritesOffloadSteps.prepareSprite(client, spec);
        SpritesOffloadSteps.uploadInputs(client, spec);
        // The poll steps do not need the inputs. Do not keep them in the queued job state.
        spec.inputFiles.clear();
        SpritesOffloadSteps.writeFile(client, spec, RUNNER_FILE, Blob.valueOf(RUNNER_SCRIPT));
        List<String> args = new List<String>{ spec.getWorkPath(RUNNER_FILE) };
        args.addAll(spec.command);
        client.services()
            .createService(
                spec.getSpriteName(),
                spec.getServiceName(),
                new SpritesServiceModels.ServiceRequest('sh').withArgs(args).withDir(spec.getWorkDir()),
                START_LOG_DURATION
            );
    }

    // Returns true when the job has an outcome. Returns false when the command still runs.
    private Boolean poll(SpritesClient client, Outcome outcome) {
        if (isDone(client)) {
            String exitCode = SpritesOffloadSteps.readFile(client, spec, EXIT_CODE_FILE).toString().trim();
            if (exitCode == '0') {
                outcome.output = SpritesOffloadSteps.readFile(client, spec, spec.outputFile);
            } else {
                outcome.failure = 'The command stopped with exit code ' + exitCode + '.\n' + readStderr(client);
            }
            return true;
        }
        SpritesServiceModels.Service service = client.services()
            .getService(spec.getSpriteName(), spec.getServiceName());
        if (service.state != null && service.state.status == SpritesServiceModels.STATUS_FAILED) {
            outcome.failure = 'The service failed: ' + service.state.error;
            return true;
        }
        if (pollCount >= spec.maxPolls) {
            outcome.failure = 'The command did not finish after ' + pollCount + ' polls.';
            return true;
        }
        return false;
    }

    private Boolean isDone(SpritesClient client) {
        SpritesFileSystemModels.DirectoryListing listing = client.files()
            .listDirectory(spec.getSpriteName(), new SpritesFileSystemModels.ListDirectoryRequest(spec.getWorkDir()));
        for (SpritesFileSystemModels.Entry entry : listing.entries) {
            if (DONE_FILE.equals(entry.name)) {
                return true;
            }
        }
        return false;
    }

    private String readStderr(SpritesClient client) {
        try {
            return SpritesOffloadSteps.tail(
                SpritesOffloadSteps.readFile(client, spec, STDERR_FILE).toString(),
                STDERR_TAIL
            );
        } catch (SpritesException e) {
            return '(stderr is not available: ' + e.getMessage() + ')';
        }
    }

    private SpritesBackgroundOffloadJob nextPoll() {
        return new SpritesBackgroundOffloadJob(spec, pollCount + 1);
    }

    // A callout failure or a retryable API status can clear by itself. The next poll tries again.
    private static Boolean isTemporary(SpritesException e) {
        return e instanceof SpritesApiException ? ((SpritesApiException) e).isRetryable() : true;
    }

    private class Outcome {
        Blob output;
        String failure;
    }
}
