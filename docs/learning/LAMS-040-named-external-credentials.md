# LAMS-040 · Learning notes: Named + External Credentials for the five mocks

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [040-named-external-credentials-5-pointing-at-mocks.md](../milestones/M06-origination/040-named-external-credentials-5-pointing-at-mocks.md)

## 1. What this work item was about

Apex must never contain a URL or a key. Each outbound integration is reached as `callout:<Name>/path`. The org holds *where* (Named Credential) and *how to authenticate* (External Credential). A new org only needs the credentials pointed elsewhere and the key typed in (BR-82, §16, §19).

## 2. What was built

| Name (= Integration_Setting__mdt.Named_Credential__c) | URL (mocks/endpoints.json) | Used by |
| --- | --- | --- |
| `Credit_Bureau` | `https://lams-bureau.free.beeceptor.com` | CreditBureauService (LAMS-041) |
| `KYC_Service` | `https://lams-kyc.free.beeceptor.com` | KycService (LAMS-042) |
| `Payout_Service` | `https://lams-payout.free.beeceptor.com` | PayoutService (LAMS-056) |
| `SMS_Gateway` | `https://lams-sms.free.beeceptor.com` | SmsService (LAMS-063) |
| `Core_Banking` | `https://lams-corebank.free.beeceptor.com` | CoreBankingSyncQueueable (LAMS-067) |

- **External Credential (each):** protocol **Custom**, one Named Principal `Mock`. Its `ApiKey` value lives only in the org.
- **Named Credential (each):** **Secured Endpoint**, base URL only (paths come from `Integration_Setting__mdt.Path__c`), Generate Authorization Header **off**, Allow Formulas in HTTP Header **on**, custom header `x-api-key = {!$Credential.<Name>.ApiKey}`.
- **Principal access** in the permission sets:

| Permission set | Principals |
| --- | --- |
| LAMS_Loan_Officer, LAMS_Borrower_Portal, LAMS_Integration | Credit_Bureau-Mock, KYC_Service-Mock |
| LAMS_Credit | Credit_Bureau-Mock, KYC_Service-Mock, SMS_Gateway-Mock |
| LAMS_Operations | Core_Banking-Mock, Payout_Service-Mock, SMS_Gateway-Mock |

**Setup paths:** Setup → Named Credentials (two tabs: *Named Credentials* and *External Credentials*) → e.g. Credit Bureau → *Principals* → Mock → *Authentication Parameters*. Principal access: a permission set → *External Credential Principal Access*.

## 3. Key ideas

**Named vs External Credential.**

| | Named Credential | External Credential |
| --- | --- | --- |
| Holds | URL, headers, callout options | Protocol, principals, the secret values |
| Answers | *Where?* | *How do we authenticate, and who may?* |
| Deploys | Fully | Structure only: **parameter values never deploy** |

**Who may call.** A callout runs as the user whose transaction made it, so that user needs **principal access** through a permission set. The smoke test showed it: the admin gets bureau, KYC and SMS through LAMS_Credit, but got *"We couldn't access the credential(s)"* for Payout and Core Banking. The code was right; the permission was missing. This is the classic "works for admin, fails for the portal" cause.

**Formula header.** `{!$Credential.Credit_Bureau.ApiKey}` is resolved by the platform at callout time. Apex never sees the key.

## 4. Setting the key without the UI

The values were set through the Connect REST API, not typed in Setup:

```
POST /services/data/v68.0/named-credentials/credential
{"externalCredential":"Credit_Bureau","principalName":"Mock","principalType":"NamedPrincipal",
 "authenticationProtocol":"Custom","credentials":{"ApiKey":{"value":"<random>","encrypted":true}}}
```

The mocks are open (LAMS-006), so a random placeholder is enough. It was never printed, never written to a file in the repo, and `git grep` finds nothing. **A new org needs these five values entered again** (Setup → External Credential → Principals → Mock); this goes in the README (LAMS-092).

## 5. Results

**Smoke test** (Anonymous Apex, one POST per Named Credential, with each mock's success-rule input):

| Named Credential | Result |
| --- | --- |
| Credit_Bureau | 200 `{"score":790,...}` |
| KYC_Service | 200 SOAP envelope (Verified) |
| SMS_Gateway | 202 `{"accepted":1}` |
| Payout_Service | 200 `{"status":"SUCCESS",...}`* |
| Core_Banking | 201 `{"status":"POSTED",...}`* |

\* With LAMS_Operations assigned to the admin for that one run, then removed.

- Round-trip retrieve: all 10 credentials identical to source; no key in the XML.
- No URL or key in Apex (none of the classes call out yet; LAMS-041 is the first).

## 6. Checks (Done when)

- [x] Five Named and five External Credentials in the org and in source, names matching Integration_Setting__mdt
- [x] A callout through each reaches its mock with the expected status
- [ ] The same callout run as a Loan Officer (Login As) succeeds for Credit_Bureau *(owner: Login As Priya Sharma → Developer Console → run the Credit_Bureau part of the smoke script)*
- [x] No key or URL in Apex; no secret in the repo
