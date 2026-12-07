/**
 * The only Apex reader of LAMS_Settings__c (BR-79, NFR-09). Flows and validation rules use $Setup.LAMS_Settings__c.
 *
 * System toggles and thresholds come from the ORG DEFAULT row, so they behave the same for every user,
 * including the Automated Process user that runs async jobs and platform-event triggers (BRD constraint C3).
 * Only Agentforce_Enabled__c is read through the hierarchy (user, then profile, then org), for the pilot (BR-75).
 *
 * Missing values (the org row is created by scripts/apex/set-lams-settings-defaults.apex, LAMS-020):
 *  - switches read as OFF, the manual fallback (BR-80),
 *  - except the three mock-mode switches, which read as ON: for them "off" means calling the real service,
 *  - thresholds throw SettingsMissingException; they never fall back to a hardcoded number (NFR-09).
 *
 * The org row is cached for the transaction; the next transaction re-reads it (NFR-13).
 */
public inherited sharing class FeatureToggle {
    public class SettingsMissingException extends Exception {
    }

    private static LAMS_Settings__c orgSettings;

    private static LAMS_Settings__c org() {
        if (orgSettings == null) {
            orgSettings = LAMS_Settings__c.getOrgDefaults();
            if (orgSettings == null) {
                orgSettings = new LAMS_Settings__c();
            }
        }
        return orgSettings;
    }

    /** True until the org-default row has been saved (getOrgDefaults() then returns an object with no Id). */
    private static Boolean orgRowMissing() {
        return org().Id == null;
    }

    /** Forget the cached row. Call it after changing the settings in the same transaction (tests, LAMS-030). */
    public static void reset() {
        orgSettings = null;
    }

    // ---------------------------------------------------------------- system switches (org default)

    public static Boolean isAutoApproveEnabled() {
        return org().Auto_Approve_Enabled__c == true;
    }

    public static Boolean isSecuredReviewEnabled() {
        return org().Secured_Review_Enabled__c == true;
    }

    public static Boolean isSmsEnabled() {
        return org().SMS_Enabled__c == true;
    }

    public static Boolean isPartnerApiEnabled() {
        return org().Partner_API_Enabled__c == true;
    }

    public static Boolean isEventPublishingEnabled() {
        return org().Event_Publishing_Enabled__c == true;
    }

    public static Boolean isCoreBankingSyncEnabled() {
        return org().Core_Banking_Sync_Enabled__c == true;
    }

    public static Boolean isLateFeesEnabled() {
        return org().Late_Fees_Enabled__c == true;
    }

    public static Boolean isPortalEnabled() {
        return org().Portal_Enabled__c == true;
    }

    public static Boolean isDataCloudEnabled() {
        return org().Data_Cloud_Enabled__c == true;
    }

    // ---------------------------------------------------------------- mock mode (missing row = mock, never the real service)

    public static Boolean isBureauMockMode() {
        return orgRowMissing() || org().Bureau_Mock_Mode__c == true;
    }

    public static Boolean isKycMockMode() {
        return orgRowMissing() || org().KYC_Mock_Mode__c == true;
    }

    public static Boolean isPayoutMockMode() {
        return orgRowMissing() || org().Payout_Mock_Mode__c == true;
    }

    /**
     * Mock mode by Integration_Setting__mdt DeveloperName. Only the bureau, KYC and payout have a mock switch;
     * any other name (SMS, Core_Banking, unknown) returns false.
     */
    public static Boolean isMockMode(String integrationName) {
        switch on integrationName {
            when 'Credit_Bureau' {
                return isBureauMockMode();
            }
            when 'KYC' {
                return isKycMockMode();
            }
            when 'Payout' {
                return isPayoutMockMode();
            }
            when else {
                return false;
            }
        }
    }

    // ---------------------------------------------------------------- Agentforce (user, then profile, then org)

    public static Boolean isAgentforceEnabled() {
        LAMS_Settings__c mine = LAMS_Settings__c.getInstance();
        return mine != null && mine.Agentforce_Enabled__c == true;
    }

    public static Boolean isAgentforceEnabled(Id userId) {
        LAMS_Settings__c theirs = LAMS_Settings__c.getInstance(userId);
        return theirs != null && theirs.Agentforce_Enabled__c == true;
    }

    // ---------------------------------------------------------------- thresholds (org default, never a hardcoded fallback)

    public static Decimal autoApproveMaxAmount() {
        return required(org().Auto_Approve_Max_Amount__c);
    }

    public static Decimal secondApprovalThreshold() {
        return required(org().Second_Approval_Threshold__c);
    }

    public static Integer offerValidityDays() {
        return required(org().Offer_Validity_Days__c).intValue();
    }

    public static Integer applicationExpiryDays() {
        return required(org().Application_Expiry_Days__c).intValue();
    }

    public static Integer kycReuseMonths() {
        return required(org().KYC_Reuse_Months__c).intValue();
    }

    public static Integer referScoreTolerance() {
        return required(org().Refer_Score_Tolerance__c).intValue();
    }

    /** Percentage points, as stored: 5 means 5 points over the limit (Apex reads Percent fields as 5, not 0.05). */
    public static Decimal referRatioTolerance() {
        return required(org().Refer_Ratio_Tolerance__c);
    }

    public static Integer approvalReminderDays() {
        return required(org().Approval_Reminder_Days__c).intValue();
    }

    public static Integer callbackRateLimit() {
        return required(org().Callback_Rate_Limit__c).intValue();
    }

    private static Decimal required(Decimal value) {
        if (value == null) {
            throw new SettingsMissingException(System.Label.LAMS_Error_Settings_Missing);
        }
        return value;
    }
}