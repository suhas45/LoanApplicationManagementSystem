/**
 * LAMS-036: LoanEventPublisher. Loan_Event__e can't be queried, so the tests check the SaveResults and the
 * test-visible list of what was handed to EventBus.publish.
 */
@IsTest
private class LoanEventPublisherTest {
    private static void publishing(Boolean enabled) {
        LAMS_Settings__c s = TestDataFactory.createSettings();
        if (s.Event_Publishing_Enabled__c != enabled) {
            s.Event_Publishing_Enabled__c = enabled;
            update s;
        }
        FeatureToggle.reset();
    }

    /** A real record Id, so Record_Id__c holds something an Id-typed invocable input accepts. */
    private static Id someId() {
        return UserInfo.getUserId();
    }

    @IsTest
    static void bulk200_oneDmlStatement() {
        publishing(true);
        List<Loan_Event__e> events = new List<Loan_Event__e>();
        for (Integer i = 0; i < 200; i++) {
            events.add(LoanEventPublisher.build(LoanEventPublisher.PAYMENT_RECEIVED, someId(), 'LN-' + i, 8979, null));
        }
        Test.startTest();
        Integer before = Limits.getDmlStatements();
        List<Database.SaveResult> results = LoanEventPublisher.publish(events);
        Integer used = Limits.getDmlStatements() - before;
        Test.stopTest();

        Assert.areEqual(1, used, 'One EventBus.publish call for the whole list');
        Assert.areEqual(200, results.size());
        for (Database.SaveResult sr : results) {
            Assert.isTrue(sr.isSuccess(), String.valueOf(sr.getErrors()));
        }
        Assert.areEqual(200, LoanEventPublisher.published.size());
    }

    @IsTest
    static void toggleOff_publishesNothing() {
        publishing(false);
        Test.startTest();
        Integer before = Limits.getDmlStatements();
        List<Database.SaveResult> results = LoanEventPublisher.publish(
            new List<Loan_Event__e>{ LoanEventPublisher.build(LoanEventPublisher.LOAN_CLOSED, someId(), 'LN-1', null, null) }
        );
        Integer used = Limits.getDmlStatements() - before;
        Test.stopTest();
        Assert.isTrue(results.isEmpty(), 'Empty result when publishing is off');
        Assert.areEqual(0, used, 'No publish call');
        Assert.isTrue(LoanEventPublisher.published.isEmpty());
    }

    @IsTest
    static void noSettingsRow_readsAsOff() {
        // No LAMS_Settings__c row at all: FeatureToggle reads switches as OFF (BR-80).
        List<Database.SaveResult> results = LoanEventPublisher.publish(
            new List<Loan_Event__e>{ LoanEventPublisher.build(LoanEventPublisher.LOAN_OVERDUE, someId(), 'LN-1', 500, null) }
        );
        Assert.isTrue(results.isEmpty());
    }

    @IsTest
    static void emptyOrNullList_doesNothing() {
        publishing(true);
        Assert.isTrue(LoanEventPublisher.publish(new List<Loan_Event__e>()).isEmpty());
        Assert.isTrue(LoanEventPublisher.publish(null).isEmpty());
    }

    @IsTest
    static void build_serialisesPayloadToJson() {
        Map<String, Object> payload = new Map<String, Object>{ 'status' => 'Submitted', 'score' => 790, 'channel' => 'Branch' };
        Loan_Event__e e = LoanEventPublisher.build(LoanEventPublisher.APPLICATION_SUBMITTED, someId(), null, 300000, payload);

        Assert.areEqual(LoanEventPublisher.APPLICATION_SUBMITTED, e.Event_Type__c);
        Assert.areEqual(String.valueOf(someId()), e.Record_Id__c);
        Assert.isNull(e.Loan_Number__c, 'Blank for application events');
        Assert.areEqual(300000, e.Amount__c);
        Map<String, Object> back = (Map<String, Object>) JSON.deserializeUntyped(e.Payload__c);
        Assert.areEqual('Submitted', back.get('status'));
        Assert.areEqual(790, back.get('score'));
        Assert.areEqual('Branch', back.get('channel'));

        Assert.isNull(LoanEventPublisher.build(LoanEventPublisher.LOAN_CLOSED, someId(), 'LN-1', null, null).Payload__c, 'No map, no payload');
    }

    @IsTest
    static void unknownType_throws() {
        try {
            LoanEventPublisher.build('Loan Approved', someId(), null, null, null);
            Assert.fail('An unknown type must throw');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(e.getMessage().contains('Loan Approved'), e.getMessage());
        }
        // An event built by hand is checked too.
        publishing(true);
        try {
            LoanEventPublisher.publish(new List<Loan_Event__e>{ new Loan_Event__e(Event_Type__c = 'Whatever') });
            Assert.fail('An unknown type must throw');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(LoanEventPublisher.published.isEmpty(), 'Nothing published');
        }
    }

    @IsTest
    static void invocable_mapsEveryInput() {
        publishing(true);
        LoanEventPublisher.Request r = new LoanEventPublisher.Request();
        r.eventType = LoanEventPublisher.LOAN_DISBURSED;
        r.recordId = someId();
        r.loanNumber = 'LN-000001';
        r.amount = 280000;
        r.payloadJson = '{"utr":"UTR123"}';
        LoanEventPublisher.Request r2 = new LoanEventPublisher.Request();
        r2.eventType = LoanEventPublisher.APPLICATION_APPROVED;
        r2.recordId = someId();

        Test.startTest();
        LoanEventPublisher.publishFromFlow(new List<LoanEventPublisher.Request>{ r, r2 });
        Test.stopTest();

        Assert.areEqual(2, LoanEventPublisher.published.size(), 'Both interviews published together');
        Loan_Event__e e = LoanEventPublisher.published[0];
        Assert.areEqual(LoanEventPublisher.LOAN_DISBURSED, e.Event_Type__c);
        Assert.areEqual(String.valueOf(someId()), e.Record_Id__c);
        Assert.areEqual('LN-000001', e.Loan_Number__c);
        Assert.areEqual(280000, e.Amount__c);
        Assert.areEqual('{"utr":"UTR123"}', e.Payload__c);
        Assert.isNull(LoanEventPublisher.published[1].Loan_Number__c);
    }

    @IsTest
    static void invocable_unknownTypeThrows() {
        publishing(true);
        LoanEventPublisher.Request r = new LoanEventPublisher.Request();
        r.eventType = 'Nope';
        r.recordId = someId();
        try {
            LoanEventPublisher.publishFromFlow(new List<LoanEventPublisher.Request>{ r });
            Assert.fail('An unknown type must throw');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(LoanEventPublisher.published.isEmpty());
        }
    }

    @IsTest
    static void deliveryError_isReturnedNotThrown() {
        publishing(true);
        // Loan_Number__c is Text(20): a longer value fails that one event, and the others still go out.
        List<Loan_Event__e> events = new List<Loan_Event__e>{
            LoanEventPublisher.build(LoanEventPublisher.LOAN_CLOSED, someId(), 'LN-OK', null, null),
            LoanEventPublisher.build(LoanEventPublisher.LOAN_CLOSED, someId(), 'LN-' + 'X'.repeat(30), null, null)
        };
        List<Database.SaveResult> results = LoanEventPublisher.publish(events);
        Assert.areEqual(2, results.size());
        Assert.isTrue(results[0].isSuccess(), String.valueOf(results[0].getErrors()));
        Assert.isFalse(results[1].isSuccess(), 'The too-long loan number fails');
    }
}
