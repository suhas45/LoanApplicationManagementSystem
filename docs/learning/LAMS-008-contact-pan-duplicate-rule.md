# LAMS-008 · Learning notes: borrower fields on Contact and one borrower per PAN

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [008-contact-custom-fields-pan-duplicate-rule.md](../milestones/M02-data-model/008-contact-custom-fields-pan-duplicate-rule.md)

## 1. What this work item was about

The standard **Contact is the borrower** (LAMS-094: one Account per borrower, the Contact is the person). This item gives it the fields that later steps read, and makes **PAN the borrower's identity**: one Contact per PAN (BR-02).

| Field | Type | Read by |
| --- | --- | --- |
| `PAN__c` | Text(10), unique (case-insensitive), External ID | Duplicate check, bureau and KYC callouts, mock triggers (LAMS-006) |
| `Employment_Type__c` | Picklist: Salaried, Self-Employed, Business | Eligibility, application forms |
| `Monthly_Income__c` | Currency | Eligibility (BR-11), EMI-to-income |
| `Existing_EMI__c` | Currency, default 0 | EMI-to-income (a default of 0 means the formula never adds a blank) |
| `KYC_Status__c` | Picklist: Pending (default), Verified, Rejected | KYC step (BR-13) |
| `KYC_Verified_Date__c` | Date | KYC reuse within `KYC_Reuse_Months__c` (BR-10) |
| `Preferred_Language__c` | Picklist: English (default), Hindi | Notification template language (BR-54) |
| `Repayment_Score__c` | Number(3,0), 0–100 | Written back from Data Cloud (LAMS-089) |
| `Pre_Approved__c` | Checkbox | Written back from Data Cloud (LAMS-089) |

The standard `Birthdate` field is used for age at maturity; nothing to build.

## 2. Three layers that protect the PAN

```
Save a Contact with PAN X
   │
   ├─ 1. Validation rule Contact_PAN_Format     "ABC123", "abcde1234f"   → rejected (format)
   │
   ├─ 2. Duplicate rule LAMS_Contact_PAN_Duplicate (via matching rule LAMS_Contact_PAN)
   │        PAN X already exists                                          → blocked, friendly message
   │
   └─ 3. Unique index on PAN__c                 anything that slips past  → database refuses
```

- **Format rule:** `AND(NOT(ISBLANK(PAN__c)), NOT(REGEX(PAN__c, "[A-Z]{5}[0-9]{4}[A-Z]")))`. A blank PAN is allowed, so non-borrower contacts still save. `REGEX()` must match the whole value, so no `^…$` anchors are needed.
- **Duplicate rule:** the friendly layer. Users see *"A borrower with this PAN already exists. Search for the existing borrower instead of creating a new one."* It **bypasses sharing**, so it also finds borrowers the user can't see (Accounts become Private in LAMS-026).
- **Unique index:** the hard guarantee. It holds for Apex, data loads and the API, even when someone bypasses the duplicate rule (checked).

## 3. What was built

```
force-app/main/default/
├── objects/Contact/fields/            9 fields
├── objects/Contact/validationRules/Contact_PAN_Format.validationRule-meta.xml
├── matchingRules/Contact.matchingRule-meta.xml                     LAMS_Contact_PAN: PAN__c exact, blanks never match
├── duplicateRules/Contact.LAMS_Contact_PAN_Duplicate…              Block on create and edit, bypass sharing, sort order 1
├── duplicateRules/Contact.Standard_Contact_Duplicate_Rule…         unchanged except sort order 1 → 2
└── profiles/Admin.profile-meta.xml                                 + field access for the 9 fields
scripts/apex/check-contact-pan.apex                                 checks (rolled back)
```

## 4. How it was deployed: two steps, on purpose

1. Fields, validation rule, **matching rule** and profile. Then wait until the matching rule's `RuleStatus` is `Active`: activation runs in the background, and a duplicate rule can't point at an inactive matching rule.
2. The **duplicate rules**.

