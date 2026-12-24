public with sharing class BackupService {
    
    private static final Integer BACKUP_RETENTION_DAYS = 90;
    
    public class BackupItemDto {
        @AuraEnabled public String id;
        @AuraEnabled public String deploymentRunId;
        @AuraEnabled public String changeItemId;
        @AuraEnabled public String artifactType;
        @AuraEnabled public String fullName;
        @AuraEnabled public Decimal originalApiVersion;
        @AuraEnabled public String contentDocumentId;
        @AuraEnabled public String metadataDocumentId;
        @AuraEnabled public String restoreStatus;
        @AuraEnabled public Datetime backupCreatedAt;
        @AuraEnabled public Datetime restoredAt;
        @AuraEnabled public String contentHash;
        @AuraEnabled public List<String> relatedTestClasses;
    }
    
    public class BackupSummaryDto {
        @AuraEnabled public String deploymentRunId;
        @AuraEnabled public Integer totalItems;
        @AuraEnabled public Datetime backupCreatedAt;
        @AuraEnabled public Date expirationDate;
        @AuraEnabled public Boolean notificationSent;
        @AuraEnabled public Integer restoredCount;
        @AuraEnabled public Integer pendingCount;
    }
    
    public static String createBackupForDeployment(String deploymentRunId) {
        DeploymentRun__c run = [
            SELECT Id, ChangePlan__c, BackupCreatedAt__c
            FROM DeploymentRun__c 
            WHERE Id = :deploymentRunId
        ];
        
        if (run.BackupCreatedAt__c != null) {
            throw AccessService.error('Backup already exists for this deployment');
        }
        
        List<ChangeItem__c> changeItems = [
            SELECT Id, ArtifactType__c, FullName__c, CurrentApiVersion__c, Eligibility__c
            FROM ChangeItem__c
            WHERE ChangePlan__c = :run.ChangePlan__c
            AND Eligibility__c = 'Eligible'
        ];
        
        if (changeItems.isEmpty()) {
            throw AccessService.error('No eligible items to backup');
        }
        
        return createBackupForItems(deploymentRunId, changeItems);
    }
    
    public static String createBackupForSelectedItems(String deploymentRunId, List<String> selectedItemIds) {
        DeploymentRun__c run = [
            SELECT Id, ChangePlan__c, BackupCreatedAt__c
            FROM DeploymentRun__c 
            WHERE Id = :deploymentRunId
        ];
        
        if (run.BackupCreatedAt__c != null) {
            throw AccessService.error('Backup already exists for this deployment');
        }
        
        if (selectedItemIds == null || selectedItemIds.isEmpty()) {
            throw AccessService.error('No items selected for backup');
        }
        
        List<ChangeItem__c> changeItems = [
            SELECT Id, ArtifactType__c, FullName__c, CurrentApiVersion__c, Eligibility__c
            FROM ChangeItem__c
            WHERE Id IN :selectedItemIds
            AND ChangePlan__c = :run.ChangePlan__c
        ];
        
        if (changeItems.isEmpty()) {
            throw AccessService.error('No items found for backup');
        }
        
        return createBackupForItems(deploymentRunId, changeItems);
    }
    
    private static String createBackupForItems(String deploymentRunId, List<ChangeItem__c> changeItems) {
        Map<String, SourceCopy> sources = readSources(changeItems);
        List<ContentVersion> files = new List<ContentVersion>();
        
        for (ChangeItem__c item : changeItems) {
            SourceCopy source = sources.get(ContainerDeployService.componentKey(item.ArtifactType__c, item.FullName__c));
            // Deploying without a complete backup would leave nothing to restore.
            if (source == null || String.isBlank(source.content)) {
                throw AccessService.error('Could not back up ' + item.FullName__c + '. Nothing was deployed.');
            }
            files.add(new ContentVersion(
                Title = item.FullName__c + '_body',
                PathOnClient = item.FullName__c + getFileExtension(item.ArtifactType__c),
                VersionData = Blob.valueOf(source.content),
                Description = 'Backup of ' + item.ArtifactType__c + ': ' + item.FullName__c
            ));
            files.add(new ContentVersion(
                Title = item.FullName__c + '_meta',
                PathOnClient = item.FullName__c + '-meta.xml',
                VersionData = Blob.valueOf(source.metadataXml),
                Description = 'Metadata backup of ' + item.ArtifactType__c + ': ' + item.FullName__c
            ));
        }
        insert files;
        
        Map<Id, Id> documentIdByVersion = new Map<Id, Id>();
        for (ContentVersion file : [SELECT Id, ContentDocumentId FROM ContentVersion WHERE Id IN :files]) {
            documentIdByVersion.put(file.Id, file.ContentDocumentId);
        }
        
        List<BackupItem__c> backupItems = new List<BackupItem__c>();
        for (Integer i = 0; i < changeItems.size(); i++) {
            ChangeItem__c item = changeItems[i];
            SourceCopy source = sources.get(ContainerDeployService.componentKey(item.ArtifactType__c, item.FullName__c));
            backupItems.add(new BackupItem__c(
                DeploymentRun__c = deploymentRunId,
                ChangeItem__c = item.Id,
                ArtifactType__c = item.ArtifactType__c,
                FullName__c = item.FullName__c,
                OriginalApiVersion__c = source.apiVersion,
                ContentDocumentId__c = documentIdByVersion.get(files[i * 2].Id),
                MetadataDocumentId__c = documentIdByVersion.get(files[i * 2 + 1].Id),
                ContentHash__c = ContentService.computeHash(source.content),
                BackupCreatedAt__c = Datetime.now()
            ));
        }
        insert backupItems;
        
        DeploymentRun__c run = new DeploymentRun__c(Id = deploymentRunId);
        run.BackupCreatedAt__c = Datetime.now();
        run.BackupExpirationDate__c = Date.today().addDays(BACKUP_RETENTION_DAYS);
        run.BackupOwner__c = UserInfo.getUserId();
        run.BackupItemCount__c = backupItems.size();
        update run;
        
        logAuditEvent('BackupCreated', new Map<String, Object>{
            'deploymentRunId' => deploymentRunId,
            'itemCount' => backupItems.size()
        });
        
        return deploymentRunId;
    }
    
    private class SourceCopy {
        String content;
        String metadataXml;
        Decimal apiVersion;
        
        SourceCopy(String content, String metadataXml, Decimal apiVersion) {
            this.content = content;
            this.metadataXml = metadataXml;
            this.apiVersion = apiVersion;
        }
    }
    
    private static Map<String, SourceCopy> readSources(List<ChangeItem__c> changeItems) {
        Set<String> names = new Set<String>();
        Set<String> types = new Set<String>();
        for (ChangeItem__c item : changeItems) {
            names.add(item.FullName__c);
            types.add(item.ArtifactType__c);
        }
        
        Map<String, SourceCopy> sources = new Map<String, SourceCopy>();
        if (types.contains('ApexClass')) {
            for (ApexClass cls : [SELECT Name, Body, ApiVersion, Status FROM ApexClass WHERE Name IN :names AND NamespacePrefix = null]) {
                sources.put(ContainerDeployService.componentKey('ApexClass', cls.Name), new SourceCopy(cls.Body, generateApexClassMetadata(cls), cls.ApiVersion));
            }
        }
        if (types.contains('ApexTrigger')) {
            for (ApexTrigger trg : [SELECT Name, Body, ApiVersion, Status FROM ApexTrigger WHERE Name IN :names AND NamespacePrefix = null]) {
                sources.put(ContainerDeployService.componentKey('ApexTrigger', trg.Name), new SourceCopy(trg.Body, generateApexTriggerMetadata(trg), trg.ApiVersion));
            }
        }
        if (types.contains('ApexPage')) {
            for (ApexPage pg : [SELECT Name, Markup, ApiVersion FROM ApexPage WHERE Name IN :names AND NamespacePrefix = null]) {
                sources.put(ContainerDeployService.componentKey('ApexPage', pg.Name), new SourceCopy(pg.Markup, generateApexPageMetadata(pg), pg.ApiVersion));
            }
        }
        if (types.contains('ApexComponent')) {
            for (ApexComponent cmp : [SELECT Name, Markup, ApiVersion FROM ApexComponent WHERE Name IN :names AND NamespacePrefix = null]) {
                sources.put(ContainerDeployService.componentKey('ApexComponent', cmp.Name), new SourceCopy(cmp.Markup, generateApexComponentMetadata(cmp), cmp.ApiVersion));
            }
        }
        return sources;
    }
    
    private static String getFileExtension(String artifactType) {
        Map<String, String> extensions = new Map<String, String>{
            'ApexClass' => '.cls',
            'ApexTrigger' => '.trigger',
            'ApexPage' => '.page',
            'ApexComponent' => '.component'
        };
        return extensions.get(artifactType);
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
               '    <availableInTouch>false</availableInTouch>\n' +
               '    <confirmationTokenRequired>false</confirmationTokenRequired>\n' +
               '</ApexPage>';
    }
    
    private static String generateApexComponentMetadata(ApexComponent cmp) {
        return '<?xml version="1.0" encoding="UTF-8"?>\n' +
               '<ApexComponent xmlns="http://soap.sforce.com/2006/04/metadata">\n' +
               '    <apiVersion>' + cmp.ApiVersion + '</apiVersion>\n' +
               '</ApexComponent>';
    }
    
    public static BackupSummaryDto getBackupSummary(String deploymentRunId) {
        DeploymentRun__c run = [
            SELECT Id, BackupCreatedAt__c, BackupExpirationDate__c, 
                   BackupNotificationSent__c, BackupItemCount__c
            FROM DeploymentRun__c 
            WHERE Id = :deploymentRunId
        ];
        
        BackupSummaryDto summary = new BackupSummaryDto();
        summary.deploymentRunId = run.Id;
        summary.backupCreatedAt = run.BackupCreatedAt__c;
        summary.expirationDate = run.BackupExpirationDate__c;
        summary.notificationSent = run.BackupNotificationSent__c;
        summary.totalItems = Integer.valueOf(run.BackupItemCount__c);
        
        List<BackupItem__c> backupItems = [SELECT Id FROM BackupItem__c WHERE DeploymentRun__c = :deploymentRunId];
        Set<Id> backupItemIds = new Set<Id>();
        for (BackupItem__c item : backupItems) {
            backupItemIds.add(item.Id);
        }
        
        Integer restoredCount = getRestoreEventsForBackupItems(backupItemIds).size();
        
        summary.restoredCount = restoredCount;
        summary.pendingCount = backupItems.size() - restoredCount;
        
        return summary;
    }
    
    public static List<BackupItemDto> getBackupItems(String deploymentRunId) {
        List<BackupItemDto> items = new List<BackupItemDto>();
        
        List<BackupItem__c> backupItems = [
            SELECT Id, DeploymentRun__c, ArtifactType__c, FullName__c, OriginalApiVersion__c, CreatedDate
            FROM BackupItem__c
            WHERE DeploymentRun__c = :deploymentRunId
            ORDER BY FullName__c
        ];
        
        Set<Id> backupItemIds = new Set<Id>();
        for (BackupItem__c item : backupItems) {
            backupItemIds.add(item.Id);
        }
        
        Map<Id, AuditEvent__c> restoreEvents = getRestoreEventsForBackupItems(backupItemIds);
        
        for (BackupItem__c item : backupItems) {
            BackupItemDto dto = new BackupItemDto();
            dto.id = item.Id;
            dto.deploymentRunId = item.DeploymentRun__c;
            dto.artifactType = item.ArtifactType__c;
            dto.fullName = item.FullName__c;
            dto.originalApiVersion = item.OriginalApiVersion__c;
            dto.backupCreatedAt = item.CreatedDate;
            
            if (restoreEvents.containsKey(item.Id)) {
                dto.restoreStatus = 'Restored';
                dto.restoredAt = restoreEvents.get(item.Id).Timestamp__c;
            } else {
                dto.restoreStatus = 'NotRestored';
            }
            
            items.add(dto);
        }
        
        return items;
    }
    
    private static Map<Id, AuditEvent__c> getRestoreEventsForBackupItems(Set<Id> backupItemIds) {
        Map<Id, AuditEvent__c> result = new Map<Id, AuditEvent__c>();
        
        for (AuditEvent__c event : [
            SELECT Id, DetailsJson__c, Timestamp__c
            FROM AuditEvent__c
            WHERE EventType__c = 'RestoreCompleted'
            ORDER BY Timestamp__c DESC
        ]) {
            if (String.isNotBlank(event.DetailsJson__c)) {
                try {
                    Map<String, Object> details = (Map<String, Object>) JSON.deserializeUntyped(event.DetailsJson__c);
                    String backupItemId = (String) details.get('backupItemId');
                    Boolean success = details.get('success') == true;
                    
                    if (String.isNotBlank(backupItemId) && success && backupItemIds.contains(Id.valueOf(backupItemId))) {
                        if (!result.containsKey(Id.valueOf(backupItemId))) {
                            result.put(Id.valueOf(backupItemId), event);
                        }
                    }
                } catch (Exception e) {
                    System.debug('Error parsing audit event: ' + e.getMessage());
                }
            }
        }
        
        return result;
    }
    
    public static BackupSummaryDto getBackupSummaryByPlan(String planId) {
        List<DeploymentRun__c> runs = [
            SELECT Id, BackupCreatedAt__c, BackupExpirationDate__c, 
                   BackupNotificationSent__c, BackupItemCount__c
            FROM DeploymentRun__c 
            WHERE ChangePlan__c = :planId
            AND BackupItemCount__c > 0
            ORDER BY CreatedDate DESC
        ];
        
        if (runs.isEmpty()) {
            return null;
        }
        
        BackupSummaryDto summary = new BackupSummaryDto();
        summary.deploymentRunId = runs[0].Id;
        summary.backupCreatedAt = runs[0].BackupCreatedAt__c;
        summary.expirationDate = runs[0].BackupExpirationDate__c;
        summary.notificationSent = runs[0].BackupNotificationSent__c;
        
        Set<Id> runIds = new Set<Id>();
        for (DeploymentRun__c run : runs) {
            runIds.add(run.Id);
        }
        
        List<BackupItem__c> backupItems = [SELECT Id FROM BackupItem__c WHERE DeploymentRun__c IN :runIds];
        Set<Id> backupItemIds = new Set<Id>();
        for (BackupItem__c item : backupItems) {
            backupItemIds.add(item.Id);
        }
        
        Integer restoredCount = getRestoreEventsForBackupItems(backupItemIds).size();
        
        summary.totalItems = backupItems.size();
        summary.restoredCount = restoredCount;
        summary.pendingCount = backupItems.size() - restoredCount;
        
        return summary;
    }
    
    public static List<BackupItemDto> getBackupItemsByPlan(String planId) {
        List<BackupItemDto> items = new List<BackupItemDto>();
        
        Set<Id> runIds = new Set<Id>();
        for (DeploymentRun__c run : [
            SELECT Id FROM DeploymentRun__c 
            WHERE ChangePlan__c = :planId
            AND BackupItemCount__c > 0
        ]) {
            runIds.add(run.Id);
        }
        
        if (runIds.isEmpty()) {
            return items;
        }
        
        List<BackupItem__c> backupItems = [
            SELECT Id, DeploymentRun__c, ArtifactType__c, FullName__c, OriginalApiVersion__c, CreatedDate
            FROM BackupItem__c
            WHERE DeploymentRun__c IN :runIds
            ORDER BY FullName__c
        ];
        
        Set<Id> backupItemIds = new Set<Id>();
        for (BackupItem__c item : backupItems) {
            backupItemIds.add(item.Id);
        }
        
        Map<Id, AuditEvent__c> restoreEvents = getRestoreEventsForBackupItems(backupItemIds);
        
        for (BackupItem__c item : backupItems) {
            BackupItemDto dto = new BackupItemDto();
            dto.id = item.Id;
            dto.deploymentRunId = item.DeploymentRun__c;
            dto.artifactType = item.ArtifactType__c;
            dto.fullName = item.FullName__c;
            dto.originalApiVersion = item.OriginalApiVersion__c;
            dto.backupCreatedAt = item.CreatedDate;
            
            if (restoreEvents.containsKey(item.Id)) {
                dto.restoreStatus = 'Restored';
                dto.restoredAt = restoreEvents.get(item.Id).Timestamp__c;
            } else {
                dto.restoreStatus = 'NotRestored';
            }
            
            items.add(dto);
        }
        
        return items;
    }
    
    public static String getBackupContent(String backupItemId) {
        BackupItem__c item = getBackupItem(backupItemId);
        return readFile(item.ContentDocumentId__c, item.FullName__c + '_body');
    }
    
    public static String getBackupMetadata(String backupItemId) {
        BackupItem__c item = getBackupItem(backupItemId);
        return readFile(item.MetadataDocumentId__c, item.FullName__c + '_meta');
    }
    
    /**
     * Source for an automatic restore. It is written back to the org, so it must be the
     * exact file this app saved: a file is never chosen by title, and its hash must match.
     */
    public static String getVerifiedContent(BackupItem__c item) {
        if (String.isBlank(item.ContentDocumentId__c) || String.isBlank(item.ContentHash__c) || item.OriginalApiVersion__c == null) {
            throw AccessService.error('This backup was made by an earlier version of the app and can only be restored manually.');
        }
        String content = readFile(item.ContentDocumentId__c, null);
        if (String.isBlank(content)) {
            throw AccessService.error('The backup file was deleted or is not shared with you.');
        }
        if (ContentService.computeHash(content) != item.ContentHash__c) {
            throw AccessService.error('The backup file was changed after it was created, so it was not restored.');
        }
        return content;
    }
    
    public static BackupItem__c getBackupItem(String backupItemId) {
        return [
            SELECT Id, ArtifactType__c, FullName__c, DeploymentRun__c, OriginalApiVersion__c,
                   ContentDocumentId__c, MetadataDocumentId__c, ContentHash__c
            FROM BackupItem__c
            WHERE Id = :backupItemId
        ];
    }
    
    // The title lookup is only for viewing backups made before file Ids were stored.
    private static String readFile(String documentId, String legacyTitle) {
        List<ContentVersion> files = String.isNotBlank(documentId)
            ? [
                SELECT VersionData FROM ContentVersion
                WHERE ContentDocumentId = :documentId AND IsLatest = true
            ]
            : [
                SELECT VersionData FROM ContentVersion
                WHERE Title = :legacyTitle AND IsLatest = true
                ORDER BY CreatedDate DESC LIMIT 1
            ];
        return files.isEmpty() ? '' : files[0].VersionData.toString();
    }
    
    /** Deletes this run's files only. Files from earlier app versions have no stored Id and are kept. */
    public static void cleanupBackup(String deploymentRunId) {
        List<BackupItem__c> items = [
            SELECT Id, ContentDocumentId__c, MetadataDocumentId__c
            FROM BackupItem__c
            WHERE DeploymentRun__c = :deploymentRunId
        ];
        
        Set<String> documentIds = new Set<String>();
        for (BackupItem__c item : items) {
            documentIds.add(item.ContentDocumentId__c);
            documentIds.add(item.MetadataDocumentId__c);
        }
        documentIds.remove(null);
        if (!documentIds.isEmpty()) {
            delete [SELECT Id FROM ContentDocument WHERE Id IN :documentIds];
        }
        
        delete items;
        
        update new DeploymentRun__c(
            Id = deploymentRunId,
            BackupCleanedUp__c = true
        );
        
        logAuditEvent('BackupCleanedUp', new Map<String, Object>{
            'deploymentRunId' => deploymentRunId,
            'itemsDeleted' => items.size()
        });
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
