// LAMS-094 smoke test: borrower record types on Account.
// Run: sf apex run --file scripts/apex/check-borrower-record-types.apex --target-org Lams
// Creates one Individual Borrower Account with one Contact, checks it, then deletes it (the Contact goes with it).
Map<String, Schema.RecordTypeInfo> rts = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
for (String dev : new List<String>{ 'Individual_Borrower', 'Business_Borrower' }) {
    Schema.RecordTypeInfo rt = rts.get(dev);
    System.assert(rt != null, dev + ' record type is missing');
    System.debug(dev + ': active=' + rt.isActive() + ', available to me=' + rt.isAvailable() + ', my default=' + rt.isDefaultRecordTypeMapping());
}
System.assert(rts.get('Individual_Borrower').isDefaultRecordTypeMapping(), 'Individual Borrower should be the default');

Account a = new Account(Name = 'Test Borrower', RecordTypeId = rts.get('Individual_Borrower').getRecordTypeId());
insert a;
Contact c = new Contact(FirstName = 'Test', LastName = 'Borrower', AccountId = a.Id);
insert c;
Account saved = [SELECT RecordType.DeveloperName, (SELECT Id FROM Contacts) FROM Account WHERE Id = :a.Id];
System.debug('Saved: record type=' + saved.RecordType.DeveloperName + ', contacts=' + saved.Contacts.size());
System.assertEquals(1, saved.Contacts.size());

delete a; // deletes its Contact too
System.assertEquals(0, [SELECT COUNT() FROM Contact WHERE Id = :c.Id], 'Contact should be deleted with its Account');
System.debug('OK: Account and its Contact deleted together');