```powershell
sf data query --query "SELECT DeveloperName, RuleStatus FROM MatchingRule WHERE SobjectType = 'Contact'" --target-org Lams
```

## 5. What went wrong and what it taught

| Problem | Cause | Fix / lesson |
| --- | --- | --- |
| `SortOrder must be in sequential order from 1.` | The org's *Standard Contact Duplicate Rule* already had sort order 1. Orders must be 1, 2, 3… without gaps or clashes | Deployed ours as 2 first, to see whether the order mattered |
| A duplicate PAN with the **same name and email** got *"Use one of these records?"* instead of our message | Duplicate rules run in sort order. The standard rule (name + email) matched first, and in Apex its alert surfaces as the error. A user would see the wrong message, or none if they then clicked through | **Ours is now 1, the standard rule is 2**, swapped in one deploy. The standard rule's file is in source only to hold that order. Its behaviour is unchanged |
| Retrieving the standard rule to inspect it put a file in `force-app` | `sf project retrieve` only writes inside the project | Read it, removed it, and later took it into source deliberately for the reorder |

The test that caught this was written **because** the risk was suspected. Testing only "different person, same PAN" would have passed and hidden the problem.

## 6. Salesforce concepts practised

- **Matching rule vs duplicate rule.** The matching rule says *what counts as the same record* (PAN exact). The duplicate rule says *what to do about it* (Block or Allow, alert text, sharing). One matching rule can serve several duplicate rules.
- **Bypass vs enforce sharing.** With *enforce*, a user isn't told about a duplicate they can't see, and the duplicate gets saved, or the unique index throws a raw error. *Bypass* is right when the duplicate must be caught regardless of visibility.
- **Duplicate rules apply to Apex DML too.** Errors come back as `Database.DuplicateError` (`DUPLICATES_DETECTED`). `DMLOptions.DuplicateRuleHeader.allowSave = true` skips Allow-type rules; the unique index still holds.
- **Restricted picklists with API name = label** (`Self-Employed`), so flows and Apex compare against the visible text.
- **Field defaults** (`Existing_EMI__c` = 0, `KYC_Status__c` = Pending, `Preferred_Language__c` = English) apply to Apex and API inserts, not only the UI.
- **External ID on PAN** makes upserts by PAN possible (seed data LAMS-016, partner API LAMS-069).

## 7. How it was verified

`sf apex run --file scripts/apex/check-contact-pan.apex --target-org Lams` (all rolled back):

```
Saved ABCDE1234F. Defaults: Existing EMI=0.00, KYC=Pending, language=English, pre-approved=false
Duplicate PAN, different person: DUPLICATES_DETECTED – A borrower with this PAN already exists. …
Duplicate PAN, same name + email: DUPLICATES_DETECTED – A borrower with this PAN already exists. …
PAN "abcde1234f" rejected: FIELD_CUSTOM_VALIDATION_EXCEPTION
PAN "ABC123" rejected: FIELD_CUSTOM_VALIDATION_EXCEPTION
Contact without PAN saved
Edit onto existing PAN blocked: DUPLICATES_DETECTED
With duplicate rule bypassed, unique index still blocks: DUPLICATES_DETECTED
OK: all LAMS-008 checks passed
```

## 8. Checks (Done when)

- [x] All nine fields exist in the org and in `force-app/main/default/objects/Contact/`
- [x] `ABCDE1234F` saves; a second `ABCDE1234F` is blocked with the duplicate-rule alert text (also when the standard rule matches too, and on edit)
- [x] `abcde1234f` is blocked (format rule)
- [x] `ABC123` is rejected by `Contact_PAN_Format`; a Contact with no PAN saves
- [x] `sf project deploy start --dry-run --source-dir force-app` succeeds
- [x] Definition of Done: no Apex classes, so no coverage applies; the alert and error texts move to custom labels in LAMS-021
