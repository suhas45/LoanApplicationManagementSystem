// LAMS-024 / LAMS-027: check the LAMS permission sets against the "Done when" rules.
// Run: sf apex run --file scripts/apex/check-permission-sets.apex --target-org Lams
// Every line should start with PASS.
Set<String> lams = new Set<String>{ 'LAMS_Loan_Officer', 'LAMS_Credit', 'LAMS_Policy_Admin', 'LAMS_Operations',
    'LAMS_Borrower_Portal', 'LAMS_Reports', 'LAMS_Agentforce_User', 'LAMS_Integration', 'LAMS_Sales_Access', 'LAMS_Case_Access' };

void check(String label, Set<String> actual, Set<String> expected) {
    System.debug((actual.equals(expected) ? 'PASS ' : 'FAIL ') + label + ' -> ' + new List<String>(actual) + (actual.equals(expected) ? '' : ' (expected ' + expected + ')'));
}

Map<Id, String> psName = new Map<Id, String>();
for (PermissionSet p : [SELECT Id, Name FROM PermissionSet WHERE Name IN :lams]) psName.put(p.Id, p.Name);
System.debug((psName.size() == 10 ? 'PASS ' : 'FAIL ') + 'permission sets found: ' + psName.size() + ' / 10');
Integer cps = [SELECT COUNT() FROM CustomPermission WHERE DeveloperName IN ('LAMS_Override_Credit_Check', 'LAMS_Waive_Late_Fee', 'LAMS_Manage_Settings')];
System.debug((cps == 3 ? 'PASS ' : 'FAIL ') + 'custom permissions found: ' + cps + ' / 3');

// Custom permissions
Map<String, Set<String>> cpHolders = new Map<String, Set<String>>();
for (SetupEntityAccess sea : [SELECT ParentId, SetupEntityId FROM SetupEntityAccess WHERE ParentId IN :psName.keySet() AND SetupEntityType = 'CustomPermission']) {
    String cp = [SELECT DeveloperName FROM CustomPermission WHERE Id = :sea.SetupEntityId].DeveloperName;
    if (!cpHolders.containsKey(cp)) cpHolders.put(cp, new Set<String>());
    cpHolders.get(cp).add(psName.get(sea.ParentId));
}
check('LAMS_Override_Credit_Check held by', cpHolders.get('LAMS_Override_Credit_Check'), new Set<String>{ 'LAMS_Credit' });
check('LAMS_Waive_Late_Fee held by', cpHolders.get('LAMS_Waive_Late_Fee'), new Set<String>{ 'LAMS_Credit' });
check('LAMS_Manage_Settings held by', cpHolders.get('LAMS_Manage_Settings'), new Set<String>{ 'LAMS_Policy_Admin' });

// System permissions
Set<String> ved = new Set<String>(), convert = new Set<String>(), api = new Set<String>(), exportRep = new Set<String>();
for (PermissionSet p : [SELECT Name, PermissionsViewEncryptedData, PermissionsConvertLeads, PermissionsApiEnabled, PermissionsExportReport FROM PermissionSet WHERE Name IN :lams]) {
    if (p.PermissionsViewEncryptedData) ved.add(p.Name);
    if (p.PermissionsConvertLeads) convert.add(p.Name);
    if (p.PermissionsApiEnabled) api.add(p.Name);
    if (p.PermissionsExportReport) exportRep.add(p.Name);
}
check('View Encrypted Data', ved, new Set<String>{ 'LAMS_Operations' });
check('Convert Leads', convert, new Set<String>{ 'LAMS_Sales_Access' });
check('API Enabled', api, new Set<String>{ 'LAMS_Integration' });
check('Export Reports', exportRep, new Set<String>());

// Object permissions
Set<String> vaLog = new Set<String>(), vaLoan = new Set<String>(), leadCE = new Set<String>(), campR = new Set<String>(),
    campCE = new Set<String>(), caseAny = new Set<String>(), platformBlocked = new Set<String>();
