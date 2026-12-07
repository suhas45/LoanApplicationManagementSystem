// LAMS-009 checks: Loan_Application__c fields, defaults, lookups, unique External Reference.
// Run: sf apex run --file scripts/apex/check-loan-application.apex --target-org Lams
// Everything is rolled back at the end (auto-numbers used here are not given back).
// Purpose values per record type are checked separately through the UI API (see the learning note).
Savepoint sp = Database.setSavepoint();
try {
    Loan_Product__c base = new Loan_Product__c(
        Min_Amount__c = 50000, Max_Amount__c = 1500000, Min_Tenure__c = 12, Max_Tenure__c = 60,
        Interest_Rate__c = 14, Min_Credit_Score__c = 700, Min_Monthly_Income__c = 25000,
        Max_EMI_To_Income__c = 50, Max_Age_At_Maturity__c = 60, Processing_Fee__c = 2, Late_Fee__c = 2);
    Loan_Product__c pl = base.clone(); pl.Name = 'Personal Loan'; pl.Product_Code__c = 'PL';
    Loan_Product__c old = base.clone(); old.Name = 'Retired Product'; old.Product_Code__c = 'XX'; old.Active__c = false;
    insert new List<Loan_Product__c>{ pl, old };

    Id individualRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Individual_Borrower').getRecordTypeId();
    Account acc = new Account(Name = 'Aarav Sharma', RecordTypeId = individualRt);
    insert acc;
    Contact borrower = new Contact(FirstName = 'Aarav', LastName = 'Sharma', AccountId = acc.Id, PAN__c = 'ABCDE1234F');
    insert borrower;

    Map<String, Schema.RecordTypeInfo> rts = Schema.SObjectType.Loan_Application__c.getRecordTypeInfosByDeveloperName();
    System.debug('Record types: ' + rts.keySet() + '; my default = '
        + (rts.get('Personal').isDefaultRecordTypeMapping() ? 'Personal' : 'not Personal'));

    // 1. A new Personal application: LA- number, Status Draft, Channel Branch.
    //    newSObject(recordTypeId, true) loads picklist defaults the way the New button does.
    Loan_Application__c app = (Loan_Application__c) Loan_Application__c.SObjectType.newSObject(rts.get('Personal').getRecordTypeId(), true);
    app.Borrower__c = borrower.Id; app.Loan_Product__c = pl.Id; app.Amount__c = 500000; app.Tenure__c = 36;
    app.Purpose__c = 'Medical'; app.External_Reference__c = 'PARTNER-0001';
    insert app;
    Loan_Application__c saved = [SELECT Name, Status__c, Channel__c, RecordType.DeveloperName FROM Loan_Application__c WHERE Id = :app.Id];
    System.debug('Saved ' + saved.Name + ': type=' + saved.RecordType.DeveloperName + ', status=' + saved.Status__c + ', channel=' + saved.Channel__c);
    System.assert(Pattern.matches('LA-\\d{6}', saved.Name), 'Name format: ' + saved.Name);
    System.assertEquals('Draft', saved.Status__c);
    System.assertEquals('Branch', saved.Channel__c);

    // 2. Same External Reference (any case) is rejected by the unique check.
    Loan_Application__c dup = app.clone(false, true);
    dup.External_Reference__c = 'partner-0001';
    Database.SaveResult r = Database.insert(dup, false);
    System.assert(!r.isSuccess(), 'Duplicate External Reference should fail');
    System.debug('Duplicate External Reference rejected: ' + r.getErrors()[0].getStatusCode());

    // 3. An inactive product is refused by the lookup filter.
    Loan_Application__c onOld = app.clone(false, true);
    onOld.External_Reference__c = null; onOld.Loan_Product__c = old.Id;
    r = Database.insert(onOld, false);
    System.assert(!r.isSuccess(), 'Inactive product should be refused');
    System.debug('Inactive product refused: ' + r.getErrors()[0].getStatusCode() + ' – ' + r.getErrors()[0].getMessage());

    // 4. Missing required fields are refused.
    r = Database.insert(new Loan_Application__c(Loan_Product__c = pl.Id, Amount__c = 1, Tenure__c = 1), false);
    System.assert(!r.isSuccess(), 'Missing borrower should fail');
    System.debug('Missing borrower refused: ' + r.getErrors()[0].getStatusCode());

    // 5. A borrower or product with an application cannot be deleted.
    Database.DeleteResult d = Database.delete(borrower, false);
    System.assert(!d.isSuccess(), 'Contact with an application should not be deletable');
    System.debug('Delete borrower refused: ' + d.getErrors()[0].getStatusCode());
    d = Database.delete(pl, false);
    System.assert(!d.isSuccess(), 'Product with an application should not be deletable');
    System.debug('Delete product refused: ' + d.getErrors()[0].getStatusCode());

    System.debug('Record type ids for the UI API check: ' + rts.get('Personal').getRecordTypeId() + ' '
        + rts.get('Home').getRecordTypeId() + ' ' + rts.get('Auto').getRecordTypeId() + ' ' + rts.get('Business').getRecordTypeId());
    System.debug('OK: all LAMS-009 Apex checks passed');
} finally {
    Database.rollback(sp);
}
