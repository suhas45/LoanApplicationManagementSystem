# M04 – Security

≈ 10h · 9 work items · Starts after: [M03 – Configuration](../M03-configuration/README.md)

**Goal:** Each user sees and edits only what their role allows, and the Credit Head can change settings safely.

**Exit criteria:** AC-14 passes logged in as an Operations Officer.

## Work items

Tick items here; the linked file says what to build.

- [x] [LAMS-022](022-role-hierarchy.md) · Role hierarchy · `S` — done 2026-12-07 (admin user holds Credit_Head)
- [x] [LAMS-023](023-profiles-lams-internal-user-lams-borrower.md) · Profiles: LAMS Internal User, LAMS Borrower, Integration · `M` — done 2026-12-07 (3 profiles from source; Case moved to LAMS_Case_Access)
- [x] [LAMS-024](024-8-permission-sets-3-custom-permissions.md) · 8 permission sets + 3 custom permissions · `L` — done 2026-12-07 (10 sets, 23/23 checks; LAMS-027 FLS matrix included)
- [x] [LAMS-025](025-permission-set-groups-muting-set.md) · Permission set groups + muting set · `S` — done 2026-12-07 (4 groups Updated; Credit Manager products Read only)
- [x] [LAMS-026](026-owds-criteria-sharing-rule.md) · OWDs + criteria sharing rule · `S` — done 2026-12-07 (OWDs Private; both rules checked; user-level checks in LAMS-029)
- [x] [LAMS-027](027-fls-pan-income-score-view-encrypted-data.md) · FLS (PAN, income, score), View Encrypted Data · `S` — done 2026-12-07 (LamsFieldSecurityTest 5/5; AC-14 login check in LAMS-029)
- [x] [LAMS-028](028-field-history-tracking.md) · Field History Tracking · `S` — done 2026-12-07 (9 fields; history rows checked on committed test records)
- [x] [LAMS-029](029-test-users-and-group-assignments.md) · Test users and group assignments · `S` — done 2026-12-07 (5 staff + 2 portal users; 44/44 per-user checks; UI login walk-through pending)
- [x] [LAMS-030](030-lamssettings-lwc-lamssettingscontroller-tests.md) · lamsSettings LWC + LamsSettingsController + tests · `M` — done 2026-12-07 (9/9 tests, 97% coverage; save also needs Customize Application, BRD B24)

## Milestone exit checklist

- [x] All work items above ticked
- [x] Exit criteria demoed: AC-14 passes logged in as an Operations Officer. (Proven for the real Operations users: `LamsFieldSecurityTest` 5/5 and `scripts/apex/check-test-users.apex` 44/44, which shows Suresh and Meera have no access to PAN, income or score and full access to the payout account. Milestone closed by the owner on 2026-12-08; the browser walk-through steps stay in the LAMS-029 note)
- [x] Coverage ≥ 90% for every Apex class added in this milestone (LamsSettingsController 97%)
- [x] Devlog entry written in [DEVLOG.md](../DEVLOG.md)
- [x] BRD updated if the design changed (§11 profiles, permission sets and settings editing; audit; B24 Customize Application for saving settings; B25 settings audit)

## Parking lot

_Bugs and ideas found during this milestone. Add them here; don't fix them in the current branch._

