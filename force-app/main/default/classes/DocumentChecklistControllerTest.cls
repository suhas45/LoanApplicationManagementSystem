/**
 * LAMS-045: DocumentChecklistController. Staff run as the admin or a Loan Officer, borrowers as a portal user who owns
 * their own Draft application (sharing sets come with the portal site in M10).
 */
@IsTest
private class DocumentChecklistControllerTest {
    static final String PAN = 'DOCCK1234A';
    static final String OTHER_PAN = 'DOCCK5678B';

    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        Loan_Product__c p = TestDataFactory.createProduct('PL');
        TestDataFactory.createBorrower(PAN);
        Contact other = TestDataFactory.createBorrower(OTHER_PAN);
        insert TestDataFactory.newApplication(p, other, 300000, 24, 'Document Review');
    }

    // ------------------------------------------------------------------ helpers

    static Loan_Application__c app() {
        return [SELECT Id FROM Loan_Application__c WHERE Borrower__r.PAN__c = :OTHER_PAN LIMIT 1];
    }

    static Application_Document__c doc(Id appId, String type, Boolean mandatory, String status) {
        return new Application_Document__c(Loan_Application__c = appId, Document_Type__c = type, Mandatory__c = mandatory, Status__c = status);
    }

    static Application_Document__c insertDoc(String status) {
        Application_Document__c d = doc(app().Id, 'PAN Card', true, status);
        insert d;
        return d;
    }

    static Id attach(Id documentId, String fileName, String body) {
        ContentVersion v = new ContentVersion(Title = fileName, PathOnClient = fileName, VersionData = Blob.valueOf(body), FirstPublishLocationId = documentId);
        insert v;
        return [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :v.Id].ContentDocumentId;
    }

    static Application_Document__c reload(Id documentId) {
        return [
            SELECT Status__c, Rejection_Reason__c, Verified_By__c, Verified_Date__c, Loan_Application__r.Mandatory_Docs_Verified__c,
                Loan_Application__r.Last_Activity_Date__c
            FROM Application_Document__c
            WHERE Id = :documentId
        ];
    }

    static String expectError(Callable action) {
        try {
            action.call(null, null);
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
        Assert.fail('Expected an AuraHandledException');
        return null;
    }

    /** Portal borrower for the PAN's Contact, with the borrower permission set. */
    static User borrower(String pan) {
        Contact c = [SELECT Id FROM Contact WHERE PAN__c = :pan];
        User u = new User(
            LastName = 'Portal ' + pan,
            Alias = 'pb' + pan.right(4),
            Email = 'lams.test@example.com',
            Username = 'lams.portal.' + pan + '.' + Datetime.now().getTime() + '@lams-test.example.com',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'LAMS Borrower'].Id,
            ContactId = c.Id,
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_IN',
            TimeZoneSidKey = 'Asia/Kolkata'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'LAMS_Borrower_Portal'].Id);
        }
        return u;
    }

    /** As the borrower: their own Draft application (they own it) with one Requested PAN Card row. */
    static Application_Document__c borrowersOwnDocument(User u) {
        Loan_Product__c p = [SELECT Id FROM Loan_Product__c LIMIT 1];
        Contact c = [SELECT Id FROM Contact WHERE PAN__c = :PAN];
        Loan_Application__c a = TestDataFactory.newApplication(p, c, 200000, 24, 'Draft');
        Application_Document__c d;
        System.runAs(u) {
            // The New Loan Application flow and the submit flow create these in system context (LAMS-035/038).
            Database.insert(a, AccessLevel.SYSTEM_MODE);
            d = doc(a.Id, 'PAN Card', true, 'Requested');
            Database.insert(d, AccessLevel.SYSTEM_MODE);
        }
        return d;
    }

    // ------------------------------------------------------------------ getChecklist

    @IsTest
    static void getChecklist_mandatoryFirst_withLatestFileAndLabels() {
        Id appId = app().Id;
        List<Application_Document__c> docs = new List<Application_Document__c>{
            doc(appId, 'ITR', false, 'Requested'),
            doc(appId, 'PAN Card', true, 'Uploaded')
        };
        insert docs;
        Id fileId = attach(docs[1].Id, 'pan.pdf', 'pdf body');

        List<DocumentChecklistController.DocumentRow> rows = DocumentChecklistController.getChecklist(appId);

        Assert.areEqual(2, rows.size());
        Assert.areEqual('PAN Card', rows[0].documentType, 'Mandatory rows first');
        Assert.isTrue(rows[0].mandatory);
        Assert.areEqual('Uploaded', rows[0].status);
        Assert.isNotNull(rows[0].statusLabel);
        Assert.isNotNull(rows[0].documentTypeLabel);
        Assert.areEqual(fileId, rows[0].contentDocumentId);
        Assert.areEqual('pan', rows[0].fileTitle.substringBefore('.'));
        Assert.areEqual('pdf', rows[0].fileExtension);
        Assert.isNull(rows[1].contentDocumentId, 'ITR has no file yet');
    }

    @IsTest
    static void getChecklist_200Rows() {
        Id appId = app().Id;
        List<Application_Document__c> docs = new List<Application_Document__c>();
        for (Integer i = 0; i < 200; i++) {
            docs.add(doc(appId, Math.mod(i, 2) == 0 ? 'PAN Card' : 'ITR', Math.mod(i, 2) == 0, 'Requested'));
        }
        insert docs;

        Test.startTest();
        List<DocumentChecklistController.DocumentRow> rows = DocumentChecklistController.getChecklist(appId);
        Test.stopTest();

        Assert.areEqual(200, rows.size());
        Assert.isTrue(rows[99].mandatory && !rows[100].mandatory, '100 mandatory rows, then 100 optional');
    }

    // ------------------------------------------------------------------ markUploaded

    @IsTest
    static void markUploaded_pdfAfterRejection_movesToUploadedAndSharesFile() {
        Application_Document__c d = doc(app().Id, 'PAN Card', true, 'Rejected');
        d.Rejection_Reason__c = 'Blurred';
        insert d;
        Id fileId = attach(d.Id, 'pan.pdf', 'pdf body');

        Test.startTest();
        String result = DocumentChecklistController.markUploaded(d.Id, new List<Id>{ fileId });
        Test.stopTest();

        Assert.isNull(result);
        Application_Document__c after = reload(d.Id);
        Assert.areEqual('Uploaded', after.Status__c);
        Assert.isNull(after.Rejection_Reason__c, 'Reason cleared on re-upload');
        Assert.isNotNull(after.Loan_Application__r.Last_Activity_Date__c);
        Assert.areEqual('AllUsers', [SELECT Visibility FROM ContentDocumentLink WHERE LinkedEntityId = :d.Id AND ContentDocumentId = :fileId].Visibility);
    }

    @IsTest
    static void markUploaded_docx_refusedAndDeleted() {
        Application_Document__c d = insertDoc('Requested');
        Id fileId = attach(d.Id, 'pan.docx', 'word body');

        String result = DocumentChecklistController.markUploaded(d.Id, new List<Id>{ fileId });

        Assert.areEqual(Label.LAMS_Doc_Invalid_File, result);
        Assert.areEqual('Requested', reload(d.Id).Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :fileId], 'The refused file is deleted');
    }

    @IsTest
    static void markUploaded_tooLarge_refusedAndDeleted() {
        Application_Document__c d = insertDoc('Requested');
        Id fileId = attach(d.Id, 'pan.pdf', '0123456789ABCDEF');
        DocumentChecklistController.maxBytes = 10; // stands in for 10 MB: the file is 16 bytes

        String result = DocumentChecklistController.markUploaded(d.Id, new List<Id>{ fileId });

        Assert.areEqual(Label.LAMS_Doc_Invalid_File, result);
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :fileId]);
    }

    @IsTest
    static void markUploaded_fileNotOnThisRow_fails() {
        Application_Document__c d = insertDoc('Requested');
        Application_Document__c otherRow = insertDoc('Requested');
        Id fileId = attach(otherRow.Id, 'pan.pdf', 'pdf body');

        String message = expectError(new Action('upload', d.Id, new List<Id>{ fileId }));

        Assert.areEqual(Label.LAMS_Doc_No_File, message);
    }

    @IsTest
    static void markUploaded_verifiedRow_fails() {
        Application_Document__c d = insertDoc('Verified');
        Id fileId = attach(d.Id, 'pan.pdf', 'pdf body');

        Assert.areEqual(Label.LAMS_Doc_Wrong_Status, expectError(new Action('upload', d.Id, new List<Id>{ fileId })));
    }

    // ------------------------------------------------------------------ verify / reject

    @IsTest
    static void verify_setsVerifierAndRollUp() {
        Application_Document__c d = insertDoc('Uploaded');

        DocumentChecklistController.verifyDocument(d.Id);

        Application_Document__c after = reload(d.Id);
        Assert.areEqual('Verified', after.Status__c);
        Assert.areEqual(UserInfo.getUserId(), after.Verified_By__c);
        Assert.isNotNull(after.Verified_Date__c);
        Assert.areEqual(1, after.Loan_Application__r.Mandatory_Docs_Verified__c, 'The roll-up counts the verified mandatory row');
    }

    @IsTest
    static void verify_notUploaded_fails() {
        Application_Document__c d = insertDoc('Requested');

        Assert.areEqual(Label.LAMS_Doc_Wrong_Status, expectError(new Action('verify', d.Id, null)));
    }

    @IsTest
    static void reject_needsReason_thenBorrowerCanUploadAgain() {
        Application_Document__c d = insertDoc('Uploaded');

        Assert.areEqual(Label.LAMS_VR_Doc_Rejection_Reason_Required, expectError(new Action('reject', d.Id, '  ')));
        Assert.areEqual('Uploaded', reload(d.Id).Status__c);

        DocumentChecklistController.rejectDocument(d.Id, ' Address not readable ');
        Application_Document__c rejected = reload(d.Id);
        Assert.areEqual('Rejected', rejected.Status__c);
        Assert.areEqual('Address not readable', rejected.Rejection_Reason__c);

        Id fileId = attach(d.Id, 'pan2.png', 'png body');
        Assert.isNull(DocumentChecklistController.markUploaded(d.Id, new List<Id>{ fileId }));
        Application_Document__c reUploaded = reload(d.Id);
        Assert.areEqual('Uploaded', reUploaded.Status__c);
        Assert.isNull(reUploaded.Rejection_Reason__c);
    }

    @IsTest
    static void loanOfficer_canVerify() {
        User officer = TestDataFactory.createUser('LAMS Internal Platform User', 'LAMS_Loan_Officer_Group');
        for (PermissionSetGroup g : [SELECT Id FROM PermissionSetGroup WHERE DeveloperName = 'LAMS_Loan_Officer_Group']) {
            Test.calculatePermissionSetGroup(g.Id);
        }
        Application_Document__c d = insertDoc('Uploaded');
        update new Loan_Application__c(Id = d.Loan_Application__c, OwnerId = officer.Id);

        System.runAs(officer) {
            Assert.isTrue(DocumentChecklistController.canVerify());
            DocumentChecklistController.verifyDocument(d.Id);
        }
        Assert.areEqual(officer.Id, reload(d.Id).Verified_By__c);
    }

    // ------------------------------------------------------------------ borrower (portal)

    @IsTest
    static void borrower_uploadsOwnDocument_butCannotVerify() {
        User u = borrower(PAN);
        Application_Document__c d = borrowersOwnDocument(u);

        // A portal user can only add files inside an Experience site, and there is none until M10. So the admin
        // attaches the file the way a portal upload leaves it: linked to the row, visible to all users.
        Id fileId = attach(d.Id, 'pan.jpg', 'jpg body');
        ContentDocumentLink link = [SELECT Id FROM ContentDocumentLink WHERE LinkedEntityId = :d.Id AND ContentDocumentId = :fileId];
        link.Visibility = 'AllUsers';
        Database.update(link, AccessLevel.SYSTEM_MODE); // Visibility is not editable in user mode, even for an admin

        System.runAs(u) {
            Assert.isFalse(DocumentChecklistController.canVerify(), 'Borrowers never verify');
            Assert.areEqual(1, DocumentChecklistController.getChecklist(d.Loan_Application__c).size());
            Assert.isNull(DocumentChecklistController.markUploaded(d.Id, new List<Id>{ fileId }), 'Borrowers move their own row to Uploaded');
            Assert.areEqual(Label.LAMS_Doc_Staff_Only, expectError(new Action('verify', d.Id, null)));
            Assert.areEqual(Label.LAMS_Doc_Staff_Only, expectError(new Action('reject', d.Id, 'Looks fine')));
        }
        Assert.areEqual('Uploaded', reload(d.Id).Status__c);
    }

    @IsTest
    static void borrower_seesNoOtherBorrowersRows() {
        User u = borrower(PAN);
        Application_Document__c othersDoc = insertDoc('Uploaded'); // on the other borrower's application

        System.runAs(u) {
            Assert.areEqual(0, DocumentChecklistController.getChecklist(othersDoc.Loan_Application__c).size());
            Assert.areEqual(Label.LAMS_Doc_Not_Found, expectError(new Action('upload', othersDoc.Id, new List<Id>())));
        }
    }

    /** Calls one controller method so expectError can catch what it throws. */
    class Action implements Callable {
        String kind;
        Id documentId;
        Object arg;

        Action(String kind, Id documentId, Object arg) {
            this.kind = kind;
            this.documentId = documentId;
            this.arg = arg;
        }

        public Object call(String action, Map<String, Object> args) {
            if (kind == 'upload') {
                return DocumentChecklistController.markUploaded(documentId, (List<Id>) arg);
            } else if (kind == 'verify') {
                DocumentChecklistController.verifyDocument(documentId);
            } else {
                DocumentChecklistController.rejectDocument(documentId, (String) arg);
            }
            return null;
        }
    }
}
