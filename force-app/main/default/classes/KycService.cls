/**
 * LAMS-042: verifies the borrower's KYC through the provider's SOAP service (KycSoapClient, WSDL2Apex from
 * mocks/kyc/KycService.wsdl), or reuses a KYC verified within KYC_Reuse_Months__c (BR-10). Every call is logged
 * (BR-65) and retryable (BR-66). The job then runs eligibility, which now sees both the score and the KYC result (§14);
 * KYC Rejected makes it Fail (BR-13).
 *
 * Chained from CreditBureauService after success and failure. Order inside the job: ALL callouts, then the Contact
 * update, then IntegrationLogger.flush(), then EligibilityService (more DML). A callout after any DML would throw
 * "You have uncommitted work pending".
 *
 * WITHOUT SHARING ON PURPOSE: the job runs as whoever submitted, possibly a portal borrower, who can't edit the KYC
 * fields on Contact or read the custom metadata type. Queries and DML are explicit SYSTEM_MODE.
 *
 * Mock mode (KYC_Mock_Mode__c): no callout; the answer is the SOAP envelope in Integration_Setting__mdt
 * KYC.Mock_Response__c, read by SOQL (getInstance() cuts Long Text to 255 characters) and still logged.
 *
 * The SOAP stub doesn't expose the raw XML, so Request__c / Response__c hold a masked one-line summary.
 */
