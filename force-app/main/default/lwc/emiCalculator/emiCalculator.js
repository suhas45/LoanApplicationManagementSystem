import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import { FlowAttributeChangeEvent } from 'lightning/flowSupport';
import getActiveProducts from '@salesforce/apex/EmiCalculatorController.getActiveProducts';
import { totals } from './emiMath';

import AMOUNT_FIELD from '@salesforce/schema/Loan_Application__c.Amount__c';
import APPROVED_FIELD from '@salesforce/schema/Loan_Application__c.Approved_Amount__c';
import TENURE_FIELD from '@salesforce/schema/Loan_Application__c.Tenure__c';
import RATE_FIELD from '@salesforce/schema/Loan_Application__c.Interest_Rate__c';
import PRODUCT_RATE_FIELD from '@salesforce/schema/Loan_Application__c.Loan_Product__r.Interest_Rate__c';
import PRODUCT_MIN_AMOUNT from '@salesforce/schema/Loan_Application__c.Loan_Product__r.Min_Amount__c';
import PRODUCT_MAX_AMOUNT from '@salesforce/schema/Loan_Application__c.Loan_Product__r.Max_Amount__c';
import PRODUCT_MIN_TENURE from '@salesforce/schema/Loan_Application__c.Loan_Product__r.Min_Tenure__c';
import PRODUCT_MAX_TENURE from '@salesforce/schema/Loan_Application__c.Loan_Product__r.Max_Tenure__c';

import TITLE from '@salesforce/label/c.LAMS_EMI_Title';
import AMOUNT from '@salesforce/label/c.LAMS_EMI_Amount';
import TENURE from '@salesforce/label/c.LAMS_EMI_Tenure_Months';
import PRODUCT from '@salesforce/label/c.LAMS_EMI_Product';
import MONTHLY_EMI from '@salesforce/label/c.LAMS_EMI_Monthly_EMI';
import TOTAL_INTEREST from '@salesforce/label/c.LAMS_EMI_Total_Interest';
import TOTAL_PAYABLE from '@salesforce/label/c.LAMS_EMI_Total_Payable';
import OUT_OF_RANGE from '@salesforce/label/c.LAMS_EMI_Out_Of_Range';

const RECORD_FIELDS = [
    AMOUNT_FIELD,
    APPROVED_FIELD,
    TENURE_FIELD,
    RATE_FIELD,
    PRODUCT_RATE_FIELD,
    PRODUCT_MIN_AMOUNT,
    PRODUCT_MAX_AMOUNT,
    PRODUCT_MIN_TENURE,
    PRODUCT_MAX_TENURE
];

/**
 * LAMS-034: live EMI while amount and tenure are entered (BR-04, NFR-02). The maths runs in the browser (emiMath.js),
 * so typing never calls the server.
 * Modes:
 *  - record page (recordId): reads the application; Approved Amount wins when set, as in EMI__c. What-if only.
 *  - flow screen (availableActions set by the flow): amount/tenure/emi go back through FlowAttributeChangeEvent.
 *  - standalone (no recordId, no rate): utility bar or portal home, with a picker of active products.
 */
export default class EmiCalculator extends LightningElement {
    @api recordId;
    /** Set by the flow runtime; its presence means we're on a flow screen. */
    @api availableActions;

    labels = { TITLE, AMOUNT, TENURE, PRODUCT, MONTHLY_EMI, TOTAL_INTEREST, TOTAL_PAYABLE };

    _amount;
    _tenure;
    _rate;
    // Bounds: set by the flow or page builder, the application's product, or the picked product.
    _minAmount;
    _maxAmount;
    _minTenure;
    _maxTenure;
    /** Fixed when the component loads: picking a product sets a rate, but the picker must stay. */
    standalone = false;
    products = [];
    selectedProductId;

    @api
    get minAmount() {
        return this._minAmount;
    }
    set minAmount(value) {
        this._minAmount = toNumber(value);
    }

    @api
    get maxAmount() {
        return this._maxAmount;
    }
    set maxAmount(value) {
        this._maxAmount = toNumber(value);
    }

    @api
    get minTenure() {
        return this._minTenure;
    }
    set minTenure(value) {
        this._minTenure = toNumber(value);
    }

    @api
    get maxTenure() {
        return this._maxTenure;
    }
    set maxTenure(value) {
        this._maxTenure = toNumber(value);
    }

    @api
    get amount() {
        return this._amount;
    }
    set amount(value) {
        this._amount = toNumber(value);
    }

    @api
    get tenure() {
        return this._tenure;
    }
    set tenure(value) {
        this._tenure = toNumber(value);
    }

