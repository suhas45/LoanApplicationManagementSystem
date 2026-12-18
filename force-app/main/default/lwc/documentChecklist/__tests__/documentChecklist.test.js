import { createElement } from 'lwc';
import DocumentChecklist from 'c/documentChecklist';
import getChecklist from '@salesforce/apex/DocumentChecklistController.getChecklist';
import canVerify from '@salesforce/apex/DocumentChecklistController.canVerify';
import markUploaded from '@salesforce/apex/DocumentChecklistController.markUploaded';
import verifyDocument from '@salesforce/apex/DocumentChecklistController.verifyDocument';
import rejectDocument from '@salesforce/apex/DocumentChecklistController.rejectDocument';
import DocumentRejectModal from 'c/documentRejectModal';
import { refreshApex } from '@salesforce/apex';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';

jest.mock(
    '@salesforce/apex/DocumentChecklistController.getChecklist',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/DocumentChecklistController.canVerify',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
jest.mock('@salesforce/apex/DocumentChecklistController.markUploaded', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/DocumentChecklistController.verifyDocument', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/DocumentChecklistController.rejectDocument', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex', () => ({ refreshApex: jest.fn(() => Promise.resolve()) }), { virtual: true });
jest.mock('c/documentRejectModal', () => ({ __esModule: true, default: { open: jest.fn() } }));

const TOAST_EVENT = 'lightning__showtoast';

const ROWS = [
    { id: 'a0D1', documentType: 'PAN Card', documentTypeLabel: 'PAN Card', mandatory: true, status: 'Requested', statusLabel: 'Requested' },
    {
        id: 'a0D2',
        documentType: 'Address Proof',
        documentTypeLabel: 'Address Proof',
        mandatory: true,
        status: 'Uploaded',
        statusLabel: 'Uploaded',
        contentDocumentId: '069A',
        fileTitle: 'address.pdf'
    },
    {
        id: 'a0D3',
        documentType: 'Salary Slips',
        documentTypeLabel: 'Salary Slips',
        mandatory: true,
        status: 'Rejected',
        statusLabel: 'Rejected',
        rejectionReason: 'Blurred'
    },
    { id: 'a0D4', documentType: 'ITR', documentTypeLabel: 'ITR', mandatory: false, status: 'Verified', statusLabel: 'Verified', verifiedBy: 'Priya Sharma' }
];

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flushPromises = () => new Promise((resolve) => setTimeout(resolve, 0));

async function mount({ staff = true, rows = ROWS, readOnly = false } = {}) {
    const el = createElement('c-document-checklist', { is: DocumentChecklist });
    el.recordId = 'a0A1';
    el.readOnly = readOnly;
    document.body.appendChild(el);
    getChecklist.emit(rows);
    canVerify.emit(staff);
    await flushPromises();
    return el;
}

function row(el, id) {
    return el.shadowRoot.querySelector(`li[data-row="${id}"]`);
}

function button(el, id, action) {
    return row(el, id).querySelector(`lightning-button[data-action="${action}"]`);
}

function listen(el) {
    const events = { toasts: [], changes: [] };
    el.addEventListener(TOAST_EVENT, (e) => events.toasts.push(e.detail));
    el.addEventListener('checklistchange', (e) => events.changes.push(e.detail));
    return events;
}

describe('c-document-checklist', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it('renders one row per document with the mandatory badge, status, file and reason', async () => {
        const el = await mount();

        expect(el.shadowRoot.querySelectorAll('li[data-row]').length).toBe(4);
        expect(row(el, 'a0D1').querySelector('[data-id="mandatory"]')).not.toBeNull();
        expect(row(el, 'a0D4').querySelector('[data-id="mandatory"]')).toBeNull();
        expect(row(el, 'a0D2').querySelector('[data-id="status"]').label).toBe('Uploaded');
        expect(row(el, 'a0D2').querySelector('[data-id="file"]').label).toBe('address.pdf');
        expect(row(el, 'a0D3').querySelector('[data-id="reason"]').textContent).toContain('Blurred');
    });

    it('shows a message when no documents are requested', async () => {
        const el = await mount({ rows: [] });
        expect(el.shadowRoot.querySelector('[data-id="empty"]')).not.toBeNull();
    });

    it('offers upload only on Requested and Rejected rows', async () => {
        const el = await mount();
        expect(row(el, 'a0D1').querySelector('lightning-file-upload')).not.toBeNull();
        expect(row(el, 'a0D3').querySelector('lightning-file-upload')).not.toBeNull();
        expect(row(el, 'a0D2').querySelector('lightning-file-upload')).toBeNull();
        expect(row(el, 'a0D4').querySelector('lightning-file-upload')).toBeNull();
    });

    it('shows Verify and Reject to staff on Uploaded rows only', async () => {
        const el = await mount({ staff: true });
        expect(button(el, 'a0D2', 'verify')).not.toBeNull();
        expect(button(el, 'a0D2', 'reject')).not.toBeNull();
        expect(button(el, 'a0D1', 'verify')).toBeNull();
        expect(button(el, 'a0D4', 'verify')).toBeNull();
    });

    it('hides Verify and Reject from borrowers', async () => {
        const el = await mount({ staff: false });
        expect(button(el, 'a0D2', 'verify')).toBeNull();
        expect(row(el, 'a0D1').querySelector('lightning-file-upload')).not.toBeNull();
    });

    it('hides every action when read only', async () => {
        const el = await mount({ readOnly: true });
        expect(el.shadowRoot.querySelector('lightning-file-upload')).toBeNull();
        expect(el.shadowRoot.querySelector('lightning-button[data-action]')).toBeNull();
    });

    it('calls markUploaded when an upload finishes, refreshes and fires checklistchange', async () => {
        markUploaded.mockResolvedValue(null);
        const el = await mount();
        const events = listen(el);

        row(el, 'a0D1')
            .querySelector('lightning-file-upload')
            .dispatchEvent(new CustomEvent('uploadfinished', { detail: { files: [{ documentId: '069B', name: 'pan.pdf' }] } }));
        await flushPromises();

        expect(markUploaded).toHaveBeenCalledWith({ documentId: 'a0D1', contentDocumentIds: ['069B'] });
        expect(refreshApex).toHaveBeenCalled();
        expect(notifyRecordUpdateAvailable).toHaveBeenCalledWith([{ recordId: 'a0A1' }]);
        expect(events.toasts[0].variant).toBe('success');
        expect(events.changes).toEqual([{ documentId: 'a0D1', status: 'Uploaded' }]);
    });

    it('shows the refusal as an error toast when the server rejects the file', async () => {
        markUploaded.mockResolvedValue('Only PDF, JPG or PNG files up to 10 MB are allowed.');
        const el = await mount();
        const events = listen(el);

        row(el, 'a0D1')
            .querySelector('lightning-file-upload')
            .dispatchEvent(new CustomEvent('uploadfinished', { detail: { files: [{ documentId: '069C' }] } }));
        await flushPromises();

        expect(events.toasts[0].variant).toBe('error');
        expect(events.toasts[0].message).toContain('PDF, JPG or PNG');
        expect(events.changes).toEqual([]);
    });

    it('verifies a document', async () => {
        verifyDocument.mockResolvedValue();
        const el = await mount();
        const events = listen(el);

        button(el, 'a0D2', 'verify').click();
        await flushPromises();

        expect(verifyDocument).toHaveBeenCalledWith({ documentId: 'a0D2' });
        expect(events.changes).toEqual([{ documentId: 'a0D2', status: 'Verified' }]);
    });

    it('shows a server error as an error toast', async () => {
        verifyDocument.mockRejectedValue({ body: { message: 'Only staff can verify or reject documents.' } });
        const el = await mount();
        const events = listen(el);

        button(el, 'a0D2', 'verify').click();
        await flushPromises();

        expect(events.toasts[0]).toMatchObject({ variant: 'error', message: 'Only staff can verify or reject documents.' });
        expect(events.changes).toEqual([]);
    });

    it('rejects with the reason from the modal', async () => {
        DocumentRejectModal.open.mockResolvedValue('Address not readable');
        rejectDocument.mockResolvedValue();
        const el = await mount();
        const events = listen(el);

        button(el, 'a0D2', 'reject').click();
        await flushPromises();

        expect(DocumentRejectModal.open).toHaveBeenCalledWith(expect.objectContaining({ documentType: 'Address Proof' }));
        expect(rejectDocument).toHaveBeenCalledWith({ documentId: 'a0D2', reason: 'Address not readable' });
        expect(events.changes).toEqual([{ documentId: 'a0D2', status: 'Rejected' }]);
    });

    it('does nothing when the reject modal is cancelled', async () => {
        DocumentRejectModal.open.mockResolvedValue(undefined);
        const el = await mount();

        button(el, 'a0D2', 'reject').click();
        await flushPromises();

        expect(rejectDocument).not.toHaveBeenCalled();
    });

    it('shows a load error', async () => {
        const el = createElement('c-document-checklist', { is: DocumentChecklist });
        el.recordId = 'a0A1';
        document.body.appendChild(el);
        getChecklist.error({ message: 'No access' });
        await flushPromises();

        expect(el.shadowRoot.querySelector('[data-id="error"]').textContent).toBe('No access');
    });
});
