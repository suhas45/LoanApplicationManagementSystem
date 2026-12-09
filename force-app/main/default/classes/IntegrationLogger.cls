/**
 * LAMS-039: one Integration_Log__c row per inbound or outbound call (BR-65), with status, duration and a correlation
 * Id, and PAN and account numbers masked before anything is stored (NFR-06).
 *
 * Rows are BUFFERED and written by flush(), which the caller runs last: a callout after uncommitted DML throws
 * "You have uncommitted work pending", so logging must never insert between callouts (§14 callout rule, C2).
 *
 *     Integration_Log__c log = IntegrationLogger.start('Credit_Bureau', 'Outbound', app.Id);
 *     ... callouts ...
 *     IntegrationLogger.success(log, res.getStatusCode(), req.getBody(), res.getBody());
 *     ... business DML ...
 *     IntegrationLogger.flush();
 *
 * WITHOUT SHARING ON PURPOSE: logs must be written whatever the running user can see (Integration_Log__c is
 * Private, §11), including when a portal borrower or the Automated Process user triggers the call.
 *
 * Status flow (§10.9): Failed (first failure) → Retrying (a retry failed) → Gave Up (set by IntegrationRetryBatch,
 * LAMS-072, after Max_Retries__c), or Success at any point.
 */
public without sharing class IntegrationLogger {
    public static final String OUTBOUND = 'Outbound';
    public static final String INBOUND = 'Inbound';
    public static final String STATUS_SUCCESS = 'Success';
    public static final String STATUS_FAILED = 'Failed';
    public static final String STATUS_RETRYING = 'Retrying';

    private static final Integer REQUEST_LENGTH = Schema.SObjectType.Integration_Log__c.fields.Request__c.getLength();
    private static final Integer RESPONSE_LENGTH = Schema.SObjectType.Integration_Log__c.fields.Response__c.getLength();

    // PAN: 5 letters, 4 digits, 1 letter. Account numbers: a run of 9 to 18 digits. Neither inside a longer token.
    private static final Pattern PAN = Pattern.compile('(?<![A-Za-z0-9])[A-Za-z]{5}[0-9]{4}[A-Za-z](?![A-Za-z0-9])');
    private static final Pattern ACCOUNT = Pattern.compile('(?<![0-9])[0-9]{9,18}(?![0-9])');

    /** Rows waiting for flush(): new rows (no Id) are inserted, retried rows (with Id) are updated. */
    @TestVisible
    private static List<Integration_Log__c> buffer = new List<Integration_Log__c>();

    /** Start time in ms by correlation Id, for Duration_Ms__c. */
    private static Map<String, Long> startedAt = new Map<String, Long>();

    /** A new in-memory log row, already buffered. Send log.Correlation_Id__c with the request. */
    public static Integration_Log__c start(String integration, String direction, Id relatedRecordId) {
        Integration_Log__c log = new Integration_Log__c(
            Integration__c = integration,
            Direction__c = direction,
            Related_Record_Id__c = relatedRecordId,
            Correlation_Id__c = UUID.randomUUID().toString(),
            Retry_Count__c = 0
        );
        startedAt.put(log.Correlation_Id__c, System.now().getTime());
        buffer.add(log);
        return log;
    }

    public static void success(Integration_Log__c log, Integer httpStatus, String request, String response) {
        complete(log, httpStatus, request, response);
        log.Status__c = STATUS_SUCCESS;
        log.Next_Retry_At__c = null;
    }

    /** First failure: retried in 1 hour (2^0), when the hourly IntegrationRetryBatch next runs. */
    public static void failure(Integration_Log__c log, Integer httpStatus, String request, String response) {
        complete(log, httpStatus, request, response);
        log.Status__c = STATUS_FAILED;
        log.Next_Retry_At__c = System.now().addHours(1);
    }

    /**
     * A retry of a row already in the database: the SAME row is updated, never a new one. Retry_Count__c goes up by
     * one; a failed retry waits 2^Retry_Count__c hours (2 h after the first retry, 4 h after the second, ...).
     */
    public static void retried(Integration_Log__c existingLog, Boolean succeeded, Integer httpStatus, String request, String response) {
        existingLog.Retry_Count__c = (existingLog.Retry_Count__c == null ? 0 : existingLog.Retry_Count__c) + 1;
        complete(existingLog, httpStatus, request, response);
        if (succeeded) {
            existingLog.Status__c = STATUS_SUCCESS;
            existingLog.Next_Retry_At__c = null;
        } else {
            existingLog.Status__c = STATUS_RETRYING;
            existingLog.Next_Retry_At__c = System.now().addHours((Integer) Math.pow(2, existingLog.Retry_Count__c.intValue()));
        }
        addToBuffer(existingLog);
    }

    /** Writes the buffer in one DML statement, in system mode (partial success: a bad row never fails the business work). */
    public static void flush() {
        if (buffer.isEmpty()) {
            return;
        }
        // SYSTEM_MODE: the caller is often a Loan Officer or portal borrower without access to Integration_Log__c;
        // a plain upsert was checked against their object access here and silently saved nothing (found 2026-12-10).
        List<Database.UpsertResult> results = Database.upsert(buffer, false, AccessLevel.SYSTEM_MODE);
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Integration_Log__c not saved (' + buffer[i].Integration__c + ', ' + buffer[i].Correlation_Id__c + '): ' + results[i].getErrors());
            }
        }
        buffer = new List<Integration_Log__c>();
        startedAt.clear();
    }

    /** PAN → XXXXXX + last 4; 9–18 digit runs → X... + last 4. Null-safe; other text unchanged. */
    public static String mask(String text) {
        if (String.isBlank(text)) {
            return text;
        }
        return replaceAll(replaceAll(text, PAN, true), ACCOUNT, false);
    }

    // ---------------------------------------------------------------- helpers

    private static void complete(Integration_Log__c log, Integer httpStatus, String request, String response) {
        log.HTTP_Status__c = httpStatus;
        log.Request__c = truncate(mask(request), REQUEST_LENGTH);
        log.Response__c = truncate(mask(response), RESPONSE_LENGTH);
        Long started = startedAt.get(log.Correlation_Id__c);
        if (started != null) {
            log.Duration_Ms__c = Math.max(0, System.now().getTime() - started);
        }
    }

    private static String replaceAll(String text, Pattern p, Boolean fixedPrefix) {
        Matcher m = p.matcher(text);
        List<String> parts = new List<String>();
        Integer last = 0;
        while (m.find()) {
            String found = m.group();
            String masked = (fixedPrefix ? 'XXXXXX' : 'X'.repeat(found.length() - 4)) + found.right(4);
            parts.add(text.substring(last, m.start()));
            parts.add(masked);
            last = m.end();
        }
        if (parts.isEmpty()) {
            return text;
        }
        parts.add(text.substring(last));
        return String.join(parts, '');
    }

    private static String truncate(String text, Integer length) {
        return text == null || text.length() <= length ? text : text.left(length);
    }

    /** Adds the row once: the same instance is kept, another copy of the same saved row is replaced by this one. */
    private static void addToBuffer(Integration_Log__c log) {
        for (Integer i = 0; i < buffer.size(); i++) {
            if (buffer[i] === log) {
                return;
            }
            if (log.Id != null && buffer[i].Id == log.Id) {
                buffer[i] = log;
                return;
            }
        }
        buffer.add(log);
    }
}
