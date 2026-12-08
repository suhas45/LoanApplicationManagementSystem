/**
 * LAMS-039: the retry contract every outbound service implements (BR-66). IntegrationRetryBatch (LAMS-072) creates
 * the service by name and calls retry() for each failed log, one log per transaction (batch scope 1):
 *     (IntegrationRetryable) Type.forName(className).newInstance()
 *
 * Implementers:
 *  - need a public no-argument constructor;
 *  - rebuild the request from failedLog.Related_Record_Id__c: Request__c is masked, so it can never be resent as is;
 *  - make the callout first, then any business DML, then record the attempt on the SAME log row with
 *    IntegrationLogger.retried(...) and call IntegrationLogger.flush() last. Never create a new log row for a retry:
 *    the batch reads the updated Status__c and Retry_Count__c from that row.
 */
public interface IntegrationRetryable {
    void retry(Integration_Log__c failedLog);
}
