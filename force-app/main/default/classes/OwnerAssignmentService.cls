/**
 * LAMS-037: least-loaded assignment (BR-07, BR-33).
 *  - Application → the active Loan Officer with the fewest open applications (Submitted, Document Review, Under Review).
 *    Owning the record puts it under that officer in the role hierarchy, so their Credit Manager sees it too. A queue
 *    owner would not do that (§11).
 *  - Loan → the active Operations Officer with the fewest Pending Disbursement + Active loans (Assigned_Officer__c).
 *
 * WITHOUT SHARING ON PURPOSE: balancing workload means counting every officer's records, not only the ones the running
 * user (a portal borrower, the Automated Process user) can see. The class only reads; it never writes records.
 *
 * WITH SYSTEM_MODE on every query: when a portal borrower submits, this runs as that borrower, and external users
 * can't see the User.UserRole relationship at all ("Didn't understand relationship 'UserRole'"), which `without sharing`
 * doesn't change. System mode does. Found by the AC-06 test in LAMS-038.
 *
 * No DML: it returns the user Id and the calling flow writes OwnerId / Assigned_Officer__c in its own update.
 * Two SOQL queries per mode, whatever the number of records. Ties go to the lowest User Id, so results are repeatable.
 */
public without sharing class OwnerAssignmentService {
    public static final String MODE_APPLICATION = 'Application';
    public static final String MODE_LOAN = 'Loan';

    /** Role developer names from LAMS-022. */
    public static final String LOAN_OFFICER_ROLE = 'Loan_Officer';
    public static final String OPERATIONS_OFFICER_ROLE = 'Operations_Officer';

    public static final Set<String> OPEN_APPLICATION_STATUSES = new Set<String>{ 'Submitted', 'Document Review', 'Under Review' };
    public static final Set<String> OPEN_LOAN_STATUSES = new Set<String>{ 'Pending Disbursement', 'Active' };

    /**
     * Tests only: limits the candidates to the test's own users. Users are not isolated in tests, so the org's real
     * officers would otherwise compete (with zero visible workload). The role and IsActive filters still apply.
     */
    @TestVisible
    private static Set<Id> candidatePool;

    public class Request {
        @InvocableVariable(required=true label='Mode' description='Application | Loan')
        public String mode;
        @InvocableVariable(required=true label='Record Id' description='The application (mode Application) or loan (mode Loan)')
        public Id recordId;
    }

    public class Result {
        @InvocableVariable(label='Assigned User Id' description='Blank when no officer is available; keep the current owner')
        public Id assignedUserId;
    }

    @InvocableMethod(label='Assign Officer' category='LAMS' description='mode Application → Loan Officer; mode Loan → Operations Officer')
    public static List<Result> assign(List<Request> requests) {
        List<Id> applicationIds = new List<Id>();
        List<Id> loanIds = new List<Id>();
        for (Request r : requests) {
            if (r.mode == MODE_APPLICATION) {
                checkObject(r.recordId, Loan_Application__c.SObjectType, r.mode);
                applicationIds.add(r.recordId);
            } else if (r.mode == MODE_LOAN) {
                checkObject(r.recordId, Loan__c.SObjectType, r.mode);
                loanIds.add(r.recordId);
            } else {
                throw new IllegalArgumentException('Unknown mode: ' + r.mode + ' (use Application or Loan)');
            }
        }
        Map<Id, Id> picked = new Map<Id, Id>();
        if (!applicationIds.isEmpty()) {
            picked.putAll(assignLoanOfficers(applicationIds));
        }
        if (!loanIds.isEmpty()) {
            picked.putAll(assignOperationsOfficers(loanIds));
        }
        List<Result> results = new List<Result>();
        for (Request r : requests) {
            Result res = new Result();
            res.assignedUserId = picked.get(r.recordId);
            results.add(res);
        }
        return results;
    }

    /** Application Id → Loan Officer Id (null when there is no active Loan Officer). */
    public static Map<Id, Id> assignLoanOfficers(List<Id> applicationIds) {
        List<User> officers = candidates(LOAN_OFFICER_ROLE);
        Map<Id, Integer> load = zeroLoad(officers);
        for (AggregateResult ar : [
            SELECT OwnerId owner, COUNT(Id) total
            FROM Loan_Application__c
            WHERE Status__c IN :OPEN_APPLICATION_STATUSES AND OwnerId IN :load.keySet()
            WITH SYSTEM_MODE
            GROUP BY OwnerId
        ]) {
            load.put((Id) ar.get('owner'), (Integer) ar.get('total'));
        }
        return spread(applicationIds, officers, load, LOAN_OFFICER_ROLE);
    }

    /** Loan Id → Operations Officer Id (null when there is no active Operations Officer). */
    public static Map<Id, Id> assignOperationsOfficers(List<Id> loanIds) {
        List<User> officers = candidates(OPERATIONS_OFFICER_ROLE);
        Map<Id, Integer> load = zeroLoad(officers);
        for (AggregateResult ar : [
            SELECT Assigned_Officer__c officer, COUNT(Id) total
            FROM Loan__c
            WHERE Status__c IN :OPEN_LOAN_STATUSES AND Assigned_Officer__c IN :load.keySet()
            WITH SYSTEM_MODE
            GROUP BY Assigned_Officer__c
        ]) {
            load.put((Id) ar.get('officer'), (Integer) ar.get('total'));
        }
        return spread(loanIds, officers, load, OPERATIONS_OFFICER_ROLE);
    }

    // ---------------------------------------------------------------- helpers

    /** Active users in the role, lowest Id first (the tie-break). */
    private static List<User> candidates(String roleDeveloperName) {
        List<User> users = new List<User>();
        for (User u : [SELECT Id FROM User WHERE IsActive = TRUE AND UserRole.DeveloperName = :roleDeveloperName WITH SYSTEM_MODE ORDER BY Id]) {
            if (candidatePool == null || candidatePool.contains(u.Id)) {
                users.add(u);
            }
        }
        return users;
    }

    private static Map<Id, Integer> zeroLoad(List<User> officers) {
        Map<Id, Integer> load = new Map<Id, Integer>();
        for (User u : officers) {
            load.put(u.Id, 0);
        }
        return load;
    }

    /** Each record goes to the least-loaded officer, whose count then goes up by one, so a batch spreads evenly. */
    private static Map<Id, Id> spread(List<Id> recordIds, List<User> officers, Map<Id, Integer> load, String role) {
        Map<Id, Id> picked = new Map<Id, Id>();
        if (officers.isEmpty()) {
            System.debug(LoggingLevel.ERROR, 'OwnerAssignmentService: no active user in role ' + role + '; ' + recordIds.size() + ' record(s) keep their owner');
            for (Id recordId : recordIds) {
                picked.put(recordId, null);
            }
            return picked;
        }
        for (Id recordId : recordIds) {
            Id best = null;
            for (User u : officers) {
                // Strict "<" keeps the first (lowest Id) officer on a tie.
                if (best == null || load.get(u.Id) < load.get(best)) {
                    best = u.Id;
                }
            }
            picked.put(recordId, best);
            load.put(best, load.get(best) + 1);
        }
        return picked;
    }

    private static void checkObject(Id recordId, Schema.SObjectType expected, String mode) {
        if (recordId == null || recordId.getSObjectType() != expected) {
            throw new IllegalArgumentException('Mode ' + mode + ' needs a ' + expected + ' Id, got ' + recordId);
        }
    }
}
