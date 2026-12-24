/** Stands in for the Tooling API and records what the app sends. */
@IsTest
public class ToolingApiMock implements HttpCalloutMock {
    
    public String state = 'Completed';
    public Object componentFailures;
    public Decimal currentVersion = 50.0;
    public String source = 'public class Sample {}';
    public List<HttpRequest> requests = new List<HttpRequest>();
    
    public HttpResponse respond(HttpRequest req) {
        requests.add(req);
        String endpoint = req.getEndpoint();
        
        if (endpoint.endsWith('/services/data/')) {
            return reply(200, new List<Object>{
                new Map<String, Object>{ 'version' => '9.0' },
                new Map<String, Object>{ 'version' => '68.0' }
            });
        }
        if (req.getMethod() == 'POST') {
            return reply(201, new Map<String, Object>{ 'id' => '1dc000000000001AAA', 'success' => true });
        }
        if (req.getMethod() != 'GET') {
            return reply(204, null);
        }
        if (endpoint.contains('/ContainerAsyncRequest/')) {
            return reply(200, new Map<String, Object>{
                'State' => state,
                'ErrorMsg' => null,
                'DeployDetails' => new Map<String, Object>{ 'componentFailures' => componentFailures }
            });
        }
        if (endpoint.contains('/query/')) {
            return reply(200, new Map<String, Object>{ 'records' => new List<Object>{
                new Map<String, Object>{ 'Id' => '1dc000000000001AAA', 'Name' => 'AVU_1' },
                new Map<String, Object>{ 'Id' => '1dc000000000002AAA', 'Name' => 'SomebodyElses' }
            } });
        }
        return reply(200, new Map<String, Object>{
            'Body' => source,
            'Markup' => source,
            'Metadata' => new Map<String, Object>{
                'apiVersion' => currentVersion,
                'status' => 'Inactive',
                'packageVersions' => new List<Object>{ new Map<String, Object>{ 'namespace' => 'npsp', 'majorNumber' => 3 } }
            }
        });
    }
    
    /** Request bodies posted to one Tooling object. */
    public List<Map<String, Object>> posted(String objectType) {
        List<Map<String, Object>> bodies = new List<Map<String, Object>>();
        for (HttpRequest req : requests) {
            if (req.getMethod() == 'POST' && req.getEndpoint().endsWith('/' + objectType)) {
                bodies.add((Map<String, Object>) JSON.deserializeUntyped(req.getBody()));
            }
        }
        return bodies;
    }
    
    public Integer count(String method) {
        Integer total = 0;
        for (HttpRequest req : requests) {
            if (req.getMethod() == method) {
                total++;
            }
        }
        return total;
    }
    
    private static HttpResponse reply(Integer statusCode, Object body) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(statusCode);
        res.setBody(body == null ? '' : JSON.serialize(body));
        return res;
    }
}
