# LAMS-025 · Permission set groups + muting set

**Milestone:** [M04 – Security](README.md) · **Size:** S (≤ 2h) · **Delivers:** BR-74

**Depends on:** LAMS-024

## Goal

Each staff job is one permission set group, so a user gets one assignment instead of three or four. A muting set takes product editing away from Credit Managers, so only the Credit Head changes products and settings (BR-74). Credit Managers still share the LAMS_Credit set with the Credit Head.

## Build

| Group label | API name (proposed) | Permission sets | Muting set |
| --- | --- | --- | --- |
| LAMS Loan Officer | LAMS_Loan_Officer_Group | LAMS_Loan_Officer, LAMS_Reports, LAMS_Agentforce_User | – |
| LAMS Credit Manager | LAMS_Credit_Manager_Group | LAMS_Credit, LAMS_Reports, LAMS_Agentforce_User | LAMS_Credit_Manager_Muting |
| LAMS Credit Head | LAMS_Credit_Head_Group | LAMS_Credit, LAMS_Policy_Admin, LAMS_Reports, LAMS_Agentforce_User | – |
| LAMS Operations | LAMS_Operations_Group | LAMS_Operations, LAMS_Reports | – |

The `_Group` suffix keeps the group API names distinct from the permission sets they contain. **Built (LAMS-025):** the labels also end in "Group" (*LAMS Loan Officer Group* …), because a group label can't equal a permission set label. The muting set also mutes Delete and Modify All on Loan_Product__c, which the platform requires before it can mute Edit.

**Muting permission set `LAMS_Credit_Manager_Muting`** (lives inside LAMS Credit Manager):

| Object | Muted |
| --- | --- |
| Loan_Product__c | Create, Edit |
| Product_Document__c | Create, Edit, Delete (proposed: the checklist is part of the product) |

Nothing else is muted. LAMS_Override_Credit_Check and LAMS_Waive_Late_Fee stay with Credit Managers (BR-15, BR-51).

LAMS_Borrower_Portal and LAMS_Integration are not in any group. They are assigned directly to portal users and the Integration User.

**Who gets which group in the `Lams` org (LAMS-029):** LAMS Credit Head → the System Administrator (acting as Credit Head, full licence, Marketing User). LAMS Loan Officer → Loan Officer 1 (Salesforce) and Loan Officer 2 (Salesforce Platform). LAMS Credit Manager → Credit Manager (Salesforce Platform). LAMS Operations → Operations Officer 1 (Salesforce) and Operations Officer 2 (Salesforce Platform). **Groups hold only licence-neutral sets** (BRD v2.3 §11, Appendix D6). LAMS_Loan_Officer, LAMS_Credit and LAMS_Operations no longer contain Lead, Campaign or Case permissions, so the Loan Officer, Credit Manager and Operations groups can be assigned to Salesforce Platform users. `LAMS_Sales_Access` and `LAMS_Case_Access` are **never added to a group**: they are assigned directly to full-licence users in LAMS-029 (Sales → Loan Officer 1; Case → Operations Officer 1 and the admin). The one exception is Campaign create/edit inside LAMS_Policy_Admin, which sits in the LAMS Credit Head group; that group is assigned only to the admin, who has a full licence.

## Steps

1. Setup → Permission Set Groups → New, for each of the 4 groups. Add the permission sets.
2. In *LAMS Credit Manager* → Muting Permission Set → New `LAMS_Credit_Manager_Muting`. Then Object Settings → Loan Product → tick Create and Edit under *Muted*. Do the same for Product Document.
3. Wait until each group's **Status** is *Updated*, not *Outdated* or *Failed*. Open **View Summary** on *LAMS Credit Manager* and check that Loan Product shows Read only.
4. Retrieve: `sf project retrieve start --metadata PermissionSetGroup:LAMS_Loan_Officer_Group PermissionSetGroup:LAMS_Credit_Manager_Group PermissionSetGroup:LAMS_Credit_Head_Group PermissionSetGroup:LAMS_Operations_Group MutingPermissionSet:LAMS_Credit_Manager_Muting`
5. Commit: `feat(security): permission set groups and Credit Manager muting set [LAMS-025]`.

## Learn

- **Muting only subtracts, and only inside its own group.** It removes a permission even though LAMS_Credit grants it, without forking LAMS_Credit into two near-copies.
- **Group recalculation is asynchronous.** After any change to a member permission set, the group shows *Outdated* until it recalculates. A deploy that includes groups can finish before they are *Updated*.
- In Apex tests, assign a group with a `PermissionSetAssignment` (`PermissionSetGroupId`). Then call `Test.calculatePermissionSetGroup(groupId)` before `System.runAs`, or the user won't have the group's permissions yet.
- Deploy order: permission sets → muting set → groups. A group can't reference a set that doesn't exist.
- **A group can't add what the licence lacks,** and a group that contains a permission the user's licence doesn't support can't be assigned to that user. That is why licence-bound permissions sit in their own directly assigned sets.

## Done when

- [ ] 4 groups and 1 muting set exist with the members above, all with Status *Updated*
- [ ] View Summary of LAMS Credit Manager shows Loan_Product__c Read only; LAMS Credit Head shows Read/Create/Edit
- [ ] Group and muting files are in `force-app/main/default/permissionsetgroups/` and `mutingpermissionsets/` and deploy cleanly
- [ ] Meets the [Definition of Done](../README.md#definition-of-done)

## References

- [BRD](../../BRD/LAMS_BRD.md): §11 Permission set groups and Permission sets, §21 (Profiles, permission sets, groups, muting), BR-15, BR-51, BR-74
