/**
 * Shared test data for LAMS tests (BRD §14 Tests). Started in LAMS-033.
 * Methods named create… insert the record; methods named new… return it unsaved so the test can change it first.
 * No hardcoded Ids: record types, profiles, groups and permission sets are looked up by name.
 */
@IsTest
public class TestDataFactory {
    /** §5 seed values for the four products. */
    private static final Map<String, Map<String, Object>> PRODUCTS = new Map<String, Map<String, Object>>{
        'PL' => new Map<String, Object>{
            'Name' => 'Personal Loan', 'Min_Amount__c' => 50000, 'Max_Amount__c' => 1000000, 'Min_Tenure__c' => 12,
            'Max_Tenure__c' => 60, 'Interest_Rate__c' => 14, 'Min_Credit_Score__c' => 700, 'Min_Monthly_Income__c' => 25000,
            'Max_EMI_To_Income__c' => 50, 'Max_Age_At_Maturity__c' => 60, 'Processing_Fee__c' => 2, 'Late_Fee__c' => 2,
            'Grace_Days__c' => 5, 'Requires_Field_Verification__c' => false, 'Auto_Approve_Eligible__c' => true,
            'Record_Type_Name__c' => 'Personal'
        },
        'HL' => new Map<String, Object>{
            'Name' => 'Home Loan', 'Min_Amount__c' => 1000000, 'Max_Amount__c' => 50000000, 'Min_Tenure__c' => 60,
            'Max_Tenure__c' => 360, 'Interest_Rate__c' => 9, 'Min_Credit_Score__c' => 720, 'Min_Monthly_Income__c' => 50000,
            'Max_EMI_To_Income__c' => 55, 'Max_LTV__c' => 80, 'Max_Age_At_Maturity__c' => 70, 'Processing_Fee__c' => 0.5,
            'Late_Fee__c' => 2, 'Grace_Days__c' => 5, 'Requires_Field_Verification__c' => true,
            'Auto_Approve_Eligible__c' => false, 'Record_Type_Name__c' => 'Home'
        },
        'AL' => new Map<String, Object>{
            'Name' => 'Auto Loan', 'Min_Amount__c' => 100000, 'Max_Amount__c' => 5000000, 'Min_Tenure__c' => 12,
            'Max_Tenure__c' => 84, 'Interest_Rate__c' => 11, 'Min_Credit_Score__c' => 680, 'Min_Monthly_Income__c' => 30000,
            'Max_EMI_To_Income__c' => 50, 'Max_LTV__c' => 85, 'Max_Age_At_Maturity__c' => 65, 'Processing_Fee__c' => 1,
            'Late_Fee__c' => 2, 'Grace_Days__c' => 5, 'Requires_Field_Verification__c' => false,
            'Auto_Approve_Eligible__c' => false, 'Record_Type_Name__c' => 'Auto'
        },
        'BL' => new Map<String, Object>{
            'Name' => 'Small-Business Loan', 'Min_Amount__c' => 200000, 'Max_Amount__c' => 10000000, 'Min_Tenure__c' => 12,
            'Max_Tenure__c' => 60, 'Interest_Rate__c' => 15, 'Min_Credit_Score__c' => 700, 'Min_Monthly_Income__c' => 75000,
            'Max_EMI_To_Income__c' => 60, 'Max_Age_At_Maturity__c' => 65, 'Processing_Fee__c' => 2, 'Late_Fee__c' => 2,
            'Grace_Days__c' => 5, 'Requires_Field_Verification__c' => true, 'Auto_Approve_Eligible__c' => false,
            'Record_Type_Name__c' => 'Business'
        }
    };

