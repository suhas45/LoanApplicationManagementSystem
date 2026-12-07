# LAMS-034 · Learning notes: emiCalculator LWC + Jest tests

**Date:** 2026-12-08 · **Milestone:** M06 – Origination · **Spec:** [034-emicalculator-lwc-jest-tests.md](../milestones/M06-origination/034-emicalculator-lwc-jest-tests.md)

## 1. What this work item was about

A borrower or officer wants to see the **monthly EMI while typing** amount and tenure (BR-04, NFR-02). The formula is simple, so it runs **in the browser**: typing never calls the server. One component serves four places: the application record page, the LAMS utility bar, a flow screen (LAMS-035) and the portal.

## 2. What was built

| Piece | Contents |
| --- | --- |
| `emiMath.js` | `calculateEmi(P, annualRate, n)` = P·r·(1+r)ⁿ / ((1+r)ⁿ − 1), r = rate/12/100; rate 0 → P/n; null for bad input. `totals()` adds payable and interest |
| `emiCalculator` (html/js/meta) | Number inputs + sliders, live EMI / total interest / total payable (INR), range message from a label, `@api validate()` for flows |
| `EmiCalculatorController` | `getActiveProducts()`: `cacheable=true`, `WITH USER_MODE`, active products sorted by name. Called **once** to fill the picker |
| 8 labels + Hindi | Category "LAMS EMI" (34 labels in all) |
| Pages | Sidebar of the 4 application record pages; new `LAMS_UtilityBar` added to the LAMS app |
| Tests | Jest: `emiMath.test.js` (8) + `emiCalculator.test.js` (9). Apex: `EmiCalculatorControllerTest` (2) |

**Setup paths to look at:** App Manager → LAMS → Edit → *Utility Items*; Lightning App Builder → Loan Application (Personal) page → sidebar.

## 3. Three modes, one component

| Mode | How it knows | Where values come from | How it reports |
| --- | --- | --- | --- |
| Record page | `recordId` is set | `@wire(getRecord)`: Approved Amount if set (same as `EMI__c`), else Amount; own rate, else the product's; bounds from the product | `emichange` event (what-if only, nothing saved) |
| Flow screen | `availableActions` is an array (the flow runtime sets it) | Flow input properties | `FlowAttributeChangeEvent` for amount, tenure, emi; `validate()` blocks Next when out of range |
| Standalone | no recordId and no rate | Product picker (Apex, once) | `emichange` event |

## 4. Key ideas

**`@api` properties belong to the parent.** A component must not assign to its own `@api` field. The fix is a getter/setter pair backed by a private field (`_amount`), so the parent can set it and the component can change `_amount` itself.

**Decide the mode once.** At first I worked out "standalone" from "is there a rate?". Picking a product sets a rate, so the picker vanished after the first pick. The `standalone` flag is now fixed in `connectedCallback`.

**Jest runs on your machine, not in the org.** `@salesforce/sfdx-lwc-jest` gives stubs for base components, `getRecord` (a test wire adapter you `.emit()` into) and labels (they resolve to `'c.LABEL_NAME'`). Apex imports are mocked with `jest.mock(..., { virtual: true })`. `__tests__` is in `.forceignore`, so tests never deploy.

**The default `lightning/flowSupport` stub drops arguments.** The test supplies its own `FlowAttributeChangeEvent` mock so it can check which values reach the flow.

## 5. What the failures taught me

| Failure | Cause | Lesson |
| --- | --- | --- |
| Expected 10775, got 10774 | My hand sum was wrong; `Math.round` was right | Work out expected figures independently, then trust the test |
| `Cannot find module './emiMath'` from the test | Tests sit in `__tests__/`, one level down | Import `'../emiMath'` |
| eslint: unused `e` in `catch (e)` | Lint rule | `catch {}` (optional catch binding) |
| Utility bar deploy: *Attribute 'label' doesn't support expressions* | Utility item labels are plain text | Literal "EMI Calculator" (parking lot: not translatable) |
| (Design check) a 14.5% rate for the flow | Flow screen properties have no decimal type, and `Integer` would lose the .5 | `rate` is a `String`, converted with `Number()` |

## 6. Results

```powershell
npx sfdx-lwc-jest -- --testPathPattern emiCalculator
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20 --target-org Lams
```

- Jest **17/17**; eslint clean.
- All local Apex tests **74/74**; EmiCalculatorController **100%**.
- Round-trip retrieve of the 4 record pages, the utility bar and the LAMS app: identical to source.

**Try it yourself:** open any application → sidebar shows the calculator with its figures. Or click **EMI Calculator** in the utility bar, pick Personal Loan, enter 1,00,000 for 12 months → EMI ₹8,979. With DevTools → Network open, typing sends no Apex request.

## 7. Checks (Done when)

- [x] EMI updates on every change with no server call (Jest asserts one Apex call only, for the product list)
- [x] Works on the record page, utility bar and flow screen; out-of-range amount or tenure shows the label and blocks Next
- [x] Labels in English and Hindi
- [x] Jest tests pass; Apex controller covered 100%
