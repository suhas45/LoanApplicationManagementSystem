# LAMS-029 · Learning notes: demo users and permission set group assignments

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [029-test-users-and-group-assignments.md](../milestones/M04-security/029-test-users-and-group-assignments.md)

## 1. What this work item was about

Everything built in M04 so far defines **who may do what**: roles, profiles, permission sets, groups, sharing and field security. None of it can be shown until there are real users to hold it. This item creates the §19 demo cast and gives each one the right licence, role, profile and assignments. From now on every security rule can be proven by logging in as the person it applies to.

**Why not just test as the admin?** System Administrator has *View All Data* and *Modify All Data*, which skip sharing and most field limits. A check run as the admin proves nothing about security.

## 2. The cast

| User | Username | Licence | Role | Profile | Assignments |
| --- | --- | --- | --- | --- | --- |
| You (admin), acting as Credit Head | (existing) | Salesforce | Credit Head | System Administrator | LAMS_Credit_Head_Group + LAMS_Case_Access; **Marketing User** on |
| Priya Sharma, Loan Officer 1 | psharma@lams-ssv.demo | Salesforce | Loan Officer | LAMS Internal User | LAMS_Loan_Officer_Group + LAMS_Sales_Access |
| Suresh Iyer, Operations Officer 1 | siyer@lams-ssv.demo | Salesforce | Operations Officer | LAMS Internal User | LAMS_Operations_Group + LAMS_Case_Access |
| Anita Desai, Credit Manager | adesai@lams-ssv.demo | Salesforce Platform | Credit Manager | LAMS Internal Platform User | LAMS_Credit_Manager_Group |
| Rahul Verma, Loan Officer 2 | rverma@lams-ssv.demo | Salesforce Platform | Loan Officer | LAMS Internal Platform User | LAMS_Loan_Officer_Group |
| Meera Nair, Operations Officer 2 | mnair@lams-ssv.demo | Salesforce Platform | Operations Officer | LAMS Internal Platform User | LAMS_Operations_Group |
| Aarav Sharma, Borrower 1 | asharma@lams-ssv.demo | Customer Community Login | – | LAMS Borrower | LAMS_Borrower_Portal (English) |
| Priya Nair, Borrower 2 | pnair@lams-ssv.demo | Customer Community Login | – | LAMS Borrower | LAMS_Borrower_Portal (**Hindi**) |

Priya and Rahul report to Anita (the User **Manager** field). The two borrower Accounts are now owned by Priya.

Nothing was trimmed: the licence plan fitted. Full Salesforce licences are now **4 of 4** used and Platform 3 of 6.

## 3. What was built

| File | What it does |
| --- | --- |
| `scripts/apex/create-test-users.apex` | Looks up profiles, roles, groups and sets **by name**. Inserts the 5 staff and 2 portal users with no welcome email. Sets the admin's role and Marketing User. Inserts the 11 assignments. Skips anything that already exists |
| `scripts/apex/set-borrower-account-owner.apex` | Moves the borrower Accounts to Priya and makes sure Borrower 2 prefers Hindi. This is a separate run because of mixed DML (§4) |
| `scripts/apex/check-test-users.apex` | Read only. Checks 44 expectations per **real user**: object access, field access, record access and language |

**Every user's Email is the running admin's email** (`UserInfo.getUserEmail()`), so notifications for all demo users reach your inbox and no address is stored in the repo.

## 4. Key ideas

**Licence-bound sets are assigned directly, never through a group.** A permission set group is assigned as one unit. If LAMS_Sales_Access (Lead) were in the Loan Officer group, the group couldn't be given to Rahul, who has a Platform licence with no Lead object. The script also guards it: it reads `Profile.UserLicense.Name` and skips Sales and Case access for anyone not on `Salesforce`.

**A group is assigned with `PermissionSetGroupId`, not `PermissionSetId`.** `sf org assign permset` can't assign groups. The `PermissionSetAssignment` row for a group points to the group's own calculated permission set (the one with muting applied). That's why the check query shows the group's name in both columns.

**Mixed DML.** User and PermissionSetAssignment are *setup* objects; Account and Contact are not. One transaction can't change both kinds, in either order. Hence two scripts: users first, then the Account owner change, because Priya must exist before she can own anything.

**Portal users need an Account owner with a role.** Salesforce builds the portal role ("Aarav Sharma Customer User") under the Account owner's role. The Accounts were owned by the admin (Credit Head), so the portal users could be created. Afterwards they moved to Priya as the spec asks.

**Users can't be deleted**, only deactivated or frozen, and a username, once used, can never be used again in any org. That's why the suffix `@lams-ssv.demo` was picked once and kept.

