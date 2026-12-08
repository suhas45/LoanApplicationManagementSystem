/**
 * LAMS-038: the record-triggered flow Application_Submitted (record-triggered flows run inside Apex tests).
 * Officers are created per test (only 3 Platform licences are free) and OwnerAssignmentService.candidatePool limits
 * the picks to them, because the org's real officers are visible to tests too (see LAMS-037).
 */
@IsTest
private class ApplicationSubmittedFlowTest {
    private static final String PLATFORM = 'LAMS Internal Platform User';
    private static final String PAN = 'ABCDE1234F';

    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        Loan_Product__c pl = TestDataFactory.createProduct('PL');
        TestDataFactory.createChecklist(pl);
        TestDataFactory.createBorrower(PAN);
    }

    // ---------------------------------------------------------------- helpers

    private static Loan_Application__c newApp(String status, String channel) {
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Contact b = [SELECT Id FROM Contact WHERE PAN__c = :PAN];
        Loan_Application__c a = TestDataFactory.newApplication(pl, b, 300000, 24, status);
        a.Channel__c = channel;
        return a;
    }

    /** A staff user on the Platform licence with a role (setup DML kept apart from business records). */
    private static User staff(String roleDeveloperName, String groupOrPermSet) {
        User u = TestDataFactory.createUser(PLATFORM, groupOrPermSet);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            update new User(Id = u.Id, UserRoleId = [SELECT Id FROM UserRole WHERE DeveloperName = :roleDeveloperName].Id);
        }
        return u;
    }

    private static User loanOfficer() {
        return staff(OwnerAssignmentService.LOAN_OFFICER_ROLE, 'LAMS_Loan_Officer');
    }

    private static Loan_Application__c reload(Id appId) {
        return [
            SELECT Id, OwnerId, Status__c, Interest_Rate__c, Submitted_Date__c, Last_Activity_Date__c,
                (SELECT Document_Type__c, Mandatory__c, Status__c FROM Application_Documents__r)
            FROM Loan_Application__c
            WHERE Id = :appId
        ];
    }

    // ---------------------------------------------------------------- stamps and checklist

    @IsTest
    static void branchSubmit_stampsRateDatesStatusAndChecklist() {
        Loan_Application__c a = newApp('Draft', 'Branch');
        insert a;
        Datetime before = Datetime.now().addSeconds(-1);

        Test.startTest();
        update new Loan_Application__c(Id = a.Id, Status__c = 'Submitted');
        Test.stopTest();

        Loan_Application__c after = reload(a.Id);
        Assert.areEqual('Document Review', after.Status__c);
        Assert.areEqual(14, after.Interest_Rate__c, 'Rate fixed from the product (BR-09)');
        Assert.isTrue(after.Submitted_Date__c >= before, 'Submitted_Date__c stamped');
        Assert.isTrue(after.Last_Activity_Date__c >= before, 'Last_Activity_Date__c stamped');
        Assert.areEqual(UserInfo.getUserId(), after.OwnerId, 'Branch keeps its owner');

        Assert.areEqual(5, after.Application_Documents__r.size(), 'One document per checklist row (BR-16)');
        Integer mandatory = 0;
        Set<String> types = new Set<String>();
        for (Application_Document__c d : after.Application_Documents__r) {
            Assert.areEqual('Requested', d.Status__c);
            types.add(d.Document_Type__c);
            if (d.Mandatory__c) {
                mandatory++;
            }
        }
        Assert.areEqual(5, types.size(), 'Each row is its own document, not five copies of the last one');
        Assert.areEqual(4, mandatory, 'Mandatory copied: ITR is optional');
    }

    @IsTest
    static void editAfterSubmit_doesNotRunAgain() {
        Loan_Application__c a = newApp('Draft', 'Branch');
        insert a;
        update new Loan_Application__c(Id = a.Id, Status__c = 'Submitted');
        update new Loan_Application__c(Id = a.Id, Decision_Comments__c = 'Called the borrower');
        Assert.areEqual(5, reload(a.Id).Application_Documents__r.size(), 'No duplicate checklist');
    }

    // ---------------------------------------------------------------- owner (BR-07)

    @IsTest
    static void portalAndPartner_goToLeastLoadedLoanOfficer() {
        User busy = loanOfficer();
        User idle = loanOfficer();
        OwnerAssignmentService.candidatePool = new Set<Id>{ busy.Id, idle.Id };
        Loan_Application__c open1 = newApp('Document Review', 'Branch');
        Loan_Application__c open2 = newApp('Document Review', 'Branch');
        open1.OwnerId = busy.Id;
        open2.OwnerId = busy.Id;
        insert new List<Loan_Application__c>{ open1, open2 };

        // The partner API may insert an application already Submitted, so "created" runs the flow too.
        Loan_Application__c partner = newApp('Submitted', 'Partner API');
        insert partner;
        Loan_Application__c portal = newApp('Draft', 'Portal');
        insert portal;
        update new Loan_Application__c(Id = portal.Id, Status__c = 'Submitted');

        Assert.areEqual(idle.Id, reload(partner.Id).OwnerId, 'Busy has 2 open, idle has 0');
        Assert.areEqual(idle.Id, reload(portal.Id).OwnerId, 'Idle now has 1, still fewer than 2');
        Assert.areEqual(5, reload(partner.Id).Application_Documents__r.size());
    }

    /** AC-06: a portal borrower submits; the Loan Officer and their Credit Manager can see it, another officer can't. */
    @IsTest
    static void ac06_portalSubmission_visibleUpTheHierarchyOnly() {
        User officer = loanOfficer();
        User otherOfficer = loanOfficer();
        User manager = staff('Credit_Manager', 'LAMS_Credit_Manager_Group');
        OwnerAssignmentService.candidatePool = new Set<Id>{ officer.Id };

        Contact c = [SELECT Id, AccountId FROM Contact WHERE PAN__c = :PAN];
        User borrower = new User(
            LastName = 'Portal Borrower',
            Alias = 'pbor',
            Email = 'lams.test@example.com',
            Username = 'lams.portal.' + Datetime.now().getTime() + '@lams-test.example.com',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'LAMS Borrower'].Id,
            ContactId = c.Id,
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_IN',
            TimeZoneSidKey = 'Asia/Kolkata'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert borrower;
            insert new PermissionSetAssignment(AssigneeId = borrower.Id, PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'LAMS_Borrower_Portal'].Id);
        }
        Loan_Application__c a = newApp('Draft', 'Portal');

        Test.startTest();
        System.runAs(borrower) {
            // New Loan Application (LAMS-035) saves in system context with sharing: field permissions skipped,
            // the borrower's record sharing applied. Status__c and Channel__c are read-only for borrowers.
            Database.insert(a, AccessLevel.SYSTEM_MODE);
            // Borrowers have no edit on Status__c (LAMS-027): editing the record directly can't submit it.
            try {
                Database.update(new Loan_Application__c(Id = a.Id, Status__c = 'Submitted'), AccessLevel.USER_MODE);
                Assert.fail('A borrower must not be able to set Status__c directly');
            } catch (DmlException e) {
                Assert.isTrue(e.getMessage().contains('inaccessible') || e.getMessage().contains('Status__c'), e.getMessage());
            }
            // So they submit through the flow, which does this:
            Database.update(new Loan_Application__c(Id = a.Id, Status__c = 'Submitted'), AccessLevel.SYSTEM_MODE);
        }
        Test.stopTest();

        Assert.areEqual(officer.Id, reload(a.Id).OwnerId, 'Owned by the Loan Officer, not the borrower');
        for (PermissionSetGroup g : [SELECT Id FROM PermissionSetGroup WHERE DeveloperName = 'LAMS_Credit_Manager_Group']) {
            Test.calculatePermissionSetGroup(g.Id);
        }
        System.runAs(manager) {
            Assert.areEqual(1, [SELECT COUNT() FROM Loan_Application__c WHERE Id = :a.Id WITH USER_MODE], 'The Credit Manager sees it through the role hierarchy');
        }
        System.runAs(otherOfficer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Loan_Application__c WHERE Id = :a.Id WITH USER_MODE], 'Another Loan Officer does not (Private OWD)');
        }
    }

    // ---------------------------------------------------------------- bulk and events

    @IsTest
    static void bulk200_submittedInOneDml() {
        List<Loan_Application__c> apps = new List<Loan_Application__c>();
        Loan_Application__c template = newApp('Draft', 'Branch');
        for (Integer i = 0; i < 200; i++) {
            apps.add(template.clone(false, true));
        }
        insert apps;
        List<Loan_Application__c> submit = new List<Loan_Application__c>();
        for (Loan_Application__c a : apps) {
            submit.add(new Loan_Application__c(Id = a.Id, Status__c = 'Submitted'));
        }
        Test.startTest();
        update submit;
        Assert.areEqual(4, Limits.getQueueableJobs(), 'One bulk action call: 200 Ids in 4 bureau jobs (LAMS-041)');
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Loan_Application__c WHERE Status__c = 'Document Review']);
        Assert.areEqual(1000, [SELECT COUNT() FROM Application_Document__c], '200 x 5 checklist rows');
        Assert.areEqual(200, LoanEventPublisher.published.size(), 'One event per application, published together');
    }

    // ---------------------------------------------------------------- credit score (LAMS-041)

    @IsTest
    static void submit_enqueuesCreditScoreJob() {
        Loan_Application__c a = newApp('Draft', 'Branch');
        insert a;
        Test.startTest();
        update new Loan_Application__c(Id = a.Id, Status__c = 'Submitted');
        Assert.areEqual(1, Limits.getQueueableJobs(), 'Request Credit Score enqueued one job');
        Test.stopTest();
        Loan_Application__c after = [SELECT Credit_Score__c, Credit_Score_Source__c FROM Loan_Application__c WHERE Id = :a.Id];
        Assert.areEqual(790, after.Credit_Score__c, 'The job ran after commit (bureau mock mode)');
        Assert.areEqual('Bureau', after.Credit_Score_Source__c);
    }

    @IsTest
    static void eventPublished_whenOn() {
        Loan_Application__c a = newApp('Draft', 'Branch');
        insert a;
        update new Loan_Application__c(Id = a.Id, Status__c = 'Submitted');
        Assert.areEqual(1, LoanEventPublisher.published.size());
        Loan_Event__e e = LoanEventPublisher.published[0];
        Assert.areEqual(LoanEventPublisher.APPLICATION_SUBMITTED, e.Event_Type__c);
        Assert.areEqual(String.valueOf(a.Id), e.Record_Id__c);
        Assert.areEqual(300000, e.Amount__c);
    }

    @IsTest
    static void noEvent_whenOff() {
        LAMS_Settings__c s = LAMS_Settings__c.getOrgDefaults();
        s.Event_Publishing_Enabled__c = false;
        update s;
        FeatureToggle.reset();
        Loan_Application__c a = newApp('Draft', 'Branch');
        insert a;
        update new Loan_Application__c(Id = a.Id, Status__c = 'Submitted');
        Assert.isTrue(LoanEventPublisher.published.isEmpty());
        Assert.areEqual('Document Review', reload(a.Id).Status__c, 'The submission itself still completes');
    }
}
