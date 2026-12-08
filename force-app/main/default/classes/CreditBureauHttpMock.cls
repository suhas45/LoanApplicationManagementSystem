/**
 * LAMS-041: canned bureau answers for tests (a test can never call out). Either a status code and body, or a thrown
 * CalloutException (timeout, host unreachable). Counts the calls and keeps the last request for assertions.
 */
@IsTest
public class CreditBureauHttpMock implements HttpCalloutMock {
    private Integer statusCode;
    private String body;
    private Boolean throwException = false;

    public Integer calls = 0;
    public HttpRequest lastRequest;

    public CreditBureauHttpMock(Integer statusCode, String body) {
        this.statusCode = statusCode;
        this.body = body;
    }

    /** Pass true to throw a CalloutException instead of answering. */
    public CreditBureauHttpMock(Boolean throwException) {
        this.throwException = throwException;
    }

    public HttpResponse respond(HttpRequest req) {
        calls++;
        lastRequest = req;
        if (throwException) {
            throw new CalloutException('Read timed out');
        }
        HttpResponse res = new HttpResponse();
        res.setStatusCode(statusCode);
        res.setHeader('Content-Type', 'application/json');
        res.setBody(body);
        return res;
    }
}
