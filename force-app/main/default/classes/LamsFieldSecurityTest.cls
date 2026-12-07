/**
 * LAMS-027: field-level security, encryption and sharing as real LAMS users see them (BR-70, BR-71, BR-72, AC-14).
 * Users get the real profile, role and permission set group, so the test checks the deployed security model,
 * not a copy of it. `without sharing` lets the masking test read the loan regardless of record access:
 * masking depends only on the user's View Encrypted Data permission.
 */
@IsTest
private without sharing class LamsFieldSecurityTest {

    private static final String PAYOUT = '123456789012';

    @TestSetup
    static void setup() {
        // Users, roles and permission set assignments are setup objects: keep them apart from the data (mixed DML).
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Profile p = [SELECT Id FROM Profile WHERE Name = 'LAMS Internal User'];
            Map<String, Id> roles = new Map<String, Id>();
            for (UserRole r : [SELECT Id, DeveloperName FROM UserRole WHERE DeveloperName IN ('Operations_Officer', 'Loan_Officer')]) {
                roles.put(r.DeveloperName, r.Id);
            }
            String stamp = String.valueOf(Datetime.now().getTime());
            User ops = newUser('Ops', p.Id, roles.get('Operations_Officer'), stamp);
            User lo = newUser('Officer', p.Id, roles.get('Loan_Officer'), stamp);
            insert new List<User>{ ops, lo };

            Map<String, Id> groups = new Map<String, Id>();
            for (PermissionSetGroup g : [SELECT Id, DeveloperName FROM PermissionSetGroup
                                         WHERE DeveloperName IN ('LAMS_Operations_Group', 'LAMS_Loan_Officer_Group')]) {
                groups.put(g.DeveloperName, g.Id);
            }
            insert new List<PermissionSetAssignment>{
                new PermissionSetAssignment(AssigneeId = ops.Id, PermissionSetGroupId = groups.get('LAMS_Operations_Group')),
                new PermissionSetAssignment(AssigneeId = lo.Id, PermissionSetGroupId = groups.get('LAMS_Loan_Officer_Group'))
            };
        }

        // Data, owned by the running admin
        Account acc = new Account(Name = 'Security Test Borrower');
        insert acc;
        Contact borrower = new Contact(LastName = 'Borrower', AccountId = acc.Id, PAN__c = 'ABCDE1234F', Monthly_Income__c = 80000);
        insert borrower;
        Loan_Product__c product = new Loan_Product__c(Name = 'Test PL', Product_Code__c = 'ZZ', Interest_Rate__c = 12,
            Processing_Fee__c = 1, Late_Fee__c = 2, Min_Amount__c = 50000, Max_Amount__c = 1000000, Min_Tenure__c = 6,
            Max_Tenure__c = 60, Min_Credit_Score__c = 700, Min_Monthly_Income__c = 25000, Max_EMI_To_Income__c = 50,
            Max_Age_At_Maturity__c = 60);
        insert product;
        Loan_Application__c app = new Loan_Application__c(Borrower__c = borrower.Id, Loan_Product__c = product.Id,
            Amount__c = 100000, Tenure__c = 12, Status__c = 'Draft', Credit_Score__c = 760);
        insert app;
        Loan__c loan = new Loan__c(Loan_Application__c = app.Id, Borrower__c = borrower.Id, Loan_Product__c = product.Id,
            Application_Key__c = String.valueOf(app.Id), Principal__c = 100000, Payout_Account__c = PAYOUT);
        insert loan;
        // Loan__c is Private and System.runAs enforces record sharing (even in a without-sharing class), so share
        // the loan with both users, the way LAMS-054 will share loans in Apex.
        List<Loan__Share> shares = new List<Loan__Share>();
        for (User u : [SELECT Id FROM User WHERE Username LIKE '%@lams-test.example.com']) {
            shares.add(new Loan__Share(ParentId = loan.Id, UserOrGroupId = u.Id, AccessLevel = 'Read', RowCause = Schema.Loan__Share.RowCause.Manual));
        }
        insert shares;
    }

    private static User newUser(String name, Id profileId, Id roleId, String stamp) {
        return new User(LastName = name, Alias = name.left(8), Email = name.toLowerCase() + '@example.com',
            Username = name.toLowerCase() + '.' + stamp + '@lams-test.example.com', ProfileId = profileId, UserRoleId = roleId,
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_IN', TimeZoneSidKey = 'Asia/Kolkata');
    }

    /** Group permissions are calculated asynchronously; tests must force it before System.runAs. */
    private static User userNamed(String lastName) {
        for (PermissionSetGroup g : [SELECT Id FROM PermissionSetGroup WHERE DeveloperName IN ('LAMS_Operations_Group', 'LAMS_Loan_Officer_Group')]) {
            Test.calculatePermissionSetGroup(g.Id);
        }
        return [SELECT Id FROM User WHERE LastName = :lastName AND Username LIKE '%@lams-test.example.com' LIMIT 1];
    }

    // Every field Operations must not see (BR-71), including the derived ones that would leak the same data.
    private static Map<String, Schema.DescribeFieldResult> sensitiveFields() {
        return new Map<String, Schema.DescribeFieldResult>{
            'Contact.PAN__c' => Contact.PAN__c.getDescribe(),
            'Contact.Monthly_Income__c' => Contact.Monthly_Income__c.getDescribe(),
            'Loan_Application__c.Credit_Score__c' => Loan_Application__c.Credit_Score__c.getDescribe(),
            'Loan_Application__c.Risk_Grade__c' => Loan_Application__c.Risk_Grade__c.getDescribe(),
            'Loan_Application__c.EMI_To_Income__c' => Loan_Application__c.EMI_To_Income__c.getDescribe(),
            'Loan_Application__c.Eligibility_Notes__c' => Loan_Application__c.Eligibility_Notes__c.getDescribe()
        };
    }

    @IsTest
    static void operationsCannotReadSensitiveFields() {
        System.runAs(userNamed('Ops')) {
            for (String f : sensitiveFields().keySet()) {
                Assert.isFalse(sensitiveFields().get(f).isAccessible(), f + ' must be hidden from Operations');
            }
            Assert.isTrue(Loan__c.Payout_Account__c.getDescribe().isAccessible(), 'Operations need the payout account to disburse');
            try {
                List<Contact> c = [SELECT PAN__c FROM Contact WITH USER_MODE];
                Assert.fail('A USER_MODE query on PAN__c must fail for Operations');
            } catch (QueryException e) {
                Assert.isTrue(e.getMessage().contains('PAN__c'), e.getMessage());
            }
        }
    }

    @IsTest
    static void loanOfficerCanReadSensitiveFields() {
        System.runAs(userNamed('Officer')) {
            for (String f : sensitiveFields().keySet()) {
                Assert.isTrue(sensitiveFields().get(f).isAccessible(), f + ' must be readable by a Loan Officer');
            }
            Assert.isTrue(Contact.PAN__c.getDescribe().isUpdateable(), 'Loan Officers capture PAN');
            Assert.isFalse(Loan_Application__c.Credit_Score__c.getDescribe().isUpdateable(), 'Only Credit edits the score (BR-15)');
            Assert.isFalse(Loan__c.Payout_Account__c.getDescribe().isAccessible(), 'The payout account is for Operations only');
        }
    }

    @IsTest
    static void onlyOperationsViewsEncrypted() {
        Set<String> holders = new Set<String>();
        for (PermissionSet p : [SELECT Name FROM PermissionSet WHERE Name LIKE 'LAMS%' AND PermissionsViewEncryptedData = true AND IsOwnedByProfile = false AND PermissionSetGroupId = null]) {
            holders.add(p.Name);
        }
        Assert.areEqual(new Set<String>{ 'LAMS_Operations' }, holders);
    }

    @IsTest
    static void payoutAccountMaskedWithoutViewEncryptedData() {
        // Same record, three users (BR-72): the value Apex gets back depends on View Encrypted Data.
        System.runAs(userNamed('Ops')) {
            Assert.areEqual(PAYOUT, [SELECT Payout_Account__c FROM Loan__c LIMIT 1].Payout_Account__c, 'Operations see the full number');
        }
        // A Loan Officer has no field access at all (LAMS-027 matrix): even a plain query on the field fails.
        System.runAs(userNamed('Officer')) {
            try {
                String v = [SELECT Payout_Account__c FROM Loan__c LIMIT 1].Payout_Account__c;
                Assert.fail('A Loan Officer must not be able to query the payout account');
            } catch (QueryException e) {
                Assert.isTrue(e.getMessage().contains('Payout_Account__c'), e.getMessage());
            }
        }
        // The running admin can see the field but has no View Encrypted Data (no LAMS profile or set gives it):
        // they get the mask. Guarded, in case an admin is ever given the permission.
        Boolean adminCanDecrypt = [SELECT COUNT() FROM PermissionSetAssignment
                                   WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSet.PermissionsViewEncryptedData = true] > 0;
        if (!adminCanDecrypt) {
            Assert.areEqual('XXXXXXXX9012', [SELECT Payout_Account__c FROM Loan__c LIMIT 1].Payout_Account__c, 'Without View Encrypted Data the value is masked');
        }
    }

    @IsTest
    static void operationsCannotSeeDraftApplications() {
        // Private OWD (LAMS-026): an application Operations don't own, and that isn't approved, is invisible.
        // The other half, "an Approved application becomes readable", can't be tested in Apex: criteria-rule shares
        // are written after commit, and a test never commits. It is checked with scripts/apex/check-sharing.apex
        // and by logging in as the Operations Officer (LAMS-029).
        System.runAs(userNamed('Ops')) {
            Assert.areEqual(0, [SELECT COUNT() FROM Loan_Application__c], 'A Draft application is invisible to Operations');
        }
    }
}
