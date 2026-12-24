/**
 * Server-side permission checks for every Lightning entry point.
 * Hiding a button in the UI is not access control: any user with access to an
 * Apex class can call its @AuraEnabled methods directly.
 */
public with sharing class AccessService {
    
    private static final String VIEW_PERMISSION = 'API_Version_Updater_View';
    private static final String ANALYZE_PERMISSION = 'API_Version_Updater_Analyze';
    private static final String DEPLOY_PERMISSION = 'API_Version_Updater_Deploy';
    
    private static Boolean modifyMetadataCache;
    
    public static Boolean canDeploy() {
        return FeatureManagement.checkPermission(DEPLOY_PERMISSION) || hasModifyMetadata();
    }
    
    public static Boolean canAnalyze() {
        return FeatureManagement.checkPermission(ANALYZE_PERMISSION) || canDeploy();
    }
    
    public static Boolean canView() {
        return FeatureManagement.checkPermission(VIEW_PERMISSION) || canAnalyze();
    }
    
    public static void requireView() {
        if (!canView()) {
            deny('view API Version Updater data');
        }
    }
    
    public static void requireAnalyze() {
        if (!canAnalyze()) {
            deny('run scans or create change plans');
        }
    }
    
    public static void requireDeploy() {
        if (!canDeploy()) {
            deny('validate, deploy or restore components');
        }
    }
    
    /** AuraHandledException hides its text from Apex callers unless setMessage is used. */
    public static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
    
    private static void deny(String action) {
        throw error('You do not have permission to ' + action + '. Ask your Salesforce administrator for the matching permission set.');
    }
    
    // System administrators keep access without needing the custom permission.
    private static Boolean hasModifyMetadata() {
        if (modifyMetadataCache == null) {
            modifyMetadataCache = ![
                SELECT Id
                FROM PermissionSetAssignment
                WHERE AssigneeId = :UserInfo.getUserId()
                AND PermissionSet.PermissionsModifyMetadata = true
                LIMIT 1
            ].isEmpty();
        }
        return modifyMetadataCache;
    }
}
