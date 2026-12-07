# LAMS-025 · Learning notes: permission set groups and the muting set

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [025-permission-set-groups-muting-set.md](../milestones/M04-security/025-permission-set-groups-muting-set.md)

## 1. What this work item was about

LAMS-024 made the building blocks: one permission set per capability. A **permission set group** bundles the blocks for one **job**, so a new Credit Manager gets one assignment instead of three. A **muting permission set** lives inside one group and takes permissions **away**. It's the only way to subtract in the permission-set model.

The business rule it serves is BR-74: Credit Managers and the Credit Head share the LAMS_Credit set (decisions, overrides, waivers), but **only the Credit Head changes products**. Without muting we'd need two near-identical copies of LAMS_Credit that drift apart over time.

## 2. What was built

| Group (label) | API name | Contains |
| --- | --- | --- |
| LAMS Loan Officer Group | `LAMS_Loan_Officer_Group` | LAMS_Loan_Officer, LAMS_Reports, LAMS_Agentforce_User |
| LAMS Credit Manager Group | `LAMS_Credit_Manager_Group` | LAMS_Credit, LAMS_Reports, LAMS_Agentforce_User, **muting: LAMS_Credit_Manager_Muting** |
| LAMS Credit Head Group | `LAMS_Credit_Head_Group` | LAMS_Credit, LAMS_Policy_Admin, LAMS_Reports, LAMS_Agentforce_User |
| LAMS Operations Group | `LAMS_Operations_Group` | LAMS_Operations, LAMS_Reports |

**Muting set `LAMS_Credit_Manager_Muting`:**
- Loan_Product__c: Create, Edit, Delete and Modify All muted.
- Product_Document__c: Create, Edit, Delete and Modify All muted.

The custom permissions are **not** muted: Credit Managers keep Override Credit Check and Waive Late Fee.

**Not in any group:**
- LAMS_Borrower_Portal: portal users get it directly.
- LAMS_Integration: the Integration user gets it directly.
- LAMS_Sales_Access and LAMS_Case_Access: these hold licence-bound permissions, so they're assigned directly to full-licence users only. A group containing them couldn't be given to a Salesforce Platform user.

Files:
- `force-app/main/default/permissionsetgroups/*.permissionsetgroup-meta.xml` (4)
- `force-app/main/default/mutingpermissionsets/LAMS_Credit_Manager_Muting.mutingpermissionset-meta.xml`
- `scripts/apex/check-permission-set-groups.apex`

## 3. How a group's "effective" permissions work

Each group gets a hidden **aggregate permission set** (`PermissionSet.Type = 'Group'`). The platform recalculates it from the members minus the muting set. That's what Setup shows under **View Summary**, and it's what the check script queries:

```apex
SELECT Parent.PermissionSetGroup.DeveloperName, SobjectType, PermissionsRead, PermissionsCreate, PermissionsEdit
FROM ObjectPermissions WHERE Parent.PermissionSetGroupId IN :groupIds
```

The recalculation is **asynchronous**. Right after a change, a group's `Status` is *Updated*, *Outdated* or *Failed*. Always check it's *Updated* before testing.

## 4. Things the deploy taught me

| Error | Lesson |
| --- | --- |
| "To mute Edit, first mute Delete and Modify All Records." | Muting follows the same dependency chain as granting. Edit can't be removed while Delete would remain. LAMS_Credit grants neither on products, so muting them changes nothing extra |
| "The label you entered is in use. Enter a unique label." (Loan Officer, Operations) | Permission sets and groups share **one label namespace**. *LAMS Loan Officer* was taken by the set, so every group label ends in "Group" |
| "Cannot create Permission Set Group Components … LAMS_Credit_Manager_Muting invalid" | A knock-on from the muting set failing in the same deploy. One deploy can create the muting set and its group together once both are valid |
| Retrieved muting set had no `<description>` | A muting set accepts a description on deploy and silently drops it. Removed from source, and the group's description explains the muting instead |
| Retrieved groups had `<hasActivationRequired>false</hasActivationRequired>` | Added to source so files and org match |

## 5. How it was verified

```powershell
sf project deploy start --source-dir force-app/main/default/mutingpermissionsets force-app/main/default/permissionsetgroups --target-org Lams
sf apex run --file scripts/apex/check-permission-set-groups.apex --target-org Lams
```

```
LAMS_Credit_Manager_Group status=Updated members=(LAMS_Agentforce_User, LAMS_Credit, LAMS_Credit_Manager_Muting (muting), LAMS_Reports)
PASS LAMS_Credit_Manager_Group|Loan_Product__c -> R (expected R)
PASS LAMS_Credit_Manager_Group|Product_Document__c -> R (expected R)
PASS LAMS_Credit_Head_Group|Loan_Product__c -> RCE (expected RCE)
PASS LAMS_Credit_Head_Group|Product_Document__c -> RCED (expected RCED)
custom permissions LAMS_Credit_Manager_Group -> (LAMS_Override_Credit_Check, LAMS_Waive_Late_Fee)
custom permissions LAMS_Credit_Head_Group -> (LAMS_Manage_Settings, LAMS_Override_Credit_Check, LAMS_Waive_Late_Fee)
```

All 4 groups are *Updated*. A retrieve of the groups and the muting set is identical to source.

### Check it in the org

- **Setup → Permission Set Groups:** 4 LAMS groups, Status *Updated*.
- **LAMS Credit Manager Group → View Summary → Object Settings → Loan Products:** Read only. The same page on **LAMS Credit Head Group** shows Read, Create, Edit.
- **LAMS Credit Manager Group → Muting Permission Set:** LAMS Credit Manager Muting, with Loan Products and Product Documents muted.

Nobody is assigned yet. That happens in LAMS-029.

**For tests later:** after assigning a group in an Apex test, call `Test.calculatePermissionSetGroup(groupId)` before `System.runAs`. Otherwise the test user doesn't have the group's permissions yet.

## 6. Checks (Done when)

- [x] 4 groups and 1 muting set exist with the members above, all with Status *Updated*
- [x] Credit Manager: Loan_Product__c Read only; Credit Head: Read/Create/Edit (checked through the aggregate permission set, the same data View Summary shows)
- [x] Files are in `permissionsetgroups/` and `mutingpermissionsets/`, deploy cleanly and match a retrieve
- [x] Definition of Done: no Apex class; the check script is committed