public without sharing class KycService implements Queueable, Database.AllowsCallouts, IntegrationRetryable {
    public static final String INTEGRATION = 'KYC';
    public static final String VERIFIED = 'Verified';
    public static final String REJECTED = 'Rejected';
    private static final String KYC_NS = 'http://lams.example.com/kyc';

    private Set<Id> applicationIds;

    /** IntegrationRetryBatch creates the service by name: Type.forName('KycService').newInstance(). */
    public KycService() {
        this(new Set<Id>());
    }

    public KycService(Set<Id> applicationIds) {
        this.applicationIds = applicationIds == null ? new Set<Id>() : new Set<Id>(applicationIds);
    }

    // ---------------------------------------------------------------- first attempt (queueable)

    public void execute(QueueableContext ctx) {
        if (applicationIds.isEmpty()) {
            return;
        }
        Integration_Setting__mdt setting = setting();
        Date reuseFrom = Date.today().addMonths(-FeatureToggle.kycReuseMonths());

        // One call per borrower, even with several applications for them in this job.
        Map<Id, Loan_Application__c> firstAppByBorrower = new Map<Id, Loan_Application__c>();
        for (Loan_Application__c app : load(applicationIds)) {
            if (app.Borrower__c != null && !firstAppByBorrower.containsKey(app.Borrower__c) && !reusable(app.Borrower__r, reuseFrom)) {
                firstAppByBorrower.put(app.Borrower__c, app);
            }
        }

        // 1 Callouts.
        List<Contact> contacts = new List<Contact>();
        for (Loan_Application__c app : firstAppByBorrower.values()) {
            Integration_Log__c log = IntegrationLogger.start(INTEGRATION, IntegrationLogger.OUTBOUND, app.Id);
            Outcome o = call(app.Borrower__r, setting, log.Correlation_Id__c);
            if (o.isAnswer()) {
                IntegrationLogger.success(log, o.httpStatus, o.request, o.response);
                contacts.add(o.contactUpdate(app.Borrower__c));
            } else {
                IntegrationLogger.failure(log, o.httpStatus, o.request, o.response); // KYC stays Pending
            }
        }

        // 2 Contacts (one DML), 3 logs (one DML), 4 eligibility, 5 routing (LAMS-046).
        save(contacts);
        IntegrationLogger.flush();
        EligibilityService.evaluate(applicationIds);
    }

    // ---------------------------------------------------------------- retry (IntegrationRetryable)

    /** One failed log per transaction, rebuilt from Related_Record_Id__c (the application), never from Request__c. */
    public void retry(Integration_Log__c failedLog) {
        Integration_Setting__mdt setting = setting();
        Id appId = Id.valueOf(failedLog.Related_Record_Id__c);
        List<Loan_Application__c> apps = load(new Set<Id>{ appId });

        if (apps.isEmpty() || apps[0].Borrower__c == null) {
            IntegrationLogger.retried(failedLog, false, null, null, 'Application ' + appId + ' or its borrower not found');
            IntegrationLogger.flush();
            return;
        }
        Loan_Application__c app = apps[0];
        if (reusable(app.Borrower__r, Date.today().addMonths(-FeatureToggle.kycReuseMonths())) || app.Borrower__r.KYC_Status__c == REJECTED) {
            // Settled meanwhile (another application's job, or a manual decision): nothing to call.
            IntegrationLogger.retried(failedLog, true, null, null, 'KYC already ' + app.Borrower__r.KYC_Status__c + ', no call made');
        } else {
            Outcome o = call(app.Borrower__r, setting, failedLog.Correlation_Id__c);
            if (o.isAnswer()) {
                save(new List<Contact>{ o.contactUpdate(app.Borrower__c) });
            }
            IntegrationLogger.retried(failedLog, o.isAnswer(), o.httpStatus, o.request, o.response);
        }
        IntegrationLogger.flush();
        EligibilityService.evaluate(new Set<Id>{ appId });
    }

    // ---------------------------------------------------------------- helpers

    /** One KYC answer. Verified and Rejected are answers; Pending, a fault or anything else is a failure to retry. */
    private class Outcome {
        Integer httpStatus;
        String status;
        String request;
        String response;

        Boolean isAnswer() {
            return status != null && (status.equalsIgnoreCase(VERIFIED) || status.equalsIgnoreCase(REJECTED));
        }

        Contact contactUpdate(Id contactId) {
            Contact c = new Contact(Id = contactId);
            if (status.equalsIgnoreCase(VERIFIED)) {
                c.KYC_Status__c = VERIFIED;
                c.KYC_Verified_Date__c = Date.today();
            } else {
                c.KYC_Status__c = REJECTED;
            }
            return c;
        }
    }

    /** Verified within KYC_Reuse_Months__c: reused, no call (BR-10). */
    private static Boolean reusable(Contact borrower, Date reuseFrom) {
        return borrower.KYC_Status__c == VERIFIED && borrower.KYC_Verified_Date__c != null && borrower.KYC_Verified_Date__c >= reuseFrom;
    }

    private static Integration_Setting__mdt setting() {
        return [
            SELECT Named_Credential__c, Path__c, Timeout_Ms__c, Max_Retries__c, Mock_Response__c
            FROM Integration_Setting__mdt
            WHERE DeveloperName = :INTEGRATION
            WITH SYSTEM_MODE
            LIMIT 1
        ];
    }

    private static List<Loan_Application__c> load(Set<Id> ids) {
        return [
            SELECT Id, Borrower__c, Borrower__r.PAN__c, Borrower__r.Name, Borrower__r.Birthdate, Borrower__r.KYC_Status__c,
                Borrower__r.KYC_Verified_Date__c
            FROM Loan_Application__c
            WHERE Id IN :ids
            WITH SYSTEM_MODE
        ];
    }

    /** The mock (LAMS-006) answers by the 9th PAN character: 7 → Rejected, 6 → SOAP fault, others → Verified. */
    private static Outcome call(Contact borrower, Integration_Setting__mdt setting, String correlationId) {
        Outcome o = new Outcome();
        o.request = 'pan=' + borrower.PAN__c + ' fullName=' + borrower.Name + ' dateOfBirth=' + borrower.Birthdate + ' correlationId=' + correlationId;
        String reference;
        String reason;
        try {
            if (FeatureToggle.isMockMode(INTEGRATION)) {
                Dom.XmlNode res = findResponse(setting.Mock_Response__c);
                o.status = res.getChildElement('status', KYC_NS)?.getText();
                reference = res.getChildElement('referenceId', KYC_NS)?.getText();
                reason = res.getChildElement('reason', KYC_NS)?.getText();
            } else {
                KycSoapClient.KycPort port = new KycSoapClient.KycPort();
                port.endpoint_x = 'callout:' + setting.Named_Credential__c + setting.Path__c;
                if (setting.Timeout_Ms__c != null) {
                    port.timeout_x = setting.Timeout_Ms__c.intValue();
                }
                KycSoapClient.verifyKycResponse_element res = port.verifyKyc(borrower.PAN__c, borrower.Name, borrower.Birthdate, correlationId);
                o.status = res?.status;
                reference = res?.referenceId;
                reason = res?.reason;
            }
            o.httpStatus = 200;
            o.response = 'status=' + o.status + ' ref=' + reference + (reason == null ? '' : ' reason=' + reason);
        } catch (Exception e) {
            // SOAP fault (CalloutException), timeout, no principal access, unreadable mock. Never escapes the job.
            o.status = null;
            o.response = e.getTypeName() + ': ' + e.getMessage();
        }
        return o;
    }

    /** The verifyKycResponse element inside a SOAP envelope. */
    private static Dom.XmlNode findResponse(String envelope) {
        Dom.Document doc = new Dom.Document();
        doc.load(envelope);
        Dom.XmlNode body = doc.getRootElement().getChildElement('Body', 'http://schemas.xmlsoap.org/soap/envelope/');
        return body.getChildElement('verifyKycResponse', KYC_NS);
    }

    private static void save(List<Contact> contacts) {
        if (contacts.isEmpty()) {
            return;
        }
        List<Database.SaveResult> results = Database.update(contacts, false, AccessLevel.SYSTEM_MODE);
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'KYC result not saved on ' + contacts[i].Id + ': ' + results[i].getErrors());
            }
        }
    }
}
