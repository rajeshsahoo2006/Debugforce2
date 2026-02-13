/**
 * ZipAccountLocatorFlowAction
 *
 * Flow/Agentforce friendly invocable wrapper around ZipAccountLocator.
 *
 * Why a wrapper?
 * - Flow can't consume List<ZipAccountLocator.Result> directly.
 * - Invocable methods require List<Request> -> List<Response>.
 *
 * Setup required for radius search:
 * - Remote Site Settings (or Named Credential) for https://api.zippopotam.us
 */
public with sharing class ZipAccountLocatorFlowAction {
    public class Request {
        @InvocableVariable(required=true)
        public String zip;

        @InvocableVariable
        public Decimal radiusMiles; // if provided (>0), uses true radius search

        @InvocableVariable
        public Integer limitSize;

        @InvocableVariable
        public Boolean includeZipPrefixMatches; // only used for non-radius search
    }

    public class Response {
        @InvocableVariable
        public String inputZip;

        @InvocableVariable
        public Decimal radiusMiles;

        @InvocableVariable
        public Integer returnedCount;

        // Flow can use these IDs to Get Records (Account) downstream.
        @InvocableVariable
        public List<Id> accountIds;
    }

    @InvocableMethod(label='Find Accounts Near ZIP' description='Returns Account Ids near an input ZIP. If radiusMiles > 0, uses a true distance search; otherwise uses ZIP matching.')
    public static List<Response> findAccounts(List<Request> requests) {
        if (requests == null || requests.isEmpty()) return new List<Response>();

        List<Response> responses = new List<Response>();
        for (Request req : requests) {
            Response r = new Response();
            r.inputZip = req == null ? null : req.zip;
            r.radiusMiles = (req == null ? null : req.radiusMiles);

            if (req == null || String.isBlank(req.zip)) {
                r.accountIds = new List<Id>();
                r.returnedCount = 0;
                responses.add(r);
                continue;
            }

            Integer limitSize = (req.limitSize == null || req.limitSize <= 0) ? 50 : Math.min(req.limitSize, 200);

            List<Id> ids = new List<Id>();
            if (req.radiusMiles != null && req.radiusMiles > 0) {
                List<ZipAccountLocator.Result> found = ZipAccountLocator.findAccountsWithinMiles(req.zip, req.radiusMiles, limitSize);
                for (ZipAccountLocator.Result fr : found) ids.add(fr.accountId);
            } else {
                Boolean includePrefix = (req.includeZipPrefixMatches == null) ? false : req.includeZipPrefixMatches;
                List<ZipAccountLocator.Result> found = ZipAccountLocator.findAccountsNearZip(req.zip, includePrefix, limitSize);
                for (ZipAccountLocator.Result fr : found) ids.add(fr.accountId);
            }

            r.accountIds = ids;
            r.returnedCount = ids.size();
            responses.add(r);
        }

        return responses;
    }
}