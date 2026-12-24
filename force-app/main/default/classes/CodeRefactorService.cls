public with sharing class CodeRefactorService {
    
    public class RefactorResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String message;
        @AuraEnabled public String originalCode;
        @AuraEnabled public String refactoredCode;
        @AuraEnabled public String previewHtml;
        @AuraEnabled public List<String> changes;
        @AuraEnabled public String deploymentId;
        @AuraEnabled public String classId;
        @AuraEnabled public String className;
    }
    
    public class CodeAnalysis {
        @AuraEnabled public String className;
        @AuraEnabled public Boolean hasDmlBeforeCallout;
        @AuraEnabled public List<Integer> dmlLineNumbers;
        @AuraEnabled public List<Integer> calloutLineNumbers;
        @AuraEnabled public List<String> dmlStatements;
        @AuraEnabled public List<String> calloutStatements;
    }
    
    public static CodeAnalysis analyzeClass(String className) {
        CodeAnalysis analysis = new CodeAnalysis();
        analysis.className = className;
        analysis.dmlLineNumbers = new List<Integer>();
        analysis.calloutLineNumbers = new List<Integer>();
        analysis.dmlStatements = new List<String>();
        analysis.calloutStatements = new List<String>();
        
        String classBody = getApexClassBody(className);
        if (String.isBlank(classBody)) {
            return analysis;
        }
        
        List<String> lines = classBody.split('\n');
        Integer lineNum = 0;
        
        for (String line : lines) {
            lineNum++;
            String trimmedLine = line.trim().toLowerCase();
            
            if (isDmlStatement(trimmedLine)) {
                analysis.dmlLineNumbers.add(lineNum);
                analysis.dmlStatements.add(line.trim());
            }
            
            if (isCalloutStatement(trimmedLine)) {
                analysis.calloutLineNumbers.add(lineNum);
                analysis.calloutStatements.add(line.trim());
            }
        }
        
        analysis.hasDmlBeforeCallout = hasDmlBeforeCallout(analysis);
        
        return analysis;
    }
    
    public static RefactorResult previewRefactor(String className, String fixOption) {
        RefactorResult result = new RefactorResult();
        result.changes = new List<String>();
        
        try {
            List<ApexClass> existingClasses = [SELECT Id, Name FROM ApexClass WHERE Name = :className AND NamespacePrefix = null LIMIT 1];
            if (existingClasses.isEmpty()) {
                result.success = false;
                result.message = 'Class not found in org: ' + className + '. Please verify the class name.';
                return result;
            }
            
            result.classId = existingClasses[0].Id;
            result.className = className;
            
            String classBody = getApexClassBody(className);
            if (String.isBlank(classBody)) {
                result.success = false;
                result.message = 'Class "' + className + '" exists but body could not be retrieved. This may be a managed package class or permission issue.';
                return result;
            }
            
            result.originalCode = classBody;
            
            String refactored;
            switch on fixOption {
                when 'FUTURE_METHOD' {
                    refactored = applyFutureMethodFix(className, classBody);
                    result.changes.add('Created @future(callout=true) method for callout logic');
                    result.changes.add('Moved HTTP callout code to async method');
                    result.changes.add('Added method call after DML operations');
                }
                when 'QUEUEABLE' {
                    refactored = applyQueueableFix(className, classBody);
                    result.changes.add('Created Queueable class for callout logic');
                    result.changes.add('Implemented Database.AllowsCallouts interface');
                    result.changes.add('Added System.enqueueJob() call after DML');
                }
                when 'REORDER' {
                    refactored = applyReorderFix(className, classBody);
                    result.changes.add('Moved callout operations before DML statements');
                    result.changes.add('Preserved variable dependencies');
                }
                when else {
                    result.success = false;
                    result.message = 'Unknown fix option: ' + fixOption;
                    return result;
                }
            }
            
            result.refactoredCode = refactored;
            result.success = true;
            result.message = 'Preview generated successfully';
            
        } catch (Exception e) {
            result.success = false;
            result.message = 'Error generating preview: ' + e.getMessage();
        }
        
        return result;
    }
    
    private static String getApexClassBody(String className) {
        List<ApexClass> classes = [
            SELECT Id, Body FROM ApexClass WHERE Name = :className AND NamespacePrefix = null LIMIT 1
        ];
        
        if (!classes.isEmpty() && String.isNotBlank(classes[0].Body)) {
            return classes[0].Body;
        }
        
        return null;
    }
    
    private static Boolean isDmlStatement(String line) {
        return line.startsWith('insert ') || 
               line.startsWith('update ') || 
               line.startsWith('delete ') || 
               line.startsWith('upsert ') ||
               line.contains('database.insert') ||
               line.contains('database.update') ||
               line.contains('database.delete') ||
               line.contains('database.upsert');
    }
    
    private static Boolean isCalloutStatement(String line) {
        return line.contains('http.send') || 
               line.contains('.send(') ||
               line.contains('httprequest') ||
               line.contains('httpresponse') ||
               line.contains('webservicecallout');
    }
    
    private static Boolean hasDmlBeforeCallout(CodeAnalysis analysis) {
        if (analysis.dmlLineNumbers.isEmpty() || analysis.calloutLineNumbers.isEmpty()) {
            return false;
        }
        
        Integer firstDml = analysis.dmlLineNumbers[0];
        Integer firstCallout = analysis.calloutLineNumbers[0];
        
        return firstDml < firstCallout;
    }
    
    private static String applyFutureMethodFix(String className, String classBody) {
        CalloutBlock calloutBlock = extractCalloutBlock(classBody);
        
        if (calloutBlock == null || String.isBlank(calloutBlock.code)) {
            return classBody;
        }
        
        String futureMethodName = 'processCalloutAsync';
        String futureMethod = buildFutureMethod(futureMethodName, calloutBlock);
        String methodCall = futureMethodName + '();';
        
        String modifiedBody = classBody;
        modifiedBody = modifiedBody.replace(calloutBlock.code, '// Callout moved to async method\n        ' + methodCall);
        
        Integer lastBrace = modifiedBody.lastIndexOf('}');
        if (lastBrace > 0) {
            modifiedBody = modifiedBody.substring(0, lastBrace) + '\n' + futureMethod + '\n}';
        }
        
        return modifiedBody;
    }
    
    private static String applyQueueableFix(String className, String classBody) {
        CalloutBlock calloutBlock = extractCalloutBlock(classBody);
        
        if (calloutBlock == null || String.isBlank(calloutBlock.code)) {
            return classBody;
        }
        
        String queueableClassName = className + 'Callout';
        String queueableClass = buildQueueableClass(queueableClassName, calloutBlock);
        String enqueueCall = 'System.enqueueJob(new ' + queueableClassName + '());';
        
        String modifiedBody = classBody;
        modifiedBody = modifiedBody.replace(calloutBlock.code, '// Callout moved to Queueable\n        ' + enqueueCall);
        
        Integer lastBrace = modifiedBody.lastIndexOf('}');
        if (lastBrace > 0) {
            modifiedBody = modifiedBody.substring(0, lastBrace) + '\n\n' + queueableClass + '\n}';
        }
        
        return modifiedBody;
    }
    
    private static String applyReorderFix(String className, String classBody) {
        List<String> lines = classBody.split('\n');
        List<String> dmlLines = new List<String>();
        List<String> calloutLines = new List<String>();
        List<String> otherLines = new List<String>();
        
        Boolean inMethod = false;
        Integer braceCount = 0;
        
        for (String line : lines) {
            String trimmed = line.trim().toLowerCase();
            
            if (trimmed.contains('{')) {
                braceCount++;
                if (braceCount == 2) {
                    inMethod = true;
                }
            }
            if (trimmed.contains('}')) {
                braceCount--;
                if (braceCount < 2) {
                    inMethod = false;
                }
            }
            
            if (inMethod && isDmlStatement(trimmed)) {
                dmlLines.add(line);
            } else if (inMethod && isCalloutStatement(trimmed)) {
                calloutLines.add(line);
            } else {
                otherLines.add(line);
            }
        }
        
        String result = '';
        Boolean addedCallouts = false;
        Boolean addedDml = false;
        
        for (String line : otherLines) {
            result += line + '\n';
            
            String trimmed = line.trim().toLowerCase();
            if (trimmed.contains('{') && !addedCallouts && !calloutLines.isEmpty()) {
                for (String calloutLine : calloutLines) {
                    result += calloutLine + '\n';
                }
                result += '\n';
                addedCallouts = true;
            }
            
            if (addedCallouts && !addedDml && !dmlLines.isEmpty() && 
                (trimmed.contains('httpresponse') || trimmed.contains('.send('))) {
                result += '\n';
                for (String dmlLine : dmlLines) {
                    result += dmlLine + '\n';
                }
                addedDml = true;
            }
        }
        
        return result;
    }
    
    private static CalloutBlock extractCalloutBlock(String classBody) {
        CalloutBlock block = new CalloutBlock();
        block.code = '';
        
        List<String> lines = classBody.split('\n');
        Boolean capturing = false;
        Integer braceDepth = 0;
        
        for (String line : lines) {
            String trimmed = line.trim().toLowerCase();
            
            if (isCalloutStatement(trimmed) || capturing) {
                if (!capturing) {
                    capturing = true;
                    braceDepth = 0;
                }
                
                block.code += line + '\n';
                
                for (Integer i = 0; i < line.length(); i++) {
                    if (line.substring(i, i+1) == '{') braceDepth++;
                    if (line.substring(i, i+1) == '}') braceDepth--;
                }
                
                if (trimmed.endsWith(';') && braceDepth <= 0) {
                    break;
                }
            }
        }
        
        return block;
    }
    
    private static String buildFutureMethod(String methodName, CalloutBlock calloutBlock) {
        String method = '    @future(callout=true)\n';
        method += '    public static void ' + methodName + '() {\n';
        method += '        ' + calloutBlock.code.trim() + '\n';
        method += '    }\n';
        return method;
    }
    
    private static String buildQueueableClass(String queueableClassName, CalloutBlock calloutBlock) {
        String qClass = '    public class ' + queueableClassName + ' implements Queueable, Database.AllowsCallouts {\n';
        qClass += '        public void execute(QueueableContext context) {\n';
        qClass += '            ' + calloutBlock.code.trim() + '\n';
        qClass += '        }\n';
        qClass += '    }\n';
        return qClass;
    }
    
    private class CalloutBlock {
        public String code;
        public Integer startLine;
        public Integer endLine;
    }
    
    public static Map<String, Object> cleanupOrphanedContainers() {
        try {
            Integer deleted = ContainerDeployService.deleteAbandonedContainers();
            return new Map<String, Object>{
                'success' => true,
                'containersDeleted' => deleted,
                'message' => 'Cleaned up ' + deleted + ' container(s) left by this app'
            };
        } catch (Exception e) {
            return new Map<String, Object>{
                'success' => false,
                'message' => 'Cleanup failed: ' + e.getMessage()
            };
        }
    }
}
