# LAMS-024 · Learning notes: permission sets and custom permissions

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [024-8-permission-sets-3-custom-permissions.md](../milestones/M04-security/024-8-permission-sets-3-custom-permissions.md)

## 1. What this work item was about

LAMS-023 left the profiles almost empty. This item adds the access, job by job, as **permission sets**. A user gets one profile plus the sets for their job (bundled into groups in LAMS-025). Least privilege then means one thing: each set grants exactly what its job needs and nothing more (NFR-06).

**Custom permissions** are named switches with no built-in meaning. Code and flows check them. For example, the Override Credit Score flow asks "does this user have `LAMS_Override_Credit_Check`?" (`$Permission.LAMS_Override_Credit_Check` in a flow, `FeatureManagement.checkPermission('…')` in Apex).

## 2. What was built

**3 custom permissions** (`force-app/main/default/customPermissions/`):

| Custom permission | Held by | Gate for |
| --- | --- | --- |
| LAMS_Override_Credit_Check | LAMS_Credit | Manual credit score (BR-15, LAMS-044) |
| LAMS_Waive_Late_Fee | LAMS_Credit | Late fee waiver (BR-51, LAMS-060) |
| LAMS_Manage_Settings | LAMS_Policy_Admin | The settings screen (BR-74, LAMS-030) |

**10 permission sets** (`force-app/main/default/permissionsets/`):

| Set | Objects (R C E D, +VA = View All) | Highlights |
| --- | --- | --- |
| LAMS_Loan_Officer | Application RCE, App Document RCE, Product R, Product Doc R, Loan R | Edits capture fields and document verification; PAN and income RE; 4 record types; LAMS app |
| LAMS_Credit | Application RE, Product RCE, Product Doc RCED, EMI RE, others R | Decision and override fields; PAN and income R; 2 custom permissions |
| LAMS_Policy_Admin | Integration Log R+VA, Campaign RCE | LAMS_Manage_Settings |
| LAMS_Operations | Application RE, Loan RE, Payment RCE, EMI R, Product R | **View Encrypted Data**; Payout_Account RE; **no** PAN, income, score or the derived fields |
| LAMS_Borrower_Portal | Application RCE, App Document RCE, Loan, EMI, Payment, Products R, Case RC | Licence *Customer Community Login*; internal working fields hidden |
| LAMS_Reports | – | Run Reports, Create and Customize Reports; **not** Export |
| LAMS_Agentforce_User | – | Empty shell for LAMS-086 |
| LAMS_Integration | Application RCE+VA, Loan R+VA, Payment RCE, Log RCE, Account and Contact RCE | API Enabled, **API Only User** |
| LAMS_Sales_Access | Lead RCE, Campaign R, Account and Contact RCE | Convert Leads, Edit Tasks; full-licence users only |
| LAMS_Case_Access | Case RCE | Loan Service Request record type; full-licence users only |

**Field access rule:** on every object a set can read, it reads every field, minus the sensitive ones. It can edit only the fields listed in the spec. Required and master-detail fields have no FLS row, because they're always accessible. Formula and roll-up fields can only be Read.

**The LAMS-027 matrix was built here as well**, because the 024 edit table already named PAN, income and score:

| Field | Loan Officer | Credit | Operations | Portal | Integration |
| --- | --- | --- | --- | --- | --- |
| Contact.PAN__c | RE | R | – | R | RE |
| Contact.Monthly_Income__c | RE | R | – | RE | RE |
| Credit_Score__c | R | RE | – | – | – |
| Risk_Grade__c, EMI_To_Income__c, Eligibility_Notes__c | R | R | – | – | – |
| Loan__c.Payout_Account__c | – | – | RE | – | – |

**Why hide the derived fields:** a formula ignores the FLS of the fields it reads. `EMI_To_Income__c` reveals income, and `Risk_Grade__c` reveals the score band. If Operations could see them, hiding PAN, income and score would be pointless (BR-71).

## 3. How the sets were built

All 13 files come from one Python generator (in the session scratchpad, not committed). It reads the field definitions from `force-app/.../objects/*/fields` to know which fields are required, formula or master-detail, and **fails if the spec names a field that doesn't exist**. Writing 600+ FLS rows by hand, or clicking them in Setup, is where mistakes creep in.

## 4. Things the deploy taught me

