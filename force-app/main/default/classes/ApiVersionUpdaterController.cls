public with sharing class ApiVersionUpdaterController {
    
    @AuraEnabled(cacheable=true)
    public static OrgContextService.OrgContextDto getOrgContext() {
        return OrgContextService.getOrgContext();
    }
    
    @AuraEnabled(cacheable=true)
    public static SettingsService.SettingsDto getSettings() {
        AccessService.requireView();
        return SettingsService.getSettings();
    }
    
    @AuraEnabled
    public static SettingsService.SettingsDto saveSettings(String settingsJson) {
        AccessService.requireAnalyze();
        return SettingsService.saveSettings(settingsJson);
    }
    
    @AuraEnabled(cacheable=true)
    public static List<String> getSupportedComponentTypes() {
        AccessService.requireView();
        return SettingsService.getSupportedComponentTypes();
    }
    
    @AuraEnabled(cacheable=true)
    public static List<String> getAvailableApiVersions() {
        AccessService.requireView();
        return SettingsService.getAvailableApiVersions();
    }
    
    @AuraEnabled(cacheable=true)
    public static Map<String, Integer> getInventoryCounts() {
        AccessService.requireView();
        return InventoryService.getInventoryCounts();
    }
    
    @AuraEnabled
    public static InventoryService.InventoryResultDto queryArtifacts(String filterJson) {
        AccessService.requireView();
        return InventoryService.queryArtifacts(filterJson);
    }
    
    @AuraEnabled(cacheable=true)
    public static Map<String, Integer> getVersionDistribution(String artifactType) {
        AccessService.requireView();
        return InventoryService.getVersionDistribution(artifactType);
    }
    
    @AuraEnabled
    public static InventoryService.ComplianceMetricsDto getComplianceMetrics(Decimal targetApiVersion, String scopePolicy) {
        AccessService.requireView();
        return InventoryService.getComplianceMetrics(targetApiVersion, scopePolicy);
    }
    
    @AuraEnabled(cacheable=true)
    public static Map<String, Map<String, Integer>> getVersionDistributionAllTypes(String scopePolicy) {
        AccessService.requireView();
        return InventoryService.getVersionDistributionAllTypes(scopePolicy);
    }
    
    @AuraEnabled
    public static InventoryService.ArtifactDto getArtifactDetails(String artifactId, String artifactType) {
        AccessService.requireView();
        return InventoryService.getArtifactDetails(artifactId, artifactType);
    }
    
    @AuraEnabled
    public static InventoryService.NonCompliantComponentsDto getNonCompliantComponents(Decimal targetApiVersion, String scopePolicy) {
        AccessService.requireView();
        return InventoryService.getNonCompliantComponents(targetApiVersion, scopePolicy);
    }
    
    @AuraEnabled
    public static ContentService.ContentDto fetchContent(String artifactId, String artifactType) {
        AccessService.requireView();
        return ContentService.fetchContent(artifactId, artifactType);
    }
    
    @AuraEnabled
    public static String startScan(String requestJson) {
        AccessService.requireAnalyze();
        return ScanService.startScan(requestJson);
    }
    
    @AuraEnabled
    public static ScanService.ScanStatusDto getScanStatus(String scanId) {
        AccessService.requireView();
        return ScanService.getScanStatus(scanId);
    }
    
    @AuraEnabled
    public static void cancelScan(String scanId) {
        AccessService.requireAnalyze();
        ScanService.cancelScan(scanId);
    }
    
    @AuraEnabled
    public static void deleteScan(String scanId) {
        AccessService.requireAnalyze();
        ScanService.deleteScan(scanId);
    }
    
    @AuraEnabled
    public static List<ScanService.ScanStatusDto> getRecentScans(Integer limitCount, Long cacheBuster) {
        AccessService.requireView();
        return ScanService.getRecentScans(limitCount, cacheBuster);
    }
    
    @AuraEnabled(cacheable=true)
    public static List<AnalysisService.FindingDto> getFindingsByScan(String scanId) {
        AccessService.requireView();
        return AnalysisService.getFindingsByScan(scanId);
    }
    
    @AuraEnabled(cacheable=true)
    public static Map<String, Integer> getFindingsSummary(String scanId) {
        AccessService.requireView();
        return AnalysisService.getFindingsSummary(scanId);
    }
    
    @AuraEnabled
    public static String createChangePlan(String scanId, String targetApiVersion, 
                                           String incrementPolicy, Boolean validateOnly,
                                           String testPolicy) {
        AccessService.requireAnalyze();
        return DeploymentService.createChangePlan(scanId, targetApiVersion, 
                                                   incrementPolicy, validateOnly, testPolicy);
    }
    
    @AuraEnabled
    public static DeploymentService.ChangePlanDto getChangePlan(String planId) {
        AccessService.requireView();
        return DeploymentService.getChangePlan(planId);
    }
    
    @AuraEnabled
    public static List<DeploymentService.ChangeItemDto> getChangeItems(String planId) {
        AccessService.requireView();
        return DeploymentService.getChangeItems(planId);
    }
    
    @AuraEnabled
    public static String executePlanWithOptions(String planId, Boolean createBackup, List<String> selectedItemIds, String testLevel, Boolean validateOnly) {
        AccessService.requireDeploy();
        return DeploymentService.executePlanWithOptions(planId, createBackup, selectedItemIds, testLevel, validateOnly);
    }
    
    @AuraEnabled
    public static void resetPlanForRetry(String planId) {
        AccessService.requireAnalyze();
        DeploymentService.resetPlanForRetry(planId);
    }
    
    @AuraEnabled
    public static void setWriteModeEnabled(Boolean enabled) {
        AccessService.requireDeploy();
        OrgContextService.setWriteModeEnabled(enabled);
    }
    
    // Backup Service Methods
    
    @AuraEnabled
    public static String createBackupForDeployment(String deploymentRunId) {
        AccessService.requireDeploy();
        return BackupService.createBackupForDeployment(deploymentRunId);
    }
    
    @AuraEnabled(cacheable=true)
    public static BackupService.BackupSummaryDto getBackupSummary(String deploymentRunId) {
        AccessService.requireView();
        return BackupService.getBackupSummary(deploymentRunId);
    }
    
    @AuraEnabled(cacheable=true)
    public static List<BackupService.BackupItemDto> getBackupItems(String deploymentRunId) {
        AccessService.requireView();
        return BackupService.getBackupItems(deploymentRunId);
    }
    
    @AuraEnabled
    public static BackupService.BackupSummaryDto getBackupSummaryByPlan(String planId) {
        AccessService.requireView();
        return BackupService.getBackupSummaryByPlan(planId);
    }
    
    @AuraEnabled
    public static List<BackupService.BackupItemDto> getBackupItemsByPlan(String planId) {
        AccessService.requireView();
        return BackupService.getBackupItemsByPlan(planId);
    }
    
    @AuraEnabled
    public static String getBackupContent(String backupItemId) {
        AccessService.requireView();
        return BackupService.getBackupContent(backupItemId);
    }
    
    @AuraEnabled
    public static String getBackupMetadata(String backupItemId) {
        AccessService.requireView();
        return BackupService.getBackupMetadata(backupItemId);
    }
    
    @AuraEnabled
    public static void cleanupBackup(String deploymentRunId) {
        AccessService.requireDeploy();
        BackupService.cleanupBackup(deploymentRunId);
    }
    
    // Restore Service Methods
    
    @AuraEnabled
    public static RestoreService.DiffResultDto getDiff(String backupItemId) {
        AccessService.requireView();
        return RestoreService.getDiff(backupItemId);
    }
    
    @AuraEnabled
    public static RestoreService.ManualRestoreDto getManualRestoreData(String backupItemId) {
        AccessService.requireView();
        return RestoreService.getManualRestoreData(backupItemId);
    }
    
    @AuraEnabled
    public static RestoreService.VerifyRestoreResultDto verifyAndMarkRestored(String backupItemId) {
        AccessService.requireDeploy();
        return RestoreService.verifyAndMarkRestored(backupItemId);
    }
    
    @AuraEnabled
    public static RestoreService.VerifyRestoreResultDto markAsRestoredManually(String backupItemId) {
        AccessService.requireDeploy();
        return RestoreService.markAsRestoredManually(backupItemId);
    }
    
    // Backup Notification Schedule Methods
    
    @AuraEnabled
    public static Map<String, Object> getBackupScheduleStatus() {
        AccessService.requireView();
        return BackupNotificationSchedulable.getScheduleStatus();
    }
    
    @AuraEnabled
    public static void toggleBackupSchedule(Boolean enable) {
        AccessService.requireDeploy();
        BackupNotificationSchedulable.toggleSchedule(enable);
    }
    
    // Session Service Methods
    
    @AuraEnabled
    public static SessionService.SessionDto getCurrentSession() {
        AccessService.requireView();
        return SessionService.getCurrentSession();
    }
    
    @AuraEnabled
    public static SessionService.SessionDto updateSessionScan(String scanId) {
        AccessService.requireView();
        return SessionService.updateSessionScan(scanId);
    }
    
    @AuraEnabled
    public static SessionService.SessionDto updateSessionPlan(String planId) {
        AccessService.requireView();
        return SessionService.updateSessionPlan(planId);
    }
    
    @AuraEnabled
    public static SessionService.SessionDto viewSessionPlan(String planId) {
        AccessService.requireView();
        return SessionService.viewSessionPlan(planId);
    }
    
    @AuraEnabled
    public static SessionService.SessionDto updateSessionDeploymentRun(String deploymentRunId) {
        AccessService.requireView();
        return SessionService.updateSessionDeploymentRun(deploymentRunId);
    }
    
    @AuraEnabled
    public static void clearSession() {
        AccessService.requireView();
        SessionService.clearSession();
    }
    
    @AuraEnabled(cacheable=true)
    public static List<SessionService.ScanSummaryDto> getScanHistory() {
        AccessService.requireView();
        return SessionService.getScanHistory();
    }
    
    @AuraEnabled(cacheable=true)
    public static List<SessionService.PlanSummaryDto> getPlanHistory() {
        AccessService.requireView();
        return SessionService.getPlanHistory();
    }
    
    @AuraEnabled
    public static Map<String, Object> getDeploymentRunDetails(String runId) {
        AccessService.requireView();
        if (String.isBlank(runId)) {
            return null;
        }
        
        List<DeploymentRun__c> runs = [
            SELECT Id, Name, Status__c, StartedAt__c, FinishedAt__c, 
                   ResultsJson__c, ValidateOnly__c, ChangePlan__c,
                   ChangePlan__r.Name, ChangePlan__r.Status__c
            FROM DeploymentRun__c
            WHERE Id = :runId
            LIMIT 1
        ];
        
        if (runs.isEmpty()) {
            return null;
        }
        
        DeploymentRun__c run = runs[0];
        
        Map<String, Object> result = new Map<String, Object>{
            'runId' => run.Id,
            'name' => run.Name,
            'status' => run.Status__c,
            'startedAt' => run.StartedAt__c,
            'finishedAt' => run.FinishedAt__c,
            'validateOnly' => run.ValidateOnly__c,
            'planId' => run.ChangePlan__c,
            'planName' => run.ChangePlan__r?.Name,
            'planStatus' => run.ChangePlan__r?.Status__c
        };
        
        if (String.isNotBlank(run.ResultsJson__c)) {
            try {
                Map<String, Object> resultsData = (Map<String, Object>) JSON.deserializeUntyped(run.ResultsJson__c);
                result.put('results', resultsData);
                
                if (resultsData.containsKey('error')) {
                    result.put('errorMessage', resultsData.get('error'));
                }
                if (resultsData.containsKey('stackTrace')) {
                    result.put('errorStackTrace', resultsData.get('stackTrace'));
                }
            } catch (Exception e) {
                result.put('resultsParseError', e.getMessage());
            }
        }
        
        return result;
    }

    @AuraEnabled
    public static Map<String, Object> getDeploymentErrorsForPlan(String planId) {
        AccessService.requireView();
        if (String.isBlank(planId)) {
            return null;
        }
        
        Map<String, Object> result = new Map<String, Object>();
        
        List<DeploymentRun__c> runs = [
            SELECT Id, Name, Status__c, StartedAt__c, FinishedAt__c, 
                   ResultsJson__c, ValidateOnly__c
            FROM DeploymentRun__c
            WHERE ChangePlan__c = :planId
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        
        if (!runs.isEmpty()) {
            DeploymentRun__c run = runs[0];
            result.put('runId', run.Id);
            result.put('runName', run.Name);
            result.put('runStatus', run.Status__c);
            result.put('runStartedAt', run.StartedAt__c);
            result.put('runFinishedAt', run.FinishedAt__c);
            
            if (String.isNotBlank(run.ResultsJson__c)) {
                try {
                    Map<String, Object> resultsData = (Map<String, Object>) JSON.deserializeUntyped(run.ResultsJson__c);
                    if (resultsData.containsKey('error')) {
                        result.put('runError', resultsData.get('error'));
                    }
                    if (resultsData.containsKey('stackTrace')) {
                        result.put('runStackTrace', resultsData.get('stackTrace'));
                    }
                } catch (Exception e) {
                    // Ignore parse errors
                }
            }
        }
        
        List<ChangeItem__c> failedItems = [
            SELECT Id, FullName__c, ArtifactType__c, ErrorDetails__c, ApplyStatus__c
            FROM ChangeItem__c
            WHERE ChangePlan__c = :planId
            AND ApplyStatus__c = 'Failed'
            ORDER BY UnitNumber__c
            LIMIT 50
        ];
        
        List<Map<String, Object>> itemErrors = new List<Map<String, Object>>();
        for (ChangeItem__c item : failedItems) {
            itemErrors.add(new Map<String, Object>{
                'id' => item.Id,
                'fullName' => item.FullName__c,
                'artifactType' => item.ArtifactType__c,
                'errorDetails' => item.ErrorDetails__c,
                'applyStatus' => item.ApplyStatus__c
            });
        }
        result.put('failedItems', itemErrors);
        result.put('failedItemCount', failedItems.size());
        
        return result;
    }

    @AuraEnabled
    public static List<Map<String, Object>> getDeploymentHistory(String planId) {
        AccessService.requireView();
        List<Map<String, Object>> historyItems = new List<Map<String, Object>>();
        
        if (String.isBlank(planId)) {
            return historyItems;
        }
        
        List<ChangeItem__c> items = [
            SELECT Id, FullName__c, ArtifactType__c, CurrentApiVersion__c, 
                   TargetApiVersion__c, ApplyStatus__c, ErrorDetails__c,
                   LastModifiedDate
            FROM ChangeItem__c
            WHERE ChangePlan__c = :planId
            AND ApplyStatus__c = 'Applied'
            ORDER BY LastModifiedDate DESC
            LIMIT 200
        ];
        
        // Collect names by type to batch query component IDs
        Map<String, Set<String>> namesByType = new Map<String, Set<String>>();
        for (ChangeItem__c item : items) {
            if (!namesByType.containsKey(item.ArtifactType__c)) {
                namesByType.put(item.ArtifactType__c, new Set<String>());
            }
            namesByType.get(item.ArtifactType__c).add(item.FullName__c);
        }
        
        // Query component IDs by type
        Map<String, Id> componentIdByKey = new Map<String, Id>();
        
        if (namesByType.containsKey('ApexClass')) {
            for (ApexClass cls : [SELECT Id, Name FROM ApexClass WHERE Name IN :namesByType.get('ApexClass')]) {
                componentIdByKey.put('ApexClass:' + cls.Name, cls.Id);
            }
        }
        if (namesByType.containsKey('ApexTrigger')) {
            for (ApexTrigger trg : [SELECT Id, Name FROM ApexTrigger WHERE Name IN :namesByType.get('ApexTrigger')]) {
                componentIdByKey.put('ApexTrigger:' + trg.Name, trg.Id);
            }
        }
        if (namesByType.containsKey('ApexPage')) {
            for (ApexPage pg : [SELECT Id, Name FROM ApexPage WHERE Name IN :namesByType.get('ApexPage')]) {
                componentIdByKey.put('ApexPage:' + pg.Name, pg.Id);
            }
        }
        if (namesByType.containsKey('ApexComponent')) {
            for (ApexComponent cmp : [SELECT Id, Name FROM ApexComponent WHERE Name IN :namesByType.get('ApexComponent')]) {
                componentIdByKey.put('ApexComponent:' + cmp.Name, cmp.Id);
            }
        }
        
        for (ChangeItem__c item : items) {
            String key = item.ArtifactType__c + ':' + item.FullName__c;
            Id componentId = componentIdByKey.get(key);
            
            historyItems.add(new Map<String, Object>{
                'id' => item.Id,
                'fullName' => item.FullName__c,
                'artifactType' => item.ArtifactType__c,
                'fromVersion' => item.CurrentApiVersion__c,
                'toVersion' => item.TargetApiVersion__c,
                'status' => item.ApplyStatus__c,
                'deployedAt' => item.LastModifiedDate,
                'componentId' => componentId
            });
        }
        
        return historyItems;
    }
    
    @AuraEnabled
    public static CodeRefactorService.CodeAnalysis analyzeClassForRefactor(String className) {
        AccessService.requireAnalyze();
        return CodeRefactorService.analyzeClass(className);
    }
    
    @AuraEnabled
    public static CodeRefactorService.RefactorResult previewRefactor(String className, String fixOption) {
        AccessService.requireAnalyze();
        return CodeRefactorService.previewRefactor(className, fixOption);
    }
    
    @AuraEnabled
    public static Map<String, Object> cleanupOrphanedContainers() {
        AccessService.requireDeploy();
        return CodeRefactorService.cleanupOrphanedContainers();
    }
    
    @AuraEnabled
    public static void markItemsAsManuallyDeployed(List<Id> itemIds) {
        AccessService.requireDeploy();
        DeploymentService.markItemsAsManuallyDeployed(itemIds);
    }
    
    @AuraEnabled
    public static ContainerDeployService.Submission startValidation(String planId, List<String> selectedItemIds) {
        AccessService.requireDeploy();
        return DeploymentService.startValidation(planId, selectedItemIds);
    }
    
    @AuraEnabled
    public static DeploymentService.ValidationStatus checkValidation(String planId, String containerId, String requestId, List<String> itemIds) {
        AccessService.requireDeploy();
        return DeploymentService.checkValidation(planId, containerId, requestId, itemIds);
    }
    
    @AuraEnabled
    public static ContainerDeployService.Submission startRestore(String backupItemId) {
        AccessService.requireDeploy();
        return RestoreService.startRestore(backupItemId);
    }
    
    @AuraEnabled
    public static RestoreService.RestoreResultDto checkRestore(String backupItemId, String containerId, String requestId) {
        AccessService.requireDeploy();
        return RestoreService.checkRestore(backupItemId, containerId, requestId);
    }
}
