/**
 * RestaurantDetailsFlowAction
 *
 * Flow friendly invocable action to find Business Accounts (restaurants)
 * based on optional Account Name (LIKE), optional Cuisine Type (LIKE),
 * and optional Billing ZIP.
 *
 * Matching rules:
 * - Account RecordType DeveloperName must be 'Business_Account'
 * - ZIP is matched against Account.BillingPostalCode (exact 5-digit or ZIP+4 "12345-xxxx")
 * - Name filter is applied as Account.Name LIKE '%<nameContains>%'
 * - Cuisine Type filter is applied as Account.Cuisine_Type__c LIKE '%<cuisineTypeContains>%'
 */
public with sharing class RestaurantDetailsFlowAction {
    private static final String BUSINESS_RT_DEV = 'Business_Account';

    public class Request {
        // Optional. If blank, no ZIP filter is applied.
        @InvocableVariable
        public String zip;

        // Substring to match within Account.Name using LIKE. If blank, matches all names.
        @InvocableVariable
        public String nameContains;

        // Substring to match within Account.Cuisine_Type__c using LIKE. If blank, matches all cuisine types.
        @InvocableVariable
        public String cuisineTypeContains;

        // Max number of Restaurant_Details__c Ids returned for this request.
        @InvocableVariable
        public Integer limitSize;
    }

    public class Response {
        @InvocableVariable
        public String inputZip;

        @InvocableVariable
        public String inputNameContains;

        @InvocableVariable
        public String inputCuisineTypeContains;

        @InvocableVariable
        public Integer returnedCount;

        // Matched Business Accounts (for optional downstream Get Records in Flow).
        @InvocableVariable
        public List<Id> accountIds;
    }

    @InvocableMethod(
        label='Find Business Accounts by Name, Cuisine Type, and ZIP'
        description='Returns Business Account Ids filtered by optional Name (LIKE), optional Cuisine Type (LIKE), and optional Billing ZIP.'
    )
    public static List<Response> findRestaurantDetails(List<Request> requests) {
        if (requests == null || requests.isEmpty()) return new List<Response>();

        // Prepare responses with stable ordering (1 response per request).
        List<Response> responses = new List<Response>();
        for (Request req : requests) {
            Response r = new Response();
            r.inputZip = (req == null) ? null : req.zip;
            r.inputNameContains = (req == null) ? null : req.nameContains;
            r.inputCuisineTypeContains = (req == null) ? null : req.cuisineTypeContains;
            r.accountIds = new List<Id>();
            r.returnedCount = 0;
            responses.add(r);
        }

        // Group requests by (normalizedZip, namePattern, limit) to reduce duplicate queries.
        Map<String, List<Integer>> idxsByKey = new Map<String, List<Integer>>();
        Map<String, String> zipByKey = new Map<String, String>();
        Map<String, String> namePatternByKey = new Map<String, String>();
        Map<String, String> cuisinePatternByKey = new Map<String, String>();
        Map<String, Integer> limitByKey = new Map<String, Integer>();

        for (Integer i = 0; i < requests.size(); i++) {
            Request req = requests[i];
            if (req == null) continue;

            String normalizedZip = null;
            if (!String.isBlank(req.zip)) {
                try {
                    normalizedZip = normalizeZip(req.zip);
                } catch (Exception e) {
                    // Keep the invocable action non-fatal per-row; response stays empty.
                    continue;
                }
            }

            Integer safeLimit = (req.limitSize == null || req.limitSize <= 0) ? 50 : Math.min(req.limitSize, 200);
            String namePattern = buildNameLikePattern(req.nameContains); // null means "no filter"
            String cuisinePattern = buildCuisineLikePattern(req.cuisineTypeContains); // null means "no filter"

            String key =
                String.valueOf(normalizedZip) + '|' +
                String.valueOf(namePattern) + '|' +
                String.valueOf(cuisinePattern) + '|' +
                String.valueOf(safeLimit);
            if (!idxsByKey.containsKey(key)) {
                idxsByKey.put(key, new List<Integer>());
                zipByKey.put(key, normalizedZip);
                namePatternByKey.put(key, namePattern);
                cuisinePatternByKey.put(key, cuisinePattern);
                limitByKey.put(key, safeLimit);
            }
            idxsByKey.get(key).add(i);
        }

        // Execute one query per unique key.
        for (String key : idxsByKey.keySet()) {
            String zip = zipByKey.get(key);
            String namePattern = namePatternByKey.get(key);
            String cuisinePattern = cuisinePatternByKey.get(key);
            Integer safeLimit = limitByKey.get(key);

            // Build WHERE clause dynamically: omit conditions for blank filters.
            List<String> whereParts = new List<String>();
            whereParts.add('RecordType.DeveloperName = :BUSINESS_RT_DEV');

            String zipDash = null;
            if (!String.isBlank(zip)) {
                zipDash = zip + '-%';
                whereParts.add('(BillingPostalCode = :zip OR BillingPostalCode LIKE :zipDash)');
            }

            if (!String.isBlank(namePattern)) {
                // namePattern is only set when nameContains is not blank.
                whereParts.add('Name LIKE :namePattern');
            }

            if (!String.isBlank(cuisinePattern)) {
                // cuisinePattern is only set when cuisineTypeContains is not blank.
                whereParts.add('Cuisine_Type__c LIKE :cuisinePattern');
            }

            String soql =
                'SELECT Id, Name ' +
                'FROM Account ' +
                'WHERE ' + String.join(whereParts, ' AND ') + ' ' +
                'ORDER BY Name ASC ' +
                'LIMIT :safeLimit';

            List<SObject> accounts = Database.query(soql);

            List<Id> acctIds = new List<Id>();
            for (SObject a : accounts) {
                acctIds.add((Id)a.get('Id'));
            }

            for (Integer idx : idxsByKey.get(key)) {
                responses[idx].accountIds = new List<Id>(acctIds);
                responses[idx].returnedCount = acctIds.size();
            }
        }

        return responses;
    }

    @TestVisible
    private static String buildNameLikePattern(String nameContains) {
        if (String.isBlank(nameContains)) return null; // "no filter"
        return '%' + nameContains.trim() + '%';
    }

    @TestVisible
    private static String buildCuisineLikePattern(String cuisineTypeContains) {
        if (String.isBlank(cuisineTypeContains)) return null; // "no filter"
        return '%' + cuisineTypeContains.trim() + '%';
    }

    /**
     * Normalize ZIP input to 5 digits. Accepts:
     * - "12345"
     * - "12345-6789"
     * - " 12345 " (whitespace)
     */
    @TestVisible
    private static String normalizeZip(String zip) {
        if (String.isBlank(zip)) {
            throw new AuraHandledException('ZIP code is required.');
        }
        String z = zip.trim();
        Integer dashIdx = z.indexOf('-');
        if (dashIdx > 0) {
            z = z.substring(0, dashIdx);
        }
        if (z.length() != 5 || !Pattern.matches('^\\d{5}$', z)) {
            throw new AuraHandledException('ZIP code must be 5 digits (e.g., 12345).');
        }
        return z;
    }
}