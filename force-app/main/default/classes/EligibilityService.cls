/**
 * LAMS-043: the product's credit policy, applied the same way every time (O2). Five rules plus KYC give Pass, Refer
 * or Fail with every breach listed (BR-11, BR-12, BR-13).
 *
 * Runs only once a credit score exists: an application without one is Skipped and nothing is written (BR-11, AC-04).
 *
 * WITHOUT SHARING ON PURPOSE: called from KycService, which runs as the submitter (possibly a portal borrower), and
 * from the Override Credit Score flow (LAMS-044). It must read the borrower and product and write the result whatever
 * the caller can see. Queries and DML are explicit SYSTEM_MODE.
 *
 * check() is pure logic (no SOQL, no DML) so every boundary is tested in memory; evaluate() is the bulk wrapper:
 * one query, one update.
 */
public without sharing class EligibilityService {
    public static final String PASS = 'Pass';
    public static final String REFER = 'Refer';
    public static final String FAIL = 'Fail';
    public static final String SKIPPED = 'Skipped';
    public static final String KYC_REJECTED = 'Rejected';

    public class Request {
        @InvocableVariable(required=true label='Application Id')
        public Id applicationId;
    }

    public class Result {
        @InvocableVariable(label='Eligibility Result' description='Pass, Refer, Fail or Skipped (no credit score yet)')
        public String eligibilityResult;
        @InvocableVariable(label='Eligibility Notes')
        public String eligibilityNotes;
    }

    /** The result of check(): Pass, Refer or Fail, and one note per breach. */
    public class Outcome {
        public String result = PASS;
        public List<String> notes = new List<String>();

        private void hard(String note) {
            result = FAIL;
            notes.add(note);
        }

        private void soft(String note) {
            if (result == PASS) {
                result = REFER;
            }
            notes.add(note);
        }

        public String notesText() {
            return String.join(notes, '\n');
        }
    }

    // ---------------------------------------------------------------- entry points

    @InvocableMethod(label='Run Eligibility' description='Checks the product credit policy: Pass, Refer or Fail. Skipped without a credit score.' category='LAMS')
    public static List<Result> run(List<Request> requests) {
        Set<Id> ids = new Set<Id>();
        for (Request r : requests) {
            ids.add(r.applicationId);
        }
        Map<Id, Outcome> outcomes = evaluateAll(ids);
        List<Result> results = new List<Result>();
        for (Request r : requests) {
            Outcome o = outcomes.get(r.applicationId);
            Result res = new Result();
            res.eligibilityResult = o == null ? SKIPPED : o.result;
            res.eligibilityNotes = o == null ? null : o.notesText();
            results.add(res);
        }
        return results;
    }

    /** For Apex callers (KycService): result by application Id; Skipped when there is no credit score yet. */
    public static Map<Id, String> evaluate(Set<Id> applicationIds) {
        Map<Id, Outcome> outcomes = evaluateAll(applicationIds);
        Map<Id, String> results = new Map<Id, String>();
        for (Id appId : applicationIds) {
            results.put(appId, outcomes.containsKey(appId) ? outcomes.get(appId).result : SKIPPED);
        }
        return results;
    }

    // ---------------------------------------------------------------- rules (pure)

    /**
     * Label texts go through String.format (MessageFormat): arguments are passed as strings so numbers aren't
     * reformatted, and the texts must not contain an apostrophe (it starts a quoted section).
     *
     * All limits from the product, tolerances passed in. Values equal to a limit pass. Percent fields hold the number
     * shown (50 means 50%), so the tolerance in points is added directly.
     */
    @TestVisible
    static Outcome check(Loan_Application__c app, Contact borrower, Loan_Product__c product, Decimal scoreTolerance, Decimal ratioTolerance) {
        Outcome o = new Outcome();

        // Age at maturity: whole years from the date of birth to submission (or today) + tenure. Hard.
        if (borrower.Birthdate == null) {
            o.hard(missing(Contact.Birthdate));
        } else if (product.Max_Age_At_Maturity__c != null) {
            Date start = app.Submitted_Date__c == null ? Date.today() : app.Submitted_Date__c.date();
            Integer age = wholeYears(borrower.Birthdate, start.addMonths(app.Tenure__c == null ? 0 : app.Tenure__c.intValue()));
            if (age > product.Max_Age_At_Maturity__c) {
                o.hard(String.format(System.Label.LAMS_Elig_Age, new List<Object>{ String.valueOf(age), String.valueOf(product.Max_Age_At_Maturity__c.intValue()) }));
            }
        }

        // Minimum income. Hard.
        if (borrower.Monthly_Income__c == null) {
            o.hard(missing(Contact.Monthly_Income__c));
        } else if (product.Min_Monthly_Income__c != null && borrower.Monthly_Income__c < product.Min_Monthly_Income__c) {
            o.hard(String.format(System.Label.LAMS_Elig_Income, new List<Object>{ money(borrower.Monthly_Income__c), money(product.Min_Monthly_Income__c) }));
        }

        // Minimum score. Soft within the score tolerance.
        if (product.Min_Credit_Score__c != null && app.Credit_Score__c < product.Min_Credit_Score__c) {
            Boolean soft = product.Min_Credit_Score__c - app.Credit_Score__c <= scoreTolerance;
            String note = String.format(System.Label.LAMS_Elig_Score, new List<Object>{
                String.valueOf(app.Credit_Score__c.intValue()), String.valueOf(product.Min_Credit_Score__c.intValue()), severity(soft)
            });
            breach(o, soft, note);
        }

        // EMI to income (includes existing EMIs). Soft within the ratio tolerance.
        if (product.Max_EMI_To_Income__c != null) {
            ratioRule(o, app.EMI_To_Income__c, product.Max_EMI_To_Income__c, ratioTolerance, System.Label.LAMS_Elig_EMI_Ratio, Loan_Application__c.EMI_To_Income__c);
        }

        // LTV, only for products with a maximum (Home, Auto). Soft within the ratio tolerance.
        if (product.Max_LTV__c != null) {
            ratioRule(o, app.LTV__c, product.Max_LTV__c, ratioTolerance, System.Label.LAMS_Elig_LTV, Loan_Application__c.LTV__c);
        }

        // KYC Rejected fails whatever the rest says (BR-13).
        if (borrower.KYC_Status__c == KYC_REJECTED) {
            o.hard(System.Label.LAMS_Elig_KYC_Rejected);
        }
        return o;
    }

    // ---------------------------------------------------------------- data access

    private static Map<Id, Outcome> evaluateAll(Set<Id> applicationIds) {
        Map<Id, Outcome> outcomes = new Map<Id, Outcome>();
        if (applicationIds == null || applicationIds.isEmpty()) {
            return outcomes;
        }
        Decimal scoreTolerance = FeatureToggle.referScoreTolerance();
        Decimal ratioTolerance = FeatureToggle.referRatioTolerance();

        List<Loan_Application__c> updates = new List<Loan_Application__c>();
        for (Loan_Application__c app : [
            SELECT Id, Credit_Score__c, Tenure__c, Submitted_Date__c, EMI_To_Income__c, LTV__c,
                Borrower__r.Birthdate, Borrower__r.Monthly_Income__c, Borrower__r.KYC_Status__c,
                Loan_Product__r.Max_Age_At_Maturity__c, Loan_Product__r.Min_Monthly_Income__c, Loan_Product__r.Min_Credit_Score__c,
                Loan_Product__r.Max_EMI_To_Income__c, Loan_Product__r.Max_LTV__c
            FROM Loan_Application__c
            WHERE Id IN :applicationIds
            WITH SYSTEM_MODE
        ]) {
            if (app.Credit_Score__c == null || app.Borrower__r == null || app.Loan_Product__r == null) {
                continue; // Skipped: never evaluated without a score (BR-11, AC-04)
            }
            Outcome o = check(app, app.Borrower__r, app.Loan_Product__r, scoreTolerance, ratioTolerance);
            outcomes.put(app.Id, o);
            updates.add(new Loan_Application__c(
                Id = app.Id,
                Eligibility_Result__c = o.result,
                Eligibility_Notes__c = o.notesText(),
                Eligibility_Run_Date__c = System.now()
            ));
        }
        if (!updates.isEmpty()) {
            List<Database.SaveResult> saved = Database.update(updates, false, AccessLevel.SYSTEM_MODE);
            for (Integer i = 0; i < saved.size(); i++) {
                if (!saved[i].isSuccess()) {
                    System.debug(LoggingLevel.ERROR, 'Eligibility not saved on ' + updates[i].Id + ': ' + saved[i].getErrors());
                }
            }
        }
        return outcomes;
    }

    // ---------------------------------------------------------------- helpers

    private static void ratioRule(Outcome o, Decimal value, Decimal max, Decimal tolerance, String label, Schema.SObjectField field) {
        if (value == null) {
            o.hard(missing(field));
        } else if (value > max) {
            Boolean soft = value - max <= tolerance;
            breach(o, soft, String.format(label, new List<Object>{ String.valueOf(value.setScale(2)), String.valueOf(max.setScale(2)), severity(soft) }));
        }
    }

    private static void breach(Outcome o, Boolean soft, String note) {
        if (soft) {
            o.soft(note);
        } else {
            o.hard(note);
        }
    }

    private static String severity(Boolean soft) {
        return soft ? System.Label.LAMS_Elig_Soft : System.Label.LAMS_Elig_Hard;
    }

    private static String missing(Schema.SObjectField field) {
        return String.format(System.Label.LAMS_Elig_Missing, new List<Object>{ field.getDescribe().getLabel() });
    }

    private static String money(Decimal amount) {
        return amount.setScale(0).format();
    }

    @TestVisible
    private static Integer wholeYears(Date birth, Date onDate) {
        Integer years = onDate.year() - birth.year();
        if (onDate < birth.addYears(years)) {
            years--;
        }
        return years;
    }
}
