# LAMS-016 · Learning notes: seed data plans for products, checklists and demo borrowers

**Date:** 2026-12-07 · **Milestone:** M02 – Data model · **Spec:** [016-seed-data-plans-4-products-checklists-demo.md](../milestones/M02-data-model/016-seed-data-plans-4-products-checklists-demo.md)

## 1. What this work item was about

Every later milestone needs the **same test data**: the four products from BRD §5, their document checklists, and borrowers built to trigger each mock scenario from LAMS-006. This item puts that data in files, so any org can be loaded with two commands:

```powershell
sf data import tree --plan data/products-plan.json --target-org Lams
powershell -File scripts/load-borrowers.ps1 Lams
```

## 2. What was built

```
data/
├── products-plan.json         Loan_Product__c, then Product_Document__c
├── Loan_Product__c.json       PL, HL, AL, BL  (referenceId = product code)
├── Product_Document__c.json   21 rows, Loan_Product__c = "@PL" … (PL 5, HL 6, AL 5, BL 5)
├── borrowers-plan.json        Account, then Contact
├── Account.json               7 Accounts, RecordTypeId = RT_INDIVIDUAL_BORROWER / RT_BUSINESS_BORROWER placeholders
└── Contact.json               7 Contacts, AccountId = "@ACC1" …, PAN and the LAMS-008 borrower fields
scripts/load-borrowers.ps1     fills in the record type Ids → data/.tmp/ (git-ignored) → import
scripts/apex/check-seed-ac09.apex   AC-09 on the seed data
```

**The demo borrowers and what they're for.** The 9th character of the PAN drives the mocks:

| Borrower | PAN | 9th char | Scenario |
| --- | --- | --- | --- |
| Aarav Sharma | AAAPS100**1**A | 1 | PL happy path, AC-01, AC-09 |
| Priya Nair | AAAPN100**2**B | 2 | Home loan ₹60 lakh, Hindi emails |
| Rohan Mehta | AAAPM100**3**C | 3 | Auto loan, LTV, dealer payout |
| Iyer Traders / Kavya Iyer | AAAPI100**4**D | 4 | Small-Business loan (the only Business Borrower Account) |
| Arjun Rao | AAAPR100**7**G | 7 | KYC Rejected → Fail |
| Neha Gupta | AAAPG100**8**F | 8 | Bureau 685 → Refer |
| Vikram Singh | AAAPS100**9**E | 9 | Bureau 503 → retries → manual override |

## 3. How `sf data import tree` works

- A **plan** lists the objects in order. Each file has records with a `referenceId`.
- A child points to a parent with `"@referenceId"`: `"Loan_Product__c": "@PL"`. The CLI inserts the parents, remembers their new Ids, and substitutes them into the children.
- It **only inserts**. There's no upsert. Run it twice and unique fields stop it: the second products load failed with `DUPLICATE_VALUE` on all four Product Codes, and the product count stayed 4.
- **Record type Ids can't be referenced by name**, and they differ per org. So the files hold placeholders, and the load script looks up the real Ids (`SELECT Id, DeveloperName FROM RecordType …`) and writes filled-in copies to `data/.tmp/`.

## 4. What we found by testing (and fixed)

**A failed import is not all-or-nothing across plan steps.** I ran the borrower load a second time to see the guard work. The Contacts were rejected, but the **7 Accounts were inserted anyway**, empty. Each plan step is its own insert, so step 1 had already committed when step 2 failed.

The 7 empty Accounts were deleted. The script now **checks the demo PANs first** and stops before inserting anything:

```
7 demo borrower(s) already in Lams. Nothing loaded. To reload, delete the demo Accounts first …
```

**The duplicate rule answers before the unique index.** The Contacts were blocked with `DUPLICATES_DETECTED` and our LAMS-008 message ("A borrower with this PAN already exists…"), not `DUPLICATE_VALUE`. The duplicate rule runs before the database's unique check. Code that creates borrowers (the partner API, LAMS-069) must handle both.

**Windows PowerShell and `$ErrorActionPreference = 'Stop'`.** With `Stop`, the CLI's harmless "update available" warning on stderr aborted the script. The script checks results explicitly instead. It also writes the `.tmp` copies as UTF-8 **without** a BOM.

## 5. Other concepts

- **Percent fields through the API take whole numbers:** `"Interest_Rate__c": 14` is 14%. Formulas see 0.14 (LAMS-011).
- **Seed data is data, not metadata.** A deploy never brings it; each new org runs these commands (the README gets them in LAMS-092).
- **One Account per borrower** (Individual Borrower record type), named after the person. This avoids one huge shared Account (data skew), and the Contact inherits its sharing from its own Account (LAMS-026).

## 6. How it was verified

```
Products: 4 active; checklist rows PL 5, HL 6, AL 5, BL 5
Accounts: Individual_Borrower 6, Business_Borrower 1; 7 Contacts with the PANs above, KYC Pending, Priya Hindi
Second products load: DUPLICATE_VALUE ×4, still 4 products
Second borrower load: stopped by the PAN check, still 7 Accounts
AC-09: LA-000041 for Aarav Sharma, PL at 14.00%: EMI = Rs 8,979 (expected 8,979), EMI-to-income 11.22%, status Draft
```

## 7. Checks (Done when)

- [x] `data/` holds the six files, the load script exists and both loads succeeded on `Lams`
- [x] 4 active products; checklist counts PL 5, HL 6, AL 5, BL 5
- [x] 6 Individual Borrower Accounts and 1 Business Borrower Account (Iyer Traders), each with one Contact and its PAN
- [x] A second products load fails on the unique Product_Code__c
- [x] AC-09 on the seed data: EMI ₹8,979 (M02 exit criterion). Checked in Apex with rollback; you can also create it by hand in the LAMS app
- [x] Definition of Done: no Apex classes, so no coverage applies
