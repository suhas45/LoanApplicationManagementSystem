// LAMS-010 checks: Application_Document__c, roll-ups and Docs_Complete__c.
// Run: sf apex run --file scripts/apex/check-application-documents.apex --target-org Lams
// Everything is rolled back at the end (auto-numbers used here are not given back).
Savepoint sp = Database.setSavepoint();
try {
    // Minimal product, borrower and two applications.
    Loan_Product__c pl = new Loan_Product__c(Name = 'Personal Loan', Product_Code__c = 'PL',
        Min_Amount__c = 50000, Max_Amount__c = 1500000, Min_Tenure__c = 12, Max_Tenure__c = 60,
        Interest_Rate__c = 14, Min_Credit_Score__c = 700, Min_Monthly_Income__c = 25000,
        Max_EMI_To_Income__c = 50, Max_Age_At_Maturity__c = 60, Processing_Fee__c = 2, Late_Fee__c = 2);
    insert pl;
    Account acc = new Account(Name = 'Aarav Sharma',
        RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Individual_Borrower').getRecordTypeId());
    insert acc;
    Contact borrower = new Contact(FirstName = 'Aarav', LastName = 'Sharma', AccountId = acc.Id, PAN__c = 'ABCDE1234F');
    insert borrower;
    Id personalRt = Schema.SObjectType.Loan_Application__c.getRecordTypeInfosByDeveloperName().get('Personal').getRecordTypeId();
    Loan_Application__c app = new Loan_Application__c(RecordTypeId = personalRt, Borrower__c = borrower.Id,
        Loan_Product__c = pl.Id, Amount__c = 500000, Tenure__c = 36, Status__c = 'Draft');
    Loan_Application__c other = app.clone(false, true);
    insert new List<Loan_Application__c>{ app, other };

    // Case 1: no documents → not complete (the "0 = 0" guard).
    Loan_Application__c a = [SELECT Mandatory_Docs__c, Mandatory_Docs_Verified__c, Docs_Complete__c FROM Loan_Application__c WHERE Id = :app.Id];
    System.debug('Case 1, no rows:        mandatory=' + a.Mandatory_Docs__c + ', verified=' + a.Mandatory_Docs_Verified__c + ', complete=' + a.Docs_Complete__c);
    System.assertEquals(false, a.Docs_Complete__c);

    // Case 2: two mandatory + one optional, one mandatory verified → 2 / 1 / false.
    Application_Document__c pan = new Application_Document__c(Loan_Application__c = app.Id, Document_Type__c = 'PAN Card', Mandatory__c = true);
    Application_Document__c slips = new Application_Document__c(Loan_Application__c = app.Id, Document_Type__c = 'Salary Slips', Mandatory__c = true);
    Application_Document__c stmt = new Application_Document__c(Loan_Application__c = app.Id, Document_Type__c = 'Bank Statement');
    insert new List<Application_Document__c>{ pan, slips, stmt };
    Application_Document__c fresh = [SELECT Name, Status__c, Mandatory__c FROM Application_Document__c WHERE Id = :stmt.Id];
    System.debug('New row ' + fresh.Name + ': status=' + fresh.Status__c + ', mandatory=' + fresh.Mandatory__c + ' (defaults)');
    System.assertEquals('Requested', fresh.Status__c);
    pan.Status__c = 'Verified'; pan.Verified_By__c = UserInfo.getUserId(); pan.Verified_Date__c = System.now();
    update pan;
    a = [SELECT Mandatory_Docs__c, Mandatory_Docs_Verified__c, Docs_Complete__c FROM Loan_Application__c WHERE Id = :app.Id];
    System.debug('Case 2, 1 of 2 verified: mandatory=' + a.Mandatory_Docs__c + ', verified=' + a.Mandatory_Docs_Verified__c + ', complete=' + a.Docs_Complete__c);
    System.assertEquals(2, a.Mandatory_Docs__c);
    System.assertEquals(1, a.Mandatory_Docs_Verified__c);
    System.assertEquals(false, a.Docs_Complete__c);

    // Case 3: both mandatory verified, optional still Requested → complete.
    slips.Status__c = 'Verified';
    update slips;
    a = [SELECT Mandatory_Docs__c, Mandatory_Docs_Verified__c, Docs_Complete__c FROM Loan_Application__c WHERE Id = :app.Id];
    System.debug('Case 3, 2 of 2 verified: mandatory=' + a.Mandatory_Docs__c + ', verified=' + a.Mandatory_Docs_Verified__c + ', complete=' + a.Docs_Complete__c);
    System.assertEquals(true, a.Docs_Complete__c);

    // Case 4: a verified mandatory row becomes Rejected → not complete again.
    slips.Status__c = 'Rejected'; slips.Rejection_Reason__c = 'Slips older than 3 months';
    update slips;
    a = [SELECT Mandatory_Docs__c, Mandatory_Docs_Verified__c, Docs_Complete__c FROM Loan_Application__c WHERE Id = :app.Id];
    System.debug('Case 4, one rejected:    mandatory=' + a.Mandatory_Docs__c + ', verified=' + a.Mandatory_Docs_Verified__c + ', complete=' + a.Docs_Complete__c);
    System.assertEquals(false, a.Docs_Complete__c);

    // Files: a PDF uploaded to one row shows on that row only.
    Application_Document__c otherRow = new Application_Document__c(Loan_Application__c = other.Id, Document_Type__c = 'PAN Card', Mandatory__c = true);
    insert otherRow;
    ContentVersion cv = new ContentVersion(Title = 'pan-card', PathOnClient = 'pan-card.pdf',
        VersionData = Blob.valueOf('%PDF-1.4 test'), FirstPublishLocationId = pan.Id);
    insert cv;
    Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
    Integer onRow = [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :pan.Id AND ContentDocumentId = :docId];
    Integer onOtherRow = [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :otherRow.Id];
    Integer onSibling = [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :slips.Id];
    System.debug('File pan-card.pdf: linked to its row=' + onRow + ', to a sibling row=' + onSibling + ', to another application\'s row=' + onOtherRow);
    System.assertEquals(1, onRow);
    System.assertEquals(0, onSibling);
    System.assertEquals(0, onOtherRow);

    // Deleting the application deletes its rows.
    delete app;
    System.assertEquals(0, [SELECT COUNT() FROM Application_Document__c WHERE Loan_Application__c = :app.Id]);
    System.debug('OK: deleting the application deleted its document rows; all LAMS-010 checks passed');
} finally {
    Database.rollback(sp);
}
