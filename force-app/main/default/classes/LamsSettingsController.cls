/**
 * LAMS-030: backs the lamsSettings page, where the Credit Head edits the LAMS_Settings__c org default (BR-74, BR-79).
 *
 * The custom permission LAMS_Manage_Settings is the business guard: without it, the page shows nothing.
 * Platform limit found in LAMS-030: with "Restrict access to custom settings" on (Schema Settings), Apex can't write a
 * custom setting for a user without Customize Application, even in system mode. So saving also needs that setup
 * permission; a user who lacks it gets the no-permission message, not a DML error. In the Lams org the Credit Head is
 * the admin, who has it. Only the org-default row is edited; user and profile overrides (the Agentforce pilot,
 * BR-75) stay in Setup → Custom Settings → Manage.
 *
 * Custom settings aren't supported by the UI API (getObjectInfo), so labels and help text come from Apex describe.
 */
public with sharing class LamsSettingsController {
    private static final String PERMISSION = 'LAMS_Manage_Settings';
    private static final Set<Schema.DisplayType> NUMBER_TYPES = new Set<Schema.DisplayType>{
        Schema.DisplayType.CURRENCY,
        Schema.DisplayType.DOUBLE,
        Schema.DisplayType.PERCENT,
        Schema.DisplayType.INTEGER
    };

    /** One setting as the page shows it. Sorted by label. */
    public class SettingField implements Comparable {
        @AuraEnabled
        public String apiName;
        @AuraEnabled
        public String label;
        @AuraEnabled
        public String helpText;
        /** Schema.DisplayType name: BOOLEAN, CURRENCY, DOUBLE or PERCENT. */
        @AuraEnabled
        public String type;
        @AuraEnabled
        public Object value;

        public Integer compareTo(Object other) {
            return label.compareTo(((SettingField) other).label);
        }
    }

    /** Every editable setting with its current org-default value: switches first, then thresholds, each by label. */
    @AuraEnabled
    public static List<SettingField> getSettings() {
        requireManageSettings();
        LAMS_Settings__c org = LAMS_Settings__c.getOrgDefaults();
        List<SettingField> switches = new List<SettingField>();
        List<SettingField> thresholds = new List<SettingField>();
        for (Schema.SObjectField f : Schema.SObjectType.LAMS_Settings__c.fields.getMap().values()) {
            Schema.DescribeFieldResult d = f.getDescribe();
            if (!isSetting(d)) {
                continue;
            }
            SettingField s = new SettingField();
            s.apiName = d.getName();
            s.label = d.getLabel();
            s.helpText = d.getInlineHelpText();
            s.type = d.getType().name();
            s.value = org == null ? null : org.get(d.getName());
            if (d.getType() == Schema.DisplayType.BOOLEAN) {
                switches.add(s);
            } else {
                thresholds.add(s);
            }
        }
        switches.sort();
        thresholds.sort();
        switches.addAll(thresholds);
        return switches;
    }

    /**
     * Saves the changed values (API name → new value) on the org-default row, creating the row if it's missing.
     * Every key and value is checked before anything is written: one bad value saves nothing.
     */
    @AuraEnabled
    public static List<SettingField> saveSettings(Map<String, Object> changes) {
        requireManageSettings();
        // The object describe answers for the running user: false without Customize Application (see class comment).
        Schema.DescribeSObjectResult settings = Schema.SObjectType.LAMS_Settings__c;
        if (!settings.isUpdateable() || !settings.isCreateable()) {
            throw error(System.Label.LAMS_Settings_No_Permission);
        }
        // Write only the Id and the changed fields, not the whole getOrgDefaults() row.
        LAMS_Settings__c existing = LAMS_Settings__c.getOrgDefaults();
        LAMS_Settings__c row = (existing == null || existing.Id == null)
            ? new LAMS_Settings__c(SetupOwnerId = UserInfo.getOrganizationId())
            : new LAMS_Settings__c(Id = existing.Id);
        Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.LAMS_Settings__c.fields.getMap();
        for (String key : changes == null ? new Set<String>() : changes.keySet()) {
            Schema.SObjectField f = fieldMap.get(key);
            if (f == null || !isSetting(f.getDescribe())) {
                throw error(System.Label.LAMS_Settings_Invalid_Value);
            }
            Schema.DescribeFieldResult d = f.getDescribe();
            row.put(d.getName(), convert(d, changes.get(key)));
        }
        try {
            upsert row;
        } catch (DmlException e) {
            throw error(System.Label.LAMS_Settings_Invalid_Value);
        }
        FeatureToggle.reset();
        return getSettings();
    }

    /**
     * A custom, writable (not formula) switch or number field. Excludes Name, SetupOwnerId and the system fields.
     * Not isUpdateable(): describe answers for the RUNNING user, and a non-admin Credit Head has no field access to
     * a custom setting, so every field would be filtered out. The custom permission is the guard here.
     */
    private static Boolean isSetting(Schema.DescribeFieldResult d) {
        return d.isCustom() &&
            !d.isCalculated() &&
            (d.getType() == Schema.DisplayType.BOOLEAN || NUMBER_TYPES.contains(d.getType()));
    }

    /** Boolean for a switch; a non-negative Decimal that fits the field for a number. Anything else is invalid. */
    private static Object convert(Schema.DescribeFieldResult d, Object raw) {
        if (d.getType() == Schema.DisplayType.BOOLEAN) {
            if (raw instanceof Boolean) {
                return raw;
            }
            throw error(System.Label.LAMS_Settings_Invalid_Value);
        }
        Decimal value;
        try {
            value = raw == null ? null : Decimal.valueOf(String.valueOf(raw).trim());
        } catch (TypeException e) {
            value = null;
        }
        Integer scale = d.getScale();
        // Number(3, 0) holds up to 999 and Percent(3, 2) up to 9.99: the integer part has precision - scale digits.
        Decimal limitExclusive = Decimal.valueOf(Math.pow(10, d.getPrecision() - scale));
        Boolean fraction = scale == 0 && value != null && value != value.round(System.RoundingMode.DOWN);
        if (value == null || value < 0 || value >= limitExclusive || fraction) {
            throw error(System.Label.LAMS_Settings_Invalid_Value);
        }
        return value;
    }

    private static void requireManageSettings() {
        if (!FeatureManagement.checkPermission(PERMISSION)) {
            throw error(System.Label.LAMS_Settings_No_Permission);
        }
    }

    /** setMessage too: without it getMessage() returns "Script-thrown exception" in tests. */
    private static AuraHandledException error(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg);
        return e;
    }
}
