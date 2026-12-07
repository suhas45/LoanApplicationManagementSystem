# LAMS-010 · Learning notes: Application_Document__c, roll-ups and Docs_Complete__c

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [010-application-document-c-roll-ups-docs-complete-c.md](../milestones/M02-data-model/010-application-document-c-roll-ups-docs-complete-c.md)

## 1. What this work item was about

Each application gets **its own document checklist** (BR-16): one `Application_Document__c` row per document, moving **Requested → Uploaded → Verified or Rejected** (BR-17, BR-18). The application must know, without code, **when every mandatory document is verified** (BR-19).

```
Loan_Application__c  LA-000002                         Mandatory_Docs__c          = 2   (roll-up COUNT, Mandatory)
 ├─ AD-000004  PAN Card        mandatory  Verified     Mandatory_Docs_Verified__c = 1   (roll-up COUNT, Mandatory AND Verified)
 ├─ AD-000005  Salary Slips    mandatory  Uploaded     Docs_Complete__c           = false
 └─ AD-000006  Bank Statement  optional   Requested       = AND(Mandatory_Docs__c > 0,
        └─ 📎 pan-card.pdf  (ContentDocumentLink to AD-000004 only)   Mandatory_Docs__c = Mandatory_Docs_Verified__c)
```

## 2. What was built

| Where | What |
| --- | --- |
| `Application_Document__c` | Name `AD-{000000}`; **master-detail** to the application (related list *Documents*, anyone with edit on the application can add or edit rows); `Document_Type__c` (global value set `LAMS_Document_Type`, required); `Mandatory__c` (default false); `Status__c` (Requested default, Uploaded, Verified, Rejected); `Rejection_Reason__c`; `Verified_By__c` (User); `Verified_Date__c` |
| `Loan_Application__c` | `Mandatory_Docs__c` and `Mandatory_Docs_Verified__c` (roll-up summaries), `Docs_Complete__c` (checkbox formula) |
| Layouts | Document row: fields plus the **Files** related list. Application: a *Documents* section (the three fields, read-only) and the **Documents** related list |
| Admin profile | Object access; the roll-ups and formula are read-only (they can't be edited anyway) |

The file itself isn't a field. Salesforce Files store it as a `ContentDocument`, linked to the row by a `ContentDocumentLink`. File type and size limits (PDF/JPG/PNG, ≤ 10 MB) belong to the upload component (LAMS-045).

## 3. Why the `> 0` guard matters

"All mandatory documents are verified" is **vacuously true when there are none**: 0 verified out of 0 required. The v1 design had `Mandatory_Docs__c = Mandatory_Docs_Verified__c`, which made an application with no checklist look complete (appendix #4). `AND(Mandatory_Docs__c > 0, …)` makes "complete" require at least one mandatory document.

## 4. Errors and corrections on the way

| What | Lesson |
| --- | --- |
| `Invalid field: Application_Document__c.Document_Type__c in related list` | A layout's related-list columns use the **plain** field name (`Document_Type__c`). `Object.Field` is for roll-up filters and summary keys, not layouts |
| **Correction to LAMS-009:** picklist defaults *do* apply to a plain Apex insert | The new row got `Status__c = Requested` without setting it. A follow-up test on `Loan_Application__c` showed Draft and Branch applied on save. What's actually true: the value is `null` **in memory before insert**. The LAMS-009 note and the parking-lot entry were corrected. The lesson: a claim about platform behaviour in a note needs a test behind it |

## 5. Salesforce concepts practised

- **Roll-up summaries need master-detail.** COUNT, SUM, MIN and MAX of child rows, optionally filtered (`Mandatory__c = True AND Status__c = Verified`), recalculated by the platform on every child insert, update and delete. No Apex. The filter's values use the API value (`Verified`) and `True`/`False` for checkboxes.
- **Master-detail sharing setting.** *Read/Write* (`writeRequiresMasterRead = false`) means users need **edit** on the application to create or change its rows. *Read Only* would let anyone who can *see* the application add rows.
- **Formula fields recalculate on read.** `Docs_Complete__c` changes when a child row changes, but the application record isn't saved, so **no record-triggered flow fires on the application**. That's why the Document Verified flow (LAMS-046) triggers on the document row.
- **Salesforce Files:** `ContentVersion` (a file version, with `VersionData`) → `ContentDocument` (the file) → `ContentDocumentLink` (shares it to a record). Setting `FirstPublishLocationId` on insert creates the link to the row in one step. The check proved the file links to its own row only.
- **Cascade delete:** deleting the application deleted its document rows (checked).
- **Lookup to User** (`Verified_By__c`): no related list on the User page, and `SetNull` on delete (users are deactivated, never deleted, in practice).

## 6. How it was deployed and verified

```powershell
sf project deploy start --dry-run --source-dir force-app --target-org Lams        # failed once (related list field names), then passed
sf project deploy start --source-dir force-app/main/default/objects/Application_Document__c <3 Loan_Application__c fields> <2 layouts> force-app/main/default/profiles --target-org Lams
sf apex run --file scripts/apex/check-application-documents.apex --target-org Lams
```

```
Case 1, no rows:        mandatory=0, verified=0, complete=false
New row AD-000003: status=Requested, mandatory=false (defaults)
Case 2, 1 of 2 verified: mandatory=2, verified=1, complete=false
Case 3, 2 of 2 verified: mandatory=2, verified=2, complete=true
Case 4, one rejected:    mandatory=2, verified=1, complete=false
File pan-card.pdf: linked to its row=1, to a sibling row=0, to another application's row=0
OK: deleting the application deleted its document rows; all LAMS-010 checks passed
```

## 7. Checks (Done when)

- [x] Object, fields and both roll-ups exist in the org and in source
- [x] No documents: `Docs_Complete__c` = false
- [x] Two mandatory + one optional, one mandatory Verified: 2 / 1 / false
- [x] Both mandatory Verified (optional still Requested): true
- [x] A verified mandatory row changed to Rejected: false again; deleting the application deletes its rows
- [x] A PDF on one row's Files shows on that row only (checked with `ContentDocumentLink`, not by clicking)
- [x] Definition of Done: no Apex classes, so no coverage applies
