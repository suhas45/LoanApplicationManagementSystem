/**
 * LAMS-039: IntegrationLogger and the IntegrationRetryable contract, with a fake retryable service created by name
 * the way IntegrationRetryBatch (LAMS-072) will create real ones.
 */
@IsTest
private class IntegrationLoggerTest {
    /** A fake outbound service. Public with a no-argument constructor, as the contract requires. */
    public class FakeService implements IntegrationRetryable {
        public void retry(Integration_Log__c failedLog) {
            // A real service rebuilds the request from Related_Record_Id__c and calls out first.
            IntegrationLogger.retried(failedLog, true, 200, '{"retry":true}', '{"ok":true}');
            IntegrationLogger.flush();
        }
    }

    private static Integration_Log__c savedFailure() {
        Integration_Log__c log = IntegrationLogger.start('Credit_Bureau', IntegrationLogger.OUTBOUND, UserInfo.getUserId());
        IntegrationLogger.failure(log, 503, '{"pan":"ABCDE1234F"}', 'Service Unavailable');
        IntegrationLogger.flush();
        return reload(log.Id);
    }

    private static Integration_Log__c reload(Id logId) {
        return [
            SELECT Id, Integration__c, Direction__c, Related_Record_Id__c, Correlation_Id__c, Status__c, HTTP_Status__c,
                Request__c, Response__c, Duration_Ms__c, Retry_Count__c, Next_Retry_At__c
            FROM Integration_Log__c
            WHERE Id = :logId
        ];
    }

    private static void assertAround(Datetime expected, Datetime actual) {
        Long diff = Math.abs(actual.getTime() - expected.getTime());
        Assert.isTrue(diff < 60000, 'Expected about ' + expected + ', got ' + actual);
    }

    // ---------------------------------------------------------------- buffering

    @IsTest
    static void bulk200_oneDmlStatement_uniqueCorrelationIds() {
        Test.startTest();
        for (Integer i = 0; i < 200; i++) {
            Integration_Log__c log = IntegrationLogger.start('KYC', IntegrationLogger.OUTBOUND, UserInfo.getUserId());
            if (Math.mod(i, 2) == 0) {
                IntegrationLogger.success(log, 200, '<req/>', '<res/>');
            } else {
                IntegrationLogger.failure(log, 500, '<req/>', '<fault/>');
            }
        }
        Integer before = Limits.getDmlStatements();
        IntegrationLogger.flush();
        Integer used = Limits.getDmlStatements() - before;
        before = Limits.getDmlStatements();
        IntegrationLogger.flush(); // empty buffer
        Integer usedEmpty = Limits.getDmlStatements() - before;
        Test.stopTest();

        Assert.areEqual(1, used, 'One upsert for 200 rows');
        Assert.areEqual(0, usedEmpty, 'Nothing to write, no DML');
        Set<String> ids = new Set<String>();
        for (Integration_Log__c l : [SELECT Correlation_Id__c, Duration_Ms__c FROM Integration_Log__c]) {
            ids.add(l.Correlation_Id__c);
            Assert.isTrue(l.Duration_Ms__c >= 0);
        }
        Assert.areEqual(200, ids.size(), 'Correlation Ids are unique');
        Assert.areEqual(100, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Success']);
        Assert.areEqual(100, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Failed']);
    }

    @IsTest
    static void start_fillsTheRow() {
        Integration_Log__c log = IntegrationLogger.start('Payment_Callback', IntegrationLogger.INBOUND, UserInfo.getUserId());
        Assert.areEqual('Payment_Callback', log.Integration__c);
        Assert.areEqual('Inbound', log.Direction__c);
        Assert.areEqual(String.valueOf(UserInfo.getUserId()), log.Related_Record_Id__c);
        Assert.areEqual(36, log.Correlation_Id__c.length(), 'A UUID, ready to send with the request');
        Assert.areEqual(0, log.Retry_Count__c);
        Assert.areEqual(1, IntegrationLogger.buffer.size(), 'Buffered, not inserted');
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void flush_badRowDoesNotFailTheOthers() {
        Integration_Log__c good = IntegrationLogger.start('SMS', IntegrationLogger.OUTBOUND, null);
        IntegrationLogger.success(good, 200, 'hi', 'ok');
        Integration_Log__c bad = IntegrationLogger.start('SMS', IntegrationLogger.OUTBOUND, null);
        bad.Correlation_Id__c = null; // required field
        IntegrationLogger.flush();
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c], 'The good row is saved, no exception');
        Assert.isTrue(IntegrationLogger.buffer.isEmpty());
    }

    @IsTest
    static void flush_asLoanOfficer_savesRows() {
        // Found 2026-12-10: jobs run as the submitter (here a Loan Officer, who has no access to Integration_Log__c).
        User officer = TestDataFactory.createUser('LAMS Internal Platform User', 'LAMS_Loan_Officer_Group');
        System.runAs(officer) {
            Integration_Log__c log = IntegrationLogger.start('Credit_Bureau', IntegrationLogger.OUTBOUND, null);
            IntegrationLogger.success(log, 200, '{}', '{}');
            IntegrationLogger.flush();
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c], 'The log is saved whoever triggered the call');
    }

