# LAMS Devlog

One short entry per milestone (newest first): date, what works, what was learned, one screenshot from `docs/BRD/images/`.

<!-- Template
## M0X – Name · YYYY-MM-DD

**Works:** …
**Learned:** …
**Changed in the design:** … (or "nothing")

![screenshot](../BRD/images/…png)
-->

## M01 – Org and repo · 2026-11-30

**Works:** The `Lams` Developer Edition org is connected to the CLI (alias `Lams`, API 68.0). Org settings are deployed from source: Digital Experiences, end-user languages and the `LAMS IST` business hours. Company Information is IST / en_IN / INR and Hindi is active. Five public Beeceptor mocks (bureau, KYC SOAP, payout, SMS, core banking) return success and on-demand failures; 13/13 rules pass `scripts/mocks/test-mocks.ps1`. A dry-run deploy of `force-app` passes.
**Learned:** Settings metadata puts Setup checkboxes in git, but some switches are one-way (Digital Experiences) and some are click-only (Company Information, Translation Language Settings). Beeceptor puts new rules at the top, so mutually exclusive body regexes beat relying on rule order. Windows PowerShell 5.1 hides 4xx/5xx bodies in `ErrorDetails`.
**Changed in the design:** CI, branches and pull requests dropped (BRD D11). No slow-bureau mock; AC-04 is shown another way (BRD D12). Data Cloud is licensed but not provisioned yet (run its setup well before M12).

_No screenshot: nothing user-visible was built in M01._
