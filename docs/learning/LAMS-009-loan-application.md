# LAMS-009 · Learning notes: Loan_Application__c, its fields and four record types

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [009-loan-application-c-fields-4-record-types.md](../milestones/M02-data-model/009-loan-application-c-fields-4-record-types.md)

## 1. What this work item was about

The **central object** of LAMS. One application links one borrower to one product (BR-01) and carries its status through every stage of the lifecycle (BRD §5):

```
                     Contact (borrower)                Loan_Product__c (active only)
                            ▲  Borrower__c                    ▲  Loan_Product__c
                            │  required, delete blocked       │  required, delete blocked, lookup filter
                     ┌──────┴─────────────────────────────────┴──────┐
                     │ Loan_Application__c   LA-000001                │
                     │ record type: Personal | Home | Auto | Business │
                     │ Status: Draft → Submitted → Document Review →  │
                     │         Under Review → Approved / Rejected →   │
                     │         Offer Accepted / Declined; Withdrawn,  │
                     │         Expired                                │
                     └───────────────────────────────────────────────┘
```

Formulas (LAMS-011), document roll-ups (LAMS-010) and validation rules (M05) are built on top of these fields.

## 2. What was built

| Group | Fields |
| --- | --- |
| Core | `Borrower__c`, `Loan_Product__c` (lookups), `Amount__c`, `Tenure__c` (all four required), `Purpose__c`, `Channel__c` (default Branch), `Status__c` (default Draft) |
| Credit and eligibility | `Interest_Rate__c`, `Credit_Score__c`, `Credit_Score_Source__c` (Bureau / Manual Override), `Override_Reason__c`, `Eligibility_Result__c` (Pass / Refer / Fail), `Eligibility_Notes__c`, `Eligibility_Run_Date__c` |
| Decision | `Approved_Amount__c`, `Rejection_Reason__c`, `Decision_Comments__c`, `Withdrawal_Reason__c` |
| Dates | `Submitted_Date__c`, `Decision_Date__c`, `Offer_Accepted_Date__c`, `Offer_Expiry_Date__c`, `Last_Activity_Date__c` |
| Partner | `External_Reference__c` (unique, case-insensitive External ID: the idempotency key, BR-06), `Partner_Name__c` |
| Product details | `Property_Value__c` (Home), `Vehicle_Price__c`, `Dealer_Name__c` (Auto), `GST_Number__c`, `Annual_Turnover__c` (Business), `Field_Verification_Status__c` |
| AI | `AI_Summary__c` (written by the Loan Officer Assistant, LAMS-086) |

32 fields, plus:

```
force-app/main/default/
├── objects/Loan_Application__c/
│   ├── Loan_Application__c.object-meta.xml     Name = LA-{000000} from 1; activities, history, reports, search
│   ├── fields/                                 32 fields
│   ├── recordTypes/                            Personal, Home, Auto, Business (each with its Purpose values)
│   └── listViews/All.listView-meta.xml         Name, Borrower, Product, Status, Amount, Channel
├── tabs/Loan_Application__c.tab-meta.xml
├── layouts/Loan_Application__c-Loan Application Layout…   every field, all four record types (LAMS-015 replaces it)
└── profiles/Admin.profile-meta.xml             + object, 28 fields, 4 record types (default Personal), layout, tab
scripts/apex/check-loan-application.apex       checks (rolled back)
```

## 3. Record types filter picklist values

The field `Purpose__c` holds **all 20 values**. Each record type allows only its own:

| Record type | Purpose values |
| --- | --- |
| Personal | Medical, Education, Wedding, Travel, Home Renovation, Debt Consolidation, Other |
| Home | Home Purchase, Construction, Plot Purchase, Balance Transfer, Home Improvement, Other |
| Auto | New Car, Used Car, Two-Wheeler, Commercial Vehicle, Other |
| Business | Working Capital, Equipment Purchase, Business Expansion, Inventory, Other |

- The record type XML lists the allowed values per picklist (`<picklistValues>`). We only wrote Purpose; the org filled every other picklist with all of its values, and the retrieve shows that.
- **The filter is a UI rule, not a database rule.** Apex and the API can still save `Wedding` on a Home application. If that ever matters, a validation rule enforces it (M05).
- **Record types don't hide fields.** Showing Vehicle Price only on Auto is the page layout's / Dynamic Forms' job (LAMS-015).
- The record type DeveloperNames match `Loan_Product__c.Record_Type_Name__c` (LAMS-007), so the screen flow (LAMS-035) can pick the record type from the product.

