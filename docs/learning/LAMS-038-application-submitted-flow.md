# LAMS-038 · Learning notes: Application Submitted flow

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [038-application-submitted-flow.md](../milestones/M06-origination/038-application-submitted-flow.md)

## 1. What this work item was about

The moment an application becomes **Submitted**, several things must happen together: fix the interest rate (BR-09), stamp the dates, give portal and partner applications to a Loan Officer (BR-07), create the document checklist from the product (BR-16), move to **Document Review**, and announce *Application Submitted* (BR-68). This item joins the pieces from LAMS-035, 036 and 037, and closes **AC-06**.

## 2. What was built

| Piece | Contents |
| --- | --- |
| Flow `Application_Submitted` | Record-triggered, after save, created or updated, `Status__c = Submitted`, *only when a record is updated to meet the condition*. Auto-layout |
| `TestDataFactory.createChecklist(product)` | 5 Product_Document__c rows like the PL seed (4 mandatory, ITR optional) |
| `ApplicationSubmittedFlowTest` | 8 tests |
| `OwnerAssignmentService` | Fix: `WITH SYSTEM_MODE` on its queries (see §5) |

**The flow:**

```
Status = Submitted (new, or changed to it)
  → Needs owner?  Portal / Partner API → Assign Officer (OwnerAssignmentService) → varNewOwnerId
                  Branch → keep owner
  → Get product checklist → Loop: build one Application_Document__c per row (Requested, Mandatory copied)
  → Any documents? → Create Records (the whole list, one DML)
  → Update $Record: Interest_Rate = product rate, Submitted/Last Activity = now,
                    Status = Document Review, OwnerId = BLANKVALUE(varNewOwnerId, $Record.OwnerId)
  → Publish Loan Event (Application Submitted)
```

Setup path: Setup → Flows → Application Submitted.

## 3. Key ideas

**The flow stops itself from running again.** It sets Status to Document Review, so the entry condition is no longer true. With *only when updated to meet the condition*, a later edit to a Document Review record doesn't start it either. A test checks this: an edit after submit still leaves 5 documents, not 10.

**"Created" is included on purpose.** The partner API (LAMS-069) may insert an application that is already Submitted. A test inserts one that way.

**DML outside the loop.** The loop only *adds* documents to a collection; one Create Records saves them all. With 200 applications submitted in one update, the platform batches all interviews: **1,000 documents**, 200 events in one publish call, and no limit errors.

**No fault connectors, on purpose.** If the checklist or the update fails, the whole Submit rolls back and the user sees the error, instead of a half-submitted record. The admin gets the flow error email.

**One update, OwnerId included.** `BLANKVALUE(varNewOwnerId, $Record.OwnerId)` keeps the current owner when the channel is Branch or no officer is found.

## 4. AC-06: who can see a portal application

The test creates a real **portal borrower** (Customer Community Login, LAMS Borrower profile) and three Platform users: the Loan Officer the service will pick, another Loan Officer, and a Credit Manager.

1. As the borrower, a direct `USER_MODE` update of Status__c **fails**: borrowers have no edit on Status__c (LAMS-027).
2. As the borrower, the insert and submit run in **system mode**, which is what New Loan Application does (system context with sharing).
3. The application is then **owned by the Loan Officer**.
4. As the Credit Manager, a `WITH USER_MODE` query **finds it**, through the role hierarchy.
5. As the other Loan Officer, it's **not found** (Private OWD).

## 5. The bug the AC-06 test found

The portal submit failed with `QueryException: Variable does not exist: tmpVar1`. That message was misleading. A debug log showed the first exception: *"Didn't understand relationship 'UserRole' in field path"*.

- A record-triggered flow runs as the user who saved the record, here the **portal borrower**, and so does the Apex it calls.
- External (portal) users can't see the `User.UserRole` relationship at all. Neither the UserRole object nor PermissionSetAssignment can be queried by them.
- `without sharing` only affects **record** sharing, not what the schema exposes.
- A throwaway probe test (deleted afterwards) tried four queries as a portal user. Only the query with explicit **system mode** worked.

**Fix:** `WITH SYSTEM_MODE` on OwnerAssignmentService's three queries, with a class comment saying why. The LAMS-037 tests never caught this because they ran as the admin. Lesson: **test as the user who will really trigger the code.**

My first guess, rewriting the binds as local variables, changed nothing and was reverted. Read the log before changing code.

## 6. Results

```powershell
sf apex run test --class-names ApplicationSubmittedFlowTest OwnerAssignmentServiceTest --code-coverage --result-format human --wait 15 --target-org Lams
```

- ApplicationSubmittedFlowTest **8/8**, OwnerAssignmentServiceTest **11/11**. OwnerAssignmentService and LoanEventPublisher **100%**.
- All local tests **102/102**.
- **By hand (owner):** submit a Branch application through Apply and check Document Review, rate 14, and five documents in the related list.

## 7. Checks (Done when)

- [x] PL submit: rate 14, dates stamped, Document Review, 5 documents Requested with Mandatory copied
- [x] Branch keeps owner; Portal and Partner API go to the least-loaded Loan Officer (incl. inserted already Submitted)
- [x] **AC-06**: portal borrower submits → Loan Officer owns it; Credit Manager sees it `WITH USER_MODE`; another Loan Officer doesn't
- [x] Bulk: 200 submitted in one DML → 1,000 documents, no limit errors
- [x] Event published when on, none when off (and the submit still completes)
- [x] An edit after submit doesn't re-run the flow
- [x] Coverage ≥ 90% for the Apex touched (100%); flow tests pass
