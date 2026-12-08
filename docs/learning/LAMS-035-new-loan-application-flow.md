# LAMS-035 · Learning notes: New Loan Application screen flow

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [035-new-loan-application-screen-flow.md](../milestones/M06-origination/035-new-loan-application-screen-flow.md)

## 1. What this work item was about

One guided path to capture an application: pick a product, pick or create the borrower, enter amount and tenure with a live EMI (the LAMS-034 component), add the product's own details, then **save a Draft** or **submit** (BR-01, BR-04, BR-05). The same flow serves Loan Officers in Lightning and borrowers in the portal (wired in LAMS-076).

## 2. What was built

| Piece | Contents |
| --- | --- |
| Flow `New_Loan_Application` | Screen flow, **System Context With Sharing**, 61 elements. Source of truth is the retrieved file (the org sorts elements and adds defaults) |
| 23 labels + Hindi | Category "LAMS Application" (57 labels in all). Every screen text is `{!$Label.LAMS_App_…}`; review lines reuse the `LAMS_EMI_*` labels |
| Quick action `Loan_Application__c.Resume_Application` | Flow action; passes `recordId` |
| 4 record pages | Highlights panel switched to **Dynamic Actions**: Resume Application (only when Status = Draft), Edit, Clone, Change Owner, Delete |
| `LAMS_Apply` page + **Apply** tab | App page with the flow; tab added to the LAMS app before Loan Applications |
| `LAMS_Loan_Officer` | **Run Flows** user permission (no internal profile or set had it) and the Apply tab |

**Setup paths:** Setup → Flows → New Loan Application (open in Flow Builder to see the canvas); Object Manager → Loan Application → Buttons, Links, and Actions → Resume Application; Lightning App Builder → Loan Application (Personal) → highlights panel → *Actions*.

## 3. The path through the flow

```
Resume? ─ yes → Get draft (Id + Status = Draft) ─ not found → "can't be resumed" screen
   │                        └ found → keep product, amount, tenure ─┐
   └ no → Product screen (Record Choice Set: active products) ──────┤
                                                                    ▼
                         Get product → Get record type (DeveloperName from Record_Type_Name__c)
                                                                    │
            resuming → (borrower kept) ─────────────────────────────┤
            portal user → Borrower = $User.ContactId, Channel = Portal
            staff → Borrower screen: Existing (lookup) or New
                      New → New borrower screen → Account (Individual/Business Borrower) → Contact
                                                                    ▼
                    Loan details (emiCalculator + Purpose + product fields by Product_Code__c)
                                                                    ▼
                    Review (summary + Save as draft / Submit now)
                                                                    ▼
              Save as Draft (create or update) → [Submit now] update Status = Submitted → Done
Any fault → Roll Back Records → Error screen with {!$Flow.FaultMessage}
```

## 4. Key ideas

**Run mode.** *System Context With Sharing* ignores object and field permissions but keeps record sharing. So a borrower, who has no edit on Status__c (LAMS-027), can still submit through this path. They can only resume a Draft they can see, though: the *Get draft* query runs with their sharing.

**Record type from data.** The flow never holds an Id. It queries `RecordType` by `SobjectType` and `DeveloperName`, and the name comes from `Loan_Product__c.Record_Type_Name__c` (or Individual_Borrower / Business_Borrower for the new Account). It works in every org, which is what NFR-09 asks for.

**Record Choice Set.** The product radio buttons come from a query (`Active__c = true`, sorted by Name), so a fifth product needs no change to the flow.

**Roll Back Records.** A fault connector does *not* undo work that already ran in the same transaction. If the Account saves and the Contact fails (duplicate PAN), the Account would stay. The shared fault path therefore starts with a **Roll Back Records** element.

**Back button and creates.** *Back* from Loan details returns to the New borrower screen, and *Next* would run *Create Account* again. A decision, "Borrower already created?" (`varNewContact.Id` is set), skips the creates the second time.

**Two saves for submit.** The Draft save writes amount and tenure. Then a separate update sets Status = Submitted, so the BR-08 lock rule never sees terms and status change in the same save.

## 5. What the deploy errors taught me

| Error | Lesson |
| --- | --- |
| *You can set either allowFinish or allowBack to false, but not both* | Every screen needs at least Back or Finish. Hence the "already created" guard above |
| *ObjectProvided can't reference an individual field within a compound field* (`FirstName`) | Dynamic record fields take the compound `Contact.Name` (Salutation, First, Last) |
| *refers to `$Label.…`, which doesn't exist* | A failed deploy is all-or-nothing, so the labels from the same deploy weren't there either. Deploy labels together with the flow |
| *You can't set isRequired to TRUE for … ObjectProvided* | Dynamic record fields are required only if the field itself is. Nothing on the screen can make them required |
| *ObjectProvided can't reference … Monthly_Income__c because its data type isn't supported* | **Currency** isn't supported as a dynamic record field. Monthly income, Existing EMIs, Property value, Vehicle price and Annual turnover are plain inputs with labels, copied into the record by an assignment. PAN too, so that it can be **required** (and is upper-cased) |

## 6. Results

- Flow, labels, translations, quick action, page, tab, app, permission set and 4 record pages deployed. The flow is **active** (`FlowDefinitionView`).
- Round-trip retrieve: action, page, tab, app and record pages identical to source. The flow was adopted from the org.
- RunLocalTests **74/74** (no Apex changed; the permission set changed).
- **Screen flows can't be run from Apex or the CLI.** The checks below are the owner's walk-through: Flow Builder → *Debug* → *Run flow as another user*, or log in as the demo user.

**Walk-through script:**
1. As **Priya Sharma** (Loan Officer): open **Apply**, choose Personal Loan, pick **Aarav Sharma**, enter ₹3,00,000 for 24 months (EMI ₹14,404), then *Save as draft*. Open the record: there is a **Resume Application** button. Resume it, choose *Submit now*, and Status becomes Submitted. The button is now gone.
2. Repeat for Home (Property value only), Auto (Vehicle price and Dealer), and Business with **Kavya Iyer** (GST and Turnover). Check that each record type matches its product.
3. Choose New borrower and enter a new PAN: one Individual Borrower Account and one Contact are created, and the Contact is the Borrower. Try again with **AAAPS1001A**: the duplicate PAN message appears, and no Account is left behind.
4. Amount ₹40,000 on Personal Loan: the calculator shows the range message and *Next* is blocked.
5. Hindi user: the screens show the Hindi labels.

## 7. Checks (Done when)

- [ ] Draft → resume → submit as a Loan Officer *(owner walk-through)*
- [ ] Record type matches the product for all four *(owner walk-through)*
- [ ] Product fields shown per product *(owner walk-through)*
- [x] Amount outside the limits is stopped. The calculator's `validate()` blocks *Next* (LAMS-034 Jest); the LAMS-031 rule is the backstop and would show on the Error screen
- [x] EMI live inside the flow (the same component; no server call per keystroke)
- [ ] Channel Branch / Portal *(Branch by walk-through; Portal checked again in LAMS-076)*
- [ ] Existing, director, new and duplicate-PAN borrowers *(owner walk-through)*
- [x] Portal borrower has no FLS edit on Status__c (LAMS-027); the flow writes it in system context
- [x] Resume with another borrower's Id finds nothing: *Get draft* runs with sharing
- [x] No hardcoded Ids or literal screen text in the flow (labels only)
