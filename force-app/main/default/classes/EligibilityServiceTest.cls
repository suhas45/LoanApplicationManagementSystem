/**
 * LAMS-043: EligibilityService. check() is tested in memory at every boundary; evaluate() and the invocable are tested
 * with saved records for the guard, the settings and bulk.
 *
 * Formula fields (EMI_To_Income__c, LTV__c) can't be assigned in Apex, so the in-memory application is built from JSON;
 * one test uses Formula.recalculateFormulas (with a saved borrower) to prove the real formula gives the number check()
 * expects.
 */
@IsTest
private class EligibilityServiceTest {
    private static final Decimal SCORE_TOL = 20;
    private static final Decimal RATIO_TOL = 5;

    // ---------------------------------------------------------------- in-memory builders

    /** Personal Loan limits (§5): score 700, income 25,000, EMI-to-income 50%, age 60, no LTV. */
    private static Loan_Product__c pl() {
        return new Loan_Product__c(Min_Credit_Score__c = 700, Min_Monthly_Income__c = 25000, Max_EMI_To_Income__c = 50, Max_Age_At_Maturity__c = 60);
    }

    /** Home Loan limits (§5): score 720, income 50,000, EMI-to-income 55%, LTV 80%, age 70. */
    private static Loan_Product__c hl() {
        return new Loan_Product__c(Min_Credit_Score__c = 720, Min_Monthly_Income__c = 50000, Max_EMI_To_Income__c = 55, Max_LTV__c = 80, Max_Age_At_Maturity__c = 70);
    }

    private static Contact borrower() {
        return new Contact(Birthdate = Date.newInstance(1990, 4, 12), Monthly_Income__c = 60000, KYC_Status__c = 'Verified');
    }

    private static Loan_Application__c app(Decimal score, Decimal emiToIncome, Decimal ltv) {
        Map<String, Object> fields = new Map<String, Object>{
            'attributes' => new Map<String, Object>{ 'type' => 'Loan_Application__c' },
            'Credit_Score__c' => score,
            'Tenure__c' => 24,
            'EMI_To_Income__c' => emiToIncome,
            'LTV__c' => ltv
        };
        return (Loan_Application__c) JSON.deserialize(JSON.serialize(fields), Loan_Application__c.class);
    }

    private static EligibilityService.Outcome checkPl(Loan_Application__c a, Contact b) {
        return EligibilityService.check(a, b, pl(), SCORE_TOL, RATIO_TOL);
    }

    private static void assertResult(String expected, EligibilityService.Outcome o, Integer notes) {
        Assert.areEqual(expected, o.result, String.valueOf(o.notes));
        Assert.areEqual(notes, o.notes.size(), String.valueOf(o.notes));
    }

    // ---------------------------------------------------------------- check(): score

    @IsTest
    static void score_boundaries() {
        assertResult('Pass', checkPl(app(700, 30, null), borrower()), 0);
        assertResult('Refer', checkPl(app(680, 30, null), borrower()), 1);
        assertResult('Fail', checkPl(app(679, 30, null), borrower()), 1);
        Assert.areEqual('Credit score 679 below minimum 700 (outside tolerance)', checkPl(app(679, 30, null), borrower()).notes[0]);
    }

    // ---------------------------------------------------------------- check(): ratios

    @IsTest
    static void emiToIncome_boundaries() {
        assertResult('Pass', checkPl(app(790, 50, null), borrower()), 0);
        assertResult('Refer', checkPl(app(790, 55, null), borrower()), 1);
        assertResult('Fail', checkPl(app(790, 55.01, null), borrower()), 1);
        Assert.areEqual('EMI to income 55.00% above maximum 50.00% (within tolerance, refer)', checkPl(app(790, 55, null), borrower()).notes[0]);
    }

    @IsTest
    static void ltv_homeOnly() {
        assertResult('Pass', EligibilityService.check(app(790, 40, 80), borrower(), hl(), SCORE_TOL, RATIO_TOL), 0);
        assertResult('Refer', EligibilityService.check(app(790, 40, 85), borrower(), hl(), SCORE_TOL, RATIO_TOL), 1);
        assertResult('Fail', EligibilityService.check(app(790, 40, 86), borrower(), hl(), SCORE_TOL, RATIO_TOL), 1);
        assertResult('Fail', EligibilityService.check(app(790, 40, null), borrower(), hl(), SCORE_TOL, RATIO_TOL), 1);
        assertResult('Pass', checkPl(app(790, 30, 150), borrower()), 0); // PL has no Max_LTV__c: ignored
    }

