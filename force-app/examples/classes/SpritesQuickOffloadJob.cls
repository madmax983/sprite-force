/**
 * @description Runs a short command on a sprite in one Queueable step. Use it for work that ends in less than
 * about 100 seconds. For longer work, use SpritesBackgroundOffloadJob.
 *
 * Steps: get or create the sprite, upload the inputs, run the command with `execCommand`, read the output,
 * clean up, call the handler.
 */
public with sharing class SpritesQuickOffloadJob implements Queueable, Database.AllowsCallouts {
    private static final Integer STDERR_TAIL = 1000;
    private final SpritesOffloadSpec spec;

    /**
     * @description Makes the job.
     * @param spec The job settings.
     * @throws SpritesException If the settings are not valid.
     */
    public SpritesQuickOffloadJob(SpritesOffloadSpec spec) {
        SpritesValidator.requireValue(spec, 'spec');
        spec.validate();
        this.spec = spec;
    }

    /**
     * @description Puts the job in the Apex job queue.
     * @param spec The job settings.
     * @return The ID of the Queueable job.
     */
    public static Id start(SpritesOffloadSpec spec) {
        return System.enqueueJob(new SpritesQuickOffloadJob(spec));
    }

    /**
     * @description Runs the job.
     * @param context The Queueable context. Can be null.
     */
    public void execute(QueueableContext context) {
        SpritesClient client = new SpritesClient();
        Blob output = null;
        String failure = null;
        try {
            SpritesOffloadSteps.prepareSprite(client, spec);
            SpritesOffloadSteps.uploadInputs(client, spec);
            SpritesExecModels.ExecResult result = client.exec()
                .execCommand(
                    spec.getSpriteName(),
                    new SpritesExecModels.ExecRequest(spec.command).withDir(spec.getWorkDir())
                );
            if (result.isSuccess()) {
                output = SpritesOffloadSteps.readFile(client, spec, spec.outputFile);
            } else {
                failure =
                    'The command stopped with exit code ' +
                    result.getExitCode() +
                    '.\n' +
                    SpritesOffloadSteps.tail(result.getStderr(), STDERR_TAIL);
            }
        } catch (SpritesException e) {
            failure = e.getMessage();
        }
        String cleanupWarning = SpritesOffloadSteps.cleanUp(client, spec, null);
        SpritesOffloadSteps.finish(spec, output, failure, cleanupWarning);
    }
}
