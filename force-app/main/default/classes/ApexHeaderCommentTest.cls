@IsTest
private class ApexHeaderCommentTest {
    
    @IsTest
    static void addsHeaderWhenThereIsNone() {
        String result = ApexHeaderComment.recordVersionChange('public class A {}', 50.0, 65.0);
        Assert.isTrue(result.startsWith('/**\n'));
        Assert.isTrue(result.contains('from 50.0 to 65.0'));
        Assert.isTrue(result.endsWith(' */\npublic class A {}'));
    }
    
    @IsTest
    static void keepsSpecialCharactersAndExistingText() {
        String code = 'public class A { String s = \'$1 \\d\'; }';
        String body = '/**\n * @description Charges $5 per C:\\path\n * @group Billing\n * @author Pat\n */\n' + code;
        String result = ApexHeaderComment.recordVersionChange(body, 50.0, 65.0);
        Assert.isTrue(result.contains('Charges $5 per C:\\path. API version updated'), result);
        Assert.isTrue(result.contains('@author Pat'));
        Assert.isFalse(result.contains('@group'));
        Assert.isTrue(result.endsWith(code));
    }
    
    @IsTest
    static void addsEachMissingLineOnce() {
        String body = '/**\n * First\n\n * Second\n\n */\npublic class A {}';
        String result = ApexHeaderComment.recordVersionChange(body, null, 65.0);
        Assert.areEqual(1, result.countMatches('@description'));
        Assert.areEqual(1, result.countMatches('@last modified by'));
        Assert.isTrue(result.contains('from unknown'));
    }
    
    @IsTest
    static void leavesACommentFurtherDownAlone() {
        String body = 'public class A {\n /** inner */\n}';
        Assert.isTrue(ApexHeaderComment.recordVersionChange(body, 50.0, 65.0).endsWith(body));
    }
}
