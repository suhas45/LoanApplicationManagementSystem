"""LAMS-015 checks through the UI API (what Lightning renders), run against the Lams org.

Run: python scripts/checks/check-ui-layouts.py
Checks: product fields per application record type (BR-05), compact layouts, LAMS app navigation order,
Lightning page activations. Dynamic Forms visibility rules run in the browser, so they are checked by hand.
"""
import json, subprocess, sys

ORG = 'Lams'
V = 'v68.0'

def sf(args):
    out = subprocess.run('sf ' + args + f' --target-org {ORG}', shell=True, capture_output=True, text=True, encoding='utf-8')
    return json.loads(out.stdout.lstrip('﻿'))

def rest(path):
    return sf(f'api request rest "/services/data/{V}{path}"')

def query(soql, tooling=False):
    return sf(f'data query -q "{soql}" --json' + (' --use-tooling-api' if tooling else ''))['result']['records']

failures = []
def check(ok, msg):
    print(('  ok   ' if ok else '  FAIL ') + msg)
    if not ok:
        failures.append(msg)

def layout_fields(obj, rt_id, layout_type='Full'):
    lay = rest(f'/ui-api/layout/{obj}?recordTypeId={rt_id}&layoutType={layout_type}&mode=View')
    secs = {}
    for s in lay['sections']:
        names = [c['apiName'] for row in s['layoutRows'] for it in row['layoutItems'] for c in it['layoutComponents'] if c.get('apiName')]
        secs[s['heading']] = names
    return lay.get('id'), secs

print('BR-05: product fields per application record type')
rts = {r['DeveloperName']: r['Id'] for r in query("SELECT Id, DeveloperName FROM RecordType WHERE SobjectType = 'Loan_Application__c'")}
PRODUCT = ['Property_Value__c', 'Vehicle_Price__c', 'Dealer_Name__c', 'GST_Number__c', 'Annual_Turnover__c', 'LTV__c', 'Field_Verification_Status__c']
EXPECTED = {'Personal': [], 'Home': ['Property_Value__c', 'LTV__c', 'Field_Verification_Status__c'],
            'Auto': ['Vehicle_Price__c', 'Dealer_Name__c', 'LTV__c'],
            'Business': ['GST_Number__c', 'Annual_Turnover__c', 'Field_Verification_Status__c']}
for rt, want in EXPECTED.items():
    _, secs = layout_fields('Loan_Application__c', rts[rt])
    shown = sorted(f for names in secs.values() for f in names if f in PRODUCT)
    check(shown == sorted(want), f'{rt:<9} shows {shown or "no product fields"}; sections: {", ".join(secs)}')

print('Compact layouts (highlights panel)')
for obj, rt, want in [('Loan_Application__c', rts['Personal'], ['Name', 'Borrower__c', 'Status__c', 'Amount__c', 'EMI__c', 'Risk_Grade__c']),
                      ('Loan__c', '012000000000000AAA', ['Name', 'Borrower__c', 'Status__c', 'Outstanding_Principal__c', 'Next_Due_Date__c', 'Overdue_Bucket__c'])]:
    _, secs = layout_fields(obj, rt, 'Compact')
    got = [f for names in secs.values() for f in names]
    check(got == want, f'{obj}: {got}')

print('LAMS app')
apps = rest('/ui-api/apps?formFactor=Large')['apps']
lams = next((a for a in apps if a['developerName'] == 'LAMS'), None)
check(lams is not None, 'LAMS app visible to the admin')
if lams:
    nav = [n['label'] for n in rest(f"/ui-api/apps/{lams['appId']}?formFactor=Large")['navItems']]
    want = ['Loan Applications', 'Loans', 'Loan Products', 'Cases', 'Integration Logs', 'Reports', 'Dashboards', 'Accounts', 'Contacts']
    check(nav == want, f'navigation: {nav}')

print('Lightning page activations in the LAMS app')
pages = {p['DeveloperName'] for p in query("SELECT DeveloperName FROM FlexiPage WHERE DeveloperName LIKE 'Loan%' OR DeveloperName LIKE '%Borrower_Record_Page'", True)}
for p in ['Loan_Application_Personal', 'Loan_Application_Home', 'Loan_Application_Auto', 'Loan_Application_Business',
          'Loan_Record_Page', 'Individual_Borrower_Record_Page', 'Business_Borrower_Record_Page']:
    check(p in pages, f'FlexiPage {p} exists')

print()
print('FAILED: ' + '; '.join(failures) if failures else 'OK: all LAMS-015 UI API checks passed')
sys.exit(1 if failures else 0)
