# LAMS-017 · Learning notes: the LAMS_Settings__c hierarchy custom setting

**Date:** 2026-12-07 · **Milestone:** M03 – Configuration · **Spec:** [017-lams-settings-c-fields.md](../milestones/M03-configuration/017-lams-settings-c-fields.md)

## 1. What this work item was about

Business people change their minds: "turn auto-approve off this week", "offers should last 30 days, not 15". If those values are written into Apex, every change needs a developer and a release. Instead, **one custom setting holds every switch and threshold** (BR-79 – BR-81, NFR-13), and the code reads it:

| Who reads it | How |
| --- | --- |
| Apex | Only through `FeatureToggle` (LAMS-019) |
| Flows, validation rules, formulas | `{!$Setup.LAMS_Settings__c.Offer_Validity_Days__c}` |

## 2. What was built

`LAMS_Settings__c`: **Hierarchy**, Public. 22 fields, none required, each with its BR in the description and help text.

| Kind | Fields (default) |
| --- | --- |
| On/off switches (13) | Auto Approve Enabled (off), Secured Review Enabled (on), Bureau / KYC / Payout Mock Mode (on), SMS Enabled (off), Partner API Enabled (off), Event Publishing Enabled (on), Core Banking Sync Enabled (off), Late Fees Enabled (on), Portal Enabled (on), Agentforce Enabled (off), Data Cloud Enabled (off) |
| Thresholds (9) | Auto Approve Max Amount (5,00,000), Second Approval Threshold (25,00,000), Offer Validity Days (15), Application Expiry Days (30), KYC Reuse Months (12), Refer Score Tolerance (20), Refer Ratio Tolerance (5%), Approval Reminder Days (2), Callback Rate Limit (3) |

Only **Agentforce Enabled** may have user or profile rows (a pilot for some users). Everything else is set at the **org default** only.

## 3. Concepts

**Hierarchy vs List custom settings.**
- A **List** setting is a simple table of named rows.
- A **Hierarchy** setting can hold one row for the **org**, one per **profile** and one per **user**. `getInstance()` picks the most specific: user, else profile, else org.

That's why system switches must be read with `getOrgDefaults()`. Background jobs and platform-event triggers run as the *Automated Process* user, so a user-level row would make them behave differently from the screen (BRD constraint C3).

**Custom setting vs custom metadata.**

| | Custom setting (this) | Custom metadata (LAMS-018) |
| --- | --- | --- |
| Values are | **Data** | **Metadata** |
| Deploy with the code? | No: the values need a script (LAMS-020) | Yes |
| Visible in Apex tests? | No, the test must insert them | Yes |
| Changed by | An admin in Setup → Manage, instantly | A deploy (or Setup, but it's then out of step with source) |
| Good for | Switches the business flips | Endpoints and integration config (BR-82) |

**Allowed field types** are limited: Checkbox, Currency, Date, Date/Time, Email, Number, Percent, Phone, Text, Text Area, URL. No picklists or lookups.

## 4. What testing showed: defaults don't apply until a row exists

Right after the deploy there are **no rows**. Reading the setting in Apex:

```
Rows stored: 0
getOrgDefaults(): Id=null, Bureau_Mock_Mode__c=false, Offer_Validity_Days__c=null, Auto_Approve_Max_Amount__c=null
getInstance():    Id=null, Bureau_Mock_Mode__c=false, Offer_Validity_Days__c=null
```

`Bureau_Mock_Mode__c` has default **true**, but Apex reads **false**. A field default only fills in a row **when the row is created** (Setup → Manage → New pre-fills them; so does `new LAMS_Settings__c()` in Apex). Until LAMS-020 creates the org row, every switch is off and every threshold is blank.

This shapes the next two items:
- **LAMS-019:** threshold getters must throw instead of guessing a number, and a missing row reads as "off". Careful: for the **mock-mode** switches, "off" means *call the real service*. That isn't the safe direction, so it's in the parking lot for LAMS-019.
- **LAMS-020:** the post-deploy script creates the row with all values.

## 5. How it was deployed and verified

```powershell
python <scratchpad>/gen_lams017.py force-app/main/default
sf project deploy start --dry-run --source-dir force-app/main/default/objects/LAMS_Settings__c --target-org Lams
sf project deploy start --source-dir force-app/main/default/objects/LAMS_Settings__c --target-org Lams
sf project retrieve start --metadata CustomObject:LAMS_Settings__c --target-org Lams
sf sobject describe --sobject LAMS_Settings__c --target-org Lams     # customSetting=true, 22 fields, types and defaults
```

The describe listed all 22 fields with the expected types (boolean ×13, currency ×2, double ×6, percent ×1) and defaults. The source file has `<customSettingsType>Hierarchy</customSettingsType>`.

## 6. Checks (Done when)

- [x] Hierarchy setting with exactly the 22 fields; types and defaults match the spec
- [x] Setup → Custom Settings → LAMS Settings → **Manage** offers *New* for the org default and for a profile or user (hierarchy settings always do). Don't save one yet: LAMS-020's script creates the org row
- [x] Object and fields in source; the dry run succeeded
- [x] Definition of Done: no Apex classes, so no coverage applies
