/**
 * LAMS-041: fetches the credit score after submission (BR-10), logs every call (BR-65), retries failures (BR-66) and,
 * after the last retry, flags the application for a manual score (BR-15). KYC always follows in the chain (§14).
 *
 * Started by the Application Submitted flow (invocable "Request Credit Score") and by IntegrationRetryBatch (LAMS-072)
 * through retry(). Inside a job the order is fixed: ALL callouts, then the business DML, then IntegrationLogger.flush(),
 * then the KYC enqueue. Any DML before a callout throws "You have uncommitted work pending".
 *
 * WITHOUT SHARING ON PURPOSE: the job runs as whoever submitted, possibly a portal borrower, who can neither edit
 * Credit_Score__c nor see the owner's tasks. Queries and DML are therefore also run in explicit SYSTEM_MODE.
 *
 * Mock mode (Bureau_Mock_Mode__c, read through FeatureToggle): no callout; the response is Integration_Setting__mdt
 * Credit_Bureau.Mock_Response__c and the call is still logged. Off: POST through the Credit_Bureau Named Credential.
 */
public without sharing class CreditBureauService implements Queueable, Database.AllowsCallouts, IntegrationRetryable {
    public static final String INTEGRATION = 'Credit_Bureau';
    public static final String SOURCE_BUREAU = 'Bureau';
    /** 50 callouts per job: under the 100-callout limit (C2); 200 submissions → 4 jobs. */
    public static final Integer CHUNK_SIZE = 50;
    public static final Integer MIN_SCORE = 300;
    public static final Integer MAX_SCORE = 900;

    /** Set when KYC is (or, in a test, would be) enqueued: a running test can't chain queueables. */
    @TestVisible
    private static Boolean kycEnqueued = false;

    private Set<Id> applicationIds;

    /** IntegrationRetryBatch creates the service by name: Type.forName('CreditBureauService').newInstance(). */
    public CreditBureauService() {
        this(new Set<Id>());
    }

    public CreditBureauService(Set<Id> applicationIds) {
        this.applicationIds = applicationIds == null ? new Set<Id>() : new Set<Id>(applicationIds);
    }

    /** One job per 50 applications. A bulk submit of 200 runs one flow action call with 200 Ids → 4 jobs. */
    @InvocableMethod(label='Request Credit Score' description='Fetches the credit score asynchronously, then starts KYC.' category='LAMS')
    public static void enqueue(List<Id> applicationIds) {
        Set<Id> chunk = new Set<Id>();
        for (Id appId : new Set<Id>(applicationIds == null ? new List<Id>() : applicationIds)) {
            if (appId == null) {
                continue;
            }
            chunk.add(appId);
            if (chunk.size() == CHUNK_SIZE) {
                System.enqueueJob(new CreditBureauService(chunk));
                chunk = new Set<Id>();
            }
        }
        if (!chunk.isEmpty()) {
            System.enqueueJob(new CreditBureauService(chunk));
        }
    }

    // ---------------------------------------------------------------- first attempt (queueable)

    public void execute(QueueableContext ctx) {
        if (applicationIds.isEmpty()) {
            return;
        }
        Integration_Setting__mdt setting = setting();

        // 1 Call: every callout before any DML.
        Map<Id, Integration_Log__c> logs = new Map<Id, Integration_Log__c>();
        List<Loan_Application__c> scored = new List<Loan_Application__c>();
        for (Loan_Application__c app : unscored(applicationIds)) {
            Integration_Log__c log = IntegrationLogger.start(INTEGRATION, IntegrationLogger.OUTBOUND, app.Id);
            Outcome o = call(app, setting, log.Correlation_Id__c);
            if (o.score != null) {
                IntegrationLogger.success(log, o.httpStatus, o.request, o.response);
                scored.add(new Loan_Application__c(Id = app.Id, Credit_Score__c = o.score, Credit_Score_Source__c = SOURCE_BUREAU));
                logs.put(app.Id, log);
            } else {
                IntegrationLogger.failure(log, o.httpStatus, o.request, o.response);
            }
        }

        // 2 Business DML (one statement), 3 logs (one statement), 4 chain.
        for (Id failedSave : save(scored)) {
            Integration_Log__c log = logs.get(failedSave);
            IntegrationLogger.failure(log, log.HTTP_Status__c?.intValue(), log.Request__c, 'Score received but not saved: ' + log.Response__c);
        }
        IntegrationLogger.flush();
        enqueueKyc(applicationIds);
    }

    // ---------------------------------------------------------------- retry (IntegrationRetryable)

    /** One failed log per transaction. Rebuilt from Related_Record_Id__c, never from the masked Request__c. */
    public void retry(Integration_Log__c failedLog) {
        Integration_Setting__mdt setting = setting();
        Id appId = Id.valueOf(failedLog.Related_Record_Id__c);
        List<Loan_Application__c> apps = load(new Set<Id>{ appId });

        if (!apps.isEmpty() && apps[0].Credit_Score__c != null) {
            // Already scored meanwhile (manual override): nothing to fetch, stop retrying.
            IntegrationLogger.retried(failedLog, true, null, null, 'Credit score already present, no call made');
            IntegrationLogger.flush();
            return;
        }

        Outcome o = apps.isEmpty()
            ? new Outcome(null, null, 'Application ' + appId + ' not found')
            : call(apps[0], setting, failedLog.Correlation_Id__c);
        Boolean succeeded = o.score != null;
        if (succeeded) {
            succeeded = save(new List<Loan_Application__c>{
                new Loan_Application__c(Id = appId, Credit_Score__c = o.score, Credit_Score_Source__c = SOURCE_BUREAU)
            }).isEmpty();
        }
        IntegrationLogger.retried(failedLog, succeeded, o.httpStatus, o.request, o.response);

        if (succeeded) {
            IntegrationLogger.flush();
            enqueueKyc(new Set<Id>{ appId });
        } else {
            if (setting.Max_Retries__c != null && failedLog.Retry_Count__c >= setting.Max_Retries__c) {
                flagForManualOverride(new Set<Id>{ appId });
            }
            IntegrationLogger.flush();
        }
    }

    // ---------------------------------------------------------------- manual override (BR-15, AC-05)

    /** One open High-priority Task per application for its owner; none if an open one with the same subject exists. */
    public static void flagForManualOverride(Set<Id> applicationIds) {
        if (applicationIds == null || applicationIds.isEmpty()) {
            return;
        }
        String subject = System.Label.LAMS_Task_Manual_Score_Needed;
        Set<Id> alreadyFlagged = new Set<Id>();
        for (Task t : [SELECT WhatId FROM Task WHERE WhatId IN :applicationIds AND Subject = :subject AND IsClosed = FALSE WITH SYSTEM_MODE]) {
            alreadyFlagged.add(t.WhatId);
        }
        List<Task> tasks = new List<Task>();
        for (Loan_Application__c app : [SELECT Id, OwnerId FROM Loan_Application__c WHERE Id IN :applicationIds WITH SYSTEM_MODE]) {
            if (!alreadyFlagged.contains(app.Id)) {
                tasks.add(new Task(OwnerId = app.OwnerId, WhatId = app.Id, Subject = subject, ActivityDate = Date.today(), Priority = 'High'));
            }
        }
        if (!tasks.isEmpty()) {
            for (Database.SaveResult r : Database.insert(tasks, false, AccessLevel.SYSTEM_MODE)) {
                if (!r.isSuccess()) {
                    System.debug(LoggingLevel.ERROR, 'Manual score task not created: ' + r.getErrors());
                }
            }
        }
    }

    // ---------------------------------------------------------------- helpers

    /** The result of one call (or one mock answer). score is null for any failure. */
    private class Outcome {
        Integer score;
        Integer httpStatus;
        String request;
        String response;

        Outcome(Integer httpStatus, String request, String response) {
            this.httpStatus = httpStatus;
            this.request = request;
            this.response = response;
        }
    }

    /**
     * By SOQL, not getInstance(): getInstance() cuts the Long Text Mock_Response__c to 255 characters. WITH SYSTEM_MODE
     * because a portal borrower's job can't otherwise see the custom metadata type ("not supported").
     */
    private static Integration_Setting__mdt setting() {
        return [
            SELECT Named_Credential__c, Path__c, Timeout_Ms__c, Max_Retries__c, Mock_Response__c
            FROM Integration_Setting__mdt
            WHERE DeveloperName = :INTEGRATION
            WITH SYSTEM_MODE
            LIMIT 1
        ];
    }

    private static List<Loan_Application__c> load(Set<Id> ids) {
        return [
            SELECT Id, Credit_Score__c, Borrower__r.PAN__c, Borrower__r.FirstName, Borrower__r.LastName, Borrower__r.Birthdate
            FROM Loan_Application__c
            WHERE Id IN :ids
            WITH SYSTEM_MODE
        ];
    }

    /** Applications still without a score: a second job for the same Ids does no second call. */
    private static List<Loan_Application__c> unscored(Set<Id> ids) {
        List<Loan_Application__c> result = new List<Loan_Application__c>();
        for (Loan_Application__c app : load(ids)) {
            if (app.Credit_Score__c == null) {
                result.add(app);
            }
        }
        return result;
    }

    /** The request matches the LAMS-006 mock: the 9th PAN character picks the answer (9 → 503, 8 → 685). */
    private static Outcome call(Loan_Application__c app, Integration_Setting__mdt setting, String correlationId) {
        String body = JSON.serialize(new Map<String, Object>{
            'pan' => app.Borrower__r.PAN__c,
            'firstName' => app.Borrower__r.FirstName,
            'lastName' => app.Borrower__r.LastName,
            'dateOfBirth' => app.Borrower__r.Birthdate == null ? null : String.valueOf(app.Borrower__r.Birthdate),
            'correlationId' => correlationId
        });
        Outcome o;
        if (FeatureToggle.isMockMode(INTEGRATION)) {
            o = new Outcome(200, body, setting.Mock_Response__c);
        } else {
            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:' + setting.Named_Credential__c + setting.Path__c);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/json');
            if (setting.Timeout_Ms__c != null) {
                req.setTimeout(setting.Timeout_Ms__c.intValue());
            }
            req.setBody(body);
            try {
                HttpResponse res = new Http().send(req);
                o = new Outcome(res.getStatusCode(), body, res.getBody());
            } catch (Exception e) {
                // CalloutException: timeout, unreachable host, no principal access. Never escapes the job.
                return new Outcome(null, body, e.getTypeName() + ': ' + e.getMessage());
            }
        }
        if (o.httpStatus == 200) {
            o.score = parseScore(o.response);
        }
        return o;
    }

    /** An integer "score" from 300 to 900, otherwise null (bad JSON, missing, decimal or out of range). */
    @TestVisible
    private static Integer parseScore(String body) {
        try {
            Object raw = ((Map<String, Object>) JSON.deserializeUntyped(body)).get('score');
            if (raw instanceof Integer && (Integer) raw >= MIN_SCORE && (Integer) raw <= MAX_SCORE) {
                return (Integer) raw;
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Bureau response not understood: ' + e.getMessage());
        }
        return null;
    }

    /** One update for all scores; returns the Ids that could not be saved. */
    private static Set<Id> save(List<Loan_Application__c> scored) {
        Set<Id> failed = new Set<Id>();
        if (scored.isEmpty()) {
            return failed;
        }
        List<Database.SaveResult> results = Database.update(scored, false, AccessLevel.SYSTEM_MODE);
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                failed.add(scored[i].Id);
                System.debug(LoggingLevel.ERROR, 'Credit score not saved on ' + scored[i].Id + ': ' + results[i].getErrors());
            }
        }
        return failed;
    }

    /** KYC follows after success AND failure (§14): it doesn't need the score. One child job per transaction. */
    private static void enqueueKyc(Set<Id> ids) {
        kycEnqueued = true;
        if (!Test.isRunningTest()) {
            System.enqueueJob(new KycService(ids));
        }
    }
}
