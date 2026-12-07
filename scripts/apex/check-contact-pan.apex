// LAMS-008 checks: Contact borrower fields, PAN format rule, PAN duplicate rule.
// Run: sf apex run --file scripts/apex/check-contact-pan.apex --target-org Lams
// Everything is rolled back at the end, so no data is left behind.
Savepoint sp = Database.setSavepoint();
try {
    Id individualRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Individual_Borrower').getRecordTypeId();
    Account a1 = new Account(Name = 'Aarav Sharma', RecordTypeId = individualRt);
    Account a2 = new Account(Name = 'Second Person', RecordTypeId = individualRt);
    insert new List<Account>{ a1, a2 };

    // 1. First borrower with PAN ABCDE1234F saves; defaults apply.
    Contact c1 = new Contact(FirstName = 'Aarav', LastName = 'Sharma', Email = 'aarav@example.com', AccountId = a1.Id, PAN__c = 'ABCDE1234F');
    insert c1;
    Contact s = [SELECT Existing_EMI__c, KYC_Status__c, Preferred_Language__c, Pre_Approved__c FROM Contact WHERE Id = :c1.Id];
    System.debug('Saved ABCDE1234F. Defaults: Existing EMI=' + s.Existing_EMI__c + ', KYC=' + s.KYC_Status__c
        + ', language=' + s.Preferred_Language__c + ', pre-approved=' + s.Pre_Approved__c);
    System.assertEquals(0, s.Existing_EMI__c);
    System.assertEquals('Pending', s.KYC_Status__c);
    System.assertEquals('English', s.Preferred_Language__c);

    // 2. Same PAN, different person: blocked by the duplicate rule with its alert text.
    // 3. Same PAN, same name and email (also matches the standard Contact rule): still blocked by ours.
    Map<String, Contact> dupes = new Map<String, Contact>{
        'different person' => new Contact(FirstName = 'Other', LastName = 'Person', AccountId = a2.Id, PAN__c = 'ABCDE1234F'),
        'same name + email' => new Contact(FirstName = 'Aarav', LastName = 'Sharma', Email = 'aarav@example.com', AccountId = a2.Id, PAN__c = 'ABCDE1234F')
    };
    for (String label : dupes.keySet()) {
        Database.SaveResult r = Database.insert(dupes.get(label), false);
        System.assert(!r.isSuccess(), 'Duplicate PAN (' + label + ') should be blocked');
        Database.Error e = r.getErrors()[0];
        System.debug('Duplicate PAN, ' + label + ': ' + e.getStatusCode() + ' – ' + e.getMessage());
        System.assert(e instanceof Database.DuplicateError, 'Expected the duplicate rule, got ' + e.getStatusCode());
        System.assert(e.getMessage().contains('A borrower with this PAN already exists'), 'Wrong message: ' + e.getMessage());
    }

    // 4. Lowercase and malformed PANs are rejected by Contact_PAN_Format.
    for (String pan : new List<String>{ 'abcde1234f', 'ABC123' }) {
        Database.SaveResult r = Database.insert(new Contact(LastName = 'Bad ' + pan, AccountId = a2.Id, PAN__c = pan), false);
        System.assert(!r.isSuccess(), pan + ' should be rejected');
        System.debug('PAN "' + pan + '" rejected: ' + r.getErrors()[0].getStatusCode());
    }

    // 5. A Contact without a PAN saves (non-borrower contacts).
    insert new Contact(LastName = 'No PAN', AccountId = a2.Id);
    System.debug('Contact without PAN saved');

    // 6. Editing another Contact onto an existing PAN is blocked too (action on edit).
    Contact other = [SELECT Id FROM Contact WHERE LastName = 'No PAN' LIMIT 1];
    other.PAN__c = 'ABCDE1234F';
    Database.SaveResult u = Database.update(other, false);
    System.assert(!u.isSuccess(), 'Edit onto an existing PAN should be blocked');
    System.debug('Edit onto existing PAN blocked: ' + u.getErrors()[0].getStatusCode());

    // 7. The unique index is the hard guarantee: with the duplicate rule bypassed, the database still refuses.
    Database.DMLOptions opts = new Database.DMLOptions();
    opts.DuplicateRuleHeader.allowSave = true;
    Database.SaveResult hard = Database.insert(new Contact(LastName = 'Bypass', AccountId = a2.Id, PAN__c = 'ABCDE1234F'), opts);
    System.assert(!hard.isSuccess(), 'Unique index should still block');
    System.debug('With duplicate rule bypassed, unique index still blocks: ' + hard.getErrors()[0].getStatusCode());
    System.debug('OK: all LAMS-008 checks passed');
} finally {
    Database.rollback(sp);
}
