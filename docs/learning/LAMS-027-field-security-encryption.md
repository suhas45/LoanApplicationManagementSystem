# LAMS-027 · Learning notes: field-level security, encryption and LamsFieldSecurityTest

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [027-fls-pan-income-score-view-encrypted-data.md](../milestones/M04-security/027-fls-pan-income-score-view-encrypted-data.md)

## 1. What this work item was about

BR-71: Operations must never see a borrower's PAN, income or credit score. BR-72: the payout account number is encrypted and shown in full only to Operations, who need it to disburse. AC-14 is the acceptance test: log in as an Operations Officer and look everywhere.

The field access itself was **already built in LAMS-024**, because the 024 tables named these fields. This item adds the proof:
- confirm the encryption mask settings
- write `LamsFieldSecurityTest`, which tests the security model as real LAMS users
- the manual AC-14 login check, which waits for the LAMS-029 users

## 2. The matrix being tested

| Field | Loan Officer | Credit | Operations | Portal | Integration |
| --- | --- | --- | --- | --- | --- |
| Contact.PAN__c | RE | R | **–** | R | RE |
| Contact.Monthly_Income__c | RE | R | **–** | RE | RE |
| Credit_Score__c | R | RE | **–** | – | – |
| Risk_Grade__c, EMI_To_Income__c, Eligibility_Notes__c | R | R | **–** | – | – |
| Loan__c.Payout_Account__c | – | – | **RE** | – | – |

**Why hide the derived fields too:** a formula field ignores the FLS of the fields it reads. `EMI_To_Income__c` would reveal income and `Risk_Grade__c` the score band, so BR-71 would leak.

**Encryption:** `Payout_Account__c` is Text (Encrypted), mask type *Last Four Characters Clear*, mask character *X*. Checked in the field file; it was set right in LAMS-012.

## 3. LamsFieldSecurityTest

File: `force-app/main/default/classes/LamsFieldSecurityTest.cls`

**Setup** builds two real LAMS users:

| User | Profile | Role | Permission set group |
| --- | --- | --- | --- |
| Ops | LAMS Internal User | Operations Officer | LAMS_Operations_Group |
| Officer | LAMS Internal User | Loan Officer | LAMS_Loan_Officer_Group |

It also creates a borrower (Account + Contact with PAN and income), a product, a Draft application with a credit score, and a Loan with payout account `123456789012`.

| Test | Proves |
| --- | --- |
| `operationsCannotReadSensitiveFields` | As Ops, all 6 sensitive fields have `isAccessible() == false`, Payout_Account__c is accessible, and `SELECT PAN__c FROM Contact WITH USER_MODE` throws `QueryException` |
| `loanOfficerCanReadSensitiveFields` | As Officer, all 6 are readable, PAN is editable, Credit_Score is **not** editable (only Credit overrides, BR-15), and Payout_Account__c is hidden |
| `onlyOperationsViewsEncrypted` | Of all LAMS permission sets, only LAMS_Operations has View Encrypted Data |
| `payoutAccountMaskedWithoutViewEncryptedData` | The same loan read by **Ops** gives `123456789012`; by **Officer**, the query fails because the field is hidden; by the **admin** (field visible, no View Encrypted Data), it gives `XXXXXXXX9012` |
| `operationsCannotSeeDraftApplications` | Private OWD: as Ops, a Draft application they don't own returns 0 rows |

Result: **5/5 pass**. `FeatureToggleTest` still passes too, for **16/16**.

### Techniques used

- **Groups in tests:** insert a `PermissionSetAssignment` with `PermissionSetGroupId`, then call `Test.calculatePermissionSetGroup(groupId)` before `System.runAs`. Group permissions are calculated asynchronously, and in a test they don't exist until you force it.
- **Mixed DML:** users and permission set assignments are *setup* objects, and Account, Contact and Loan are not. The setup objects are created inside `System.runAs(new User(Id = UserInfo.getUserId()))`.
- **`Schema…getDescribe().isAccessible()`** answers "can the *running* user see this field?", so inside `System.runAs` it reflects the test user.
- **`WITH USER_MODE`** makes a SOQL query enforce the running user's FLS and sharing. A hidden field in the SELECT throws a `QueryException`.

## 4. What the failures taught me

| Failure | Lesson |
| --- | --- |
| `Product Code: data value too large: TSTPL (max length=2)` | Read field lengths before writing test data. Test data never sees org data, so reusing a code like `ZZ` is safe |
| `List has no rows` when Ops read the Loan | **`System.runAs` enforces record sharing, even in a `without sharing` class.** Loan__c is Private and owned by the admin. Fixed by inserting a manual `Loan__Share` for each test user, the same kind of share LAMS-054 will create in Apex |
| As the Loan Officer: `No such column 'Payout_Account__c'` | A plain query (not USER_MODE) still refused a field the user has no access to. That's stronger than masking, and now part of the test. The masked value is shown with the admin, who can see the field but can't decrypt it |
| `An Approved application is shared with Operations: Expected 1, Actual 0` | **Criteria-rule shares don't exist inside an Apex test.** They're written after commit, and a test never commits. The same thing happened in anonymous Apex with a rollback (LAMS-026). That half of the rule is checked on committed data with `scripts/apex/check-sharing.apex` and by logging in |

## 5. How it was deployed and verified

```powershell
sf project deploy start --source-dir force-app/main/default/classes/LamsFieldSecurityTest.cls --target-org Lams
sf apex run test --class-names FeatureToggleTest LamsFieldSecurityTest --result-format human --wait 10 --target-org Lams
```

```
Tests Ran 16 · Pass Rate 100%
```

I also checked that the admin really lacks View Encrypted Data (0 matching permission set assignments), so the mask assertion runs rather than being skipped by its guard.

### Still to do: AC-14 by hand (after LAMS-029)

1. Setup → Login Access Policies → *Administrators Can Log in as Any User*: on.
2. Setup → Users → Operations Officer → **Login**.
3. Check that PAN, Monthly Income and Credit Score are absent from:
   - the Contact and Loan Application record pages
   - any list view column (try adding them: they aren't offered)
   - Reports → New Report → field list
   - global search results for a known PAN
4. On a loan, Payout Account shows the full number. As the admin it shows `XXXXXXXX…`.

## 6. Checks (Done when)

- [ ] AC-14 as a logged-in Operations Officer. *Waits for the LAMS-029 users; the field access is proven by the tests*
- [x] The derived fields (Risk_Grade, EMI_To_Income, Eligibility_Notes) are hidden from Operations
- [x] Masking works: Operations see the full number, and a user without View Encrypted Data sees `XXXXXXXX9012`. *(Loan Officers can't see the field at all, which is stricter than the spec's wording)*
- [x] `LamsFieldSecurityTest` passes (5/5)
- [x] Definition of Done: test class only, so there's no production class to cover. The tests run as real users with the real profile, role and group
