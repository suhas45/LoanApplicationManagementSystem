# LAMS-043 · Learning notes: EligibilityService (Pass / Refer / Fail)

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [043-eligibilityservice-pass-refer-fail-tests.md](../milestones/M06-origination/043-eligibilityservice-pass-refer-fail-tests.md)

## 1. What this work item was about

The product's credit policy must be applied the same way every time (O2). Five rules plus KYC give **Pass**, **Refer** or **Fail**, with every breach listed (BR-11, BR-12, BR-13). It runs only once a credit score exists (AC-04). Built before LAMS-042, because KycService calls it at the end of its job.

## 2. What was built

| Piece | Contents |
| --- | --- |
| `EligibilityService` (`without sharing`) | `check()` (pure rules), `evaluate(Set<Id>)` for Apex, invocable **Run Eligibility** for flows (LAMS-044) |
| `EligibilityServiceTest` | 19 tests, **99%** coverage |
| 9 labels `LAMS_Elig_*` (+ Hindi) | Age, Income, Score, EMI_Ratio, LTV, KYC_Rejected, Missing, Soft, Hard |

## 3. The rules

| Rule | Breach | Refer (soft) when | Otherwise |
| --- | --- | --- | --- |
| Age at maturity | > Max_Age_At_Maturity__c, or no Birthdate | never | Fail |
| Minimum income | < Min_Monthly_Income__c, or blank | never | Fail |
| Minimum score | < Min_Credit_Score__c | shortfall ≤ 20 (Refer_Score_Tolerance__c) | Fail |
| EMI to income | > Max_EMI_To_Income__c, or blank | excess ≤ 5 points (Refer_Ratio_Tolerance__c) | Fail |
| LTV (Home, Auto only) | > Max_LTV__c, or blank | excess ≤ 5 points | Fail |
| KYC | Rejected | never | Fail whatever the rest says |

Any hard breach → Fail; else any soft breach → Refer; else Pass. A value equal to the limit passes.

Writes, in one update: Eligibility_Result__c, Eligibility_Notes__c (one line per breach, replacing the old text) and Eligibility_Run_Date__c. **No credit score → Skipped, nothing written** (the AC-04 guard).

## 4. Key ideas

**Separate rules from data.** `check()` does no SOQL and no DML. That makes 13 boundary tests cheap: 700 / 680 / 679, 50 / 55 / 55.01%, LTV 80 / 85 / 86%. `evaluate()` wraps it: one query, one update. The bulk test proves **1 SOQL + 1 DML for 200 applications**.

**Formula fields in tests.** `EMI_To_Income__c` can't be assigned in Apex ("field is not writeable"). Two tricks:
- Build the record from JSON: `JSON.deserialize('{"attributes":{"type":"Loan_Application__c"},"EMI_To_Income__c":55}', ...)`. Exact values, no DML.
- `Formula.recalculateFormulas(records)` evaluates the real formula without saving. **Found:** it computed `EMI__c` (same-record fields) but returned **null** for `EMI_To_Income__c` when `Borrower__r` was only in memory. With `Borrower__c` pointing at a *saved* Contact, it worked. So cross-object parts come from the database, not from the in-memory relationship.

**Percent fields hold the number shown.** The formula computes 0.50; Apex reads **50**. The tolerance in points is added directly (50 + 5 = 55).

**`String.format` is MessageFormat.**
- An apostrophe starts a quoted section, so "can't" would break the text. The label says "cannot".
- Numbers passed as numbers get locale formatting (25,000). Arguments are passed as strings.

**Tolerances come from settings.** The test sets Refer_Score_Tolerance__c to 0, and 690 on a 700 product becomes Fail. No number is hardcoded.

## 5. Results

```powershell
sf apex run test --class-names EligibilityServiceTest --code-coverage --result-format human --wait 10 --target-org Lams
```

- 19/19 pass, EligibilityService **99%**.
- All local tests **146/146**, org-wide coverage 92%.

## 6. Checks (Done when)

- [x] PL, score 790, ratio fine, age fine → Pass, no notes, run date set
- [x] Score 700 → Pass; 680 → Refer; 679 → Fail
- [x] EMI-to-income 55% on 50% → Refer; 55.01% → Fail; LTV 85% on Home → Refer; 86% → Fail; LTV ignored on PL
- [x] Age over the limit, income below minimum, no Birthdate → Fail with a note each
- [x] KYC Rejected with everything else passing → Fail
- [x] Several breaches → each one listed
- [x] No credit score → Skipped, nothing written
- [x] Tolerance 0 → 690 on 700 fails (read from settings)
- [x] 200 applications: 1 SOQL, 1 DML; invocable returns 200 results in request order
- [x] Coverage ≥ 90% (99%)
