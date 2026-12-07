# M02 – Data model

≈ 13h · 11 work items · Starts after: [M01 – Org and repo](../M01-org-and-repo/README.md)

**Goal:** Every object and field in BRD §10 exists, with record types, layouts, the LAMS app and seed data for the four products.

**Exit criteria:** seed data loads; AC-09 EMI checks by hand on a record (₹8,979).

**Order inside this milestone:** LAMS-094 first (Account record types and Contact sharing come before any Account data), then LAMS-007 onwards.

## Work items

Tick items here; the linked file says what to build.

- [x] [LAMS-094](094-account-record-types-individual-and-business-borrower.md) · Account record types Individual Borrower and Business Borrower (no Person Accounts) · `S` — done 2026-11-30
- [x] [LAMS-007](007-loan-product-c-product-document-c.md) · Loan_Product__c + Product_Document__c · `M` — done 2026-11-30
- [x] [LAMS-008](008-contact-custom-fields-pan-duplicate-rule.md) · Contact custom fields + PAN Duplicate Rule · `S` — done 2026-12-07
- [x] [LAMS-009](009-loan-application-c-fields-4-record-types.md) · Loan_Application__c fields, 4 record types, picklists · `L` — done 2026-12-07
- [x] [LAMS-010](010-application-document-c-roll-ups-docs-complete-c.md) · Application_Document__c, roll-ups, Docs_Complete__c · `M` — done 2026-12-07
- [x] [LAMS-011](011-formulas-risk-grade-emi-emi-to-income-ltv.md) · Formulas: Risk_Grade, EMI, EMI_To_Income, LTV · `M` — done 2026-12-07 (AC-09 ₹8,979 checked)
- [x] [LAMS-012](012-loan-c-with-application-key-c-encrypted-payout.md) · Loan__c with Application_Key__c, encrypted Payout_Account__c · `M` — done 2026-12-07
- [x] [LAMS-013](013-emi-instalment-c-payment-c-loan-roll-ups-and.md) · EMI_Instalment__c, Payment__c, loan roll-ups and formulas · `M` — done 2026-12-07
- [x] [LAMS-014](014-case-record-type-fields-integration-log-c-loan.md) · Case record type + fields, Integration_Log__c, Loan_Event__e, CDC · `M` — done 2026-12-07
- [ ] [LAMS-015](015-page-layouts-lightning-record-pages-dynamic.md) · Page layouts, Lightning record pages (Dynamic Forms), LAMS app, tabs · `L`
- [x] [LAMS-016](016-seed-data-plans-4-products-checklists-demo.md) · Seed data plans: 4 products, checklists, demo borrowers · `S` — done 2026-12-07 (AC-09 ₹8,979 on seed data)

## Milestone exit checklist

- [ ] All work items above ticked
- [ ] Exit criteria demoed: seed data loads; AC-09 EMI checks by hand on a record (₹8,979).
- [ ] Deploys cleanly from source to the org
- [ ] Devlog entry written in [DEVLOG.md](../DEVLOG.md)
- [ ] BRD updated if the design changed

## Parking lot

_Bugs and ideas found during this milestone. Add them here; don't fix them in the current branch._

