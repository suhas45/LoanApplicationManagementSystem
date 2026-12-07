# LAMS-019 · Learning notes: the FeatureToggle class and its tests

**Date:** 2026-12-07 · **Milestone:** M03 – Configuration · **Spec:** [019-featuretoggle-class-tests.md](../milestones/M03-configuration/019-featuretoggle-class-tests.md)

## 1. What this work item was about

The first Apex class in LAMS. `FeatureToggle` is the **only** Apex code allowed to read `LAMS_Settings__c` (BR-79). Every other class asks it:

```apex
if (FeatureToggle.isAutoApproveEnabled() && app.Amount__c <= FeatureToggle.autoApproveMaxAmount()) { … }
```

Having one reader means the rules for reading settings live in one place: which row to read, what "missing" means, and caching.

## 2. What was built

| Piece | What |
| --- | --- |
| `FeatureToggle.cls` | 12 system switches, `isMockMode(name)`, two `isAgentforceEnabled` getters, 9 threshold getters, `reset()`, `SettingsMissingException` |
| `FeatureToggleTest.cls` | 10 tests, all passing, **99% coverage** |
| Custom label `LAMS_Error_Settings_Missing` | "LAMS settings are not set up. Ask an administrator to run the settings script." (Hindi comes in LAMS-021) |

## 3. The rules the class enforces

| Rule | Why |
| --- | --- |
| System switches and thresholds read the **org default** (`getOrgDefaults()`) | Async jobs and platform-event triggers run as the *Automated Process* user. With `getInstance()`, a user-level row would make the screen and the background job disagree (the v1 bug, BRD appendix #16) |
| Only `Agentforce_Enabled__c` reads the hierarchy (`getInstance()`, `getInstance(userId)`) | It's a per-user pilot (BR-75) |
| Missing row → **feature switches off** | Off is the manual fallback: auto-approve off → normal approval (BR-80) |
| Missing row → **mock-mode switches on** *(our change)* | For mock switches, "off" means *call the real bureau / KYC / payout*. A half-configured org must never do that. A saved row with mock = false still means live |
| Blank threshold → **throw** `SettingsMissingException` | Never guess a number in code (NFR-09). The message is a custom label, not hardcoded text |
| Cache the row in a `static` variable, `reset()` to clear | One read per transaction. Statics die with the transaction, so the next one sees changes (NFR-13) |
| `public inherited sharing` | A utility class runs with the sharing of whoever calls it |

The mock-mode change was flagged in the LAMS-017 parking lot. It's now in BRD §12 ("Missing settings row") and the spec.

## 4. Testing custom settings

**Tests can't see the org's settings rows.** Each test inserts what it needs. That's why "on", "off" and "missing" are all easy to test:

```apex
insert new LAMS_Settings__c(SetupOwnerId = UserInfo.getOrganizationId(), Auto_Approve_Enabled__c = true);   // org default
insert new LAMS_Settings__c(SetupOwnerId = someUser.Id, Agentforce_Enabled__c = true);                      // user-level row
FeatureToggle.reset();   // the class may have cached an earlier read
```

| Test | Proves |
| --- | --- |
| `systemTogglesOn` / `systemTogglesOff` | All 12 switches follow the org row |
| `noOrgDefaultMeansOffButMockOn` | No row: features off, mocks on, Agentforce off, thresholds throw with the label text |
| `everyThresholdThrowsWhenBlank` | All 9 threshold getters throw on a blank value |
| `savedRowWithMockOffMeansLive` | An explicit "mock off" on a saved row is respected |
| `thresholdsReturnValues` | Each getter returns the stored value, with Integers where the spec says Integer |
| `userOverrideIgnoredForSystemToggles` | A user row with auto-approve on is **ignored**, even when running as that user (`System.runAs`) |
| `agentforceUserOverride` | A user row turns Agentforce on for user A only |
| `isMockModeMapsNames` | Credit_Bureau / KYC / Payout map to their switches; SMS, Core_Banking and null → false |
| `resetRereads` | The cached value stays until `reset()` |

**Mixed DML:** a `User` is a setup object, and a settings row is not. Inserting both in one test throws `MIXED_DML_OPERATION`, so the test inserts users inside `System.runAs(new User(Id = UserInfo.getUserId())) { … }`.

## 5. The failure on the way, and what it taught

The first run had **9/10 passing**. `everyThresholdThrowsWhenBlank` inserted a row "with switches but no thresholds" and expected 9 exceptions, but got **0**. On insert, the **field defaults filled every threshold** (500000, 15, 30, …). It's the same rule as LAMS-017, seen from the other side:

| Situation | Thresholds read |
| --- | --- |
| No row at all | `null`: defaults never applied |
| Row inserted (Apex or Setup → New) | The field **defaults** |
| Row updated with a value cleared | `null` |

The test now inserts and then clears the values with an update, the way an admin would empty a field.

## 6. How it was deployed and verified

```powershell
sf project deploy start --source-dir force-app/main/default/labels force-app/main/default/classes --target-org Lams
sf apex run test --class-names FeatureToggleTest --code-coverage --result-format human --wait 10 --target-org Lams
```

```
Tests Ran 10 · Pass Rate 100% · FeatureToggle 99%
```

The one uncovered line is a `getOrgDefaults() == null` guard: the platform returns an empty object, never null (seen in LAMS-017).

Smoke test in the real org (no settings row yet, because LAMS-020 creates it):

```
isAutoApproveEnabled = false
isBureauMockMode     = true  (no row yet, so mock)
isMockMode(SMS)      = false
offerValidityDays    -> LAMS settings are not set up. Ask an administrator to run the settings script.
```

## 7. Checks (Done when)

- [x] Every getter in the spec's table exists; no other class reads `LAMS_Settings__c` (FeatureToggle is the only class)
- [x] Tests cover on, off, missing row, user override ignored and the Agentforce override; all 10 pass
- [x] Coverage 99% (≥ 90%)
- [x] Anonymous Apex prints toggle values from the org
- [x] BRD §12 updated for the mock-mode rule
- [x] Definition of Done: there are no record loops to bulk-test in a settings reader; the on/off cases are covered
