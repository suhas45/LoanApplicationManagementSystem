// LAMS-013 checks: EMI_Instalment__c, Payment__c and the Loan__c roll-ups, on the spec's worked example
// (AC-09 loan: 1,00,000 at 14% for 12 months, EMI 8,979).
// Run: sf apex run --file scripts/apex/check-loan-rollups.apex --target-org Lams
// Everything is rolled back at the end (auto-numbers used here are not given back).
Savepoint sp = Database.setSavepoint();
try {
    Loan_Product__c pl = new Loan_Product__c(Name = 'Personal Loan', Product_Code__c = 'PL', Interest_Rate__c = 14,
        Min_Amount__c = 1, Max_Amount__c = 100000000, Min_Tenure__c = 1, Max_Tenure__c = 360, Min_Credit_Score__c = 650,
        Min_Monthly_Income__c = 1, Max_EMI_To_Income__c = 50, Max_Age_At_Maturity__c = 70, Processing_Fee__c = 2, Late_Fee__c = 2);
    insert pl;
    Account acc = new Account(Name = 'Aarav Sharma',
        RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Individual_Borrower').getRecordTypeId());
    insert acc;
    Contact borrower = new Contact(FirstName = 'Aarav', LastName = 'Sharma', AccountId = acc.Id, PAN__c = 'ABCDE1234F');
    insert borrower;
    Loan_Application__c app = new Loan_Application__c(Borrower__c = borrower.Id, Loan_Product__c = pl.Id,
        Amount__c = 100000, Tenure__c = 12, Approved_Amount__c = 100000);
    insert app;
    Loan__c loan = new Loan__c(Loan_Application__c = app.Id, Application_Key__c = app.Id, Borrower__c = borrower.Id,
        Loan_Product__c = pl.Id, Principal__c = 100000, Interest_Rate__c = 14, Tenure__c = 12, EMI_Amount__c = 8979);
    insert loan;

    // Worked example: three schedule rows and one Success payment.
    Date d1 = Date.today().addMonths(-2);
    List<EMI_Instalment__c> rows = new List<EMI_Instalment__c>{
        new EMI_Instalment__c(Loan__c = loan.Id, Instalment_No__c = 1, Due_Date__c = d1, EMI_Amount__c = 8979,
            Interest_Component__c = 1167, Principal_Component__c = 7812, Closing_Balance__c = 92188, Amount_Paid__c = 8979, Status__c = 'Paid'),
        new EMI_Instalment__c(Loan__c = loan.Id, Instalment_No__c = 2, Due_Date__c = d1.addMonths(1), EMI_Amount__c = 8979,
            Interest_Component__c = 1076, Principal_Component__c = 7903, Closing_Balance__c = 84285, Late_Fee__c = 179.58, Status__c = 'Overdue'),
        new EMI_Instalment__c(Loan__c = loan.Id, Instalment_No__c = 3, Due_Date__c = d1.addMonths(2), EMI_Amount__c = 8979,
            Interest_Component__c = 983, Principal_Component__c = 7996, Closing_Balance__c = 76289)
    };
    insert rows;
    Payment__c pay = new Payment__c(Loan__c = loan.Id, Amount__c = 8979, Mode__c = 'Online', Reference__c = 'TEST-001');
    insert pay;

    // Defaults.
    EMI_Instalment__c r3 = [SELECT Name, Status__c, Late_Fee__c, Amount_Paid__c, Late_Fee_Waived__c, Balance_Due__c FROM EMI_Instalment__c WHERE Id = :rows[2].Id];
    pay = [SELECT Name, Status__c, Payment_Date__c FROM Payment__c WHERE Id = :pay.Id];
    System.debug('Defaults: ' + r3.Name + ' status=' + r3.Status__c + ', late fee=' + r3.Late_Fee__c + ', paid=' + r3.Amount_Paid__c
        + ', waived=' + r3.Late_Fee_Waived__c + ' | ' + pay.Name + ' status=' + pay.Status__c + ', date=' + pay.Payment_Date__c);
    System.assertEquals('Upcoming', r3.Status__c);
    System.assertEquals(0, r3.Late_Fee__c);
    System.assertEquals(0, r3.Amount_Paid__c);
    System.assertEquals('Success', pay.Status__c);
    System.assertEquals(Date.today(), pay.Payment_Date__c);

    // Expected loan values.
    Loan__c l = [SELECT Total_Paid__c, Principal_Repaid__c, Outstanding_Principal__c, Overdue_Amount__c, Next_Due_Date__c FROM Loan__c WHERE Id = :loan.Id];
    System.debug('Worked example: total paid=' + l.Total_Paid__c + ' (8979), principal repaid=' + l.Principal_Repaid__c + ' (7812), outstanding='
        + l.Outstanding_Principal__c + ' (92188), overdue=' + l.Overdue_Amount__c + ' (9158.58), next due=' + l.Next_Due_Date__c + ' (' + rows[1].Due_Date__c + ')');
    System.assertEquals(8979, l.Total_Paid__c);
    System.assertEquals(7812, l.Principal_Repaid__c);
    System.assertEquals(92188, l.Outstanding_Principal__c);
    System.assertEquals(9158.58, l.Overdue_Amount__c);
    System.assertEquals(rows[1].Due_Date__c, l.Next_Due_Date__c);

    // Row 3 Cancelled: balance 0. Row 2 Paid: no open rows, so Next_Due_Date__c is blank.
    update new EMI_Instalment__c(Id = rows[2].Id, Status__c = 'Cancelled');
    Decimal bal3 = [SELECT Balance_Due__c FROM EMI_Instalment__c WHERE Id = :rows[2].Id].Balance_Due__c;
    update new EMI_Instalment__c(Id = rows[1].Id, Status__c = 'Paid');
    l = [SELECT Overdue_Amount__c, Next_Due_Date__c FROM Loan__c WHERE Id = :loan.Id];
    System.debug('Row 3 Cancelled: balance due=' + bal3 + ' (0). Row 2 Paid: next due=' + l.Next_Due_Date__c + ' (blank), overdue=' + l.Overdue_Amount__c + ' (0)');
    System.assertEquals(0, bal3);
    System.assertEquals(null, l.Next_Due_Date__c);
    System.assertEquals(0, l.Overdue_Amount__c);

    // Duplicate reference, same case and different case (AC-10).
    for (String ref : new List<String>{ 'TEST-001', 'test-001' }) {
        Database.SaveResult sr = Database.insert(new Payment__c(Loan__c = loan.Id, Amount__c = 8979, Mode__c = 'Online', Reference__c = ref), false);
        System.debug('Second payment ' + ref + ': ' + (sr.isSuccess() ? 'SAVED (wrong)' : String.valueOf(sr.getErrors()[0].getStatusCode())));
        System.assertEquals(StatusCode.DUPLICATE_VALUE, sr.getErrors()[0].getStatusCode());
    }

    // Reversed: no longer counted.
    update new Payment__c(Id = pay.Id, Status__c = 'Reversed', Reversal_Reason__c = 'Bounced');
    Decimal total = [SELECT Total_Paid__c FROM Loan__c WHERE Id = :loan.Id].Total_Paid__c;
    System.debug('Payment Reversed: total paid=' + total + ' (0)');
    System.assertEquals(0, total);

    // Deleting the loan deletes its schedule and payments (master-detail).
    delete loan;
    Integer left = [SELECT COUNT() FROM EMI_Instalment__c WHERE Loan__c = :loan.Id] + [SELECT COUNT() FROM Payment__c WHERE Loan__c = :loan.Id];
    System.debug('Loan deleted: child rows left=' + left + ' (0)');
    System.assertEquals(0, left);
    System.debug('OK: all LAMS-013 checks passed');
} finally {
    Database.rollback(sp);
}
