# LAMS-031 · Learning notes: Loan Application validation rules

**Date:** 2026-12-08 · **Milestone:** M05 – Validation rules · **Spec:** [031-loan-application-c-rules-10.md](../milestones/M05-validation-rules/031-loan-application-c-rules-10.md)

## 1. What this work item was about

M04 decided **who** may change an application. M05 decides **what values are allowed**, whoever saves them: a loan officer, a borrower in the portal, the partner API or a flow. A **validation rule** is a formula that runs on every save. If the formula is true, the save is blocked and the user sees the rule's message.

## 2. The 11 rules

§13.1 lists 10 rules. Row 9 ("rejection reason / withdrawal reason") became two rules, so each can show its own message.

| # | Rule | Blocks … | Shown on | BR |
| --- | --- | --- | --- | --- |
| 1 | LA_Amount_Within_Product_Limits | an amount outside the product's min–max | Amount | BR-03 |
| 2 | LA_Tenure_Within_Product_Limits | a tenure outside the product's min–max months | Tenure | BR-03 |
| 3 | LA_Terms_Locked_After_Draft | changing product, amount or tenure once the application has left Draft | Top of page | BR-08 |
| 4 | LA_Approved_Amount_Not_Above_Amount | approving more than was asked for | Approved Amount | BR-25 |
| 5 | LA_Under_Review_Needs_Docs | moving to Under Review before all mandatory documents are verified | Top of page | BR-19 |
| 6 | LA_Approval_Needs_Score_And_Result | approving without a credit score and an eligibility result | Top of page | BR-11 |
| 7 | LA_Override_Reason_Required | a manual score override with no reason | Override Reason | BR-15 |
| 8 | LA_Comments_For_Refer_Or_Fail | approving a Refer or Fail result without decision comments | Decision Comments | BR-23 |
| 9a | LA_Rejection_Reason_Required | rejecting without a reason | Rejection Reason | BR-26 |
| 9b | LA_Withdrawal_Reason_Required | withdrawing without a reason | Withdrawal Reason | BR-32 |
| 10 | LA_Locked_After_Offer_Accepted | changing amount, tenure or approved amount after the offer is accepted | Top of page | BR-29 |

**Files:** `objects/Loan_Application__c/validationRules/*.validationRule-meta.xml` (11) and `objectTranslations/Loan_Application__c-hi/` (Hindi messages).

**Messages come from the LAMS-021 labels.** A validation rule can't reference `$Label`, so each message is a **copy** of its label's English text. The rule's Description names the label (`Label: LAMS_VR_Terms_Locked; BR-08`). I generated the 11 files from one table that reads the label file, so the copies are exact. In LAMS-033 the tests compare `System.Label.X` with the real message, so if a copy ever drifts, a test fails.

## 3. Key ideas

**Rules on a change, not on a state.** Most rules use `ISNEW()`, `ISCHANGED()` or `PRIORVALUE()`:

| Rule | Why it only fires on a change |
| --- | --- |
| 1, 2 (limits) | Fire only when amount, tenure or product changes. If the Credit Head later tightens a product's limits, old applications can still be saved |
| 5, 6, 8, 9a, 9b (status) | Fire only when Status **changes**. A roll-up summary recalculation saves the parent again, and that save must not fail because of an old state |
| 3 (terms locked) | Uses the **prior** status, so the save that moves Draft → Submitted can still carry final edits |
| 10 (offer accepted) | Uses the **current** status. Approved Amount stays editable until Offer Accepted, because approvers reduce it (BR-25) |

**Picklists** need `ISPICKVAL(field, "value")` or `TEXT(field)`. `ISBLANK(picklist)` doesn't compile, which is why rule 9a uses `ISBLANK(TEXT(Rejection_Reason__c))`.

**Cross-object fields** work in validation rules: rules 1 and 2 read `Loan_Product__r.Min_Amount__c` through the lookup.

**No bypass.** There's no "skip validation" permission. Automation must save valid data like everyone else.

**Gotcha for later (LAMS-048):** field updates done by an **approval process** don't run validation rules. When the approval process sets Status = Approved or Rejected, rules 6, 8 and 9a won't run. LAMS-048 must make the approver fill the comments and the rejection reason before the field update. Apex and Flow updates are checked as normal.

## 4. How it was verified

**Deploy:**
```powershell
sf project deploy start --source-dir force-app/main/default/objects/Loan_Application__c/validationRules --target-org Lams
sf project deploy start --source-dir force-app/main/default/objectTranslations/Loan_Application__c-hi --target-org Lams
```

**Each rule tried once in the org** with anonymous Apex that **rolls back**. Validation rules run inside the save, so a rollback test sees them, unlike the sharing rules in M04. Each bad save had to fail with **exactly** its label's text:

```
PL limits 50000.00-1000000.00 / 12-60
PASS 1 amount 40000
PASS 2 tenure 6
PASS ok valid draft
PASS 3 amount edit in Document Review
PASS ok edit on the Draft->Submitted save
PASS 4 approved > amount
PASS 5 Under Review, docs incomplete
PASS 6 Approved without score
PASS 7 override without reason
PASS 8 Approved on Refer, no comments
PASS ok Approved with score and Pass
PASS 9a Rejected without reason
PASS 9b Withdrawn without reason
PASS 10 change after Offer Accepted
ALL PASS (rolled back)
```

Afterwards the org still had only LA-000042.

**Round trip:** all 11 rules and 11 Hindi messages retrieved from the org match source. **Regression:** all local tests pass, 35/35.

**Hindi:** Loan Application had no translations at all before (only `<!-- -->` placeholders in the retrieve), so the translation file holds just the 11 messages. A user whose language is Hindi (Priya Nair, LAMS-029) sees, for example, *आवेदन जमा होने के बाद उत्पाद, राशि और अवधि नहीं बदली जा सकती।*

### Check it in the org

1. **Object Manager → Loan Application → Validation Rules:** 11 active rules starting with `LA_`.
2. **New application:** Personal Loan, amount **40,000** → Save → red message under Amount: *Amount must be within the product's minimum and maximum amount.*
3. **Setup → Translation Workbench → Translate:** language Hindi, component *Validation Error Message*, object Loan Application. The 11 Hindi texts are there.

## 5. Checks (Done when)

- [x] 11 active rules with the names, formulas, error locations and messages from the spec, in `force-app/`
- [x] Each message matches its label's English value exactly, and has a Hindi translation in `objectTranslations/Loan_Application__c-hi/`
- [x] A ₹40,000 Personal Loan fails rule 1; editing Amount on a Document Review application fails rule 3; Under Review with no verified documents fails rule 5. *Checked through Apex saves (rolled back); try rule 1 in the UI with step 2 above*
- [x] The deploy succeeds; the negative tests follow in LAMS-033
- [x] Definition of Done: config only; all tests green