| Deploy error | Lesson |
| --- | --- |
| `Permission ConvertLeads depends on permission(s): EditTask` | Permission dependencies are checked **within one permission set**. It doesn't matter that the profile already has Edit Tasks |
| `Convert Leads depends on: Create Account, Create Contact, Edit Account, Edit Contact, Read Account, Read Contact` | Same rule. Note that **Opportunity is not required**, which confirms LAMS can convert leads without opportunities (BR-87) |
| The retrieved object entries had `<viewAllFields>false</viewAllFields>` | A newer element (API 6x) the org always returns. Added to the generator so source and org match exactly |

## 5. Decisions and spec differences

| Topic | Spec said | Built | Why |
| --- | --- | --- | --- |
| LAMS_Sales_Access | Lead RCE, Campaign R, Convert Leads | + Account and Contact RCE, Edit Tasks | Required by Convert Leads in the same set. Harmless: the profile already grants them |
| LAMS_Case_Access | Case R E | Case **R C E** | BRD §11 says create/read/edit; Operations log service requests |
| LAMS_Integration | Application R C E | + **View All** | BRD §11 v2.1: the GET status API must find applications after they're reassigned |
| Portal fields | "Read every other field" | Hides AI_Summary, Decision_Comments, Override_Reason, Credit_Score_Source, Eligibility_Result and Run_Date, External_Reference, Partner_Name, Field_Verification_Status | Internal working notes shouldn't reach the borrower (proposed; in BRD §11) |
| Case fields | Not listed | Request_Type, Loan, Loan_Application editable; Prepayment_Quote_Amount read | The quote is set by the quote flow, not typed |

The BRD, the 024 spec and the 027 spec are updated to match.

## 6. How it was verified

**1. Deploy:** the dry run and the real deploy both succeeded.

**2. Rules check** (`scripts/apex/check-permission-sets.apex`): **23/23 PASS**. It queries the org's permission metadata (PermissionSet, ObjectPermissions, FieldPermissions, SetupEntityAccess) and checks every "only X has Y" rule:

```
PASS LAMS_Override_Credit_Check held by -> (LAMS_Credit)
PASS View Encrypted Data -> (LAMS_Operations)
PASS View All on Loan__c -> (LAMS_Integration)
PASS Case access -> (LAMS_Borrower_Portal, LAMS_Case_Access)
PASS Lead/Campaign/Case/Opportunity in the Platform-safe sets -> ()
PASS Contact.PAN__c -> LAMS_Borrower_Portal=R LAMS_Credit=R LAMS_Integration=RE LAMS_Loan_Officer=RE
PASS Loan__c.Payout_Account__c -> LAMS_Operations=RE
…
```

**3. Round trip:** I retrieved the sets **together with** their objects, record types, app and tabs into a scratch folder, then compared every entry with source. The result was **0 differences** across 501 entries, and the 3 custom permissions were identical.

### Check it in the org

- **Setup → Permission Sets → LAMS Operations:**
  - Object Settings → Contacts: PAN and Monthly Income show no access.
  - System Permissions: View Encrypted Data is on.
- **Setup → Custom Permissions → Override Credit Check:** *Permission Sets with this Custom Permission* lists only LAMS Credit.
- **Setup → Permission Sets → LAMS Borrower Portal:** License = Customer Community Login.

Nobody is assigned any of these sets yet. Groups come in LAMS-025 and users in LAMS-029.

## 7. Checks (Done when)

- [x] 3 custom permissions and 10 permission sets exist with the spec's API names, in `customPermissions/` and `permissionsets/`
- [x] Only LAMS_Credit holds Override Credit Check and Waive Late Fee; only LAMS_Policy_Admin holds Manage Settings
- [x] Only LAMS_Operations has View Encrypted Data; only LAMS_Policy_Admin has View All on Integration_Log__c; only LAMS_Integration has View All on Loan__c
- [x] LAMS_Operations has no access to PAN__c, Monthly_Income__c or Credit_Score__c
- [x] Only LAMS_Sales_Access has Lead create/edit, Convert Leads and Campaign read (besides Policy_Admin's Campaign RCE); only LAMS_Policy_Admin has Campaign create/edit; only LAMS_Case_Access and LAMS_Borrower_Portal have Case
- [x] LAMS_Loan_Officer, LAMS_Credit and LAMS_Operations contain no Lead, Campaign or Case permission. The real assignment test to a Platform user comes in LAMS-029
- [x] The `--dry-run` deploy succeeds
- [x] Definition of Done: no Apex class; the check script is committed
