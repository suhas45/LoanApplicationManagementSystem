/**
 * LAMS-044, AC-05: with the bureau down after all retries, a user WITHOUT override authority can't approve (no score →
 * the LAMS-031 rule blocks Approved), and a user WITH it can enter a manual score with a reason, after which
 * eligibility runs. Screen flows can't run in Apex, so this covers what the Override Credit Score flow does: its
 * permission check ($Permission = FeatureManagement.checkPermission), its update (in user mode) and Run Eligibility.
 *
 * LAMS_Credit holds both the Credit object access and LAMS_Override_Credit_Check (§11), so the two users get a
 * test-made permission set with the same Loan_Application__c access, and only user B also gets the custom permission.
 */
@IsTest
private class OverrideCreditScoreTest {
    private static final String PLATFORM = 'LAMS Internal Platform User';
    private static final String ACCESS_PS = 'LAMS_Test_Credit_Access';
    private static final String OVERRIDE_PS = 'LAMS_Test_Override';
    private static final String PERMISSION = 'LAMS_Override_Credit_Check';

    @TestSetup
    static void setup() {
        TestDataFactory.createSettings();
        TestDataFactory.createProduct('PL');
        TestDataFactory.createBorrower('ABCDE1239F'); // bureau 503 (LAMS-006)

        System.runAs(new User(Id = UserInfo.getUserId())) {
            PermissionSet access = new PermissionSet(Name = ACCESS_PS, Label = 'LAMS Test Credit Access');
            PermissionSet overridePs = new PermissionSet(Name = OVERRIDE_PS, Label = 'LAMS Test Override');
            insert new List<PermissionSet>{ access, overridePs };
            insert new ObjectPermissions(ParentId = access.Id, SobjectType = 'Loan_Application__c', PermissionsRead = true, PermissionsEdit = true);
            List<FieldPermissions> fields = new List<FieldPermissions>();
            for (String f : new List<String>{ 'Status__c', 'Credit_Score__c', 'Credit_Score_Source__c', 'Override_Reason__c', 'Last_Activity_Date__c' }) {
                fields.add(new FieldPermissions(ParentId = access.Id, SobjectType = 'Loan_Application__c', Field = 'Loan_Application__c.' + f,
                    PermissionsRead = true, PermissionsEdit = true));
            }
            insert fields;
            Id permissionId = [SELECT Id FROM CustomPermission WHERE DeveloperName = :PERMISSION].Id;
            insert new SetupEntityAccess(ParentId = overridePs.Id, SetupEntityId = permissionId);
        }
    }

    // ---------------------------------------------------------------- helpers

    /** A Credit Manager (role) with the Credit object access, and the override permission only if asked. */
    private static User creditManager(Boolean withOverride) {
        User u = TestDataFactory.createUser(PLATFORM, ACCESS_PS);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            update new User(Id = u.Id, UserRoleId = [SELECT Id FROM UserRole WHERE DeveloperName = 'Credit_Manager'].Id);
            if (withOverride) {
                insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :OVERRIDE_PS].Id);
            }
        }
        return u;
    }

    /** Submitted application whose bureau call failed: no score. Owned by the given user so they can edit it. */
    private static Loan_Application__c unscoredApp(Id ownerId) {
        Loan_Product__c pl = [SELECT Id FROM Loan_Product__c WHERE Product_Code__c = 'PL'];
        Contact b = [SELECT Id FROM Contact WHERE PAN__c = 'ABCDE1239F'];
        Loan_Application__c a = TestDataFactory.newApplication(pl, b, 300000, 24, 'Document Review');
        a.OwnerId = ownerId;
        insert a;
        return a;
    }

    private static String errors(Database.SaveResult r) {
        List<String> messages = new List<String>();
        for (Database.Error e : r.getErrors()) {
            messages.add(e.getMessage());
        }
        return String.join(messages, ' | ');
    }

    // ---------------------------------------------------------------- AC-05

    @IsTest
    static void withoutAuthority_cannotOverrideNorApprove() {
        User a = creditManager(false);
        Loan_Application__c app = unscoredApp(a.Id);

        System.runAs(a) {
            Assert.isFalse(FeatureManagement.checkPermission(PERMISSION), 'The flow ends at Not allowed');
            Database.SaveResult r = Database.update(new Loan_Application__c(Id = app.Id, Status__c = 'Approved'), false, AccessLevel.USER_MODE);
            Assert.isFalse(r.isSuccess());
            Assert.isTrue(errors(r).contains('without a credit score'), 'LAMS-031 rule blocks Approved: ' + errors(r));
        }
        Loan_Application__c after = [SELECT Status__c, Credit_Score__c FROM Loan_Application__c WHERE Id = :app.Id];
        Assert.areEqual('Document Review', after.Status__c);
        Assert.isNull(after.Credit_Score__c);
    }

    @IsTest
    static void withAuthority_manualScoreThenEligibility() {
        User b = creditManager(true);
        Loan_Application__c app = unscoredApp(b.Id);

        Test.startTest();
        System.runAs(b) {
            Assert.isTrue(FeatureManagement.checkPermission(PERMISSION), 'The flow goes on to the score screen');
            // What Save_Manual_Score does (screen flow, user context).
            Database.SaveResult r = Database.update(new Loan_Application__c(
                Id = app.Id,
                Credit_Score__c = 705,
                Credit_Score_Source__c = 'Manual Override',
                Override_Reason__c = 'Bureau unavailable after 3 retries; score from the borrower\'s bureau report dated today',
                Last_Activity_Date__c = System.now()
            ), false, AccessLevel.USER_MODE);
            Assert.isTrue(r.isSuccess(), errors(r));

            // What Run_Eligibility does.
            EligibilityService.Request req = new EligibilityService.Request();
            req.applicationId = app.Id;
            List<EligibilityService.Result> results = EligibilityService.run(new List<EligibilityService.Request>{ req });
            Assert.areEqual('Pass', results[0].eligibilityResult, results[0].eligibilityNotes);
        }
        Test.stopTest();

        Loan_Application__c after = [
            SELECT Credit_Score__c, Credit_Score_Source__c, Override_Reason__c, Eligibility_Result__c, Eligibility_Run_Date__c
            FROM Loan_Application__c
            WHERE Id = :app.Id
        ];
        Assert.areEqual(705, after.Credit_Score__c);
        Assert.areEqual('Manual Override', after.Credit_Score_Source__c);
        Assert.isNotNull(after.Override_Reason__c);
        Assert.areEqual('Pass', after.Eligibility_Result__c);
        Assert.isNotNull(after.Eligibility_Run_Date__c);
    }

    @IsTest
    static void manualOverride_needsAReason() {
        User b = creditManager(true);
        Loan_Application__c app = unscoredApp(b.Id);
        System.runAs(b) {
            Database.SaveResult r = Database.update(new Loan_Application__c(
                Id = app.Id, Credit_Score__c = 705, Credit_Score_Source__c = 'Manual Override'
            ), false, AccessLevel.USER_MODE);
            Assert.isFalse(r.isSuccess(), 'Blank reason can not be saved');
            Assert.isTrue(errors(r).contains('override reason'), errors(r));
        }
    }
}
