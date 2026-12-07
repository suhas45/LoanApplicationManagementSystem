# LAMS-018 · Learning notes: Integration_Setting__mdt and its 5 records

**Date:** 2026-12-07 · **Milestone:** M03 – Configuration · **Spec:** [018-integration-setting-mdt-5-records.md](../milestones/M03-configuration/018-integration-setting-mdt-5-records.md)

## 1. What this work item was about

Each outbound integration needs a few settings: **where** to call, **how long** to wait, **how many** retries, and **what to pretend** the answer was when mock mode is on. These must not be typed into each org by hand, and they must not be hardcoded (BR-82, NFR-09). So they're **custom metadata**, which deploys with the code.

The **switches** (is the integration on? is it in mock mode?) are not here. They live only in `LAMS_Settings__c` (LAMS-017), so each integration has exactly one switch.

## 2. What was built

`Integration_Setting__mdt`: Named Credential (required), Path, Timeout (ms, required), Max Retries (required), Mock Response (long text). There is no `Active__c`.

| Record | Calls | Timeout | Retries | In-org mock body |
| --- | --- | --- | --- | --- |
| Credit_Bureau | `callout:Credit_Bureau/v1/credit-score` | 10 s | 3 | `{"pan":"AAAPS1001A","score":790,"reportId":"MOCK-CB-0001","status":"OK"}` |
| KYC | `callout:KYC_Service/kyc` | 20 s | 3 | SOAP envelope, status Verified, `MOCK-KYC-0001` (292 characters) |
| Payout | `callout:Payout_Service/v1/payouts` | 15 s | 3 | `{"status":"SUCCESS","utr":"MOCKUTR000001"}` |
| SMS | `callout:SMS_Gateway/v1/messages` | 5 s | 2 | `{"accepted":1}` |
| Core_Banking | `callout:Core_Banking/v1/postings` | 10 s | 5 | `{"postingId":"MOCK-CBS-0001","status":"POSTED"}` |

**Two deliberate changes from the spec:**
1. **KYC path is `/kyc`**, the path actually configured on the mock server in LAMS-006 (the spec proposed `/kyc/v1` and said to use the real one).
2. **Mock bodies copy the mock server's success shapes** (`mocks/*/success*`) instead of the spec's proposals. The spec's bureau body used `bureauRef` where the mock server says `reportId`, its KYC body had no SOAP envelope, and its SMS body used `status` where the server says `accepted`. If the two mock sources had different shapes, the M07 parsers would work in one mode and break in the other.

## 3. How a callout will use it (M07)

```
FeatureToggle.isBureauMockMode()?          ← LAMS_Settings__c (the switch)
   yes → body = SOQL Mock_Response__c        ← Integration_Setting__mdt (in-org fallback)
   no  → HttpRequest to 'callout:' + Named_Credential__c + Path__c
         setTimeout(Timeout_Ms__c.intValue())
         on failure: retry up to Max_Retries__c, then Integration_Log__c = Gave Up
```

The Named Credentials themselves (base URL = the Beeceptor endpoints, plus auth) come in LAMS-040.

## 4. Concepts

- **Custom metadata records are metadata.** They deploy with `sf project deploy start`, sit in source as `customMetadata/Integration_Setting.<Name>.md-meta.xml`, and **Apex tests can see them** without `SeeAllData`. A custom setting's values are data and don't deploy (LAMS-017).
- **Reading without SOQL limits:** `Integration_Setting__mdt.getInstance('KYC')` and `getAll()` are cached and don't count as SOQL queries.
- **The 255-character gotcha, checked:** `getInstance()`/`getAll()` cut long text areas at 255 characters. The KYC body is 292 characters: SOQL returned 292, `getInstance()` returned 255. So `Mock_Response__c` is always read with SOQL. (Custom metadata SOQL doesn't count towards the SOQL limit either.)
- **Numbers come back as Decimal:** `Timeout_Ms__c` reads as `10000.0`. `HttpRequest.setTimeout()` needs an Integer, so callout code calls `.intValue()`.
- **Apex can't insert or update custom metadata with DML.** Changing a timeout in production means a deploy. That's intended: endpoints are reviewed like code.
- **`fieldManageability = DeveloperControlled`**: only a deploy can change the values in a subscriber org. It matters for packages; here it simply documents intent.
- **No secrets here.** API keys and passwords go in External Credentials (LAMS-040), entered in each org by hand.

## 5. How it was deployed and verified

```powershell
python <scratchpad>/gen_lams018.py force-app/main/default
sf project deploy start --source-dir force-app/main/default/objects/Integration_Setting__mdt force-app/main/default/customMetadata --target-org Lams
sf data query -q "SELECT DeveloperName, Named_Credential__c, Path__c, Timeout_Ms__c, Max_Retries__c FROM Integration_Setting__mdt" --target-org Lams
sf apex run --file scripts/apex/check-integration-settings.apex --target-org Lams
```

```
Credit_Bureau callout:Credit_Bureau/v1/credit-score  timeout 10000.0 ms, 3.0 retries
KYC           callout:KYC_Service/kyc  timeout 20000.0 ms, 3.0 retries
Payout        callout:Payout_Service/v1/payouts  timeout 15000.0 ms, 3.0 retries
SMS           callout:SMS_Gateway/v1/messages  timeout 5000.0 ms, 2.0 retries
Core_Banking  callout:Core_Banking/v1/postings  timeout 10000.0 ms, 5.0 retries
Credit_Bureau mock (SOQL): {"pan":"AAAPS1001A","score":790,"reportId":"MOCK-CB-0001","status":"OK"}
KYC mock length: SOQL 292, getInstance() 255
OK: all LAMS-018 checks passed
```

## 6. Checks (Done when)

- [x] The type has the 5 fields and no `Active__c`
- [x] 5 records; Named Credential names match BRD §16 (Credit_Bureau, KYC_Service, Payout_Service, SMS_Gateway, Core_Banking)
- [x] Type and records in `force-app/`, deployed cleanly
- [x] Anonymous Apex prints the full Credit Bureau JSON
- [x] Definition of Done: no Apex classes, so no coverage applies
