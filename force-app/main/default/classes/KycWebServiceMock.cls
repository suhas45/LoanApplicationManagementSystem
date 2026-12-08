/**
 * LAMS-042: canned KYC answers for tests. SOAP stubs call WebServiceCallout.invoke, which only a WebServiceMock
 * intercepts (an HttpCalloutMock never sees it). Returns the given status, or throws a CalloutException like a SOAP
 * fault. Counts the calls (static, so a test can read it whatever instance ran) and keeps the last request.
 */
@IsTest
public class KycWebServiceMock implements WebServiceMock {
    public static Integer calls = 0;
    public static KycSoapClient.verifyKycRequest_element lastRequest;

    private String status;
    private Boolean fault = false;

    /** Answers with this status (Verified, Rejected, Pending, ...). */
    public KycWebServiceMock(String status) {
        this.status = status;
    }

    /** Pass true to throw a CalloutException, as a SOAP fault does. */
    public KycWebServiceMock(Boolean fault) {
        this.fault = fault;
    }

    public void doInvoke(Object stub, Object request, Map<String, Object> response, String endpoint, String soapAction,
        String requestName, String responseNS, String responseName, String responseType) {
        calls++;
        lastRequest = (KycSoapClient.verifyKycRequest_element) request;
        if (fault) {
            throw new CalloutException('Web service callout failed: KYC service temporarily unavailable');
        }
        KycSoapClient.verifyKycResponse_element res = new KycSoapClient.verifyKycResponse_element();
        res.status = status;
        res.referenceId = 'KYC-TEST-' + calls;
        res.reason = status == 'Rejected' ? 'NAME_MISMATCH' : null;
        response.put('response_x', res);
    }
}