    @IsTest
    static void missingRatio_isHard() {
        EligibilityService.Outcome o = checkPl(app(790, null, null), borrower());
        assertResult('Fail', o, 1);
        Assert.isTrue(o.notes[0].endsWith('is missing, so this rule cannot pass'), o.notes[0]);
    }

    // ---------------------------------------------------------------- check(): borrower rules

    @IsTest
    static void ageAtMaturity_overLimit_isHard() {
        Contact b = borrower();
        b.Birthdate = Date.today().addYears(-59); // 59 now, 61 after 24 months
        EligibilityService.Outcome o = checkPl(app(790, 30, null), b);
        assertResult('Fail', o, 1);
        Assert.areEqual('Age at maturity 61 exceeds maximum 60', o.notes[0]);

        b.Birthdate = Date.today().addYears(-58); // exactly 60 at maturity
        assertResult('Pass', checkPl(app(790, 30, null), b), 0);
    }

    @IsTest
    static void ageUsesSubmittedDate() {
        Contact b = borrower();
        b.Birthdate = Date.today().addYears(-58);
        Loan_Application__c a = app(790, 30, null);
        a.Submitted_Date__c = Datetime.now().addYears(1); // matures a year later → 61
        assertResult('Fail', checkPl(a, b), 1);
    }

    @IsTest
    static void income_belowMinimum_orBlank_isHard() {
        Contact b = borrower();
        b.Monthly_Income__c = 20000;
        EligibilityService.Outcome o = checkPl(app(790, 30, null), b);
        assertResult('Fail', o, 1);
        Assert.isTrue(o.notes[0].startsWith('Monthly income 20'), o.notes[0]);

        b.Monthly_Income__c = 25000;
        assertResult('Pass', checkPl(app(790, 30, null), b), 0);

        b.Monthly_Income__c = null;
        assertResult('Fail', checkPl(app(790, 30, null), b), 1);
    }

    @IsTest
    static void birthdateBlank_isHard() {
        Contact b = borrower();
        b.Birthdate = null;
        EligibilityService.Outcome o = checkPl(app(790, 30, null), b);
        assertResult('Fail', o, 1);
        Assert.isTrue(o.notes[0].contains('is missing'), o.notes[0]);
    }

    @IsTest
    static void kycRejected_failsEvenIfAllElsePasses() {
        Contact b = borrower();
        b.KYC_Status__c = 'Rejected';
        EligibilityService.Outcome o = checkPl(app(790, 30, null), b);
        assertResult('Fail', o, 1);
        Assert.areEqual(System.Label.LAMS_Elig_KYC_Rejected, o.notes[0]);
    }

    @IsTest
    static void severalBreaches_allListed() {
        Contact b = borrower();
        b.Monthly_Income__c = 20000;
        EligibilityService.Outcome o = checkPl(app(690, 70, null), b); // income hard, score soft, ratio hard
        assertResult('Fail', o, 3);
        Assert.areEqual(3, o.notesText().split('\n').size(), 'One line per breach');
    }

    @IsTest
    static void softOnly_isRefer() {
        assertResult('Refer', checkPl(app(690, 54, null), borrower()), 2);
    }

    @IsTest
    static void wholeYears_birthdayBoundary() {
        Date birth = Date.newInstance(1990, 4, 12);
        Assert.areEqual(35, EligibilityService.wholeYears(birth, Date.newInstance(2026, 4, 11)));
        Assert.areEqual(36, EligibilityService.wholeYears(birth, Date.newInstance(2026, 4, 12)));
    }

    @IsTest
    static void realFormula_givesTheShownNumber() {
        // 5,00,000 at 12% for 60 months → EMI 11,122. With 8,878 existing EMIs on 40,000 income → exactly 50%.
        // Cross-object parts (Borrower__r) are read from the SAVED borrower: an unsaved Borrower__r gives null.
        Contact b = [SELECT Id, Birthdate, KYC_Status__c FROM Contact WHERE PAN__c = 'ABCDE1234F'];
        b.Monthly_Income__c = 40000;
        b.Existing_EMI__c = 8878;
        update b;
        Loan_Application__c a = new Loan_Application__c(Amount__c = 500000, Tenure__c = 60, Interest_Rate__c = 12, Credit_Score__c = 790, Borrower__c = b.Id);
        Formula.recalculateFormulas(new List<SObject>{ a });
        Assert.areEqual(11122, a.EMI__c);
        Assert.areEqual(50, a.EMI_To_Income__c, 'Percent formula: 50 means 50%, including existing EMIs');
        assertResult('Pass', checkPl(a, b), 0);
    }