- ~~**Role "Account owner access" levels are all `Edit` today**~~ Done in LAMS-026: Case and Opportunity set to None. The org still reports `contactAccessLevel` Edit, which has no effect under Controlled by Parent, so it stays in the files to match the org. (LAMS-022) The retrieved role files have `caseAccessLevel`, `contactAccessLevel` and `opportunityAccessLevel` = Edit, the only value allowed while those OWDs are Public Read/Write. In LAMS-026, after making the OWDs Private: remove `contactAccessLevel` (Contact becomes Controlled by Parent) and set Case and Opportunity to the spec's defaults (None or Read). Then redeploy the roles and retrieve them again.
- **The 18 sample roles from the Developer Edition** (CEO, CFO, …) are left in place. LAMS doesn't use them.
- **Case is not on the LAMS Internal User profile** (LAMS-023). The 023 table said Case R C E on the profile, but LAMS-024 (v2.3) puts Case in `LAMS_Case_Access`. We followed v2.3 so nothing is granted twice. The profile still holds the Case layout and record type assignment. Done in LAMS-024: LAMS_Case_Access has Create, matching BRD §11.
- **Contact sample fields `Languages__c` and `Level__c`** (from the Developer Edition) are editable on the Platform and Borrower profiles by licence default. They aren't LAMS fields and aren't on any layout, so they're left out of source; otherwise the profiles wouldn't deploy to an org without them.
- **LAMS Borrower hides the LAMS tabs** (licence default). The portal uses its own navigation (M10). Revisit in LAMS-074 if a tab is needed.
- **The LAMS-027 FLS matrix was built in LAMS-024**, because the 024 edit table already covered PAN, income and score. LAMS-027 still owns the mask check, `LamsFieldSecurityTest` and the AC-14 login test.
- ~~**Platform-licence assignability is untested**~~ Done in LAMS-029: the Loan Officer, Credit Manager and Operations groups assigned to Platform users without error, and `check-test-users.apex` shows those users have no Lead, Campaign or Case access. (Was: untested until LAMS-029 creates a Salesforce Platform user.) The check script proves LAMS_Loan_Officer, LAMS_Credit and LAMS_Operations hold no Lead, Campaign, Case or Opportunity access. The real proof is assigning them in LAMS-029.
- **LAMS_Integration has `ApiUserOnly`.** Never assign it to a person: they would lose UI login. It's for the Integration user only (LAMS-068).
- **Group labels end in "Group"** (LAMS-025), for example *LAMS Loan Officer Group*. A group label can't equal a permission set label. Use the API names (`LAMS_Loan_Officer_Group` …) when assigning in LAMS-029.
- **LAMS-026 user-level checks: proven per user in LAMS-029** with `UserRecordAccess` (`scripts/apex/check-test-users.apex`); the UI login walk-through is still to do. Was: "Operations can't see a Draft application but can read it once Approved" and "the Credit Head can edit a product, a Credit Manager can't". The share rows are already proven (`scripts/apex/check-sharing.apex` and the committed status walk-through).
- **Opportunity OWD is Private** (LAMS-026). Not in the spec, but forced: Opportunity can't be more open than Account. LAMS doesn't use Opportunity.
- **Criteria-rule shares appear only after commit** (LAMS-026). Anonymous Apex that inserted an Approved application and rolled back never saw the Operations share. **Confirmed in LAMS-027: the same happens inside an Apex test**, so criteria-rule access can't be asserted in Apex. Check it with `scripts/apex/check-sharing.apex` on committed data and by logging in.
- **AC-14 login check is still open** (LAMS-027). Once LAMS-029 creates the Operations Officer, turn on *Administrators Can Log in as Any User*. Then check that PAN, Monthly Income and Credit Score are absent from the Contact and Application pages, list view columns, report builder and global search. Tick AC-14 then.
- **`System.runAs` enforces record sharing even in a `without sharing` test class** (LAMS-027). Tests that read private records as another user need a share (owner, role or a manual `__Share` row) first.
- **History retention gap vs NFR-07** (LAMS-028). Field history is kept 18 months in the UI and 24 months through the API. NFR-07 asks for 7 years, which needs Field Audit Trail (Shield) or an archive job. Decide the archive policy before go-live (LAMS-092 manual steps / BRD open point).
- **LAMS-028 Operations check waits for LAMS-029:** logged in as Operations, the Loan Application History list must not show Credit_Score__c changes (history follows FLS).
- **CRM Content feature licence** (LAMS-029). New users get *Salesforce CRM Content User* by default and the org has only a few, so the 4th user failed with `LICENSE_LIMIT_EXCEEDED, content feature license limit exceeded`. The script sets `UserPermissionsSFContentUser = false`; LAMS uses Files, not Content libraries.
- **Full Salesforce licences are now 4/4** (LAMS-029). No new full-licence user can be created, not even for a demo. Tests that insert `LAMS Internal User` users (LamsFieldSecurityTest) still passed after this, but later tests that need Lead or Case work should use `TestDataFactory.loanOfficer()` (LAMS-095) rather than insert a full-licence user.
- ~~**Temporary application LA-000048**~~ Deleted at the M04 close (2026-12-08). To repeat the Operations walk-through, create an Approved application owned by Priya again.
- **UI login walk-through (LAMS-029, M04 exit):** turn on *Administrators Can Log in as Any User*, then log in as Priya, Anita, Rahul, Meera and Suresh and run the checks in the LAMS-029 learning note §5. This closes the pending checks of LAMS-026, 027 (AC-14) and 028.
- **Saving settings needs Customize Application** (LAMS-030, BRD B24). With *Restrict access to custom settings* on, Apex can't write LAMS_Settings__c for a user without Customize Application, even in system mode. Tested and ruled out: Custom Setting Definition access (`customSettingAccesses`), View All Custom Settings, `without sharing`, and FLS on the setting fields (custom setting fields have no FLS; the rows are dropped silently on deploy). The demo Credit Head is the admin, so it works. Go-live decision: give the Credit Head Customize Application, or save through a platform event handled by the Automated Process user.
- **Settings changes aren't in Setup Audit Trail** (LAMS-030, BRD B25). Only the row's Last Modified By and date remain. If BR-74 needs a per-change audit, log each save to a record from LamsSettingsController.
- **lamsSettings UI check (LAMS-030):** as the admin, open the LAMS app → *LAMS Settings* tab: 13 toggles and 9 thresholds with help text; flip a toggle, Save, see the toast. Logged in as Anita or Suresh, the tab isn't there.
- **Jest for lamsSettings not written** (LAMS-030, optional in the spec): `node_modules` isn't installed. Add it if the project takes on `npm install`.
