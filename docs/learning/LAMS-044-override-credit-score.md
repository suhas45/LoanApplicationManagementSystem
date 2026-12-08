# LAMS-044 · Learning notes: Override Credit Score flow

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [044-override-credit-score-flow.md](../milestones/M06-origination/044-override-credit-score-flow.md)

## 1. What this work item was about

When the bureau is still down after every retry, only a user with override authority may enter a manual score, and only with a reason. The override is flagged (source = Manual Override) and audited (field history). Eligibility then runs on the manual score (BR-15). This completes **AC-05**.

## 2. What was built

| Piece | Contents |
| --- | --- |
| Flow `Override_Credit_Score` | Screen flow, user context, input `recordId` |
| Quick action `Loan_Application__c.Override_Credit_Score` | Flow action on the four application record pages |
| Dynamic Actions (4 pages) | Visible when `$Permission.LAMS_Override_Credit_Check` = true **and** Credit_Score_Source__c ≠ Bureau |
| LAMS_Credit | + **Run Flows** and Apex class access to **EligibilityService** (both needed to run the flow) |
| 9 labels `LAMS_Override_*` (+ Hindi) | Screens, field labels, messages |
| `OverrideCreditScoreTest` | 3 tests (AC-05) |

**Flow path:**

```
Allowed? ($Permission.LAMS_Override_Credit_Check)
  ├─ no  → Not allowed screen
  └─ yes → Get application → Score already from bureau?
              ├─ yes → "Bureau score exists" screen
              └─ no  → Manual score screen (Score 300–900, Reason required)
                       → Save manual score (source Manual Override, reason, last activity)
                       → Run Eligibility → Result screen (result + notes)
                       faults → Error screen (eligibility fault rolls back the save first)
```

**Setup paths:** Setup → Flows → Override Credit Score. Object Manager → Loan Application → Lightning Record Pages → (a page) → Highlights Panel → Override Credit Score → visibility filters.

## 3. Key ideas

**Two guards, and only one of them is security.** Dynamic Actions only *hide* the button. Someone could still open the flow by URL or from another page. The real check is the first element of the flow: `$Permission.LAMS_Override_Credit_Check`. A second guard is the user context: saving needs edit on Credit_Score__c, which only LAMS_Credit grants.

**`$Permission` = `FeatureManagement.checkPermission`.** Flows read a custom permission through `$Permission.<Name>`. Apex reads the same thing with `FeatureManagement.checkPermission('<Name>')`, which is how the test proves both sides of the decision.

**Running a flow needs permissions too.** A user-context screen flow needs **Run Flows**, and every Apex action in it needs **class access**. LAMS_Credit had neither, so a Credit Manager couldn't have run it. Both were added.

**Dynamic Actions can't test a number for blank.** *"'Record.Credit_Score__c' is a number field. Specify a number for the value."* The filter uses the source instead: *Credit_Score_Source__c not equal Bureau*. It hides the action once the bureau has scored and still allows a manual score to be corrected, the same rule as the flow's own decision.

**Audit by design.** A separate source field with history tracking makes overrides reportable: who switched to Manual Override, and when. Override_Reason__c (required by the LAMS-031 rule) keeps the why.

**Screen flows can't run in Apex.** The test covers what the flow does: the permission check, the update in **user mode** (so FLS and validation apply as for the real user), and Run Eligibility.

**Test users without LAMS_Credit.** LAMS_Credit contains both the object access and the custom permission. To get "Credit Manager without override", the test makes its own permission set with the same Loan_Application__c access. It adds the custom permission to a second one through a `SetupEntityAccess` row.

## 4. AC-05 (`OverrideCreditScoreTest`)

| Test | Proves |
| --- | --- |
| `withoutAuthority_cannotOverrideNorApprove` | No permission (the flow would stop); Approved with no score fails with the LAMS-031 rule |
| `withAuthority_manualScoreThenEligibility` | 705 + reason saved in user mode; source Manual Override; eligibility Pass with run date |
| `manualOverride_needsAReason` | Manual Override with a blank reason can't be saved |

## 5. Results

```powershell
sf apex run test --class-names OverrideCreditScoreTest --result-format human --wait 10 --target-org Lams
```

- OverrideCreditScoreTest passes.
- All local tests **165/165**, org-wide coverage 93%.
- Round trip: quick action and the four pages are identical to the source. The flow differed only by the org default `areMetricsLoggedToDataCloud`; the retrieved version was adopted.

## 6. Manual checks (owner)

1. **Button visibility:** as a Credit Manager, open an application with no score: *Override Credit Score* shows. As a Loan Officer (no permission): it doesn't.
2. **Flow:** enter 250 → "Enter a score from 300 to 900." Enter 705 with a reason → Result screen with the eligibility result.
3. **History:** the application's *History* related list shows Credit Score Source → Manual Override with user and time.
4. **AC-05 end to end:**
   - Turn Bureau Mock Mode off and submit for a borrower with PAN `ABCDE1239F` → Failed log.
   - In Anonymous Apex, run this until Retry_Count__c reaches 3. The manual-score Task then appears:
     `new CreditBureauService().retry([SELECT Id, Related_Record_Id__c, Correlation_Id__c, Retry_Count__c FROM Integration_Log__c WHERE Id = '<log Id>']);`
   - Override as a Credit Manager.
   - Turn mock mode back on.

## 7. Checks (Done when)

- [x] A user without LAMS_Override_Credit_Check: the flow ends at *Not allowed* (`$Permission` false, proven in Apex); the button is hidden by Dynamic Actions *(visual check: owner)*
- [x] With the permission: 705 + reason → Manual Override, reason saved, eligibility result and run date set
- [x] Blank reason can't be saved; score outside 300–900 is blocked by the screen validation *(screen: owner)*
- [ ] Field history shows the source change *(owner: history rows aren't created in Apex tests)*
- [x] AC-05: `OverrideCreditScoreTest` passes