    /** Org-default LAMS_Settings__c with the §12 defaults. Custom setting data is invisible to tests, so seed it. */
    public static LAMS_Settings__c createSettings() {
        LAMS_Settings__c s = new LAMS_Settings__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Auto_Approve_Enabled__c = false,
            Auto_Approve_Max_Amount__c = 500000,
            Second_Approval_Threshold__c = 2500000,
            Secured_Review_Enabled__c = true,
            Bureau_Mock_Mode__c = true,
            KYC_Mock_Mode__c = true,
            Payout_Mock_Mode__c = true,
            SMS_Enabled__c = false,
            Partner_API_Enabled__c = false,
            Event_Publishing_Enabled__c = true,
            Core_Banking_Sync_Enabled__c = false,
            Late_Fees_Enabled__c = true,
            Portal_Enabled__c = true,
            Agentforce_Enabled__c = false,
            Data_Cloud_Enabled__c = false,
            Offer_Validity_Days__c = 15,
            Application_Expiry_Days__c = 30,
            KYC_Reuse_Months__c = 12,
            Refer_Score_Tolerance__c = 20,
            Refer_Ratio_Tolerance__c = 5,
            Approval_Reminder_Days__c = 2,
            Callback_Rate_Limit__c = 3
        );
        insert s;
        return s;
    }

    /** Inserted product with the §5 values for PL, HL, AL or BL. */
    public static Loan_Product__c createProduct(String code) {
        Map<String, Object> values = PRODUCTS.get(code);
        Assert.isNotNull(values, 'Unknown product code ' + code);
        Loan_Product__c p = new Loan_Product__c(Product_Code__c = code, Active__c = true);
        for (String field : values.keySet()) {
            p.put(field, values.get(field));
        }
        insert p;
        return p;
    }

    /** Inserted individual borrower: an Individual Borrower Account plus its Contact. Returns the Contact. */
    public static Contact createBorrower(String pan) {
        return createBorrowerContact(pan, 'Individual_Borrower', 'Test Borrower ' + pan);
    }

    /** Inserted Business Borrower Account plus its director Contact. Returns the Contact. */
    public static Contact createBusinessBorrower(String pan) {
        return createBorrowerContact(pan, 'Business_Borrower', 'Test Business ' + pan);
    }

    private static Contact createBorrowerContact(String pan, String recordType, String accountName) {
        Account acc = new Account(
            Name = accountName,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId()
        );
        insert acc;
        Contact c = new Contact(
            AccountId = acc.Id,
            FirstName = 'Test',
            LastName = 'Borrower ' + pan,
            PAN__c = pan,
            Birthdate = Date.newInstance(1990, 4, 12),
            Monthly_Income__c = 80000,
            KYC_Status__c = 'Verified'
        );
        insert c;
        return c;
    }

    /** Inserted document checklist (Product_Document__c) for the product, as seeded for Personal Loan in LAMS-016: 4 mandatory, ITR optional. */
    public static List<Product_Document__c> createChecklist(Loan_Product__c p) {
        List<Product_Document__c> rows = new List<Product_Document__c>();
        Map<String, Boolean> types = new Map<String, Boolean>{
            'PAN Card' => true,
            'Address Proof' => true,
            'Salary Slips' => true,
            'Bank Statement' => true,
            'ITR' => false
        };
        for (String t : types.keySet()) {
            rows.add(new Product_Document__c(Loan_Product__c = p.Id, Document_Type__c = t, Mandatory__c = types.get(t)));
        }
        insert rows;
        return rows;
    }

    /** Unsaved application with the record type that matches the product. */
    public static Loan_Application__c newApplication(Loan_Product__c p, Contact b, Decimal amount, Integer tenure, String status) {
        String rt = [SELECT Record_Type_Name__c FROM Loan_Product__c WHERE Id = :p.Id].Record_Type_Name__c;
        return new Loan_Application__c(
            RecordTypeId = Schema.SObjectType.Loan_Application__c.getRecordTypeInfosByDeveloperName().get(rt).getRecordTypeId(),
            Loan_Product__c = p.Id,
            Borrower__c = b.Id,
            Amount__c = amount,
            Tenure__c = tenure,
            Status__c = status
        );
    }

    /** Inserted document on the application. */
    public static Application_Document__c createDocument(Loan_Application__c a, Boolean mandatory, String status) {
        Application_Document__c d = new Application_Document__c(
            Loan_Application__c = a.Id,
            Document_Type__c = 'PAN Card',
            Mandatory__c = mandatory,
            Status__c = status
        );
        insert d;
        return d;
    }

    /** Inserted loan for the application, Pending Disbursement. */
    public static Loan__c createLoan(Loan_Application__c a) {
        Loan__c l = new Loan__c(
            Loan_Application__c = a.Id,
            Borrower__c = a.Borrower__c,
            Loan_Product__c = a.Loan_Product__c,
            Application_Key__c = String.valueOf(a.Id),
            Principal__c = a.Amount__c,
            Status__c = 'Pending Disbursement'
        );
        insert l;
        return l;
    }

    /** Unsaved instalment number no, due no months from today. */
    public static EMI_Instalment__c newInstalment(Loan__c l, Integer no) {
        return new EMI_Instalment__c(Loan__c = l.Id, Instalment_No__c = no, Due_Date__c = Date.today().addMonths(no), EMI_Amount__c = 8979);
    }

    /** Unsaved successful online payment. */
    public static Payment__c newPayment(Loan__c l, Decimal amount, String reference) {
        return new Payment__c(
            Loan__c = l.Id,
            Amount__c = amount,
            Reference__c = reference,
            Payment_Date__c = Date.today(),
            Mode__c = 'Online',
            Status__c = 'Success'
        );
    }

    /**
     * Inserted English-language user on the profile, with a permission set group (by DeveloperName) or a permission
     * set (by Name). Group permissions are calculated asynchronously: call Test.calculatePermissionSetGroup before
     * System.runAs in each test method. A full Salesforce-licence user can fail with LICENSE_LIMIT_EXCEEDED in Lams;
     * prefer 'LAMS Internal Platform User' where the job allows it.
     */
    public static User createUser(String profileName, String groupOrPermSetName) {
        String stamp = String.valueOf(Crypto.getRandomInteger()).remove('-') + String.valueOf(Datetime.now().getTime()).right(6);
        User u = new User(
            LastName = groupOrPermSetName.left(40),
            Alias = ('u' + stamp).left(8),
            Email = 'lams.test@example.com',
            Username = 'lams.test.' + stamp + '@lams-test.example.com',
            ProfileId = [SELECT Id FROM Profile WHERE Name = :profileName].Id,
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_IN',
            TimeZoneSidKey = 'Asia/Kolkata'
        );
        // Users and assignments are setup objects: keep them apart from the test's data (mixed DML).
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            List<PermissionSetGroup> groups = [SELECT Id FROM PermissionSetGroup WHERE DeveloperName = :groupOrPermSetName];
            PermissionSetAssignment psa = new PermissionSetAssignment(AssigneeId = u.Id);
            if (!groups.isEmpty()) {
                psa.PermissionSetGroupId = groups[0].Id;
            } else {
                psa.PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :groupOrPermSetName].Id;
            }
            insert psa;
        }
        return u;
    }
}
