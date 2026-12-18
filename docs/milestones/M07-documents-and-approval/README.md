# M07 – Documents and approval

≈ 18h · 8 work items · Starts after: [M06 – Origination](../M06-origination/README.md)

**Goal:** Documents are verified and each application is routed, approved or rejected, with an offer the borrower can accept or decline.

**Exit criteria:** AC-01, AC-02, AC-03.

## Work items

Tick items here; the linked file says what to build.

- [x] [LAMS-045](045-documentchecklist-lwc-upload-verify-reject-jest.md) · documentChecklist LWC (upload, verify, reject) + Jest · `L` — done 2026-12-18 (14 Apex + 16 Jest tests; live upload/verify checks are manual, portal upload waits for M10)
- [ ] [LAMS-046](046-applicationrouter-document-verified-flow-tests.md) · ApplicationRouter + Document Verified flow + tests · `M`
- [ ] [LAMS-047](047-email-templates-en-hi-submitted-doc-rejected.md) · Email templates EN/HI (submitted, doc rejected, approved, rejected) · `M`
- [ ] [LAMS-048](048-loan-approval-process-2-steps-fail-credit-head.md) · Loan Approval process (2 steps, Fail → Credit Head) · `M`
- [ ] [LAMS-049](049-auto-approve-path-in-the-router.md) · Auto-approve path in the router · `S`
- [ ] [LAMS-050](050-secured-loan-review-orchestration.md) · Secured Loan Review orchestration · `L`
- [ ] [LAMS-051](051-letterheader-letterfooter-lettercontroller.md) · LetterHeader, LetterFooter, LetterController, OfferLetter PDF · `M`
- [ ] [LAMS-052](052-respond-to-offer-withdraw-application-flows.md) · Respond to Offer + Withdraw Application flows · `M`

## Milestone exit checklist

- [ ] All work items above ticked
- [ ] Exit criteria demoed: AC-01, AC-02, AC-03.
- [ ] Coverage ≥ 90% for every Apex class added in this milestone
- [ ] Devlog entry written in [DEVLOG.md](../DEVLOG.md)
- [ ] BRD updated if the design changed

## Parking lot

_Bugs and ideas found during this milestone. Add them here; don't fix them in the current branch._

- **Portal uploads untested live (LAMS-045):** portal users can only add files inside an Experience site, and Lams has none until M10. Retest borrower upload and the file preview on the site in M10.
- **Who verifies documents? (LAMS-045):** only LAMS_Loan_Officer has edit on Application_Document__c.Status__c, so Credit Managers and Operations can't verify. Confirm with BR-18 ("staff").
- **Spec change (LAMS-045):** `markUploaded` returns the error text instead of throwing, because a thrown exception would roll back the deletion of the refused file.
