# LAMS-032 · Learning notes: document, instalment and payment rules

**Date:** 2026-12-08 · **Milestone:** M05 – Validation rules · **Spec:** [032-application-document-c-emi-instalment-c-payment.md](../milestones/M05-validation-rules/032-application-document-c-emi-instalment-c-payment.md)

## 1. What this work item was about

LAMS-031 protected the application. This item protects the three child records where money and evidence live:
- a **document** can't be rejected without saying why (BR-18)
- a **late fee** can't be waived without a reason, or by someone without the waiver right (BR-51)
- a **payment** must be positive and, once saved, can't be edited, only reversed (BR-41, BR-45)

## 2. The 5 rules

| Object | Rule | Blocks … | Shown on | BR |
| --- | --- | --- | --- | --- |
| Application Document | AD_Rejection_Reason_Required | Status = Rejected with no Rejection Reason | Rejection Reason | BR-18 |
| EMI Instalment | EMI_Waiver_Reason_Required | Late Fee Waived ticked with no Waiver Reason | Waiver Reason | BR-51 |
| EMI Instalment | EMI_Waiver_Needs_Permission | ticking Late Fee Waived without the **LAMS_Waive_Late_Fee** custom permission | Late Fee Waived | BR-51 |
| Payment | PAY_Amount_Positive | an amount that is blank, 0 or negative | Amount | BR-41 |
| Payment | PAY_Locked_After_Insert | changing Amount, Loan, Reference, Payment Date or Mode after the payment is saved | Top of page | BR-45 |

As in LAMS-031, each message is an exact copy of its LAMS-021 label, the Description names the label, and the files were generated from the label file. Each message has a Hindi translation in `objectTranslations/<Object>-hi/`.

## 3. Key ideas

**`$Permission` in a formula.** `NOT($Permission.LAMS_Waive_Late_Fee)` checks the custom permission of the **user doing the save**. The waiver screen (LAMS-060) will hide the button from people without it, but the rule also stops anyone who reaches the field through a list view, an inline edit or the API. Hiding a button isn't security; the rule is.

**`ISCHANGED` is always false on insert.** The waiver rule is `OR(ISCHANGED(Late_Fee_Waived__c), AND(ISNEW(), Late_Fee_Waived__c))`. Without the `ISNEW()` half, someone could create an instalment that's already waived and skip the check.

**Read-only after create, with a rule.** Field-level security is either "can edit" or "can't edit": it can't say "editable when creating, read-only afterwards". `NOT(ISNEW())` plus `ISCHANGED(...)` on five fields does exactly that, and leaves Status and Reversal Reason free, so a reversal still works.

**Re-sending the same payment is fine.** The payment callback API (LAMS-070) will upsert on `Reference__c`. Sending the same payment twice is an update with **unchanged** values, so `ISCHANGED` is false and the save passes. A second message with a different amount is blocked. That's what AC-10 (duplicate callbacks) needs.

**Who never gets blocked:** the nightly overdue batch never touches Late Fee Waived, so it can't trip the permission rule. `Late_Fees_Enabled__c` stops fees being *added* (LAMS-059). It doesn't change who may waive one, so no rule reads it.

## 4. How it was verified

**Deploy:** the three `validationRules` folders, then the three `objectTranslations/*-hi` folders.

**Each rule tried in the org** with anonymous Apex that rolls back:

```
admin holds LAMS_Waive_Late_Fee: true
PASS AD rejected without reason
PASS ok AD rejected with reason
PASS EMI waived without reason
PASS ok EMI waived with reason (admin holds the permission)
PASS PAY amount 0
PASS PAY amount -5
PASS ok PAY 5000
PASS PAY amount edited
PASS PAY mode edited
PASS ok PAY re-sent with same values (upsert on Reference)
PASS ok PAY reversed with reason
ALL PASS (rolled back)
```

Afterwards the org still had only LA-000042.

**Not shown here:** "a user *without* the waiver permission is blocked". The admin holds the permission (Credit Head group → LAMS_Credit), and anonymous Apex can't switch users. It needs `System.runAs` inside a test, which is LAMS-033.

**Round trip:** all 5 rules and 5 Hindi messages retrieved from the org match source. **Regression:** 35/35 local tests pass.

### Check it in the org

1. **Object Manager → Application Document / EMI Instalment / Payment → Validation Rules:** 1, 2 and 2 active rules.
2. On any application, open a document, set Status = **Rejected** with no reason → Save → *Enter a reason when rejecting a document.*
3. **Setup → Translation Workbench → Translate:** Hindi, *Validation Error Message*, pick each object.

## 5. Checks (Done when)

- [x] 5 active rules across the three objects with the spec's formulas and messages, in `force-app/`
- [x] Rejecting a document without a reason fails; editing a saved payment's Amount fails; Status = Reversed with a Reversal Reason succeeds (Apex saves, rolled back)
- [ ] A user without LAMS_Waive_Late_Fee can't tick Late Fee Waived. *Needs another user: covered by a `System.runAs` test in LAMS-033*
- [x] Hindi translations of the 5 messages are in `objectTranslations/`
- [x] Definition of Done: config only; all tests green
