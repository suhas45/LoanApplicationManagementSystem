# LAMS-039 · Learning notes: IntegrationLogger + IntegrationRetryable

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [039-integrationlogger-integrationretryable.md](../milestones/M06-origination/039-integrationlogger-integrationretryable.md)

## 1. What this work item was about

LAMS is about to call outside systems: credit bureau, KYC, payout, SMS, core banking. Every call should leave one **Integration_Log__c** row with status, HTTP code, duration and a correlation Id, so support can trace it (BR-65). PAN and account numbers must never be stored in clear (NFR-06). Every outbound service should also be retryable in one standard way (BR-66). This item builds the shared plumbing *before* the first service (LAMS-041).

## 2. What was built

| Piece | Contents |
| --- | --- |
| `IntegrationLogger` (`without sharing`) | `start`, `success`, `failure`, `retried`, `flush`, `mask` |
| `IntegrationRetryable` (interface) | `void retry(Integration_Log__c failedLog)` plus the written contract for implementers |
| `IntegrationLoggerTest` | 10 tests, **99%** coverage, with a fake retryable service created by name |

**How a service uses it:**

```apex
Integration_Log__c log = IntegrationLogger.start('Credit_Bureau', 'Outbound', app.Id);
// ... all callouts ...
IntegrationLogger.success(log, res.getStatusCode(), req.getBody(), res.getBody());
// ... business DML ...
IntegrationLogger.flush();   // last
```

## 3. Key ideas

**Buffer, then write once.** After any DML, a callout in the same transaction throws *"You have uncommitted work pending"*. If the logger inserted a row after each call, the second callout would fail. So `start` only builds the row in memory, and `flush()` writes everything in **one** `Database.upsert` at the end. The test: 200 logs, one DML statement; an empty flush uses none.

**Partial success.** `Database.upsert(buffer, false)` saves the good rows even if one is bad. The test breaks one row (removes its required correlation Id) and the other is still saved, with no exception. A logging problem must never fail the business work.

**Mask at the source.** Once a PAN sits in a Long Text field, anyone who can read the record can see it. So masking happens *before* storing:

| In | Stored |
| --- | --- |
| `PAN ABCDE1234F acct 123456789012` | `PAN XXXXXX234F acct XXXXXXXX9012` |
| `Ref 12345678 on 2026-12-08` | unchanged: 8 digits and dates aren't account numbers |

The regular expressions use look-arounds, `(?<![0-9])` and `(?![0-9])`, so they only match whole tokens and not part of a longer number.

**Retries update the same row.** Status goes Failed (next try in 1 h) → Retrying (2 h, then 4 h: 2^Retry_Count hours) → Success, or **Gave Up**, which LAMS-072 sets after Max_Retries__c. Because the batch reads Retry_Count__c from the row, a retry must never insert a new row. The test checks that there is still exactly 1 row after three attempts.

**Interfaces + `Type.forName`.** IntegrationRetryBatch will hold only a class *name* (from the log's integration). `(IntegrationRetryable) Type.forName(name).newInstance()` builds the right service without a hard-coded `switch`. That's why every implementer needs a public no-argument constructor. The test does exactly this with `IntegrationLoggerTest.FakeService`.

**Truncate, don't reject.** A response longer than 131,072 characters is cut to the field length instead of failing the save. The length is read from the field description, not hard-coded.

## 4. Results

```powershell
sf apex run test --class-names IntegrationLoggerTest --code-coverage --result-format human --wait 10 --target-org Lams
```

- IntegrationLoggerTest **10/10**, IntegrationLogger **99%** (the interface has no executable lines).
- All local tests **112/112**.

## 5. Checks (Done when)

- [x] 200 logs → one DML statement; empty flush → none
- [x] `mask(...)` keeps only the last 4 of PAN and account numbers; other text unchanged; null → null
- [x] Correlation Ids unique across 200 rows; Duration_Ms__c ≥ 0
- [x] `failure` → Failed, now + 1 h; `retried` → same row, Retry_Count + 1, Success or Retrying with now + 2 h / 4 h; no new row
- [x] Over-long response truncated, not rejected
- [x] Fake retryable created by `Type.forName(...).newInstance()` updates the same row
- [x] Coverage ≥ 90% (99%)
