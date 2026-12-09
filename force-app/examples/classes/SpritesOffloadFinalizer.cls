/**
 * @description Cleans up when an offload job stops with an error that the job cannot catch. Examples: a limit
 * error, an error in the handler, or a failed enqueue of the next poll. The finalizer deletes the sprite (or
 * stops the service and deletes the job folder). Then it calls `onFailure` of the handler.
 *
 * Each offload job attaches a finalizer when it runs as a Queueable. In event mode, the finalizer takes the job file
 * back from the inbox and marks the `Sprites_Job__c` record Failed, but only while the job waits for the worker.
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
        if (trackingId != null) {
            finishEventJob(failure);
            return;
        }
        String cleanupWarning = SpritesOffloadSteps.cleanUp(new SpritesClient(), spec, serviceName);
        SpritesOffloadSteps.finish(spec, null, failure, cleanupWarning);
    }

    // Event mode. If the job still waits for the worker, take the job file back from the inbox, so the worker does
    // not run the job without its inputs. If a result step owns the job, leave it to that step.
    private void finishEventJob(String failure) {
        if (!SpritesJobRecords.isWaiting(trackingId)) {
            return;
        }
        String cleanupWarning = SpritesWorkerProtocol.withdraw(new SpritesClient(), spec);
        String message = cleanupWarning == null ? failure : failure + '\n' + cleanupWarning;
        if (SpritesJobRecords.markFailed(trackingId, message, SpritesJobRecords.WAITING_STATUSES)) {
            SpritesOffloadSteps.finish(spec, null, failure, cleanupWarning);
        }
    }
}
