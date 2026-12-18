# LAMS-045 · Learning notes: documentChecklist LWC (upload, verify, reject)

**Date:** 2026-12-18 · **Milestone:** M07 – Documents and approval · **Spec:** [045-documentchecklist-lwc-upload-verify-reject-jest.md](../milestones/M07-documents-and-approval/045-documentchecklist-lwc-upload-verify-reject-jest.md)

## 1. What this work item was about

At submission (LAMS-038), each application gets its checklist rows (Application_Document__c, status *Requested*). This item adds the screen where people work on them:
- **Upload (BR-17):** anyone who can see the application uploads a PDF, JPG or PNG up to 10 MB against a row. The row moves Requested → Uploaded.
- **Verify / Reject (BR-18):** only staff can do this. Rejecting needs a reason. The borrower can then upload again, and the row returns to Uploaded with the reason cleared.

Verification is what will move the application forward in LAMS-046 (BR-19).

## 2. What was built

| Piece | Contents |
| --- | --- |
| Apex `DocumentChecklistController` | `getChecklist`, `canVerify` (both cacheable), `markUploaded`, `verifyDocument`, `rejectDocument`. Reads run `WITH USER_MODE`; status saves go through the private `without sharing` class `StatusWriter` |
| LWC `documentChecklist` | One row per document, with: type, *Mandatory* badge, coloured status badge, file link (opens the file preview), rejection reason, "Verified by …". Upload is shown on Requested/Rejected rows; Verify and Reject on Uploaded rows, for staff only. `@api readOnly` hides every action. Fires `checklistchange` `{ documentId, status }` |
| LWC `documentRejectModal` | A `LightningModal` with a required reason box (255 characters). Closes with the trimmed reason, or with nothing on Cancel |
| Record pages | Added at the top of the right-hand column on all 4 Loan Application pages (Personal, Home, Auto, Business), above the EMI calculator |
| Permission sets | Access to the `DocumentChecklistController` class for LAMS_Loan_Officer, LAMS_Credit, LAMS_Operations and LAMS_Borrower_Portal |
| Labels | 16 `LAMS_Doc_*` labels, all with Hindi. Status and document type are shown with their translated picklist labels (from the Apex describe) |
| Tests | `DocumentChecklistControllerTest` (14 Apex tests, 100% coverage). Jest: 13 tests for `documentChecklist`, 3 for `documentRejectModal` |

**Who can do what**

| User | Sees rows | Uploads | Verifies / rejects |
| --- | --- | --- | --- |
| Loan Officer (Priya, Rahul) | Applications they can see | ✅ | ✅ (has edit on Status__c) |
| Credit Manager / Credit Head | Applications they can see | ✅ | ❌ (no edit on Status__c), except the admin |
| Operations | Applications they can see | ✅ | ❌ |
| Borrower (portal) | Only their own applications | ✅ | ❌ (`canVerify` is false; the server refuses too) |

## 3. Key ideas

- **"The user may trigger this change but may not edit the field."** Borrowers have no edit on `Status__c` (LAMS-027). So each status method does three things:
  1. It re-reads the row `WITH USER_MODE`. If the user can't see the row, the answer is "not found".
  2. It checks that the move is allowed: Requested or Rejected → Uploaded; Uploaded → Verified or Rejected.
  3. Only then does it save, through `StatusWriter`, the one piece of code that runs in system mode.
- **The server does the checking; the buttons only mirror it.** Hiding Verify from a borrower is just UI. `verifyDocument` checks `canVerify()` itself: the user type must be Standard and they need edit on Status__c.
- **`lightning-file-upload` with the row's Id** links the file to the checklist row, not to the application. The upload component has no size limit, so after the upload the server checks `ContentVersion.FileExtension` and `ContentSize`.
- **Why `markUploaded` returns the error instead of throwing it.** A thrown exception rolls back the whole transaction, including the deletion of the refused file, so the bad file would stay. So it deletes the file and *returns* the message (null means success), and the LWC shows it as an error toast. This is a small change from the spec, which said "throw".
- **File visibility.** A file link has a `Visibility`: `InternalUsers` or `AllUsers`. Internal uploads default to InternalUsers, which a portal borrower can't see. `markUploaded` sets **AllUsers** so both sides see the file. Changing it needs system mode, even for an admin.
- **Refreshing the rest of the page.** After each change the component calls `refreshApex` (its own list) and `notifyRecordUpdateAvailable` (the application record). Roll-ups such as Mandatory Docs Verified and Docs Complete then update without a page reload.
- **Testing LightningModal in Jest.** sfdx-lwc-jest has no `lightning/modal` stub, so the test mocks it with a `LightningElement` whose `close()` fires an event. The checklist test mocks the modal's `open()` instead. Module mocks need `__esModule: true`.

