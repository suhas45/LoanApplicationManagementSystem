// LAMS-029: check what the demo users can really do, as the platform calculates it for each user.
// Read only: changes no data. Run after create-test-users.apex:
//   sf apex run --file scripts/apex/check-test-users.apex --target-org Lams
// Record access comes from UserRecordAccess (OWD + roles + sharing rules). Object and field access is the union of
// every permission set the user holds: the profile's, each group's calculated set (muting applied) and direct sets.

Map<String, User> u = new Map<String, User>();
for (User x : [SELECT Id, Alias, LanguageLocaleKey FROM User WHERE Username LIKE '%@lams-ssv.demo' OR Id = :UserInfo.getUserId()]) {
    u.put(x.Id == UserInfo.getUserId() ? 'admin' : x.Alias, x);
}
Integer fails = 0;

// Effective object and field access per user
Map<String, Set<Id>> parents = new Map<String, Set<Id>>();
for (String a : u.keySet()) parents.put(a, new Set<Id>());
Map<Id, String> aliasById = new Map<Id, String>();
for (String a : u.keySet()) aliasById.put(u.get(a).Id, a);
for (PermissionSetAssignment p : [SELECT AssigneeId, PermissionSetId FROM PermissionSetAssignment WHERE AssigneeId IN :aliasById.keySet()]) {
    parents.get(aliasById.get(p.AssigneeId)).add(p.PermissionSetId);
}
Map<String, ObjectPermissions> objPerm = new Map<String, ObjectPermissions>();   // alias|object => OR of flags
for (ObjectPermissions o : [SELECT ParentId, SobjectType, PermissionsRead, PermissionsCreate, PermissionsEdit FROM ObjectPermissions
                            WHERE SobjectType IN ('Lead', 'Campaign', 'Case', 'Loan_Application__c', 'Loan_Product__c')]) {
    for (String a : parents.keySet()) {
        if (!parents.get(a).contains(o.ParentId)) continue;
        String k = a + '|' + o.SobjectType;
        ObjectPermissions acc = objPerm.containsKey(k) ? objPerm.get(k) : new ObjectPermissions(PermissionsRead = false, PermissionsCreate = false, PermissionsEdit = false);
        acc.PermissionsRead |= o.PermissionsRead; acc.PermissionsCreate |= o.PermissionsCreate; acc.PermissionsEdit |= o.PermissionsEdit;
        objPerm.put(k, acc);
    }
}
Set<String> fieldRead = new Set<String>();   // alias|Object.Field
for (FieldPermissions f : [SELECT ParentId, Field FROM FieldPermissions WHERE PermissionsRead = true
                           AND Field IN ('Contact.PAN__c', 'Contact.Monthly_Income__c', 'Loan_Application__c.Credit_Score__c', 'Loan__c.Payout_Account__c')]) {
    for (String a : parents.keySet()) {
        if (parents.get(a).contains(f.ParentId)) fieldRead.add(a + '|' + f.Field);
    }
}

// [alias, object, read, create, edit]
List<List<Object>> objExpect = new List<List<Object>>{
    new List<Object>{ 'psharma', 'Lead', true, true, true },
    new List<Object>{ 'psharma', 'Campaign', true, false, false },
    new List<Object>{ 'psharma', 'Loan_Application__c', true, true, true },
    new List<Object>{ 'siyer', 'Case', true, true, true },
    new List<Object>{ 'admin', 'Campaign', true, true, true },
    new List<Object>{ 'adesai', 'Loan_Product__c', true, false, false },
    new List<Object>{ 'adesai', 'Lead', false, false, false },
    new List<Object>{ 'adesai', 'Campaign', false, false, false },
    new List<Object>{ 'adesai', 'Case', false, false, false },
    new List<Object>{ 'rverma', 'Lead', false, false, false },
    new List<Object>{ 'rverma', 'Campaign', false, false, false },
    new List<Object>{ 'rverma', 'Case', false, false, false },
    new List<Object>{ 'mnair', 'Lead', false, false, false },
    new List<Object>{ 'mnair', 'Campaign', false, false, false },
    new List<Object>{ 'mnair', 'Case', false, false, false }
};
for (List<Object> e : objExpect) {
    String a = (String) e[0], o = (String) e[1];
    ObjectPermissions p = objPerm.get(a + '|' + o);
    Boolean r = p != null && p.PermissionsRead, c = p != null && p.PermissionsCreate, ed = p != null && p.PermissionsEdit;
    Boolean ok = r == (Boolean) e[2] && c == (Boolean) e[3] && ed == (Boolean) e[4];
    if (!ok) fails++;
    System.debug((ok ? 'PASS ' : 'FAIL ') + 'object ' + a + ' ' + o + ' read=' + r + ' create=' + c + ' edit=' + ed);
}

