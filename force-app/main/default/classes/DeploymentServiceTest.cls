@IsTest
private class DeploymentServiceTest {
    
    // The update result is confirmed by query, so the tests use a class that ships with the app.
    private static final String CLASS_NAME = 'AccessService';
    private static final Decimal REACHED_VERSION = 60.0;
    private static final Decimal UNREACHED_VERSION = 99.0;
    
    private static ChangePlan__c createPlan(Decimal target) {
        ChangePlan__c plan = new ChangePlan__c(Status__c = 'Draft', TargetApiVersion__c = String.valueOf(target), ValidationMode__c = 'Deploy');
        insert plan;
        return plan;
    }
    
    private static ChangeItem__c createItem(ChangePlan__c plan, String fullName, Decimal target) {
        ChangeItem__c item = new ChangeItem__c(
            ChangePlan__c = plan.Id, ArtifactType__c = 'ApexClass', FullName__c = fullName,
            CurrentApiVersion__c = 50.0, TargetApiVersion__c = target,
            Eligibility__c = 'Eligible', UnitNumber__c = 1, ApplyStatus__c = 'Pending'
        );
        insert item;
        return item;
    }
    
    private static ToolingApiMock useMock() {
        ToolingApiMock mock = new ToolingApiMock();
        Test.setMock(HttpCalloutMock.class, mock);
        ContainerDeployService.canSaveApexOverride = true;
        return mock;
    }
    
    private static ChangeItem__c reload(ChangeItem__c item) {
        return [SELECT ApplyStatus__c, ErrorDetails__c FROM ChangeItem__c WHERE Id = :item.Id];
    }
    
    @IsTest
    static void updatesTheVersionAndTakesABackup() {
        useMock();
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, REACHED_VERSION);
        
        Test.startTest();
        String runId = ApiVersionUpdaterController.executePlanWithOptions(plan.Id, true, new List<String>{ item.Id }, null, false);
        Test.stopTest();
        
