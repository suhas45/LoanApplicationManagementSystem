# LAMS-026 · Learning notes: org-wide defaults and sharing rules

**Date:** 2026-12-07 · **Milestone:** M04 – Security · **Spec:** [026-owds-criteria-sharing-rule.md](../milestones/M04-security/026-owds-criteria-sharing-rule.md)

## 1. What this work item was about

Up to now every LAMS record was Public Read/Write: any user could see any application. This item closes that. **Org-wide defaults (OWDs)** set the floor: the access you get to a record you don't own. Everything else can only **open** records up from there:

```
OWD (floor)  →  role hierarchy  →  sharing rules  →  Apex / manual shares  →  portal sharing sets
  Private        managers see       Operations see      Loan officer on       borrowers see
                 their team's       approved apps       a loan (LAMS-054)     their own (LAMS-077)
```

Nothing in that chain can take away access the OWD already gives. That's why we start closed.

## 2. What was built

**Org-wide defaults** (internal / external):

| Object | Internal | External | Note |
| --- | --- | --- | --- |
| Account | Private | Private | One Account per borrower |
| Contact | Controlled by Parent | Controlled by Parent | Already set in LAMS-094 |
| Opportunity | **Private** | Private | *Not in the spec: forced, see §4* |
| Lead | Private | Private | Opened by queues and assignment rules (LAMS-096) |
| Campaign | Public Read Only | Private | Every officer reads; Policy Admin edits |
| Case | Private | Private | Assignment rules and the portal sharing set |
| Loan_Product__c | Public Read Only | Public Read Only | Borrowers pick a product in the portal |
| Loan_Application__c, Loan__c, Integration_Log__c | Private | Private | |
| Application_Document, Product_Document, EMI_Instalment, Payment | Controlled by Parent | Controlled by Parent | Master-detail children (unchanged) |

**Two sharing rules** (`force-app/main/default/sharingRules/`):

| Rule | Type | Shares | With | Access |
| --- | --- | --- | --- | --- |
| Approved Applications to Operations | Criteria | Applications with Status = Approved or Offer Accepted | Role **Operations Officer** (not subordinates) | Read Only |
| Products Editable by Credit Head | Owner | Products owned by *All Internal Users* | Role **Credit Head** | Read/Write |

**Roles tightened** (from the LAMS-022 parking lot): each role's "Account owner access" to Cases and Opportunities is now **None**.

**Files:**
- Minimal object files with just the two sharing lines for Account, Case, Lead, Campaign and Opportunity, following the pattern LAMS-094 used for Contact.
- The sharing lines changed in the four custom object files.
- `scripts/apex/check-sharing.apex`.

## 3. Key ideas

**Why the product rule is needed.** Products are Public Read Only. LAMS_Credit gives the Credit Head *object* edit on Loan_Product__c, but the OWD gives only *record* read on products they don't own. The Edit button needs both. The owner rule adds record-level write for the Credit Head role. The Credit Manager gets no such share, and the LAMS-025 muting set also removes object edit from them, so they're blocked twice.

**Criteria rules follow the record.** Each save re-evaluates the criteria. When the application moves from Offer Accepted to Withdrawn, the Operations share is deleted.

**Controlled by Parent** means a Contact has no sharing of its own. Whoever can see the borrower's Account sees the Contact.

**The role hierarchy only works on Private objects.** Now that applications are Private, a Credit Manager sees their Loan Officers' applications through the hierarchy, with no rule needed.

## 4. Things that tripped me up

| Problem | Cause | Lesson |
| --- | --- | --- |
| Deploy failed: "ReadWrite is not a valid sharing model for Opportunity when Account sharing model is Private" | Opportunity, Case and Contact can't be more open than Account | Added a minimal Opportunity file set to Private. LAMS doesn't use Opportunity |
| Roles failed with "Opportunity access level below organization default", and the product rule with "sharing operation already in progress" | OWD changes are applied by a **background recalculation**. Lead switched immediately; Account, Opportunity, Case and Campaign took a while | Deploy OWDs first, poll `Organization.Default*Access` until they've switched, then deploy the roles and rules |
| A rolled-back test showed **no** Operations share on an Approved application | Criteria-rule shares are written **after the transaction commits** | Test with committed data: create the record, check shares in a **separate** call, then clean up |
| In LAMS-022, EntityDefinition said Contact was ReadWrite | `EntityDefinition.InternalSharingModel` isn't reliable for standard objects | Use `Organization.DefaultContactAccess` (and the other `Default*Access` fields) |
| A retrieve still shows `contactAccessLevel` Edit on every role | The platform always returns it, but it has no effect under Controlled by Parent | Kept in source so files match the org |

## 5. How it was verified

**1. Org-wide defaults:** the `Organization` fields and a retrieve of all 10 object files match source.

**2. Criteria rule, committed walk-through** on a temporary application, LA-000045, deleted afterwards:

| Status saved | Share rows |
| --- | --- |
| Approved | Owner (All) + **Operations Officer role: Read (Rule)** |
| Offer Accepted | Owner + **Operations Officer role: Read (Rule)** |
| Withdrawn | Owner only. The rule share was removed |

**3. `scripts/apex/check-sharing.apex`** (read only):

```
PASS standard OWDs Account=None Contact=ControlledByParent Opportunity=None Lead=None Case=None Campaign=Read
PASS criteria rule: 0 approved/offer-accepted shared, 1 others not shared
PASS products shared Edit with Credit Head role: 4 / 4
```

(`None` is how `Organization` spells Private.)

**4. Round trip:** sharing rules, roles and object files retrieved from the org are identical to source.

**Still to do in LAMS-029** (needs the test users): log in as an Operations Officer and confirm a Draft application is invisible and an Approved one is read-only. Log in as the Credit Manager and confirm products can't be edited.

### Check it in the org

- **Setup → Sharing Settings:** the Organization-Wide Defaults table shows the values above.
- **Further down that page:**
  - *Loan Application Sharing Rules*: "Approved Applications to Operations", criteria `Status equals Approved, Offer Accepted`, Read Only.
  - *Loan Product Sharing Rules*: "Products Editable by Credit Head".
- **Setup → Roles → Operations Officer:** Case and Opportunity access for account owners is "Users in this role cannot access…".

## 6. Checks (Done when)

- [x] Sharing Settings shows the OWDs in the table (Contact Controlled by Parent, Lead Private, Campaign Public Read Only), plus Opportunity Private (forced)
- [ ] Operations can't see a Draft application but can read an Approved one. *The share rows are proven; the login check waits for LAMS-029 users*
- [ ] The Credit Head can edit a product and a Credit Manager can't. *Rule shares 4/4 and muting are proven; the login check waits for LAMS-029*
- [x] Object files and `sharingRules/` files are in `force-app/`, deploy cleanly and match the org
- [x] Definition of Done: no Apex class; the check script is committed
