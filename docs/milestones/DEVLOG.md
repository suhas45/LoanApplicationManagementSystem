# LAMS Devlog

One short entry per milestone (newest first): date, what works, what was learned, one screenshot from `docs/BRD/images/`.

<!-- Template
## M0X – Name · YYYY-MM-DD

**Works:** …
**Learned:** …
**Changed in the design:** … (or "nothing")

![screenshot](../BRD/images/…png)
-->

## M05 – Validation rules · 2026-12-08

**Works:**
- 16 active validation rules: 11 on Loan Application and 5 on Application Document, EMI Instalment and Payment.
- They cover product limits, terms locked after submission, approved amount not above the request, documents before Under Review, score and result before approval, and override, decision, rejection and withdrawal reasons. On the child records: a reason for document rejections and late-fee waivers, only holders of LAMS_Waive_Late_Fee may waive, and payments are positive and can't be edited after save.
- Every message is an exact copy of a LAMS-021 label and has a Hindi translation.
- `TestDataFactory` started, with a failing and a passing test for every rule plus a 200-record bulk test (37/37; all local tests 72/72).

**Learned:**
- Rules fire on a change (`ISNEW`, `ISCHANGED`, `PRIORVALUE`), not on a state, so roll-up recalculations don't trip them.
- `$Permission` puts a custom permission check inside a rule.
- A rule can't use `$Label`, so tests assert the label text to catch drift.
- Approval process field updates skip validation rules (LAMS-048 must plan for it).
- Validation rules run inside the save, so a rolled-back script does see them, unlike criteria sharing.
- Bulk tests catch per-record queries.
- Update only the fields you change: re-saving a whole record that carries a non-reparentable master-detail field was refused in the tests.

**Changed in the design:** Nothing. Row 9 of §13.1 became two rules, as the spec planned.

_No screenshot: try a ₹40,000 Personal Loan application to see a rule's message under Amount._

## M04 – Security · 2026-12-08

**Works:**
- Four roles (Credit Head → Credit Manager → Loan Officer; Credit Head → Operations Officer).
- Three profiles, one per licence (LAMS Internal User, LAMS Internal Platform User, LAMS Borrower). They are kept thin; permission sets carry the access.
- Ten permission sets and three custom permissions. Four permission set groups, with a muting set that takes product edit away from the Credit Manager.
- Records are Private (applications, loans, accounts, leads, cases). A criteria rule shares Approved and Offer Accepted applications read-only with Operations, and an owner rule lets the Credit Head edit products.
- Operations can't see PAN, income, credit score or the formula fields that reveal them. The payout account is encrypted, and only Operations see it in full.
- Field history is on for 6 application fields and 3 loan fields.
- Five staff users and two portal borrowers exist with their real licences, roles and groups, created by a script that is safe to re-run. 44/44 access checks pass for those real users.
- The Credit Head edits feature switches and limits on the *LAMS Settings* tab (LamsSettingsController 97%, 26/26 LAMS tests).

**Learned:**
- Testing as the admin proves nothing about security.
- `System.runAs` applies record sharing even in a `without sharing` class.
- Criteria-rule shares are written only after commit, so neither Apex tests nor rolled-back scripts see them.
- Changes to org-wide defaults are applied in the background: wait for them to finish before deploying roles and rules.
- A group's permissions must be calculated in tests (`Test.calculatePermissionSetGroup`).
- Describe answers for the running user, even in system-mode Apex.
- Feature licences (CRM Content) can run out before user licences do.
- With *Restrict access to custom settings* on, writing a custom setting from Apex needs Customize Application, even in system mode.

**Changed in the design:**
- Case and Lead moved into licence-bound sets (LAMS_Case_Access, LAMS_Sales_Access), assigned directly and never through a group.
- Opportunity is Private (forced: it can't be more open than Account).
- Group labels end in "Group".
- Saving settings needs Customize Application (BRD B24).
- Settings changes don't reach the Setup Audit Trail (B25).
- History retention falls short of NFR-07's 7 years (B23).

_No screenshot yet: the LAMS Settings tab (LAMS app) is the one to capture._

## M03 – Configuration · 2026-12-07

**Works:** `LAMS_Settings__c` (hierarchy, 13 switches and 9 thresholds) has its org-default row, created by `scripts/apex/set-lams-settings-defaults.apex`. The script is safe to re-run and only fills blanks unless `RESET = true`. `FeatureToggle` is the only Apex reader (10 tests, 99% coverage). A toggle reads the same from Apex and from a Flow (`$Setup`). `Integration_Setting__mdt` holds the five endpoints with timeouts, retries and mock bodies. 26 custom labels have Hindi translations kept in source.
**Learned:** Custom setting rows are data and don't deploy; custom metadata records do. With no row, `getOrgDefaults()` returns an empty object (checkboxes false, numbers null), and field defaults apply only when a row is inserted. `getInstance()` on custom metadata cuts long text at 255 characters, so read it with SOQL. Translations retrieve only for labels named in the same request. Windows PowerShell 5.1 writes a BOM that breaks `sf apex run`, and strips `"` from native-command arguments.
**Changed in the design:** A missing settings row now means mock mode **on** for bureau, KYC and payout (BRD §12). Label naming is `LAMS_<Area>_<Meaning>`. The KYC mock path is `/kyc`, and mock bodies match the Beeceptor shapes (LAMS-018).

_No screenshot: M03 is configuration only. See Setup → Custom Settings → LAMS Settings → Manage._

## M01 – Org and repo · 2026-11-30

**Works:** The `Lams` Developer Edition org is connected to the CLI (alias `Lams`, API 68.0). Org settings are deployed from source: Digital Experiences, end-user languages and the `LAMS IST` business hours. Company Information is IST / en_IN / INR and Hindi is active. Five public Beeceptor mocks (bureau, KYC SOAP, payout, SMS, core banking) return success and on-demand failures; 13/13 rules pass `scripts/mocks/test-mocks.ps1`. A dry-run deploy of `force-app` passes.
**Learned:** Settings metadata puts Setup checkboxes in git, but some switches are one-way (Digital Experiences) and some are click-only (Company Information, Translation Language Settings). Beeceptor puts new rules at the top, so mutually exclusive body regexes beat relying on rule order. Windows PowerShell 5.1 hides 4xx/5xx bodies in `ErrorDetails`.
**Changed in the design:** CI, branches and pull requests dropped (BRD D11). No slow-bureau mock; AC-04 is shown another way (BRD D12). Data Cloud is licensed but not provisioned yet (run its setup well before M12).

_No screenshot: nothing user-visible was built in M01._
