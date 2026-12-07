// LAMS-029 step 2: the demo borrowers' Accounts are owned by Priya Sharma (a user with a role, needed for portal users),
// and Borrower 2 prefers Hindi (BR-54). Run after create-test-users.apex: Account/Contact DML can't share a
// transaction with User DML (mixed DML). Safe to re-run.
// Run:  sf apex run --file scripts/apex/set-borrower-account-owner.apex --target-org Lams

User priya = [SELECT Id FROM User WHERE Username = 'psharma@lams-ssv.demo' AND IsActive = true];

List<Account> accounts = new List<Account>();
List<Contact> contacts = new List<Contact>();
for (Contact c : [SELECT Id, PAN__c, Preferred_Language__c, AccountId, Account.OwnerId FROM Contact
                  WHERE PAN__c IN ('AAAPS1001A', 'AAAPN1002B')]) {
    if (c.Account.OwnerId != priya.Id) {
        accounts.add(new Account(Id = c.AccountId, OwnerId = priya.Id));
    }
    if (c.PAN__c == 'AAAPN1002B' && c.Preferred_Language__c != 'Hindi') {
        contacts.add(new Contact(Id = c.Id, Preferred_Language__c = 'Hindi'));
    }
}
update accounts;
update contacts;
System.debug('Accounts re-owned: ' + accounts.size() + ', contacts set to Hindi: ' + contacts.size());
