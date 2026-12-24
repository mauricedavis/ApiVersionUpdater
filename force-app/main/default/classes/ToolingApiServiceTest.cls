@IsTest
private class ToolingApiServiceTest {
    
    @IsTest
    static void usesTheNamedCredentialAndNeverASessionId() {
        ToolingApiMock mock = new ToolingApiMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        ToolingApiService.createContainer('AVU_test');
        Test.stopTest();
        HttpRequest req = mock.requests[0];
        Assert.areEqual('callout:API_Version_Updater_Tooling/services/data/v65.0/tooling/sobjects/MetadataContainer', req.getEndpoint());
        Assert.isTrue(String.isBlank(req.getHeader('Authorization')));
    }
    
    @IsTest
    static void rejectsIdsThatWouldChangeTheUrl() {
        ToolingApiMock mock = new ToolingApiMock();
        Test.setMock(HttpCalloutMock.class, mock);
        try {
            ToolingApiService.getContainerRequest('../../query/?q=SELECT');
            Assert.fail('Expected an exception');
        } catch (ToolingApiService.ToolingApiException e) {
            Assert.areEqual('Invalid record Id', e.getMessage());
        }
        try {
            ToolingApiService.getComponent('User', UserInfo.getUserId());
            Assert.fail('Expected an exception');
        } catch (ToolingApiService.ToolingApiException e) {
            Assert.isTrue(e.getMessage().contains('Unsupported component type'));
        }
        Assert.areEqual(0, mock.requests.size());
    }
    
    @IsTest
    static void readsTheNewestSupportedVersion() {
        Test.setMock(HttpCalloutMock.class, new ToolingApiMock());
        Test.startTest();
        Assert.areEqual(68.0, ToolingApiService.getLatestApiVersion());
        Assert.areEqual('68.0', SettingsService.getAvailableApiVersions()[0]);
        Test.stopTest();
    }
    
    @IsTest
    static void reportsTheMyDomainAddressForSetup() {
        Test.setMock(HttpCalloutMock.class, new ToolingApiMock());
        Test.startTest();
        ToolingApiService.SetupStatus status = ToolingApiService.checkSetupStatus();
        Test.stopTest();
        Assert.areEqual(URL.getOrgDomainUrl().toExternalForm(), status.orgDomainUrl);
        Assert.areEqual(status.hasNamedCredential, status.isConfigured);
    }
    
    @IsTest
    static void cleanupLeavesOtherPeoplesContainers() {
        ToolingApiMock mock = new ToolingApiMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Map<String, Object> result = ApiVersionUpdaterController.cleanupOrphanedContainers();
        Test.stopTest();
        Assert.areEqual(1, result.get('containersDeleted'));
        Assert.areEqual(1, mock.count('DELETE'));
    }
}
