import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import REASON from '@salesforce/label/c.LAMS_Doc_Reason';
import REJECT from '@salesforce/label/c.LAMS_Doc_Reject';
import CANCEL from '@salesforce/label/c.LAMS_Doc_Cancel';

/**
 * LAMS-045: asks for the rejection reason (BR-18). Closes with the trimmed reason, or with nothing when cancelled.
 * LightningModal traps focus and closes on Escape.
 */
export default class DocumentRejectModal extends LightningModal {
    /** Shown above the reason so the user knows which document they are rejecting. */
    @api documentType;

    labels = { REASON, REJECT, CANCEL };
    reason = '';

    handleChange(event) {
        this.reason = event.detail.value || '';
    }

    handleReject() {
        const input = this.template.querySelector('lightning-textarea');
        if (!this.reason.trim()) {
            input.setCustomValidity(REASON);
            input.reportValidity();
            return;
        }
        input.setCustomValidity('');
        this.close(this.reason.trim());
    }

    handleCancel() {
        this.close();
    }
}
