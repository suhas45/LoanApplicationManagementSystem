// LAMS-023: check the three LAMS profiles.
// Run: sf apex run --file scripts/apex/check-profiles.apex --target-org Lams
List<String> names = new List<String>{ 'LAMS Internal User', 'LAMS Internal Platform User', 'LAMS Borrower' };
Set<String> lamsObjects = new Set<String>{
    'Loan_Application__c', 'Application_Document__c', 'Loan_Product__c', 'Product_Document__c', 'Loan__c',
    'EMI_Instalment__c', 'Payment__c', 'Integration_Log__c', 'LAMS_Settings__c'
};

// 1. Licence
for (Profile p : [SELECT Name, UserLicense.Name FROM Profile WHERE Name IN :names ORDER BY Name]) {
    System.debug('LICENCE  ' + p.Name + ' -> ' + p.UserLicense.Name);
}

// 2. Object permissions (Read/Create/Edit/Delete)
for (ObjectPermissions o : [
        SELECT Parent.Profile.Name, SobjectType, PermissionsRead, PermissionsCreate, PermissionsEdit, PermissionsDelete,
               PermissionsViewAllRecords, PermissionsModifyAllRecords
        FROM ObjectPermissions WHERE Parent.Profile.Name IN :names ORDER BY Parent.Profile.Name, SobjectType]) {
    String crud = (o.PermissionsRead ? 'R' : '') + (o.PermissionsCreate ? 'C' : '') + (o.PermissionsEdit ? 'E' : '')
        + (o.PermissionsDelete ? 'D' : '') + (o.PermissionsViewAllRecords ? '+VA' : '') + (o.PermissionsModifyAllRecords ? '+MA' : '');
    System.debug('OBJECT   ' + o.Parent.Profile.Name + ' | ' + o.SobjectType + ' ' + crud
        + (lamsObjects.contains(o.SobjectType) ? '   <-- LAMS object, should not be here' : ''));
}

// 3. Contact LAMS fields (a missing row means no access)
for (String n : names) {
    Map<String, String> fls = new Map<String, String>();
    for (FieldPermissions f : [
            SELECT Field, PermissionsRead, PermissionsEdit FROM FieldPermissions
            WHERE Parent.Profile.Name = :n AND SobjectType = 'Contact']) {
        if (!f.Field.endsWith('__c')) continue;   // Field doesn't support LIKE in SOQL
        fls.put(f.Field.removeStart('Contact.'), f.PermissionsEdit ? 'edit' : (f.PermissionsRead ? 'read' : 'none'));
    }
    System.debug('CONTACT  ' + n + ' | PAN__c=' + (fls.containsKey('PAN__c') ? fls.get('PAN__c') : 'none')
        + ' Monthly_Income__c=' + (fls.containsKey('Monthly_Income__c') ? fls.get('Monthly_Income__c') : 'none')
        + ' | others: ' + fls);
}
