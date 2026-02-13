/**
 * Apex Controller for Restaurant List Component
 * Retrieves restaurant Account records with all relevant fields
 * Uses 'without sharing' to allow guest users to access public restaurant data
 */
public without sharing class RestaurantController {
    // Enforce that the restaurant list only returns Business Accounts.
    // Uses DeveloperName (stable across orgs vs. RecordTypeId).
    private static final String BUSINESS_ACCOUNT_RECORDTYPE_DEV_NAME = 'Business_Account';
    
    /**
     * Helper method to get available custom fields on Account
     * Returns a set of field names that exist
     */
    private static Set<String> getAvailableCustomFields() {
        Set<String> availableFields = new Set<String>();
        Schema.DescribeSObjectResult accountDescribe = Account.SObjectType.getDescribe();
        Map<String, Schema.SObjectField> fieldMap = accountDescribe.fields.getMap();
        
        // List of custom fields we want to check
        List<String> fieldsToCheck = new List<String>{
            'Cuisine__c',
            'Rating__c',
            'MinPrice__c',
            'MaxPrice__c',
            'KidFriendly__c',
            'ReviewCount__c',
            'BookedToday__c',
            'AvailableTimes__c',
            'Points__c',
            'ImageUrl__c'
        };
        
        for (String fieldName : fieldsToCheck) {
            // fieldMap keys are the API names (case-sensitive as returned by describe)
            if (fieldMap.containsKey(fieldName)) {
                availableFields.add(fieldName);
            }
        }
        
        return availableFields;
    }
    
    /**
     * Debug method to get list of available custom fields
     * Can be called from Developer Console or anonymous Apex
     * 
     * @return List of available custom field names
     */
    @AuraEnabled(cacheable=true)
    public static List<String> getAvailableFields() {
        Set<String> fields = getAvailableCustomFields();
        List<String> fieldList = new List<String>(fields);
        fieldList.sort();
        return fieldList;
    }
    
    /**
     * Builds a dynamic SOQL query string with only available fields
     */
    private static String buildRestaurantQuery(Set<String> availableFields) {
        List<String> fields = new List<String>{
            'Id',
            'Name',
            'BillingStreet',
            'BillingCity',
            'BillingState',
            'BillingPostalCode'
        };
        
        // Add custom fields that exist
        if (availableFields.contains('Cuisine__c')) fields.add('Cuisine__c');
        if (availableFields.contains('Rating__c')) fields.add('Rating__c');
        if (availableFields.contains('MinPrice__c')) fields.add('MinPrice__c');
        if (availableFields.contains('MaxPrice__c')) fields.add('MaxPrice__c');
        if (availableFields.contains('KidFriendly__c')) fields.add('KidFriendly__c');
        if (availableFields.contains('ReviewCount__c')) fields.add('ReviewCount__c');
        if (availableFields.contains('BookedToday__c')) fields.add('BookedToday__c');
        if (availableFields.contains('AvailableTimes__c')) fields.add('AvailableTimes__c');
        if (availableFields.contains('Points__c')) fields.add('Points__c');
        if (availableFields.contains('ImageUrl__c')) fields.add('ImageUrl__c');
        
        String orderBy = availableFields.contains('Rating__c') 
            ? 'ORDER BY Rating__c DESC NULLS LAST, Name ASC' 
            : 'ORDER BY Name ASC';
        
        return 'SELECT ' + String.join(fields, ', ') +
               ' FROM Account' +
               ' WHERE RecordType.DeveloperName = \'' + BUSINESS_ACCOUNT_RECORDTYPE_DEV_NAME + '\'' +
               orderBy + ' LIMIT 1000';
    }
    
    /**
     * Retrieves all restaurant Account records
     * Restaurants are returned as Business Accounts (no cuisine-based filtering)
     * Only queries fields that exist in the org
     * 
     * @return List of Account records with restaurant fields
     */
    @AuraEnabled(cacheable=true)
    public static List<Account> getRestaurants() {
        try {
            Set<String> availableFields = getAvailableCustomFields();
            String queryString = buildRestaurantQuery(availableFields);
            return Database.query(queryString);
        } catch (Exception e) {
            throw new AuraHandledException('Error retrieving restaurants: ' + e.getMessage());
        }
    }
    
    /**
     * Builds a dynamic SOQL query string (no cuisine filtering).
     * Kept for backward compatibility with callers of getRestaurantsByCuisine.
     */
    private static String buildRestaurantQueryByCuisine(Set<String> availableFields, String cuisine) {
        List<String> fields = new List<String>{
            'Id',
            'Name',
            'BillingStreet',
            'BillingCity',
            'BillingState',
            'BillingPostalCode'
        };
        
        // Add custom fields that exist
        if (availableFields.contains('Cuisine__c')) fields.add('Cuisine__c');
        if (availableFields.contains('Rating__c')) fields.add('Rating__c');
        if (availableFields.contains('MinPrice__c')) fields.add('MinPrice__c');
        if (availableFields.contains('MaxPrice__c')) fields.add('MaxPrice__c');
        if (availableFields.contains('KidFriendly__c')) fields.add('KidFriendly__c');
        if (availableFields.contains('ReviewCount__c')) fields.add('ReviewCount__c');
        if (availableFields.contains('BookedToday__c')) fields.add('BookedToday__c');
        if (availableFields.contains('AvailableTimes__c')) fields.add('AvailableTimes__c');
        if (availableFields.contains('Points__c')) fields.add('Points__c');
        if (availableFields.contains('ImageUrl__c')) fields.add('ImageUrl__c');
        
        String orderBy = availableFields.contains('Rating__c') 
            ? 'ORDER BY Rating__c DESC NULLS LAST, Name ASC' 
            : 'ORDER BY Name ASC';
        
        return 'SELECT ' + String.join(fields, ', ') +
               ' FROM Account' +
               ' WHERE RecordType.DeveloperName = \'' + BUSINESS_ACCOUNT_RECORDTYPE_DEV_NAME + '\'' +
               orderBy + ' LIMIT 1000';
    }
    
    /**
     * Retrieves restaurants filtered by cuisine type
     * NOTE: Cuisine filtering has been intentionally removed.
     * Only queries fields that exist in the org
     * 
     * @param cuisine The cuisine type to filter by
     * @return List of Account records (Business Accounts)
     */
    @AuraEnabled(cacheable=true)
    public static List<Account> getRestaurantsByCuisine(String cuisine) {
        try {
            Set<String> availableFields = getAvailableCustomFields();
            String queryString = buildRestaurantQueryByCuisine(availableFields, cuisine);
            return Database.query(queryString);
        } catch (Exception e) {
            throw new AuraHandledException('Error retrieving restaurants by cuisine: ' + e.getMessage());
        }
    }
}