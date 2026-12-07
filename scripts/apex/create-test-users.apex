// LAMS-029: demo users and permission set group assignments (BRD §19, licence plan v2.3).
// Run:  sf apex run --file scripts/apex/create-test-users.apex --target-org Lams
// Safe to re-run: existing users and assignments are skipped. No hardcoded Ids, no welcome emails.
// Email for every user = the running admin's email, so notifications reach your own inbox.
// Step 2 (borrower Account owner -> Priya) is a separate script because of mixed DML:
//        scripts/apex/set-borrower-account-owner.apex

final String SUFFIX = '@lams-ssv.demo';

// ---------- 1. Look up profiles, roles, groups and permission sets by name ----------
Map<String, Id> profiles = new Map<String, Id>();
for (Profile p : [SELECT Id, Name FROM Profile WHERE Name IN ('LAMS Internal User', 'LAMS Internal Platform User', 'LAMS Borrower')]) {
    profiles.put(p.Name, p.Id);
}
Map<String, Id> roles = new Map<String, Id>();
for (UserRole r : [SELECT Id, DeveloperName FROM UserRole WHERE DeveloperName IN ('Credit_Head', 'Credit_Manager', 'Loan_Officer', 'Operations_Officer')]) {
    roles.put(r.DeveloperName, r.Id);
}
Map<String, Id> groups = new Map<String, Id>();
for (PermissionSetGroup g : [SELECT Id, DeveloperName FROM PermissionSetGroup WHERE DeveloperName LIKE 'LAMS%']) {
    groups.put(g.DeveloperName, g.Id);
}
Map<String, Id> permSets = new Map<String, Id>();
for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name IN ('LAMS_Sales_Access', 'LAMS_Case_Access', 'LAMS_Borrower_Portal')]) {
    permSets.put(ps.Name, ps.Id);
}
System.assertEquals(3, profiles.size(), 'Missing LAMS profiles: ' + profiles.keySet());
System.assertEquals(4, roles.size(), 'Missing LAMS roles: ' + roles.keySet());
System.assertEquals(3, permSets.size(), 'Missing permission sets: ' + permSets.keySet());

Database.DMLOptions dmo = new Database.DMLOptions();
dmo.EmailHeader.triggerUserEmail = false;
String email = UserInfo.getUserEmail();

// alias => [first, last, profile, role, language]
List<List<String>> staff = new List<List<String>>{
    new List<String>{ 'adesai',  'Anita',  'Desai',  'LAMS Internal Platform User', 'Credit_Manager' },
    new List<String>{ 'psharma', 'Priya',  'Sharma', 'LAMS Internal User',          'Loan_Officer' },
    new List<String>{ 'siyer',   'Suresh', 'Iyer',   'LAMS Internal User',          'Operations_Officer' },
    new List<String>{ 'rverma',  'Rahul',  'Verma',  'LAMS Internal Platform User', 'Loan_Officer' },
    new List<String>{ 'mnair',   'Meera',  'Nair',   'LAMS Internal Platform User', 'Operations_Officer' }
};

Set<String> existing = new Set<String>();
for (User u : [SELECT Username FROM User WHERE Username LIKE :('%' + SUFFIX)]) {
    existing.add(u.Username);
}

User newUser(String alias, String first, String last, Id profileId, String lang, String email, String suffix) {
    return new User(Username = alias + suffix, Alias = alias, FirstName = first, LastName = last, Email = email,
        ProfileId = profileId, LanguageLocaleKey = lang, LocaleSidKey = 'en_IN', TimeZoneSidKey = 'Asia/Kolkata',
        EmailEncodingKey = 'UTF-8',
        // New users get a CRM Content feature licence by default and the org has only a few.
        // LAMS uses Files, not Content libraries, so leave it off (LICENSE_LIMIT_EXCEEDED otherwise).
        UserPermissionsSFContentUser = false);
}

// ---------- 2a. Staff users ----------
List<User> toInsert = new List<User>();
for (List<String> s : staff) {
    if (existing.contains(s[0] + SUFFIX)) {
        System.debug('SKIP user exists: ' + s[0] + SUFFIX);
        continue;
    }
    User u = newUser(s[0], s[1], s[2], profiles.get(s[3]), 'en_US', email, SUFFIX);
    u.UserRoleId = roles.get(s[4]);
    u.setOptions(dmo);
    toInsert.add(u);
}
insert toInsert;
System.debug('Inserted staff users: ' + toInsert.size());

Map<String, User> byAlias = new Map<String, User>();
for (User u : [SELECT Id, Alias, ManagerId, Profile.UserLicense.Name FROM User WHERE Username LIKE :('%' + SUFFIX)]) {
    byAlias.put(u.Alias, u);
}

// Loan Officers report to the Credit Manager
List<User> managerUpdates = new List<User>();
for (String a : new List<String>{ 'psharma', 'rverma' }) {
    User u = byAlias.get(a);
    if (u != null && u.ManagerId != byAlias.get('adesai').Id) {
        managerUpdates.add(new User(Id = u.Id, ManagerId = byAlias.get('adesai').Id));
    }
}
update managerUpdates;

