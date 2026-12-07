# LAMS-015 · Learning notes: page layouts, Dynamic Forms record pages and the LAMS app

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [015-page-layouts-lightning-record-pages-dynamic.md](../milestones/M02-data-model/015-page-layouts-lightning-record-pages-dynamic.md)

## 1. What this work item was about

Up to now every object had one "all fields" layout. This item gives staff a real working UI:

- **One app**, *LAMS*, with the navigation they need.
- **Each application record type shows only its own product details** (BR-05): property value for Home, vehicle and dealer for Auto, GST and turnover for Business, nothing for Personal.
- **Sections appear only when they mean something**: no Credit and Eligibility on a Draft, no Decision section before a decision.

## 2. What was built

| Piece | What |
| --- | --- |
| Application layouts | `Loan Application - Personal / Home / Auto / Business`, each assigned to its record type (Personal also for "no record type"). Sections: Application, Loan Request, Product Details (not Personal), Credit and Eligibility, Documents, Field Verification (Home, Business), Decision, System. Related lists: Documents, Loans, Cases, Approval History, Files, Activity History. Automation-owned fields are read-only. The old all-fields layout was **deleted** |
| Loan layout | Loan, Terms, Disbursement, Repayment (now with Days Past Due and Overdue Bucket); related lists EMI Schedule, Payments, Cases, Open Activities, Activity History |
| Case | `Loan Service Request Layout` for the record type, with **Request Type required**. The temporary section on the standard Case Layout (LAMS-014) was removed |
| Contact | `Borrower Layout` (assigned to everyone): Contact, Address, **Borrower** (PAN required), **KYC**, **Insights**; related lists Loan Applications, Loans, Cases |
| Account | Individual and Business Borrower layouts got Cases and Activity History related lists |
| Compact layouts | `LAMS_Application_Compact` (Name, Borrower, Status, Amount, EMI, Risk Grade) and `LAMS_Loan_Compact` (Name, Borrower, Status, Outstanding Principal, Next Due Date, Overdue Bucket), set as each object's primary |
| Lightning pages | `Loan_Application_Personal/_Home/_Auto/_Business` (**Dynamic Forms**), `Loan_Record_Page`, `Individual_Borrower_Record_Page`, `Business_Borrower_Record_Page` |
| App | `LAMS`: Loan Applications, Loans, Loan Products, Cases, Integration Logs, Reports, Dashboards, Accounts, Contacts; header colour `#0B5CAB`; desktop and phone; the seven pages activated for System Administrator |

## 3. Dynamic Forms, and how the generator builds it

With Dynamic Forms the **Lightning page** holds the fields, not the page layout. Each section is a *Field Section* component, and each section or field can have a **visibility rule**:

| Section or field | Visible when |
| --- | --- |
| Credit and Eligibility, Field Verification | Status ≠ Draft |
| Override Reason | Credit Score Source = Manual Override |
| Decision | Status = Approved OR Rejected OR Offer Accepted OR Offer Declined OR Withdrawn OR Expired |
| Withdrawal Reason | Status = Withdrawn |

In metadata a Dynamic Forms page is a tree of *facets* (named containers):

```
main region → tabset → tab "Details" → facet: Field Sections
                                         └ Field Section "Decision"  (visibilityRule: 1 OR 2 OR … 6)
                                             └ facet: two columns
                                                 └ column facet: field items (Record.Approved_Amount__c, uiBehavior none/readonly/required)
```

Clicking this together four times in App Builder is slow and error-prone. Instead the generator holds **one section list per record type** and writes both the page layout and the Dynamic Forms page from it, so they can't drift apart.

**The page layout still matters** with Dynamic Forms: it owns the related lists (we use the Related tab, not Dynamic Related Lists), the quick actions, the mobile layout, and the record-type check the UI API reports.

## 4. Errors on the way

