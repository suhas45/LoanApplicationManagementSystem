/**
 * LAMS-037: OwnerAssignmentService. Each test builds its own officers (Platform licence, role by DeveloperName) and
 * sets OwnerAssignmentService.candidatePool to them, because the org's real officers are visible to tests too.
 * Users are created inside System.runAs to keep setup-object DML apart from the business records (mixed DML).
 */
@IsTest
private class OwnerAssignmentServiceTest {
    private static final String PLATFORM = 'LAMS Internal Platform User';
    private static Integer userCount = 0;

    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        TestDataFactory.createProduct('PL');
        TestDataFactory.createBorrower('ABCDE1234F');
    }

    private static User officer(String roleDeveloperName, String permissionSet, Boolean active) {
        userCount++;
        String stamp = String.valueOf(Datetime.now().getTime()).right(7) + userCount;
        User u = new User(
            LastName = roleDeveloperName + ' ' + userCount,
            Alias = ('o' + stamp).left(8),
            Email = 'lams.test@example.com',
            Username = 'lams.owner.' + stamp + '@lams-test.example.com',
            ProfileId = [SELECT Id FROM Profile WHERE Name = :PLATFORM].Id,
            UserRoleId = [SELECT Id FROM UserRole WHERE DeveloperName = :roleDeveloperName].Id,
            IsActive = active,
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_IN',
            TimeZoneSidKey = 'Asia/Kolkata'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            if (active) {
                // An application's owner needs Read on Loan_Application__c.
                insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :permissionSet].Id);
            }
        }
        return u;
    }

    private static User loanOfficer() {
        return officer(OwnerAssignmentService.LOAN_OFFICER_ROLE, 'LAMS_Loan_Officer', true);
    }

    private static User operationsOfficer() {
        return officer(OwnerAssignmentService.OPERATIONS_OFFICER_ROLE, 'LAMS_Operations', true);
    }

    private static void pool(List<User> users) {
        OwnerAssignmentService.candidatePool = new Set<Id>();
        for (User u : users) {
            OwnerAssignmentService.candidatePool.add(u.Id);
        }
    }

    /** The service doesn't query the records it assigns, so a well-formed Id of the right object is enough. */
    private static Id fakeId(Schema.SObjectType t, Integer n) {
        String num = String.valueOf(n);
        return Id.valueOf(t.getDescribe().getKeyPrefix() + '0'.repeat(12 - num.length()) + num);
    }

    private static Loan_Application__c app(Id ownerId, String status) {
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Contact b = [SELECT Id FROM Contact WHERE PAN__c = 'ABCDE1234F'];
        Loan_Application__c a = TestDataFactory.newApplication(pl, b, 300000, 24, status);
        a.OwnerId = ownerId;
        // Fields the validation rules require for later statuses (LAMS-031).
        a.Credit_Score__c = 790;
        a.Eligibility_Result__c = 'Pass';
        a.Approved_Amount__c = 300000;
        a.Rejection_Reason__c = 'Policy';
        a.Withdrawal_Reason__c = 'Changed plans';
        return a;
    }

    private static Id lowestId(List<User> users) {
        Set<Id> ids = new Set<Id>();
        for (User u : users) {
            ids.add(u.Id);
        }
        return [SELECT Id FROM User WHERE Id IN :ids ORDER BY Id LIMIT 1].Id;
    }

    // ---------------------------------------------------------------- Loan Officer branch

    @IsTest
    static void fewestOpenApplications_wins() {
        User a = loanOfficer();
        User b = loanOfficer();
        pool(new List<User>{ a, b });
        insert new List<Loan_Application__c>{
            app(a.Id, 'Submitted'), app(a.Id, 'Submitted'), app(a.Id, 'Document Review'),
            app(b.Id, 'Submitted')
        };
        Id next = fakeId(Loan_Application__c.SObjectType, 1);
        Assert.areEqual(b.Id, OwnerAssignmentService.assignLoanOfficers(new List<Id>{ next }).get(next), 'A has 3 open, B has 1');
    }

    @IsTest
    static void closedStatuses_notCounted() {
        User a = loanOfficer();
        User b = loanOfficer();
        pool(new List<User>{ a, b });
        insert new List<Loan_Application__c>{
            app(a.Id, 'Submitted'),
            app(b.Id, 'Draft'), app(b.Id, 'Approved'), app(b.Id, 'Rejected'), app(b.Id, 'Withdrawn'),
            app(b.Id, 'Offer Accepted'), app(b.Id, 'Offer Declined'), app(b.Id, 'Expired')
        };
        Id next = fakeId(Loan_Application__c.SObjectType, 1);
        Assert.areEqual(b.Id, OwnerAssignmentService.assignLoanOfficers(new List<Id>{ next }).get(next), 'B has 7 records but none open; A has 1 open');
    }

    @IsTest
    static void tie_goesToLowestUserId() {
        User a = loanOfficer();
        User b = loanOfficer();
        pool(new List<User>{ a, b });
        Id next = fakeId(Loan_Application__c.SObjectType, 1);
        Assert.areEqual(lowestId(new List<User>{ a, b }), OwnerAssignmentService.assignLoanOfficers(new List<Id>{ next }).get(next));
    }

    @IsTest
    static void bulk200_splitEvenly_twoQueries_noDml() {
        User a = loanOfficer();
        User b = loanOfficer();
        pool(new List<User>{ a, b });
        List<Id> ids = new List<Id>();
        for (Integer i = 1; i <= 200; i++) {
            ids.add(fakeId(Loan_Application__c.SObjectType, i));
        }
        Test.startTest();
        Integer queries = Limits.getQueries();
        Integer dml = Limits.getDmlStatements();
        Map<Id, Id> picked = OwnerAssignmentService.assignLoanOfficers(ids);
        Integer queriesUsed = Limits.getQueries() - queries;
        Integer dmlUsed = Limits.getDmlStatements() - dml;
        Test.stopTest();

        Map<Id, Integer> perOfficer = new Map<Id, Integer>{ a.Id => 0, b.Id => 0 };
        for (Id userId : picked.values()) {
            perOfficer.put(userId, perOfficer.get(userId) + 1);
        }
        Assert.areEqual(100, perOfficer.get(a.Id));
        Assert.areEqual(100, perOfficer.get(b.Id));
        Assert.areEqual(2, queriesUsed, 'Candidates + one aggregate, whatever the record count');
        Assert.areEqual(0, dmlUsed, 'The calling flow writes the owner');
    }

    @IsTest
    static void inactiveOfficersAndOtherRoles_neverPicked() {
        User active = loanOfficer();
        User inactive = officer(OwnerAssignmentService.LOAN_OFFICER_ROLE, null, false);
        User otherRole = operationsOfficer();
        User me = [SELECT Id FROM User WHERE Id = :UserInfo.getUserId()]; // the admin: not a Loan Officer
        pool(new List<User>{ active, inactive, otherRole, me });
        // Give the active officer some open work, so idle users in the pool would win if they were candidates.
        insert new List<Loan_Application__c>{ app(active.Id, 'Submitted'), app(active.Id, 'Submitted') };
        List<Id> ids = new List<Id>();
        for (Integer i = 1; i <= 10; i++) {
            ids.add(fakeId(Loan_Application__c.SObjectType, i));
        }
        for (Id userId : OwnerAssignmentService.assignLoanOfficers(ids).values()) {
            Assert.areEqual(active.Id, userId);
        }
    }

    // ---------------------------------------------------------------- Operations Officer branch

    @IsTest
    static void loans_fewestPendingAndActive_wins() {
        User o1 = operationsOfficer();
        User o2 = operationsOfficer();
        pool(new List<User>{ o1, o2 });
        List<Loan_Application__c> apps = new List<Loan_Application__c>();
        for (Integer i = 0; i < 5; i++) {
            apps.add(app(UserInfo.getUserId(), 'Offer Accepted'));
        }
        insert apps;
        // o1: Pending Disbursement + Active = 2 open. o2: 1 Active + 2 Closed = 1 open.
        List<String> statuses = new List<String>{ 'Pending Disbursement', 'Active', 'Active', 'Closed', 'Closed' };
        List<Id> owners = new List<Id>{ o1.Id, o1.Id, o2.Id, o2.Id, o2.Id };
        for (Integer i = 0; i < 5; i++) {
            Loan__c l = TestDataFactory.createLoan(apps[i]);
            update new Loan__c(Id = l.Id, Status__c = statuses[i], Assigned_Officer__c = owners[i]);
        }
        Id next = fakeId(Loan__c.SObjectType, 1);
        Assert.areEqual(o2.Id, OwnerAssignmentService.assignOperationsOfficers(new List<Id>{ next }).get(next));
    }

    // ---------------------------------------------------------------- invocable

    @IsTest
    static void invocable_mixedModes_inRequestOrder() {
        User lo = loanOfficer();
        User ops = operationsOfficer();
        pool(new List<User>{ lo, ops });
        List<OwnerAssignmentService.Request> requests = new List<OwnerAssignmentService.Request>{
            request(OwnerAssignmentService.MODE_APPLICATION, fakeId(Loan_Application__c.SObjectType, 1)),
            request(OwnerAssignmentService.MODE_LOAN, fakeId(Loan__c.SObjectType, 1)),
            request(OwnerAssignmentService.MODE_APPLICATION, fakeId(Loan_Application__c.SObjectType, 2))
        };
        List<OwnerAssignmentService.Result> results = OwnerAssignmentService.assign(requests);
        Assert.areEqual(3, results.size());
        Assert.areEqual(lo.Id, results[0].assignedUserId);
        Assert.areEqual(ops.Id, results[1].assignedUserId);
        Assert.areEqual(lo.Id, results[2].assignedUserId);
    }

    @IsTest
    static void invocable_unknownMode_throws() {
        try {
            OwnerAssignmentService.assign(new List<OwnerAssignmentService.Request>{ request('Case', fakeId(Loan__c.SObjectType, 1)) });
            Assert.fail('Unknown mode must throw');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(e.getMessage().contains('Case'), e.getMessage());
        }
    }

    @IsTest
    static void invocable_modeObjectMismatch_throws() {
        try {
            OwnerAssignmentService.assign(
                new List<OwnerAssignmentService.Request>{ request(OwnerAssignmentService.MODE_APPLICATION, fakeId(Loan__c.SObjectType, 1)) }
            );
            Assert.fail('A Loan Id in mode Application must throw');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(e.getMessage().contains('Loan_Application__c'), e.getMessage());
        }
    }

    @IsTest
    static void noCandidate_returnsNull() {
        OwnerAssignmentService.candidatePool = new Set<Id>(); // nobody
        List<OwnerAssignmentService.Result> results = OwnerAssignmentService.assign(
            new List<OwnerAssignmentService.Request>{
                request(OwnerAssignmentService.MODE_APPLICATION, fakeId(Loan_Application__c.SObjectType, 1)),
                request(OwnerAssignmentService.MODE_LOAN, fakeId(Loan__c.SObjectType, 1))
            }
        );
        Assert.isNull(results[0].assignedUserId);
        Assert.isNull(results[1].assignedUserId);
    }

    private static OwnerAssignmentService.Request request(String mode, Id recordId) {
        OwnerAssignmentService.Request r = new OwnerAssignmentService.Request();
        r.mode = mode;
        r.recordId = recordId;
        return r;
    }
}
