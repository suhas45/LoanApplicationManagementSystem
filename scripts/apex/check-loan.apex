// LAMS-012 checks: Loan__c defaults, one loan per application, net disbursement, overdue buckets, payout-account mask.
// Run: sf apex run --file scripts/apex/check-loan.apex --target-org Lams
// Everything is rolled back at the end (auto-numbers used here are not given back).
// Run it as a user WITHOUT View Encrypted Data (the System Administrator profile has none in this org), or check 6 fails: that user sees the real number.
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
        Amount__c = 300000, Tenure__c = 24, Approved_Amount__c = 300000);
    insert app;

    // 1. Defaults and name. Fee = 3,00,000 x 2% = 6,000.
    Loan__c loan = new Loan__c(Loan_Application__c = app.Id, Application_Key__c = app.Id, Borrower__c = borrower.Id,
        Loan_Product__c = pl.Id, Principal__c = 300000, Processing_Fee_Amount__c = 6000, Payout_Account__c = '123456789012');
    insert loan;
    loan = [SELECT Name, Application_Key__c, Status__c, Disbursement_Status__c, Core_Banking_Sync_Status__c, Days_Past_Due__c,
                   Net_Disbursement__c, Overdue_Bucket__c, Payout_Account__c FROM Loan__c WHERE Id = :loan.Id];
    System.debug('Saved ' + loan.Name + ': status=' + loan.Status__c + ', disbursement=' + loan.Disbursement_Status__c
        + ', core banking=' + loan.Core_Banking_Sync_Status__c + ', DPD=' + loan.Days_Past_Due__c + ', key=' + loan.Application_Key__c);
    System.assert(loan.Name.startsWith('LN-'), loan.Name);
    System.assertEquals('Pending Disbursement', loan.Status__c);
    System.assertEquals('Pending', loan.Disbursement_Status__c);
    System.assertEquals(null, loan.Core_Banking_Sync_Status__c);
    System.assertEquals(0, loan.Days_Past_Due__c);
    System.assertEquals(18, loan.Application_Key__c.length());

    // 2. Net disbursement (BR-35).
    System.debug('Net disbursement: Rs ' + loan.Net_Disbursement__c.format() + ' (expected 2,94,000)');
    System.assertEquals(294000, loan.Net_Disbursement__c);

    // 3. One loan per application: a second loan with the same key fails.
    Loan__c second = loan.clone(false);
    second.Loan_Application__c = app.Id; second.Application_Key__c = app.Id; second.Borrower__c = borrower.Id;
    second.Loan_Product__c = pl.Id; second.Principal__c = 300000;
    Database.SaveResult sr = Database.insert(second, false);
    System.debug('Second loan, same key: ' + (sr.isSuccess() ? 'SAVED (wrong)' : String.valueOf(sr.getErrors()[0].getStatusCode())));
    System.assert(!sr.isSuccess());
    System.assertEquals(StatusCode.DUPLICATE_VALUE, sr.getErrors()[0].getStatusCode());

    // 4. Overdue buckets (BR-49).
    Map<Integer, String> expected = new Map<Integer, String>{ 0 => 'Current', 6 => 'Soft', 30 => 'Soft', 31 => 'Watch', 60 => 'Watch',
        61 => 'Substandard', 90 => 'Substandard', 91 => 'Critical' };
    List<String> seen = new List<String>();
    for (Integer dpd : new List<Integer>{ 0, 6, 30, 31, 60, 61, 90, 91, null }) {
        update new Loan__c(Id = loan.Id, Days_Past_Due__c = dpd);
        String bucket = [SELECT Overdue_Bucket__c FROM Loan__c WHERE Id = :loan.Id].Overdue_Bucket__c;
        seen.add((dpd == null ? 'blank' : String.valueOf(dpd)) + 'â†’' + bucket);
        System.assertEquals(dpd == null ? 'Current' : expected.get(dpd), bucket, 'DPD ' + dpd);
    }
    System.debug('Buckets: ' + String.join(seen, '  '));

    // 5. Deleting the application is blocked while it has a loan. (The borrower and product are already
    //    protected by the application's own Restrict lookups, so only the application proves this field's setting.)
    Database.DeleteResult dr = Database.delete(app, false);
    System.debug('Delete application: ' + (dr.isSuccess() ? 'DELETED (wrong)' : String.valueOf(dr.getErrors()[0].getStatusCode())));
    System.assert(!dr.isSuccess());

    // 6. Masked (BR-72): a user without View Encrypted Data reads XXXXXXXX9012, in Apex as well as the UI and API.
    System.debug('Payout account read back: ' + loan.Payout_Account__c + ' (expected XXXXXXXX9012)');
    System.assertEquals('XXXXXXXX9012', loan.Payout_Account__c);
    System.debug('OK: all LAMS-012 Apex checks passed');
} finally {
    Database.rollback(sp);
}
