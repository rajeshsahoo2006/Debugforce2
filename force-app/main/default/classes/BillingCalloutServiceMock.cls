@isTest
global class BillingCalloutServiceMock implements WebServiceMock {
    
    private String status;
    private String message;
    
    public BillingCalloutServiceMock(String status, String message) {
        this.status = status;
        this.message = message;
    }
    
    global void doInvoke(
        Object stub, Object request, Map<String, Object> response,
        String endpoint, String soapAction, String requestName,
        String responseNS, String responseName, String responseType) {
        
        // Handle billProject SOAP request
        // Check if this is a billProject request by checking the request type or request name
        if (request instanceof BillingServiceProxy.billProjectRequest_element || 
            (requestName != null && requestName.contains('billProject'))) {
            BillingServiceProxy.billProjectResponse_element responseElement = new BillingServiceProxy.billProjectResponse_element();
            responseElement.status = this.status;
            response.put('response_x', responseElement);
        } else {
            // For any other request, still return a response to avoid null pointer exceptions
            BillingServiceProxy.billProjectResponse_element responseElement = new BillingServiceProxy.billProjectResponse_element();
            responseElement.status = this.status;
            response.put('response_x', responseElement);
        }
    }
}
