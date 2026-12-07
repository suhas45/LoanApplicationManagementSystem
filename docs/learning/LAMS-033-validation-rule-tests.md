# LAMS-033 · Learning notes: negative tests for every validation rule

**Date:** 2026-12-08 · **Milestone:** M05 – Validation rules · **Spec:** [033-negative-tests-for-every-rule.md](../milestones/M05-validation-rules/033-negative-tests-for-every-rule.md)

## 1. What this work item was about

LAMS-031 and 032 built 16 validation rules and checked them once, by hand. A hand check only tells you about **today**. This item turns each check into an Apex test that runs on every deploy. If someone later switches a rule off, loosens its formula or rewords its message, a test fails (NFR-10, the M05 exit criterion).

It also starts **`TestDataFactory`**, the shared builder of test data that every later test will use (§14).

## 2. What was built

| Class | Contents |
| --- | --- |
| `TestDataFactory` | `createSettings()` (§12 defaults), `createProduct(code)` (§5 seed values for PL/HL/AL/BL), `createBorrower(pan)` / `createBusinessBorrower(pan)` (Account with the right record type + Contact), `newApplication(...)` (picks the record type from the product), `createDocument`, `createLoan`, `newInstalment`, `newPayment`, `createUser(profile, groupOrPermSet)`. No hardcoded Ids: everything is looked up by name |
| `LoanApplicationValidationTest` | 22 tests: a `_fails` and a `_passes` test for each of the 11 application rules (several fails check two cases, such as amount too low **and** too high, or Refer **and** Fail), plus the 200-record bulk test |
| `ServicingValidationTest` | 13 tests: fails/passes for the 5 document, instalment and payment rules, the waiver on insert, a re-sent payment, and "Operations can't edit instalments at all" |

**The assertion pattern** checks three things: the save failed, **only one** rule fired, and the message is exactly the label:

```apex
Assert.isFalse(sr.isSuccess(), 'The rule should block the save');
Assert.areEqual(1, sr.getErrors().size(), 'Only this rule should fire: ' + sr.getErrors());
Assert.areEqual(System.Label.LAMS_VR_Terms_Locked, sr.getErrors()[0].getMessage());
```

The middle line catches a test that passes for the wrong reason, when another rule happens to block the save.

## 3. Key ideas

**`Database.insert/update(records, false)`** returns a result per record instead of throwing. That suits negative tests (read the error) and bulk tests (200 results).

**Insert straight into the status you need.** The tests create a Document Review or Offer Accepted application directly instead of walking it through Submitted. When submit automation arrives (LAMS-038), its callouts won't run in these tests.

**Test the rule, not something else.** In the waiver tests the loan's owner is set to the `runAs` user. Then record access can't be why a save fails, and only the rule is tested.

**Validation rules don't count toward code coverage**, and neither do `@IsTest` classes such as TestDataFactory. These tests guard *behaviour*, not the coverage number.

## 4. What the failures taught me

| Failure | Cause | Lesson |
| --- | --- | --- |
| Bulk test: `Too many SOQL queries: 101` | My helper queried the product and borrower for **each** of the 200 records | Query once, then `clone()` in the loop. Bulk tests catch exactly this kind of bug |
| Waiver as Operations: `DML operation UPDATE not allowed on EMI_Instalment__c` | Operations can only **read** instalments (LAMS-024). The save was stopped by object access **before** the rule ran | Good design: two layers. To test the rule itself, the test gives a second Operations user a **test-only permission set** with instalment edit. That user can edit but lacks LAMS_Waive_Late_Fee, so the rule is what stops them. The first layer has its own test, `operationsCannotEditInstalments` |
| `Permission Read EMI_Instalment__c depends on permission(s): Read Loan__c` | A child in a master-detail inherits access from its master | A permission set granting the child needs Read on the master too |
| As the admin: `fields being inaccessible … fieldNames: Loan_Application__c` on a document **update** | The test re-saved the whole record, which still carried the master-detail field. With reparenting off, that field is never updatable, and in these tests the DML was checked against field access | Update with `new Application_Document__c(Id = …, Status__c = …)`: **only the fields you change**. The same habit as LamsSettingsController (LAMS-030) |
| Insert as the test editor: `fieldNames: EMI_Amount__c` | The test-only set didn't grant that field | Granted it. A user needs edit on every field the insert sets |

## 5. Proof that the tests catch drift (spec step 4)

```
LA_Terms_Locked_After_Draft set to inactive and deployed:
  RULE OFF -> Fail  System.AssertException: Assertion Failed: The rule should block the save
Rule reactivated (source restored with git checkout) and deployed:
  RULE ON  -> Pass
```

## 6. Results

```powershell
sf apex run test --class-names LoanApplicationValidationTest ServicingValidationTest --result-format human --wait 15 --target-org Lams
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20 --target-org Lams
```

- The two new classes: **37/37** (the test methods plus the two `@TestSetup` runs, which the summary counts too).
- All local tests: **72/72**. FeatureToggle 99%, LamsSettingsController 97%.

The tests run as English users (the admin is `en_US`, and the factory's users are too). In Hindi, both `System.Label` and the rule message would come back in Hindi. They would still match, but failures would be harder to read.

## 7. Checks (Done when)

- [x] All 16 rules (11 from LAMS-031, 5 from LAMS-032) have a failing-save test asserting the `System.Label` text, and a passing counterpart
- [x] The 200-record bulk test passes
- [x] Both classes pass, and so does `RunLocalTests` (72/72)
- [x] TestDataFactory is committed with no hardcoded Ids
- [x] Definition of Done: drift detection shown; no production code changed
