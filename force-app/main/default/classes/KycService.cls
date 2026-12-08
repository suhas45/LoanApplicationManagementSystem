/**
 * LAMS-041 STUB so CreditBureauService can chain to KYC (§14). LAMS-042 replaces it with the real SOAP service
 * (WSDL2Apex, logging, retry). Until then the job does nothing.
 */
public without sharing class KycService implements Queueable, Database.AllowsCallouts {
    private Set<Id> applicationIds;

    public KycService() {
        this(new Set<Id>());
    }

    public KycService(Set<Id> applicationIds) {
        this.applicationIds = applicationIds == null ? new Set<Id>() : new Set<Id>(applicationIds);
    }

    public void execute(QueueableContext ctx) {
        System.debug(LoggingLevel.FINE, 'KycService stub (LAMS-042): ' + applicationIds.size() + ' application(s)');
    }
}
