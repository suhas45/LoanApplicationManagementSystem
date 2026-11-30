# LAMS-094 · Learning notes: borrower record types on Account, Contact controlled by parent

**Date:** 2026-11-30 · **Milestone:** M02 – Data model · **Spec:** [094-account-record-types-individual-and-business-borrower.md](../milestones/M02-data-model/094-account-record-types-individual-and-business-borrower.md)

## 1. What this work item was about

This item decides **what a borrower is** in Salesforce, before any borrower data exists:

```
Individual (PL, HL, AL)                      Small business (BL)
┌──────────────────────────────┐             ┌──────────────────────────────┐
│ Account  "Aarav Sharma"      │             │ Account  "Iyer Traders"      │
│ record type Individual_Borrower            │ record type Business_Borrower│
│   └─ Contact Aarav Sharma    │ ← borrower  │   └─ Contact Kavya Iyer      │ ← director = borrower
└──────────────────────────────┘             └──────────────────────────────┘
```

- **One Account per borrower**, always with a Contact. Same shape for both types, so queries, flows and tests need one code path.
- **No Person Accounts.** Enabling them can never be undone (BRD Appendix D1).
- **Contact sharing = Controlled by Parent:** whoever can see the Account sees its Contacts. The portal (LAMS-077) and lead conversion (LAMS-098) rely on this.

## 2. What was built

```
force-app/main/default/
├── objects/Account/recordTypes/
│   ├── Individual_Borrower.recordType-meta.xml
│   └── Business_Borrower.recordType-meta.xml
├── layouts/
│   ├── Account-Individual Borrower Layout.layout-meta.xml   Name, Phone, Owner, Parent; Billing Address; Contacts list
│   └── Account-Business Borrower Layout.layout-meta.xml     + Website, Industry
├── objects/Contact/Contact.object-meta.xml                  sharingModel + externalSharingModel = ControlledByParent
└── profiles/Admin.profile-meta.xml                          both record types visible; Individual Borrower is the default
scripts/apex/check-borrower-record-types.apex                smoke test
```

The metadata was written by hand, deployed, and then **retrieved back**. The retrieve added every picklist value to the record type files (Industry, Type, Rating…), so the files hold exactly what the org stored.

## 3. How it was deployed

```powershell
sf project deploy start --dry-run --source-dir force-app --target-org Lams          # check first
sf project deploy start --source-dir force-app/main/default/objects force-app/main/default/layouts force-app/main/default/profiles --target-org Lams
sf project retrieve start --metadata RecordType:Account.Individual_Borrower RecordType:Account.Business_Borrower "Layout:Account-Individual Borrower Layout" "Layout:Account-Business Borrower Layout" --target-org Lams
```

**The first dry run failed:** `Layout must contain an item for required layout field: ParentId`. Every Account layout must include *Parent Account*, even if LAMS never uses it. It was added under Account Owner. That's why a dry run comes first: nothing was saved until it passed.

## 4. Things the org taught us

| Finding | What it means |
| --- | --- |
| Contact OWD was **already** Controlled by Parent | Newer orgs default to it. The change became "capture it in source" |
| Retrieving `CustomObject:Contact` brought back **45 files** (list views, standard fields, 80 action overrides) | For a standard object, keep only what you own. The file was cut to the two sharing lines. A partial standard-object file deploys only what it contains |
| **18 sample roles** exist (CEO, sales teams…) | Developer Edition sample data, not in the spec. Harmless here; parked for LAMS-022 |
| No sample Accounts or Leads to delete | The one Account (*Conscendo*) and Case (*interview*) were made by hand, so they were left alone. Spec step 1 skipped |
| A record type created through the Metadata API got **all** picklist values | No empty Industry dropdown. Retrieving proved it, rather than assuming |

## 5. Salesforce concepts practised

- **Record types** give one object different business processes, picklist values and page layouts. The *layout* a user sees depends on **profile + record type** (`layoutAssignments`). Which record types a user can pick, and their default, are also per profile (`recordTypeVisibilities`).
- **Default record type matters.** Anything that creates an Account without setting `RecordTypeId`, such as the standard lead *Convert* button, uses the running user's default. Here that's Individual Borrower.
- **Look record types up by DeveloperName, never by Id.** Ids differ between orgs:
  `Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Individual_Borrower').getRecordTypeId()`
- **Controlled by Parent** removes Contact sharing entirely. A Contact *without* an Account is then visible only to its owner and admins, which is why every borrower Contact gets an Account.
- **Cascade delete:** deleting an Account deletes its Contacts. The smoke test asserts this.
- **Account data skew:** more than about 10,000 children under one Account slows sharing recalculation and causes lock errors. One Account per borrower avoids it.
- **Partial profiles in source.** A Profile deploy changes only the elements in the file. A small `Admin.profile-meta.xml` with just the Account record type settings is safe. A full profile retrieve would be thousands of lines and would overwrite things on deploy.
- **Person Accounts are a one-way door.** They add person fields to Account and `__pc` copies of Contact fields. Decide before data exists.

## 6. How it was verified

`sf apex run --file scripts/apex/check-borrower-record-types.apex --target-org Lams`:

```
Individual_Borrower: active=true, available to me=true, my default=true
Business_Borrower: active=true, available to me=true, my default=false
Saved: record type=Individual_Borrower, contacts=1
OK: Account and its Contact deleted together
```

Plus `RecordType` query (both active), `Organization.DefaultContactAccess = ControlledByParent`, and no `IsPersonAccount` field (Person Accounts off).

## 7. Checks (Done when)

- [x] Contact OWD Controlled by Parent (internal and external). Pre-checks: no Contact sharing rules, no Apex/flows using Contact, no sites. 18 sample roles found, in the Parking lot
- [x] Both record types active, each with its own layout; System Administrator defaults to Individual Borrower
- [x] Smoke script: Individual Borrower Account with one Contact; deleting the Account removes the Contact
- [x] Person Accounts not enabled; decision in BRD (§10.1, Appendix D1) and ORG_NOTES manual steps
- [x] Record types, layouts and the Contact file in `force-app/`; dry-run deploy succeeds
