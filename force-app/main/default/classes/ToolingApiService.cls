/**
 * The only class that calls the Tooling API. Every request goes through the Named
 * Credential, so no session ID is ever read or sent by this application.
 */
public with sharing class ToolingApiService {
    
    public class ToolingApiException extends Exception {}
    
    private static final String NAMED_CREDENTIAL_NAME = 'API_Version_Updater_Tooling';
    private static final Decimal MINIMUM_ENDPOINT_VERSION = 65.0;
    private static final Integer SHORT_TIMEOUT_MS = 10000;
    private static final Integer LONG_TIMEOUT_MS = 60000;
    private static final Pattern SALESFORCE_ID = Pattern.compile('[a-zA-Z0-9]{15}([a-zA-Z0-9]{3})?');
    private static final Map<String, String> MEMBER_TYPES = new Map<String, String>{
        'ApexClass' => 'ApexClassMember',
        'ApexTrigger' => 'ApexTriggerMember',
        'ApexPage' => 'ApexPageMember',
        'ApexComponent' => 'ApexComponentMember'
    };
    
    private static Decimal endpointVersion = MINIMUM_ENDPOINT_VERSION;
    
    public class ApiResponse {
        public Integer statusCode;
        public String body;
        public Boolean isSuccess;
        public String errorMessage;
        
        public ApiResponse(HttpResponse res) {
            this.statusCode = res.getStatusCode();
            this.body = res.getBody();
            this.isSuccess = this.statusCode >= 200 && this.statusCode < 300;
            if (!this.isSuccess) {
                this.errorMessage = parseErrorMessage(this.body, this.statusCode);
            }
        }
        
        public Map<String, Object> asMap() {
            return (Map<String, Object>) JSON.deserializeUntyped(body);
        }
    }
    
    public class SetupStatus {
        @AuraEnabled public Boolean isConfigured = false;
        @AuraEnabled public Boolean hasNamedCredential = false;
        @AuraEnabled public Boolean hasUserAuthenticated = false;
        @AuraEnabled public String setupMessage;
        @AuraEnabled public List<String> missingSteps = new List<String>();
        @AuraEnabled public String orgDomainUrl;
    }
    
    // Not cacheable: the setup wizard calls this again after the user authenticates.
    @AuraEnabled
    public static SetupStatus checkSetupStatus() {
        AccessService.requireView();
        
        SetupStatus status = new SetupStatus();
        status.orgDomainUrl = URL.getOrgDomainUrl().toExternalForm();
        status.hasNamedCredential = ![
            SELECT Id FROM NamedCredential WHERE DeveloperName = :NAMED_CREDENTIAL_NAME LIMIT 1
        ].isEmpty();
        
        if (status.hasNamedCredential) {
            status.hasUserAuthenticated = canReachToolingApi();
        } else {
            status.missingSteps.add('Create the External Client App, External Credential and Named Credential');
        }
        if (!status.hasUserAuthenticated) {
            status.missingSteps.add('Authenticate your user with the External Credential');
        }
        
        status.isConfigured = status.hasNamedCredential && status.hasUserAuthenticated;
        status.setupMessage = status.isConfigured
            ? 'API Version Updater is fully configured and ready to use.'
            : 'Setup required: ' + status.missingSteps.size() + ' step(s) remaining.';
        return status;
    }
    
    private static Boolean canReachToolingApi() {
        try {
            return send('GET', toolingPath() + '/', null, SHORT_TIMEOUT_MS).isSuccess;
        } catch (CalloutException e) {
            // Thrown when the user has not authenticated or lacks access to the credential.
            return false;
        }
    }
    
    /** Highest API version this org supports, or null when the credential is not usable yet. */
    public static Decimal getLatestApiVersion() {
        try {
            ApiResponse res = send('GET', '/services/data/', null, SHORT_TIMEOUT_MS);
            if (!res.isSuccess) {
                return null;
            }
            Decimal latest;
            for (Object entry : (List<Object>) JSON.deserializeUntyped(res.body)) {
                Decimal version = Decimal.valueOf((String) ((Map<String, Object>) entry).get('version'));
                if (latest == null || version > latest) {
                    latest = version;
                }
            }
            return latest;
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not read supported API versions: ' + e.getMessage());
            return null;
        }
    }
    
    public static Boolean isSupportedType(String artifactType) {
        return MEMBER_TYPES.containsKey(artifactType);
    }
    
    /** Uses an endpoint at least as new as the version being written. */
    public static void useVersionAtLeast(Decimal apiVersion) {
        if (apiVersion != null && apiVersion > endpointVersion) {
            endpointVersion = apiVersion.setScale(1);
        }
    }
    
    /** Full Tooling record, including the complete Metadata value. */
    public static Map<String, Object> getComponent(String artifactType, String componentId) {
        requireSupportedType(artifactType);
        return get('/sobjects/' + artifactType + '/' + checkId(componentId), 'read ' + artifactType);
    }
    
    public static String createContainer(String name) {
        return create('MetadataContainer', new Map<String, Object>{ 'Name' => name });
    }
    
    /** All four member types take their source in Body, including Visualforce. */
    public static void addMember(String containerId, String artifactType, String componentId, String body, Map<String, Object> metadata) {
        requireSupportedType(artifactType);
        create(MEMBER_TYPES.get(artifactType), new Map<String, Object>{
            'MetadataContainerId' => checkId(containerId),
            'ContentEntityId' => checkId(componentId),
            'Body' => body,
            'Metadata' => metadata
        });
    }
    
    public static String submitContainer(String containerId, Boolean checkOnly) {
        return create('ContainerAsyncRequest', new Map<String, Object>{
            'MetadataContainerId' => checkId(containerId),
            'IsCheckOnly' => checkOnly
        });
    }
    
    public static Map<String, Object> getContainerRequest(String requestId) {
        return get('/sobjects/ContainerAsyncRequest/' + checkId(requestId), 'read the deployment status');
    }
    
    public static void abortContainerRequest(String requestId) {
        ApiResponse res = send('PATCH', toolingPath() + '/sobjects/ContainerAsyncRequest/' + checkId(requestId),
            new Map<String, Object>{ 'State' => 'Aborted' }, SHORT_TIMEOUT_MS);
        requireSuccess(res, 'cancel the deployment');
    }
    
    public static void deleteContainer(String containerId) {
        ApiResponse res = send('DELETE', toolingPath() + '/sobjects/MetadataContainer/' + checkId(containerId), null, SHORT_TIMEOUT_MS);
        requireSuccess(res, 'delete the metadata container');
    }
    
    public static List<Object> query(String soql) {
        return (List<Object>) get('/query/?q=' + EncodingUtil.urlEncode(soql, 'UTF-8'), 'query the Tooling API').get('records');
    }
    
    private static Map<String, Object> get(String path, String action) {
        ApiResponse res = send('GET', toolingPath() + path, null, LONG_TIMEOUT_MS);
        requireSuccess(res, action);
        return res.asMap();
    }
    
    private static String create(String objectType, Map<String, Object> record) {
        ApiResponse res = send('POST', toolingPath() + '/sobjects/' + objectType, record, LONG_TIMEOUT_MS);
        requireSuccess(res, 'create ' + objectType);
        return (String) res.asMap().get('id');
    }
    
    private static String toolingPath() {
        return '/services/data/v' + endpointVersion.setScale(1).toPlainString() + '/tooling';
    }
    
    // Bodies are never logged: they contain customer source code.
    private static ApiResponse send(String method, String path, Object body, Integer timeoutMs) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:' + NAMED_CREDENTIAL_NAME + path);
        req.setMethod(method);
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(timeoutMs);
        if (body != null) {
            req.setBody(JSON.serialize(body));
        }
        return new ApiResponse(new Http().send(req));
    }
    
    private static void requireSuccess(ApiResponse res, String action) {
        if (!res.isSuccess) {
            throw new ToolingApiException('Could not ' + action + ': ' + res.errorMessage);
        }
    }
    
    private static void requireSupportedType(String artifactType) {
        if (!isSupportedType(artifactType)) {
            throw new ToolingApiException('Unsupported component type: ' + artifactType);
        }
    }
    
    // Ids can arrive from the browser and are placed in a URL path.
    private static String checkId(String value) {
        if (value == null || !SALESFORCE_ID.matcher(value).matches()) {
            throw new ToolingApiException('Invalid record Id');
        }
        return value;
    }
    
    private static String parseErrorMessage(String responseBody, Integer statusCode) {
        try {
            Object parsed = JSON.deserializeUntyped(responseBody);
            if (parsed instanceof List<Object> && !((List<Object>) parsed).isEmpty()) {
                parsed = ((List<Object>) parsed)[0];
            }
            if (parsed instanceof Map<String, Object>) {
                Object message = ((Map<String, Object>) parsed).get('message');
                if (message != null) {
                    return String.valueOf(message);
                }
            }
        } catch (JSONException e) {
            return 'HTTP ' + statusCode;
        }
        return 'HTTP ' + statusCode;
    }
}
