public with sharing class SettingsService {
    
    private static final String SETTINGS_KEY = 'ApiVersionUpdater_Settings';
    
    public class SettingsDto {
        @AuraEnabled public List<String> includedTypes;
        @AuraEnabled public String scopePolicy;
        @AuraEnabled public String targetApiVersion;
        @AuraEnabled public Map<String, String> perTypeTargets;
        @AuraEnabled public String incrementPolicy;
        @AuraEnabled public Integer maxDeltaPerDeploy;
        @AuraEnabled public String baselineMode;
        @AuraEnabled public String contentRetention;
        @AuraEnabled public Boolean validateOnlyDefault;
        @AuraEnabled public String testPolicy;
        @AuraEnabled public Integer maxComponentsPerUnit;
        @AuraEnabled public Boolean enableRollbackStorage;
        
        public SettingsDto() {
            this.includedTypes = new List<String>{'ApexClass', 'ApexTrigger', 'ApexPage', 'ApexComponent'};
            this.scopePolicy = 'CustomOnly';
            this.targetApiVersion = '65.0';
            this.perTypeTargets = new Map<String, String>();
            this.incrementPolicy = 'IncrementalOnly';
            this.maxDeltaPerDeploy = 6;
            this.baselineMode = 'InstallTime';
            this.contentRetention = 'HashOnly';
            this.validateOnlyDefault = true;
            this.testPolicy = 'RunSpecifiedTests';
            this.maxComponentsPerUnit = 50;
            this.enableRollbackStorage = false;
        }
    }
    
    public static SettingsDto getSettings() {
        List<AuditEvent__c> settingsEvents = [
            SELECT DetailsJson__c 
            FROM AuditEvent__c 
            WHERE EventType__c = 'SettingsChanged'
            ORDER BY Timestamp__c DESC 
            LIMIT 1
        ];
        
        if (settingsEvents.isEmpty()) {
            return new SettingsDto();
        }
        
        try {
            return (SettingsDto) JSON.deserialize(
                settingsEvents[0].DetailsJson__c, 
                SettingsDto.class
            );
        } catch (Exception e) {
            return new SettingsDto();
        }
    }
    
    public static SettingsDto saveSettings(String settingsJson) {
        SettingsDto settings = (SettingsDto) JSON.deserialize(settingsJson, SettingsDto.class);
        
        validateSettings(settings);
        
        AuditEvent__c event = new AuditEvent__c(
            EventType__c = 'SettingsChanged',
            Actor__c = UserInfo.getUserId(),
            Timestamp__c = Datetime.now(),
            DetailsJson__c = JSON.serialize(settings)
        );
        insert event;
        
        return settings;
    }
    
    private static void validateSettings(SettingsDto settings) {
        if (settings.includedTypes == null || settings.includedTypes.isEmpty()) {
            throw AccessService.error('At least one component type must be selected');
        }
        
        if (String.isBlank(settings.targetApiVersion)) {
            throw AccessService.error('Target API version is required');
        }
        
        Decimal targetVersion;
        try {
            targetVersion = Decimal.valueOf(settings.targetApiVersion);
        } catch (Exception e) {
            throw AccessService.error('Invalid target API version format');
        }
        
        if (targetVersion < 30.0 || targetVersion > 99.0) {
            throw AccessService.error('Target API version must be 30.0 or higher');
        }
        
        Set<String> validTypes = new Set<String>{
            'ApexClass', 'ApexTrigger', 'ApexPage', 'ApexComponent'
        };
        for (String t : settings.includedTypes) {
            if (!validTypes.contains(t)) {
                throw AccessService.error('Invalid component type: ' + t);
            }
        }
        
        Set<String> validScopes = new Set<String>{'PackageOnly', 'CustomOnly', 'All'};
        if (!validScopes.contains(settings.scopePolicy)) {
            throw AccessService.error('Invalid scope policy');
        }
        
        Set<String> validIncrementPolicies = new Set<String>{'IncrementalOnly', 'AllowJumps'};
        if (!validIncrementPolicies.contains(settings.incrementPolicy)) {
            throw AccessService.error('Invalid increment policy');
        }
    }
    
    public static List<String> getSupportedComponentTypes() {
        return new List<String>{
            'ApexClass',
            'ApexTrigger',
            'ApexPage',
            'ApexComponent'
        };
    }
    
    public static List<String> getAvailableApiVersions() {
        List<String> versions = new List<String>();
        // Falls back to 65.0 until the Named Credential is set up.
        Decimal latest = ToolingApiService.getLatestApiVersion();
        for (Integer i = latest == null ? 65 : latest.intValue(); i >= 21; i--) {
            versions.add(String.valueOf(i) + '.0');
        }
        return versions;
    }
}