## 4. Results

- **Apex:** `DocumentChecklistControllerTest` 14/14 tests pass, with `DocumentChecklistController` at 100% coverage. RunLocalTests 180/180 pass; org-wide coverage is 94%.
- **Jest:** all 33 tests pass (16 new).
- **Record pages:** retrieved from Lams after deploying; all 4 are identical to the source.
- **First full run:** 7 tests failed with *"You can only assign users to permission set groups that have the Updated status"*. The groups were recalculating after the permission set deploy. Once all were Updated, the re-run passed.

## 5. What the tests prove (Done when)

- [x] Staff and borrower both see the checklist. A borrower gets `canVerify = false`, and `verifyDocument`/`rejectDocument` as a portal user fail with "Only staff can verify or reject documents."
- [x] A PDF moves the row to Uploaded. A .docx, or a file over the limit, is refused and deleted. A test can't build an 11 MB file inside the heap limit, so the test lowers the limit to 10 bytes.
- [x] Reject without a reason fails. With a reason the row is Rejected; uploading again returns it to Uploaded with the reason cleared.
- [x] Verify sets Verified By and Verified Date, and the application's Mandatory Docs Verified roll-up counts it. "Updates on the page without reload" is a manual check, below.
- [x] A borrower asking for another borrower's checklist gets 0 rows, and "not found" for that borrower's row.
- [x] Jest: rows render; buttons follow canVerify and status; the modal needs a reason; upload calls markUploaded; errors show a toast; `checklistchange` fires.
- [x] getChecklist with 200 rows; coverage ≥ 90%.

## 6. Manual checks (owner)

1. **As Priya** (Login As), open **LA-000059**. The *Document Checklist* card is at the top right, with 5 rows, mandatory ones first.
2. **Upload:** on *PAN Card*, upload a small PDF. You should see:
   - a green toast;
   - the row shows **Uploaded** with the file name;
   - clicking the file name opens the preview.
3. **Refused file:** upload a .docx on *Address Proof*. You should see:
   - a red toast: "Only PDF, JPG or PNG files up to 10 MB…";
   - the row stays **Requested**;
   - the file is gone from Files.
4. **Reject:** on the Uploaded PAN Card, click **Reject**.
   - Click Reject in the pop-up with the box empty: the box asks for a reason.
   - Enter a reason: the row shows **Rejected** in red, with the reason.
5. **Re-upload:** upload again on the rejected row. It goes back to **Uploaded** and the reason disappears.
6. **Verify:** click **Verify**. The row shows **Verified** with "Verified by Priya Sharma". In the application's details, **Mandatory Docs Verified** goes up by 1 without refreshing the page.
7. **As Anita** (Credit Manager): she sees the checklist but no Verify/Reject buttons, because LAMS_Credit has no edit on Status__c.
8. **Portal:** borrower uploads can only be tried once the Experience site exists (M10).

## 7. Parking lot

- **Portal uploads untested live.** A portal user can only add files inside an Experience site, and Lams has none until M10. The Apex test has the admin attach the file with AllUsers visibility, which is what a portal upload produces, and then the borrower marks it uploaded. In M10, retest the upload, and check that the file preview works on the site.
- **Who verifies?** Today only Loan Officers (and the admin) can verify documents, because only LAMS_Loan_Officer has edit on `Application_Document__c.Status__c`. Confirm with the BRD (BR-18 says "staff") whether Credit Managers should verify too.
- **Spec change:** `markUploaded` returns the error text instead of throwing, so the deletion of a refused file is kept (see §3).
