// LAMS-014 checks: Loan Service Request case on a loan, Integration_Log__c unique correlation id, Loan_Event__e publish.
// Run: sf apex run --file scripts/apex/check-case-log-event.apex --target-org Lams
// Everything is rolled back at the end. The event is Publish After Commit, so the rollback also means it is never delivered:
// isSuccess() = true only says it was queued.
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
    Loan_Application__c app = new Loan_Application__c(Borrower__c = borrower.Id, Loan_Product__c = pl.Id, Amount__c = 100000, Tenure__c = 12);
    insert app;
    Loan__c loan = new Loan__c(Loan_Application__c = app.Id, Application_Key__c = app.Id, Borrower__c = borrower.Id,
        Loan_Product__c = pl.Id, Principal__c = 100000);
    insert loan;

    // 1. Loan Service Request case on the loan.
    Id rtId = Schema.SObjectType.Case.getRecordTypeInfosByDeveloperName().get('Loan_Service_Request').getRecordTypeId();
    Case c = new Case(RecordTypeId = rtId, Subject = 'Disputed late fee', Request_Type__c = 'Dispute', Origin = 'Portal',
        Loan__c = loan.Id, Loan_Application__c = app.Id, ContactId = borrower.Id);
    insert c;
    Loan__c withCases = [SELECT Name, (SELECT CaseNumber, Status, Request_Type__c, Origin, RecordType.DeveloperName FROM Cases__r) FROM Loan__c WHERE Id = :loan.Id];
    Case saved = withCases.Cases__r[0];
    System.debug('Case ' + saved.CaseNumber + ' on ' + withCases.Name + ': type=' + saved.RecordType.DeveloperName + ', request=' + saved.Request_Type__c
        + ', origin=' + saved.Origin + ', status=' + saved.Status + ' (Cases related list rows: ' + withCases.Cases__r.size() + ')');
    System.assertEquals(1, withCases.Cases__r.size());
    System.assertEquals('Loan_Service_Request', saved.RecordType.DeveloperName);
    System.assertEquals('New', saved.Status);
    System.assertEquals(1, [SELECT COUNT() FROM Case WHERE Loan_Application__c = :app.Id]);

    // 2. Integration log: second row with the same correlation id (any case) fails.
    String corr = '3f2b8c1e-9d4a-4e6b-8f1a-2c7d5e9b0a11';
    Integration_Log__c log = new Integration_Log__c(Integration__c = 'Credit_Bureau', Direction__c = 'Outbound', Correlation_Id__c = corr,
        Status__c = 'Success', HTTP_Status__c = 200, Related_Record_Id__c = app.Id, Duration_Ms__c = 412);
    insert log;
    log = [SELECT Name, Retry_Count__c FROM Integration_Log__c WHERE Id = :log.Id];
    System.debug('Saved ' + log.Name + ', retry count=' + log.Retry_Count__c);
    System.assertEquals(0, log.Retry_Count__c);
    for (String id2 : new List<String>{ corr, corr.toUpperCase() }) {
        Database.SaveResult sr = Database.insert(new Integration_Log__c(Integration__c = 'KYC', Correlation_Id__c = id2, Status__c = 'Failed'), false);
        System.debug('Second log, ' + (id2.equals(corr) ? 'same id' : 'same id in upper case') + ': '
            + (sr.isSuccess() ? 'SAVED (wrong)' : String.valueOf(sr.getErrors()[0].getStatusCode())));
        System.assertEquals(StatusCode.DUPLICATE_VALUE, sr.getErrors()[0].getStatusCode());
    }

    // 3. Platform event (the spec's smoke test).
    Database.SaveResult r = EventBus.publish(new Loan_Event__e(Event_Type__c = 'Test', Record_Id__c = '001000000000000'));
    System.debug('Loan_Event__e publish: ' + r.isSuccess());
    System.assert(r.isSuccess());
    System.debug('OK: all LAMS-014 Apex checks passed');
} finally {
    Database.rollback(sp);
}