        // The message argument of an assertion cannot be null, so the error gets its own check.
        Assert.isNull(reload(item).ErrorDetails__c);
        Assert.areEqual('Applied', reload(item).ApplyStatus__c);
        Assert.areEqual('Completed', [SELECT Status__c FROM DeploymentRun__c WHERE Id = :runId].Status__c);
        Assert.areEqual('Deployed', [SELECT Status__c FROM ChangePlan__c WHERE Id = :plan.Id].Status__c);
        Assert.areEqual(1, [SELECT COUNT() FROM BackupItem__c WHERE DeploymentRun__c = :runId AND ContentHash__c != null AND ContentDocumentId__c != null]);
    }
    
    @IsTest
    static void sendsCompleteMetadataAndSource() {
        ToolingApiMock mock = useMock();
        ContainerDeployService.Change change = new ContainerDeployService.Change();
        change.key = 'a';
        change.artifactType = 'ApexClass';
        change.fullName = CLASS_NAME;
        change.targetVersion = 67.0;
        change.recordInHeader = true;
        
        Test.startTest();
        ContainerDeployService.Submission submission = ContainerDeployService.submit(new List<ContainerDeployService.Change>{ change }, false);
        Test.stopTest();
        
        Assert.areEqual(new List<String>{ 'a' }, submission.submittedKeys);
        Map<String, Object> member = mock.posted('ApexClassMember')[0];
        Map<String, Object> metadata = (Map<String, Object>) member.get('Metadata');
        Assert.areEqual('67.0', String.valueOf(metadata.get('apiVersion')));
        Assert.areEqual('Inactive', metadata.get('status'));
        Assert.isNotNull(metadata.get('packageVersions'));
        Assert.isTrue(((String) member.get('Body')).endsWith(mock.source));
        Assert.areEqual(false, mock.posted('ContainerAsyncRequest')[0].get('IsCheckOnly'));
        Assert.isTrue(mock.requests[mock.requests.size() - 1].getEndpoint().contains('/v67.0/'));
    }
    
    @IsTest
    static void doesNotDowngradeAComponentThatIsAlreadyNewer() {
        ToolingApiMock mock = useMock();
        mock.currentVersion = 66.0;
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, REACHED_VERSION);
        Test.startTest();
        ApiVersionUpdaterController.executePlanWithOptions(plan.Id, false, new List<String>{ item.Id }, 'NoTestRun', false);
        Test.stopTest();
        Assert.areEqual('Skipped', reload(item).ApplyStatus__c);
    }
    
    @IsTest
    static void reportsCompileErrorsByComponent() {
        ToolingApiMock mock = useMock();
        mock.state = 'Failed';
        // Salesforce can return one failure as an object rather than a list.
        mock.componentFailures = new Map<String, Object>{
            'fullName' => CLASS_NAME, 'lineNumber' => 7, 'problem' => 'Method does not exist', 'problemType' => 'Error'
        };
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, REACHED_VERSION);
        ChangeItem__c other = createItem(plan, 'ToolingApiService', REACHED_VERSION);
        
        Test.startTest();
        String runId = ApiVersionUpdaterController.executePlanWithOptions(plan.Id, false, new List<String>{ item.Id, other.Id }, null, false);
        Test.stopTest();
        
        Assert.areEqual('Line 7: Method does not exist', reload(item).ErrorDetails__c);
        Assert.areEqual('Failed', reload(other).ApplyStatus__c);
        Assert.isTrue(reload(other).ErrorDetails__c.contains('group it was submitted with failed'));
        Assert.areEqual('Failed', [SELECT Status__c FROM DeploymentRun__c WHERE Id = :runId].Status__c);
        Assert.isNotNull(ApiVersionUpdaterController.getDeploymentErrorsForPlan(plan.Id));
    }
    
    @IsTest
    static void doesNotClaimSuccessWhenTheVersionDidNotChange() {
        useMock();
        ChangePlan__c plan = createPlan(UNREACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, UNREACHED_VERSION);
        Test.startTest();
        ApiVersionUpdaterController.executePlanWithOptions(plan.Id, false, new List<String>{ item.Id }, null, false);
        Test.stopTest();
        Assert.areEqual('Failed', reload(item).ApplyStatus__c);
    }
    
    @IsTest
    static void validateOnlyRunDoesNotMarkItemsApplied() {
        useMock();
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, REACHED_VERSION);
        Test.startTest();
        ApiVersionUpdaterController.executePlanWithOptions(plan.Id, false, new List<String>{ item.Id }, null, true);
        Test.stopTest();
        Assert.areEqual('Validated', reload(item).ApplyStatus__c);
        Assert.areEqual('Validated', [SELECT Status__c FROM ChangePlan__c WHERE Id = :plan.Id].Status__c);
    }
    
    @IsTest
    static void refusesToRunInProduction() {
        useMock();
        ContainerDeployService.canSaveApexOverride = false;
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, REACHED_VERSION);
        try {
            ApiVersionUpdaterController.executePlanWithOptions(plan.Id, false, new List<String>{ item.Id }, null, false);
            Assert.fail('Expected an exception');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('production'), e.getMessage());
        }
        Assert.areEqual(0, [SELECT COUNT() FROM DeploymentRun__c]);
    }
    
    @IsTest
    static void ignoresItemsFromAnotherPlan() {
        useMock();
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c foreignItem = createItem(createPlan(REACHED_VERSION), CLASS_NAME, REACHED_VERSION);
        try {
            ApiVersionUpdaterController.executePlanWithOptions(plan.Id, false, new List<String>{ foreignItem.Id }, null, false);
            Assert.fail('Expected an exception');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('No eligible items'), e.getMessage());
        }
    }
    
    @IsTest
    static void validationReturnsErrorsByItem() {
        ToolingApiMock mock = useMock();
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, REACHED_VERSION);
        List<String> ids = new List<String>{ item.Id };
        
        Test.startTest();
        ContainerDeployService.Submission submission = ApiVersionUpdaterController.startValidation(plan.Id, ids);
        Assert.areEqual(true, mock.posted('ContainerAsyncRequest')[0].get('IsCheckOnly'));
        
        mock.state = 'Queued';
        Assert.isFalse(ApiVersionUpdaterController.checkValidation(plan.Id, submission.containerId, submission.requestId, ids).isFinished);
        
        mock.state = 'Failed';
        mock.componentFailures = new List<Object>{
            new Map<String, Object>{ 'fullName' => CLASS_NAME, 'problem' => 'Broken' },
            new Map<String, Object>{ 'fullName' => CLASS_NAME, 'problem' => 'Only a warning', 'problemType' => 'Warning' }
        };
        DeploymentService.ValidationStatus status = ApiVersionUpdaterController.checkValidation(plan.Id, submission.containerId, submission.requestId, ids);
        Test.stopTest();
        
        Assert.isTrue(status.isFinished);
        Assert.areEqual('Broken', status.errors.get(item.Id));
        Assert.areEqual(1, mock.count('DELETE'));
    }
    
    @IsTest
    static void retryKeepsDeploymentHistory() {
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c applied = createItem(plan, CLASS_NAME, REACHED_VERSION);
        ChangeItem__c failed = createItem(plan, 'ToolingApiService', REACHED_VERSION);
        applied.ApplyStatus__c = 'Applied';
        failed.ApplyStatus__c = 'Failed';
        update new List<ChangeItem__c>{ applied, failed };
        
        ApiVersionUpdaterController.resetPlanForRetry(plan.Id);
        
        Assert.areEqual('Applied', reload(applied).ApplyStatus__c);
        Assert.areEqual('Pending', reload(failed).ApplyStatus__c);
        Assert.areEqual(1, ApiVersionUpdaterController.getDeploymentHistory(plan.Id).size());
    }
    
    @IsTest
    static void refusesToResetAPlanThatIsStillDeploying() {
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        plan.Status__c = 'Executing';
        update plan;
        insert new DeploymentRun__c(ChangePlan__c = plan.Id, Status__c = 'Running', StartedAt__c = Datetime.now());
        try {
            ApiVersionUpdaterController.resetPlanForRetry(plan.Id);
            Assert.fail('Expected an exception');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('still being deployed'), e.getMessage());
        }
    }
    
    @IsTest
    static void manualUpdateIsCheckedBeforeItIsRecorded() {
        ChangePlan__c plan = createPlan(REACHED_VERSION);
        ChangeItem__c item = createItem(plan, CLASS_NAME, UNREACHED_VERSION);
        try {
            ApiVersionUpdaterController.markItemsAsManuallyDeployed(new List<Id>{ item.Id });
            Assert.fail('Expected an exception');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains(CLASS_NAME), e.getMessage());
        }
        
        item.TargetApiVersion__c = REACHED_VERSION;
        update item;
        ApiVersionUpdaterController.markItemsAsManuallyDeployed(new List<Id>{ item.Id });
        Assert.areEqual('Applied', reload(item).ApplyStatus__c);
        Assert.areEqual('Deployed', [SELECT Status__c FROM ChangePlan__c WHERE Id = :plan.Id].Status__c);
    }
    
    @IsTest
    static void planBlocksInstalledPackageComponents() {
        Scan__c scan = new Scan__c(Status__c = 'Completed', TargetApiVersion__c = '60.0');
        insert scan;
        insert new List<ArtifactSnapshot__c>{
            new ArtifactSnapshot__c(Scan__c = scan.Id, ArtifactType__c = 'ApexClass', FullName__c = 'Mine', ApiVersion__c = 58.0),
            new ArtifactSnapshot__c(Scan__c = scan.Id, ArtifactType__c = 'ApexClass', FullName__c = 'npsp.Theirs', NamespacePrefix__c = 'npsp', ApiVersion__c = 58.0)
        };
        String planId = ApiVersionUpdaterController.createChangePlan(scan.Id, '60.0', 'AllowJumps', false, 'RunLocalTests');
        DeploymentService.ChangePlanDto plan = ApiVersionUpdaterController.getChangePlan(planId);
        Assert.areEqual(1, plan.eligibleItems);
        Assert.areEqual(1, plan.blockedItems);
    }
}
