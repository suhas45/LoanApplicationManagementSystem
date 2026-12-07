/** LAMS-034: EmiCalculatorController returns active products only, sorted by name. */
@IsTest
private class EmiCalculatorControllerTest {
    @IsTest
    static void returnsOnlyActiveProductsSortedByName() {
        TestDataFactory.createProduct('PL');
        TestDataFactory.createProduct('HL');
        Loan_Product__c retired = TestDataFactory.createProduct('AL');
        retired.Active__c = false;
        update retired;

        Test.startTest();
        List<Loan_Product__c> products = EmiCalculatorController.getActiveProducts();
        Test.stopTest();

        Assert.areEqual(2, products.size(), 'The inactive Auto Loan is left out');
        Assert.areEqual('Home Loan', products[0].Name, 'Sorted by name');
        Assert.areEqual('Personal Loan', products[1].Name);
        Assert.areEqual(14, products[1].Interest_Rate__c, 'Rate and bounds come back for the calculator');
        Assert.areEqual(50000, products[1].Min_Amount__c);
        Assert.areEqual(60, products[1].Max_Tenure__c);
    }

    @IsTest
    static void returnsEmptyListWhenNoActiveProducts() {
        Assert.areEqual(0, EmiCalculatorController.getActiveProducts().size());
    }
}
