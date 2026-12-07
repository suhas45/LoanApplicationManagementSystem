# LAMS-023 · Learning notes: the three LAMS profiles

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [023-profiles-lams-internal-user-lams-borrower.md](../milestones/M04-security/023-profiles-lams-internal-user-lams-borrower.md)

## 1. What this work item was about

Every user has exactly **one profile** and any number of **permission sets**. LAMS keeps the profile minimal and gives it only the jobs that *can't* live anywhere else:

| Only a profile can do this | LAMS uses it for |
| --- | --- |
| Tie the user to a **licence** | Salesforce, Salesforce Platform, Customer Community Login |
| **Page layout** per record type | Personal/Home/Auto/Business each open their own layout |
| **Default record type** | Personal for applications, Individual Borrower for accounts |
| Default app, login hours, IP ranges | LAMS as the default app |

Everything about LAMS **data** (objects and fields) comes from permission sets in LAMS-024. Because nothing is granted twice, "who can see PAN?" has one answer, in one place (AC-14, BR-71).

## 2. What was built

| Profile | Licence | For | Object access on the profile |
| --- | --- | --- | --- |
| LAMS Internal User | Salesforce | Loan Officer 1, Operations Officer 1 | Account, Contact: Read, Create, Edit |
| LAMS Internal Platform User | Salesforce Platform | Credit Manager, Loan Officer 2, Operations Officer 2 | Account, Contact: Read, Create, Edit |
| LAMS Borrower | Customer Community Login | Portal borrowers | Account, Contact: Read. Case: Read, Create |

The standard System Administrator and *Minimum Access - API Only Integrations* profiles stay unchanged. The Integration user arrives in LAMS-068.

**All three profiles:**

- **No LAMS custom objects.** Loan_Application__c, Loan__c and the rest come from permission sets.
- **Contact `PAN__c` and `Monthly_Income__c` hidden.** LAMS-027 opens them only for the roles that need them.
- **The other 7 LAMS Contact fields are Read-only.** KYC status, repayment score and so on; permission sets add Edit (proposed, see §4).
- **Layouts:** each application record type opens its own layout. Account Individual/Business opens its borrower layout, and Contact opens Borrower Layout. The internal profile and the borrower profile also get the Case Loan Service Request layout.
- **Record types:** Loan_Application__c, all 4 with Personal as default. Account: Individual Borrower is the default (Business Borrower is visible to staff only). Case: Loan Service Request (not on the Platform profile, whose licence has no Case).
- **Internal profiles only:** LAMS is the default app, and the LAMS tabs are Default On.

**Removed from the internal profiles:** Run Reports, Export Reports, Create and Customize Reports, the two "Subscribe to…" report and dashboard permissions, API Enabled and Convert Leads. The first five come back through `LAMS_Reports` and Convert Leads through `LAMS_Sales_Access` (LAMS-024).

**Added on top of the base set:** Send Email, Create and Customize List Views, Notifications (approvals and escalations use them), Mass Inline Edit, and Edit Tasks and Events.

Files: `force-app/main/default/profiles/LAMS *.profile-meta.xml` (3) and `scripts/apex/check-profiles.apex`.

## 3. The big lesson: a profile deployed from XML isn't empty

The spec said to clone in Setup and then retrieve. I built the profiles from XML instead, so the repo is the single source and they can be rebuilt in any org. But the starting point of a deployed profile depends on its **licence**:

| New profile, licence | Starts with |
| --- | --- |
| Salesforce | A small base: 11 permissions (Activities, Chatter, Lightning, Help…) and a few read-only service objects |
| Salesforce Platform | Everything **Standard Platform User** has: 42 permissions, including **View Setup**, Apex REST Services and the Setup audit trail, plus about 24 objects with full create/edit/delete (consent objects, Document, PushTopic…) |
| Customer Community Login | Everything **Customer Community Login User** has, including **Contract and Order with full create/edit/delete**, Asset, Work Order and 18 others |

What isn't in the file isn't changed. So the profile files list those extras **explicitly as `false`**. That's why the Platform file is longer than the Salesforce one. After the strip:

```
OBJECT  LAMS Borrower               | Account R, Case RC, Contact R
OBJECT  LAMS Internal Platform User | Account RCE, Contact RCE
OBJECT  LAMS Internal User          | Account RCE, Contact RCE
LAMS Internal User (15 permissions) = LAMS Internal Platform User (14; the licence has no Lightning Console)
```

**The takeaway:** never trust what a profile "probably" has. Query it. `scripts/apex/check-profiles.apex` prints the licence, every object permission (flagging any LAMS object) and the Contact field access.

## 4. Decisions and spec differences

| Topic | Spec said | Done | Why |
| --- | --- | --- | --- |
| Case on LAMS Internal User | Read, Create, Edit on the profile | **None** on the profile; the layout and record type are still assigned | LAMS-024 (v2.3) gives Case through `LAMS_Case_Access`. Keeping it off the profile means it isn't granted twice. Now in BRD §11 |
| Other Contact LAMS fields | Not stated | Read on the profile | Staff who can open a borrower should see the KYC status and score. Permission sets add Edit |
| `Languages__c`, `Level__c` on Contact | – | Left alone (not in source) | Developer Edition sample fields. Naming them would break a deploy to any other org |
| Manage Public List Views | Remove | Nothing to remove | Standard User doesn't have it. The permission's API name doesn't exist either; the deploy said "Unknown user permission" |

## 5. How it was verified

```powershell
sf project deploy start --source-dir "force-app/main/default/profiles/LAMS Internal User.profile-meta.xml" `
  "force-app/main/default/profiles/LAMS Internal Platform User.profile-meta.xml" `
  "force-app/main/default/profiles/LAMS Borrower.profile-meta.xml" --target-org Lams
sf apex run --file scripts/apex/check-profiles.apex --target-org Lams
```

- **Licences:** Borrower → Customer Community Login, Internal Platform → Salesforce Platform, Internal → Salesforce.
- **Contact field access** (all three profiles): `PAN__c=none Monthly_Income__c=none`, with the other 7 read.
- **Layouts** (Tooling `ProfileLayout`): `Loan Application - Auto | Auto`, `- Business | Business`, `- Home | Home`, `- Personal | Personal` and the master record type, on all three profiles.
- **Round trip:** I retrieved the profiles **together with** the objects, layouts, record types, app and tabs into a scratch folder in metadata format. Record type defaults, app default and tab settings all match. The org's full versions are 1,300–1,500 lines each, against our curated 270–540-line files.

Why retrieve to a scratch folder: retrieving into `force-app` would replace the small, curated files with those huge ones.

### Check it in the org

- **Setup → Profiles:** the three LAMS profiles, each with its licence in the *User License* column.
- **Open LAMS Internal User:**
  - Object Settings → Contacts: PAN and Monthly Income are not visible.
  - Object Settings → Loan Applications: no access. That comes in LAMS-024.
  - Page layout assignment: each record type has its own layout.
- **Compare with LAMS Internal Platform User:** System Permissions shows View Setup off.

## 6. Checks (Done when)

- [x] LAMS Internal User (Salesforce), LAMS Internal Platform User (Salesforce Platform) and LAMS Borrower (Customer Community Login) exist and match the tables. The one difference is Case, which follows LAMS-024 (§4)
- [x] On both internal profiles, PAN__c and Monthly_Income__c are not visible, and no LAMS custom object has object permissions
- [x] Each application record type opens its own layout for a LAMS Internal User
- [x] The three profile files are in `force-app/main/default/profiles/` and deploy cleanly
- [x] Definition of Done: no code. The check script is committed
