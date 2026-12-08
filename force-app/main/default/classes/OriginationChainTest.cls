/**
 * LAMS-042, AC-04: eligibility never runs before the credit score exists.
 *
 * Submit (flow) → CreditBureauService job (after commit) → KycService → EligibilityService. A running test can't chain
 * queueables, so the bureau job runs at Test.stopTest() and the KYC step is then run directly (KYC mock mode on, so no
 * callout after the test's DML).
 */
@IsTest
private class OriginationChainTest {
    private static final String PAN_OK = 'ABCDE1234F';
    private static final String PAN_BUREAU_DOWN = 'ABCDE1239F';

    /** The LAMS-006 bureau rule: 9th PAN character 9 → 503, otherwise score 790. */
    private class BureauByPan implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            String pan = (String) ((Map<String, Object>) JSON.deserializeUntyped(req.getBody())).get('pan');
            HttpResponse res = new HttpResponse();
            if (pan.substring(8, 9) == '9') {
                res.setStatusCode(503);
                res.setBody('{"error":"SERVICE_UNAVAILABLE"}');
            } else {
                res.setStatusCode(200);
                res.setBody('{"score":790,"reportId":"CB-1001"}');
            }
            return res;
        }
    }

    @TestSetup
    static void setup() {
        LAMS_Settings__c s = TestDataFactory.createSettings();
        s.Bureau_Mock_Mode__c = false; // real (mocked) callout, so one application can fail
        update s;
        TestDataFactory.createProduct('PL');
        TestDataFactory.createBorrower(PAN_OK);
        TestDataFactory.createBorrower(PAN_BUREAU_DOWN);
    }

    private static Loan_Application__c draft(String pan) {
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Contact b = [SELECT Id FROM Contact WHERE PAN__c = :pan];
        Loan_Application__c a = TestDataFactory.newApplication(pl, b, 300000, 24, 'Draft');
        a.Channel__c = 'Branch';
        return a;
    }

    private static Map<Id, Loan_Application__c> reload(Set<Id> ids) {
        return new Map<Id, Loan_Application__c>([
            SELECT Id, Credit_Score__c, Eligibility_Result__c, Eligibility_Run_Date__c FROM Loan_Application__c WHERE Id IN :ids
        ]);
    }

    @IsTest
    static void ac04_eligibilityOnlyAfterTheScore() {
        Loan_Application__c ok = draft(PAN_OK);
        Loan_Application__c down = draft(PAN_BUREAU_DOWN);
        insert new List<Loan_Application__c>{ ok, down };
        Set<Id> ids = new Set<Id>{ ok.Id, down.Id };

        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new BureauByPan());
        update new List<Loan_Application__c>{
            new Loan_Application__c(Id = ok.Id, Status__c = 'Submitted'),
            new Loan_Application__c(Id = down.Id, Status__c = 'Submitted')
        };
        // The bureau answer hasn't arrived yet: no score, no eligibility.
        for (Loan_Application__c a : reload(ids).values()) {
            Assert.isNull(a.Credit_Score__c, 'The job runs after commit');
            Assert.isNull(a.Eligibility_Run_Date__c, 'No eligibility before the score (AC-04)');
        }
        Test.stopTest(); // the bureau job runs here

        Map<Id, Loan_Application__c> afterBureau = reload(ids);
        Assert.areEqual(790, afterBureau.get(ok.Id).Credit_Score__c);
        Assert.isNull(afterBureau.get(down.Id).Credit_Score__c, '503: no score');
        Assert.isNull(afterBureau.get(ok.Id).Eligibility_Run_Date__c, 'Still none until KYC has run');
        Assert.isTrue(CreditBureauService.kycEnqueued, 'The bureau job hands over to KYC');

        new KycService(ids).execute(null); // the next link of the chain

        Map<Id, Loan_Application__c> afterKyc = reload(ids);
        Assert.isNotNull(afterKyc.get(ok.Id).Eligibility_Run_Date__c, 'Score + KYC → eligibility runs');
        Assert.areEqual('Pass', afterKyc.get(ok.Id).Eligibility_Result__c);
        Assert.isNull(afterKyc.get(down.Id).Eligibility_Run_Date__c, 'Bureau failed → still no eligibility');
        Assert.isNull(afterKyc.get(down.Id).Eligibility_Result__c);
    }
}
