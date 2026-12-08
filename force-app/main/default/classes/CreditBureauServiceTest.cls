/**
 * LAMS-041: CreditBureauService with CreditBureauHttpMock. Data is inserted before Test.startTest(), so the callout
 * that follows doesn't hit "uncommitted work pending". PANs follow LAMS-006: 9th character 9 → 503, 8 → 685.
 */
@IsTest
private class CreditBureauServiceTest {
    private static final String PAN_OK = 'ABCDE1234F';
    private static final String PAN_DOWN = 'ABCDE1239F';
    private static final String OK_BODY = '{"score":790,"reportId":"CB-1001"}';

    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        TestDataFactory.createProduct('PL');
        TestDataFactory.createBorrower(PAN_OK);
        TestDataFactory.createBorrower(PAN_DOWN);
    }

    // ---------------------------------------------------------------- helpers

    private static void bureauMockMode(Boolean enabled) {
        LAMS_Settings__c s = LAMS_Settings__c.getOrgDefaults();
        s.Bureau_Mock_Mode__c = enabled;
        update s;
        FeatureToggle.reset();
    }

    private static List<Loan_Application__c> apps(String pan, Integer howMany) {
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Contact b = [SELECT Id FROM Contact WHERE PAN__c = :pan];
        List<Loan_Application__c> rows = new List<Loan_Application__c>();
        Loan_Application__c template = TestDataFactory.newApplication(pl, b, 300000, 24, 'Draft');
        for (Integer i = 0; i < howMany; i++) {
            rows.add(template.clone(false, true));
        }
        insert rows;
        return rows;
    }

    private static Loan_Application__c app(String pan) {
        return apps(pan, 1)[0];
    }

    private static Set<Id> idsOf(List<SObject> rows) {
        return new Map<Id, SObject>(rows).keySet();
    }

    private static void runJob(Id appId) {
        new CreditBureauService(new Set<Id>{ appId }).execute(null);
    }

    private static Loan_Application__c reload(Id appId) {
        return [SELECT Credit_Score__c, Credit_Score_Source__c, OwnerId FROM Loan_Application__c WHERE Id = :appId];
    }

    private static Integration_Log__c onlyLog() {
        return [
            SELECT Id, Integration__c, Direction__c, Related_Record_Id__c, Correlation_Id__c, Status__c, HTTP_Status__c,
                Request__c, Response__c, Duration_Ms__c, Retry_Count__c, Next_Retry_At__c
            FROM Integration_Log__c
        ];
    }

    /** A Failed log as the first attempt leaves it, already saved, with the given retry count. */
    private static Integration_Log__c failedLog(Id appId, Integer retryCount) {
        Integration_Log__c log = IntegrationLogger.start(CreditBureauService.INTEGRATION, IntegrationLogger.OUTBOUND, appId);
        IntegrationLogger.failure(log, 503, '{"pan":"ABCDE1239F"}', '{"error":"SERVICE_UNAVAILABLE"}');
        log.Retry_Count__c = retryCount;
        IntegrationLogger.flush();
        return onlyLog();
    }

    private static void assertAround(Datetime expected, Datetime actual) {
        Assert.isTrue(Math.abs(actual.getTime() - expected.getTime()) < 60000, 'Expected about ' + expected + ', got ' + actual);
    }

    private static void assertFailedWithoutScore(Id appId, Integer httpStatus) {
        Assert.isNull(reload(appId).Credit_Score__c, 'Score stays blank');
        Integration_Log__c log = onlyLog();
        Assert.areEqual('Failed', log.Status__c);
        Assert.areEqual(httpStatus, log.HTTP_Status__c == null ? null : log.HTTP_Status__c.intValue());
        assertAround(System.now().addHours(1), log.Next_Retry_At__c);
        Assert.isTrue(CreditBureauService.kycEnqueued, 'KYC follows a failure too');
    }

    private static List<Task> manualScoreTasks(Id appId) {
        return [SELECT OwnerId, Priority, ActivityDate, IsClosed FROM Task WHERE WhatId = :appId AND Subject = :System.Label.LAMS_Task_Manual_Score_Needed];
    }

    // ---------------------------------------------------------------- first attempt

    @IsTest
    static void success_savesScoreAndLogsMasked() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_OK);
        CreditBureauHttpMock mock = new CreditBureauHttpMock(200, OK_BODY);

        Test.startTest();
        Test.setMock(HttpCalloutMock.class, mock);
        runJob(a.Id);
        Test.stopTest();

        Loan_Application__c after = reload(a.Id);
        Assert.areEqual(790, after.Credit_Score__c);
        Assert.areEqual('Bureau', after.Credit_Score_Source__c);

        Assert.areEqual(1, mock.calls, 'Mock mode off: a real callout');
        Assert.areEqual('callout:Credit_Bureau/v1/credit-score', mock.lastRequest.getEndpoint(), 'Named Credential + Path__c, no URL in Apex');
        Assert.areEqual('POST', mock.lastRequest.getMethod());
        Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(mock.lastRequest.getBody());
        Assert.areEqual(PAN_OK, sent.get('pan'));
        Assert.areEqual('1990-04-12', sent.get('dateOfBirth'));
        Assert.areEqual('Test', sent.get('firstName'));

        Integration_Log__c log = onlyLog();
        Assert.areEqual('Credit_Bureau', log.Integration__c);
        Assert.areEqual('Outbound', log.Direction__c);
        Assert.areEqual('Success', log.Status__c);
        Assert.areEqual(200, log.HTTP_Status__c);
        Assert.areEqual(sent.get('correlationId'), log.Correlation_Id__c, 'The log correlation Id is sent with the request');
        Assert.isTrue(log.Duration_Ms__c >= 0);
        Assert.isTrue(log.Request__c.contains('XXXXXX234F'), 'PAN masked: ' + log.Request__c);
        Assert.isFalse(log.Request__c.contains(PAN_OK));
        Assert.isTrue(CreditBureauService.kycEnqueued, 'KYC follows a success');
    }

    @IsTest
    static void serviceUnavailable503_failedLogNoScore() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_DOWN);
        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new CreditBureauHttpMock(503, '{"error":"SERVICE_UNAVAILABLE"}'));
        runJob(a.Id);
        Test.stopTest();
        assertFailedWithoutScore(a.Id, 503);
    }

    @IsTest
    static void calloutException_failedLogNoScore() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_OK);
        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new CreditBureauHttpMock(true));
        runJob(a.Id);
        Test.stopTest();
        assertFailedWithoutScore(a.Id, null);
        Assert.isTrue(onlyLog().Response__c.contains('CalloutException'));
    }

    @IsTest
    static void malformedJson_failedLogNoScore() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_OK);
        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new CreditBureauHttpMock(200, '<html>not json</html>'));
        runJob(a.Id);
        Test.stopTest();
        assertFailedWithoutScore(a.Id, 200);
    }

    @IsTest
    static void parseScore_onlyIntegersFrom300To900() {
        Assert.areEqual(685, CreditBureauService.parseScore('{"score":685}'));
        Assert.areEqual(300, CreditBureauService.parseScore('{"score":300}'));
        Assert.areEqual(900, CreditBureauService.parseScore('{"score":900}'));
        Assert.isNull(CreditBureauService.parseScore('{"score":299}'));
        Assert.isNull(CreditBureauService.parseScore('{"score":901}'));
        Assert.isNull(CreditBureauService.parseScore('{"score":"790"}'));
        Assert.isNull(CreditBureauService.parseScore('{"score":790.5}'));
        Assert.isNull(CreditBureauService.parseScore('{"reportId":"CB-1"}'));
        Assert.isNull(CreditBureauService.parseScore('[1,2]'));
        Assert.isNull(CreditBureauService.parseScore(null));
    }

    @IsTest
    static void mockMode_noCallout_scoreFromMetadata() {
        // Mock mode is on (createSettings). No Test.setMock: a callout would fail the test.
        Loan_Application__c a = app(PAN_DOWN);
        Test.startTest();
        runJob(a.Id);
        Test.stopTest();

        Loan_Application__c after = reload(a.Id);
        Assert.areEqual(790, after.Credit_Score__c, 'Mock_Response__c of Integration_Setting__mdt.Credit_Bureau');
        Assert.areEqual('Bureau', after.Credit_Score_Source__c);
        Integration_Log__c log = onlyLog();
        Assert.areEqual('Success', log.Status__c, 'Still logged');
        Assert.isTrue(log.Response__c.contains('MOCK-CB-0001'));
        Assert.isTrue(CreditBureauService.kycEnqueued);
    }

    @IsTest
    static void alreadyScored_noSecondCall() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_OK);
        update new Loan_Application__c(Id = a.Id, Credit_Score__c = 720, Credit_Score_Source__c = 'Bureau');
        CreditBureauHttpMock mock = new CreditBureauHttpMock(200, OK_BODY);
        Test.startTest();
        Test.setMock(HttpCalloutMock.class, mock);
        runJob(a.Id);
        Test.stopTest();
        Assert.areEqual(0, mock.calls);
        Assert.areEqual(720, reload(a.Id).Credit_Score__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    // ---------------------------------------------------------------- bulk

    @IsTest
    static void enqueue200_fourJobs() {
        List<Id> ids = new List<Id>();
        for (Loan_Application__c a : apps(PAN_OK, 200)) {
            ids.add(a.Id);
        }
        ids.add(ids[0]); // a duplicate is not a second request
        Test.startTest();
        CreditBureauService.enqueue(ids);
        Assert.areEqual(4, Limits.getQueueableJobs(), '200 Ids in chunks of 50');
        Test.stopTest();
        Assert.areEqual(200, [SELECT COUNT() FROM Loan_Application__c WHERE Credit_Score__c = 790], 'All four jobs ran (mock mode)');
        Assert.areEqual(200, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Success']);
    }

    @IsTest
    static void job50_twoDmlStatements() {
        bureauMockMode(false);
        Set<Id> ids = idsOf(apps(PAN_OK, CreditBureauService.CHUNK_SIZE));
        CreditBureauHttpMock mock = new CreditBureauHttpMock(200, OK_BODY);
        Test.startTest();
        Test.setMock(HttpCalloutMock.class, mock);
        Integer before = Limits.getDmlStatements();
        new CreditBureauService(ids).execute(null);
        Integer used = Limits.getDmlStatements() - before;
        Test.stopTest();

        Assert.areEqual(50, mock.calls);
        Assert.areEqual(2, used, 'One update for the applications, one upsert for the logs');
        Assert.areEqual(50, [SELECT COUNT() FROM Loan_Application__c WHERE Credit_Score__c = 790]);
        Assert.areEqual(50, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Success']);
    }

    // ---------------------------------------------------------------- retry (IntegrationRetryable)

    @IsTest
    static void retry_success_sameRowAndScore() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_OK);
        Integration_Log__c log = failedLog(a.Id, 0);
        IntegrationRetryable service = (IntegrationRetryable) Type.forName('CreditBureauService').newInstance();

        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new CreditBureauHttpMock(200, '{"score":685,"reportId":"CB-1008"}'));
        service.retry(log);
        Test.stopTest();

        Assert.areEqual(685, reload(a.Id).Credit_Score__c);
        Integration_Log__c after = onlyLog();
        Assert.areEqual(log.Id, after.Id, 'Same row');
        Assert.areEqual('Success', after.Status__c);
        Assert.areEqual(1, after.Retry_Count__c);
        Assert.isNull(after.Next_Retry_At__c);
        Assert.isTrue(CreditBureauService.kycEnqueued, 'KYC runs again now that the score is there');
    }

    @IsTest
    static void retry_failure_backoffNoTaskYet() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_DOWN);
        Integration_Log__c log = failedLog(a.Id, 1);

        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new CreditBureauHttpMock(503, '{"error":"SERVICE_UNAVAILABLE"}'));
        new CreditBureauService().retry(log);
        Test.stopTest();

        Integration_Log__c after = onlyLog();
        Assert.areEqual('Retrying', after.Status__c);
        Assert.areEqual(2, after.Retry_Count__c);
        assertAround(System.now().addHours(4), after.Next_Retry_At__c);
        Assert.isNull(reload(a.Id).Credit_Score__c);
        Assert.areEqual(0, manualScoreTasks(a.Id).size(), 'Retries left: no task yet');
        Assert.isFalse(CreditBureauService.kycEnqueued, 'KYC already ran after the first failure');
    }

    @IsTest
    static void finalRetry_createsOneTaskForTheOwner() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_DOWN);
        Integration_Log__c log = failedLog(a.Id, 2); // Max_Retries__c = 3: this retry is the last

        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new CreditBureauHttpMock(503, '{"error":"SERVICE_UNAVAILABLE"}'));
        new CreditBureauService().retry(log);
        Test.stopTest();

        Assert.areEqual(3, onlyLog().Retry_Count__c);
        List<Task> tasks = manualScoreTasks(a.Id);
        Assert.areEqual(1, tasks.size());
        Assert.areEqual(reload(a.Id).OwnerId, tasks[0].OwnerId, 'For the application owner');
        Assert.areEqual('High', tasks[0].Priority);
        Assert.areEqual(Date.today(), tasks[0].ActivityDate);

        CreditBureauService.flagForManualOverride(new Set<Id>{ a.Id });
        Assert.areEqual(1, manualScoreTasks(a.Id).size(), 'No duplicate while the task is open');
    }

    @IsTest
    static void retry_alreadyScored_stopsWithoutCall() {
        bureauMockMode(false);
        Loan_Application__c a = app(PAN_DOWN);
        update new Loan_Application__c(Id = a.Id, Credit_Score__c = 710, Credit_Score_Source__c = 'Manual Override', Override_Reason__c = 'Bureau down, score from the borrower report');
        Integration_Log__c log = failedLog(a.Id, 1);
        CreditBureauHttpMock mock = new CreditBureauHttpMock(503, '{}');

        Test.startTest();
        Test.setMock(HttpCalloutMock.class, mock);
        new CreditBureauService().retry(log);
        Test.stopTest();

        Assert.areEqual(0, mock.calls);
        Assert.areEqual('Success', onlyLog().Status__c, 'Nothing left to retry');
        Assert.areEqual(710, reload(a.Id).Credit_Score__c, 'Manual score kept');
    }
}
