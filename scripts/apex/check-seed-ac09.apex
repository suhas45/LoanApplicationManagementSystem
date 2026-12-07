// LAMS-016: AC-09 on the seed data (M02 exit criterion). Aarav Sharma, Personal Loan, 1,00,000 for 12 months -> EMI 8,979.
// Run after loading the seed data: sf apex run --file scripts/apex/check-seed-ac09.apex --target-org Lams
// Rolled back at the end (the LA- auto-number used here is not given back).
Savepoint sp = Database.setSavepoint();
try {
    Contact aarav = [SELECT Id, Name FROM Contact WHERE PAN__c = 'AAAPS1001A'];
    Loan_Product__c pl = [SELECT Id, Interest_Rate__c FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
    Loan_Application__c app = new Loan_Application__c(
        RecordTypeId = Schema.SObjectType.Loan_Application__c.getRecordTypeInfosByDeveloperName().get('Personal').getRecordTypeId(),
        Borrower__c = aarav.Id, Loan_Product__c = pl.Id, Amount__c = 100000, Tenure__c = 12, Purpose__c = 'Medical');
    insert app;
    app = [SELECT Name, Status__c, EMI__c, EMI_To_Income__c FROM Loan_Application__c WHERE Id = :app.Id];
    System.debug('AC-09: ' + app.Name + ' for ' + aarav.Name + ', PL at ' + pl.Interest_Rate__c + '%: EMI = Rs ' + app.EMI__c.format()
        + ' (expected 8,979), EMI-to-income ' + app.EMI_To_Income__c + '%, status ' + app.Status__c);
    System.assertEquals(8979, app.EMI__c);
    System.debug('OK: AC-09 passes on the seed data');
} finally {
    Database.rollback(sp);
}
