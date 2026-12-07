# LAMS-022 · Learning notes: the role hierarchy

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [022-role-hierarchy.md](../milestones/M04-security/022-role-hierarchy.md)

## 1. What this work item was about

M04 decides who sees and edits what. Salesforce answers that in layers, and the role hierarchy is the first one:

| Layer | Answers | LAMS item |
| --- | --- | --- |
| Profile and permission sets | Which **objects and fields** can I use? | LAMS-023, 024, 025, 027 |
| Org-wide defaults (OWD) | What's the baseline for **records** I don't own? | LAMS-026 |
| **Role hierarchy** | Which records do I see **because people below me own them**? | **LAMS-022** |
| Sharing rules and manual or Apex shares | Which extra records are opened up? | LAMS-026, 054 |

A role is **not** a permission. A Loan Officer and the Credit Head can have identical object permissions. What differs is how many *records* they see.

## 2. What was built

```
Credit Head            (your admin user holds this role in Lams)
├── Credit Manager
│   └── Loan Officer
└── Operations Officer
```

| Role | DeveloperName | Reports to | Sees records of |
| --- | --- | --- | --- |
| Credit Head | `Credit_Head` | top of the LAMS tree | everyone below |
| Credit Manager | `Credit_Manager` | Credit_Head | Loan Officers |
| Loan Officer | `Loan_Officer` | Credit_Manager | own records only |
| Operations Officer | `Operations_Officer` | Credit_Head | own records only |

Files: `force-app/main/default/roles/*.role-meta.xml` (4).

Your admin user (`suhas.vaddeman@…`) now has the **Credit Head** role. In the Lams org the developer plays the Credit Head, because only 2 full licences are free for test users (LAMS-029).

The 18 sample roles that ship with a Developer Edition (CEO, CFO, SVP Sales…) are still there. LAMS doesn't use them, and they're harmless. Deleting them is optional, and only possible while no user holds them.

## 3. Key ideas

**Roles open records upward.** A manager gets the same access their subordinates have, both to records the subordinates own and to records shared with them. Once LAMS-026 makes Loan_Application__c **Private**:

- A Loan Officer sees only their own applications.
- The Credit Manager sees the whole team's (BR-70, AC-06).
- The Credit Head sees everything below, including Operations' loans and anything Apex shares to Operations (LAMS-054).

**Today it changes nothing visible.** The OWDs are still **Public Read/Write** (`Loan_Application__c`, `Loan__c`, Account, Contact, Opportunity: ReadWrite; Case: ReadWriteTransfer), so everyone already sees everything. The hierarchy starts to matter in LAMS-026.

**Grant Access Using Hierarchies** stays on for every LAMS custom object (the default). Unticking it would cut the Credit Manager off from the team's applications.

**One team only.** With a second Credit Manager under the same role, both managers would see both teams, which breaks BR-62 ("their own team"). If we ever add a second team, it gets its own pair of roles (`Credit_Manager_North` → `Loan_Officer_North`).

**Portal borrowers have no internal role.** Customer Community Login users get their access from the sharing set (LAMS-077). There's one catch for M10: the **owner of a portal user's Account must have a role**, or the portal user can't be created. The seed borrower Accounts are owned by your admin user, who now has Credit_Head, so that's already covered.

## 4. Things that tripped me up

| Problem | Cause | Fix |
| --- | --- | --- |
| Deploy failed: "Value too long for field: RollupDescription maximum length is:80" | In Role metadata, `<description>` isn't a free-text description. It's the **"Role Name as displayed on reports"** field (max 80) | Set it to the role name, like Setup does |
| "no Role named Credit_Manager found" for Loan_Officer | A knock-on error: Credit_Manager had failed in the same deploy | Fixing the first error fixed it. Roles can deploy parent and child in one go |
| Retrieved files gained `caseAccessLevel`, `contactAccessLevel`, `opportunityAccessLevel` = `Edit` | These are the role's "Account owner access" options. While those objects' OWDs are Public Read/Write the only possible value is Edit, so the platform stores it | Kept the retrieved files (they match the org). Revisit in LAMS-026, noted in the parking lot |

## 5. How it was deployed and verified

```powershell
sf project deploy start --source-dir force-app/main/default/roles --target-org Lams
sf project retrieve start --metadata Role:Credit_Head Role:Credit_Manager Role:Loan_Officer Role:Operations_Officer --target-org Lams
sf data update record --sobject User --where "Username='suhas.vaddeman@agentforce.com'" --values "UserRoleId=<Credit_Head Id>" --target-org Lams
```

A query on UserRole showed the parent of each role:

```
Credit_Head         (no parent)
Credit_Manager      → Credit_Head
Loan_Officer        → Credit_Manager
Operations_Officer  → Credit_Head
```

The users with a role: `suhas.vaddeman@agentforce.com → Credit_Head`.

**Check it in the org:**
- **Setup → Roles → Set Up Roles:** choose *Show in tree view*. Credit Head is a top-level node next to CEO, with Credit Manager → Loan Officer and Operations Officer under it.
- **Setup → Users → your user:** Role = Credit Head.

## 6. Checks (Done when)

- [x] Setup → Roles shows Credit Head at the top, with Credit Manager → Loan Officer and Operations Officer beneath it
- [x] The 4 `.role-meta.xml` files are in `force-app/main/default/roles/` and deploy cleanly
- [x] Definition of Done: no code. The admin user holds Credit_Head, as the spec says
