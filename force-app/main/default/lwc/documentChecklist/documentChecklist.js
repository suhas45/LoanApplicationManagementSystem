import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';
import getChecklist from '@salesforce/apex/DocumentChecklistController.getChecklist';
import canVerify from '@salesforce/apex/DocumentChecklistController.canVerify';
import markUploaded from '@salesforce/apex/DocumentChecklistController.markUploaded';
import verifyDocument from '@salesforce/apex/DocumentChecklistController.verifyDocument';
import rejectDocument from '@salesforce/apex/DocumentChecklistController.rejectDocument';
import DocumentRejectModal from 'c/documentRejectModal';

import TITLE from '@salesforce/label/c.LAMS_Doc_Title';
import UPLOAD from '@salesforce/label/c.LAMS_Doc_Upload';
import VERIFY from '@salesforce/label/c.LAMS_Doc_Verify';
import REJECT from '@salesforce/label/c.LAMS_Doc_Reject';
import REASON from '@salesforce/label/c.LAMS_Doc_Reason';
import MANDATORY from '@salesforce/label/c.LAMS_Doc_Mandatory';
import SAVED from '@salesforce/label/c.LAMS_Doc_Saved';
import EMPTY from '@salesforce/label/c.LAMS_Doc_Empty';
import VERIFIED_BY from '@salesforce/label/c.LAMS_Doc_Verified_By';
import REJECT_TITLE from '@salesforce/label/c.LAMS_Doc_Reject_Title';

const ACCEPT = ['.pdf', '.jpg', '.jpeg', '.png'];
const BADGE_CLASS = {
    Requested: '',
    Uploaded: 'slds-theme_warning',
    Verified: 'slds-theme_success',
    Rejected: 'slds-theme_error'
};

/**
 * LAMS-045: the application's document checklist for staff and borrowers (BR-16 – BR-18).
 * Anyone who can see a row uploads against it (Requested/Rejected → Uploaded); staff verify or reject an Uploaded row.
 * The server checks file type and size, who may verify, and every status move; the buttons only mirror that.
 * Fires `checklistchange` ({ documentId, status }) after each successful change.
 */
export default class DocumentChecklist extends NavigationMixin(LightningElement) {
    @api recordId;
    /** Hides every action, for read-only use inside the Secured Loan Review screens (LAMS-050). */
    @api readOnly = false;

    labels = { TITLE, UPLOAD, VERIFY, REJECT, REASON, MANDATORY, EMPTY, VERIFIED_BY };
    accept = ACCEPT;
    wiredResult;
    data;
    error;
    staff = false;
    busy = false;

    @wire(getChecklist, { applicationId: '$recordId' })
    wiredChecklist(result) {
        this.wiredResult = result;
        if (result.data) {
            this.data = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.error = messageOf(result.error);
            this.data = undefined;
        }
    }

    @wire(canVerify)
    wiredCanVerify({ data }) {
        this.staff = data === true;
    }

    get rows() {
        return (this.data || []).map((r) => {
            const open = r.status === 'Requested' || r.status === 'Rejected';
            return {
                ...r,
                label: r.documentTypeLabel || r.documentType,
                badgeClass: BADGE_CLASS[r.status] || '',
                showUpload: !this.readOnly && open,
                showActions: !this.readOnly && this.staff && r.status === 'Uploaded',
                showReason: r.status === 'Rejected' && !!r.rejectionReason,
                showVerifier: r.status === 'Verified' && !!r.verifiedBy,
                verifyAlt: `${VERIFY} ${r.documentTypeLabel || r.documentType}`,
                rejectAlt: `${REJECT} ${r.documentTypeLabel || r.documentType}`
            };
        });
    }

    get isEmpty() {
        return Array.isArray(this.data) && this.data.length === 0;
    }

    handlePreview(event) {
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'filePreview' },
            state: { selectedRecordId: event.currentTarget.dataset.fileId }
        });
    }

    async handleUploadFinished(event) {
        const documentId = event.target.dataset.id;
        const files = (event.detail && event.detail.files) || [];
        await this.run(documentId, 'Uploaded', async () => {
            const refused = await markUploaded({ documentId, contentDocumentIds: files.map((f) => f.documentId) });
            if (refused) {
                // The server removed the file; the row stays as it was.
                await this.refresh();
                throw new Error(refused);
            }
        });
    }

    async handleVerify(event) {
        const documentId = event.currentTarget.dataset.id;
        await this.run(documentId, 'Verified', () => verifyDocument({ documentId }));
    }

    async handleReject(event) {
        const documentId = event.currentTarget.dataset.id;
        const row = (this.data || []).find((r) => r.id === documentId);
        const reason = await DocumentRejectModal.open({
            size: 'small',
            label: REJECT_TITLE,
            documentType: row ? row.documentTypeLabel || row.documentType : ''
        });
        if (!reason) {
            return; // cancelled
        }
        await this.run(documentId, 'Rejected', () => rejectDocument({ documentId, reason }));
    }

    /** Runs one server change, then refreshes this list and the record page and tells the parent. */
    async run(documentId, status, action) {
        this.busy = true;
        try {
            await action();
            await this.refresh();
            this.toast(SAVED, 'success');
            this.dispatchEvent(new CustomEvent('checklistchange', { detail: { documentId, status } }));
        } catch (e) {
            this.toast(messageOf(e), 'error');
        } finally {
            this.busy = false;
        }
    }

    async refresh() {
        await refreshApex(this.wiredResult);
        // Roll-ups (Mandatory_Docs_Verified__c, Docs_Complete__c) live on the application: let LDS reload it.
        if (this.recordId) {
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        }
    }

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: TITLE, message, variant }));
    }
}

function messageOf(error) {
    if (!error) {
        return '';
    }
    if (error.body && error.body.message) {
        return error.body.message;
    }
    if (error.body && Array.isArray(error.body.pageErrors) && error.body.pageErrors.length) {
        return error.body.pageErrors[0].message;
    }
    return error.message || String(error);
}
