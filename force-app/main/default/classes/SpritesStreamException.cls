/**
 * @description The client throws this exception when an action stream (NDJSON, status 200) contains an `error` event.
 */
public class SpritesStreamException extends SpritesException {
    /** @description All events of the stream, in order. */
    public List<Map<String, Object>> events { get; private set; }
    /** @description Error code of the error event, or null. */
    public String errorCode { get; private set; }

    /**
     * @description Makes the exception from the stream events.
     * @param events All events of the stream.
     * @param errorEvent The first event with type `error`.
     * @return The exception.
     */
    public static SpritesStreamException fromEvents(List<Map<String, Object>> events, Map<String, Object> errorEvent) {
        String code = SpritesJson.getString(errorEvent, 'code');
        String text = SpritesJson.firstNonBlank(
            new List<String>{
                SpritesJson.getString(errorEvent, 'error'),
                SpritesJson.getString(errorEvent, 'data'),
                SpritesJson.getString(errorEvent, 'message')
            }
        );
        if (text == null) {
            text = 'The stream returned an error event.';
        }
        SpritesStreamException e = new SpritesStreamException(
            'Sprites stream error' + (code == null ? '' : ' (' + code + ')') + ': ' + text
        );
        e.events = events;
        e.errorCode = code;
        return e;
    }
}
