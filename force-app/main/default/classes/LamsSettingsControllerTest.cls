/**
 * LAMS-030: LamsSettingsController as real LAMS users (BR-74, BR-79). Users are non-admins on LAMS Internal User:
 *  - Head: LAMS_Policy_Admin + a test-only set with Customize Application (needed to write a custom setting),
 *  - PolicyOnly: LAMS_Policy_Admin only, which can read but not save,
 *  - Manager: LAMS_Credit_Manager_Group, which doesn't include LAMS_Policy_Admin and is blocked.
 */
@IsTest
private class LamsSettingsControllerTest {
    private static final String DOMAIN = '@lams-settings-test.example.com';

    @TestSetup
    static void setup() {
        // Users and assignments are setup objects: keep them apart from the settings row (mixed DML).
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Profile p = [SELECT Id FROM Profile WHERE Name = 'LAMS Internal User'];
            String stamp = String.valueOf(Datetime.now().getTime());
            User head = newUser('Head', p.Id, stamp);
            User policyOnly = newUser('PolicyOnly', p.Id, stamp);
            User manager = newUser('Manager', p.Id, stamp);
            insert new List<User>{ head, policyOnly, manager };
            // Writing a custom setting needs Customize Application when "Restrict access to custom settings" is on
            // (LAMS-030 finding). Test-only set; Customize Application depends on the other four permissions.
            PermissionSet customize = new PermissionSet(
                Name = 'LAMS_Test_Customize_App',
                Label = 'LAMS Test Customize App',
                PermissionsCustomizeApplication = true,
                PermissionsManageCustomPermissions = true,
                PermissionsManageTranslation = true,
                PermissionsViewSetup = true,
                PermissionsViewRoles = true
            );
            insert customize;
            Id policyAdmin = [SELECT Id FROM PermissionSet WHERE Name = 'LAMS_Policy_Admin'].Id;
            insert new List<PermissionSetAssignment>{
                new PermissionSetAssignment(AssigneeId = head.Id, PermissionSetId = policyAdmin),
                new PermissionSetAssignment(AssigneeId = head.Id, PermissionSetId = customize.Id),
                new PermissionSetAssignment(AssigneeId = policyOnly.Id, PermissionSetId = policyAdmin),
                new PermissionSetAssignment(
                    AssigneeId = manager.Id,
                    PermissionSetGroupId = [SELECT Id FROM PermissionSetGroup WHERE DeveloperName = 'LAMS_Credit_Manager_Group'].Id
                )
            };
        }
        insert new LAMS_Settings__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Auto_Approve_Enabled__c = false,
            Bureau_Mock_Mode__c = true,
            Auto_Approve_Max_Amount__c = 500000,
            Second_Approval_Threshold__c = 2500000,
            Offer_Validity_Days__c = 15,
            Application_Expiry_Days__c = 30,
            KYC_Reuse_Months__c = 12,
            Refer_Score_Tolerance__c = 20,
            Refer_Ratio_Tolerance__c = 5,
            Approval_Reminder_Days__c = 2,
            Callback_Rate_Limit__c = 3
        );
    }

    private static User newUser(String name, Id profileId, String stamp) {
        return new User(
            LastName = name,
            Alias = name.left(8),
            Email = name.toLowerCase() + '@example.com',
            Username = name.toLowerCase() + '.' + stamp + DOMAIN,
            ProfileId = profileId,
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_IN',
            TimeZoneSidKey = 'Asia/Kolkata'
        );
    }

    private static User user(String lastName) {
        // Group permissions are calculated asynchronously; force it before System.runAs.
        Test.calculatePermissionSetGroup([SELECT Id FROM PermissionSetGroup WHERE DeveloperName = 'LAMS_Credit_Manager_Group'].Id);
        return [SELECT Id FROM User WHERE LastName = :lastName AND Username LIKE :('%' + DOMAIN) LIMIT 1];
    }

    private static LAMS_Settings__c stored() {
        return [
            SELECT Id, SetupOwnerId, Auto_Approve_Enabled__c, Offer_Validity_Days__c, Auto_Approve_Max_Amount__c
            FROM LAMS_Settings__c
            WHERE SetupOwnerId = :UserInfo.getOrganizationId()
        ];
    }

    private static Map<String, LamsSettingsController.SettingField> byName(List<LamsSettingsController.SettingField> fields) {
        Map<String, LamsSettingsController.SettingField> m = new Map<String, LamsSettingsController.SettingField>();
        for (LamsSettingsController.SettingField f : fields) {
            m.put(f.apiName, f);
        }
        return m;
    }

    /** Runs a save that must be rejected and returns the error message. */
    private static String rejected(Map<String, Object> changes) {
        try {
            LamsSettingsController.saveSettings(changes);
            Assert.fail('Expected the save to be rejected: ' + changes);
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
        return null;
    }

    @IsTest
    static void creditHeadReadsSettings() {
        List<LamsSettingsController.SettingField> fields;
        System.runAs(user('Head')) {
            fields = LamsSettingsController.getSettings();
        }
        Assert.areEqual(22, fields.size(), 'All 22 LAMS settings');
        Integer switches = 0;
        for (Integer i = 0; i < fields.size(); i++) {
            if (fields[i].type == 'BOOLEAN') {
                Assert.areEqual(i, switches, 'Switches come before thresholds');
                switches++;
            }
            Assert.isNotNull(fields[i].helpText, fields[i].apiName + ' has help text');
        }
        Assert.areEqual(13, switches, '13 switches, 9 thresholds');
        Assert.isTrue(fields[0].label.compareTo(fields[1].label) < 0, 'Sorted by label');

        Map<String, LamsSettingsController.SettingField> m = byName(fields);
        Assert.areEqual(15, m.get('Offer_Validity_Days__c').value);
        Assert.areEqual(true, m.get('Bureau_Mock_Mode__c').value);
        Assert.areEqual('CURRENCY', m.get('Auto_Approve_Max_Amount__c').type);
        Assert.areEqual('PERCENT', m.get('Refer_Ratio_Tolerance__c').type);
        Assert.areEqual('DOUBLE', m.get('Callback_Rate_Limit__c').type);
    }

    @IsTest
    static void creditHeadTogglesOnAndOff() {
        System.runAs(user('Head')) {
            List<LamsSettingsController.SettingField> result = LamsSettingsController.saveSettings(
                new Map<String, Object>{ 'Auto_Approve_Enabled__c' => true }
            );
            Assert.areEqual(true, stored().Auto_Approve_Enabled__c);
            Assert.isTrue(FeatureToggle.isAutoApproveEnabled(), 'FeatureToggle sees the new value in the same transaction');
            Assert.areEqual(true, byName(result).get('Auto_Approve_Enabled__c').value, 'The page re-renders from the saved row');

            LamsSettingsController.saveSettings(new Map<String, Object>{ 'Auto_Approve_Enabled__c' => false });
            Assert.areEqual(false, stored().Auto_Approve_Enabled__c);
            Assert.isFalse(FeatureToggle.isAutoApproveEnabled());
        }
    }

    @IsTest
    static void creditHeadUpdatesThreshold() {
        System.runAs(user('Head')) {
            // The LWC sends numbers; a string from a form field is accepted too.
            LamsSettingsController.saveSettings(
                new Map<String, Object>{ 'Offer_Validity_Days__c' => 10, 'Auto_Approve_Max_Amount__c' => '750000.50' }
            );
        }
        Assert.areEqual(10, stored().Offer_Validity_Days__c);
        Assert.areEqual(750000.50, stored().Auto_Approve_Max_Amount__c);
        Assert.areEqual(10, FeatureToggle.offerValidityDays());
    }

    @IsTest
    static void createsOrgDefaultWhenMissing() {
        delete [SELECT Id FROM LAMS_Settings__c];
        System.runAs(user('Head')) {
            LamsSettingsController.saveSettings(new Map<String, Object>{ 'Offer_Validity_Days__c' => 7 });
        }
        LAMS_Settings__c row = stored();
        Assert.areEqual(UserInfo.getOrganizationId(), row.SetupOwnerId, 'The org-default row');
        Assert.areEqual(7, row.Offer_Validity_Days__c);
    }

    @IsTest
    static void userWithoutPermissionIsBlocked() {
        System.runAs(user('Manager')) {
            try {
                LamsSettingsController.getSettings();
                Assert.fail('A Credit Manager must not read the settings page');
            } catch (AuraHandledException e) {
                Assert.areEqual(System.Label.LAMS_Settings_No_Permission, e.getMessage());
            }
            Assert.areEqual(
                System.Label.LAMS_Settings_No_Permission,
                rejected(new Map<String, Object>{ 'Auto_Approve_Enabled__c' => true })
            );
        }
        Assert.areEqual(false, stored().Auto_Approve_Enabled__c, 'Row unchanged');
    }

    @IsTest
    static void customPermissionAloneCanReadButNotSave() {
        // The platform limit behind the design: LAMS_Manage_Settings opens the page, but the write needs
        // Customize Application. The user gets the no-permission message, not a raw DML error.
        System.runAs(user('PolicyOnly')) {
            Assert.areEqual(22, LamsSettingsController.getSettings().size(), 'The custom permission is enough to read');
            Assert.areEqual(
                System.Label.LAMS_Settings_No_Permission,
                rejected(new Map<String, Object>{ 'Auto_Approve_Enabled__c' => true })
            );
        }
        Assert.areEqual(false, stored().Auto_Approve_Enabled__c, 'Row unchanged');
    }

    @IsTest
    static void unknownFieldRejected() {
        System.runAs(user('Head')) {
            for (String key : new List<String>{ 'Name', 'Foo__c', 'SetupOwnerId' }) {
                Assert.areEqual(System.Label.LAMS_Settings_Invalid_Value, rejected(new Map<String, Object>{ key => 'x' }), key);
            }
        }
    }

    @IsTest
    static void negativeNumberRejected() {
        System.runAs(user('Head')) {
            Assert.areEqual(
                System.Label.LAMS_Settings_Invalid_Value,
                rejected(new Map<String, Object>{ 'Auto_Approve_Max_Amount__c' => -1 })
            );
        }
        Assert.areEqual(500000, stored().Auto_Approve_Max_Amount__c, 'Row unchanged');
    }

    @IsTest
    static void otherBadValuesRejected() {
        System.runAs(user('Head')) {
            List<Map<String, Object>> bad = new List<Map<String, Object>>{
                new Map<String, Object>{ 'Auto_Approve_Enabled__c' => 'yes' }, // a switch needs a Boolean
                new Map<String, Object>{ 'Offer_Validity_Days__c' => 'abc' }, // not a number
                new Map<String, Object>{ 'Offer_Validity_Days__c' => null }, // thresholds can't be blank (NFR-09)
                new Map<String, Object>{ 'Offer_Validity_Days__c' => 10.5 }, // whole days only
                new Map<String, Object>{ 'Offer_Validity_Days__c' => 1000 } // Number(3, 0) holds at most 999
            };
            for (Map<String, Object> changes : bad) {
                Assert.areEqual(System.Label.LAMS_Settings_Invalid_Value, rejected(changes), String.valueOf(changes));
            }
            // One bad value saves nothing, not even the good one beside it.
            rejected(new Map<String, Object>{ 'Auto_Approve_Enabled__c' => true, 'Offer_Validity_Days__c' => -5 });
        }
        Assert.areEqual(false, stored().Auto_Approve_Enabled__c);
        Assert.areEqual(15, stored().Offer_Validity_Days__c);
    }
}
