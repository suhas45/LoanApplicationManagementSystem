import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getSettings from '@salesforce/apex/LamsSettingsController.getSettings';
import saveSettings from '@salesforce/apex/LamsSettingsController.saveSettings';
import TITLE from '@salesforce/label/c.LAMS_Settings_Title';
import FEATURES from '@salesforce/label/c.LAMS_Settings_Features';
import THRESHOLDS from '@salesforce/label/c.LAMS_Settings_Thresholds';
import SAVE from '@salesforce/label/c.LAMS_Settings_Save';
import SAVED from '@salesforce/label/c.LAMS_Settings_Saved';

/**
 * LAMS-030: the Credit Head edits the LAMS_Settings__c org default (BR-74, BR-79).
 * Custom settings aren't in the UI API, so fields, labels and help text come from LamsSettingsController.
 * Only changed values are sent; the server checks the permission and every value.
 */
export default class LamsSettings extends LightningElement {
    labels = { title: TITLE, features: FEATURES, thresholds: THRESHOLDS, save: SAVE };
    toggles = [];
    thresholds = [];
    loaded = false;
    saving = false;
    errorMessage;

    original = {};
    changes = {};

    connectedCallback() {
        this.load();
    }

    async load() {
        try {
            this.show(await getSettings());
        } catch (error) {
            this.errorMessage = messageOf(error);
        }
    }

    /** Splits the server's list (switches first) into the two sections and remembers the saved values. */
    show(fields) {
        this.original = {};
        fields.forEach((f) => {
            this.original[f.apiName] = f.value;
        });
        this.toggles = fields.filter((f) => f.type === 'BOOLEAN').map((f) => ({ ...f, value: f.value === true }));
        this.thresholds = fields
            .filter((f) => f.type !== 'BOOLEAN')
            .map((f) => ({
                ...f,
                formatter: f.type === 'CURRENCY' ? 'currency' : undefined,
                step: f.type === 'CURRENCY' || f.type === 'PERCENT' ? '0.01' : '1'
            }));
        this.changes = {};
        this.errorMessage = undefined;
        this.loaded = true;
    }

    get saveDisabled() {
        return this.saving || Object.keys(this.changes).length === 0;
    }

    handleToggle(event) {
        this.track(event.target.dataset.name, event.target.checked);
    }

    handleNumber(event) {
        const raw = event.target.value;
        this.track(event.target.dataset.name, raw === '' || raw === null ? null : Number(raw));
    }

    /** Keeps only values that differ from what was loaded, so Save stays disabled after an undo. */
    track(apiName, value) {
        const next = { ...this.changes };
        if (value === this.original[apiName]) {
            delete next[apiName];
        } else {
            next[apiName] = value;
        }
        this.changes = next;
    }

    async handleSave() {
        this.saving = true;
        try {
            this.show(await saveSettings({ changes: this.changes }));
            this.dispatchEvent(new ShowToastEvent({ title: SAVED, variant: 'success' }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({ title: TITLE, message: messageOf(error), variant: 'error' }));
        } finally {
            this.saving = false;
        }
    }
}

function messageOf(error) {
    return error?.body?.message ?? error?.message;
}