**A login-based licence counts logins, not users.** Customer Community Login shows 0 used even with 2 portal users. It counts logins per month.

## 5. How it was verified

**1. The spec's queries:** 7 users active with the right profile, licence, role and manager; 11 assignments. LAMS_Sales_Access is held only by Priya and LAMS_Case_Access only by Suresh and the admin, all on the Salesforce licence. The admin has the Credit Head role and Marketing User. Both borrower Accounts are owned by Priya Sharma.

**2. Safe to re-run:** running `create-test-users.apex` a second time skipped all 7 users and 11 assignments.

**3. Per-user checks** (`check-test-users.apex`), **ALL PASS 44/44**. Highlights:

| Check | Result |
| --- | --- |
| Priya: Lead create/edit; Campaign read but not create/edit | PASS |
| Anita, Rahul, Meera: no Lead, Campaign or Case access at all | PASS (so no tabs) |
| Suresh and Meera: PAN, income, credit score **not** readable; payout account readable | PASS (BR-71, BR-72) |
| Loan Officers and Anita: PAN, income, score readable; payout account not | PASS |
| Suresh and Meera on the admin's Draft LA-000042 | no read (Private OWD) |
| Suresh and Meera on Priya's **Approved** LA-000048 | read, no edit (criteria rule) |
| Anita on Priya's application | read **and edit**, through the role hierarchy |
| Rahul on Priya's application | **no** read. The same role doesn't share sideways |
| Admin on a product: edit; Anita on a product: read only | PASS (owner rule + muting) |
| Borrower 2's language | `hi` |

`UserRecordAccess` answers "what can **this** user do with **this** record" for any user, calculated by the platform from OWD, roles and sharing. It's the closest thing to logging in that a script can do. Effective object and field access is the union of every `PermissionSetAssignment` the user holds: the profile's, each group's calculated set and the direct sets.

**4. Regression:** `LamsFieldSecurityTest` and `FeatureToggleTest` still pass, 16/16, after the full licences ran out.

LA-000042 was only read, never changed. **LA-000048** is a temporary Approved application owned by Priya, kept for the login walk-through below. Delete it afterwards.

### Login walk-through (UI, still to do)

1. **Setup → Login Access Policies:** turn on *Administrators Can Log in as Any User*, then **Save**.
2. **Setup → Users** → click a name → **Login**. Use **Log out** (top right) to return to the admin.

| Log in as | Check |
| --- | --- |
| Priya Sharma | The LAMS app opens; she can create a Draft application and a **Lead**; she can open a Campaign but has no Edit |
| Anita Desai | Open any Loan Product: no **Edit** button. No Leads, Campaigns or Cases tab |
| Rahul Verma, Meera Nair | No Leads, Campaigns or Cases tab |
| **Suresh Iyer (AC-14)** | LA-000042 can't be found. LA-000048 opens read-only. PAN, Monthly Income and Credit Score are absent from the Contact and application pages, list view column pickers, the report builder field list and global search for a PAN. On a Loan, Payout Account shows in full. In LA-000048's History list there are no Credit Score rows |
| Admin | A Loan Product has **Edit**; **Campaigns → New** works (Marketing User) |

## 6. Things that tripped me up

| Problem | Cause | Lesson |
| --- | --- | --- |
| `LICENSE_LIMIT_EXCEEDED, content feature license limit exceeded` on the 4th user | New users get the *Salesforce CRM Content User* feature licence by default, and the org has only a few | Set `UserPermissionsSFContentUser = false`. Feature licences (Content, Marketing, Knowledge …) are separate from user licences and can run out first |

## 7. Checks (Done when)

- [x] The 5 staff users exist with the licences, roles, profiles, groups and direct sets in the table. The admin has the Credit_Head role, the LAMS Credit Head group, LAMS_Case_Access and Marketing User
- [x] LAMS_Sales_Access is only on Priya and LAMS_Case_Access only on Suresh and the admin; no Platform user holds either
- [x] 2 portal users on LAMS Borrower with LAMS_Borrower_Portal; Borrower 2's language is Hindi
- [ ] Logged in as Priya, the LAMS app opens and she can create a Draft application and a Lead; as Anita, the product Edit button is missing; as the admin, it's present. *Access proven per user by script; UI walk-through to do*
- [ ] The admin can create a Campaign; Priya can open but not edit one; Rahul, Anita and Meera have no Leads, Campaigns or Cases tab. *Same*
- [ ] AC-14 passes logged in as Suresh Iyer. *Field access proven per user; UI walk-through to do*
- [x] The user scripts are committed under `scripts/apex/` with no hardcoded Ids
- [x] Definition of Done: scripts only; tests still green
