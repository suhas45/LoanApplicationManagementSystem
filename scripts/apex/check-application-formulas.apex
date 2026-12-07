// LAMS-011 checks: Risk_Grade__c, EMI__c, EMI_To_Income__c, LTV__c on real records (the spec's worked-checks table).
// Run: sf apex run --file scripts/apex/check-application-formulas.apex --target-org Lams
// Everything is rolled back at the end (auto-numbers used here are not given back).
Savepoint sp = Database.setSavepoint();
try {
    Loan_Product__c base = new Loan_Product__c(Min_Amount__c = 1, Max_Amount__c = 100000000, Min_Tenure__c = 1, Max_Tenure__c = 360,
        Min_Credit_Score__c = 650, Min_Monthly_Income__c = 1, Max_EMI_To_Income__c = 50, Max_Age_At_Maturity__c = 70,
        Processing_Fee__c = 1, Late_Fee__c = 2);
    Loan_Product__c pl = base.clone(); pl.Name = 'Personal Loan'; pl.Product_Code__c = 'PL'; pl.Interest_Rate__c = 14;
    Loan_Product__c hl = base.clone(); hl.Name = 'Home Loan'; hl.Product_Code__c = 'HL'; hl.Interest_Rate__c = 9;
    insert new List<Loan_Product__c>{ pl, hl };

    Account acc = new Account(Name = 'Aarav Sharma',
        RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Individual_Borrower').getRecordTypeId());
    insert acc;
    Contact borrower = new Contact(FirstName = 'Aarav', LastName = 'Sharma', AccountId = acc.Id, PAN__c = 'ABCDE1234F',
        Monthly_Income__c = 50000, Existing_EMI__c = 5000);
    insert borrower;

    Map<String, Id> rt = new Map<String, Id>();
    for (Schema.RecordTypeInfo i : Schema.SObjectType.Loan_Application__c.getRecordTypeInfosByDeveloperName().values()) {
        rt.put(i.getDeveloperName(), i.getRecordTypeId());
    }
    Map<String, Loan_Application__c> apps = new Map<String, Loan_Application__c>{
        'AC-09'           => new Loan_Application__c(RecordTypeId = rt.get('Personal'), Loan_Product__c = pl.Id, Amount__c = 100000, Tenure__c = 12),
        'Approved amount' => new Loan_Application__c(RecordTypeId = rt.get('Personal'), Loan_Product__c = pl.Id, Amount__c = 100000, Tenure__c = 12, Approved_Amount__c = 80000),
        'Zero rate'       => new Loan_Application__c(RecordTypeId = rt.get('Personal'), Loan_Product__c = pl.Id, Amount__c = 120000, Tenure__c = 12, Interest_Rate__c = 0),
        'Home EMI'        => new Loan_Application__c(RecordTypeId = rt.get('Home'), Loan_Product__c = hl.Id, Amount__c = 6000000, Tenure__c = 240, Interest_Rate__c = 9),
        'LTV'             => new Loan_Application__c(RecordTypeId = rt.get('Home'), Loan_Product__c = hl.Id, Amount__c = 4000000, Tenure__c = 240, Property_Value__c = 5000000)
    };
    for (Loan_Application__c a : apps.values()) { a.Borrower__c = borrower.Id; }
    insert apps.values();

    Map<String, Decimal> expectedEmi = new Map<String, Decimal>{ 'AC-09' => 8979, 'Approved amount' => 7183, 'Zero rate' => 10000, 'Home EMI' => 53984 };
    Map<Id, Loan_Application__c> saved = new Map<Id, Loan_Application__c>(
        [SELECT Name, EMI__c, EMI_To_Income__c, LTV__c, Risk_Grade__c FROM Loan_Application__c WHERE Id IN :apps.values()]);
    for (String k : expectedEmi.keySet()) {
        Loan_Application__c a = saved.get(apps.get(k).Id);
        System.debug(k.rightPad(16) + 'EMI = Rs ' + a.EMI__c.format() + '   (expected ' + expectedEmi.get(k).format() + ')');
        System.assertEquals(expectedEmi.get(k), a.EMI__c, k);
    }

    // EMI-to-income: (8,979 + 5,000) / 50,000 = 27.96%. LTV: 40,00,000 / 50,00,000 = 80.00%.
    Loan_Application__c ac09 = saved.get(apps.get('AC-09').Id);
    System.debug('EMI-to-income   ' + ac09.EMI_To_Income__c + '%   (expected 27.96%)');
    System.assertEquals(27.96, ac09.EMI_To_Income__c.setScale(2));
    Loan_Application__c ltv = saved.get(apps.get('LTV').Id);
    System.debug('LTV             ' + ltv.LTV__c + '%   (expected 80.00%); Personal app LTV = ' + ac09.LTV__c + ' (expected blank)');
    System.assertEquals(80.00, ltv.LTV__c.setScale(2));
    System.assertEquals(null, ac09.LTV__c);

    // No income → EMI-to-income blank.
    borrower.Monthly_Income__c = null;
    update borrower;
    System.assertEquals(null, [SELECT EMI_To_Income__c FROM Loan_Application__c WHERE Id = :ac09.Id].EMI_To_Income__c);
    System.debug('No income       EMI-to-income = blank (expected blank)');

    // Risk grade edges: update one record through each score and read the formula back.
    Map<Integer, String> grades = new Map<Integer, String>{ 780 => 'A', 779 => 'B', 740 => 'B', 739 => 'C', 700 => 'C', 650 => 'D', 649 => 'E' };
    List<String> seen = new List<String>();
    Loan_Application__c g = apps.get('AC-09');
    for (Integer score : new List<Integer>{ 780, 779, 740, 739, 700, 650, 649, null }) {
        g.Credit_Score__c = score;
        update g;
        String grade = [SELECT Risk_Grade__c FROM Loan_Application__c WHERE Id = :g.Id].Risk_Grade__c;
        seen.add((score == null ? 'blank' : String.valueOf(score)) + '→' + (grade == null ? 'blank' : grade));
        System.assertEquals(score == null ? null : grades.get(score), grade, 'score ' + score);
    }
    System.debug('Risk grades     ' + String.join(seen, '  '));
    System.debug('OK: all LAMS-011 worked checks passed');
} finally {
    Database.rollback(sp);
}
