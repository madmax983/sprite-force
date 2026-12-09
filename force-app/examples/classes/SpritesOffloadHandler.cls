/**
 * @description Receives the result of an offload job. The job calls the handler after its last callout,
 * so the handler can do DML. Implement this interface in a public class with a no-argument constructor.
 */
public interface SpritesOffloadHandler {
    /**
     * @description The job finished. The command exited with code 0.
     * @param spec The job settings. Use `spec.context` for your own values.
     * @param output The bytes of the output file.
     */
    void onComplete(SpritesOffloadSpec spec, Blob output);

    /**
     * @description The job failed. Causes: the command exited with a code that is not 0, the service failed,
     * the command did not end after `maxPolls`, a callout failed, or the Apex job stopped with an error.
     * @param spec The job settings.
     * @param message The reason. It can contain the end of stderr and a cleanup error.
     */
    void onFailure(SpritesOffloadSpec spec, String message);
}
