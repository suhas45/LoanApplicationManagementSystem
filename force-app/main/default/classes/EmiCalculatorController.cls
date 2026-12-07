/**
 * LAMS-034: active loan products for the emiCalculator product picker (standalone mode: utility bar, portal home).
 * The EMI itself is calculated in the browser (emiMath.js), so typing never calls the server (BR-04, NFR-02).
 * USER_MODE: the caller sees only the products and fields their own access allows.
 */
public with sharing class EmiCalculatorController {
    @AuraEnabled(cacheable=true)
    public static List<Loan_Product__c> getActiveProducts() {
        return [
            SELECT Id, Name, Product_Code__c, Interest_Rate__c, Min_Amount__c, Max_Amount__c, Min_Tenure__c, Max_Tenure__c
            FROM Loan_Product__c
            WHERE Active__c = TRUE
            WITH USER_MODE
            ORDER BY Name
        ];
    }
}