    /** Annual %, from the flow's chosen product. Text in the flow (flow screen properties have no decimal type). */
    @api
    get rate() {
        return this._rate;
    }
    set rate(value) {
        this._rate = toNumber(value);
    }

    @api
    get emi() {
        return this.result ? this.result.emi : null;
    }

    /** Flow screen validation: blocks Next while amount or tenure is outside the product's bounds (BR-03). */
    @api
    validate() {
        return this.outOfRange ? { isValid: false, errorMessage: OUT_OF_RANGE } : { isValid: true };
    }

    connectedCallback() {
        this.standalone = !this.recordId && !isSet(this._rate);
        if (this.standalone) {
            this.loadProducts();
        }
    }

    async loadProducts() {
        try {
            this.products = await getActiveProducts();
        } catch {
            this.products = []; // no products: the picker stays empty and no EMI is shown
        }
    }

    @wire(getRecord, { recordId: '$recordId', fields: RECORD_FIELDS })
    wiredApplication({ data }) {
        if (!data) {
            return;
        }
        const approved = getFieldValue(data, APPROVED_FIELD);
        this._amount = approved !== null && approved !== undefined ? approved : getFieldValue(data, AMOUNT_FIELD);
        this._tenure = getFieldValue(data, TENURE_FIELD);
        const ownRate = getFieldValue(data, RATE_FIELD);
        this._rate = ownRate !== null && ownRate !== undefined ? ownRate : getFieldValue(data, PRODUCT_RATE_FIELD);
        this._minAmount = getFieldValue(data, PRODUCT_MIN_AMOUNT);
        this._maxAmount = getFieldValue(data, PRODUCT_MAX_AMOUNT);
        this._minTenure = getFieldValue(data, PRODUCT_MIN_TENURE);
        this._maxTenure = getFieldValue(data, PRODUCT_MAX_TENURE);
    }

    // ---------------------------------------------------------------- view state

    get inFlow() {
        return Array.isArray(this.availableActions);
    }

    get showProductPicker() {
        return this.standalone;
    }

    get productOptions() {
        return this.products.map((p) => ({ label: `${p.Name} (${p.Interest_Rate__c}%)`, value: p.Id }));
    }

    get hasAmountBounds() {
        return isSet(this._minAmount) && isSet(this._maxAmount);
    }

    get hasTenureBounds() {
        return isSet(this._minTenure) && isSet(this._maxTenure);
    }

    get result() {
        return totals(this._amount, this._rate, this._tenure);
    }

    get hasResult() {
        return this.result !== null;
    }

    get outOfRange() {
        const a = this._amount;
        const t = this._tenure;
        return (
            (this.hasAmountBounds && isSet(a) && (a < this._minAmount || a > this._maxAmount)) ||
            (this.hasTenureBounds && isSet(t) && (t < this._minTenure || t > this._maxTenure))
        );
    }

    get rangeMessage() {
        return this.outOfRange ? OUT_OF_RANGE : null;
    }

    // ---------------------------------------------------------------- handlers

    handleProduct(event) {
        this.selectedProductId = event.detail.value;
        const p = this.products.find((x) => x.Id === this.selectedProductId);
        if (p) {
            this._rate = p.Interest_Rate__c;
            this._minAmount = p.Min_Amount__c;
            this._maxAmount = p.Max_Amount__c;
            this._minTenure = p.Min_Tenure__c;
            this._maxTenure = p.Max_Tenure__c;
        }
        this.notify();
    }

    handleAmount(event) {
        this._amount = toNumber(event.target.value);
        this.notify();
    }

    handleTenure(event) {
        this._tenure = toNumber(event.target.value);
        this.notify();
    }

    /** Flow: every value goes back to the flow. Elsewhere: one emichange event for the parent page. */
    notify() {
        const emi = this.emi;
        if (this.inFlow) {
            this.dispatchEvent(new FlowAttributeChangeEvent('amount', this._amount));
            this.dispatchEvent(new FlowAttributeChangeEvent('tenure', this._tenure));
            this.dispatchEvent(new FlowAttributeChangeEvent('emi', emi));
        } else {
            this.dispatchEvent(
                new CustomEvent('emichange', {
                    detail: { amount: this._amount, tenure: this._tenure, rate: this._rate, emi }
                })
            );
        }
    }
}

function toNumber(value) {
    if (value === null || value === undefined || value === '') {
        return null;
    }
    const n = Number(value);
    return Number.isFinite(n) ? n : null;
}

function isSet(value) {
    return value !== null && value !== undefined;
}
