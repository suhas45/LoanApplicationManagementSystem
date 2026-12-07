# LAMS-030 · Learning notes: the LAMS Settings page and LamsSettingsController

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [030-lamssettings-lwc-lamssettingscontroller-tests.md](../milestones/M04-security/030-lamssettings-lwc-lamssettingscontroller-tests.md)

## 1. What this work item was about

LAMS behaviour is driven by one hierarchy custom setting, `LAMS_Settings__c`: 13 switches (Auto Approve, SMS, Portal …) and 9 thresholds (offer validity days, auto-approve limit …). Until now only an admin could change them, in Setup. BR-74 says the **Credit Head** changes them, and only the Credit Head. This item builds a page for that, guarded by the custom permission `LAMS_Manage_Settings`.

The spec carried a warning: *"confirm that a non-admin Credit Head can save through this class"*. That check found the most important result of this item (§4).

## 2. What was built

| Piece | File | What it does |
| --- | --- | --- |
| Apex controller | `classes/LamsSettingsController.cls` | `getSettings()` returns every setting with label, help text, type and value from describe; switches first, then thresholds, each sorted by label. `saveSettings(changes)` checks every key and value, then writes **only the changed fields** to the org-default row, creating it if it's missing. Both check `LAMS_Manage_Settings` first |
| Apex tests | `classes/LamsSettingsControllerTest.cls` | 9 tests as real non-admin users; 97% coverage |
| LWC | `lwc/lamsSettings/` | Two sections: *Features* (toggles) and *Thresholds* (number inputs; currency format for amounts, step 0.01 for percent). Save stays disabled until something changes. Only changed values are sent. Success and error toasts |
| App page + tab | `flexipages/LAMS_Settings`, `tabs/LAMS_Settings` | A Lightning App Page with the component, and a tab for it, added to the LAMS app |
| Access | `permissionsets/LAMS_Policy_Admin` | Class access to `LamsSettingsController` and the LAMS Settings tab **Visible** |

**No hardcoded text:** every word on the page comes from the LAMS-021 custom labels (`LAMS_Settings_Title`, `_Features`, `_Thresholds`, `_Save`, `_Saved`, `_No_Permission`, `_Invalid_Value`) or from field describe (labels and help text).

**What the save rejects** (all-or-nothing: one bad value saves nothing):

| Input | Why |
| --- | --- |
| A key that isn't a custom switch or number field (`Name`, `SetupOwnerId`, `Foo__c`) | Only settings can be changed |
| A non-Boolean for a switch | `'yes'` isn't a switch value |
| A negative number, blank or text for a threshold | Thresholds never fall back to a default (NFR-09), so blank isn't allowed |
| A fraction for a whole-number field (`10.5` days) | Number(3, 0) |
| A number too large for the field (`1000` days) | Number(3, 0) holds at most 999 |

## 3. Key ideas

**Why Apex and not Lightning Data Service.** The UI API (`getObjectInfo`, `lightning-record-form`) doesn't support custom settings, so the page can't load labels or save through LDS. The controller does both through `Schema` describe and DML.

**Custom permissions** are named switches you check in code (`FeatureManagement.checkPermission('LAMS_Manage_Settings')`), formulas (`$Permission`) and flows. They express a *business* right ("may change LAMS settings") without handing out a *system* right.

**`AuraHandledException` needs `setMessage()`.** Without it, `getMessage()` in a test returns "Script-thrown exception", and the test can't assert which label was shown.

**Write only what changed.** The save builds `new LAMS_Settings__c(Id = …)` with just the changed fields, rather than upserting the whole `getOrgDefaults()` row. It writes the least, and two people changing different settings don't overwrite each other's values.

## 4. The big finding: saving a custom setting needs Customize Application

The BRD assumed that because Apex runs in system mode, the custom permission alone would let a business user save. **It doesn't, in this org.** Step by step, with a non-admin test user holding LAMS_Policy_Admin:

| Attempt | Result |
| --- | --- |
| Filter fields with `isUpdateable()` | **0 fields.** Describe answers for the running user, even in system-mode Apex. Fixed by filtering on "custom and not a formula" instead |
| Save | `SecurityException: Access to entity 'LAMS_Settings__c' denied` |
| + Custom Setting Definition access in the permission set (`customSettingAccesses`) | `Operation failed due to fields being inaccessible` |
| + FLS rows for the 22 fields | **Silently dropped on deploy.** Custom setting fields have no FLS (0 `FieldPermissions` rows in the org) |
| `without sharing` instead of `with sharing` | No change. Sharing is about records, not this |
| Probe: View All Custom Settings | `DML operation UPDATE not allowed on LAMS_Settings__c` |
| Probe: **Customize Application** (+ its dependencies Manage Custom Permissions, Manage Translation, View Setup, View Roles) | **Write OK** |

The cause is the org's Schema setting **Restrict access to custom settings** (`enableAdvancedCSSecurity`, on by default). Under it, writing a custom setting from Apex needs Customize Application whatever the code's mode.

