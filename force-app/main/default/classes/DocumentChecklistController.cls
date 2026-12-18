/**
 * LAMS-045: server side of the documentChecklist LWC (BR-16 – BR-18).
 * Every read runs WITH USER_MODE, so a borrower only ever sees their own checklist rows. Borrowers have no edit on
 * Status__c (LAMS-027), so the three status changes first re-read the row as the user (proving they can see it),
 * check the move is allowed, and only then save through StatusWriter, the one place that runs in system mode.
 */
public with sharing class DocumentChecklistController {
    /** 10 MB. Not final so a test can lower it: a test can't build an 11 MB file within the heap limit. */
    @TestVisible
    static Long maxBytes = 10485760;
    @TestVisible
    static final Set<String> ALLOWED_EXTENSIONS = new Set<String>{ 'pdf', 'jpg', 'jpeg', 'png' };

    static final String REQUESTED = 'Requested';
    static final String UPLOADED = 'Uploaded';
    static final String VERIFIED = 'Verified';
    static final String REJECTED = 'Rejected';

    /** One checklist row as the component shows it. Labels are the translated picklist labels. */
    public class DocumentRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String documentType;
        @AuraEnabled public String documentTypeLabel;
        @AuraEnabled public Boolean mandatory;
        @AuraEnabled public String status;
        @AuraEnabled public String statusLabel;
        @AuraEnabled public String rejectionReason;
        @AuraEnabled public String verifiedBy;
        @AuraEnabled public Datetime verifiedDate;
        @AuraEnabled public Id contentDocumentId;
        @AuraEnabled public String fileTitle;
        @AuraEnabled public String fileExtension;
    }

    @AuraEnabled(cacheable=true)
    public static List<DocumentRow> getChecklist(Id applicationId) {
        List<Application_Document__c> docs = [
            SELECT Id, Document_Type__c, Mandatory__c, Status__c, Rejection_Reason__c, Verified_By__r.Name, Verified_Date__c
            FROM Application_Document__c
            WHERE Loan_Application__c = :applicationId
            WITH USER_MODE
            ORDER BY Mandatory__c DESC, Document_Type__c, Name
        ];
        Map<Id, ContentDocumentLink> latestFile = new Map<Id, ContentDocumentLink>();
        if (!docs.isEmpty()) {
            // Newest first, so the first link seen per row is its latest file.
            for (ContentDocumentLink l : [
                SELECT LinkedEntityId, ContentDocumentId, ContentDocument.Title, ContentDocument.FileExtension
                FROM ContentDocumentLink
                WHERE LinkedEntityId IN :new Map<Id, Application_Document__c>(docs).keySet()
                WITH USER_MODE
                ORDER BY ContentDocument.CreatedDate DESC
            ]) {
                if (!latestFile.containsKey(l.LinkedEntityId)) {
                    latestFile.put(l.LinkedEntityId, l);
                }
            }
        }
        Map<String, String> typeLabels = picklistLabels(Application_Document__c.Document_Type__c.getDescribe());
        Map<String, String> statusLabels = picklistLabels(Application_Document__c.Status__c.getDescribe());

        List<DocumentRow> rows = new List<DocumentRow>();
        for (Application_Document__c d : docs) {
            DocumentRow r = new DocumentRow();
            r.id = d.Id;
            r.documentType = d.Document_Type__c;
            r.documentTypeLabel = labelOf(typeLabels, d.Document_Type__c);
            r.mandatory = d.Mandatory__c;
            r.status = d.Status__c;
            r.statusLabel = labelOf(statusLabels, d.Status__c);
            r.rejectionReason = d.Rejection_Reason__c;
            r.verifiedBy = d.Verified_By__r?.Name;
            r.verifiedDate = d.Verified_Date__c;
            ContentDocumentLink f = latestFile.get(d.Id);
            if (f != null) {
                r.contentDocumentId = f.ContentDocumentId;
                r.fileTitle = f.ContentDocument.Title;
                r.fileExtension = f.ContentDocument.FileExtension;
            }
            rows.add(r);
        }
        return rows;
    }

    /** Staff (internal users) who may edit the document status. Borrowers and partners never can. */
    @AuraEnabled(cacheable=true)
    public static Boolean canVerify() {
        return UserInfo.getUserType() == 'Standard' && Schema.SObjectType.Application_Document__c.fields.Status__c.isUpdateable();
    }

    /**
     * Called after lightning-file-upload has attached files to the checklist row. Returns null when the row moved to
     * Uploaded, or the error to show when a file was refused. It returns instead of throwing because a thrown
     * exception would roll back the deletion of the refused file.
     */
    @AuraEnabled
    public static String markUploaded(Id documentId, List<Id> contentDocumentIds) {
        Application_Document__c doc = readAsUser(documentId);
        if (doc.Status__c != REQUESTED && doc.Status__c != REJECTED) {
            throw error(Label.LAMS_Doc_Wrong_Status);
        }
        List<Id> fileIds = contentDocumentIds == null ? new List<Id>() : contentDocumentIds;
        // Only files really attached to this row count; anything else in the list is ignored.
        List<ContentDocumentLink> links = [
            SELECT Id, ContentDocumentId, Visibility
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :documentId AND ContentDocumentId IN :fileIds
            WITH USER_MODE
        ];
        if (links.isEmpty()) {
            throw error(Label.LAMS_Doc_No_File);
        }
        Set<Id> linked = new Set<Id>();
        for (ContentDocumentLink l : links) {
            linked.add(l.ContentDocumentId);
        }
        List<ContentDocument> refused = new List<ContentDocument>();
        for (ContentVersion v : [
            SELECT ContentDocumentId, FileExtension, ContentSize
            FROM ContentVersion
            WHERE ContentDocumentId IN :linked AND IsLatest = TRUE
            WITH USER_MODE
        ]) {
            String ext = v.FileExtension == null ? '' : v.FileExtension.toLowerCase();
            if (!ALLOWED_EXTENSIONS.contains(ext) || v.ContentSize > maxBytes) {
                refused.add(new ContentDocument(Id = v.ContentDocumentId));
            }
        }
        StatusWriter writer = new StatusWriter();
        if (!refused.isEmpty()) {
            writer.deleteFiles(refused);
            return Label.LAMS_Doc_Invalid_File;
        }

        // Staff and the borrower both see the file (an internal upload defaults to InternalUsers).
        for (ContentDocumentLink l : links) {
            l.Visibility = 'AllUsers';
        }
        writer.updateLinks(links);
        doc.Status__c = UPLOADED;
        doc.Rejection_Reason__c = null;
        writer.updateDocuments(new List<Application_Document__c>{ doc });
        writer.touchApplication(doc.Loan_Application__c);
        return null;
    }

    @AuraEnabled
    public static void verifyDocument(Id documentId) {
        Application_Document__c doc = readForStaff(documentId);
        doc.Status__c = VERIFIED;
        doc.Verified_By__c = UserInfo.getUserId();
        doc.Verified_Date__c = Datetime.now();
        doc.Rejection_Reason__c = null;
        new StatusWriter().updateDocuments(new List<Application_Document__c>{ doc });
    }

    @AuraEnabled
    public static void rejectDocument(Id documentId, String reason) {
        if (String.isBlank(reason)) {
            throw error(Label.LAMS_VR_Doc_Rejection_Reason_Required);
        }
        Application_Document__c doc = readForStaff(documentId);
        doc.Status__c = REJECTED;
        doc.Rejection_Reason__c = reason.trim();
        doc.Verified_By__c = null;
        doc.Verified_Date__c = null;
        new StatusWriter().updateDocuments(new List<Application_Document__c>{ doc });
    }

    // ------------------------------------------------------------------ helpers

    /** Staff only, and only an Uploaded row can be verified or rejected. */
    static Application_Document__c readForStaff(Id documentId) {
        if (!canVerify()) {
            throw error(Label.LAMS_Doc_Staff_Only);
        }
        Application_Document__c doc = readAsUser(documentId);
        if (doc.Status__c != UPLOADED) {
            throw error(Label.LAMS_Doc_Wrong_Status);
        }
        return doc;
    }

    /** The row as the user sees it; a row they can't see is "not found". */
    static Application_Document__c readAsUser(Id documentId) {
        List<Application_Document__c> docs = [
            SELECT Id, Status__c, Loan_Application__c
            FROM Application_Document__c
            WHERE Id = :documentId
            WITH USER_MODE
        ];
        if (docs.isEmpty()) {
            throw error(Label.LAMS_Doc_Not_Found);
        }
        return docs[0];
    }

    static Map<String, String> picklistLabels(Schema.DescribeFieldResult field) {
        Map<String, String> labels = new Map<String, String>();
        for (Schema.PicklistEntry e : field.getPicklistValues()) {
            labels.put(e.getValue(), e.getLabel());
        }
        return labels;
    }

    static String labelOf(Map<String, String> labels, String value) {
        return value == null || !labels.containsKey(value) ? value : labels.get(value);
    }

    /** AuraHandledException hides its message in tests unless setMessage is called too. */
    @TestVisible
    static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    /**
     * The only system-mode code: the caller has already been shown to see the row and the move has been checked.
     * Borrowers can't edit Status__c themselves, so the status save must skip field permissions.
     */
    without sharing class StatusWriter {
        void updateDocuments(List<Application_Document__c> docs) {
            Database.update(docs, AccessLevel.SYSTEM_MODE);
        }

        void updateLinks(List<ContentDocumentLink> links) {
            Database.update(links, AccessLevel.SYSTEM_MODE);
        }

        void deleteFiles(List<ContentDocument> files) {
            Database.delete(files, AccessLevel.SYSTEM_MODE);
        }

        void touchApplication(Id applicationId) {
            Database.update(new Loan_Application__c(Id = applicationId, Last_Activity_Date__c = Datetime.now()), AccessLevel.SYSTEM_MODE);
        }
    }
}
