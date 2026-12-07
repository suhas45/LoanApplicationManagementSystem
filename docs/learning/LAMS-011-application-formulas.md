# LAMS-011 · Learning notes: Risk Grade, EMI, EMI-to-Income and LTV formulas

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [011-formulas-risk-grade-emi-emi-to-income-ltv.md](../milestones/M02-data-model/011-formulas-risk-grade-emi-emi-to-income-ltv.md)

## 1. What this work item was about

Four **formula fields** on `Loan_Application__c`, so screens, reports, approvers and the later EligibilityService (LAMS-043) all read **one consistent set of numbers**:

| Field | Type | Rule |
| --- | --- | --- |
| `Risk_Grade__c` | Text | Score ≥ 780 A, ≥ 740 B, ≥ 700 C, ≥ 650 D, else E; blank without a score (BR-14) |
| `EMI__c` | Currency, 0 decimals | Reducing balance, rounded to ₹1 (BR-39). Principal = approved amount, else requested. Rate = application rate, else the **product's** rate (drafts). Rate 0 → P ÷ n |
| `EMI_To_Income__c` | Percent, 2 decimals | (EMI + borrower's existing EMIs) ÷ borrower's monthly income; blank without income (BR-11) |
| `LTV__c` | Percent, 2 decimals | (Approved, else requested) amount ÷ property value (Home) or vehicle price (Auto); blank otherwise (BR-11, BR-25) |

Each has help text with its rule and BR ID. They sit read-only in a *Calculated* section on the application layout.

## 2. The EMI formula, and the bug we hit

The maths (BRD §10.6), with r = monthly rate and n = months:

```
EMI = P · r · (1+r)^n / ((1+r)^n − 1)
```

Written in the spec as `… * (1 + r) ^ Tenure__c / ((1 + r) ^ Tenure__c - 1)`. It **deployed fine** but returned **blank** on every record with a non-zero rate. Only the zero-rate branch (P ÷ n) worked.

**How we found the cause:**

1. The SOQL value was `null`. A formula that errors shows `#Error!` in the UI and `null` through the API.
2. `Formula.builder()` (Apex runtime formula engine) crashed with an internal Salesforce error, a dead end.
3. `Formula.recalculateFormulas(records)` recalculates a record's formula fields in memory **and returns the error text**: `Out of range argument to POWER() function`. It even failed for 1.01¹², so the cause wasn't big numbers. **The `^` operator fails when the exponent is a field.**

**Fix:** the identity **(1+r)ⁿ = EXP(n · LN(1+r))**:

```
ROUND( P * (rate/12) * EXP(Tenure__c * LN(1 + rate/12))
         / (EXP(Tenure__c * LN(1 + rate/12)) - 1), 0)
```

where `P = BLANKVALUE(Approved_Amount__c, Amount__c)` and `rate = BLANKVALUE(Interest_Rate__c, Loan_Product__r.Interest_Rate__c)`.

**Lessons:**
- A formula that *deploys* isn't a formula that *works*. Only a record with real values proves it.
- `Formula.recalculateFormulas()` is the tool for **why** a formula returns blank: it gives the error message that SOQL hides.
- EXP/LN is floating-point, so it could in theory differ from exact decimal maths by a fraction of a paisa, enough to flip a ROUND at exactly .5. The Apex EMI schedule (LAMS-055) and the calculator LWC (LAMS-034) must be tested against these same worked values.

## 3. Percent arithmetic

A Percent field **stores 14** and shows **14%**, but **inside a formula it is 0.14**. So the monthly rate is `rate / 12`, not `rate / 12 / 100` (the BRD's `÷ 100` is for when you start from 14). Apex reads the stored value, 14, and must divide by 100 itself. A Percent formula's *result* follows the same rule: the formula returns 0.2796 and the field shows 27.96%.

## 4. Salesforce concepts practised

- **Cross-object formulas:** `Loan_Product__r.Interest_Rate__c`, `Borrower__r.Monthly_Income__c`, `Borrower__r.Existing_EMI__c` read the parent **live**: change the borrower's income and every application's EMI-to-income changes. They count towards the limit of 15 unique relationships per object.
- **Formula referencing a formula:** `EMI_To_Income__c` uses `EMI__c`. Fine, but both count towards the compiled-size limit (5,000 characters).
- **`BLANKVALUE(a, b)`** = a unless blank, then b. It builds the fallbacks (approved → requested amount, application → product rate).
- **Treat blanks as blanks:** a missing input gives a blank result, not a misleading 0. `NULL` in a formula returns blank explicitly.
- **Formulas are calculated on read**, so they can't be tracked in field history and don't fire record-triggered flows when an input on a *parent* changes.

## 5. How it was deployed and verified

```powershell
sf project deploy start --source-dir <4 fields> <layout> force-app/main/default/profiles --target-org Lams
sf apex run --file scripts/apex/check-application-formulas.apex --target-org Lams
```

```
AC-09           EMI = Rs 8,979   (expected 8,979)
Approved amount EMI = Rs 7,183   (expected 7,183)
Zero rate       EMI = Rs 10,000   (expected 10,000)
Home EMI        EMI = Rs 53,984   (expected 53,984)
EMI-to-income   27.96%   (expected 27.96%)
LTV             80.00%   (expected 80.00%); Personal app LTV = null (expected blank)
No income       EMI-to-income = blank (expected blank)
Risk grades     780→A  779→B  740→B  739→C  700→C  650→D  649→E  blank→blank
OK: all LAMS-011 worked checks passed
```

## 6. Checks (Done when)

- [x] The four formula fields exist in the org and in source
- [x] Every row of the worked-checks table gives the expected value on a real record
- [x] **AC-09: ₹1,00,000 / 12 months / PL shows EMI ₹8,979** (M02 exit criterion)
- [x] BRD §10.3 already states the product-rate fallback and LTV on the approved amount (v2.1), so no edit needed
- [x] Definition of Done: no Apex classes, so no coverage applies
