# LAMS-041 · Learning notes: CreditBureauService + HttpCalloutMock tests

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [041-creditbureauservice-httpcalloutmock-tests.md](../milestones/M06-origination/041-creditbureauservice-httpcalloutmock-tests.md)

## 1. What this work item was about

After submission, the credit score is fetched from the bureau in the background and saved on the application (BR-10). Every call is logged (BR-65). A failed call leaves the score blank and is retried (BR-66). After the last retry, the owner gets a task to enter a manual score (BR-15). KYC always comes next in the chain (§14).

## 2. What was built

| Piece | Contents |
| --- | --- |
| `CreditBureauService` (`without sharing`) | Queueable + `Database.AllowsCallouts` + `IntegrationRetryable`; invocable **Request Credit Score**; `retry`; `flagForManualOverride` |
| `KycService` | **Stub** with the two constructors, so the chain compiles. LAMS-042 replaces it |
| `CreditBureauHttpMock` (`@IsTest`) | Status + body, or throws `CalloutException`; counts calls and keeps the last request |
| `CreditBureauServiceTest` | 13 tests |
| `ApplicationSubmittedFlowTest` | + 1 test (submit → 1 job → score saved), and the bulk test now checks 4 jobs |
| Flow `Application_Submitted` | New element *Request Credit Score* between *Update_Application* and *Publish_Event* |
| Label `LAMS_Task_Manual_Score_Needed` | "Credit bureau unavailable – enter a manual score" (+ Hindi) |

**Setup paths:** Setup → Flows → Application Submitted (the new action). Setup → Apex Jobs (the queued jobs). App Launcher → Integration Logs (one row per call).

## 3. How a submission flows now

```
Submit → Application Submitted flow (same transaction)
          └─ Request Credit Score  → System.enqueueJob(...)   (one job per 50 Ids)
                                     ⋮ after commit
CreditBureauService.execute
  1 read   Integration_Setting__mdt (SOQL) + applications without a score
  2 call   per application: log start → callout (or mock) → success/failure
  3 DML    one update: Credit_Score__c, Credit_Score_Source__c = Bureau
  4 log    IntegrationLogger.flush()   (one upsert)
  5 chain  System.enqueueJob(new KycService(ids))   (after success AND failure)
```

## 4. Key ideas

**Why a queueable?** A record save can't call out. The flow only *enqueues* a job, and the job runs after the commit in its own transaction, where callouts are allowed (`Database.AllowsCallouts`).

**Order inside the job.** All callouts first, then DML, then the log flush, then the enqueue. Any DML before a callout throws *"You have uncommitted work pending"*. The test proves it: a 50-application job makes 50 callouts and uses exactly **2 DML statements**.

**Chunks of 50.** A transaction allows 100 callouts. 50 per job leaves room, and 200 submissions make 4 jobs (limit: 50 per transaction). A bulk submit of 200 is **one** flow action call with 200 Ids, because flows bulk the action calls.

**Mock mode.** `Bureau_Mock_Mode__c` on: no callout; the answer comes from `Integration_Setting__mdt.Credit_Bureau.Mock_Response__c` and is still logged. It's read by **SOQL**, because `getInstance()` cuts Long Text to 255 characters. The mock-mode test sets **no** HttpCalloutMock: if the code tried to call out, the test would fail, which proves it doesn't.

**HttpCalloutMock.** Tests can never reach the internet. `Test.setMock(HttpCalloutMock.class, mock)` makes `Http.send` return the canned answer. Insert the data *before* `Test.startTest()`, or the callout after it hits "uncommitted work pending".

**Failures never escape the job.** 503, `CalloutException` (timeout) and bad JSON all leave the score blank and write a **Failed** log with `Next_Retry_At__c` = now + 1 h. A score that isn't a whole number from 300 to 900 also counts as a failure.

**Retry.** IntegrationRetryBatch (LAMS-072) will create the service by name and call `retry(log)`:

| Retry outcome | Log row (the same one) | Then |
| --- | --- | --- |
| Success | Success, Retry_Count + 1 | Score saved, KYC enqueued again |
| Failure, retries left | Retrying, next try in 2^n hours | — |
| Failure, Retry_Count reaches Max_Retries (3) | Retrying | One High-priority Task for the owner (no duplicate) |
| Score already there (manual override) | Success, no callout | Stop retrying |

**Chaining in tests.** A running test can't chain one queueable from another, so `enqueueKyc` skips `System.enqueueJob` when `Test.isRunningTest()` and sets `@TestVisible kycEnqueued = true` for the assertions.

## 5. Found while building

**Portal borrowers can't read custom metadata.** The AC-06 portal test failed in the new job: *"sObject type 'Integration_Setting__mdt' is not supported"*. The job runs as the user who submitted, here a portal borrower, who has no access to the metadata type. Fix: the settings query runs `WITH SYSTEM_MODE` (the same lesson as `User.UserRole` in LAMS-038). All other queries and DML in the service are also explicitly system mode.

**`on` is a reserved word in Apex** (from `switch on`): a parameter named `on` doesn't compile.

## 6. Results

```powershell
sf apex run test --class-names CreditBureauServiceTest --class-names ApplicationSubmittedFlowTest --code-coverage --result-format human --wait 10 --target-org Lams
```

- 23/23 pass; CreditBureauService **94%**.
- All local tests **127/127**, org-wide coverage 90%.
- Flow round trip: the retrieved `Application_Submitted` is identical to the source.

## 7. Manual check (owner, mock mode off)

1. Setup → Custom Settings → LAMS Settings → Manage → untick **Bureau Mock Mode**.
2. Submit applications for borrowers with PAN `ABCDE1239F`, `ABCDE1238F` and `ABCDE1234F`.
3. Expected: a Failed log with Next Retry At (503); score 685; score 790.
4. Tick Bureau Mock Mode again. (Beeceptor allows 50 requests a day.)

## 8. Checks (Done when)

- [x] 200 → score + source Bureau; one Success log with correlation Id, HTTP 200, duration, PAN masked
- [x] 503, CalloutException, malformed JSON → no score, Failed log with Next_Retry_At__c, no exception
- [x] Mock mode on → no callout, score from Mock_Response__c (SOQL); off → callout made
- [x] KYC enqueued after success and failure (`kycEnqueued`)
- [x] 200 Ids → 4 jobs; a 50-application job uses 2 DML statements
- [x] Retry success → same row Success; failure → Retrying, count + 1, 2^n hours; public no-arg constructor
- [x] Final failed retry → one High-priority Task for the owner, no duplicate (first half of AC-05)
- [x] Submit through the flow → `Limits.getQueueableJobs()` = 1
- [x] Coverage ≥ 90% (94%)
- [ ] Live check with mock mode off *(owner, §7)*
