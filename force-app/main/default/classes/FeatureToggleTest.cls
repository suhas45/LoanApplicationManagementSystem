@IsTest
private class FeatureToggleTest {
    // Custom setting data is invisible to tests: each test inserts the rows it needs (NFR-10).

    private static LAMS_Settings__c orgRow(Boolean switchesOn) {
        LAMS_Settings__c s = new LAMS_Settings__c(SetupOwnerId = UserInfo.getOrganizationId());
        for (String f : new List<String>{
            'Auto_Approve_Enabled__c', 'Secured_Review_Enabled__c', 'Bureau_Mock_Mode__c', 'KYC_Mock_Mode__c', 'Payout_Mock_Mode__c',
            'SMS_Enabled__c', 'Partner_API_Enabled__c', 'Event_Publishing_Enabled__c', 'Core_Banking_Sync_Enabled__c',
            'Late_Fees_Enabled__c', 'Portal_Enabled__c', 'Data_Cloud_Enabled__c' }) {
            s.put(f, switchesOn);
        }
        return s;
    }

    private static LAMS_Settings__c withThresholds(LAMS_Settings__c s) {
        s.Auto_Approve_Max_Amount__c = 500000;
        s.Second_Approval_Threshold__c = 2500000;
        s.Offer_Validity_Days__c = 15;
        s.Application_Expiry_Days__c = 30;
        s.KYC_Reuse_Months__c = 12;
        s.Refer_Score_Tolerance__c = 20;
        s.Refer_Ratio_Tolerance__c = 5;
        s.Approval_Reminder_Days__c = 2;
        s.Callback_Rate_Limit__c = 3;
        return s;
    }

    private static void save(LAMS_Settings__c s) {
        insert s;
        FeatureToggle.reset();
    }

    /** Users are setup objects: create them in their own runAs block to avoid mixed DML with the settings rows. */
    private static List<User> makeUsers(Integer count) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        String stamp = String.valueOf(Datetime.now().getTime());
        for (Integer i = 0; i < count; i++) {
            users.add(new User(LastName = 'Toggle' + i, Alias = 'tgl' + i, Email = 'toggle' + i + '@example.com',
                Username = 'lams.toggle' + i + '.' + stamp + '@example.com', ProfileId = p.Id, TimeZoneSidKey = 'Asia/Kolkata',
                LocaleSidKey = 'en_IN', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US'));
        }
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert users;
        }
        return users;
    }

    private static List<Boolean> allSystemSwitches() {
        return new List<Boolean>{
            FeatureToggle.isAutoApproveEnabled(), FeatureToggle.isSecuredReviewEnabled(), FeatureToggle.isBureauMockMode(),
            FeatureToggle.isKycMockMode(), FeatureToggle.isPayoutMockMode(), FeatureToggle.isSmsEnabled(),
            FeatureToggle.isPartnerApiEnabled(), FeatureToggle.isEventPublishingEnabled(), FeatureToggle.isCoreBankingSyncEnabled(),
            FeatureToggle.isLateFeesEnabled(), FeatureToggle.isPortalEnabled(), FeatureToggle.isDataCloudEnabled() };
    }

    @IsTest
    static void systemTogglesOn() {
        save(orgRow(true));
        Test.startTest();
        List<Boolean> values = allSystemSwitches();
        Test.stopTest();
        System.assertEquals(12, values.size());
        for (Boolean v : values) {
            System.assertEquals(true, v);
        }
    }

    @IsTest
    static void systemTogglesOff() {
        save(orgRow(false));
        Test.startTest();
        List<Boolean> values = allSystemSwitches();
        Test.stopTest();
        for (Boolean v : values) {
            System.assertEquals(false, v);
        }
    }

    @IsTest
    static void noOrgDefaultMeansOffButMockOn() {
        FeatureToggle.reset();
        Test.startTest();
        Boolean autoApprove = FeatureToggle.isAutoApproveEnabled();
        Boolean sms = FeatureToggle.isSmsEnabled();
        Boolean partner = FeatureToggle.isPartnerApiEnabled();
        Boolean bureauMock = FeatureToggle.isBureauMockMode();
        Boolean kycMock = FeatureToggle.isKycMockMode();
        Boolean payoutMock = FeatureToggle.isPayoutMockMode();
        Test.stopTest();

        // Feature switches fall back to off (BR-80).
        System.assertEquals(false, autoApprove);
        System.assertEquals(false, sms);
        System.assertEquals(false, partner);
        System.assertEquals(false, FeatureToggle.isAgentforceEnabled());
        // Mock switches fall back to mock: never call a real service on a half-configured org.
        System.assertEquals(true, bureauMock);
        System.assertEquals(true, kycMock);
        System.assertEquals(true, payoutMock);
        // Thresholds throw instead of guessing (NFR-09).
        try {
            FeatureToggle.autoApproveMaxAmount();
            System.assert(false, 'expected SettingsMissingException');
        } catch (FeatureToggle.SettingsMissingException e) {
            System.assertEquals(System.Label.LAMS_Error_Settings_Missing, e.getMessage());
        }
    }

