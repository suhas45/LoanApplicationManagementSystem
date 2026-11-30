# LAMS-006 · Learning notes: public mock endpoints for the five integrations

**Date:** 2026-11-30 · **Milestone:** M01 – Org and repo · **Spec:** [006-create-public-mock-endpoints-beeceptor-postman.md](../milestones/M01-org-and-repo/006-create-public-mock-endpoints-beeceptor-postman.md)

## 1. What this work item was about

LAMS calls five outside systems: Credit Bureau, KYC, Payout, SMS and Core Banking. We have none of them. Real APIs for these are only open to registered lenders. Sandboxes such as RazorpayX test mode or a Twilio trial need business signups and API keys, and they can't be made to fail on demand.

So each system gets a **mock**: a fake public server that answers like the real one would. Most important, it **fails when we choose**. Later milestones need that to show retries, *Gave Up* and manual override (BR-15, BR-36, BR-66, BR-69).

**Nothing was deployed to Salesforce.** This item has no metadata. The check was a test script that calls every mock rule.

## 2. What a mock server (Beeceptor) does

```
Salesforce (Apex callout)                          Beeceptor endpoint: lams-bureau
POST https://lams-bureau.free.beeceptor.com  ───►  1. read the request (method, path, body)
     /v1/credit-score                              2. check each rule: does it match?
     {"pan":"AAAPS1009E", ...}                     3. first match → send that rule's
                                          ◄───        status + headers + body
     503 {"error":"SERVICE_UNAVAILABLE"}           (no match → "nothing is configured here")
```

- **Endpoint** = one fake server with its own subdomain. LAMS has five, one per integration.
- **Mock rule** = *if* the request matches (method, path, body regex), *then* answer with this status, these headers and this body.
- It **replays** answers; it doesn't calculate anything. The test data (a PAN digit, an account-number suffix) picks the path: success or failure.

## 3. What was built

| Integration (Named Credential, LAMS-040) | Endpoint | Path | Responses |
| --- | --- | --- | --- |
| Credit_Bureau | `lams-bureau` | `POST /v1/credit-score` | 790 (OK), 685 (Refer), 503 |
| KYC_Service (SOAP) | `lams-kyc` | `POST /kyc` | Verified, Rejected, SOAP Fault 500 |
| Payout_Service | `lams-payout` | `POST /v1/payouts` | 200 SUCCESS, 503 (retryable), 422 (not retryable) |
| SMS_Gateway | `lams-sms` | `POST /v1/messages` | 202 accepted, 500 |
| Core_Banking | `lams-corebank` | `POST /v1/postings` | 201 POSTED, 503 |

In the repo:

```
mocks/
├── README.md            rules for each endpoint (regex, status, body) and trigger values
├── endpoints.json       base URLs: the one place to change a subdomain
├── credit-bureau/       success.json, refer-685.json, failure-503.json
├── kyc/                 KycService.wsdl, request.xml, success.xml, rejected.xml, fault-500.xml
├── payout/              success.json, failure-503.json, failure-422.json
├── sms/                 success-202.json, failure-500.json
└── core-banking/        success-201.json, failure-503.json
scripts/mocks/test-mocks.ps1   13 cases, one per rule; -Only <Integration> tests a single endpoint
```

The response files are the **contract**. LAMS-018 (`Mock_Response__c`), LAMS-040 (Named Credentials) and LAMS-041 (`HttpCalloutMock` tests) reuse the same bodies, so the Apex tests and the live mock can't drift apart.

## 4. Trigger values

| Value | Result |
| --- | --- |
| PAN 9th character 0–5, e.g. `AAAPS1001A` | Bureau 790, KYC Verified |
| PAN 9th character `9` | Bureau 503 → retries → Gave Up → manual override |
| PAN 9th character `8` | Bureau 685 → Refer (PL) |
| PAN 9th character `7` / `6` | KYC Rejected (NAME_MISMATCH) / KYC SOAP Fault 500 |
| Account number ending `9` / `8` | Payout 503 / 422 |
| Mobile number ending `9` | SMS 500 |
| Posting reference ending `9` | Core Banking 503 |