// ---------- 2b. Portal users (borrower Contacts from LAMS-016) ----------
Map<String, String> portalLang = new Map<String, String>{ 'AAAPS1001A' => 'en_US', 'AAAPN1002B' => 'hi' };
Set<Id> contactsWithUser = new Set<Id>();
for (User u : [SELECT ContactId FROM User WHERE ContactId != null]) {
    contactsWithUser.add(u.ContactId);
}
List<User> portal = new List<User>();
for (Contact c : [SELECT Id, FirstName, LastName, PAN__c FROM Contact WHERE PAN__c IN :portalLang.keySet()]) {
    if (contactsWithUser.contains(c.Id)) {
        System.debug('SKIP portal user exists for ' + c.FirstName + ' ' + c.LastName);
        continue;
    }
    String alias = (c.FirstName.left(1) + c.LastName).toLowerCase().left(8);
    User u = newUser(alias, c.FirstName, c.LastName, profiles.get('LAMS Borrower'), portalLang.get(c.PAN__c), email, SUFFIX);
    u.ContactId = c.Id;
    u.setOptions(dmo);
    portal.add(u);
}
// Not all-or-none: if the org can't create portal users yet, staff setup still completes.
for (Database.SaveResult sr : Database.insert(portal, false)) {
    System.debug(sr.isSuccess() ? 'Inserted portal user ' + sr.getId() : 'PORTAL USER FAILED: ' + sr.getErrors());
}

// ---------- 3. The running admin acts as the Credit Head ----------
User me = [SELECT Id, UserRoleId, UserPermissionsMarketingUser FROM User WHERE Id = :UserInfo.getUserId()];
if (me.UserRoleId != roles.get('Credit_Head') || !me.UserPermissionsMarketingUser) {
    update new User(Id = me.Id, UserRoleId = roles.get('Credit_Head'), UserPermissionsMarketingUser = true);
    System.debug('Admin: Credit_Head role and Marketing User set');
}

// ---------- 4. Permission set group and permission set assignments ----------
// [assignee Id, group DeveloperName or permission set Name, 'G' or 'P']
List<List<String>> wanted = new List<List<String>>{
    new List<String>{ me.Id, 'LAMS_Credit_Head_Group', 'G' },
    new List<String>{ me.Id, 'LAMS_Case_Access', 'P' },
    new List<String>{ byAlias.get('psharma').Id, 'LAMS_Loan_Officer_Group', 'G' },
    new List<String>{ byAlias.get('psharma').Id, 'LAMS_Sales_Access', 'P' },
    new List<String>{ byAlias.get('siyer').Id, 'LAMS_Operations_Group', 'G' },
    new List<String>{ byAlias.get('siyer').Id, 'LAMS_Case_Access', 'P' },
    new List<String>{ byAlias.get('adesai').Id, 'LAMS_Credit_Manager_Group', 'G' },
    new List<String>{ byAlias.get('rverma').Id, 'LAMS_Loan_Officer_Group', 'G' },
    new List<String>{ byAlias.get('mnair').Id, 'LAMS_Operations_Group', 'G' }
};
for (User u : [SELECT Id FROM User WHERE ContactId != null AND Username LIKE :('%' + SUFFIX)]) {
    wanted.add(new List<String>{ u.Id, 'LAMS_Borrower_Portal', 'P' });
}

Map<Id, String> licence = new Map<Id, String>();
for (User u : [SELECT Id, Profile.UserLicense.Name FROM User WHERE Id = :me.Id OR Username LIKE :('%' + SUFFIX)]) {
    licence.put(u.Id, u.Profile.UserLicense.Name);
}
Set<String> have = new Set<String>();
for (PermissionSetAssignment a : [SELECT AssigneeId, PermissionSetId, PermissionSetGroupId FROM PermissionSetAssignment
                                  WHERE AssigneeId IN :licence.keySet()]) {
    have.add(a.AssigneeId + '|' + (a.PermissionSetGroupId != null ? a.PermissionSetGroupId : a.PermissionSetId));
}

Set<String> fullLicenceOnly = new Set<String>{ 'LAMS_Sales_Access', 'LAMS_Case_Access' };
List<PermissionSetAssignment> psas = new List<PermissionSetAssignment>();
for (List<String> w : wanted) {
    Id assignee = w[0];
    Id target = w[2] == 'G' ? groups.get(w[1]) : permSets.get(w[1]);
    if (have.contains(assignee + '|' + target)) {
        System.debug('SKIP already assigned: ' + w[1] + ' -> ' + assignee);
        continue;
    }
    if (fullLicenceOnly.contains(w[1]) && licence.get(assignee) != 'Salesforce') {
        System.debug('SKIP ' + w[1] + ' needs a Salesforce licence; ' + assignee + ' has ' + licence.get(assignee));
        continue;
    }
    psas.add(w[2] == 'G'
        ? new PermissionSetAssignment(AssigneeId = assignee, PermissionSetGroupId = target)
        : new PermissionSetAssignment(AssigneeId = assignee, PermissionSetId = target));
}
insert psas;
System.debug('Inserted assignments: ' + psas.size());