- **18 sample roles already exist** (CEO, CFO, sales and support teams; Developer Edition sample data), found in the LAMS-094 pre-checks. They don't affect Contact sharing (Controlled by Parent ignores a role's Contact access). LAMS-022 should delete or replace them when it builds the LAMS role hierarchy.
- **`Admin.profile-meta.xml` in source is partial** (LAMS-094): it holds only the Account record type visibilities and layout assignments. A profile deploy changes only the elements in the file. Never replace it with a full profile retrieve, which would pull in thousands of lines. LAMS-023 adds its profiles the same way.
- ~~Two user-made records in the org: Account *Conscendo* and Case *interview*~~ deleted on request, 2026-11-30. The org now has no Accounts or Cases.
- **Admin access to LAMS objects lives in the partial `Admin.profile-meta.xml`** (from LAMS-007). Fields deployed through the Metadata API get no FLS, so each new object item adds its optional fields there until the M04 permission sets exist (LAMS-024).
- **`Standard_Contact_Duplicate_Rule` is in source** (LAMS-008), only to hold its sort order at 2 so the PAN rule runs first. Leave its behaviour alone; if a later item adds a Contact duplicate rule, give it sort order 3.
- **Duplicate-rule alert and PAN-format messages are hardcoded text** (LAMS-008). Move them to custom labels in LAMS-021.
- **Picklist defaults are applied on save, not in memory** (LAMS-009, corrected in LAMS-010). A plain Apex insert does get Status Draft and Channel Branch, but `app.Status__c` is `null` until the record is saved. Code that reads it before insert (LAMS-035, LAMS-069) must set it or use `SObjectType.newSObject(recordTypeId, true)`.
- **Purpose per record type is a UI filter only** (LAMS-009). The API can save a Home purpose on a Personal application. Add a validation rule in M05 if the partner API (LAMS-069) should be held to it.
- ~~**The temporary all-fields layout `Loan Application Layout`**~~ (LAMS-009). Replaced and deleted in LAMS-015.
- **Hardcoded message** "Choose an active loan product." on the product lookup filter (LAMS-009). Custom labels can't be used in lookup filter messages, so keep it short and plain.
- **`EMI__c` uses `EXP(n * LN(1 + r))`, not `^`** (LAMS-011). The `^` operator fails ("Out of range argument to POWER()") when the exponent is a field. The spec file still shows `^`; the deployed formula is the source of truth. LAMS-034 (calculator LWC) and LAMS-055 (EMI schedule) must match it on the worked values: 8,979 / 7,183 / 10,000 / 53,984.
- **The payout account is masked in Apex too** (LAMS-012). Anonymous Apex run by the admin, who has no View Encrypted Data, read `XXXXXXXX9012`. PayoutService (LAMS-056) must run as a user with the permission (Operations, LAMS-027) and its test must check that the full number reaches the callout. `scripts/apex/check-loan.apex` assumes the running user does **not** have it.
- **Loan__c is Public Read/Write for now** (LAMS-012). LAMS-026 makes it Private and LAMS-054 adds the `Assigned_Officer` sharing reason.
- **Loan__c.Interest_Rate__c is Percent(5,2), not the spec's (3,2)** (LAMS-012). (3,2) allows at most 9.99%. The spec file is corrected.
- **The Contact layout is now in source** (LAMS-012, for the Loans related list). It still has no Loan Applications related list; LAMS-015 builds the real layouts.
- **`EMI_Instalment__c.Late_Fee_Charges__c` is not built yet** (LAMS-013). BRD §10.6 lists it, but LAMS-059 adds it with the overdue batch that uses it.
- **The worked example's late fee is 179.58; LAMS-059 rounds fees to Rs 1 (180)** (LAMS-013). The LAMS-013 check types the fee in, so it only proves the roll-up maths, not the fee rule.
- **No tabs for EMI Instalment and Payment** (LAMS-013). They are reached through the Loan's related lists; reports cover the rest.
- ~~**The standard Case Layout carries the Loan Service Request fields for now**~~ (LAMS-014). Done in LAMS-015: own layout, section removed from Case Layout. The record type uses it, and Request Type is optional there. LAMS-015 gives the record type its own layout with Request Type required.
- **Case Origin now has Portal and Agent org-wide** (LAMS-014). Standard value sets are shared by every Case; the Loan Service Request record type shows only Portal, Agent and Phone.
- **Loan_Event__e.Event_Type__c is free text** (LAMS-014). The seven values live in LoanEventPublisher (LAMS-036); nothing stops a typo, so publish only through that class.
- **Apex `==` on strings ignores case** (LAMS-014). `'abc' == 'ABC'` is true. Use `.equals()` where case matters (the check script's label tripped on this).
- **LAMS-015 is built and deployed but not ticked**: the Dynamic Forms visibility rules, the borrower pages and the screenshots need a hand check in the org.
- **Status is read-only on the application pages** (LAMS-015, proposed by the spec). An admin can't change it by hand any more; flows (M06) will. To test the Decision section now, set Status from Apex or the API.
- **`Contact-Contact Layout` is unassigned** (LAMS-015). Everyone uses `Contact-Borrower Layout`; the old one stays in source but nothing points to it.
- **Lightning pages are activated for desktop only** (LAMS-015). Phone falls back to the page layouts, which carry the same sections but no visibility rules.
- **Seed data is loaded in `Lams`** (LAMS-016): 4 products, 21 checklist rows, 7 borrower Accounts and Contacts. Reload = delete the demo Accounts and products first; both loads refuse to run twice.
- **Import tree is not all-or-nothing across plan steps** (LAMS-016). A second borrower load inserted 7 Accounts and then failed on the Contacts (PAN duplicate rule). `load-borrowers.ps1` now checks the PANs first. Remember this for any multi-step plan.
- **The PAN duplicate rule fires before the unique index** (LAMS-016): the API error is `DUPLICATES_DETECTED` with our message, not `DUPLICATE_VALUE`. Partner API code (LAMS-069) must handle both.
