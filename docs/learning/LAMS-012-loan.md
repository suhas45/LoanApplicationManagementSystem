# LAMS-012 · Learning notes: Loan__c, Application_Key__c and the encrypted payout account

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [012-loan-c-with-application-key-c-encrypted-payout.md](../milestones/M02-data-model/012-loan-c-with-application-key-c-encrypted-payout.md)

## 1. What this work item was about

When a borrower accepts an offer, the application becomes a **loan**: the record that is disbursed, repaid and eventually closed (BR-29, BR-33 – BR-37). Two rules shape the object:

- **One loan per application** (appendix #6). A double-clicked button or a flow that runs twice must not create two loans.
- **The payout account number is secret** (BR-72): stored encrypted and shown as `XXXXXXXX9012` to anyone without permission.

```
Loan_Application__c LA-000123 ──┐  Loan_Application__c (lookup, required, delete blocked)
Contact (borrower) ─────────────┼─ Borrower__c        (lookup, required, delete blocked)
Loan_Product__c ────────────────┘  Loan_Product__c    (lookup, required, delete blocked)
                                   │
                      Loan__c  LN-000001
                      Application_Key__c = "a02ak00000iVxCEAA0"  ← unique: a 2nd loan for LA-000123 fails
                      Status: Pending Disbursement → Active → Closed (Matured / Prepaid)
                      Disbursement: Pending → In Progress → Disbursed / Failed
                      Payout_Account__c: XXXXXXXX9012 (encrypted)
                      Days_Past_Due__c → Overdue_Bucket__c (formula)
```

## 2. What was built

| Group | Fields |
| --- | --- |
| Links | `Loan_Application__c`, `Borrower__c`, `Loan_Product__c` (required lookups, delete *Restrict*, each with a **Loans** related list), `Application_Key__c` (Text 18, required, **unique, case-sensitive**) |
| Terms | `Principal__c` (required), `Interest_Rate__c`, `Tenure__c`, `EMI_Amount__c`, `Processing_Fee_Amount__c`, `Net_Disbursement__c` (formula: principal − fee, BR-35) |
| State | `Status__c` (Pending Disbursement default), `Closure_Type__c`, `Assigned_Officer__c` (User, active users only) |
| Disbursement | `Disbursement_Status__c` (Pending default), `Disbursement_Date__c`, `Disbursement_Reference__c` (UTR), `Payout_Account__c` (**encrypted**), `Core_Banking_Sync_Status__c` (no default) |
| Servicing | `Days_Past_Due__c` (default 0), `Overdue_Bucket__c` (formula, BR-49) |

Plus: Name `LN-{000000}`; activities, history, reports, search, Bulk and Streaming API on (Streaming is needed for Change Data Capture in LAMS-014); the **Loans** tab; a *Loan Layout*; **Loans** related lists on the application and Contact pages; Admin access in the partial profile. The roll-ups (Total Paid, Outstanding, Next Due…) need the instalment and payment objects, so they come in LAMS-013.

## 3. One loan per application: why a text key?

The natural idea is "make the `Loan_Application__c` lookup unique". **Salesforce doesn't allow unique lookups.** So we add a plain text field holding the application's Id and make *that* unique. The Offer Accepted flow (LAMS-053) will set `Application_Key__c = Loan_Application__c`. A second insert with the same key fails with `DUPLICATE_VALUE`, and that's a database rule, so it holds even when two transactions race.

The key is the **18-character** Id, the case-safe form. The 15-character Id is case-sensitive (`a02…AbC` ≠ `a02…abc`), which is why the field is marked case-sensitive unique: two genuinely different 15-character Ids must never be treated as duplicates.

## 4. Classic encrypted text

`Payout_Account__c` is **Text (Encrypted)**, Salesforce's classic encryption (no Shield licence needed):

- Stored encrypted (AES-128) at rest, max 175 characters (we use 20).
- **Mask type** *Last Four Characters Clear* and **mask character** `X` → `123456789012` shows as `XXXXXXXX9012`.
- Only users with the **View Encrypted Data** permission see the real number. In this org even the System Administrator profile doesn't have it (checked: `PermissionsViewEncryptedData = false`). LAMS-027 gives it to Operations only.
- **Limits:** can't be unique, an external ID, used in a SOQL `WHERE`, a report filter or a formula. You can't search for a loan by account number.

**What surprised us:** the check script read the value back in Apex and got **`XXXXXXXX9012`**, not the real number. The LAMS-027 spec said "Apex always reads the decrypted value". For anonymous Apex run by a user without the permission, that's wrong. It matters for LAMS-056: the payout callout must run as a user who *has* the permission, or the gateway would receive X's. The LAMS-027 spec and the parking lot were corrected. Same lesson as LAMS-010: test a claim about the platform before relying on it.

## 5. Other Salesforce concepts practised

- **Formula (Text) buckets.** The nightly job (LAMS-059) writes one number, `Days_Past_Due__c`; the formula turns it into Current / Soft / Watch / Substandard / Critical whenever it's read. BR-49's "61–90" and "91+" decided the boundary: day 90 is Substandard.
- **Lookup filter on User.** `User.IsActive = true` stops a loan from being assigned to someone who has left. Users can't be deleted, so `SetNull` is the only delete option for a User lookup.
- **Delete Restrict on the application.** An application with a loan can't be deleted (`DELETE_FAILED`, checked).
- **Field precision.** The spec said `Percent(3,2)`: 3 digits in total, 2 after the point, so at most **9.99%**. A 14% loan wouldn't fit. Built as `Percent(5,2)`, like the application, and the spec was corrected.
- **Activities enabled** so payout-failure and overdue Tasks (BR-36, BR-50) can be related to a loan.

## 6. How it was deployed and verified

```powershell
sf project retrieve start --metadata "Layout:Contact-Contact Layout" --target-org Lams     # to add the Loans related list
sf project deploy start --dry-run --source-dir force-app --target-org Lams
sf project deploy start --source-dir force-app/main/default/objects/Loan__c <tab> <3 layouts> force-app/main/default/profiles --target-org Lams
sf apex run --file scripts/apex/check-loan.apex --target-org Lams
```

```
Saved LN-000001: status=Pending Disbursement, disbursement=Pending, core banking=null, DPD=0, key=a02ak00000iVxCEAA0
Net disbursement: Rs 2,94,000 (expected 2,94,000)
Second loan, same key: DUPLICATE_VALUE
Buckets: 0→Current  6→Soft  30→Soft  31→Watch  60→Watch  61→Substandard  90→Substandard  91→Critical  blank→Current
Delete application: DELETE_FAILED
Payout account read back: XXXXXXXX9012 (expected XXXXXXXX9012)
OK: all LAMS-012 Apex checks passed
```

Everything is rolled back, so no loans are left in the org (the auto-numbers LN-000001 to 000003 are used up, so the first real loan will be LN-000004 or later).

## 7. Checks (Done when)

- [x] Object and all 20 fields exist in the org and in source
- [x] A test loan gets an `LN-` name, Status Pending Disbursement and Disbursement Status Pending
- [x] A second loan with the same Application_Key__c fails on the unique check
- [x] Principal 3,00,000 with fee 6,000 shows Net Disbursement ₹2,94,000
- [x] Days Past Due 0 / 6 / 31 / 61 / 90 / 91 shows Current / Soft / Watch / Substandard / Substandard / Critical
- [x] Payout account `123456789012` reads back as `XXXXXXXX9012` for a user without View Encrypted Data
- [x] BR-49 already stated 61–90 / 91+; the §10.5 row now points to it
- [x] Definition of Done: no Apex classes, so no coverage applies
