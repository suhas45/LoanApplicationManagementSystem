/**
 * LAMS-033: a failing and a passing save for each of the 11 Loan_Application__c validation rules (LAMS-031), plus a
 * 200-record bulk test (NFR-01, NFR-10). Each failure asserts the exact custom-label text, so a rule that is
 * deactivated, loosened or reworded fails here.
 * Records are inserted directly in the status a rule needs (for example Document Review) instead of walking through
 * Submitted, so later submit automation (LAMS-038) and its callouts never run in these tests.
 */
@IsTest
private class LoanApplicationValidationTest {
    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        TestDataFactory.createProduct('PL');
        TestDataFactory.createBorrower('ABCDE1234F');
    }

    private static Loan_Application__c newApp(Decimal amount, Integer tenure, String status) {
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Contact b = [SELECT Id FROM Contact WHERE PAN__c = 'ABCDE1234F'];
        return TestDataFactory.newApplication(pl, b, amount, tenure, status);
    }

    private static Loan_Application__c insertApp(String status) {
        Loan_Application__c a = newApp(300000, 24, status);
        insert a;
        return a;
    }

    private static void assertBlocked(Database.SaveResult sr, String label) {
        Assert.isFalse(sr.isSuccess(), 'The rule should block the save');
        Assert.areEqual(1, sr.getErrors().size(), 'Only this rule should fire: ' + sr.getErrors());
        Assert.areEqual(label, sr.getErrors()[0].getMessage());
    }

    private static void assertSaved(Database.SaveResult sr) {
        Assert.isTrue(sr.isSuccess(), 'The save should pass: ' + sr.getErrors());
    }

    // ---------------------------------------------------------------- 1. LA_Amount_Within_Product_Limits

    @IsTest
    static void amountWithinProductLimits_fails() {
        assertBlocked(Database.insert(newApp(40000, 24, 'Draft'), false), System.Label.LAMS_VR_Amount_Out_Of_Range);
        assertBlocked(Database.insert(newApp(1100000, 24, 'Draft'), false), System.Label.LAMS_VR_Amount_Out_Of_Range);
    }

    @IsTest
    static void amountWithinProductLimits_passes() {
        assertSaved(Database.insert(newApp(300000, 24, 'Draft'), false));
    }

    // ---------------------------------------------------------------- 2. LA_Tenure_Within_Product_Limits

    @IsTest
    static void tenureWithinProductLimits_fails() {
        assertBlocked(Database.insert(newApp(300000, 6, 'Draft'), false), System.Label.LAMS_VR_Tenure_Out_Of_Range);
        assertBlocked(Database.insert(newApp(300000, 72, 'Draft'), false), System.Label.LAMS_VR_Tenure_Out_Of_Range);
    }

    @IsTest
    static void tenureWithinProductLimits_passes() {
        assertSaved(Database.insert(newApp(300000, 24, 'Draft'), false));
    }

    // ---------------------------------------------------------------- 3. LA_Terms_Locked_After_Draft

    @IsTest
    static void termsLockedAfterDraft_fails() {
        Loan_Application__c a = insertApp('Document Review');
        a.Amount__c = 350000;
        assertBlocked(Database.update(a, false), System.Label.LAMS_VR_Terms_Locked);
    }

    @IsTest
    static void termsLockedAfterDraft_passes() {
        Loan_Application__c a = insertApp('Draft');
        a.Amount__c = 350000;
        assertSaved(Database.update(a, false));
    }

    // ---------------------------------------------------------------- 4. LA_Approved_Amount_Not_Above_Amount

    @IsTest
    static void approvedAmountNotAboveAmount_fails() {
        Loan_Application__c a = newApp(300000, 24, 'Draft');
        a.Approved_Amount__c = 350000;
        assertBlocked(Database.insert(a, false), System.Label.LAMS_VR_Approved_Amount_Too_High);
    }

    @IsTest
    static void approvedAmountNotAboveAmount_passes() {
        Loan_Application__c a = newApp(300000, 24, 'Draft');
        a.Approved_Amount__c = 250000;
        assertSaved(Database.insert(a, false));
    }

    // ---------------------------------------------------------------- 5. LA_Under_Review_Needs_Docs

    @IsTest
    static void underReviewNeedsDocs_fails() {
        Loan_Application__c a = insertApp('Document Review');
        a.Status__c = 'Under Review';
        assertBlocked(Database.update(a, false), System.Label.LAMS_VR_Docs_Incomplete);
    }

    @IsTest
    static void underReviewNeedsDocs_passes() {
        Loan_Application__c a = insertApp('Document Review');
        TestDataFactory.createDocument(a, true, 'Verified');
        Assert.isTrue([SELECT Docs_Complete__c FROM Loan_Application__c WHERE Id = :a.Id].Docs_Complete__c, 'Roll-ups count the verified mandatory doc');
        a.Status__c = 'Under Review';
        assertSaved(Database.update(a, false));
    }

    // ---------------------------------------------------------------- 6. LA_Approval_Needs_Score_And_Result

    @IsTest
    static void approvalNeedsScoreAndResult_fails() {
        Loan_Application__c a = insertApp('Document Review');
        a.Status__c = 'Approved';
        assertBlocked(Database.update(a, false), System.Label.LAMS_VR_Score_Eligibility_Required);
    }

    @IsTest
    static void approvalNeedsScoreAndResult_passes() {
        Loan_Application__c a = newApp(300000, 24, 'Document Review');
        a.Credit_Score__c = 790;
        a.Eligibility_Result__c = 'Pass';
        insert a;
        a.Status__c = 'Approved';
        assertSaved(Database.update(a, false));
    }

    // ---------------------------------------------------------------- 7. LA_Override_Reason_Required

    @IsTest
    static void overrideReasonRequired_fails() {
        Loan_Application__c a = newApp(300000, 24, 'Draft');
        a.Credit_Score_Source__c = 'Manual Override';
        a.Credit_Score__c = 720;
        assertBlocked(Database.insert(a, false), System.Label.LAMS_VR_Override_Reason_Required);
    }

    @IsTest
    static void overrideReasonRequired_passes() {
        Loan_Application__c a = newApp(300000, 24, 'Draft');
        a.Credit_Score_Source__c = 'Manual Override';
        a.Credit_Score__c = 720;
        a.Override_Reason__c = 'Bureau report out of date; verified salary slips';
        assertSaved(Database.insert(a, false));
    }

    // ---------------------------------------------------------------- 8. LA_Comments_For_Refer_Or_Fail

    private static Loan_Application__c scored(String result, String comments) {
        Loan_Application__c a = newApp(300000, 24, 'Document Review');
        a.Credit_Score__c = 690;
        a.Eligibility_Result__c = result;
        a.Decision_Comments__c = comments;
        insert a;
        a.Status__c = 'Approved';
        return a;
    }

    @IsTest
    static void commentsForReferOrFail_fails() {
        assertBlocked(Database.update(scored('Refer', null), false), System.Label.LAMS_VR_Decision_Comments_Required);
        assertBlocked(Database.update(scored('Fail', null), false), System.Label.LAMS_VR_Decision_Comments_Required);
    }

    @IsTest
    static void commentsForReferOrFail_passes() {
        assertSaved(Database.update(scored('Refer', 'Score 10 points short; strong income and long employment'), false));
    }

    // ---------------------------------------------------------------- 9a. LA_Rejection_Reason_Required

    @IsTest
    static void rejectionReasonRequired_fails() {
        Loan_Application__c a = insertApp('Document Review');
        a.Status__c = 'Rejected';
        assertBlocked(Database.update(a, false), System.Label.LAMS_VR_Rejection_Reason_Required);
    }

    @IsTest
    static void rejectionReasonRequired_passes() {
        Loan_Application__c a = insertApp('Document Review');
        a.Status__c = 'Rejected';
        a.Rejection_Reason__c = 'Policy';
        assertSaved(Database.update(a, false));
    }

    // ---------------------------------------------------------------- 9b. LA_Withdrawal_Reason_Required

    @IsTest
    static void withdrawalReasonRequired_fails() {
        Loan_Application__c a = insertApp('Document Review');
        a.Status__c = 'Withdrawn';
        assertBlocked(Database.update(a, false), System.Label.LAMS_VR_Withdrawal_Reason_Required);
    }

    @IsTest
    static void withdrawalReasonRequired_passes() {
        Loan_Application__c a = insertApp('Document Review');
        a.Status__c = 'Withdrawn';
        a.Withdrawal_Reason__c = 'Found a lower rate elsewhere';
        assertSaved(Database.update(a, false));
    }

    // ---------------------------------------------------------------- 10. LA_Locked_After_Offer_Accepted

    private static Loan_Application__c offerAccepted() {
        Loan_Application__c a = newApp(300000, 24, 'Offer Accepted');
        a.Credit_Score__c = 790;
        a.Eligibility_Result__c = 'Pass';
        a.Approved_Amount__c = 280000;
        insert a;
        return a;
    }

    @IsTest
    static void lockedAfterOfferAccepted_fails() {
        Loan_Application__c a = offerAccepted();
        a.Approved_Amount__c = 250000;
        assertBlocked(Database.update(a, false), System.Label.LAMS_VR_Offer_Accepted_Locked);
    }

    @IsTest
    static void lockedAfterOfferAccepted_passes() {
        Loan_Application__c a = offerAccepted();
        a.Decision_Comments__c = 'Borrower confirmed the offer by phone';
        assertSaved(Database.update(a, false));
    }

    // ---------------------------------------------------------------- bulk (NFR-01)

    @IsTest
    static void bulkAmountOutOfRange_fails200() {
        Loan_Application__c template = newApp(40000, 24, 'Draft'); // query once, not 200 times
        List<Loan_Application__c> apps = new List<Loan_Application__c>();
        for (Integer i = 0; i < 200; i++) {
            apps.add(template.clone(false, true));
        }
        Test.startTest();
        List<Database.SaveResult> results = Database.insert(apps, false);
        Test.stopTest();
        Integer blocked = 0;
        for (Database.SaveResult sr : results) {
            if (!sr.isSuccess() && sr.getErrors()[0].getMessage() == System.Label.LAMS_VR_Amount_Out_Of_Range) {
                blocked++;
            }
        }
        Assert.areEqual(200, blocked, 'Every record fails with the label');
        Assert.areEqual(0, [SELECT COUNT() FROM Loan_Application__c]);
    }
}
