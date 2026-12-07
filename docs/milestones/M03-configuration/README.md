# M03 – Configuration

≈ 6h · 5 work items · Starts after: [M02 – Data model](../M02-data-model/README.md)

**Goal:** Feature toggles, thresholds, integration endpoints and user-facing text are configuration, not code.

**Exit criteria:** script runs; a toggle is readable from Apex and from a Flow.

## Work items

Tick items here; the linked file says what to build.

- [x] [LAMS-017](017-lams-settings-c-fields.md) · LAMS_Settings__c fields · `S` — done 2026-12-07
- [x] [LAMS-018](018-integration-setting-mdt-5-records.md) · Integration_Setting__mdt + 5 records · `S` — done 2026-12-07
- [x] [LAMS-019](019-featuretoggle-class-tests.md) · FeatureToggle class + tests · `S` — done 2026-12-07 (coverage 99%)
- [x] [LAMS-020](020-post-deploy-script-that-sets-settings-defaults.md) · Post-deploy script that sets settings defaults · `S` — done 2026-12-07 (toggle read from Apex and a Flow)
- [x] [LAMS-021](021-custom-labels-first-set-hindi-translations.md) · Custom labels (first set) + Hindi translations · `M` — done 2026-12-07 (26 labels, Hindi 26/26)

## Milestone exit checklist

- [x] All work items above ticked
- [x] Exit criteria demoed: script runs; a toggle is readable from Apex and from a Flow. (LAMS-020: Apex `isAutoApproveEnabled() = false`; Flow probe returned "auto-approve off, offer validity 15 days")
- [x] Coverage ≥ 90% for every Apex class added in this milestone (FeatureToggle 99%)
- [x] Devlog entry written in [DEVLOG.md](../DEVLOG.md)
- [x] BRD updated if the design changed (§12: missing row means mock on; label naming)

**Closed 2026-12-07.**

## Parking lot

_Bugs and ideas found during this milestone. Add them here; don't fix them in the current branch._

- **Until LAMS-020 runs, Apex sees an empty settings row** (Lams now has its row, created by LAMS-020) (LAMS-017, checked). `getOrgDefaults()` returns Id null, every checkbox **false** (even fields whose default is true) and every number **null**. Field defaults only fill a row when one is created.
- ~~**"Missing row = off" is unsafe for the three `*_Mock_Mode__c` switches**~~ Fixed in LAMS-019: missing row = mock on (BRD §12 updated). (LAMS-017 → LAMS-019). For them, off means "call the real service". LAMS-019 should treat a missing row as mock mode **on** for these three (or refuse the callout), not just `value == true`.
- **M02 is still open**: LAMS-015 waits for the hand checks and screenshots; the user deferred the M02 test pass until later milestones are in.
- **Integration_Setting__mdt numbers are Decimals** (LAMS-018): `Timeout_Ms__c` reads as `10000.0`. Callout code (LAMS-039/040) must use `.intValue()` for `HttpRequest.setTimeout()` and retry counters.
- **Mock_Response__c must be read with SOQL** (LAMS-018, checked): the KYC body is 292 characters; `getInstance()` returned 255.
- ~~**`LAMS_Error_Settings_Missing` label created in LAMS-019**~~ Done in LAMS-021: Hindi added, category changed from `LAMS,Error` to `LAMS Error`.
- **Inserting a settings row applies the field defaults** (LAMS-019, a test tripped on it): a test that needs blank thresholds must clear them with an update after the insert.
- **Deleting a Flow from the CLI** (LAMS-020 probe): `sf project delete source` fails with "insufficient access rights on cross-reference id", even after deactivating. What worked: set `activeVersionNumber` 0 on the FlowDefinition, then `sf data delete record --use-tooling-api --sobject Flow --record-id 301…`.
- **Hindi label text is a draft** (LAMS-021): have a native speaker check all 26 before the portal goes live (BRD D4). Validation rules can't use `$Label`, so LAMS-031/032 copy the English text into the rule and enter the Hindi in Translation Workbench (*Validation Error Message*). LAMS-033 asserts that the rule message equals `System.Label.X`.
