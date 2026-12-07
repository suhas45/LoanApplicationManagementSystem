// LAMS-026: check the org-wide defaults and the two sharing rules. Read only: changes no data.
// Run: sf apex run --file scripts/apex/check-sharing.apex --target-org Lams
//
// Note: criteria-rule shares are written AFTER the transaction commits, so a test that inserts an application
// and looks for the share in the same transaction (or rolls back) never sees it. This script therefore checks
// an invariant over the applications already in the org. To test a status change, commit it first
// (sf data update record ...) and run this script again.

// 1. Org-wide defaults for the standard objects (Organization is the reliable source; EntityDefinition is not)
Organization org = [SELECT DefaultAccountAccess, DefaultContactAccess, DefaultOpportunityAccess, DefaultLeadAccess,
                           DefaultCaseAccess, DefaultCampaignAccess FROM Organization];
String owd = 'Account=' + org.DefaultAccountAccess + ' Contact=' + org.DefaultContactAccess + ' Opportunity=' + org.DefaultOpportunityAccess
    + ' Lead=' + org.DefaultLeadAccess + ' Case=' + org.DefaultCaseAccess + ' Campaign=' + org.DefaultCampaignAccess;
String expectedOwd = 'Account=None Contact=ControlledByParent Opportunity=None Lead=None Case=None Campaign=Read';
System.debug((owd == expectedOwd ? 'PASS ' : 'FAIL ') + 'standard OWDs ' + owd);

// 2. Criteria rule: exactly the Approved / Offer Accepted applications are shared Read with the Operations role
Id opsGroup = [SELECT Id FROM Group WHERE Type = 'Role' AND RelatedId IN (SELECT Id FROM UserRole WHERE DeveloperName = 'Operations_Officer')].Id;
Set<Id> sharedToOps = new Set<Id>();
for (Loan_Application__Share s : [SELECT ParentId FROM Loan_Application__Share WHERE UserOrGroupId = :opsGroup AND RowCause = 'Rule' AND AccessLevel = 'Read']) {
    sharedToOps.add(s.ParentId);
}
Integer wrong = 0, approved = 0, others = 0;
for (Loan_Application__c a : [SELECT Id, Name, Status__c FROM Loan_Application__c]) {
    Boolean shouldShare = (a.Status__c == 'Approved' || a.Status__c == 'Offer Accepted');
    if (shouldShare) approved++; else others++;
    if (shouldShare != sharedToOps.contains(a.Id)) {
        wrong++;
        System.debug('FAIL ' + a.Name + ' status ' + a.Status__c + ' shared with Operations=' + sharedToOps.contains(a.Id));
    }
}
System.debug((wrong == 0 ? 'PASS ' : 'FAIL ') + 'criteria rule: ' + approved + ' approved/offer-accepted shared, ' + others + ' others not shared');

// 3. Owner rule: every product is shared Read/Write with the Credit Head role
Id headGroup = [SELECT Id FROM Group WHERE Type = 'Role' AND RelatedId IN (SELECT Id FROM UserRole WHERE DeveloperName = 'Credit_Head')].Id;
Integer products = [SELECT COUNT() FROM Loan_Product__c];
Integer shared = [SELECT COUNT() FROM Loan_Product__Share WHERE UserOrGroupId = :headGroup AND RowCause = 'Rule' AND AccessLevel = 'Edit'];
System.debug((products == shared ? 'PASS ' : 'FAIL ') + 'products shared Edit with Credit Head role: ' + shared + ' / ' + products);
