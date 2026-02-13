@isTest
global class RewardsCalloutServiceMock implements HttpCalloutMock {
    
    private Integer statusCode;
    private String responseBody;
    
    public RewardsCalloutServiceMock(Integer statusCode, String responseBody) {
        this.statusCode = statusCode;
        this.responseBody = responseBody;
    }
    
    global HTTPResponse respond(HTTPRequest req) {
        HttpResponse res = new HttpResponse();
        res.setHeader('Content-Type', 'application/json');
        res.setBody(responseBody);
        res.setStatusCode(statusCode);
        return res;
    }
}
