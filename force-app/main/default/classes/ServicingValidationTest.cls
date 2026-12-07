/**
 * LAMS-033: a failing and a passing save for each of the 5 document, instalment and payment rules (LAMS-032).
 * The waiver permission rule is tested as real LAMS users on the Platform licence: Operations (no LAMS_Waive_Late_Fee)
 * and a Credit Manager (holds it through LAMS_Credit). The loan's owner is set to the runAs user, so record access
 * can't be the reason a save fails: only the rule is tested.
 */
@IsTest
private class ServicingValidationTest {
    private static final String PLATFORM = 'LAMS Internal Platform User';
    private static final String OPS_GROUP = 'LAMS_Operations_Group';
    private static final String CM_GROUP = 'LAMS_Credit_Manager_Group';
    private static final String OPS_EDITOR = 'Ops Instalment Editor';

    @TestSetup
    static void setup() {
        TestDataFactory.createUser(PLATFORM, OPS_GROUP);
        TestDataFactory.createUser(PLATFORM, CM_GROUP);
        // Operations can only READ instalments (LAMS-024), so their waiver attempt is stopped by object access before
        // the rule runs. To test the rule itself we need a user who CAN edit instalments but lacks LAMS_Waive_Late_Fee:
        // a second Operations user with a test-only set granting instalment edit.
        User opsEditor = TestDataFactory.createUser(PLATFORM, OPS_GROUP);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            opsEditor.LastName = OPS_EDITOR;
            update opsEditor;
            PermissionSet ps = new PermissionSet(Name = 'LAMS_Test_Instalment_Edit', Label = 'LAMS Test Instalment Edit');
            insert ps;
            // Instalment access depends on Read on its master, Loan__c.
            insert new List<ObjectPermissions>{
                new ObjectPermissions(ParentId = ps.Id, SobjectType = 'Loan__c', PermissionsRead = true),
                new ObjectPermissions(ParentId = ps.Id, SobjectType = 'EMI_Instalment__c', PermissionsRead = true, PermissionsCreate = true, PermissionsEdit = true)
            };
            insert new List<FieldPermissions>{
                new FieldPermissions(ParentId = ps.Id, SobjectType = 'EMI_Instalment__c', Field = 'EMI_Instalment__c.Late_Fee_Waived__c', PermissionsRead = true, PermissionsEdit = true),
                new FieldPermissions(ParentId = ps.Id, SobjectType = 'EMI_Instalment__c', Field = 'EMI_Instalment__c.Waiver_Reason__c', PermissionsRead = true, PermissionsEdit = true),
                new FieldPermissions(ParentId = ps.Id, SobjectType = 'EMI_Instalment__c', Field = 'EMI_Instalment__c.EMI_Amount__c', PermissionsRead = true, PermissionsEdit = true)
            };
            insert new PermissionSetAssignment(AssigneeId = opsEditor.Id, PermissionSetId = ps.Id);
        }
        TestDataFactory.createSettings();
        Loan_Product__c pl = TestDataFactory.createProduct('PL');
        Contact b = TestDataFactory.createBorrower('ABCDE1234F');
        Loan_Application__c a = TestDataFactory.newApplication(pl, b, 300000, 24, 'Offer Accepted');
        a.Credit_Score__c = 790;
        a.Eligibility_Result__c = 'Pass';
        a.Approved_Amount__c = 300000;
        insert a;
        Loan__c loan = TestDataFactory.createLoan(a);
        insert TestDataFactory.newInstalment(loan, 1);
    }

    private static Loan_Application__c app() {
        return [SELECT Id FROM Loan_Application__c LIMIT 1];
    }

    private static Loan__c loan() {
        return [SELECT Id FROM Loan__c LIMIT 1];
    }

    private static EMI_Instalment__c instalment() {
        return [SELECT Id FROM EMI_Instalment__c LIMIT 1];
    }

    /** The user with this last name, owning the loan so record access is never the reason a save fails. */
    private static User ownerOfLoan(String lastName) {
        for (PermissionSetGroup g : [SELECT Id FROM PermissionSetGroup WHERE DeveloperName IN (:OPS_GROUP, :CM_GROUP)]) {
            Test.calculatePermissionSetGroup(g.Id);
        }
        User u = [SELECT Id FROM User WHERE LastName = :lastName AND Username LIKE '%@lams-test.example.com' LIMIT 1];
        update new Loan__c(Id = loan().Id, OwnerId = u.Id);
        return u;
    }

    private static void assertBlocked(Database.SaveResult sr, String label) {
        Assert.isFalse(sr.isSuccess(), 'The rule should block the save');
        Assert.areEqual(1, sr.getErrors().size(), 'Only this rule should fire: ' + sr.getErrors());
        Assert.areEqual(label, sr.getErrors()[0].getMessage());
    }

    private static void assertSaved(Database.SaveResult sr) {
        Assert.isTrue(sr.isSuccess(), 'The save should pass: ' + sr.getErrors());
    }

    // ---------------------------------------------------------------- AD_Rejection_Reason_Required

    @IsTest
    static void docRejectionReasonRequired_fails() {
        Application_Document__c d = TestDataFactory.createDocument(app(), true, 'Uploaded');
        // Update only the changed fields: the master-detail field isn't updatable (no reparenting).
        Application_Document__c change = new Application_Document__c(Id = d.Id, Status__c = 'Rejected');
        assertBlocked(Database.update(change, false), System.Label.LAMS_VR_Doc_Rejection_Reason_Required);
    }

    @IsTest
    static void docRejectionReasonRequired_passes() {
        Application_Document__c d = TestDataFactory.createDocument(app(), true, 'Uploaded');
        Application_Document__c change = new Application_Document__c(
            Id = d.Id,
            Status__c = 'Rejected',
            Rejection_Reason__c = 'Photo is blurred; upload a clearer copy'
        );
        assertSaved(Database.update(change, false));
    }

    // ---------------------------------------------------------------- EMI_Waiver_Reason_Required

    @IsTest
    static void waiverReasonRequired_fails() {
        User cm = ownerOfLoan(CM_GROUP);
        System.runAs(cm) {
            EMI_Instalment__c e = new EMI_Instalment__c(Id = instalment().Id, Late_Fee_Waived__c = true);
            assertBlocked(Database.update(e, false), System.Label.LAMS_VR_Waiver_Reason_Required);
        }
    }

    @IsTest
    static void waiverReasonRequired_passes() {
        User cm = ownerOfLoan(CM_GROUP);
        System.runAs(cm) {
            EMI_Instalment__c e = new EMI_Instalment__c(Id = instalment().Id, Late_Fee_Waived__c = true, Waiver_Reason__c = 'First delay; hospital stay');
            assertSaved(Database.update(e, false));
        }
    }

    // ---------------------------------------------------------------- EMI_Waiver_Needs_Permission

    @IsTest
    static void operationsCannotEditInstalments() {
        // The first layer: plain Operations can only read instalments, so the save fails before any rule runs.
        User ops = ownerOfLoan(OPS_GROUP);
        System.runAs(ops) {
            EMI_Instalment__c e = new EMI_Instalment__c(Id = instalment().Id, Late_Fee_Waived__c = true, Waiver_Reason__c = 'Customer asked');
            Assert.isFalse(Database.update(e, false).isSuccess(), 'Operations have no edit on instalments');
        }
    }

    @IsTest
    static void waiverNeedsPermission_fails() {
        // The rule itself: this user can edit instalments but lacks LAMS_Waive_Late_Fee.
        User ops = ownerOfLoan(OPS_EDITOR);
        System.runAs(ops) {
            Assert.isFalse(FeatureManagement.checkPermission('LAMS_Waive_Late_Fee'), 'Operations must not hold the waiver right');
            EMI_Instalment__c e = new EMI_Instalment__c(Id = instalment().Id, Late_Fee_Waived__c = true, Waiver_Reason__c = 'Customer asked');
            assertBlocked(Database.update(e, false), System.Label.LAMS_VR_Waiver_Not_Permitted);
        }
    }

    @IsTest
    static void waiverNeedsPermission_failsOnInsert() {
        // ISCHANGED is false on insert; the rule's ISNEW() half stops a record created already waived.
        User ops = ownerOfLoan(OPS_EDITOR);
        System.runAs(ops) {
            EMI_Instalment__c e = TestDataFactory.newInstalment(loan(), 2);
            e.Late_Fee_Waived__c = true;
            e.Waiver_Reason__c = 'Customer asked';
            assertBlocked(Database.insert(e, false), System.Label.LAMS_VR_Waiver_Not_Permitted);
        }
    }

    @IsTest
    static void waiverNeedsPermission_passes() {
        User cm = ownerOfLoan(CM_GROUP);
        System.runAs(cm) {
            Assert.isTrue(FeatureManagement.checkPermission('LAMS_Waive_Late_Fee'), 'The Credit Manager holds the waiver right');
            EMI_Instalment__c e = new EMI_Instalment__c(Id = instalment().Id, Late_Fee_Waived__c = true, Waiver_Reason__c = 'Customer asked');
            assertSaved(Database.update(e, false));
        }
    }

    // ---------------------------------------------------------------- PAY_Amount_Positive

    @IsTest
    static void paymentAmountPositive_fails() {
        assertBlocked(Database.insert(TestDataFactory.newPayment(loan(), 0, 'PAY-ZERO'), false), System.Label.LAMS_VR_Payment_Amount_Positive);
        assertBlocked(Database.insert(TestDataFactory.newPayment(loan(), -100, 'PAY-NEG'), false), System.Label.LAMS_VR_Payment_Amount_Positive);
    }

    @IsTest
    static void paymentAmountPositive_passes() {
        assertSaved(Database.insert(TestDataFactory.newPayment(loan(), 8979, 'PAY-OK'), false));
    }

    // ---------------------------------------------------------------- PAY_Locked_After_Insert

    @IsTest
    static void paymentLockedAfterInsert_fails() {
        Payment__c p = TestDataFactory.newPayment(loan(), 8979, 'PAY-LOCK');
        insert p;
        List<Payment__c> edits = new List<Payment__c>{
            new Payment__c(Id = p.Id, Amount__c = 9000),
            new Payment__c(Id = p.Id, Reference__c = 'PAY-LOCK-2'),
            new Payment__c(Id = p.Id, Payment_Date__c = Date.today().addDays(-1)),
            new Payment__c(Id = p.Id, Mode__c = 'Cash')
        };
        for (Payment__c edit : edits) {
            assertBlocked(Database.update(edit, false), System.Label.LAMS_VR_Payment_Locked);
        }
    }

    @IsTest
    static void paymentLockedAfterInsert_passes() {
        Payment__c p = TestDataFactory.newPayment(loan(), 8979, 'PAY-REV');
        insert p;
        // Re-sending the same payment (an upsert on Reference__c with unchanged values) passes (AC-10).
        Database.UpsertResult again = Database.upsert(TestDataFactory.newPayment(loan(), 8979, 'PAY-REV'), Payment__c.Reference__c, false);
        Assert.isTrue(again.isSuccess() && !again.isCreated(), 'Same values: an update that changes nothing');
        // A reversal only changes Status and Reversal_Reason, which stay editable.
        assertSaved(Database.update(new Payment__c(Id = p.Id, Status__c = 'Reversed', Reversal_Reason__c = 'Bounced at bank'), false));
    }
}
