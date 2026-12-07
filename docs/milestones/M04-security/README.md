# M04 – Security

≈ 10h · 9 work items · Starts after: [M03 – Configuration](../M03-configuration/README.md)

**Goal:** Each user sees and edits only what their role allows, and the Credit Head can change settings safely.

**Exit criteria:** AC-14 passes logged in as an Operations Officer.

## Work items

Tick items here; the linked file says what to build.

- [x] [LAMS-022](022-role-hierarchy.md) · Role hierarchy · `S` — done 2026-12-07 (admin user holds Credit_Head)
- [x] [LAMS-023](023-profiles-lams-internal-user-lams-borrower.md) · Profiles: LAMS Internal User, LAMS Borrower, Integration · `M` — done 2026-12-07 (3 profiles from source; Case moved to LAMS_Case_Access)
- [ ] [LAMS-024](024-8-permission-sets-3-custom-permissions.md) · 8 permission sets + 3 custom permissions · `L`
- [ ] [LAMS-025](025-permission-set-groups-muting-set.md) · Permission set groups + muting set · `S`
- [ ] [LAMS-026](026-owds-criteria-sharing-rule.md) · OWDs + criteria sharing rule · `S`
- [ ] [LAMS-027](027-fls-pan-income-score-view-encrypted-data.md) · FLS (PAN, income, score), View Encrypted Data · `S`
- [ ] [LAMS-028](028-field-history-tracking.md) · Field History Tracking · `S`
- [ ] [LAMS-029](029-test-users-and-group-assignments.md) · Test users and group assignments · `S`
- [ ] [LAMS-030](030-lamssettings-lwc-lamssettingscontroller-tests.md) · lamsSettings LWC + LamsSettingsController + tests · `M`

## Milestone exit checklist

- [ ] All work items above ticked
- [ ] Exit criteria demoed: AC-14 passes logged in as an Operations Officer.
- [ ] Coverage ≥ 90% for every Apex class added in this milestone
- [ ] Devlog entry written in [DEVLOG.md](../DEVLOG.md)
- [ ] BRD updated if the design changed

## Parking lot

_Bugs and ideas found during this milestone. Add them here; don't fix them in the current branch._

- **Role "Account owner access" levels are all `Edit` today** (LAMS-022). The retrieved role files have `caseAccessLevel`, `contactAccessLevel` and `opportunityAccessLevel` = Edit, the only value allowed while those OWDs are Public Read/Write. In LAMS-026, after making the OWDs Private: remove `contactAccessLevel` (Contact becomes Controlled by Parent) and set Case and Opportunity to the spec's defaults (None or Read). Then redeploy the roles and retrieve them again.
- **The 18 sample roles from the Developer Edition** (CEO, CFO, …) are left in place. LAMS doesn't use them.
- **Case is not on the LAMS Internal User profile** (LAMS-023). The 023 table said Case R C E on the profile, but LAMS-024 (v2.3) puts Case in `LAMS_Case_Access`. We followed v2.3 so nothing is granted twice. The profile still holds the Case layout and record type assignment. LAMS-024: give LAMS_Case_Access **Create** too if Operations should log service requests themselves (024 says R E).
- **Contact sample fields `Languages__c` and `Level__c`** (from the Developer Edition) are editable on the Platform and Borrower profiles by licence default. They aren't LAMS fields and aren't on any layout, so they're left out of source; otherwise the profiles wouldn't deploy to an org without them.
- **LAMS Borrower hides the LAMS tabs** (licence default). The portal uses its own navigation (M10). Revisit in LAMS-074 if a tab is needed.