| Error | Lesson |
| --- | --- |
| `The 'main' region specifies mode 'REPLACE' but a parent region enabling that mode doesn't exist` | `mode` is only for pages that **extend** a parent page. A normal record page leaves it out |
| `Layout must contain an item for required layout field: SuppliedEmail` | Every **Case** layout must include the Web-to-Case fields (Web Name, Email, Phone, Company). They sit read-only in a *Web Information* section |

## 5. Concepts

- **Where assignments live.** Lightning page activation ("App, Record Type and Profile") is stored in the **CustomApplication** (`profileActionOverrides`). Page layout assignments are stored on the **Profile** (`layoutAssignments`). Both are in source: the app file and our partial Admin profile.
- **Read-only on a layout is not security.** Status, Interest Rate, Credit Score and the dates are read-only on the pages because automation sets them. Apex, flows and the API can still write them. Real protection is FLS (LAMS-027) and validation rules (M05).
- **Visibility rules hide, they don't protect.** A hidden field is still in the record and still reachable through reports and the API.
- **Compact layout = highlights panel** (and the hover card and mobile header). The first field is the record title.
- **Record types choose layouts and pages.** Account has one object but two borrower record types, each with its own layout and page. Applications and loans hang off the borrower **Contact**, so they show on the Contact page.

## 6. How it was deployed and verified

```powershell
python <scratchpad>/gen_lams015.py force-app/main/default
sf project deploy start --dry-run --source-dir force-app --target-org Lams          # failed twice (above), then passed
sf project deploy start --source-dir <10 layouts> <2 compactLayouts> <2 object files> force-app/main/default/flexipages force-app/main/default/applications force-app/main/default/profiles --target-org Lams
sf project delete source --metadata "Layout:Loan_Application__c-Loan Application Layout" --target-org Lams --no-prompt
python scripts/checks/check-ui-layouts.py
```

```
BR-05: product fields per application record type
  ok   Personal  shows no product fields; sections: Application, Loan Request, Credit and Eligibility, Documents, Decision, System
  ok   Home      shows ['Field_Verification_Status__c', 'LTV__c', 'Property_Value__c']; … Product Details, … Field Verification …
  ok   Auto      shows ['Dealer_Name__c', 'LTV__c', 'Vehicle_Price__c']
  ok   Business  shows ['Annual_Turnover__c', 'Field_Verification_Status__c', 'GST_Number__c']
Compact layouts (highlights panel)
  ok   Loan_Application__c: ['Name', 'Borrower__c', 'Status__c', 'Amount__c', 'EMI__c', 'Risk_Grade__c']
  ok   Loan__c: ['Name', 'Borrower__c', 'Status__c', 'Outstanding_Principal__c', 'Next_Due_Date__c', 'Overdue_Bucket__c']
LAMS app
  ok   navigation: ['Loan Applications', 'Loans', 'Loan Products', 'Cases', 'Integration Logs', 'Reports', 'Dashboards', 'Accounts', 'Contacts']
  ok   FlexiPage … (all seven exist)
OK: all LAMS-015 UI API checks passed
```

The UI API returns what Lightning renders for the **page layout** of each record type. Dynamic Forms visibility rules are evaluated in the browser, so they are checked by hand (section 7).

## 7. Checks (Done when)

- [x] Home / Auto / Business / Personal show only their own product fields (BR-05), checked with the UI API
- [ ] Draft application hides Credit and Eligibility and Decision; Rejected shows Decision: **hand check in the org**
- [x] The LAMS app shows the navigation items in order
- [x] The highlights panels use the compact layouts
- [ ] Borrower Account pages show their Contacts; the borrower Contact page shows Borrower, KYC, Insights and Loan Applications: **hand check in the org**
- [x] All layouts, compact layouts, FlexiPages and the app are in source; the `force-app` dry run succeeds
- [ ] Screenshots of a Home and an Auto application in `docs/BRD/images/`
- [x] Definition of Done: no Apex classes, so no coverage applies
