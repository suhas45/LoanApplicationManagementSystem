# LAMS-013 · Learning notes: EMI_Instalment__c, Payment__c and the loan roll-ups

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [013-emi-instalment-c-payment-c-loan-roll-ups-and.md](../milestones/M02-data-model/013-emi-instalment-c-payment-c-loan-roll-ups-and.md)

## 1. What this work item was about

A loan needs two lists under it: its **EMI schedule** (what is owed, month by month, BR-39, BR-40) and its **payments** (what came in, BR-41, BR-45). The loan then **summarises** both, so allocation (LAMS-058), the overdue batch (LAMS-059) and the dashboard (BR-63) read fields instead of running their own queries.

```
Loan__c LN-000004            Total_Paid__c            = SUM(Payment Amount, Status = Success)          8,979
 │                           Principal_Repaid__c      = SUM(EMI Principal_Paid__c)                      7,812
 │                           Outstanding_Principal__c = Principal − Principal_Repaid (formula)         92,188
 │                           Overdue_Amount__c        = SUM(EMI Balance_Due__c, Status = Overdue)    9,158.58
 │                           Next_Due_Date__c         = MIN(EMI Due_Date__c, Status not Paid/Cancelled)  row 2
 ├─ EMI Schedule (master-detail, Read/Write)
 │   ├─ #1  8,979  interest 1,167  principal 7,812  paid 8,979            Paid
 │   ├─ #2  8,979  interest 1,076  principal 7,903  late fee 179.58  paid 0  Overdue
 │   └─ #3  8,979  interest   983  principal 7,996  paid 0            Upcoming
 └─ Payments (master-detail, Read Only)
     └─ PAY-0000001  8,979  Online  TEST-001  Success
```

## 2. What was built

| Where | What |
| --- | --- |
| `EMI_Instalment__c` (`EMI-{0000000}`) | Master-detail to the loan (Read/Write); Instalment No and Due Date (required); EMI, Interest, Principal, Closing Balance; Late Fee and Amount Paid (default 0); Late Fee Waived, Waiver Reason; Status (Upcoming default, Due, Partly Paid, Paid, Overdue, Cancelled); Paid Date. Formulas **Principal_Paid__c** and **Balance_Due__c** |
| `Payment__c` (`PAY-{0000000}`) | Master-detail to the loan (**Read Only**); Amount, Payment Date (default today), Mode (all three required); **Reference** (required, unique, case-insensitive, External ID); Status (Success default, Failed, Reversed); Reversal Reason |
| `Loan__c` | Four roll-ups and one formula (above); a *Repayment* section on the Loan layout |
| Loan layout | **EMI Schedule** related list sorted by Instalment No, and a **Payments** related list |
| Admin profile | Both objects; formulas and roll-ups read-only |

## 3. The design idea: allocation writes one field

When a payment arrives, LAMS-058 spreads it over the instalments in the order *late fee → interest → principal* (BR-42), and writes **only `Amount_Paid__c`** on each row. Everything else follows from it:

```
Amount_Paid__c (written)
  → Principal_Paid__c = MIN(principal part, MAX(0, paid − late fee − interest))   formula on the row
  → Balance_Due__c    = EMI + late fee − paid  (0 if Cancelled)                  formula on the row
     → Principal_Repaid__c, Overdue_Amount__c                                     roll-ups on the loan
        → Outstanding_Principal__c                                                formula on the loan
```

A re-allocation after a reversal (BR-45) just rewrites `Amount_Paid__c`. No total can be left out of step, because no total is stored by code.

Row 1 shows the formula working: paid 8,979, late fee 0, interest 1,167 → 7,812 left for principal, which equals the principal part, so Principal_Paid = 7,812.

## 4. Salesforce concepts practised

- **Roll-ups can sum formula fields**, if the formula only uses fields on the same row and no `TODAY()`/`NOW()`. Principal_Paid__c and Balance_Due__c qualify. A cross-object formula or a date-based one would be refused.
- **Roll-up filters** use the child's field and API values, and *not equal to* takes a comma list: `Status__c notEqual "Paid, Cancelled"`. A MIN over no matching rows gives **blank**, which is what "no next due date" should look like.
- **Master-detail sharing setting.**
  - **Read/Write** (`writeRequiresMasterRead = false`, the schedule): to add or edit a row you need **edit** on the loan.
  - **Read Only** (`writeRequiresMasterRead = true`, payments): **read** on the loan is enough. That's what lets the Integration User post payments to loans it can only see (§11).
- **One master, several detail objects.** Loan__c is the master of both. A detail object can have at most two masters.
- **Unique + case-insensitive + External ID** on Reference: `TEST-001` and `test-001` are the same payment (AC-10), and integrations can upsert by reference.
- **Date default `TODAY()`** is a formula default, set on save, like a picklist default.
- **Cascade delete:** deleting the loan deleted its schedule and payments (checked). In real life loans are closed, not deleted.

## 5. How it was deployed and verified

```powershell
sf project deploy start --dry-run --source-dir force-app --target-org Lams       # passed first time
sf project deploy start --source-dir <EMI_Instalment__c> <Payment__c> <Loan__c> <3 layouts> force-app/main/default/profiles --target-org Lams
sf apex run --file scripts/apex/check-loan-rollups.apex --target-org Lams
```

```
Defaults: EMI-0000003 status=Upcoming, late fee=0.00, paid=0.00, waived=false | PAY-0000001 status=Success, date=2026-12-07
Worked example: total paid=8979.00 (8979), principal repaid=7812.00 (7812), outstanding=92188.00 (92188), overdue=9158.58 (9158.58), next due=2026-11-07 (2026-11-07)
Row 3 Cancelled: balance due=0.00 (0). Row 2 Paid: next due=null (blank), overdue=0.00 (0)
Second payment TEST-001: DUPLICATE_VALUE
Second payment test-001: DUPLICATE_VALUE
Payment Reversed: total paid=0.00 (0)
Loan deleted: child rows left=0 (0)
OK: all LAMS-013 checks passed
```

The check types in the 179.58 late fee from the spec's table. The real fee rule (2%, rounded to ₹1, so 180) belongs to the overdue batch, LAMS-059.

## 6. Checks (Done when)

- [x] Both objects, all fields and the five Loan__c fields exist in the org and in source
- [x] The worked example gives exactly the expected loan values
- [x] Row 3 Cancelled → Balance Due 0; row 2 Paid → Next Due Date blank
- [x] A second payment with reference `TEST-001` or `test-001` fails on the unique check
- [x] Payment Reversed → Total Paid 0
- [x] BRD §10.6 (Cancelled balance 0) and §10.7 (Success default) updated
- [x] Definition of Done: no Apex classes, so no coverage applies
