// LAMS-007 checks: Loan_Product__c + Product_Document__c.
// Run: sf apex run --file scripts/apex/check-loan-product.apex --target-org Lams
// Everything is rolled back at the end, so no data is left behind.
Savepoint sp = Database.setSavepoint();
try {
    // 1. A Personal Loan product with two checklist rows. Field defaults come from the metadata.
    Loan_Product__c pl = new Loan_Product__c(
        Name = 'Personal Loan', Product_Code__c = 'PL',
        Min_Amount__c = 50000, Max_Amount__c = 1500000, Min_Tenure__c = 12, Max_Tenure__c = 60,
        Interest_Rate__c = 14, Min_Credit_Score__c = 700, Min_Monthly_Income__c = 25000,
        Max_EMI_To_Income__c = 50, Max_Age_At_Maturity__c = 60, Processing_Fee__c = 2, Late_Fee__c = 2);
    insert pl;
    insert new List<Product_Document__c>{
        new Product_Document__c(Loan_Product__c = pl.Id, Document_Type__c = 'PAN Card'),
        new Product_Document__c(Loan_Product__c = pl.Id, Document_Type__c = 'Salary Slips')
    };
    Loan_Product__c saved = [SELECT Interest_Rate__c, Grace_Days__c, Active__c, Auto_Approve_Eligible__c,
                                    (SELECT Name, Document_Type__c, Mandatory__c FROM Product_Documents__r)
                             FROM Loan_Product__c WHERE Id = :pl.Id];
    System.debug('Saved PL: rate=' + saved.Interest_Rate__c + '%, grace days=' + saved.Grace_Days__c
        + ', active=' + saved.Active__c + ', auto-approve=' + saved.Auto_Approve_Eligible__c);
    for (Product_Document__c d : saved.Product_Documents__r) {
        System.debug('  checklist row ' + d.Name + ': ' + d.Document_Type__c + ', mandatory=' + d.Mandatory__c);
    }
    System.assertEquals(2, saved.Product_Documents__r.size());
    System.assertEquals(5, saved.Grace_Days__c, 'Grace days default');
    System.assert(saved.Product_Documents__r[0].Mandatory__c, 'Mandatory default');

    // 2. A second product with code PL (any case) is rejected by the unique check.
    for (String code : new List<String>{ 'PL', 'pl' }) {
        Loan_Product__c dup = pl.clone(false, true);
        dup.Name = 'Duplicate ' + code;
        dup.Product_Code__c = code;
        Database.SaveResult r = Database.insert(dup, false);
        System.assert(!r.isSuccess(), 'Duplicate code ' + code + ' should fail');
        System.debug('Duplicate "' + code + '" rejected: ' + r.getErrors()[0].getStatusCode());
    }

    // 3. A value outside the global value set is rejected (restricted picklist).
    Database.SaveResult bad = Database.insert(new Product_Document__c(Loan_Product__c = pl.Id, Document_Type__c = 'Passport'), false);
    System.assert(!bad.isSuccess(), 'Unknown document type should fail');
    System.debug('Unknown document type rejected: ' + bad.getErrors()[0].getStatusCode());

    // 4. Deleting the product deletes its checklist rows (master-detail cascade).
    delete pl;
    System.assertEquals(0, [SELECT COUNT() FROM Product_Document__c WHERE Loan_Product__c = :pl.Id]);
    System.debug('OK: deleting the product deleted its checklist rows');
} finally {
    Database.rollback(sp);
}
