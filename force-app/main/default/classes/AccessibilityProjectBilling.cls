global class AccessibilityProjectBilling{
    
   @future(callout=true)
   public static void callBillingService(String projectId, Decimal billingAmount){
        //Setup username, password, billAmount, and projectid in BillingServiceProxy.project and then call billProject method
        BillingServiceProxy.project project = new BillingServiceProxy.project();
        project.projectid = projectId;
        project.billAmount = billingAmount;
        
        // Get credentials from BillingServiceCredential external credential
        // Using $Credential merge fields: {!$Credential.BillingServiceCredential.username} and {!$Credential.BillingServiceCredential.password}
        project.username = '{!$Credential.BillingServiceCredential.username}';
        project.password = '{!$Credential.BillingServiceCredential.password}';
        
        // Call billProject method
        BillingServiceProxy.BillProjectResponse response = BillingServiceProxy.billProject(project);
        
        //If response is ok set Accessibility Project Status = Complete
        if (response != null && response.status == 'Success') {
            Accessibility_Project__c projectRecord = [SELECT Id, Status__c FROM Accessibility_Project__c WHERE Id = :projectId LIMIT 1];
            projectRecord.Status__c = 'Complete';
            update projectRecord;
        }
    }
    
}