Set<String> platformSets = new Set<String>{ 'LAMS_Loan_Officer', 'LAMS_Credit', 'LAMS_Operations' };
for (ObjectPermissions o : [SELECT Parent.Name, SobjectType, PermissionsRead, PermissionsCreate, PermissionsEdit, PermissionsViewAllRecords
                            FROM ObjectPermissions WHERE Parent.Name IN :lams]) {
    String n = o.Parent.Name;
    if (o.SobjectType == 'Integration_Log__c' && o.PermissionsViewAllRecords) vaLog.add(n);
    if (o.SobjectType == 'Loan__c' && o.PermissionsViewAllRecords) vaLoan.add(n);
    if (o.SobjectType == 'Lead' && (o.PermissionsCreate || o.PermissionsEdit)) leadCE.add(n);
    if (o.SobjectType == 'Campaign' && o.PermissionsRead) campR.add(n);
    if (o.SobjectType == 'Campaign' && (o.PermissionsCreate || o.PermissionsEdit)) campCE.add(n);
    if (o.SobjectType == 'Case' && o.PermissionsRead) caseAny.add(n);
    if (platformSets.contains(n) && new Set<String>{ 'Lead', 'Campaign', 'Case', 'Opportunity' }.contains(o.SobjectType)) platformBlocked.add(n + ':' + o.SobjectType);
}
check('View All on Integration_Log__c', vaLog, new Set<String>{ 'LAMS_Policy_Admin' });
check('View All on Loan__c', vaLoan, new Set<String>{ 'LAMS_Integration' });
check('Lead create/edit', leadCE, new Set<String>{ 'LAMS_Sales_Access' });
check('Campaign read', campR, new Set<String>{ 'LAMS_Sales_Access', 'LAMS_Policy_Admin' });
check('Campaign create/edit', campCE, new Set<String>{ 'LAMS_Policy_Admin' });
check('Case access', caseAny, new Set<String>{ 'LAMS_Case_Access', 'LAMS_Borrower_Portal' });
check('Lead/Campaign/Case/Opportunity in the Platform-safe sets', platformBlocked, new Set<String>());

// Sensitive fields (LAMS-027 matrix): who can read / edit each one
Map<String, String> expected = new Map<String, String>{
    'Contact.PAN__c' => 'LAMS_Borrower_Portal=R LAMS_Credit=R LAMS_Integration=RE LAMS_Loan_Officer=RE',
    'Contact.Monthly_Income__c' => 'LAMS_Borrower_Portal=RE LAMS_Credit=R LAMS_Integration=RE LAMS_Loan_Officer=RE',
    'Loan_Application__c.Credit_Score__c' => 'LAMS_Credit=RE LAMS_Loan_Officer=R',
    'Loan_Application__c.Risk_Grade__c' => 'LAMS_Credit=R LAMS_Loan_Officer=R',
    'Loan_Application__c.EMI_To_Income__c' => 'LAMS_Credit=R LAMS_Loan_Officer=R',
    'Loan_Application__c.Eligibility_Notes__c' => 'LAMS_Credit=R LAMS_Loan_Officer=R',
    'Loan__c.Payout_Account__c' => 'LAMS_Operations=RE'
};
Map<String, List<String>> actual = new Map<String, List<String>>();
for (FieldPermissions f : [SELECT Parent.Name, Field, PermissionsRead, PermissionsEdit FROM FieldPermissions
                           WHERE Parent.Name IN :lams AND Field IN :expected.keySet() AND PermissionsRead = true]) {
    if (!actual.containsKey(f.Field)) actual.put(f.Field, new List<String>());
    actual.get(f.Field).add(f.Parent.Name + '=' + (f.PermissionsEdit ? 'RE' : 'R'));
}
for (String fld : expected.keySet()) {
    List<String> got = actual.containsKey(fld) ? actual.get(fld) : new List<String>();
    got.sort();
    String g = String.join(got, ' ');
    System.debug((g.equals(expected.get(fld)) ? 'PASS ' : 'FAIL ') + fld + ' -> ' + g + (g.equals(expected.get(fld)) ? '' : ' (expected ' + expected.get(fld) + ')'));
}
