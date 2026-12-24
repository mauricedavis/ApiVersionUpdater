/**
 * Records an API version change in the header comment of an Apex class or trigger.
 */
public with sharing class ApexHeaderComment {
    
    public static String recordVersionChange(String body, Decimal fromVersion, Decimal toVersion) {
        if (String.isBlank(body)) {
            return body;
        }
        
        String today = Date.today().format();
        // A name containing the end-of-comment marker would otherwise become live code.
        String userName = UserInfo.getName().replace('*/', '');
        String note = 'API version updated from ' + (fromVersion == null ? 'unknown' : String.valueOf(fromVersion)) +
            ' to ' + toVersion + ' on ' + today + ' by API Version Updater';
        
        Integer headerStart = body.indexOf('/**');
        Integer headerEnd = headerStart < 0 ? -1 : body.indexOf('*/', headerStart + 3);
        Boolean startsWithHeader = headerEnd > 0 && String.isBlank(body.substring(0, headerStart));
        
        if (!startsWithHeader) {
            return '/**\n' +
                ' * @description     : ' + note + '\n' +
                ' * @last modified on  : ' + today + '\n' +
                ' * @last modified by  : ' + userName + '\n' +
                ' */\n' + body;
        }
        
        // Joined by position, never by regex replacement: '$' and '\' in a comment are special there.
        return '/**' + updateLines(body.substring(headerStart + 3, headerEnd), note, today, userName) +
            body.substring(headerEnd);
    }
    
    private static String updateLines(String header, String note, String today, String userName) {
        List<String> output = new List<String>();
        Boolean hasDescription = false;
        Boolean hasModifiedOn = false;
        Boolean hasModifiedBy = false;
        
        for (String line : header.split('\n')) {
            if (line.contains('@group')) {
                continue;
            }
            if (!hasDescription && line.contains('@description')) {
                hasDescription = true;
                String existing = line.substringAfter('@description').trim().removeStart(':').trim();
                output.add(' * @description     : ' + (existing == '' ? note : existing + '. ' + note));
            } else if (line.contains('@last modified on')) {
                hasModifiedOn = true;
                output.add(' * @last modified on  : ' + today);
            } else if (line.contains('@last modified by')) {
                hasModifiedBy = true;
                output.add(' * @last modified by  : ' + userName);
            } else {
                output.add(line);
            }
        }
        
        // The text before the closing marker is normally just indentation.
        String closing = ' ';
        if (output.size() > 1 && String.isBlank(output[output.size() - 1])) {
            closing = output.remove(output.size() - 1);
        }
        if (!hasDescription) {
            output.add(' * @description     : ' + note);
        }
        if (!hasModifiedOn) {
            output.add(' * @last modified on  : ' + today);
        }
        if (!hasModifiedBy) {
            output.add(' * @last modified by  : ' + userName);
        }
        output.add(closing);
        return String.join(output, '\n');
    }
}