The demo borrowers in LAMS-016 are built around these values.

## 5. What went wrong and what it taught

| Problem | Cause | Fix / lesson |
| --- | --- | --- |
| Only 2 of the 3 free rule slots seemed usable | Every new endpoint comes with a sample `GET /todos` rule | Delete it first |
| Every bureau request got the 790 success | Rules are checked top to bottom and the first match wins. Beeceptor adds each new rule at the **top**, so the catch-all rule shadowed the failures | Give **every** rule, success included, its own body regex, so that no two rules can match the same request. Then the order doesn't matter |
| A rule never matched | It was saved as `PUT`/`GET` instead of `POST` | Check the method on each row of the rules list |
| The KYC fault returned status 479 | A typo in the status field | The test script compares the status, not just the body |
| The script read an empty or tag-free body on 4xx/5xx | Windows PowerShell 5.1 has already read the error body by the time `catch` runs, and strips XML/HTML tags from it in `ErrorDetails.Message` | Read `$_.ErrorDetails.Message`, and check for text that survives tag stripping |
| A JSON content type on a SOAP response | The rule form defaults to `application/json` | KYC answers with `text/xml;charset=utf-8`. The SOAP client in LAMS-042 depends on it |

SMS is the one endpoint where two rules *can* match the same request: a batch with one number ending in 9 and others not. There the failure rule was created last, so it sits on top and one bad number fails the batch. A mixed batch was tested and returns 500.

## 6. Concepts practised

- **Salesforce calls out from its own servers.** `localhost` or a laptop-only mock is unreachable, so the endpoint must be public HTTPS (D2).
- **Contract first.** Paths and JSON/XML shapes are fixed before any Apex exists.
- **Data-driven failures.** One demo can walk the success path and the failure path without editing the mock.
- **Status codes carry meaning.** 503 = try again later (retry). 422 = the request itself is wrong (don't retry, raise a task). 201 = something was created. 202 = accepted for later processing. LAMS's retry logic branches on these.
- **SOAP vs REST.** KYC is SOAP 1.1: one `POST` URL, the operation named in the `SOAPAction` header, and the request and response wrapped in an `Envelope`/`Body`. Errors come back as a `Fault` element with status 500. The WSDL is document/literal with one operation, because WSDL2Apex (LAMS-042) only supports a simple subset.
- **Regex as a rule condition.** `[A-Z]{5}[0-9]{3}9[A-Z]` = five letters, three digits, the digit 9, one letter: a PAN whose 9th character is 9. Character classes like `[0-7]` and `[0-589]` make the rules mutually exclusive.

## 7. Limits to remember

- **Beeceptor free plan:** 3 rules and 50 requests per day per endpoint. Bulk and unit tests use `HttpCalloutMock`, never the live mocks. A retry loop (3 attempts) uses up the daily budget quickly.
- **No slow-bureau mock (AC-04):** no rule slot left. Parked in the M01 README.
- **Static bodies:** the Bureau always echoes `AAAPS1001A` as `pan`, so Apex must use the PAN it sent.
- If a cap blocks a demo, move that integration to a Postman mock server (failure chosen with the `x-mock-response-code` header).

## 8. How it was verified

```powershell
powershell -ExecutionPolicy Bypass -File scripts/mocks/test-mocks.ps1              # all 13 cases
powershell -ExecutionPolicy Bypass -File scripts/mocks/test-mocks.ps1 -Only KYC_Service
```

Result on 2026-11-30: **All 13 cases passed**. A mixed SMS batch returned 500, and `curl` confirmed `Content-Type: text/xml` on the KYC responses.

## 9. Checks (Done when)

- [x] Five public endpoints respond over HTTPS. They are hosted on Beeceptor's public servers, not this machine, so they are reachable from anywhere (and from Salesforce)
- [x] Every failure rule returns its status code and the default request returns success (13/13)
- [x] `mocks/kyc/KycService.wsdl` and the example response files are committed
- [x] `ORG_NOTES.md` lists base URLs, paths and plan limits
