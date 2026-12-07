// LAMS-025: check the 4 permission set groups and the Credit Manager muting set.
// Run: sf apex run --file scripts/apex/check-permission-set-groups.apex --target-org Lams
// Each group has an aggregate PermissionSet (Type = 'Group') holding its effective permissions after muting:
// the same thing Setup shows under "View Summary".
List<String> groups = new List<String>{ 'LAMS_Loan_Officer_Group', 'LAMS_Credit_Manager_Group', 'LAMS_Credit_Head_Group', 'LAMS_Operations_Group' };

// 1. Status and members
Map<Id, PermissionSetGroup> psgs = new Map<Id, PermissionSetGroup>(
    [SELECT Id, DeveloperName, Status FROM PermissionSetGroup WHERE DeveloperName IN :groups]);
Map<Id, List<String>> members = new Map<Id, List<String>>();
// A muting set is a MutingPermissionSet, not a PermissionSet, so resolve both kinds of Id to a name.
Map<Id, String> setName = new Map<Id, String>();
for (PermissionSet p : [SELECT Id, Name FROM PermissionSet WHERE Name LIKE 'LAMS%']) setName.put(p.Id, p.Name);
for (MutingPermissionSet m : [SELECT Id, DeveloperName FROM MutingPermissionSet WHERE DeveloperName LIKE 'LAMS%']) setName.put(m.Id, m.DeveloperName + ' (muting)');
for (PermissionSetGroupComponent c : [SELECT PermissionSetGroupId, PermissionSetId FROM PermissionSetGroupComponent WHERE PermissionSetGroupId IN :psgs.keySet()]) {
    if (!members.containsKey(c.PermissionSetGroupId)) members.put(c.PermissionSetGroupId, new List<String>());
    members.get(c.PermissionSetGroupId).add(setName.get(c.PermissionSetId));
}
for (PermissionSetGroup g : psgs.values()) {
    List<String> m = members.get(g.Id); m.sort();
    System.debug(g.DeveloperName + ' status=' + g.Status + ' members=' + m);
}

// 2. Effective object access on products (after muting)
Map<String, String> eff = new Map<String, String>();
for (ObjectPermissions o : [SELECT Parent.PermissionSetGroup.DeveloperName, SobjectType, PermissionsRead, PermissionsCreate, PermissionsEdit, PermissionsDelete
                            FROM ObjectPermissions
                            WHERE Parent.PermissionSetGroupId IN :psgs.keySet() AND SobjectType IN ('Loan_Product__c', 'Product_Document__c')]) {
    eff.put(o.Parent.PermissionSetGroup.DeveloperName + '|' + o.SobjectType,
        (o.PermissionsRead ? 'R' : '') + (o.PermissionsCreate ? 'C' : '') + (o.PermissionsEdit ? 'E' : '') + (o.PermissionsDelete ? 'D' : ''));
}
Map<String, String> expected = new Map<String, String>{
    'LAMS_Credit_Manager_Group|Loan_Product__c' => 'R',
    'LAMS_Credit_Manager_Group|Product_Document__c' => 'R',
    'LAMS_Credit_Head_Group|Loan_Product__c' => 'RCE',
    'LAMS_Credit_Head_Group|Product_Document__c' => 'RCED',
    'LAMS_Loan_Officer_Group|Loan_Product__c' => 'R',
    'LAMS_Operations_Group|Loan_Product__c' => 'R'
};
for (String k : expected.keySet()) {
    String got = eff.containsKey(k) ? eff.get(k) : '-';
    System.debug((got == expected.get(k) && got.equals(expected.get(k)) ? 'PASS ' : 'FAIL ') + k + ' -> ' + got + ' (expected ' + expected.get(k) + ')');
}

// 3. Custom permissions survive the muting (BR-15, BR-51); settings only for the Credit Head (BR-74)
Map<Id, String> aggToGroup = new Map<Id, String>();
for (PermissionSet p : [SELECT Id, PermissionSetGroup.DeveloperName FROM PermissionSet WHERE PermissionSetGroupId IN :psgs.keySet()]) aggToGroup.put(p.Id, p.PermissionSetGroup.DeveloperName);
Map<Id, String> cpName = new Map<Id, String>();
for (CustomPermission cp : [SELECT Id, DeveloperName FROM CustomPermission WHERE DeveloperName LIKE 'LAMS%']) cpName.put(cp.Id, cp.DeveloperName);
Map<String, List<String>> cps = new Map<String, List<String>>();
for (SetupEntityAccess s : [SELECT ParentId, SetupEntityId FROM SetupEntityAccess WHERE ParentId IN :aggToGroup.keySet() AND SetupEntityId IN :cpName.keySet()]) {
    String g = aggToGroup.get(s.ParentId);
    if (!cps.containsKey(g)) cps.put(g, new List<String>());
    cps.get(g).add(cpName.get(s.SetupEntityId));
}
for (String g : groups) {
    List<String> l = cps.containsKey(g) ? cps.get(g) : new List<String>(); l.sort();
    System.debug('custom permissions ' + g + ' -> ' + l);
}
