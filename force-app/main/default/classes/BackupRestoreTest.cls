@IsTest
private class BackupRestoreTest {
    
    private static final String CLASS_NAME = 'AccessService';
    
    @TestSetup
    static void createBackup() {
        ChangePlan__c plan = new ChangePlan__c(Status__c = 'Draft', TargetApiVersion__c = '99.0');
        insert plan;
        insert new ChangeItem__c(
            ChangePlan__c = plan.Id, ArtifactType__c = 'ApexClass', FullName__c = CLASS_NAME,
            CurrentApiVersion__c = 50.0, TargetApiVersion__c = 99.0, Eligibility__c = 'Eligible', UnitNumber__c = 1
        );
        DeploymentRun__c run = new DeploymentRun__c(ChangePlan__c = plan.Id, Status__c = 'Completed');
        insert run;
        ApiVersionUpdaterController.createBackupForDeployment(run.Id);
    }
    
    private static BackupItem__c getItem() {
        return [SELECT Id, DeploymentRun__c, ContentDocumentId__c, MetadataDocumentId__c, OriginalApiVersion__c FROM BackupItem__c LIMIT 1];
    }
    
    private static ToolingApiMock useMock() {
        ToolingApiMock mock = new ToolingApiMock();
        Test.setMock(HttpCalloutMock.class, mock);
        ContainerDeployService.canSaveApexOverride = true;
        return mock;
    }
    
    @IsTest
    static void restoresSavedSourceAndOriginalVersion() {
        ToolingApiMock mock = useMock();
        mock.currentVersion = 99.0;
        BackupItem__c item = getItem();
        ApexClass current = [SELECT Body, ApiVersion FROM ApexClass WHERE Name = :CLASS_NAME AND NamespacePrefix = null];
        
        Test.startTest();
        ContainerDeployService.Submission submission = ApiVersionUpdaterController.startRestore(item.Id);
        mock.state = 'Queued';
        Assert.isNull(ApiVersionUpdaterController.checkRestore(item.Id, submission.containerId, submission.requestId));
        mock.state = 'Completed';
        RestoreService.RestoreResultDto result = ApiVersionUpdaterController.checkRestore(item.Id, submission.containerId, submission.requestId);
        Test.stopTest();
        
        Map<String, Object> member = mock.posted('ApexClassMember')[0];
        Assert.areEqual(current.Body, member.get('Body'));
        Decimal sentVersion = Decimal.valueOf(String.valueOf(((Map<String, Object>) member.get('Metadata')).get('apiVersion')));
        Assert.areEqual(current.ApiVersion, sentVersion);
        Assert.isNull(result.errorMessage);
        Assert.isTrue(result.success);
        Assert.areEqual('Restored', ApiVersionUpdaterController.getBackupItems(item.DeploymentRun__c)[0].restoreStatus);
    }
    
    @IsTest
    static void refusesAChangedBackupFile() {
        ToolingApiMock mock = useMock();
        BackupItem__c item = getItem();
        insert new ContentVersion(
            ContentDocumentId = item.ContentDocumentId__c, PathOnClient = CLASS_NAME + '.cls',
            VersionData = Blob.valueOf('public class AccessService { /* planted */ }')
        );
        Test.startTest();
        try {
            ApiVersionUpdaterController.startRestore(item.Id);
            Assert.fail('Expected an exception');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('changed after it was created'), e.getMessage());
        }
        Test.stopTest();
        Assert.areEqual(0, mock.requests.size());
    }
    
    @IsTest
    static void refusesAFileThatOnlyMatchesByTitle() {
        useMock();
        BackupItem__c item = getItem();
        item.ContentDocumentId__c = null;
        update item;
        Test.startTest();
        try {
            ApiVersionUpdaterController.startRestore(item.Id);
            Assert.fail('Expected an exception');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('restored manually'), e.getMessage());
        }
        Test.stopTest();
    }
    
    @IsTest
    static void cleanupDeletesOnlyThisBackup() {
        BackupItem__c item = getItem();
        ContentVersion sameTitle = new ContentVersion(
            Title = CLASS_NAME + '_body', PathOnClient = 'other.cls', VersionData = Blob.valueOf('from another run')
        );
        insert sameTitle;
        
        ApiVersionUpdaterController.cleanupBackup(item.DeploymentRun__c);
        
        Assert.areEqual(0, [SELECT COUNT() FROM BackupItem__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :item.ContentDocumentId__c]);
        Assert.areEqual(1, [SELECT COUNT() FROM ContentVersion WHERE Id = :sameTitle.Id]);
        Assert.areEqual(1, [SELECT COUNT() FROM AuditEvent__c WHERE EventType__c = 'BackupCleanedUp']);
    }
    
    @IsTest
    static void showsBackupDetails() {
        BackupItem__c item = getItem();
        Assert.isTrue(ApiVersionUpdaterController.getBackupContent(item.Id).contains(CLASS_NAME));
        Assert.isTrue(ApiVersionUpdaterController.getBackupMetadata(item.Id).contains('apiVersion'));
        Assert.isFalse(ApiVersionUpdaterController.getDiff(item.Id).hasContentChanges);
        Assert.isTrue(ApiVersionUpdaterController.getManualRestoreData(item.Id).success);
        Assert.isTrue(ApiVersionUpdaterController.verifyAndMarkRestored(item.Id).verified);
        Assert.areEqual(1, ApiVersionUpdaterController.getBackupSummary(item.DeploymentRun__c).totalItems);
    }
}
