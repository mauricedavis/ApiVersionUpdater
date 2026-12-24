/**
 * Compiles and saves component changes with a Tooling API MetadataContainer.
 * Used by validation, deployment and restore so that all three behave the same way.
 */
public with sharing class ContainerDeployService {
    
    public class ContainerDeployException extends Exception {}
    
    /** Two callouts per component, leaving room to poll within the 100-callout limit. */
    public static final Integer MAX_COMPONENTS = 20;
    private static final String NAME_PREFIX = 'AVU_';
    private static final Set<String> RUNNING_STATES = new Set<String>{ 'Queued', 'Pending', 'InProgress' };
    
    @TestVisible private static Boolean canSaveApexOverride;
    
    public class Change {
        public String key;
        public String artifactType;
        public String fullName;
        public Decimal targetVersion;
        /** Null keeps the current source. */
        public String replacementBody;
        public Boolean recordInHeader = false;
        public Boolean allowDowngrade = false;
    }
    
    public class Submission {
        @AuraEnabled public String containerId;
        /** Null when no component could be submitted. */
        @AuraEnabled public String requestId;
        @AuraEnabled public List<String> submittedKeys = new List<String>();
        @AuraEnabled public List<String> skippedKeys = new List<String>();
        @AuraEnabled public Map<String, String> errors = new Map<String, String>();
    }
    
    public class Outcome {
        public Boolean isFinished = false;
        public Boolean isSuccess = false;
        public String state;
        public String message;
        /** Keyed by lower-case component name. */
        public Map<String, String> errorsByName = new Map<String, String>();
        
        public String errorFor(String fullName) {
            String own = errorsByName.get(fullName.toLowerCase());
            return own != null ? own : 'Not saved because the group it was submitted with failed: ' + message;
        }
    }
    
    public static Submission submit(List<Change> changes, Boolean checkOnly) {
        if (changes.size() > MAX_COMPONENTS) {
            throw new ContainerDeployException('Submit at most ' + MAX_COMPONENTS + ' components at a time');
        }
        if (!checkOnly && !canSaveApex()) {
            throw new ContainerDeployException('Salesforce does not allow Apex to be changed directly in a production org. ' +
                'Update a sandbox, then deploy the changes to production with your normal release process.');
        }
        
        Submission result = new Submission();
        Map<String, Id> idsByComponent = findComponentIds(changes);
        
        try {
            result.containerId = ToolingApiService.createContainer(NAME_PREFIX + System.currentTimeMillis());
            for (Change change : changes) {
                ToolingApiService.useVersionAtLeast(change.targetVersion);
                try {
                    Id componentId = idsByComponent.get(componentKey(change.artifactType, change.fullName));
                    if (addChange(result.containerId, componentId, change)) {
                        result.submittedKeys.add(change.key);
                    } else {
                        result.skippedKeys.add(change.key);
                    }
                } catch (ToolingApiService.ToolingApiException e) {
                    result.errors.put(change.key, e.getMessage());
                } catch (ContainerDeployException e) {
                    result.errors.put(change.key, e.getMessage());
                }
            }
            if (result.submittedKeys.isEmpty()) {
                discard(result.containerId);
            } else {
                result.requestId = ToolingApiService.submitContainer(result.containerId, checkOnly);
            }
        } catch (Exception e) {
            discard(result.containerId);
            throw e;
        }
        return result;
    }
    
    // Returns false when the component is already at or above the target version.
    private static Boolean addChange(String containerId, Id componentId, Change change) {
        if (componentId == null) {
            throw new ContainerDeployException('Component not found. Installed package components cannot be updated.');
        }
        Map<String, Object> component = ToolingApiService.getComponent(change.artifactType, componentId);
        Map<String, Object> metadata = (Map<String, Object>) component.get('Metadata');
        if (metadata == null) {
            throw new ContainerDeployException('Salesforce did not return the component metadata');
        }
        
        Decimal currentVersion = Decimal.valueOf(String.valueOf(metadata.get('apiVersion')));
        if (currentVersion >= change.targetVersion && !change.allowDowngrade) {
            return false;
        }
        
        Boolean isApex = change.artifactType == 'ApexClass' || change.artifactType == 'ApexTrigger';
        String body = change.replacementBody != null
            ? change.replacementBody
            : (String) component.get(isApex ? 'Body' : 'Markup');
        if (String.isBlank(body)) {
            throw new ContainerDeployException('Salesforce did not return the component source');
        }
        if (change.recordInHeader && isApex) {
            body = ApexHeaderComment.recordVersionChange(body, currentVersion, change.targetVersion);
        }
        
        // Send back everything Salesforce returned so status, labels and package versions are kept.
        metadata.put('apiVersion', change.targetVersion);
        ToolingApiService.addMember(containerId, change.artifactType, componentId, body, metadata);
        return true;
    }
    
    public static Outcome getOutcome(String requestId) {
        Map<String, Object> request = ToolingApiService.getContainerRequest(requestId);
        Outcome outcome = new Outcome();
        outcome.state = (String) request.get('State');
        outcome.isFinished = !RUNNING_STATES.contains(outcome.state);
        outcome.isSuccess = outcome.state == 'Completed';
        if (outcome.isFinished && !outcome.isSuccess) {
            readFailures(request, outcome);
        }
        return outcome;
    }
    
    private static void readFailures(Map<String, Object> request, Outcome outcome) {
        List<String> messages = new List<String>();
        Object details = request.get('DeployDetails');
        Object failures = details instanceof Map<String, Object>
            ? ((Map<String, Object>) details).get('componentFailures')
            : null;
        // A single failure can be returned as an object instead of a list.
        List<Object> failureList = failures instanceof List<Object>
            ? (List<Object>) failures
            : (failures == null ? new List<Object>() : new List<Object>{ failures });
        
        for (Object entry : failureList) {
            Map<String, Object> failure = (Map<String, Object>) entry;
            if (failure.get('problemType') == 'Warning') {
                continue;
            }
            String name = String.valueOf(failure.get('fullName'));
            String text = (failure.get('lineNumber') == null ? '' : 'Line ' + failure.get('lineNumber') + ': ') + failure.get('problem');
            String existing = outcome.errorsByName.get(name.toLowerCase());
            outcome.errorsByName.put(name.toLowerCase(), existing == null ? text : existing + '; ' + text);
            messages.add(name + ' - ' + text);
        }
        
        String errorMessage = (String) request.get('ErrorMsg');
        if (String.isNotBlank(errorMessage)) {
            messages.add(errorMessage);
        }
        outcome.message = messages.isEmpty() ? 'Salesforce reported state ' + outcome.state : String.join(messages, '; ');
    }
    
    /** Best effort: a leftover container must not hide the real result. */
    public static void discard(String containerId) {
        if (containerId == null) {
            return;
        }
        try {
            ToolingApiService.deleteContainer(containerId);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not delete container ' + containerId + ': ' + e.getMessage());
        }
    }
    
    /** Deletes only containers this app created, by this user, more than an hour ago. */
    public static Integer deleteAbandonedContainers() {
        String cutoff = Datetime.now().addHours(-1).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
        Integer deleted = 0;
        for (Object entry : ToolingApiService.query(
            'SELECT Id, Name FROM MetadataContainer WHERE CreatedById = \'' + UserInfo.getUserId() +
            '\' AND CreatedDate < ' + cutoff + ' LIMIT 50'
        )) {
            Map<String, Object> container = (Map<String, Object>) entry;
            if (((String) container.get('Name')).startsWith(NAME_PREFIX)) {
                ToolingApiService.deleteContainer((String) container.get('Id'));
                deleted++;
            }
        }
        return deleted;
    }
    
    /** API version by component key, for unmanaged components only. */
    public static Map<String, Decimal> getCurrentVersions(Map<String, Set<String>> namesByType) {
        Map<String, Decimal> versions = new Map<String, Decimal>();
        for (SObject record : findComponents(namesByType)) {
            versions.put(componentKey(String.valueOf(record.getSObjectType()), (String) record.get('Name')), (Decimal) record.get('ApiVersion'));
        }
        return versions;
    }
    
    public static String componentKey(String artifactType, String fullName) {
        return artifactType + ':' + fullName.toLowerCase();
    }
    
    private static Map<String, Id> findComponentIds(List<Change> changes) {
        Map<String, Set<String>> namesByType = new Map<String, Set<String>>();
        for (Change change : changes) {
            if (!namesByType.containsKey(change.artifactType)) {
                namesByType.put(change.artifactType, new Set<String>());
            }
            namesByType.get(change.artifactType).add(change.fullName);
        }
        Map<String, Id> ids = new Map<String, Id>();
        for (SObject record : findComponents(namesByType)) {
            ids.put(componentKey(String.valueOf(record.getSObjectType()), (String) record.get('Name')), record.Id);
        }
        return ids;
    }
    
    // The namespace filter stops a same-named installed package component being picked up.
    private static List<SObject> findComponents(Map<String, Set<String>> namesByType) {
        List<SObject> records = new List<SObject>();
        Set<String> names = namesByType.get('ApexClass');
        if (names != null) {
            records.addAll([SELECT Id, Name, ApiVersion FROM ApexClass WHERE Name IN :names AND NamespacePrefix = null]);
        }
        names = namesByType.get('ApexTrigger');
        if (names != null) {
            records.addAll([SELECT Id, Name, ApiVersion FROM ApexTrigger WHERE Name IN :names AND NamespacePrefix = null]);
        }
        names = namesByType.get('ApexPage');
        if (names != null) {
            records.addAll([SELECT Id, Name, ApiVersion FROM ApexPage WHERE Name IN :names AND NamespacePrefix = null]);
        }
        names = namesByType.get('ApexComponent');
        if (names != null) {
            records.addAll([SELECT Id, Name, ApiVersion FROM ApexComponent WHERE Name IN :names AND NamespacePrefix = null]);
        }
        return records;
    }
    
    public static Boolean canSaveApex() {
        if (canSaveApexOverride != null) {
            return canSaveApexOverride;
        }
        Organization org = [SELECT IsSandbox, OrganizationType, TrialExpirationDate FROM Organization LIMIT 1];
        return org.IsSandbox || org.OrganizationType == 'Developer Edition' || org.TrialExpirationDate != null;
    }
}
