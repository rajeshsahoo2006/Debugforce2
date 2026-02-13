public class RewardsCalloutService{

    public static Integer submitUsersForRewardCallout(String jsonBody) {
        //Set Endpoint from Named Credential IntegrationSB__BalancedLiving
        String endpoint = 'callout:IntegrationSB__BalancedLiving/rewards';
        
        //Make HTTP Callout
        Http http = new Http();
        HttpRequest req = new HttpRequest();
        req.setEndpoint(endpoint);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setBody(jsonBody);
        req.setTimeout(120000);
        
        HttpResponse res = http.send(req);
        
        //Update to return response status code
        return res.getStatusCode();    
    }
}