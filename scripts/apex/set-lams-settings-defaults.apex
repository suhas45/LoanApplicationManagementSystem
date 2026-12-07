// LAMS-020: create or top up the LAMS_Settings__c org-default row (BRD §12 values).
// Run after every fresh deploy (custom setting values are data and don't deploy):
//   sf apex run --file scripts/apex/set-lams-settings-defaults.apex --target-org <alias>
//
// Safe to re-run: an existing row only gets its BLANK thresholds filled. Switches and values someone has
// changed (the Credit Head, through Setup or the lamsSettings LWC) are left alone (O5).
// Set RESET = true to overwrite every field with the defaults below.
// User and profile rows (Agentforce pilot overrides) are never touched.
Boolean RESET = false;

LAMS_Settings__c s = LAMS_Settings__c.getOrgDefaults();
Boolean isNew = (s == null || s.Id == null);
if (isNew) {
    s = new LAMS_Settings__c(SetupOwnerId = UserInfo.getOrganizationId());
}

// Same order as the BRD §12 table.
Map<String, Object> defaults = new Map<String, Object>{
    'Auto_Approve_Enabled__c' => false,
    'Auto_Approve_Max_Amount__c' => 500000,
    'Second_Approval_Threshold__c' => 2500000,
    'Secured_Review_Enabled__c' => true,
    'Bureau_Mock_Mode__c' => true,
    'KYC_Mock_Mode__c' => true,
    'Payout_Mock_Mode__c' => true,
    'SMS_Enabled__c' => false,
    'Partner_API_Enabled__c' => false,
    'Event_Publishing_Enabled__c' => true,
    'Core_Banking_Sync_Enabled__c' => false,
    'Late_Fees_Enabled__c' => true,
    'Portal_Enabled__c' => true,
    'Agentforce_Enabled__c' => false,
    'Data_Cloud_Enabled__c' => false,
    'Offer_Validity_Days__c' => 15,
    'Application_Expiry_Days__c' => 30,
    'KYC_Reuse_Months__c' => 12,
    'Refer_Score_Tolerance__c' => 20,
    'Refer_Ratio_Tolerance__c' => 5,
    'Approval_Reminder_Days__c' => 2,
    'Callback_Rate_Limit__c' => 3
};

List<String> changed = new List<String>();
for (String f : defaults.keySet()) {
    // Checkboxes are never null, so on a re-run only blank thresholds qualify.
    if (isNew || RESET || s.get(f) == null) {
        if (s.get(f) != defaults.get(f)) {
            changed.add(f);
        }
        s.put(f, defaults.get(f));
    }
}
upsert s;

System.debug((isNew ? 'created' : (RESET ? 'reset' : 'updated')) + ' org-default row ' + s.Id
    + (isNew ? '' : '; fields changed: ' + (changed.isEmpty() ? 'none' : String.join(changed, ', '))));
for (String f : defaults.keySet()) {
    System.debug('  ' + f.rightPad(30) + ' = ' + s.get(f));
}
