# M06 – Origination

≈ 18h · 11 work items · Starts after: [M05 – Validation rules](../M05-validation-rules/README.md)

**Goal:** An application can be captured, submitted, assigned, credit-scored, KYC-checked and given an eligibility result.

**Exit criteria:** AC-04, AC-05, AC-06.

**Order inside this milestone:** LAMS-039 before LAMS-041/LAMS-042; LAMS-043 before LAMS-042 can call it.

## Work items

Tick items here; the linked file says what to build.

- [x] [LAMS-034](034-emicalculator-lwc-jest-tests.md) · emiCalculator LWC + Jest tests · `M` — done 2026-12-08 (Jest 17/17, EmiCalculatorController 100%, RunLocalTests 74/74)
- [x] [LAMS-035](035-new-loan-application-screen-flow.md) · New Loan Application screen flow · `L` — done 2026-12-08 (deployed and active; RunLocalTests 74/74; UI walk-through pending owner, see the learning note)
- [x] [LAMS-036](036-loaneventpublisher-tests.md) · LoanEventPublisher + tests · `S` — done 2026-12-08 (9/9, 100% coverage; RunLocalTests 83/83)
- [x] [LAMS-037](037-ownerassignmentservice-tests.md) · OwnerAssignmentService + tests · `M` — done 2026-12-08 (11/11, 100% coverage; RunLocalTests 94/94)
- [x] [LAMS-038](038-application-submitted-flow.md) · Application Submitted flow · `M` — done 2026-12-08 (8/8 flow tests incl. AC-06; RunLocalTests 102/102)
- [x] [LAMS-039](039-integrationlogger-integrationretryable.md) · IntegrationLogger + IntegrationRetryable interface + tests · `M` — done 2026-12-08 (10/10, 99% coverage; RunLocalTests 112/112)
- [x] [LAMS-040](040-named-external-credentials-5-pointing-at-mocks.md) · Named + External Credentials (5) pointing at mocks · `S` — done 2026-12-08 (5 + 5 credentials; smoke test 5/5 reached the mocks; Login-As check pending owner)
- [x] [LAMS-041](041-creditbureauservice-httpcalloutmock-tests.md) · CreditBureauService + HttpCalloutMock tests · `L` — done 2026-12-08 (13 + 1 flow tests, 94% coverage; live mock-off check pending)
- [x] [LAMS-042](042-kycservice-wsdl2apex-webservicemock-tests.md) · KycService (WSDL2Apex) + WebServiceMock tests · `L` — done 2026-12-08 (13 + 1 chain tests, 96% coverage; KycSoapClient hand-written in WSDL2Apex form; manual AC-04 demo pending)
- [x] [LAMS-043](043-eligibilityservice-pass-refer-fail-tests.md) · EligibilityService (Pass/Refer/Fail) + tests · `L` — done 2026-12-08 (19 tests, 99% coverage)
- [x] [LAMS-044](044-override-credit-score-flow.md) · Override Credit Score flow · `S` — done 2026-12-08 (AC-05 test passes; button, screen validation and history checks are manual)

## Milestone exit checklist

- [ ] All work items above ticked
- [ ] Exit criteria demoed: AC-04, AC-05, AC-06.
- [ ] Coverage ≥ 90% for every Apex class added in this milestone
- [ ] Devlog entry written in [DEVLOG.md](../DEVLOG.md)
- [ ] BRD updated if the design changed

## Parking lot

_Bugs and ideas found during this milestone. Add them here; don't fix them in the current branch._

