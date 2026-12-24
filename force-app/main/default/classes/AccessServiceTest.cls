@IsTest
private class AccessServiceTest {
    
    private static User createStandardUser() {
        String unique = String.valueOf(Crypto.getRandomLong());
        User u = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
            LastName = 'Limited', Alias = 'limited', Email = 'limited@example.com',
            Username = 'limited' + unique + '@example.com.avu',
            TimeZoneSidKey = 'GMT', LocaleSidKey = 'en_US', LanguageLocaleKey = 'en_US', EmailEncodingKey = 'UTF-8'
        );
        insert u;
        return u;
    }
    
    private static void assign(User u, String permissionSetName) {
        insert new PermissionSetAssignment(
            AssigneeId = u.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :permissionSetName AND NamespacePrefix = null].Id
        );
    }
    
    @IsTest
    static void ordinaryUsersCannotUseAnyAction() {
        System.runAs(createStandardUser()) {
            Integer denied = 0;
            try {
                ApiVersionUpdaterController.executePlanWithOptions(null, false, new List<String>(), null, false);
            } catch (AuraHandledException e) {
                denied += e.getMessage().contains('do not have permission') ? 1 : 0;
            }
            try {
                ApiVersionUpdaterController.saveSettings('{}');
            } catch (AuraHandledException e) {
                denied += e.getMessage().contains('do not have permission') ? 1 : 0;
            }
            // Component source code is readable through this one.
            try {
                ApiVersionUpdaterController.fetchContent(null, 'ApexClass');
            } catch (AuraHandledException e) {
                denied += e.getMessage().contains('do not have permission') ? 1 : 0;
            }
            Assert.areEqual(3, denied);
        }
    }
    
    @IsTest
    static void permissionSetsGiveIncreasingAccess() {
        User viewer = createStandardUser();
        User analyst = createStandardUser();
        System.runAs(new User(Id = UserInfo.getUserId())) {
            assign(viewer, 'Scanner_ReadOnly');
            assign(analyst, 'Analyzer');
        }
        System.runAs(viewer) {
            Assert.isTrue(AccessService.canView());
            Assert.isFalse(AccessService.canAnalyze());
        }
        System.runAs(analyst) {
            Assert.isTrue(AccessService.canAnalyze());
            Assert.isFalse(AccessService.canDeploy());
        }
    }
    
    @IsTest
    static void administratorsKeepAccess() {
        Assert.isTrue(AccessService.canDeploy());
    }
    
    @IsTest
    static void rejectsAnObjectNameThatIsNotAComponentType() {
        try {
            ApiVersionUpdaterController.getVersionDistribution('ApexClass WHERE Name != null');
            Assert.fail('Expected an exception');
        } catch (AuraHandledException e) {
            Assert.areEqual('Unsupported component type', e.getMessage());
        }
    }
    
    @IsTest
    static void scanRunsAndSettingsAreSaved() {
        Test.startTest();
        String scanId = ApiVersionUpdaterController.startScan('{"types":["ApexTrigger"],"namespacePolicy":"CustomOnly","targetApiVersion":"60.0"}');
        Test.stopTest();
        Assert.areEqual('Completed', ApiVersionUpdaterController.getScanStatus(scanId).status);
        
        SettingsService.SettingsDto settings = ApiVersionUpdaterController.getSettings();
        settings.targetApiVersion = '66.0';
        ApiVersionUpdaterController.saveSettings(JSON.serialize(settings));
        Assert.areEqual('66.0', ApiVersionUpdaterController.getSettings().targetApiVersion);
        
        Assert.isNotNull(ApiVersionUpdaterController.getOrgContext().orgId);
        Assert.isNotNull(ApiVersionUpdaterController.getInventoryCounts());
        ApiVersionUpdaterController.updateSessionScan(scanId);
        Assert.areEqual(scanId, ApiVersionUpdaterController.getCurrentSession().currentScanId);
        ApiVersionUpdaterController.deleteScan(scanId);
    }
}
