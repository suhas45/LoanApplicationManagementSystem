# M05 – Validation rules

≈ 4h · 3 work items · Starts after: [M04 – Security](../M04-security/README.md)

**Goal:** Bad data is stopped at save time with clear, translatable messages.
**Exit criteria:** Every validation rule has a negative test.

## Work items

Tick items here; the linked file says what to build.

- [x] [LAMS-031](031-loan-application-c-rules-10.md) · Loan_Application__c rules (10) · `M` — done 2026-12-08 (11 rules, row 9 split; each checked in the org; Hindi messages)
- [x] [LAMS-032](032-application-document-c-emi-instalment-c-payment.md) · Application_Document__c, EMI_Instalment__c, Payment__c rules · `S` — done 2026-12-08 (5 rules + Hindi; the no-permission waiver case is tested in LAMS-033)
- [x] [LAMS-033](033-negative-tests-for-every-rule.md) · Negative tests for every rule · `S` — done 2026-12-08 (TestDataFactory + 2 test classes, 37/37; drift shown; RunLocalTests 72/72)

## Milestone exit checklist

- [x] All work items above ticked
- [x] Exit criteria demoed: Every validation rule has a negative test. (16 rules, each with a failing and a passing test; switching LA_Terms_Locked_After_Draft off made its test fail, LAMS-033)
- [x] Coverage ≥ 90% for every Apex class added in this milestone (none: TestDataFactory and the two test classes are `@IsTest`; validation rules don't count toward coverage)
- [x] Devlog entry written in [DEVLOG.md](../DEVLOG.md)
- [x] BRD updated if the design changed (no design change: row 9 of §13.1 split into two rules, as the LAMS-031 spec planned)

## Parking lot

_Bugs and ideas found during this milestone. Add them here; don't fix them in the current branch._

- **Approval process field updates skip validation rules** (LAMS-031). Rules 6, 8 and 9a won't run when the Loan Approval process (LAMS-048) sets Status. LAMS-048 must make the approver fill Decision_Comments__c and Rejection_Reason__c first.
- ~~**Waiver without permission not shown yet**~~ Done in LAMS-033: `ServicingValidationTest.waiverNeedsPermission_fails`. Was (LAMS-032): The admin holds LAMS_Waive_Late_Fee, so the blocked case needs a `System.runAs` test with a user who lacks it (for example a Loan Officer). Do it in LAMS-033.
- **Two layers stop an Operations waiver** (LAMS-033). Operations can only read instalments (LAMS-024), so object access blocks them before EMI_Waiver_Needs_Permission runs. Today only Credit can edit instalments, and Credit holds the waiver right, so the rule is a safety net for anyone given instalment edit later. The test uses a test-only permission set to reach the rule.
- **Update only the fields you change** (LAMS-033). In tests, re-saving a whole record that still carries a non-reparentable master-detail field failed with "fields being inaccessible". Build `new X(Id = …, Field = …)` for updates.
