# LAMS-028 · Learning notes: Field History Tracking

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [028-field-history-tracking.md](../milestones/M04-security/028-field-history-tracking.md)

## 1. What this work item was about

BR-73 and objective O6 say every important change to an application or a loan must be traceable: what changed, from what, to what, by whom and when. Salesforce does this with **Field History Tracking**. You switch it on for the object, pick up to 20 fields, and every save that changes one of them writes a row to a read-only history object.

## 2. What was built

| Object | History object | Tracked fields |
| --- | --- | --- |
| Loan_Application__c | `Loan_Application__History` | Status__c, Amount__c, Approved_Amount__c, Eligibility_Result__c, Credit_Score_Source__c, Credit_Score__c |
| Loan__c | `Loan__History` | Status__c, Disbursement_Status__c, Assigned_Officer__c |

In source this is `<trackHistory>true</trackHistory>` in the 9 field files. `<enableHistory>true</enableHistory>` was already on both objects, set back when they were created in M02.

**Why Credit_Score__c too:** Credit_Score_Source__c records that an override happened. The score itself shows the old and new value, so an auditor sees "bureau 640 → manual 700" (BR-15). It's now in the BRD §11 audit list.

**Layouts and pages needed no change.** The four application layouts and the Loan layout already had the History related list (`RelatedHistoryList`, added in LAMS-015). The Lightning pages use `force:relatedListContainer`, which shows the layout's related lists, so History appears there too.

## 3. How it was verified

Tracked fields in the org (Tooling `FieldDefinition WHERE IsFieldHistoryTracked = true`): all 9 listed.

**Committed walk-through** on a temporary application and loan, both deleted afterwards:

```
Loan_Application__History
  created     null       null
  Amount__c   50000      150000      Sai suhas Vaddeman
  Status__c   Draft      Submitted   Sai suhas Vaddeman

Loan__History
  created                 null                  null
  Disbursement_Status__c  Pending               In Progress
  Assigned_Officer__c     null                  Sai suhas Vaddeman   (DataType Text)
  Assigned_Officer__c     null                  005ak00000nQNJJAA4   (DataType EntityId)
  Status__c               Pending Disbursement  Active
```

**A lookup change writes two rows:** one with the display name and one with the record Id. The UI shows one line. A report or query must filter on `DataType`, or it counts each reassignment twice.

The first loan test silently recorded nothing: `Initiated` isn't a valid Disbursement_Status__c value, and the failure was hidden because I'd sent the error output to null. The valid values are Pending, In Progress, Disbursed and Failed. Lesson: never discard the error output of a command whose result you're checking.

### Check it in the org

- **Object Manager → Loan Application → Fields & Relationships → Set History Tracking:** *Enable Loan Application History* is ticked, with the 6 fields. Do the same check on **Loan** for its 3 fields.
- **Open your application LA-000042 and change the Amount:** the **Loan Application History** related list shows the old and new amount.

## 4. Things to know

| Point | Detail |
| --- | --- |
| Read only | You can query `…__History` but never insert or edit it. That's what makes it an audit trail |
| Not in tests | History rows aren't created in Apex tests, so the check is done on committed data in the org |
| Follows FLS | A user who can't see Credit_Score__c doesn't see its history rows. Operations will be checked by logging in (LAMS-029) |
| Long text | Long Text Area changes are logged without old and new values. That's one reason Eligibility_Notes__c isn't tracked |
| **Retention** | **18 months in the UI, 24 months through the API.** NFR-07 asks for 7 years, which needs Field Audit Trail (Shield) or an archive job. Noted in the parking lot as a decision before go-live |
| Limit | 20 tracked fields per object (we use 6 and 3) |

## 5. Checks (Done when)

- [x] History tracking is on for Loan_Application__c (6 fields) and Loan__c (3 fields), in source and deployed
- [x] Changing Amount__c and Status__c created two history rows with old and new values
- [x] The History related list is on every application layout and the Loan layout, and the Lightning pages show it through the related list container
- [ ] Operations can't see Credit_Score__c history. *Follows from FLS (LAMS-027 tests); the login check waits for LAMS-029*
- [x] Definition of Done: config only; test records cleaned up