    // ---------------------------------------------------------------- evaluate() and the invocable (DML)

    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        TestDataFactory.createProduct('PL');
        TestDataFactory.createBorrower('ABCDE1234F');
    }

    private static List<Loan_Application__c> saved(Integer howMany, Decimal score) {
        Loan_Product__c p = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Contact b = [SELECT Id FROM Contact WHERE PAN__c = 'ABCDE1234F'];
        Loan_Application__c template = TestDataFactory.newApplication(p, b, 300000, 24, 'Draft');
        template.Credit_Score__c = score;
        List<Loan_Application__c> rows = new List<Loan_Application__c>();
        for (Integer i = 0; i < howMany; i++) {
            rows.add(template.clone(false, true));
        }
        insert rows;
        return rows;
    }

    private static Loan_Application__c reload(Id appId) {
        return [SELECT Eligibility_Result__c, Eligibility_Notes__c, Eligibility_Run_Date__c FROM Loan_Application__c WHERE Id = :appId];
    }

    @IsTest
    static void evaluate_pass_writesResultAndRunDate() {
        Loan_Application__c a = saved(1, 790)[0];
        Test.startTest();
        Map<Id, String> results = EligibilityService.evaluate(new Set<Id>{ a.Id });
        Test.stopTest();
        Assert.areEqual('Pass', results.get(a.Id));
        Loan_Application__c after = reload(a.Id);
        Assert.areEqual('Pass', after.Eligibility_Result__c);
        Assert.isTrue(String.isBlank(after.Eligibility_Notes__c));
        Assert.isNotNull(after.Eligibility_Run_Date__c);
    }

    @IsTest
    static void evaluate_noScore_skippedNothingWritten() {
        Loan_Application__c a = saved(1, null)[0];
        Test.startTest();
        Map<Id, String> results = EligibilityService.evaluate(new Set<Id>{ a.Id });
        Test.stopTest();
        Assert.areEqual('Skipped', results.get(a.Id));
        Loan_Application__c after = reload(a.Id);
        Assert.isNull(after.Eligibility_Result__c);
        Assert.isNull(after.Eligibility_Run_Date__c, 'AC-04 guard: no run without a score');
    }

    @IsTest
    static void toleranceZero_690Fails() {
        LAMS_Settings__c s = LAMS_Settings__c.getOrgDefaults();
        s.Refer_Score_Tolerance__c = 0;
        update s;
        FeatureToggle.reset();
        Loan_Application__c a = saved(1, 690)[0];
        Test.startTest();
        Map<Id, String> results = EligibilityService.evaluate(new Set<Id>{ a.Id });
        Test.stopTest();
        Assert.areEqual('Fail', results.get(a.Id), 'Tolerance read from the settings, not hardcoded');
        Assert.isTrue(reload(a.Id).Eligibility_Notes__c.contains('outside tolerance'));
    }

    @IsTest
    static void rerun_replacesTheNotes() {
        Loan_Application__c a = saved(1, 690)[0];
        EligibilityService.evaluate(new Set<Id>{ a.Id });
        Assert.areEqual('Refer', reload(a.Id).Eligibility_Result__c);
        update new Loan_Application__c(Id = a.Id, Credit_Score__c = 790);
        EligibilityService.evaluate(new Set<Id>{ a.Id });
        Loan_Application__c after = reload(a.Id);
        Assert.areEqual('Pass', after.Eligibility_Result__c);
        Assert.isTrue(String.isBlank(after.Eligibility_Notes__c), 'Newest run replaces the old text');
    }

    @IsTest
    static void bulk200_oneQueryOneDml_invocableInOrder() {
        List<Loan_Application__c> apps = saved(199, 790);
        apps.add(saved(1, null)[0]); // the last one has no score
        List<EligibilityService.Request> requests = new List<EligibilityService.Request>();
        for (Integer i = apps.size() - 1; i >= 0; i--) { // reversed, to prove the order is kept
            EligibilityService.Request r = new EligibilityService.Request();
            r.applicationId = apps[i].Id;
            requests.add(r);
        }

        Test.startTest();
        Integer queries = Limits.getQueries();
        Integer dml = Limits.getDmlStatements();
        List<EligibilityService.Result> results = EligibilityService.run(requests);
        queries = Limits.getQueries() - queries;
        dml = Limits.getDmlStatements() - dml;
        Test.stopTest();

        Assert.areEqual(1, queries, 'One query for 200 applications');
        Assert.areEqual(1, dml, 'One update for 200 applications');
        Assert.areEqual(200, results.size());
        Assert.areEqual('Skipped', results[0].eligibilityResult, 'First request = the unscored application');
        for (Integer i = 1; i < results.size(); i++) {
            Assert.areEqual('Pass', results[i].eligibilityResult);
        }
        Assert.areEqual(199, [SELECT COUNT() FROM Loan_Application__c WHERE Eligibility_Result__c = 'Pass']);
    }
}
