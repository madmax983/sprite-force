/**
 * @description Cleans up when an offload job stops with an error that the job cannot catch. Examples: a limit
 * error, an error in the handler, or a failed enqueue of the next poll. The finalizer deletes the sprite (or
 * stops the service and deletes the job folder). Then it calls `onFailure` of the handler.
 *
 * Each offload job attaches a finalizer when it runs as a Queueable. In event mode, the finalizer also marks the
 * `Sprites_Job__c` record Failed.
 */
public with sharing class SpritesOffloadFinalizer implements Finalizer, Database.AllowsCallouts {
    private final SpritesOffloadSpec spec;
    private final String serviceName;
    private final Id trackingId;

    /**
     * @description Makes the finalizer.
     * @param spec The job settings.
     * @param serviceName The service to stop when the sprite stays. Null for a quick job.
     */
    public SpritesOffloadFinalizer(SpritesOffloadSpec spec, String serviceName) {
        this(spec, serviceName, null);
    }

    /**
     * @description Makes the finalizer of an event mode job.
     * @param spec The job settings.
     * @param serviceName The service to stop when the sprite stays. Can be null.
     * @param trackingId The `Sprites_Job__c` record. Null in poll mode.
     */
    public SpritesOffloadFinalizer(SpritesOffloadSpec spec, String serviceName, Id trackingId) {
        this.spec = spec;
        this.serviceName = serviceName;
        this.trackingId = trackingId;
    }

    /**
     * @description Runs after the job. Does nothing if the job did not stop with an error.
     * @param context The finalizer context.
     */
    public void execute(FinalizerContext context) {
        if (context.getResult() != ParentJobResult.UNHANDLED_EXCEPTION) {
            return;
        }
        Exception error = context.getException();
        String failure =
            'The Apex job stopped with an error: ' +
            (error == null ? 'no details' : error.getTypeName() + ': ' + error.getMessage());
        String cleanupWarning = SpritesOffloadSteps.cleanUp(new SpritesClient(), spec, serviceName);
        if (trackingId != null) {
            // Without this, the sweeper finds the job later and calls the handler a second time.
            SpritesJobRecords.markFailed(
                trackingId,
                cleanupWarning == null ? failure : failure + '\n' + cleanupWarning
            );
        }
        SpritesOffloadSteps.finish(spec, null, failure, cleanupWarning);
    }
}
