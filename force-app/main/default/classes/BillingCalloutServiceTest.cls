@isTest
private class BillingCalloutServiceTest {
    
    @isTest
    static void testCallBillingServiceSuccess() {
        // Create test Accessibility Project
        Accessibility_Project__c project = new Accessibility_Project__c(
            Amount__c = 1000.00,
            Status__c = 'Submitted'
        );
        insert project;
        
        // Create mock response for successful callout
        BillingCalloutServiceMock mock = new BillingCalloutServiceMock('Success', 'Billing submitted successfully');
        Test.setMock(WebServiceMock.class, mock);
        
        Test.startTest();
        try {
            AccessibilityProjectBilling.callBillingService(project.Id, project.Amount__c);
        } catch (Exception e) {
            System.assert(false, 'callBillingService should not throw an exception: ' + e.getMessage());
        }
        Test.stopTest();
        
        // Verify the project status was updated to Complete
        Accessibility_Project__c updatedProject = [SELECT Id, Status__c FROM Accessibility_Project__c WHERE Id = :project.Id LIMIT 1];
        System.assertEquals('Complete', updatedProject.Status__c, 'Project status should be updated to Complete');
    }
    
    @isTest
    static void testCallBillingServiceFailure() {
        // Create test Accessibility Project
        Accessibility_Project__c project = new Accessibility_Project__c(
            Amount__c = 1000.00,
            Status__c = 'Submitted'
        );
        insert project;
        
        // Create mock response for failed callout
        BillingCalloutServiceMock mock = new BillingCalloutServiceMock('Error', 'Billing submission failed');
        Test.setMock(WebServiceMock.class, mock);
        
        Test.startTest();
        try {
            AccessibilityProjectBilling.callBillingService(project.Id, project.Amount__c);
        } catch (Exception e) {
            System.assert(false, 'callBillingService should not throw an exception: ' + e.getMessage());
        }
        Test.stopTest();
        
        // Verify the project status was NOT updated (still Submitted)
        Accessibility_Project__c updatedProject = [SELECT Id, Status__c FROM Accessibility_Project__c WHERE Id = :project.Id LIMIT 1];
        System.assertEquals('Submitted', updatedProject.Status__c, 'Project status should remain Submitted on failure');
    }
    
    @isTest
    static void testBillingServiceProxyBillProject() {
        // Create test project data
        BillingServiceProxy.project project = new BillingServiceProxy.project();
        project.projectid = 'a0X000000000001AAA';
        project.billAmount = 1500.00;
        project.username = 'testuser';
        project.password = 'testpass';
        
        // Create mock response
        BillingCalloutServiceMock mock = new BillingCalloutServiceMock('Success', 'Billing submitted successfully');
        Test.setMock(WebServiceMock.class, mock);
        
        Test.startTest();
        BillingServiceProxy.BillProjectResponse response = BillingServiceProxy.billProject(project);
        Test.stopTest();
        
        System.assertNotEquals(null, response, 'Response should not be null');
        System.assertEquals('Success', response.status, 'Response status should be Success');
    }
    
    @isTest
    static void testBillingServiceProxyBillProjectError() {
        // Create test project data
        BillingServiceProxy.project project = new BillingServiceProxy.project();
        project.projectid = 'a0X000000000001AAA';
        project.billAmount = 1500.00;
        project.username = 'testuser';
        project.password = 'testpass';
        
        // Create mock response for error
        BillingCalloutServiceMock mock = new BillingCalloutServiceMock('Error', 'Invalid credentials');
        Test.setMock(WebServiceMock.class, mock);
        
        Test.startTest();
        BillingServiceProxy.BillProjectResponse response = BillingServiceProxy.billProject(project);
        Test.stopTest();
        
        System.assertNotEquals(null, response, 'Response should not be null');
        System.assertEquals('Error', response.status, 'Response status should be Error');
    }
    
    @isTest
    static void testBillingServiceProxyWithNullValues() {
        // Create test project data with null values
        BillingServiceProxy.project project = new BillingServiceProxy.project();
        project.projectid = null;
        project.billAmount = null;
        project.username = null;
        project.password = null;
        
        // Create mock response
        BillingCalloutServiceMock mock = new BillingCalloutServiceMock('Error', 'Missing required fields');
        Test.setMock(WebServiceMock.class, mock);
        
        Test.startTest();
        BillingServiceProxy.BillProjectResponse response = BillingServiceProxy.billProject(project);
        Test.stopTest();
        
        System.assertNotEquals(null, response, 'Response should not be null');
    }
    
    @isTest
    static void testBillingServiceProxyPort() {
        // Test the InvoicesPortSoap11 directly
        BillingServiceProxy.InvoicesPortSoap11 port = new BillingServiceProxy.InvoicesPortSoap11();
        
        BillingServiceProxy.project project = new BillingServiceProxy.project();
        project.projectid = 'a0X000000000001AAA';
        project.billAmount = 2000.00;
        project.username = 'testuser';
        project.password = 'testpass';
        
        // Create mock response
        BillingCalloutServiceMock mock = new BillingCalloutServiceMock('Success', 'Billing submitted successfully');
        Test.setMock(WebServiceMock.class, mock);
        
        Test.startTest();
        String status = port.billProject(project);
        Test.stopTest();
        
        System.assertNotEquals(null, status, 'Status should not be null');
        System.assertEquals('Success', status, 'Status should be Success');
    }
    
    @isTest
    static void testAccessibilityProjectBillingWithDifferentAmounts() {
        // Test with different billing amounts
        List<Accessibility_Project__c> projects = new List<Accessibility_Project__c>();
        for (Integer i = 0; i < 5; i++) {
            Accessibility_Project__c project = new Accessibility_Project__c(
                Amount__c = 500.00 * (i + 1),
                Status__c = 'Submitted'
            );
            projects.add(project);
        }
        insert projects;
        
        // Create mock response
        BillingCalloutServiceMock mock = new BillingCalloutServiceMock('Success', 'Billing submitted successfully');
        Test.setMock(WebServiceMock.class, mock);
        
        Test.startTest();
        for (Accessibility_Project__c project : projects) {
            AccessibilityProjectBilling.callBillingService(project.Id, project.Amount__c);
        }
        Test.stopTest();
        
        // Verify all projects were updated
        List<Accessibility_Project__c> updatedProjects = [SELECT Id, Status__c FROM Accessibility_Project__c WHERE Id IN :projects];
        for (Accessibility_Project__c project : updatedProjects) {
            System.assertEquals('Complete', project.Status__c, 'All projects should be updated to Complete');
        }
    }
}