    @IsTest
    static void everyThresholdThrowsWhenBlank() {
        // Inserting a row applies the field defaults (500000, 15, …), so blank thresholds need an update
        // afterwards, the way an admin would clear a value in Setup → Manage.
        LAMS_Settings__c s = orgRow(true);
        insert s;
        List<String> getters = new List<String>{ 'autoApproveMaxAmount', 'secondApprovalThreshold', 'offerValidityDays', 'applicationExpiryDays',
            'kycReuseMonths', 'referScoreTolerance', 'referRatioTolerance', 'approvalReminderDays', 'callbackRateLimit' };
        for (String f : new List<String>{ 'Auto_Approve_Max_Amount__c', 'Second_Approval_Threshold__c', 'Offer_Validity_Days__c',
            'Application_Expiry_Days__c', 'KYC_Reuse_Months__c', 'Refer_Score_Tolerance__c', 'Refer_Ratio_Tolerance__c',
            'Approval_Reminder_Days__c', 'Callback_Rate_Limit__c' }) {
            s.put(f, null);
        }
        update s;
        FeatureToggle.reset();
        Integer thrown = 0;
        for (String g : getters) {
            try {
                switch on g {
                    when 'autoApproveMaxAmount' { FeatureToggle.autoApproveMaxAmount(); }
                    when 'secondApprovalThreshold' { FeatureToggle.secondApprovalThreshold(); }
                    when 'offerValidityDays' { FeatureToggle.offerValidityDays(); }
                    when 'applicationExpiryDays' { FeatureToggle.applicationExpiryDays(); }
                    when 'kycReuseMonths' { FeatureToggle.kycReuseMonths(); }
                    when 'referScoreTolerance' { FeatureToggle.referScoreTolerance(); }
                    when 'referRatioTolerance' { FeatureToggle.referRatioTolerance(); }
                    when 'approvalReminderDays' { FeatureToggle.approvalReminderDays(); }
                    when 'callbackRateLimit' { FeatureToggle.callbackRateLimit(); }
                }
            } catch (FeatureToggle.SettingsMissingException e) {
                thrown++;
            }
        }
        System.assertEquals(getters.size(), thrown, 'every threshold getter throws when its value is blank');
    }

    @IsTest
    static void savedRowWithMockOffMeansLive() {
        LAMS_Settings__c s = orgRow(true);
        s.Bureau_Mock_Mode__c = false;
        save(s);
        System.assertEquals(false, FeatureToggle.isBureauMockMode(), 'an explicit false on a saved row means call the real bureau');
        System.assertEquals(true, FeatureToggle.isKycMockMode());
    }

    @IsTest
    static void thresholdsReturnValues() {
        save(withThresholds(orgRow(false)));
        Test.startTest();
        System.assertEquals(500000, FeatureToggle.autoApproveMaxAmount());
        System.assertEquals(2500000, FeatureToggle.secondApprovalThreshold());
        System.assertEquals(15, FeatureToggle.offerValidityDays());
        System.assertEquals(30, FeatureToggle.applicationExpiryDays());
        System.assertEquals(12, FeatureToggle.kycReuseMonths());
        System.assertEquals(20, FeatureToggle.referScoreTolerance());
        System.assertEquals(5, FeatureToggle.referRatioTolerance());
        System.assertEquals(2, FeatureToggle.approvalReminderDays());
        System.assertEquals(3, FeatureToggle.callbackRateLimit());
        Test.stopTest();
    }

    @IsTest
    static void userOverrideIgnoredForSystemToggles() {
        User u = makeUsers(1)[0];
        save(orgRow(false));
        LAMS_Settings__c userRow = new LAMS_Settings__c(SetupOwnerId = u.Id, Auto_Approve_Enabled__c = true);
        insert userRow;
        FeatureToggle.reset();

        Boolean seenByUser;
        System.runAs(u) {
            seenByUser = FeatureToggle.isAutoApproveEnabled();
        }
        // The v1 bug: reading through the hierarchy let a user row switch auto-approve on for one person.
        System.assertEquals(false, seenByUser);
    }

    @IsTest
    static void agentforceUserOverride() {
        List<User> users = makeUsers(2);
        User userA = users[0], userB = users[1];
        save(orgRow(false));
        insert new LAMS_Settings__c(SetupOwnerId = userA.Id, Agentforce_Enabled__c = true);

        System.assertEquals(true, FeatureToggle.isAgentforceEnabled(userA.Id));
        System.assertEquals(false, FeatureToggle.isAgentforceEnabled(userB.Id));
        Boolean asA;
        Boolean asB;
        System.runAs(userA) {
            asA = FeatureToggle.isAgentforceEnabled();
        }
        System.runAs(userB) {
            asB = FeatureToggle.isAgentforceEnabled();
        }
        System.assertEquals(true, asA);
        System.assertEquals(false, asB);
    }

    @IsTest
    static void isMockModeMapsNames() {
        LAMS_Settings__c s = orgRow(false);
        s.Bureau_Mock_Mode__c = true;
        s.KYC_Mock_Mode__c = false;
        s.Payout_Mock_Mode__c = true;
        save(s);
        System.assertEquals(true, FeatureToggle.isMockMode('Credit_Bureau'));
        System.assertEquals(false, FeatureToggle.isMockMode('KYC'));
        System.assertEquals(true, FeatureToggle.isMockMode('Payout'));
        System.assertEquals(false, FeatureToggle.isMockMode('SMS'));
        System.assertEquals(false, FeatureToggle.isMockMode('Core_Banking'));
        System.assertEquals(false, FeatureToggle.isMockMode(null));
    }

    @IsTest
    static void resetRereads() {
        LAMS_Settings__c s = orgRow(false);
        save(s);
        System.assertEquals(false, FeatureToggle.isAutoApproveEnabled());

        s.Auto_Approve_Enabled__c = true;
        update s;
        System.assertEquals(false, FeatureToggle.isAutoApproveEnabled(), 'cached for the transaction until reset()');
        FeatureToggle.reset();
        System.assertEquals(true, FeatureToggle.isAutoApproveEnabled());
    }
}