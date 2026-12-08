/**
 * LAMS-042: KycService with KycWebServiceMock (SOAP stubs are only intercepted by a WebServiceMock). Data is inserted
 * before Test.startTest(), so the callouts after it don't hit "uncommitted work pending".
 * PANs follow LAMS-006: 9th character 7 → Rejected, 6 → SOAP fault.
 */
@IsTest
private class KycServiceTest {
    private static final String PAN_OK = 'ABCDE1234F';
    private static final String PAN_REJECT = 'ABCDE1237F';

    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        TestDataFactory.createProduct('PL');
        for (String pan : new List<String>{ PAN_OK, PAN_REJECT }) {
            Contact c = TestDataFactory.createBorrower(pan);
            update new Contact(Id = c.Id, KYC_Status__c = 'Pending', KYC_Verified_Date__c = null);
        }
    }

    // ---------------------------------------------------------------- helpers

    private static void kycMockMode(Boolean enabled) {
        LAMS_Settings__c s = LAMS_Settings__c.getOrgDefaults();
        s.KYC_Mock_Mode__c = enabled;
        update s;
        FeatureToggle.reset();
    }

    private static Contact borrower(String pan) {
        return [SELECT Id, KYC_Status__c, KYC_Verified_Date__c FROM Contact WHERE PAN__c = :pan];
    }

    /** Saved applications for the borrower, already scored 790 so eligibility runs. */
    private static List<Loan_Application__c> apps(String pan, Integer howMany) {
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Loan_Application__c template = TestDataFactory.newApplication(pl, borrower(pan), 300000, 24, 'Draft');
        template.Credit_Score__c = 790;
        List<Loan_Application__c> rows = new List<Loan_Application__c>();
        for (Integer i = 0; i < howMany; i++) {
            rows.add(template.clone(false, true));
        }
        insert rows;
        return rows;
    }

    private static Set<Id> idsOf(List<SObject> rows) {
        return new Map<Id, SObject>(rows).keySet();
    }

    private static void runJob(Set<Id> ids, KycWebServiceMock mock) {
        Test.startTest();
        if (mock != null) {
            Test.setMock(WebServiceMock.class, mock);
        }
        new KycService(ids).execute(null);
        Test.stopTest();
    }

    private static Loan_Application__c reload(Id appId) {
        return [SELECT Eligibility_Result__c, Eligibility_Notes__c, Eligibility_Run_Date__c FROM Loan_Application__c WHERE Id = :appId];
    }

    private static Integration_Log__c onlyLog() {
        return [
            SELECT Id, Integration__c, Related_Record_Id__c, Correlation_Id__c, Status__c, HTTP_Status__c, Request__c, Response__c,
                Retry_Count__c, Next_Retry_At__c
            FROM Integration_Log__c
        ];
    }

    /** A Failed KYC log as the first attempt leaves it, already saved. */
    private static Integration_Log__c failedLog(Id appId) {
        Integration_Log__c log = IntegrationLogger.start(KycService.INTEGRATION, IntegrationLogger.OUTBOUND, appId);
        IntegrationLogger.failure(log, null, 'pan=ABCDE1236F', 'System.CalloutException: fault');
        IntegrationLogger.flush();
        return onlyLog();
    }

    // ---------------------------------------------------------------- first attempt

    @IsTest
    static void verified_savesKycRunsEligibilityAndLogsMasked() {
        kycMockMode(false);
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        runJob(new Set<Id>{ a.Id }, new KycWebServiceMock('Verified'));

        Contact c = borrower(PAN_OK);
        Assert.areEqual('Verified', c.KYC_Status__c);
        Assert.areEqual(Date.today(), c.KYC_Verified_Date__c);

        Assert.areEqual(1, KycWebServiceMock.calls);
        Assert.areEqual(PAN_OK, KycWebServiceMock.lastRequest.pan);
        Assert.areEqual(Date.newInstance(1990, 4, 12), KycWebServiceMock.lastRequest.dateOfBirth);

        Integration_Log__c log = onlyLog();
        Assert.areEqual('KYC', log.Integration__c);
        Assert.areEqual('Success', log.Status__c);
        Assert.areEqual(String.valueOf(a.Id), log.Related_Record_Id__c);
        Assert.areEqual(KycWebServiceMock.lastRequest.correlationId, log.Correlation_Id__c, 'Correlation Id sent with the request');
        Assert.isTrue(log.Request__c.contains('pan=XXXXXX234F'), log.Request__c);
        Assert.isFalse(log.Request__c.contains(PAN_OK));
        Assert.isTrue(log.Response__c.startsWith('status=Verified'), log.Response__c);

        Loan_Application__c after = reload(a.Id);
        Assert.areEqual('Pass', after.Eligibility_Result__c);
        Assert.isNotNull(after.Eligibility_Run_Date__c);
    }

    @IsTest
    static void rejected_kycRejectedAndEligibilityFails() {
        kycMockMode(false);
        Loan_Application__c a = apps(PAN_REJECT, 1)[0];
        runJob(new Set<Id>{ a.Id }, new KycWebServiceMock('Rejected'));

        Assert.areEqual('Rejected', borrower(PAN_REJECT).KYC_Status__c);
        Assert.areEqual('Success', onlyLog().Status__c, 'The call worked; the answer was no');
        Loan_Application__c after = reload(a.Id);
        Assert.areEqual('Fail', after.Eligibility_Result__c, 'BR-13');
        Assert.isTrue(after.Eligibility_Notes__c.contains(System.Label.LAMS_Elig_KYC_Rejected));
    }

    @IsTest
    static void verifiedThreeMonthsAgo_reusedNoCallout() {
        kycMockMode(false);
        update new Contact(Id = borrower(PAN_OK).Id, KYC_Status__c = 'Verified', KYC_Verified_Date__c = Date.today().addMonths(-3));
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        runJob(new Set<Id>{ a.Id }, new KycWebServiceMock('Verified'));
        Assert.areEqual(0, KycWebServiceMock.calls, 'Within KYC_Reuse_Months__c (12): reused');
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
        Assert.areEqual('Pass', reload(a.Id).Eligibility_Result__c, 'Eligibility still runs');
    }

    @IsTest
    static void verifiedThirteenMonthsAgo_calledAgain() {
        kycMockMode(false);
        update new Contact(Id = borrower(PAN_OK).Id, KYC_Status__c = 'Verified', KYC_Verified_Date__c = Date.today().addMonths(-13));
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        runJob(new Set<Id>{ a.Id }, new KycWebServiceMock('Verified'));
        Assert.areEqual(1, KycWebServiceMock.calls);
        Assert.areEqual(Date.today(), borrower(PAN_OK).KYC_Verified_Date__c, 'Date renewed');
    }

    @IsTest
    static void twoApplicationsOneBorrower_oneCallout() {
        kycMockMode(false);
        List<Loan_Application__c> two = apps(PAN_OK, 2);
        runJob(idsOf(two), new KycWebServiceMock('Verified'));
        Assert.areEqual(1, KycWebServiceMock.calls);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c]);
        Assert.areEqual(2, [SELECT COUNT() FROM Loan_Application__c WHERE Eligibility_Result__c = 'Pass'], 'Both evaluated');
    }

    @IsTest
    static void soapFault_staysPendingFailedLogEligibilityStillRuns() {
        kycMockMode(false);
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        runJob(new Set<Id>{ a.Id }, new KycWebServiceMock(true));

        Assert.areEqual('Pending', borrower(PAN_OK).KYC_Status__c);
        Integration_Log__c log = onlyLog();
        Assert.areEqual('Failed', log.Status__c);
        Assert.isNotNull(log.Next_Retry_At__c);
        Assert.isTrue(log.Response__c.contains('CalloutException'), log.Response__c);
        Assert.isNotNull(reload(a.Id).Eligibility_Run_Date__c, 'Eligibility runs anyway; Pending only blocks auto-approve (BR-27)');
    }

    @IsTest
    static void pendingAnswer_isAFailureToRetry() {
        kycMockMode(false);
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        runJob(new Set<Id>{ a.Id }, new KycWebServiceMock('Pending'));
        Assert.areEqual('Pending', borrower(PAN_OK).KYC_Status__c);
        Assert.areEqual('Failed', onlyLog().Status__c);
    }

    @IsTest
    static void mockMode_noCallout_statusFromMetadata() {
        // KYC mock mode is on (createSettings). No Test.setMock: a callout would fail the test.
        Loan_Application__c a = apps(PAN_REJECT, 1)[0];
        runJob(new Set<Id>{ a.Id }, null);
        Assert.areEqual('Verified', borrower(PAN_REJECT).KYC_Status__c, 'From Mock_Response__c, whatever the PAN');
        Integration_Log__c log = onlyLog();
        Assert.areEqual('Success', log.Status__c);
        Assert.isTrue(log.Response__c.contains('MOCK-KYC-0001'), log.Response__c);
    }

    // ---------------------------------------------------------------- bulk

    @IsTest
    static void job50_50Borrowers_withinLimits() {
        kycMockMode(false);
        Id rt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Individual_Borrower').getRecordTypeId();
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 50; i++) {
            accounts.add(new Account(Name = 'Bulk ' + i, RecordTypeId = rt));
        }
        insert accounts;
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 50; i++) {
            contacts.add(new Contact(AccountId = accounts[i].Id, LastName = 'Bulk ' + i, PAN__c = 'BULKP' + (1000 + i) + 'Z',
                Birthdate = Date.newInstance(1990, 1, 1), Monthly_Income__c = 80000, KYC_Status__c = 'Pending'));
        }
        insert contacts;
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Loan_Application__c template = TestDataFactory.newApplication(pl, contacts[0], 300000, 24, 'Draft');
        template.Credit_Score__c = 790;
        List<Loan_Application__c> rows = new List<Loan_Application__c>();
        for (Contact c : contacts) {
            Loan_Application__c a = template.clone(false, true);
            a.Borrower__c = c.Id;
            rows.add(a);
        }
        insert rows;

        Test.startTest();
        Test.setMock(WebServiceMock.class, new KycWebServiceMock('Verified'));
        Integer dml = Limits.getDmlStatements();
        new KycService(idsOf(rows)).execute(null);
        dml = Limits.getDmlStatements() - dml;
        Integer callouts = Limits.getCallouts();
        Test.stopTest();

        Assert.areEqual(50, KycWebServiceMock.calls);
        Assert.areEqual(50, callouts);
        Assert.areEqual(3, dml, 'Contacts, logs, eligibility: one statement each');
        Assert.areEqual(50, [SELECT COUNT() FROM Contact WHERE KYC_Status__c = 'Verified' AND PAN__c LIKE 'BULKP%']);
        Assert.areEqual(50, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Success']);
    }

    // ---------------------------------------------------------------- retry (IntegrationRetryable)

    @IsTest
    static void retry_success_sameRow() {
        kycMockMode(false);
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        Integration_Log__c log = failedLog(a.Id);
        IntegrationRetryable service = (IntegrationRetryable) Type.forName('KycService').newInstance();

        Test.startTest();
        Test.setMock(WebServiceMock.class, new KycWebServiceMock('Verified'));
        service.retry(log);
        Test.stopTest();

        Integration_Log__c after = onlyLog();
        Assert.areEqual(log.Id, after.Id, 'Same row');
        Assert.areEqual('Success', after.Status__c);
        Assert.areEqual(1, after.Retry_Count__c);
        Assert.areEqual('Verified', borrower(PAN_OK).KYC_Status__c);
        Assert.areEqual('Pass', reload(a.Id).Eligibility_Result__c, 'Eligibility re-run');
    }

    @IsTest
    static void retry_failure_retrying() {
        kycMockMode(false);
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        Integration_Log__c log = failedLog(a.Id);

        Test.startTest();
        Test.setMock(WebServiceMock.class, new KycWebServiceMock(true));
        new KycService().retry(log);
        Test.stopTest();

        Integration_Log__c after = onlyLog();
        Assert.areEqual('Retrying', after.Status__c);
        Assert.areEqual(1, after.Retry_Count__c);
        Assert.isTrue(after.Next_Retry_At__c > System.now().addMinutes(110), 'About 2 hours later');
        Assert.areEqual('Pending', borrower(PAN_OK).KYC_Status__c);
    }

    @IsTest
    static void retry_alreadyVerified_noCall() {
        kycMockMode(false);
        update new Contact(Id = borrower(PAN_OK).Id, KYC_Status__c = 'Verified', KYC_Verified_Date__c = Date.today());
        Loan_Application__c a = apps(PAN_OK, 1)[0];
        Integration_Log__c log = failedLog(a.Id);

        Test.startTest();
        Test.setMock(WebServiceMock.class, new KycWebServiceMock(true));
        new KycService().retry(log);
        Test.stopTest();

        Assert.areEqual(0, KycWebServiceMock.calls);
        Assert.areEqual('Success', onlyLog().Status__c);
    }
}