## 4. Errors on the way

| Error | Lesson |
| --- | --- |
| `startingNumber invalid at this location in type CustomObject` | The Name field is itself a field definition, so `startingNumber` goes **inside** `<nameField>`, next to `displayFormat` |
| (caught before deploying) `lookupFilter` and `valueSet` in the wrong place | Metadata XML elements have a fixed order. `lookupFilter` sits between `label` and `referenceTo`; `valueSet` comes after `type`. The safest reference is a file the org itself returned |

## 5. Salesforce concepts practised

- **Lookup vs master-detail.** These are lookups (the application has its own owner and sharing), made **required** with delete **Restrict**: a borrower or product that has applications can't be deleted (`DELETE_FAILED`, checked). A required lookup can't use "clear the value", so Restrict is the only choice.
- **Lookup filters** limit which records a lookup accepts. `Loan_Product__c.Active__c = true`, not optional, applies to Apex and the API too (`FIELD_FILTER_VALIDATION_EXCEPTION`, checked).
- **Auto-number Name** (`LA-000001`). Counters are never given back, even when a transaction rolls back: the check script consumed LA-000001, so the first real application will be LA-000002 or later.
- **Picklist defaults** (`Draft`, `Branch`) are applied **when the record is saved**, from the UI, Apex or the API. *Corrected in LAMS-010:* an earlier version of this note said a plain `new Loan_Application__c()` doesn't get them; a test showed it does. What's true: the in-memory record shows `null` until it's saved, so code that reads `app.Status__c` **before** insert sees nothing. `SObjectType.newSObject(recordTypeId, true)` loads them into memory up front, the way the New button pre-fills the form. A record inserted without a record type gets the running user's default (Personal for the admin).
- **External ID + Unique** on `External_Reference__c` lets the partner API (LAMS-069) **upsert** by the partner's reference. Sending the same request twice updates the application instead of duplicating it (idempotency, BR-06).
- **UI API for checks** that Apex can't do: `/ui-api/object-info/<object>/picklist-values/<recordTypeId>` returns exactly what a Lightning dropdown shows, per record type.

## 6. How it was deployed and verified

```powershell
sf project deploy start --dry-run --source-dir force-app --target-org Lams      # failed once (startingNumber), then passed
sf project deploy start --source-dir force-app/main/default/objects/Loan_Application__c "force-app/main/default/layouts/Loan_Application__c-Loan Application Layout.layout-meta.xml" force-app/main/default/tabs/Loan_Application__c.tab-meta.xml force-app/main/default/profiles --target-org Lams
sf apex run --file scripts/apex/check-loan-application.apex --target-org Lams
sf api request rest "/services/data/v68.0/ui-api/object-info/Loan_Application__c/picklist-values/<recordTypeId>" --target-org Lams
```

```
Saved LA-000001: type=Personal, status=Draft, channel=Branch
Duplicate External Reference rejected: DUPLICATE_VALUE
Inactive product refused: FIELD_FILTER_VALIDATION_EXCEPTION – Choose an active loan product.
Missing borrower refused: REQUIRED_FIELD_MISSING
Delete borrower refused: DELETE_FAILED
Delete product refused: DELETE_FAILED
UI API: each record type shows only its own Purpose values; Status default Draft, Channel default Branch
```

## 7. Checks (Done when)

- [x] 32 custom fields and four record types in the org and in source (each record type file holds its Purpose values)
- [x] A new Personal application gets an `LA-000001`-style name, Status Draft, Channel Branch; Purpose offers only the Personal values
- [x] A Home application offers only the Home Purpose values (and Auto and Business theirs)
- [x] A second application with the same External Reference fails the unique check (any case)
- [x] An inactive product can't be selected; a Contact (and a product) with an application can't be deleted
- [x] Dry-run deploy of `force-app` succeeds
- [x] BRD §10.3 already says Purpose__c is a Picklist (changed in v2.1), so no edit needed
- [x] Definition of Done: no Apex classes, so no coverage applies; the lookup-filter message moves to a custom label in LAMS-021
