import { createElement } from 'lwc';
import EmiCalculator from 'c/emiCalculator';
import { getRecord } from 'lightning/uiRecordApi';
import getActiveProducts from '@salesforce/apex/EmiCalculatorController.getActiveProducts';

// The default stub drops the attribute name and value; keep them so the test can check what reaches the flow.
jest.mock(
    'lightning/flowSupport',
    () => ({
        FlowAttributeChangeEvent: class extends CustomEvent {
            constructor(attributeName, attributeValue) {
                super('lightning__flowattributechange', {
                    bubbles: true,
                    composed: true,
                    detail: { attributeName, attributeValue }
                });
            }
        }
    }),
    { virtual: true }
);

jest.mock('@salesforce/apex/EmiCalculatorController.getActiveProducts', () => ({ default: jest.fn() }), { virtual: true });

const PRODUCTS = [
    { Id: 'a01HL', Name: 'Home Loan', Interest_Rate__c: 9, Min_Amount__c: 1000000, Max_Amount__c: 50000000, Min_Tenure__c: 60, Max_Tenure__c: 360 },
    { Id: 'a01PL', Name: 'Personal Loan', Interest_Rate__c: 14, Min_Amount__c: 50000, Max_Amount__c: 1000000, Min_Tenure__c: 12, Max_Tenure__c: 60 }
];

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flushPromises = () => new Promise((resolve) => setTimeout(resolve, 0));

function mount(props = {}) {
    const el = createElement('c-emi-calculator', { is: EmiCalculator });
    Object.assign(el, props);
    document.body.appendChild(el);
    return el;
}

function q(el, dataId) {
    return el.shadowRoot.querySelector(`[data-id="${dataId}"]`);
}

function type(el, dataId, value) {
    const input = q(el, dataId);
    input.value = value;
    input.dispatchEvent(new CustomEvent('change'));
}

function shownEmi(el) {
    const cell = q(el, 'emi');
    return cell ? cell.querySelector('lightning-formatted-number').value : null;
}

describe('c-emi-calculator', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    describe('standalone (utility bar, portal)', () => {
        beforeEach(() => {
            getActiveProducts.mockResolvedValue(PRODUCTS);
        });

        it('lists active products with their rate', async () => {
            const el = mount();
            await flushPromises();
            const options = q(el, 'product').options;
            expect(options).toEqual([
                { label: 'Home Loan (9%)', value: 'a01HL' },
                { label: 'Personal Loan (14%)', value: 'a01PL' }
            ]);
        });

        it('picking a product sets the rate and the bounds, and the picker stays', async () => {
            const el = mount();
            await flushPromises();
            q(el, 'product').dispatchEvent(new CustomEvent('change', { detail: { value: 'a01PL' } }));
            await flushPromises();
            expect(q(el, 'product')).not.toBeNull();
            expect(q(el, 'amountSlider').min).toBe(50000);
            expect(q(el, 'amountSlider').max).toBe(1000000);
            expect(q(el, 'tenureSlider').max).toBe(60);

            type(el, 'amount', '100000');
            type(el, 'tenure', '12');
            await flushPromises();
            expect(shownEmi(el)).toBe(8979);
            expect(q(el, 'interest').querySelector('lightning-formatted-number').value).toBe(7748);
            expect(q(el, 'payable').querySelector('lightning-formatted-number').value).toBe(107748);
        });

        it('fires emichange outside a flow, and typing never calls Apex', async () => {
            const el = mount();
            await flushPromises();
            const handler = jest.fn();
            el.addEventListener('emichange', handler);
            q(el, 'product').dispatchEvent(new CustomEvent('change', { detail: { value: 'a01PL' } }));
            type(el, 'amount', '100000');
            type(el, 'tenure', '12');
            expect(handler).toHaveBeenCalledTimes(3);
            expect(handler.mock.calls[2][0].detail).toEqual({ amount: 100000, tenure: 12, rate: 14, emi: 8979 });
            expect(getActiveProducts).toHaveBeenCalledTimes(1); // only the product list, never per keystroke
        });
    });

    describe('flow screen', () => {
        const flowProps = {
            availableActions: ['NEXT', 'BACK'],
            amount: 100000,
            tenure: 12,
            rate: '14',
            minAmount: 50000,
            maxAmount: 1000000,
            minTenure: 12,
            maxTenure: 60
        };

        it('hides the product picker and does not load products when the flow passes a rate', async () => {
            const el = mount(flowProps);
            await flushPromises();
            expect(q(el, 'product')).toBeNull();
            expect(getActiveProducts).not.toHaveBeenCalled();
            expect(el.emi).toBe(8979);
        });

        it('sends amount, tenure and emi back to the flow on every change', async () => {
            const el = mount(flowProps);
            const changes = [];
            el.addEventListener('lightning__flowattributechange', (e) => changes.push(e.detail));
            type(el, 'amount', '120000');
            expect(changes).toEqual([
                { attributeName: 'amount', attributeValue: 120000 },
                { attributeName: 'tenure', attributeValue: 12 },
                { attributeName: 'emi', attributeValue: 10774 }
            ]);
        });

        it('validate() blocks Next with the label when the amount is outside the bounds', async () => {
            const el = mount(flowProps);
            expect(el.validate()).toEqual({ isValid: true });
            type(el, 'amount', '40000');
            await flushPromises();
            expect(el.validate()).toEqual({ isValid: false, errorMessage: 'c.LAMS_EMI_Out_Of_Range' });
            expect(q(el, 'range').textContent).toBe('c.LAMS_EMI_Out_Of_Range');
        });

        it('validate() blocks Next when the tenure is outside the bounds', async () => {
            const el = mount(flowProps);
            type(el, 'tenure', '72');
            expect(el.validate().isValid).toBe(false);
        });
    });

    describe('record page', () => {
        function application(approved) {
            return {
                apiName: 'Loan_Application__c',
                fields: {
                    Amount__c: { value: 300000 },
                    Approved_Amount__c: { value: approved },
                    Tenure__c: { value: 24 },
                    Interest_Rate__c: { value: null },
                    Loan_Product__r: {
                        value: {
                            fields: {
                                Interest_Rate__c: { value: 14 },
                                Min_Amount__c: { value: 50000 },
                                Max_Amount__c: { value: 1000000 },
                                Min_Tenure__c: { value: 12 },
                                Max_Tenure__c: { value: 60 }
                            }
                        }
                    }
                }
            };
        }

        it('uses Approved Amount when it is set, as EMI__c does', async () => {
            const el = mount({ recordId: 'a02000000000001' });
            getRecord.emit(application(250000));
            await flushPromises();
            expect(el.amount).toBe(250000);
            expect(shownEmi(el)).toBe(12003); // 2,50,000 at the product's 14% for 24 months
            expect(q(el, 'product')).toBeNull();
            expect(getActiveProducts).not.toHaveBeenCalled();
        });

        it('falls back to the requested Amount when nothing is approved', async () => {
            const el = mount({ recordId: 'a02000000000001' });
            getRecord.emit(application(null));
            await flushPromises();
            expect(shownEmi(el)).toBe(14404); // 3,00,000 at 14% for 24 months
        });
    });
});
