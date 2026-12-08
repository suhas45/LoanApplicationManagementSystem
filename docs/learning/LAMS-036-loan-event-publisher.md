# LAMS-036 · Learning notes: LoanEventPublisher

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [036-loaneventpublisher-tests.md](../milestones/M06-origination/036-loaneventpublisher-tests.md)

## 1. What this work item was about

Every business moment (application submitted, approved or rejected; loan disbursed, overdue or closed; payment received) should be announced once, as a `Loan_Event__e` platform event, so that any subscriber (a flow, a trigger, an external system through the event bus) can react without the business code knowing about it (BR-68). An admin can switch it all off with `Event_Publishing_Enabled__c` (BR-79, BR-80).

## 2. What was built

| Piece | Contents |
| --- | --- |
| `LoanEventPublisher` | 7 event-type constants; `build()` (payload map → JSON); `publish(list)`: one `EventBus.publish`, returns the SaveResults; the invocable **Publish Loan Event** (category LAMS) for flows |
| `LoanEventPublisherTest` | 9 tests, **100%** coverage |

Setup path to see the event: Setup → Platform Events → Loan Event (Publish Behavior: *Publish After Commit*).

## 3. Key ideas

**Publish After Commit.** The event waits for the transaction to commit. If the save rolls back, for example on a validation error, no event goes out, so subscribers never hear about something that didn't happen. *Publish Immediately* is for error logging, where you want the message even on rollback.

**The off switch reads through FeatureToggle.** The class never reads `LAMS_Settings__c` itself. With no settings row at all, the switch reads as **off**, the safe manual fallback. Off returns an empty list and spends no DML statement.

**Two kinds of failure, treated differently:**

| Failure | Behaviour | Why |
| --- | --- | --- |
| Unknown event type (a typo in code or flow) | Throws `IllegalArgumentException` | A coding error: fail loudly while building |
| Delivery error (bus refuses an event) | Logged at `ERROR`, returned in the SaveResult, **no exception** | The loan save mustn't fail because an announcement did (NFR-04) |

**Bulk.** `EventBus.publish` counts as one DML statement per call, whatever the list size. The test publishes 200 events and asserts `Limits.getDmlStatements()` grew by exactly 1. The invocable takes the list of all flow interviews at once, for the same reason.

**Testing events.** `Loan_Event__e` can't be queried. The tests assert the SaveResults and a `@TestVisible` list of what was handed to the bus.

## 4. What I checked that wasn't obvious

- An event whose `Loan_Number__c` is longer than its 20 characters comes back as a **failed SaveResult**, not an exception. That's how the test proves "never throws for a delivery error", and the other event in the same call still succeeds.
- An `Id`-typed field accepts a real Id only, so the tests use `UserInfo.getUserId()` as the record Id.

## 5. Results

```powershell
sf apex run test --class-names LoanEventPublisherTest --code-coverage --result-format human --wait 10 --target-org Lams
```

- LoanEventPublisherTest **9/9**, LoanEventPublisher **100%**.
- All local tests: **83/83**.

## 6. Checks (Done when)

- [x] Toggle on: 200 events in one call → 200 successful SaveResults, one DML statement
- [x] Toggle off (and no settings row): nothing published, empty result, no exception
- [x] Invocable maps every input; unknown event type throws (build, publish and invocable)
- [x] `build()` serialises the payload map to valid JSON
- [x] Coverage ≥ 90% (100%)
