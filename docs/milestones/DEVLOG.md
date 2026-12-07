# LAMS Devlog

One short entry per milestone (newest first): date, what works, what was learned, one screenshot from `docs/BRD/images/`.

<!-- Template
## M0X – Name · YYYY-MM-DD

**Works:** …
**Learned:** …
**Changed in the design:** … (or "nothing")

![screenshot](../BRD/images/…png)
-->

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
