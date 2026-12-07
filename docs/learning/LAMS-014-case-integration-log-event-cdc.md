# LAMS-014 · Learning notes: Case service requests, Integration_Log__c, Loan_Event__e and CDC

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [014-case-record-type-fields-integration-log-c-loan.md](../milestones/M02-data-model/014-case-record-type-fields-integration-log-c-loan.md)

## 1. What this work item was about

The last data structures of §10 (the settings come in M03):

| Need | Structure | BRs |
| --- | --- | --- |
| Borrowers ask for statements, prepayment quotes, address changes, disputes | **Case**, record type *Loan Service Request* | BR-57, BR-58 |
| Every external call leaves a trace, failures get retried | **Integration_Log__c** | BR-65, BR-66 |
| Other systems hear about business events | **Loan_Event__e** (platform event) | BR-68 |
| Core banking hears about every loan and payment change | **Change Data Capture** on Loan__c, Payment__c | BR-47 |

## 2. What was built

**Case**

```
Support process "LAMS Service Process"  (from Master): New (default), Working, Escalated, Closed
      ▲ used by
Record type Loan_Service_Request (default for System Administrator)
      Origin offers:        Phone, Portal, Agent      ← Portal and Agent added to the org-wide CaseOrigin value set
      Request Type offers:  Statement, Prepayment Quote, Address Change, Dispute
Fields: Loan__c, Loan_Application__c (lookups, Clear the value on delete, related list "Cases"),
        Request_Type__c, Prepayment_Quote_Amount__c
```

The Case layout got a *Loan Service Request* section. The Loan and Loan Application layouts got a **Cases** related list.

**Integration_Log__c** (`IL-{0000000}`): Integration (8 values; API names like `Credit_Bureau` match the future Integration_Setting__mdt records), Direction, Related Record Id, **Correlation Id** (required, unique, case-insensitive External ID), Status (Success, Failed, Retrying, Gave Up), HTTP Status, Request and Response (long text, masked later by LAMS-039), Duration, Retry Count (default 0), Next Retry At. It also has a tab, an *All* list view and a **Failed and Retrying** list view.

**Loan_Event__e**: High Volume, **Publish After Commit**. Fields: Event Type (required), Record Id, Loan Number, Amount (Number: events have no Currency type), Payload (JSON).

**CDC:** `ChangeEvents_Loan_ChangeEvent` and `ChangeEvents_Payment_ChangeEvent` (PlatformEventChannelMember metadata). 2 of the 5 Developer Edition slots are used, recorded in ORG_NOTES.

## 3. Concepts

**Support process → record type → picklist values.** Case Status values come from a *support process* (Opportunity uses sales processes, Lead uses lead processes). A Case record type must point to one. The record type then picks which values of *other* picklists to show: here Origin and Request Type. The UI API confirmed the dropdowns: Origin = Phone, Portal, Agent; Status = New, Working, Escalated, Closed (default New).

**Standard value sets are org-wide.** `CaseOrigin` belongs to every Case in the org. Adding Portal and Agent adds them everywhere; the record type only filters what *its* users see.

**Platform event vs CDC.**

| | Loan_Event__e | Loan__ChangeEvent (CDC) |
| --- | --- | --- |
| Who publishes | Your code (`EventBus.publish`) | The platform, on every create/update/delete/undelete |
| What it says | What you choose: "Loan Disbursed", amount, JSON | Which fields changed, with new values |
| Good for | Business meaning ("payment received") | Keeping a copy in sync (core banking) |

**Publish After Commit vs Publish Immediately.** After Commit means the event goes out only if the transaction commits. Our check publishes and then rolls back: `isSuccess()` is `true` (queued), but the event is **never delivered**. That's what we want, because subscribers never hear about a loan that wasn't really created. *Publish Immediately* would send it anyway, which suits logging-style events that must survive a failure.

**Unique + case-insensitive.** A UUID can arrive in upper or lower case. The check inserted the same correlation id in upper case and got `DUPLICATE_VALUE`.

**Apex surprise: `==` on strings ignores case.** The check printed "same id" for the upper-case attempt too, because `corr == corr.toUpperCase()` is **true** in Apex. `.equals()` is case-sensitive. Remember this whenever code compares ids, codes or references.

## 4. How it was deployed and verified

```powershell
sf project retrieve start --metadata StandardValueSet:CaseOrigin "Layout:Case-Case Layout" --target-org Lams   # start from the org's version
sf project deploy start --dry-run --source-dir force-app --target-org Lams      # passed first time
sf project deploy start --source-dir <Case process, record type, 4 fields> <CaseOrigin> <Integration_Log__c> <Loan_Event__e> <platformEventChannelMembers> <tab> <4 layouts> <profiles> --target-org Lams
sf apex run --file scripts/apex/check-case-log-event.apex --target-org Lams
sf api request rest "/services/data/v68.0/ui-api/object-info/Case/picklist-values/<recordTypeId>" --target-org Lams
sf data query -q "SELECT DeveloperName, SelectedEntity FROM PlatformEventChannelMember" --use-tooling-api --target-org Lams
```

```
Case 00001028 on LN-000007: type=Loan_Service_Request, request=Dispute, origin=Portal, status=New (Cases related list rows: 1)
Saved IL-0000004, retry count=0
Second log, same id: DUPLICATE_VALUE
Second log, same id in upper case: DUPLICATE_VALUE
Loan_Event__e publish: true
OK: all LAMS-014 Apex checks passed

Origin : Phone, Portal, Agent
Status : New, Working, Escalated, Closed   default=New
ChangeEvents_Loan_ChangeEvent    → Loan__ChangeEvent
ChangeEvents_Payment_ChangeEvent → Payment__ChangeEvent
```

Gotcha on the way: writing the script through PowerShell added a UTF-8 byte-order mark, and `sf apex run` then failed with *Invalid identifier '﻿'*. Save Apex files as UTF-8 **without** BOM.

## 5. Checks (Done when)

- [x] A Loan Service Request case (Dispute, Portal, on a loan) saves and appears in the loan's Cases related list
- [x] An Integration_Log__c row saves; a second with the same Correlation Id (any case) fails
- [x] The event publish prints `true`
- [x] CDC lists Loan and Payment (Setup → Integrations → Change Data Capture → Selected Entities)
- [x] Everything is in source and the `force-app` dry run succeeds
- [x] Definition of Done: no Apex classes, so no coverage applies