// Fields (BR-71, BR-72): Operations see no PAN, income or score, but do see the payout account
for (String a : new List<String>{ 'siyer', 'mnair', 'psharma', 'rverma', 'adesai' }) {
    Boolean ops = a == 'siyer' || a == 'mnair';
    for (String f : new List<String>{ 'Contact.PAN__c', 'Contact.Monthly_Income__c', 'Loan_Application__c.Credit_Score__c', 'Loan__c.Payout_Account__c' }) {
        Boolean expected = f == 'Loan__c.Payout_Account__c' ? ops : !ops;
        Boolean actual = fieldRead.contains(a + '|' + f);
        if (actual != expected) fails++;
        System.debug((actual == expected ? 'PASS ' : 'FAIL ') + 'field ' + a + ' ' + f + ' read=' + actual);
    }
}

// Records (OWD Private + role hierarchy + sharing rules)
List<Loan_Application__c> drafts = [SELECT Id, Name FROM Loan_Application__c WHERE Status__c = 'Draft' AND Owner.Username = :UserInfo.getUserName() LIMIT 1];
List<Loan_Application__c> approved = [SELECT Id, Name FROM Loan_Application__c WHERE Status__c = 'Approved' AND Owner.Alias = 'psharma' LIMIT 1];
Loan_Product__c product = [SELECT Id FROM Loan_Product__c LIMIT 1];
// [alias, record, expected read, expected edit, label]
List<List<Object>> recExpect = new List<List<Object>>();
if (!drafts.isEmpty()) {
    recExpect.add(new List<Object>{ 'siyer', drafts[0].Id, false, false, 'admin Draft ' + drafts[0].Name });
    recExpect.add(new List<Object>{ 'mnair', drafts[0].Id, false, false, 'admin Draft ' + drafts[0].Name });
}
if (!approved.isEmpty()) {
    recExpect.add(new List<Object>{ 'siyer', approved[0].Id, true, false, 'Priya Approved ' + approved[0].Name });
    recExpect.add(new List<Object>{ 'mnair', approved[0].Id, true, false, 'Priya Approved ' + approved[0].Name });
    recExpect.add(new List<Object>{ 'adesai', approved[0].Id, true, true, 'Priya Approved ' + approved[0].Name + ' (manager role)' });
    recExpect.add(new List<Object>{ 'rverma', approved[0].Id, false, false, 'Priya Approved ' + approved[0].Name + ' (peer role)' });
} else {
    System.debug('INFO no Approved application owned by Priya: the Operations read check is skipped');
}
recExpect.add(new List<Object>{ 'admin', product.Id, true, true, 'product' });
recExpect.add(new List<Object>{ 'adesai', product.Id, true, false, 'product' });
for (List<Object> e : recExpect) {
    Id userId = u.get((String) e[0]).Id, recId = (Id) e[1];
    UserRecordAccess ura = [SELECT RecordId, HasReadAccess, HasEditAccess FROM UserRecordAccess WHERE UserId = :userId AND RecordId = :recId];
    Boolean ok = ura.HasReadAccess == (Boolean) e[2] && ura.HasEditAccess == (Boolean) e[3];
    if (!ok) fails++;
    System.debug((ok ? 'PASS ' : 'FAIL ') + 'record ' + e[0] + ' ' + e[4] + ' read=' + ura.HasReadAccess + ' edit=' + ura.HasEditAccess);
}

// Borrower 2 uses Hindi (BR-54)
Boolean hindi = u.containsKey('pnair') && u.get('pnair').LanguageLocaleKey == 'hi';
if (!hindi) fails++;
System.debug((hindi ? 'PASS ' : 'FAIL ') + 'Borrower 2 language is Hindi');

System.debug(fails == 0 ? 'ALL PASS' : fails + ' FAIL(S)');
