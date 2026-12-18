import { createElement } from 'lwc';
import DocumentRejectModal from 'c/documentRejectModal';

// sfdx-lwc-jest has no lightning/modal stub: a LightningElement whose close() is a spy stands in for it.
jest.mock(
    'lightning/modal',
    () => {
        const { LightningElement } = require('lwc');
        return {
            __esModule: true,
            default: class extends LightningElement {
                close(result) {
                    this.dispatchEvent(new CustomEvent('testclose', { detail: { result } }));
                }
            }
        };
    },
    { virtual: true }
);

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flushPromises = () => new Promise((resolve) => setTimeout(resolve, 0));

function mount() {
    const el = createElement('c-document-reject-modal', { is: DocumentRejectModal });
    el.documentType = 'PAN Card';
    document.body.appendChild(el);
    const closed = [];
    el.addEventListener('testclose', (e) => closed.push(e.detail.result));
    return { el, closed };
}

function textarea(el) {
    return el.shadowRoot.querySelector('lightning-textarea');
}

describe('c-document-reject-modal', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
    });

    it('requires a reason before closing', async () => {
        const { el, closed } = mount();
        const input = textarea(el);
        input.reportValidity = jest.fn();
        input.setCustomValidity = jest.fn();

        el.shadowRoot.querySelector('lightning-button[data-id="reject"]').click();
        await flushPromises();

        expect(input.required).toBe(true);
        expect(input.reportValidity).toHaveBeenCalled();
        expect(closed).toEqual([]);
    });

    it('closes with the trimmed reason', async () => {
        const { el, closed } = mount();
        const input = textarea(el);
        input.setCustomValidity = jest.fn();
        input.dispatchEvent(new CustomEvent('change', { detail: { value: '  Blurred photo ' } }));

        el.shadowRoot.querySelector('lightning-button[data-id="reject"]').click();
        await flushPromises();

        expect(closed).toEqual(['Blurred photo']);
    });

    it('closes with nothing on cancel', async () => {
        const { el, closed } = mount();

        el.shadowRoot.querySelector('lightning-button[data-id="cancel"]').click();
        await flushPromises();

        expect(closed).toEqual([undefined]);
    });
});