    // ---------------------------------------------------------------- masking (NFR-06)

    @IsTest
    static void mask_keepsOnlyTheLastFour() {
        Assert.areEqual('PAN XXXXXX234F acct XXXXXXXX9012', IntegrationLogger.mask('PAN ABCDE1234F acct 123456789012'));
        Assert.areEqual('{"pan":"XXXXXX234F"}', IntegrationLogger.mask('{"pan":"ABCDE1234F"}'));
        Assert.areEqual('Ref 12345678 on 2026-12-08', IntegrationLogger.mask('Ref 12345678 on 2026-12-08'), '8 digits and dates are not account numbers');
        Assert.areEqual('Nothing sensitive here', IntegrationLogger.mask('Nothing sensitive here'));
        Assert.isNull(IntegrationLogger.mask(null));
    }

    @IsTest
    static void storedRequestAndResponse_areMasked() {
        Integration_Log__c log = IntegrationLogger.start('Payout', IntegrationLogger.OUTBOUND, null);
        IntegrationLogger.success(log, 200, '{"account":"001234567890","pan":"ABCDE1234F"}', '{"utr":"UTR123"}');
        IntegrationLogger.flush();
        Integration_Log__c saved = reload(log.Id);
        Assert.areEqual('{"account":"XXXXXXXX7890","pan":"XXXXXX234F"}', saved.Request__c);
        Assert.isFalse(saved.Request__c.contains('ABCDE1234F'));
    }

    @IsTest
    static void longResponse_isTruncatedNotRejected() {
        Integer max = Schema.SObjectType.Integration_Log__c.fields.Response__c.getLength();
        Integration_Log__c log = IntegrationLogger.start('Core_Banking', IntegrationLogger.OUTBOUND, null);
        IntegrationLogger.success(log, 200, 'req', 'a'.repeat(max + 10));
        IntegrationLogger.flush();
        Assert.areEqual(max, reload(log.Id).Response__c.length());
    }

    // ---------------------------------------------------------------- failure and retries

    @IsTest
    static void failure_retriesInOneHour() {
        Datetime before = System.now();
        Integration_Log__c saved = savedFailure();
        Assert.areEqual('Failed', saved.Status__c);
        Assert.areEqual(503, saved.HTTP_Status__c);
        Assert.areEqual(0, saved.Retry_Count__c);
        assertAround(before.addHours(1), saved.Next_Retry_At__c);
    }

    @IsTest
    static void retried_updatesTheSameRow_withBackoff() {
        Integration_Log__c log = savedFailure();
        Datetime now = System.now();

        IntegrationLogger.retried(log, false, 503, 'req', 'still down');
        IntegrationLogger.flush();
        Integration_Log__c first = reload(log.Id);
        Assert.areEqual('Retrying', first.Status__c);
        Assert.areEqual(1, first.Retry_Count__c);
        assertAround(now.addHours(2), first.Next_Retry_At__c);

        IntegrationLogger.retried(first, false, 503, 'req', 'still down');
        IntegrationLogger.flush();
        Integration_Log__c second = reload(log.Id);
        Assert.areEqual(2, second.Retry_Count__c);
        assertAround(now.addHours(4), second.Next_Retry_At__c);

        IntegrationLogger.retried(second, true, 200, 'req', 'ok');
        IntegrationLogger.flush();
        Integration_Log__c done = reload(log.Id);
        Assert.areEqual('Success', done.Status__c);
        Assert.areEqual(3, done.Retry_Count__c);
        Assert.isNull(done.Next_Retry_At__c);

        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c], 'Never a new row for a retry');
    }

    @IsTest
    static void retried_twiceBeforeFlush_isBufferedOnce() {
        Integration_Log__c log = savedFailure();
        IntegrationLogger.retried(log, false, 503, 'req', 'down');
        IntegrationLogger.retried(new Integration_Log__c(Id = log.Id, Retry_Count__c = 1, Correlation_Id__c = log.Correlation_Id__c), true, 200, 'req', 'ok');
        Assert.areEqual(1, IntegrationLogger.buffer.size());
        IntegrationLogger.flush();
        Assert.areEqual('Success', reload(log.Id).Status__c);
    }

    @IsTest
    static void retryable_createdByName_updatesTheSameRow() {
        Integration_Log__c log = savedFailure();
        IntegrationRetryable service = (IntegrationRetryable) Type.forName('IntegrationLoggerTest.FakeService').newInstance();
        Test.startTest();
        service.retry(log);
        Test.stopTest();
        Integration_Log__c after = reload(log.Id);
        Assert.areEqual('Success', after.Status__c);
        Assert.areEqual(1, after.Retry_Count__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c], 'Same row, no new one');
    }
}
