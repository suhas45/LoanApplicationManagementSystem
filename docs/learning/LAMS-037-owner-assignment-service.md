# LAMS-037 · Learning notes: OwnerAssignmentService

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [037-ownerassignmentservice-tests.md](../milestones/M06-origination/037-ownerassignmentservice-tests.md)

## 1. What this work item was about

A portal or partner application has no natural officer. At submission it should go to the **active Loan Officer with the fewest open applications** (BR-07). New loans need an **Operations Officer** chosen the same way (BR-33). This item builds the chooser; the flows that write the owner come later (LAMS-038 for applications, LAMS-053 for loans).

## 2. What was built

| Piece | Contents |
| --- | --- |
| `OwnerAssignmentService` (`without sharing`) | `assignLoanOfficers(appIds)`, `assignOperationsOfficers(loanIds)`, and the invocable **Assign Officer** (category LAMS) with a `mode` input: `Application` or `Loan` |
| `OwnerAssignmentServiceTest` | 11 tests, **100%** coverage |

**What counts as open work:**

| Officer | Role (DeveloperName) | Counted |
| --- | --- | --- |
| Loan Officer | `Loan_Officer` | Applications they **own** in Submitted, Document Review, Under Review |
| Operations Officer | `Operations_Officer` | Loans where they are **Assigned_Officer__c**, in Pending Disbursement or Active |

## 3. Key ideas

**Why an owner and not a queue.** The role hierarchy opens a record to the managers *above its owner*. A record owned by a queue has no place in the hierarchy, so the Credit Manager wouldn't see it (§11). A real Loan Officer as owner is what makes the record visible upward.

**`without sharing` on purpose.** The service runs as whoever submits: a portal borrower, or the Automated Process user. With sharing, it would only count the records that user can see, and every officer would look idle. The class comment says so, so that no reviewer "fixes" it. It only reads data and never writes.

**Even spread in bulk.** After each pick, the chosen officer's count goes up by one *in memory*. 200 applications with two idle officers become 100 and 100, not 200 for whoever was lowest at the start. Ties go to the lowest User Id, so a re-run gives the same answer.

**No DML, fixed queries.** The service returns user Ids; the calling flow writes OwnerId in its own update. Each mode uses exactly **two queries** (the candidates, then one `GROUP BY` count), whatever the record count. The bulk test asserts 2 queries and 0 DML.

**One invocable per class.** Apex allows only one `@InvocableMethod` per class, so a `mode` input picks the branch. A wrong mode, or an Id of the wrong object (checked with `Id.getSObjectType()`), throws. Flow sends all interviews in one list and expects one result per request **in the same order**.

## 4. A trap in testing: users aren't isolated

Test data isolation hides business records, but **not Users**. The org's real officers (Priya Sharma, Rahul Verma, Suresh Iyer, Meera Nair) are visible to every test, with zero visible workload, so they'd win every assignment. The class therefore has a `@TestVisible candidatePool`: tests limit the pool to their own users. The role and IsActive filters still run on the real query, so the test "inactive officers and other roles are never picked" keeps its meaning. In production the pool is null and nothing is filtered.

Other test points:

- **Licences:** only 3 Salesforce Platform licences were free, so each test creates at most 2 active users. The inactive officer is inserted inactive and uses no licence.
- **Owner needs Read:** an application's owner must be able to read Loan_Application__c, so the test officers get the LAMS_Loan_Officer permission set.
- **Mixed DML:** users go in a `System.runAs` block; applications and loans come after it.
- **Fake Ids:** the service never queries the records it assigns, so the bulk test uses well-formed fake Ids (key prefix + zeros + number) instead of inserting 200 applications.

## 5. Results

```powershell
sf apex run test --class-names OwnerAssignmentServiceTest --code-coverage --result-format human --wait 10 --target-org Lams
```

- OwnerAssignmentServiceTest **11/11**, OwnerAssignmentService **100%**.
- All local tests **94/94**.

## 6. Checks (Done when)

- [x] Officer A has 3 open, B has 1 → the next goes to B
- [x] 200 applications, two idle officers → 100 each (2 queries, 0 DML)
- [x] Inactive officers and other roles (an Operations Officer, the admin) never picked
- [x] Draft, Approved, Rejected, Withdrawn, Offer Accepted/Declined, Expired not counted
- [x] Loans go to the Operations Officer with the fewest Pending Disbursement + Active (Closed not counted)
- [x] Mixed request returns the right user per row, in order; unknown mode or mode/object mismatch throws
- [x] No candidate → null, no exception
- [x] Coverage ≥ 90% (100%)
