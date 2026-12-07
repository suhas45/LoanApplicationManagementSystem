// LAMS-021: every LAMS label exists in English and has a Hindi translation.
// Run: sf apex run --file scripts/apex/check-labels-hindi.apex --target-org Lams
// System.Label.get(namespace, name, language) reads one language without changing the running user's language.
List<String> names = new List<String>{
    'LAMS_VR_Amount_Out_Of_Range', 'LAMS_VR_Tenure_Out_Of_Range', 'LAMS_VR_Terms_Locked',
    'LAMS_VR_Approved_Amount_Too_High', 'LAMS_VR_Docs_Incomplete', 'LAMS_VR_Score_Eligibility_Required',
    'LAMS_VR_Override_Reason_Required', 'LAMS_VR_Decision_Comments_Required', 'LAMS_VR_Rejection_Reason_Required',
    'LAMS_VR_Withdrawal_Reason_Required', 'LAMS_VR_Offer_Accepted_Locked', 'LAMS_VR_Doc_Rejection_Reason_Required',
    'LAMS_VR_Waiver_Reason_Required', 'LAMS_VR_Waiver_Not_Permitted', 'LAMS_VR_Payment_Amount_Positive',
    'LAMS_VR_Payment_Locked',
    'LAMS_Settings_Title', 'LAMS_Settings_Features', 'LAMS_Settings_Thresholds', 'LAMS_Settings_Save',
    'LAMS_Settings_Saved', 'LAMS_Settings_No_Permission', 'LAMS_Settings_Invalid_Value',
    'LAMS_Error_Settings_Missing', 'LAMS_Error_Generic', 'LAMS_Portal_Maintenance'
};
Integer ok = 0;
for (String n : names) {
    Boolean exists = System.Label.translationExists('', n, 'hi');
    String en = System.Label.get('', n, 'en_US');
    String hi = System.Label.get('', n, 'hi');
    if (exists && !hi.equals(en)) {
        ok++;
    } else {
        System.debug('MISSING Hindi for ' + n);
    }
}
System.debug('labels with Hindi: ' + ok + ' / ' + names.size());
System.debug('running user language: ' + UserInfo.getLanguage() + ' -> System.Label.LAMS_Settings_Saved = ' + System.Label.LAMS_Settings_Saved);
System.debug('hi -> ' + System.Label.get('', 'LAMS_Settings_Saved', 'hi'));
