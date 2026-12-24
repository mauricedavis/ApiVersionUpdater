public with sharing class DeploymentService {
    
    public class ChangePlanDto {
        @AuraEnabled public String id;
        @AuraEnabled public String status;
        @AuraEnabled public String scanId;
        @AuraEnabled public String targetApiVersion;
        @AuraEnabled public String incrementPolicy;
        @AuraEnabled public Boolean validateOnly;
        @AuraEnabled public String testPolicy;
        @AuraEnabled public Integer totalItems;
        @AuraEnabled public Integer eligibleItems;
        @AuraEnabled public Integer blockedItems;
    }
    
    public class ChangeItemDto {
        @AuraEnabled public String id;
        @AuraEnabled public String changePlanId;
        @AuraEnabled public String artifactType;
        @AuraEnabled public String fullName;
        @AuraEnabled public Decimal currentApiVersion;
        @AuraEnabled public Decimal targetApiVersion;
        @AuraEnabled public String eligibility;
        @AuraEnabled public String blockReason;
        @AuraEnabled public Integer unitNumber;
        @AuraEnabled public String applyStatus;
        @AuraEnabled public String errorDetails;
    }
    
    public static String createChangePlan(String scanId, String targetApiVersion, 
                                           String incrementPolicy, Boolean validateOnly,
                                           String testPolicy) {
        List<ArtifactSnapshot__c> snapshots = [
            SELECT Id, ArtifactType__c, FullName__c, ApiVersion__c, NamespacePrefix__c
            FROM ArtifactSnapshot__c
            WHERE Scan__c = :scanId
        ];
        
        if (snapshots.isEmpty()) {
            throw AccessService.error('No artifacts found in scan');
        }
        
        Decimal targetVersion = Decimal.valueOf(targetApiVersion);
        
        Set<Id> snapshotIds = new Set<Id>();
        for (ArtifactSnapshot__c snap : snapshots) {
            snapshotIds.add(snap.Id);
        }
        
        Map<Id, Integer> blockingFindingsMap = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT ArtifactSnapshot__c snapId, COUNT(Id) cnt
            FROM Finding__c
            WHERE ArtifactSnapshot__c IN :snapshotIds
            AND IsBlocking__c = true
            GROUP BY ArtifactSnapshot__c
        ]) {
            Id snapId = (Id) ar.get('snapId');
            Integer count = (Integer) ar.get('cnt');
            blockingFindingsMap.put(snapId, count);
        }
        
        ChangePlan__c plan = new ChangePlan__c(
            Status__c = 'Draft',
            CreatedFromScan__c = scanId,
            TargetApiVersion__c = targetApiVersion,
            IncrementPolicy__c = incrementPolicy,
            ValidationMode__c = validateOnly ? 'ValidateOnly' : 'Deploy',
            TestPolicy__c = testPolicy
        );
        insert plan;
        
        List<ChangeItem__c> items = new List<ChangeItem__c>();
        Integer unitNumber = 1;
        
        for (ArtifactSnapshot__c snap : snapshots) {
            if (snap.ApiVersion__c >= targetVersion) {
                continue;
            }
            
            ChangeItem__c item = new ChangeItem__c(
                ChangePlan__c = plan.Id,
                ArtifactType__c = snap.ArtifactType__c,
                FullName__c = snap.FullName__c,
                CurrentApiVersion__c = snap.ApiVersion__c,
                TargetApiVersion__c = targetVersion,
                Eligibility__c = 'Eligible',
                UnitNumber__c = unitNumber++,
                ApplyStatus__c = 'Pending'
            );
            
            Decimal delta = targetVersion - snap.ApiVersion__c;
            if (incrementPolicy == 'IncrementalOnly' && delta > 6) {
                item.Eligibility__c = 'Blocked';
                item.BlockReason__c = 'Version jump exceeds incremental policy limit (max 6)';
            }
            
            Integer blockingFindings = blockingFindingsMap.containsKey(snap.Id) 
                ? blockingFindingsMap.get(snap.Id) 
                : 0;
            
            if (blockingFindings > 0) {
                item.Eligibility__c = 'Blocked';
                item.BlockReason__c = 'Has ' + blockingFindings + ' blocking finding(s)';
            }
            
            if (String.isNotBlank(snap.NamespacePrefix__c)) {
                item.Eligibility__c = 'Blocked';
                item.BlockReason__c = 'Installed package components can only be updated by their publisher';
            }
            
            items.add(item);
        }
        
        if (!items.isEmpty()) {
            insert items;
        }
        
        updatePlanSummary(plan.Id);
        
        logAuditEvent('ChangePlanCreated', new Map<String, Object>{
            'planId' => plan.Id,
            'scanId' => scanId,
            'targetVersion' => targetApiVersion,
            'itemCount' => items.size()
        });
        
        return plan.Id;
    }
    
    public static ChangePlanDto getChangePlan(String planId) {
        ChangePlan__c plan = [
            SELECT Id, Status__c, CreatedFromScan__c, TargetApiVersion__c,
                   IncrementPolicy__c, ValidationMode__c, TestPolicy__c, SummaryJson__c
            FROM ChangePlan__c 
            WHERE Id = :planId
        ];
        
        ChangePlanDto dto = new ChangePlanDto();
        dto.id = plan.Id;
        dto.status = plan.Status__c;
        dto.scanId = plan.CreatedFromScan__c;
        dto.targetApiVersion = plan.TargetApiVersion__c;
        dto.incrementPolicy = plan.IncrementPolicy__c;
        dto.validateOnly = plan.ValidationMode__c == 'ValidateOnly';
        dto.testPolicy = plan.TestPolicy__c;
        
        dto.totalItems = [SELECT COUNT() FROM ChangeItem__c WHERE ChangePlan__c = :planId];
        dto.eligibleItems = [
            SELECT COUNT() FROM ChangeItem__c 
            WHERE ChangePlan__c = :planId AND Eligibility__c = 'Eligible'
        ];
        dto.blockedItems = [
            SELECT COUNT() FROM ChangeItem__c 
            WHERE ChangePlan__c = :planId AND Eligibility__c = 'Blocked'
        ];
        
        return dto;
    }
    
    public static List<ChangeItemDto> getChangeItems(String planId) {
        List<ChangeItemDto> dtos = new List<ChangeItemDto>();
        
        for (ChangeItem__c item : [
            SELECT Id, ChangePlan__c, ArtifactType__c, FullName__c,
                   CurrentApiVersion__c, TargetApiVersion__c, Eligibility__c,
                   BlockReason__c, UnitNumber__c, ApplyStatus__c, ErrorDetails__c
            FROM ChangeItem__c
            WHERE ChangePlan__c = :planId
            ORDER BY UnitNumber__c
        ]) {
            ChangeItemDto dto = new ChangeItemDto();
            dto.id = item.Id;
            dto.changePlanId = item.ChangePlan__c;
            dto.artifactType = item.ArtifactType__c;
            dto.fullName = item.FullName__c;
            dto.currentApiVersion = item.CurrentApiVersion__c;
            dto.targetApiVersion = item.TargetApiVersion__c;
            dto.eligibility = item.Eligibility__c;
            dto.blockReason = item.BlockReason__c;
            dto.unitNumber = Integer.valueOf(item.UnitNumber__c);
            dto.applyStatus = item.ApplyStatus__c;
            dto.errorDetails = item.ErrorDetails__c;
            dtos.add(dto);
        }
        
        return dtos;
    }
    
    /** Files and source are held in memory while the backup is taken. */
    private static final Integer MAX_ITEMS_PER_RUN = 100;
    private static final Integer STALE_RUN_MINUTES = 60;
    
    public static String executePlanWithOptions(String planId, Boolean createBackup, List<String> selectedItemIds, String testLevel, Boolean validateOnlyOverride) {
        if (String.isNotBlank(testLevel) && testLevel != 'NoTestRun') {
            throw AccessService.error('Salesforce cannot run tests as part of this type of update. Run your Apex tests after the update finishes.');
        }
        
        ChangePlan__c plan = [
            SELECT Id, Status__c, ValidationMode__c
            FROM ChangePlan__c 
            WHERE Id = :planId
            FOR UPDATE
        ];
        if (plan.Status__c != 'Draft' && plan.Status__c != 'Ready' && plan.Status__c != 'Validated') {
            throw AccessService.error('Plan cannot be executed in status: ' + plan.Status__c);
        }
        
        Boolean validateOnly = validateOnlyOverride != null ? validateOnlyOverride : plan.ValidationMode__c == 'ValidateOnly';
        if (!validateOnly && !ContainerDeployService.canSaveApex()) {
            throw AccessService.error('Salesforce does not allow Apex to be changed directly in a production org. Update a sandbox, then deploy to production with your normal release process.');
        }
        
        List<ChangeItem__c> items = getSelectedItems(planId, selectedItemIds);
        if (items.isEmpty()) {
            throw AccessService.error('No eligible items were selected');
        }
        if (items.size() > MAX_ITEMS_PER_RUN) {
            throw AccessService.error('Select at most ' + MAX_ITEMS_PER_RUN + ' components per run. ' + items.size() + ' are selected.');
        }
        
        DeploymentRun__c run = new DeploymentRun__c(
            ChangePlan__c = planId,
            Status__c = 'Queued',
            StartedAt__c = Datetime.now(),
            ValidateOnly__c = validateOnly,
            TestPolicy__c = 'NoTestRun'
        );
        insert run;
        
        List<Id> itemIds = new List<Id>(new Map<Id, ChangeItem__c>(items).keySet());
        if (createBackup == true) {
            BackupService.createBackupForSelectedItems(run.Id, itemIds);
        }
        
        plan.ValidationMode__c = validateOnly ? 'ValidateOnly' : 'Deploy';
        plan.Status__c = 'Executing';
        update plan;
        
        logAuditEvent('DeploymentStarted', new Map<String, Object>{
            'planId' => planId,
            'runId' => run.Id,
            'validateOnly' => validateOnly,
            'backupCreated' => createBackup == true,
            'selectedItemCount' => itemIds.size()
        });
        
        System.enqueueJob(new DeploymentQueueable(run.Id, planId, itemIds, validateOnly));
        return run.Id;
    }
    
    public static void resetPlanForRetry(String planId) {
        ChangePlan__c plan = [
            SELECT Id, Status__c FROM ChangePlan__c WHERE Id = :planId
        ];
        
        if (plan.Status__c == 'Executing') {
            Datetime staleBefore = Datetime.now().addMinutes(-STALE_RUN_MINUTES);
            Integer activeRuns = [
                SELECT COUNT() FROM DeploymentRun__c
                WHERE ChangePlan__c = :planId
                AND Status__c IN ('Queued', 'Running')
                AND StartedAt__c > :staleBefore
            ];
            if (activeRuns > 0) {
                throw AccessService.error('This plan is still being deployed. Wait for it to finish before trying again.');
            }
        }
        
        if (plan.Status__c != 'Draft') {
            plan.Status__c = 'Draft';
            update plan;
        }
        
        // Applied items stay Applied: they are the deployment history.
        List<ChangeItem__c> items = [
            SELECT Id FROM ChangeItem__c
            WHERE ChangePlan__c = :planId
            AND ApplyStatus__c != 'Applied'
        ];
        for (ChangeItem__c item : items) {
            item.ApplyStatus__c = 'Pending';
            item.ErrorDetails__c = null;
        }
        update items;
    }
    
    /** Starts a compile-only check. The browser then polls checkValidation. */
    public static ContainerDeployService.Submission startValidation(String planId, List<String> selectedItemIds) {
        List<ChangeItem__c> items = getSelectedItems(planId, selectedItemIds);
        if (items.isEmpty()) {
            throw AccessService.error('No eligible items were selected');
        }
        try {
            return ContainerDeployService.submit(toChanges(items, false), true);
        } catch (Exception e) {
            throw AccessService.error(e.getMessage());
        }
    }
    
    public class ValidationStatus {
        @AuraEnabled public Boolean isFinished;
        /** Error text by change item Id. Items without an entry compiled. */
        @AuraEnabled public Map<String, String> errors = new Map<String, String>();
    }
    
    public static ValidationStatus checkValidation(String planId, String containerId, String requestId, List<String> itemIds) {
        ValidationStatus status = new ValidationStatus();
        try {
            ContainerDeployService.Outcome outcome = ContainerDeployService.getOutcome(requestId);
            status.isFinished = outcome.isFinished;
            if (outcome.isFinished) {
                if (!outcome.isSuccess) {
                    for (ChangeItem__c item : getSelectedItems(planId, itemIds)) {
                        status.errors.put(item.Id, outcome.errorFor(item.FullName__c));
                    }
                }
                ContainerDeployService.discard(containerId);
            }
        } catch (Exception e) {
            throw AccessService.error(e.getMessage());
        }
        return status;
    }
    
    // Always scoped to the plan, so Ids from another plan are ignored.
    private static List<ChangeItem__c> getSelectedItems(String planId, List<String> itemIds) {
        if (itemIds == null || itemIds.isEmpty()) {
            return new List<ChangeItem__c>();
        }
        return [
            SELECT Id, ArtifactType__c, FullName__c, TargetApiVersion__c, ApplyStatus__c
            FROM ChangeItem__c
            WHERE Id IN :itemIds
            AND ChangePlan__c = :planId
            AND Eligibility__c = 'Eligible'
            ORDER BY UnitNumber__c
        ];
    }
    
    private static List<ContainerDeployService.Change> toChanges(List<ChangeItem__c> items, Boolean recordInHeader) {
        List<ContainerDeployService.Change> changes = new List<ContainerDeployService.Change>();
        for (ChangeItem__c item : items) {
            ContainerDeployService.Change change = new ContainerDeployService.Change();
            change.key = item.Id;
            change.artifactType = item.ArtifactType__c;
            change.fullName = item.FullName__c;
            change.targetVersion = item.TargetApiVersion__c;
            change.recordInHeader = recordInHeader;
            changes.add(change);
        }
        return changes;
    }
    
    private static Map<String, Decimal> readCurrentVersions(List<ChangeItem__c> items) {
        Map<String, Set<String>> namesByType = new Map<String, Set<String>>();
        for (ChangeItem__c item : items) {
            if (!namesByType.containsKey(item.ArtifactType__c)) {
                namesByType.put(item.ArtifactType__c, new Set<String>());
            }
            namesByType.get(item.ArtifactType__c).add(item.FullName__c);
        }
        return ContainerDeployService.getCurrentVersions(namesByType);
    }
    
    private static void updatePlanSummary(String planId) {
        Map<String, Integer> summary = new Map<String, Integer>();
        
        List<AggregateResult> results = [
            SELECT Eligibility__c elig, COUNT(Id) cnt
            FROM ChangeItem__c
            WHERE ChangePlan__c = :planId
            GROUP BY Eligibility__c
        ];
        
        for (AggregateResult ar : results) {
            String eligibility = (String) ar.get('elig');
            Integer count = (Integer) ar.get('cnt');
            summary.put(eligibility, count);
        }
        
        ChangePlan__c plan = new ChangePlan__c(
            Id = planId,
            SummaryJson__c = JSON.serialize(summary)
        );
        update plan;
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
    
    private static void failRun(Id runId, Id planId, String message) {
        update new DeploymentRun__c(
            Id = runId,
            Status__c = 'Failed',
            FinishedAt__c = Datetime.now(),
            ResultsJson__c = JSON.serialize(new Map<String, Object>{ 'error' => message })
        );
        update new ChangePlan__c(Id = planId, Status__c = 'Failed');
    }
    
    /** Records a failure that Apex cannot catch, such as a governor limit. */
    public class DeploymentFinalizer implements Finalizer {
        private Id runId;
        private Id planId;
        
        public DeploymentFinalizer(Id runId, Id planId) {
            this.runId = runId;
            this.planId = planId;
        }
        
        public void execute(FinalizerContext context) {
            if (context.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
                failRun(runId, planId, 'The deployment job stopped unexpectedly: ' + context.getException().getMessage());
            }
        }
    }
    
    /**
     * Works through the selected items one container at a time. Salesforce compiles
     * containers in the background, so a job that is still waiting hands over to a new job.
     */
    public class DeploymentQueueable implements Queueable, Database.AllowsCallouts {
        private final Integer QUICK_POLLS = 15;
        private final Integer IMMEDIATE_RETRIES = 10;
        private final Integer MAX_RETRIES = 30;
        
        private Id runId;
        private Id planId;
        private List<Id> allItemIds;
        private List<Id> remainingItemIds;
        private Boolean validateOnly;
        private ContainerDeployService.Submission submission;
        private Integer retries = 0;
        
        public DeploymentQueueable(Id runId, Id planId, List<Id> itemIds, Boolean validateOnly) {
            this.runId = runId;
            this.planId = planId;
            this.allItemIds = itemIds;
            this.remainingItemIds = new List<Id>(itemIds);
            this.validateOnly = validateOnly;
        }
        
        public void execute(QueueableContext context) {
            System.attachFinalizer(new DeploymentFinalizer(runId, planId));
            try {
                process();
            } catch (Exception e) {
                failRun(runId, planId, e.getMessage());
            }
        }
        
        // All callouts happen before any DML, as Salesforce requires.
        private void process() {
            if (submission == null) {
                submitNextGroup();
            }
            
            ContainerDeployService.Outcome outcome;
            if (submission.requestId != null) {
                for (Integer i = 0; i < QUICK_POLLS && (outcome == null || !outcome.isFinished); i++) {
                    outcome = ContainerDeployService.getOutcome(submission.requestId);
                }
                if (!outcome.isFinished && retries < MAX_RETRIES) {
                    retries++;
                    continueInNewJob(retries <= IMMEDIATE_RETRIES ? 0 : 1);
                    return;
                }
                if (!outcome.isFinished) {
                    abandonRequest(outcome);
                }
                ContainerDeployService.discard(submission.containerId);
            }
            
            recordResults(outcome);
            submission = null;
            retries = 0;
            
            if (remainingItemIds.isEmpty()) {
                finishRun();
            } else {
                continueInNewJob(0);
            }
        }
        
        private void submitNextGroup() {
            List<String> groupIds = new List<String>();
            while (!remainingItemIds.isEmpty() && groupIds.size() < ContainerDeployService.MAX_COMPONENTS) {
                groupIds.add(remainingItemIds.remove(0));
            }
            submission = ContainerDeployService.submit(
                toChanges(getSelectedItems(planId, groupIds), !validateOnly),
                validateOnly
            );
        }
        
        private void abandonRequest(ContainerDeployService.Outcome outcome) {
            outcome.message = 'Salesforce did not finish in time';
            try {
                ToolingApiService.abortContainerRequest(submission.requestId);
            } catch (Exception e) {
                outcome.message += ' and the request could not be cancelled, so it may still complete';
            }
        }
        
        private void recordResults(ContainerDeployService.Outcome outcome) {
            List<String> groupIds = new List<String>(submission.submittedKeys);
            groupIds.addAll(submission.skippedKeys);
            groupIds.addAll(submission.errors.keySet());
            List<ChangeItem__c> items = getSelectedItems(planId, groupIds);
            Map<String, Decimal> versions = readCurrentVersions(items);
            
            for (ChangeItem__c item : items) {
                Decimal actual = versions.get(ContainerDeployService.componentKey(item.ArtifactType__c, item.FullName__c));
                Boolean isAtTarget = actual != null && actual >= item.TargetApiVersion__c;
                item.ErrorDetails__c = null;
                
                if (submission.errors.containsKey(item.Id)) {
                    item.ApplyStatus__c = 'Failed';
                    item.ErrorDetails__c = submission.errors.get(item.Id);
                } else if (submission.skippedKeys.contains(item.Id)) {
                    if (item.ApplyStatus__c != 'Applied') {
                        item.ApplyStatus__c = 'Skipped';
                        item.ErrorDetails__c = 'Already at API version ' + actual;
                    }
                } else if (!outcome.isSuccess) {
                    item.ApplyStatus__c = 'Failed';
                    item.ErrorDetails__c = outcome.errorFor(item.FullName__c);
                } else if (validateOnly) {
                    item.ApplyStatus__c = 'Validated';
                } else if (isAtTarget) {
                    item.ApplyStatus__c = 'Applied';
                } else {
                    item.ApplyStatus__c = 'Failed';
                    item.ErrorDetails__c = 'Salesforce reported success but the API version is ' + actual;
                }
            }
            update items;
            
            update new DeploymentRun__c(
                Id = runId,
                Status__c = 'Running',
                ExternalDeploymentId__c = submission.requestId
            );
        }
        
        private void finishRun() {
            Integer failed = 0;
            Integer skipped = 0;
            List<String> errors = new List<String>();
            for (ChangeItem__c item : [
                SELECT FullName__c, ApplyStatus__c, ErrorDetails__c
                FROM ChangeItem__c WHERE Id IN :allItemIds
            ]) {
                if (item.ApplyStatus__c == 'Failed') {
                    failed++;
                    errors.add(item.FullName__c + ': ' + (item.ErrorDetails__c == null ? '' : item.ErrorDetails__c.left(500)));
                } else if (item.ApplyStatus__c == 'Skipped') {
                    skipped++;
                }
            }
            
            update new DeploymentRun__c(
                Id = runId,
                Status__c = failed == 0 ? 'Completed' : 'Failed',
                FinishedAt__c = Datetime.now(),
                ResultsJson__c = JSON.serialize(new Map<String, Object>{
                    'successCount' => allItemIds.size() - failed - skipped,
                    'failCount' => failed,
                    'skippedCount' => skipped,
                    'totalProcessed' => allItemIds.size(),
                    'wasValidateOnly' => validateOnly,
                    'errors' => errors
                })
            );
            update new ChangePlan__c(
                Id = planId,
                Status__c = failed > 0 ? 'Failed' : (validateOnly ? 'Validated' : 'Deployed')
            );
        }
        
        private void continueInNewJob(Integer delayMinutes) {
            // Apex tests cannot chain queueable jobs.
            if (!Test.isRunningTest()) {
                System.enqueueJob(this, delayMinutes);
            }
        }
    }
    
    /** Marks items updated by hand in Setup, after confirming their version really changed. */
    public static void markItemsAsManuallyDeployed(List<Id> itemIds) {
        if (itemIds == null || itemIds.isEmpty()) {
            return;
        }
        
        List<ChangeItem__c> items = [
            SELECT Id, ArtifactType__c, FullName__c, TargetApiVersion__c, ChangePlan__c
            FROM ChangeItem__c
            WHERE Id IN :itemIds
        ];
        Map<String, Decimal> versions = readCurrentVersions(items);
        Set<Id> planIds = new Set<Id>();
        List<String> notUpdated = new List<String>();
        
        for (ChangeItem__c item : items) {
            Decimal actual = versions.get(ContainerDeployService.componentKey(item.ArtifactType__c, item.FullName__c));
            if (actual == null || actual < item.TargetApiVersion__c) {
                notUpdated.add(item.FullName__c);
            }
            item.ApplyStatus__c = 'Applied';
            item.ErrorDetails__c = 'Manually deployed by user';
            planIds.add(item.ChangePlan__c);
        }
        if (!notUpdated.isEmpty()) {
            throw AccessService.error('These components are not at the target version yet: ' + String.join(notUpdated, ', '));
        }
        update items;
        
        List<ChangePlan__c> plans = new List<ChangePlan__c>();
        for (Id planId : planIds) {
            Integer outstanding = [
                SELECT COUNT() FROM ChangeItem__c
                WHERE ChangePlan__c = :planId
                AND Eligibility__c = 'Eligible'
                AND ApplyStatus__c NOT IN ('Applied', 'Skipped')
            ];
            plans.add(new ChangePlan__c(Id = planId, Status__c = outstanding == 0 ? 'Deployed' : 'Ready'));
        }
        update plans;
    }
}
