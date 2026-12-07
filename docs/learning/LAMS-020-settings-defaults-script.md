# LAMS-020 · Learning notes: the post-deploy settings script

**Date:** 2026-12-07 · **Milestone:** M03 – Configuration · **Spec:** [020-post-deploy-script-that-sets-settings-defaults.md](../milestones/M03-configuration/020-post-deploy-script-that-sets-settings-defaults.md)

## 1. What this work item was about

`sf project deploy start` moves the **definition** of `LAMS_Settings__c` (its 22 fields) but not its **rows**. A custom setting value is data, like an Account. So a fresh org built from this repo has the setting but no org-default row, and every toggle reads blank (LAMS-017).

This item adds one anonymous Apex script that creates the org-default row with the BRD §12 values. You run it once after every fresh deploy.

| Moves with a deploy (metadata) | Needs a script or data plan (data) |
| --- | --- |
| Custom setting definition and fields | Custom setting rows (**this script**) |
| Custom metadata *records* (LAMS-018) | Seed products and borrowers (LAMS-016) |
| Apex, layouts, flows | Users, settings for each user and profile |

Custom metadata records **are** metadata, which is why the 5 Integration_Setting records deployed in LAMS-018 and needed no script.

## 2. What was built

`scripts/apex/set-lams-settings-defaults.apex`:

| Behaviour | How |
| --- | --- |
| Finds the org-default row | `LAMS_Settings__c.getOrgDefaults()`. No row means an object with `Id == null` |
| First run | New row with `SetupOwnerId = UserInfo.getOrganizationId()` and all 22 values |
| Re-run | Fills only fields that are **blank**. Checkboxes are never blank, so in practice only cleared thresholds get refilled |
| `RESET = true` | Overwrites every field with the §12 default |
| Insert or update in one statement | `upsert s`: no Id means insert, an Id means update |
| Output | `created`, `updated` or `reset`, the list of fields it changed, then every value |
| User and profile rows | Never touched. `getOrgDefaults()` only returns the org row |

The defaults map is in the same order as the BRD §12 table, so a reviewer can compare them line by line.

### Why "fill gaps only" by default

The Credit Head changes toggles in Setup (and later in the lamsSettings LWC). If the script overwrote everything on every deploy, a release would silently turn auto-approve back off, or turn late fees back on. That breaks O5 ("business users control rules without a release"). A script that's safe to run twice (**idempotent**) only fills what's missing, and `RESET` is an explicit opt-in.

## 3. How to run it

```powershell
sf project deploy start --target-org Lams          # metadata first
sf apex run --file scripts/apex/set-lams-settings-defaults.apex --target-org Lams
```

The same command is now in the LAMS-092 setup steps (step 5).

To see it in the org: **Setup → Custom Settings → LAMS Settings → Manage**. The *Default Organization Level Value* section now shows the row, where before there was only a **New** button.

## 4. How it was verified

**1. First run** created one row:

```
created org-default row a08ak00001TuMJBAA3
  Auto_Approve_Enabled__c        = false
  Auto_Approve_Max_Amount__c     = 500000
  …
  Callback_Rate_Limit__c         = 3
```

`SELECT SetupOwnerId … FROM LAMS_Settings__c` returned 1 row, with SetupOwnerId `00Dak00001Pki8nEAB` (starts with `00D`, the Organization).

**2. Re-run test.** I set `Late_Fees_Enabled__c = false` and cleared `Offer_Validity_Days__c`, then ran the script again:

```
updated org-default row …; fields changed: Offer_Validity_Days__c
  Late_Fees_Enabled__c = false      ← the "Credit Head's" change survived
  Offer_Validity_Days__c = 15       ← the gap was filled
```

**3. RESET test.** With `RESET = true` (on a scratchpad copy, not the committed file):

```
reset org-default row …; fields changed: Late_Fees_Enabled__c
  Late_Fees_Enabled__c = true
```

There was still exactly one row afterwards: `upsert` updated it rather than adding a second.

**4. Toggle read from Apex** (M03 exit criterion):

```
FeatureToggle.isAutoApproveEnabled() = false, offerValidityDays() = 15
```

Before this script, `offerValidityDays()` threw `SettingsMissingException` (LAMS-019 smoke test). Now it returns the real value.

**5. Toggle read from a Flow** (M03 exit criterion). I deployed a throwaway autolaunched flow with a formula:

```
"auto-approve " & IF({!$Setup.LAMS_Settings__c.Auto_Approve_Enabled__c}, "on", "off")
  & ", offer validity " & TEXT({!$Setup.LAMS_Settings__c.Offer_Validity_Days__c}) & " days"
```

I ran it through the REST "invocable actions" endpoint (`POST /actions/custom/flow/LAMS_Toggle_Probe`):

```
"result": "auto-approve off, offer validity 15 days"
```

Then I deleted it. It isn't in source. In Flow, `$Setup` reads the **hierarchy** (user → profile → org), and Apex `FeatureToggle` reads the **org** row on purpose (LAMS-019). They agree here because there are no user or profile rows.

You can repeat the check yourself in the org: **Setup → Flows → New Flow → Autolaunched**. Add a Text formula `IF({!$Setup.LAMS_Settings__c.Auto_Approve_Enabled__c}, "on", "off")` and an Assignment that uses it, then click **Debug**. Expect "off". Don't save the flow.

## 5. Things that tripped me up

| Problem | Cause | Fix |
| --- | --- | --- |
| JSON body arrived as `{inputs:[{}]}` and the server returned `JSON_PARSER_ERROR` | Windows PowerShell 5.1 strips `"` from arguments passed to native programs | Escape them: `--body '{\"inputs\":[{}]}'` |
| `sf project delete source` for the flow failed with "insufficient access rights on cross-reference id" | You can't delete an active flow version, and the delete still failed after deploying `<status>Obsolete</status>` | Set `activeVersionNumber` to 0 on the FlowDefinition (Tooling API), then `sf data delete record --use-tooling-api --sobject Flow --record-id 301…` |

The flow delete steps are in the M03 parking lot for whenever we need to remove a flow again.

## 6. Checks (Done when)

- [x] The script succeeds on Lams and creates exactly one org-default row with the §12 values
- [x] After flipping Late_Fees to false, a re-run leaves it false; `RESET = true` sets it back to true
- [x] A Flow reads `$Setup.LAMS_Settings__c.Auto_Approve_Enabled__c` ("off"), and anonymous Apex prints `FeatureToggle.isAutoApproveEnabled()` (false)
- [x] The script is committed under `scripts/apex/`
- [x] Definition of Done: no Apex class was added (anonymous script only), so there is no coverage to meet
