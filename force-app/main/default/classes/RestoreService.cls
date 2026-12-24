public with sharing class RestoreService {
    
    public class RestoreResultDto {
        @AuraEnabled public String backupItemId;
        @AuraEnabled public String fullName;
        @AuraEnabled public Boolean success;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public Datetime restoredAt;
    }
    
    public class DiffResultDto {
        @AuraEnabled public String backupItemId;
        @AuraEnabled public String fullName;
        @AuraEnabled public String backupContent;
        @AuraEnabled public String currentContent;
        @AuraEnabled public String backupMetadata;
        @AuraEnabled public String currentMetadata;
        @AuraEnabled public Integer linesAdded;
        @AuraEnabled public Integer linesRemoved;
        @AuraEnabled public Integer linesChanged;
        @AuraEnabled public Boolean hasContentChanges;
        @AuraEnabled public Boolean hasMetadataChanges;
    }
    
    /**
     * Puts back the saved source and the original API version. Salesforce compiles in the
     * background, so the browser polls checkRestore with the returned Ids.
     */
    public static ContainerDeployService.Submission startRestore(String backupItemId) {
        BackupItem__c item = BackupService.getBackupItem(backupItemId);
        ContainerDeployService.Change change = new ContainerDeployService.Change();
        change.key = item.Id;
        change.artifactType = item.ArtifactType__c;
        change.fullName = item.FullName__c;
        change.targetVersion = item.OriginalApiVersion__c;
        change.replacementBody = BackupService.getVerifiedContent(item);
        change.allowDowngrade = true;
        try {
            return ContainerDeployService.submit(new List<ContainerDeployService.Change>{ change }, false);
        } catch (Exception e) {
            throw AccessService.error(e.getMessage());
        }
    }
    
    /** Returns null while Salesforce is still working. */
    public static RestoreResultDto checkRestore(String backupItemId, String containerId, String requestId) {
        BackupItem__c item = BackupService.getBackupItem(backupItemId);
        RestoreResultDto result = new RestoreResultDto();
        result.backupItemId = item.Id;
        result.fullName = item.FullName__c;
        try {
            ContainerDeployService.Outcome outcome = ContainerDeployService.getOutcome(requestId);
            if (!outcome.isFinished) {
                return null;
            }
            ContainerDeployService.discard(containerId);
            
            result.success = outcome.isSuccess && isRestored(item);
            if (result.success) {
                result.restoredAt = Datetime.now();
            } else {
                result.errorMessage = outcome.isSuccess
                    ? 'Salesforce reported success but the component does not match the backup.'
                    : outcome.errorFor(item.FullName__c);
            }
        } catch (Exception e) {
            throw AccessService.error(e.getMessage());
        }
        
        logAuditEvent('RestoreCompleted', new Map<String, Object>{
            'backupItemId' => item.Id,
            'fullName' => item.FullName__c,
            'success' => result.success,
            'method' => 'automatic'
        });
        return result;
    }
    
    private static Boolean isRestored(BackupItem__c item) {
        Map<String, Decimal> versions = ContainerDeployService.getCurrentVersions(new Map<String, Set<String>>{
            item.ArtifactType__c => new Set<String>{ item.FullName__c }
        });
        return versions.get(ContainerDeployService.componentKey(item.ArtifactType__c, item.FullName__c)) == item.OriginalApiVersion__c &&
            normalizeCode(getCurrentContent(item.ArtifactType__c, item.FullName__c).get('content')) == normalizeCode(BackupService.getVerifiedContent(item));
    }
    
    private static String getArtifactId(String artifactType, String fullName) {
        switch on artifactType {
            when 'ApexClass' {
                List<ApexClass> items = [SELECT Id FROM ApexClass WHERE Name = :fullName AND NamespacePrefix = null LIMIT 1];
                return items.isEmpty() ? null : items[0].Id;
            }
            when 'ApexTrigger' {
                List<ApexTrigger> items = [SELECT Id FROM ApexTrigger WHERE Name = :fullName AND NamespacePrefix = null LIMIT 1];
                return items.isEmpty() ? null : items[0].Id;
            }
            when 'ApexPage' {
                List<ApexPage> items = [SELECT Id FROM ApexPage WHERE Name = :fullName AND NamespacePrefix = null LIMIT 1];
                return items.isEmpty() ? null : items[0].Id;
            }
            when 'ApexComponent' {
                List<ApexComponent> items = [SELECT Id FROM ApexComponent WHERE Name = :fullName AND NamespacePrefix = null LIMIT 1];
                return items.isEmpty() ? null : items[0].Id;
            }
            when else {
                return null;
            }
        }
    }
    
    public static DiffResultDto getDiff(String backupItemId) {
        BackupItem__c item = [
            SELECT Id, ArtifactType__c, FullName__c
            FROM BackupItem__c
            WHERE Id = :backupItemId
        ];
        
        DiffResultDto diff = new DiffResultDto();
        diff.backupItemId = item.Id;
        diff.fullName = item.FullName__c;
        
        diff.backupContent = BackupService.getBackupContent(item.Id);
        diff.backupMetadata = BackupService.getBackupMetadata(item.Id);
        
        Map<String, String> current = getCurrentContent(item.ArtifactType__c, item.FullName__c);
        diff.currentContent = current.get('content');
        diff.currentMetadata = current.get('metadata');
        
        ContentService.DiffResultDto contentDiff = ContentService.compareDiff(
            diff.backupContent, 
            diff.currentContent
        );
        
        diff.linesAdded = contentDiff.linesAdded;
        diff.linesRemoved = contentDiff.linesRemoved;
        diff.linesChanged = contentDiff.linesChanged;
        diff.hasContentChanges = contentDiff.hasChanges;
        diff.hasMetadataChanges = diff.backupMetadata != diff.currentMetadata;
        
        return diff;
    }
    
    private static Map<String, String> getCurrentContent(String artifactType, String fullName) {
        Map<String, String> result = new Map<String, String>();
        
        switch on artifactType {
            when 'ApexClass' {
                ApexClass cls = [
                    SELECT Body, ApiVersion, Status 
                    FROM ApexClass 
                    WHERE Name = :fullName AND NamespacePrefix = null 
                    LIMIT 1
                ];
                result.put('content', cls.Body);
                result.put('metadata', generateApexClassMetadata(cls));
            }
            when 'ApexTrigger' {
                ApexTrigger trg = [
                    SELECT Body, ApiVersion, Status 
                    FROM ApexTrigger 
                    WHERE Name = :fullName AND NamespacePrefix = null 
                    LIMIT 1
                ];
                result.put('content', trg.Body);
                result.put('metadata', generateApexTriggerMetadata(trg));
            }
            when 'ApexPage' {
                ApexPage pg = [
                    SELECT Markup, ApiVersion 
                    FROM ApexPage 
                    WHERE Name = :fullName AND NamespacePrefix = null 
                    LIMIT 1
                ];
                result.put('content', pg.Markup);
                result.put('metadata', generateApexPageMetadata(pg));
            }
            when 'ApexComponent' {
                ApexComponent cmp = [
                    SELECT Markup, ApiVersion 
                    FROM ApexComponent 
                    WHERE Name = :fullName AND NamespacePrefix = null 
                    LIMIT 1
                ];
                result.put('content', cmp.Markup);
                result.put('metadata', generateApexComponentMetadata(cmp));
            }
        }
        
        return result;
    }
    
    private static String generateApexClassMetadata(ApexClass cls) {
        return '<?xml version="1.0" encoding="UTF-8"?>\n' +
               '<ApexClass xmlns="http://soap.sforce.com/2006/04/metadata">\n' +
               '    <apiVersion>' + cls.ApiVersion + '</apiVersion>\n' +
               '    <status>' + cls.Status + '</status>\n' +
               '</ApexClass>';
    }
    
    private static String generateApexTriggerMetadata(ApexTrigger trg) {
        return '<?xml version="1.0" encoding="UTF-8"?>\n' +
               '<ApexTrigger xmlns="http://soap.sforce.com/2006/04/metadata">\n' +
               '    <apiVersion>' + trg.ApiVersion + '</apiVersion>\n' +
               '    <status>' + trg.Status + '</status>\n' +
               '</ApexTrigger>';
    }
    
    private static String generateApexPageMetadata(ApexPage pg) {
        return '<?xml version="1.0" encoding="UTF-8"?>\n' +
               '<ApexPage xmlns="http://soap.sforce.com/2006/04/metadata">\n' +
               '    <apiVersion>' + pg.ApiVersion + '</apiVersion>\n' +
               '</ApexPage>';
    }
    
    private static String generateApexComponentMetadata(ApexComponent cmp) {
        return '<?xml version="1.0" encoding="UTF-8"?>\n' +
               '<ApexComponent xmlns="http://soap.sforce.com/2006/04/metadata">\n' +
               '    <apiVersion>' + cmp.ApiVersion + '</apiVersion>\n' +
               '</ApexComponent>';
    }
    
    public class ManualRestoreDto {
        @AuraEnabled public String backupItemId;
        @AuraEnabled public String fullName;
        @AuraEnabled public String artifactType;
        @AuraEnabled public String artifactId;
        @AuraEnabled public String backupContent;
        @AuraEnabled public String setupUrl;
        @AuraEnabled public Boolean success;
        @AuraEnabled public String errorMessage;
    }
    
    public static ManualRestoreDto getManualRestoreData(String backupItemId) {
        ManualRestoreDto result = new ManualRestoreDto();
        result.backupItemId = backupItemId;
        
        try {
            BackupItem__c item = [
                SELECT Id, ArtifactType__c, FullName__c
                FROM BackupItem__c
                WHERE Id = :backupItemId
            ];
            
            result.fullName = item.FullName__c;
            result.artifactType = item.ArtifactType__c;
            
            result.backupContent = BackupService.getBackupContent(item.Id);
            
            if (String.isBlank(result.backupContent)) {
                result.success = false;
                result.errorMessage = 'No backup content found for ' + item.FullName__c;
                return result;
            }
            
            result.artifactId = getArtifactId(item.ArtifactType__c, item.FullName__c);
            
            if (String.isNotBlank(result.artifactId)) {
                result.setupUrl = '/' + result.artifactId;
            }
            
            result.success = true;
            
        } catch (Exception e) {
            result.success = false;
            result.errorMessage = e.getMessage();
        }
        
        return result;
    }
    
    public class VerifyRestoreResultDto {
        @AuraEnabled public Boolean verified;
        @AuraEnabled public Boolean markedRestored;
        @AuraEnabled public String message;
        @AuraEnabled public String currentContent;
        @AuraEnabled public String backupContent;
    }
    
    public static VerifyRestoreResultDto verifyAndMarkRestored(String backupItemId) {
        VerifyRestoreResultDto result = new VerifyRestoreResultDto();
        
        try {
            BackupItem__c item = [
                SELECT Id, ArtifactType__c, FullName__c
                FROM BackupItem__c
                WHERE Id = :backupItemId
            ];
            
            String backupContent = BackupService.getBackupContent(item.Id);
            Map<String, String> currentContentMap = getCurrentContent(item.ArtifactType__c, item.FullName__c);
            String currentContent = currentContentMap.get('content');
            
            result.backupContent = backupContent;
            result.currentContent = currentContent;
            
            String normalizedBackup = normalizeCode(backupContent);
            String normalizedCurrent = normalizeCode(currentContent);
            
            if (normalizedBackup == normalizedCurrent) {
                result.verified = true;
                result.markedRestored = true;
                result.message = item.FullName__c + ' has been verified and marked as restored.';
                
                try {
                    logAuditEvent('RestoreCompleted', new Map<String, Object>{
                        'backupItemId' => backupItemId,
                        'fullName' => item.FullName__c,
                        'success' => true,
                        'method' => 'manual_verified'
                    });
                } catch (Exception e) {
                    System.debug('Failed to log audit event: ' + e.getMessage());
                }
            } else {
                result.verified = false;
                result.markedRestored = false;
                result.message = 'The current code does not match the backup. Please ensure you saved the restored code correctly.';
            }
            
        } catch (Exception e) {
            result.verified = false;
            result.markedRestored = false;
            result.message = 'Verification failed: ' + e.getMessage();
        }
        
        return result;
    }
    
    public static VerifyRestoreResultDto markAsRestoredManually(String backupItemId) {
        VerifyRestoreResultDto result = new VerifyRestoreResultDto();
        
        try {
            BackupItem__c item = [
                SELECT Id, ArtifactType__c, FullName__c
                FROM BackupItem__c
                WHERE Id = :backupItemId
            ];
            
            result.verified = false;
            result.markedRestored = true;
            result.message = item.FullName__c + ' has been marked as restored (unverified).';
            
            try {
                logAuditEvent('RestoreCompleted', new Map<String, Object>{
                    'backupItemId' => backupItemId,
                    'fullName' => item.FullName__c,
                    'success' => true,
                    'method' => 'manual_unverified'
                });
            } catch (Exception e) {
                System.debug('Failed to log audit event: ' + e.getMessage());
            }
            
        } catch (Exception e) {
            result.verified = false;
            result.markedRestored = false;
            result.message = 'Failed to mark as restored: ' + e.getMessage();
        }
        
        return result;
    }
    
    private static String normalizeCode(String code) {
        if (String.isBlank(code)) return '';
        return code.replaceAll('\\s+', ' ').trim();
    }
    
    private static void logAuditEvent(String eventType, Map<String, Object> details) {
        AuditEvent__c event = new AuditEvent__c(
            EventType__c = eventType,
            Actor__c = UserInfo.getUserId(),
            Timestamp__c = Datetime.now(),
            DetailsJson__c = JSON.serialize(details)
        );
        insert event;
    }
}
