# Mock endpoints (LAMS-006)

Public HTTPS mocks for the five outbound integrations. Salesforce makes callouts from its own servers, so a mock on `localhost` can't be reached. Each folder holds the response bodies to paste into Beeceptor. LAMS-018 reuses the same bodies as `Mock_Response__c` values, and LAMS-041 reuses them in `HttpCalloutMock` tests.

Base URLs are in [endpoints.json](endpoints.json). If you change a subdomain because it is taken, change it there. The test script reads that file.

## Beeceptor free plan

- **3 mock rules per endpoint** and **50 requests per day per endpoint**. Every endpoint below uses at most 3 rules.
- The optional "slow bureau" rule (30 s delay, AC-04) was left out to stay within 3 rules. It is parked in the M01 README.
- Rules are checked top to bottom and the first match wins. Beeceptor adds each new rule at the **top** and reordering is awkward. So **every rule here, success included, has its own body regex, and no two rules on an endpoint match the same request**. The order then doesn't matter.
- A new endpoint comes with a sample `GET /todos` rule that uses one of the 3 slots. Delete it first.
- Check the method on every rule. It is easy to save a rule as `PUT` by mistake, and then it never matches.
- If a request matches no rule, Beeceptor returns its own default 200 body. The test script catches this because the expected text is missing.

## Setting up an endpoint

1. Sign in at beeceptor.com (free), then create an endpoint with the subdomain from the table, e.g. `lams-bureau`.
2. Open **Mocking Rules**, then **Create New Rule**, once for each row below.
3. For each rule, set the method, *Request path exactly matches* the given path, then **+ Add condition** → *Request body matches a regular expression* with the regex from the table. Set the status, a `Content-Type` response header, and the response body pasted from the file.
4. Test the endpoint: `powershell -ExecutionPolicy Bypass -File scripts/mocks/test-mocks.ps1 -Only Credit_Bureau` (or the other names in `endpoints.json`).

PAN format is `AAAAA9999A`, so the 9th character is the last digit.

### Credit_Bureau · `lams-bureau` · `POST /v1/credit-score` · `application/json`

| # | Condition: request body matches regex | Status | Body |
| --- | --- | --- | --- |
| 1 | `"pan"\s*:\s*"[A-Z]{5}[0-9]{3}9[A-Z]"` | 503 | [failure-503.json](credit-bureau/failure-503.json) |
| 2 | `"pan"\s*:\s*"[A-Z]{5}[0-9]{3}8[A-Z]"` | 200 | [refer-685.json](credit-bureau/refer-685.json) |
| 3 | `"pan"\s*:\s*"[A-Z]{5}[0-9]{3}[0-7][A-Z]"` | 200 | [success.json](credit-bureau/success.json) |

### KYC_Service (SOAP 1.1) · `lams-kyc` · `POST /kyc` · `text/xml`

| # | Condition: request body matches regex | Status | Body |
| --- | --- | --- | --- |
| 1 | `pan>[A-Z]{5}[0-9]{3}7[A-Z]<` | 200 | [rejected.xml](kyc/rejected.xml) |
| 2 | `pan>[A-Z]{5}[0-9]{3}6[A-Z]<` | 500 | [fault-500.xml](kyc/fault-500.xml) |
| 3 | `pan>[A-Z]{5}[0-9]{3}[0-589][A-Z]<` | 200 | [success.xml](kyc/success.xml) |

Contract: [KycService.wsdl](kyc/KycService.wsdl) (document/literal, one operation, for WSDL2Apex in LAMS-042). Sample request: [request.xml](kyc/request.xml).

### Payout_Service · `lams-payout` · `POST /v1/payouts` · `application/json`

| # | Condition: request body matches regex | Status | Body |
| --- | --- | --- | --- |
| 1 | `"accountNumber"\s*:\s*"[0-9]*9"` | 503 | [failure-503.json](payout/failure-503.json) |
| 2 | `"accountNumber"\s*:\s*"[0-9]*8"` | 422 | [failure-422.json](payout/failure-422.json) |
| 3 | `"accountNumber"\s*:\s*"[0-9]*[0-7]"` | 200 | [success.json](payout/success.json) |

### SMS_Gateway · `lams-sms` · `POST /v1/messages` · `application/json`

A batch with one number ending in `9` and others not matches **both** rules. Create the success rule first so the failure rule ends up on top and wins: one bad number fails the whole batch.

| # | Condition: request body matches regex | Status | Body |
| --- | --- | --- | --- |
| 1 | `"to"\s*:\s*"\+?[0-9]*9"` | 500 | [failure-500.json](sms/failure-500.json) |
| 2 | `"to"\s*:\s*"\+?[0-9]*[0-8]"` | 202 | [success-202.json](sms/success-202.json) |

### Core_Banking · `lams-corebank` · `POST /v1/postings` · `application/json`

| # | Condition: request body matches regex | Status | Body |
| --- | --- | --- | --- |
| 1 | `"reference"\s*:\s*"[^"]*9"` | 503 | [failure-503.json](core-banking/failure-503.json) |
| 2 | `"reference"\s*:\s*"[^"]*[0-8]"` | 201 | [success-201.json](core-banking/success-201.json) |

## Trigger values (used by the demo borrowers in LAMS-016)

| Value | Result |
| --- | --- |
| PAN `AAAPS1001A` (9th char 0–5) | Bureau 790, KYC Verified |
| PAN 9th char `9`, e.g. `AAAPS1009E` | Bureau 503 → retries → Gave Up → manual override |
| PAN 9th char `8`, e.g. `AAAPG1008F` | Bureau 685 → Refer for PL |
| PAN 9th char `7` | KYC Rejected, NAME_MISMATCH |
| PAN 9th char `6` | KYC SOAP Fault 500 |
| Account number ending `9` / `8` | Payout 503 (retryable) / 422 (non-retryable) |
| Mobile number ending `9` | SMS 500 |
| Posting reference ending `9` | Core Banking 503 |

The success bodies are static, so the Bureau always echoes `AAAPS1001A` as `pan`. Apex must use the PAN it sent, not the one echoed back.
