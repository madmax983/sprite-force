/**
 * @description Test mock for Sprites callouts. It records each request and returns queued responses in order.
 * Use it in your own tests: `SpritesHttpMock mock = SpritesHttpMock.install().enqueue(200, '{}');`
 */
@IsTest
public class SpritesHttpMock implements HttpCalloutMock {
    /** @description Base URL of the test client. */
    public static final String TEST_BASE_URL = 'https://api.sprites.dev';
    /** @description Token of the test client. */
    public static final String TEST_TOKEN = 'test-token';

    /** @description Requests in the order of the callouts. */
    public final List<HttpRequest> requests = new List<HttpRequest>();
    private final List<Object> queue = new List<Object>();

    /**
     * @description Makes a mock and sets it with `Test.setMock`.
     * @return The mock.
     */
    public static SpritesHttpMock install() {
        SpritesHttpMock mock = new SpritesHttpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }

    /**
     * @description Makes a client that uses the test base URL and token.
     * @return The client.
     */
    public static SpritesClient client() {
        return new SpritesClient(new SpritesConfig(TEST_BASE_URL).withBearerToken(TEST_TOKEN));
    }

    /**
     * @description Queues a JSON response.
     * @param status HTTP status.
     * @param body Body text.
     * @return This mock.
     */
    public SpritesHttpMock enqueue(Integer status, String body) {
        return enqueue(status, body, 'application/json');
    }

    /**
     * @description Queues a text response.
     * @param status HTTP status.
     * @param body Body text.
     * @param contentType Content type.
     * @return This mock.
     */
    public SpritesHttpMock enqueue(Integer status, String body, String contentType) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(status);
        res.setBody(body == null ? '' : body);
        res.setHeader('Content-Type', contentType);
        return enqueueResponse(res);
    }

    /**
     * @description Queues a binary response.
     * @param status HTTP status.
     * @param body Body bytes.
     * @param contentType Content type.
     * @return This mock.
     */
    public SpritesHttpMock enqueueBlob(Integer status, Blob body, String contentType) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(status);
        res.setBodyAsBlob(body);
        res.setHeader('Content-Type', contentType);
        return enqueueResponse(res);
    }

    /**
     * @description Queues a response.
     * @param res The response.
     * @return This mock.
     */
    public SpritesHttpMock enqueueResponse(HttpResponse res) {
        queue.add(res);
        return this;
    }

    /**
     * @description Queues an exception. The callout throws it.
     * @param e The exception.
     * @return This mock.
     */
    public SpritesHttpMock enqueueException(Exception e) {
        queue.add(e);
        return this;
    }

    /**
     * @description Gives the last request.
     * @return The request, or null.
     */
    public HttpRequest lastRequest() {
        return requests.isEmpty() ? null : requests[requests.size() - 1];
    }

    /**
     * @description Parses the JSON body of the last request.
     * @return The body as a map.
     */
    public Map<String, Object> lastJsonBody() {
        return (Map<String, Object>) JSON.deserializeUntyped(lastRequest().getBody());
    }

    /**
     * @description Records the request and returns the next queued item.
     * @param req The request.
     * @return The response.
     */
    public HttpResponse respond(HttpRequest req) {
        requests.add(req);
        if (queue.isEmpty()) {
            throw new SpritesException('Sprites: No mock response is queued.');
        }
        Object next = queue.remove(0);
        if (next instanceof Exception) {
            throw (Exception) next;
        }
        return (HttpResponse) next;
    }
}