**Decision (yours):** keep the design. The custom permission gates the page. The save also checks that the user can write the setting (`Schema.SObjectType.LAMS_Settings__c.isUpdateable()`) and shows the *no permission* message instead of a raw error. In the Lams org the Credit Head is the admin, who has Customize Application. For production it's a go-live decision, recorded as BRD **B24**: either give the Credit Head Customize Application, or save through a platform event handled by the Automated Process user.

Cleanups that came out of it:
- The 22 FLS rows and the `customSettingAccesses` block were removed from LAMS_Policy_Admin. Neither helps, and the FLS rows don't even deploy.
- The throwaway probe class was deleted from the org.

**Audit:** after a save, **Setup → View Setup Audit Trail shows nothing** about it. Custom settings have no field history either, so the only trace is the row's Last Modified By and date. BRD §11 Audit was corrected and **B25** added. If BR-74 needs a per-change audit, the controller can log each save to a record.

## 5. Tests

| Test | Proves |
| --- | --- |
| `creditHeadReadsSettings` | 22 fields, 13 switches before 9 thresholds, sorted, all with help text, stored values and types (CURRENCY, PERCENT, DOUBLE) |
| `creditHeadTogglesOnAndOff` | Auto Approve on: the row and `FeatureToggle.isAutoApproveEnabled()` say true in the same transaction (`FeatureToggle.reset()`); then off |
| `creditHeadUpdatesThreshold` | Offer validity 15 → 10; an amount sent as text is accepted |
| `createsOrgDefaultWhenMissing` | With no row, a save creates the org default (`SetupOwnerId` = org Id) |
| `userWithoutPermissionIsBlocked` | Credit Manager: both methods throw with the `LAMS_Settings_No_Permission` text; row unchanged |
| `customPermissionAloneCanReadButNotSave` | LAMS_Policy_Admin without Customize Application reads all 22 but the save is refused with the no-permission text (the §4 limit, pinned in a test) |
| `unknownFieldRejected` | `Name`, `Foo__c`, `SetupOwnerId` |
| `negativeNumberRejected` | −1 for the auto-approve limit; row unchanged |
| `otherBadValuesRejected` | `'yes'` for a switch, text, blank, 10.5 days, 1000 days; a good value next to a bad one isn't saved |

The Credit Head test user gets LAMS_Policy_Admin plus a **test-only** permission set with Customize Application, created inside the test. Nothing broad is deployed.

**Result:** 9/9; `LamsSettingsController` 97% (only the `DmlException` fallback is uncovered). All LAMS classes together: **26/26**.

## 6. How it was deployed and verified

```powershell
sf project deploy start --metadata ApexClass:LamsSettingsController ApexClass:LamsSettingsControllerTest LightningComponentBundle:lamsSettings FlexiPage:LAMS_Settings CustomTab:LAMS_Settings CustomApplication:LAMS PermissionSet:LAMS_Policy_Admin --target-org Lams
sf apex run test --class-names LamsSettingsControllerTest --code-coverage --result-format human --wait 10 --target-org Lams
```

- **Round trip:** the page, tab, app, permission set and class retrieved from the org are identical to source.
- **Who sees the tab** (`PermissionSetTabSetting`): only LAMS_Policy_Admin and, through it, the LAMS Credit Head Group. No profile shows it, so the Credit Manager and Operations don't see it.
- **Demo (step 7)**, calling the controller as the admin: custom permission true, 22 fields, Auto Approve false → **true** in `LAMS_Settings__c`, then back to false.
- **App Page detail:** an App Page region must not have `<mode>Replace</mode>`. That's only for record pages that inherit a parent template.

### Check it in the org

1. **App Launcher → LAMS → LAMS Settings tab:** 13 toggles under *Features* and 9 thresholds under *Thresholds*, each with an ⓘ help bubble.
2. Flip *Auto Approve Enabled* → **Save** → toast *Settings saved.* Flip it back and save again.
3. Type `-1` in a threshold and Save: the error toast reads *One or more values aren't valid…*
4. **Setup → Custom Settings → LAMS Settings → Manage:** the org default shows your change.
5. Logged in as Anita or Suresh (LAMS-029), there's no LAMS Settings tab.

## 7. Checks (Done when)

- [ ] As the Credit Head, the tab shows 13 toggles and 9 thresholds with labels and help text, and a save shows up in `LAMS_Settings__c`. *Data path proven by tests and the demo save; the UI check is for you (§6)*
- [x] The Credit Manager and Operations don't get the tab (tab settings checked), and the controller returns the `LAMS_Settings_No_Permission` message without the permission (tests)
- [x] Tests cover toggle on and off, threshold change, missing row, no permission, unknown field and negative value; coverage 97%
- [x] No hardcoded user-facing text in the LWC or the class
- [x] Definition of Done: tests green, BRD updated (§11, appendix #17, B24, B25)
