// LAMS-018 checks: the five Integration_Setting__mdt records and how to read Mock_Response__c safely.
// Run: sf apex run --file scripts/apex/check-integration-settings.apex --target-org Lams   (read-only)
Map<String, String> expectedCredential = new Map<String, String>{
    'Credit_Bureau' => 'Credit_Bureau', 'KYC' => 'KYC_Service', 'Payout' => 'Payout_Service', 'SMS' => 'SMS_Gateway', 'Core_Banking' => 'Core_Banking' };

// 1. Five records, Named Credentials as in BRD §16.
Map<String, Integration_Setting__mdt> all = Integration_Setting__mdt.getAll();
System.assertEquals(expectedCredential.keySet(), all.keySet(), 'record names');
for (String name : expectedCredential.keySet()) {
    Integration_Setting__mdt s = all.get(name);
    System.debug(name.rightPad(14) + 'callout:' + s.Named_Credential__c + s.Path__c + '  timeout ' + s.Timeout_Ms__c + ' ms, ' + s.Max_Retries__c + ' retries');
    System.assertEquals(expectedCredential.get(name), s.Named_Credential__c, name);
    System.assert(s.Timeout_Ms__c <= 120000, name + ' timeout above the platform maximum');
}

// 2. The done-when check: the full Credit Bureau body through SOQL.
System.debug('Credit_Bureau mock (SOQL): ' + [SELECT Mock_Response__c FROM Integration_Setting__mdt WHERE DeveloperName = 'Credit_Bureau'].Mock_Response__c);

// 3. The gotcha: getInstance()/getAll() cut long text areas at 255 characters. KYC's body is longer.
String viaSoql = [SELECT Mock_Response__c FROM Integration_Setting__mdt WHERE DeveloperName = 'KYC'].Mock_Response__c;
String viaGetInstance = Integration_Setting__mdt.getInstance('KYC').Mock_Response__c;
System.debug('KYC mock length: SOQL ' + viaSoql.length() + ', getInstance() ' + viaGetInstance.length());
System.assert(viaSoql.endsWith('</soapenv:Envelope>'), 'SOQL returns the whole body');
System.assert(viaGetInstance.length() <= 255, 'getInstance() truncates');
System.debug('OK: all LAMS-018 checks passed');