- **Utility bar label is a literal.** `LAMS_UtilityBar` item label "EMI Calculator" can't use `{!$Label…}` (deploy rejects expressions), so it isn't translated. The card title inside is translated.
- **`rate` is a String flow property.** Flow screen properties have no decimal type; LAMS-035 must pass the product rate as text.
- **Network-tab check is manual.** Jest proves no Apex call per keystroke; confirming in the browser's network tab is for the owner.
- **Husky not activated.** `node_modules` was installed with `npm install --ignore-scripts`, so the `.husky/pre-commit` hook isn't wired up (kept minimal, no CI).
- **LAMS-035 UI walk-through pending.** Screen flows can't be run from Apex or the CLI; the script is in `docs/learning/LAMS-035-new-loan-application-flow.md` §6.
- **Birthdate and Mobile optional in the flow.** Dynamic record fields can't be made required in a flow; only the field definition can. Eligibility needs Birthdate (age at maturity), so consider making it required elsewhere before LAMS-040.
- **Resume Application and Apply tab labels are literal.** Quick action and tab labels aren't translated yet (no `quickActions` / `customTabs` entries in `hi.translation`).
- **Campaign__c on the Borrower screen** waits for LAMS-099 (spec, Campaign v2.2).
- **Portal borrower loses sight of their application after submit until LAMS-077.** Application Submitted moves the owner to a Loan Officer; the sharing set (Borrower__c = User.ContactId) that keeps the borrower's access comes in LAMS-077. Until then New Loan Application's *Done* screen shows no application number for a portal borrower (its final Get Records runs with their sharing).
- **OwnerAssignmentService now queries WITH SYSTEM_MODE** (found in LAMS-038: portal users can't see `User.UserRole`). Mention it in BRD §14 when the BRD is next revised.
- **ApiKey values are not in source.** A new org needs the five Mock principals' ApiKey entered again (Setup → Named Credentials → External Credentials → Principals). Add to the README setup steps (LAMS-092).
- **LAMS-040 Login-As check pending:** run the Credit_Bureau callout as Priya Sharma (Loan Officer).
- **Integration_Setting__mdt queried WITH SYSTEM_MODE** in CreditBureauService (found in LAMS-041: a portal borrower's job gets "sObject type not supported"). KycService and later services that read the metadata from a portal-started job need the same.
- ~~**KycService is a stub** (0% coverage) until LAMS-042 replaces it.~~ Resolved in LAMS-042 (KycService also reads the metadata WITH SYSTEM_MODE).
- **LAMS-041 live check pending:** Bureau_Mock_Mode__c off, submit for PANs ending 9, 8 and 4 (503 / 685 / 790). Uses Beeceptor requests (50 a day).
- **Retry from IntegrationRetryBatch (LAMS-072) must use scope 1:** retry() may enqueue one KycService job, and a batch execute may enqueue only one.
- **Manual score task subject is a translated label.** The duplicate check compares the subject in the running user's language; a Hindi-language user running the retry wouldn't see an English task as a duplicate.
- **Formula.recalculateFormulas ignores an in-memory Borrower__r** (found in LAMS-043): cross-object parts of EMI_To_Income__c came back null until Borrower__c pointed at a saved Contact. The LAMS-043 spec's Learn note says otherwise; correct it when the spec is next revised.
- **KycSoapClient was written by hand in WSDL2Apex form** (Generate from WSDL is Setup UI only). Regenerate it once from `mocks/kyc/KycService.wsdl` in Setup and compare. The WSDL address is now `callout:KYC_Service/kyc` instead of the Beeceptor URL.
- **LAMS-042 spec proposed `docs/integrations/kyc/KycService.wsdl` and VERIFIED/REJECTED in capitals.** The existing LAMS-006 WSDL in `mocks/kyc/` and the mock's `Verified`/`Rejected` were used instead; KycService compares case-insensitively.
- **A KYC or score answer whose record save fails** is still logged Success in KycService (CreditBureauService turns it into Failed). Rare (validation on Contact); revisit with LAMS-072.
- **Manual AC-04 demo pending** (delayed bureau rule, `docs/learning/LAMS-042-kyc-service.md` §7).
- **BRD question (LAMS-044):** §11 puts LAMS_Override_Credit_Check inside LAMS_Credit, so *every* Credit Manager has override authority and AC-05's "Credit Manager without the permission" only exists in the test (test-made permission sets). Decide whether the permission should move to its own permission set or to the Credit Head group.
- **Override button filter is "source not Bureau"**, not "score blank": Dynamic Actions can't test a number field for blank. It also lets a manual score be corrected.
- **LAMS_Credit had no Run Flows and no Apex class access**; both added in LAMS-044. Other user-context flows with Apex actions need the same check.
- **LAMS-044 manual checks pending:** button visibility per user, score 250 rejected on the screen, field history row, AC-05 end-to-end demo (`docs/learning/LAMS-044-override-credit-score.md` §6).
- **Found while hand-testing (2026-12-10), fixed:** EmiCalculatorController had no Apex class access for any non-admin user (the EMI calculator failed in the Apply flow and the utility bar), and the seven Lightning record pages were assigned to the Admin profile only, so staff saw the default page without the Resume and Override buttons. Class access added to LAMS_Loan_Officer, LAMS_Credit, LAMS_Operations and LAMS_Borrower_Portal; the pages are now also assigned to LAMS Internal User and LAMS Internal Platform User. Lesson: Apex tests and admin clicks don't catch missing class access or page assignments; Login-As does.
- **Found in the LAMS-035 walk-through (2026-12-10), fixed:** the middle screens of New Loan Application had `allowFinish = false`, which hides the Next/Finish button altogether (it means "show Next or Finish", not "Finish only"), so the flow couldn't move past the product screen. All five set to true. Same lesson as the access fixes: only a real click-through catches it.
- **Found in the LA-000059 walk-through (2026-12-10), fixed:** the bureau and KYC jobs ran as Priya Sharma and their Integration_Log__c rows were silently not saved: in this org a plain `Database.upsert` running as a user without object access saves nothing (partial-success mode hides it in the debug log). IntegrationLogger.flush now uses `AccessLevel.SYSTEM_MODE`, with a test that runs as a Loan Officer. The logs of LA-000059 are lost; the next submission shows them.
