/**
 * LAMS-036: the one place that publishes business events as Loan_Event__e (BR-68), for any subscriber.
 *
 * - Off switch: nothing is published while Event_Publishing_Enabled__c is off (BR-79, BR-80), read through FeatureToggle.
 * - Bulk: one EventBus.publish call for the whole list, which is one DML statement.
 * - Loan_Event__e is Publish After Commit (LAMS-014): if the business transaction rolls back, no event goes out.
 * - A delivery error never throws: it is logged at ERROR and returned in the SaveResults, so the business save
 *   doesn't fail because an event did (NFR-04). An unknown event type is a coding error and does throw.
 */
public with sharing class LoanEventPublisher {
    public static final String APPLICATION_SUBMITTED = 'Application Submitted';
    public static final String APPLICATION_APPROVED = 'Application Approved';
    public static final String APPLICATION_REJECTED = 'Application Rejected';
    public static final String LOAN_DISBURSED = 'Loan Disbursed';
    public static final String PAYMENT_RECEIVED = 'Payment Received';
    public static final String LOAN_OVERDUE = 'Loan Overdue';
    public static final String LOAN_CLOSED = 'Loan Closed';

    private static final Set<String> EVENT_TYPES = new Set<String>{
        APPLICATION_SUBMITTED,
        APPLICATION_APPROVED,
        APPLICATION_REJECTED,
        LOAN_DISBURSED,
        PAYMENT_RECEIVED,
        LOAN_OVERDUE,
        LOAN_CLOSED
    };

    /** What was handed to EventBus.publish in this transaction. Loan_Event__e can't be queried, so tests read this. */
    @TestVisible
    private static List<Loan_Event__e> published = new List<Loan_Event__e>();

    /** One event. The payload map is serialised to JSON in Payload__c (null map = no payload). */
    public static Loan_Event__e build(String eventType, Id recordId, String loanNumber, Decimal amount, Map<String, Object> payload) {
        return newEvent(eventType, recordId, loanNumber, amount, payload == null ? null : JSON.serialize(payload));
    }

    /** Publishes the list in one call. Returns an empty list (and publishes nothing) when publishing is off. */
    public static List<Database.SaveResult> publish(List<Loan_Event__e> events) {
        if (events == null || events.isEmpty() || !FeatureToggle.isEventPublishingEnabled()) {
            return new List<Database.SaveResult>();
        }
        for (Loan_Event__e e : events) {
            checkType(e.Event_Type__c);
        }
        List<Database.SaveResult> results = EventBus.publish(events);
        published.addAll(events);
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Loan_Event__e not published (' + events[i].Event_Type__c + ', ' + events[i].Record_Id__c + '): ' + results[i].getErrors());
            }
        }
        return results;
    }

    /** Flow input. Flow sends every interview's request in one call, so all of them are published together. */
    public class Request {
        @InvocableVariable(label='Event type' description='Application Submitted, Application Approved, Application Rejected, Loan Disbursed, Payment Received, Loan Overdue or Loan Closed' required=true)
        public String eventType;

        @InvocableVariable(label='Record Id' description='The application or loan the event is about' required=true)
        public Id recordId;

        @InvocableVariable(label='Loan number' description='Blank for application events')
        public String loanNumber;

        @InvocableVariable(label='Amount')
        public Decimal amount;

        @InvocableVariable(label='Payload (JSON)' description='Extra details, already as JSON')
        public String payloadJson;
    }

    @InvocableMethod(label='Publish Loan Event' description='Publishes Loan_Event__e when Event Publishing is on (LAMS-036)' category='LAMS')
    public static void publishFromFlow(List<Request> requests) {
        List<Loan_Event__e> events = new List<Loan_Event__e>();
        for (Request r : requests) {
            events.add(newEvent(r.eventType, r.recordId, r.loanNumber, r.amount, r.payloadJson));
        }
        publish(events);
    }

    private static Loan_Event__e newEvent(String eventType, Id recordId, String loanNumber, Decimal amount, String payloadJson) {
        checkType(eventType);
        return new Loan_Event__e(
            Event_Type__c = eventType,
            Record_Id__c = recordId,
            Loan_Number__c = loanNumber,
            Amount__c = amount,
            Payload__c = payloadJson
        );
    }

    private static void checkType(String eventType) {
        if (!EVENT_TYPES.contains(eventType)) {
            throw new IllegalArgumentException('Unknown Loan_Event__e type: ' + eventType);
        }
    }
}
