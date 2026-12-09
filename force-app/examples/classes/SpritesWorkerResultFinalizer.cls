/**
 * @description Ends an event mode job when its SpritesWorkerResultJob stops with an error that it cannot catch.
 * Examples: an error in the handler, or a limit error. The finalizer takes the job back from the inbox, deletes the
 * job files, marks the job Failed, and calls `onFailure`. It does nothing if another step owns the job now.
 */
public without sharing class SpritesWorkerResultFinalizer implements Finalizer, Database.AllowsCallouts {
    private static final Set<String> COMPLETING = new Set<String>{ SpritesJobRecords.COMPLETING };
    private final Id recordId;
    private final String claimKey;

    /**
     * @description Makes the finalizer.
     * @param recordId The `Sprites_Job__c` record.
     * @param claimKey The claim key of the step.
     */
    public SpritesWorkerResultFinalizer(Id recordId, String claimKey) {
        this.recordId = recordId;
        this.claimKey = claimKey;
    }

    /**
     * @description Runs after the step. Does nothing if the step did not stop with an error.
     * @param context The finalizer context.
     */
    public void execute(FinalizerContext context) {
        if (context.getResult() != ParentJobResult.UNHANDLED_EXCEPTION) {
            return;
        }
        Sprites_Job__c record = SpritesJobRecords.findClaim(recordId, claimKey);
        if (record == null) {
            return;
        }
        Exception error = context.getException();
        String failure =
            'The Apex job stopped with an error: ' +
            (error == null ? 'no details' : error.getTypeName() + ': ' + error.getMessage());
        SpritesOffloadSpec spec;
        try {
            spec = SpritesWorkerResultJob.parseSpec(record.Spec__c);
        } catch (SpritesException e) {
            SpritesJobRecords.markFailed(recordId, failure + '\n' + e.getMessage(), COMPLETING);
            return;
        }
        String cleanupWarning = SpritesWorkerProtocol.withdraw(new SpritesClient(), spec);
        String message = cleanupWarning == null ? failure : failure + '\n' + cleanupWarning;
        if (SpritesJobRecords.markFailed(recordId, message, COMPLETING)) {
            SpritesOffloadSteps.finish(spec, null, failure, cleanupWarning);
        }
    }
}
