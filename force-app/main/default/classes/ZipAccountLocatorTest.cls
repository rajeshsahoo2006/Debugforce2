@IsTest
private class ZipAccountLocatorTest {
    @IsTest
    static void testExactZipMatches_billingAndShipping_andZipPlus4Input() {
        Account a1 = new Account(
            Name = 'Exact Billing',
            BillingStreet = '1 Main St',
            BillingCity = 'Town',
            BillingState = 'CA',
            BillingPostalCode = '94105',
            BillingCountry = 'US'
        );
        Account a2 = new Account(
            Name = 'Exact Shipping',
            ShippingStreet = '2 Main St',
            ShippingCity = 'Town',
            ShippingState = 'CA',
            ShippingPostalCode = '94105-1234',
            ShippingCountry = 'US'
        );
        insert new List<Account>{ a1, a2 };

        Test.startTest();
        List<ZipAccountLocator.Result> results = ZipAccountLocator.findAccountsNearZip('94105-9999', false, 50);
        Test.stopTest();

        System.assertEquals(2, results.size(), 'Should match both exact billing ZIP and ZIP+4 shipping ZIP');
        Set<String> matchTypes = new Set<String>();
        Set<String> names = new Set<String>();
        for (ZipAccountLocator.Result r : results) {
            matchTypes.add(r.matchType);
            names.add(r.name);
        }
        System.assert(matchTypes.contains('EXACT_ZIP'), 'Expected EXACT_ZIP match type');
        System.assert(names.contains('Exact Billing'));
        System.assert(names.contains('Exact Shipping'));
    }

    @IsTest
    static void testZipPrefixMatches_whenEnabled() {
        Account exact = new Account(Name = 'Exact', BillingPostalCode = '10001');
        Account near1 = new Account(Name = 'Near 100xx', BillingPostalCode = '10019');
        Account far1 = new Account(Name = 'Far 902xx', BillingPostalCode = '90210');
        insert new List<Account>{ exact, near1, far1 };

        Test.startTest();
        List<ZipAccountLocator.Result> results = ZipAccountLocator.findAccountsNearZip('10001', true, 50);
        Test.stopTest();

        // Should include exact and near, but not far.
        Map<String, ZipAccountLocator.Result> byName = new Map<String, ZipAccountLocator.Result>();
        for (ZipAccountLocator.Result r : results) {
            byName.put(r.name, r);
        }
        System.assertEquals(true, byName.containsKey('Exact'));
        System.assertEquals(true, byName.containsKey('Near 100xx'));
        System.assertEquals(false, byName.containsKey('Far 902xx'));
        System.assertEquals('EXACT_ZIP', byName.get('Exact').matchType);
        System.assertEquals('ZIP_PREFIX', byName.get('Near 100xx').matchType);
    }

    @IsTest
    static void testNormalizeZipValidation() {
        Test.startTest();
        try {
            ZipAccountLocator.findAccountsNearZip(null, false, 10);
            System.assert(false, 'Expected exception for null zip');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('ZIP code is required'));
        }

        try {
            ZipAccountLocator.findAccountsNearZip('12A45', false, 10);
            System.assert(false, 'Expected exception for non-numeric zip');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('ZIP code must be 5 digits'));
        }
        Test.stopTest();
    }

    private class ZipApiMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);

            String endpoint = req.getEndpoint();
            String zip = endpoint.substring(endpoint.lastIndexOf('/') + 1);

            // Return a minimal Zippopotam.us-style payload. Coordinates chosen so:
            // - 48306 and 48326 are within ~20 miles
            // - 48399 is farther than 20 miles
            if (zip == '48306') {
                res.setBody('{"country abbreviation":"US","places":[{"place name":"Rochester","state abbreviation":"MI","latitude":"42.7000","longitude":"-83.1500"}]}');
            } else if (zip == '48326') {
                res.setBody('{"country abbreviation":"US","places":[{"place name":"Auburn Hills","state abbreviation":"MI","latitude":"42.6800","longitude":"-83.2400"}]}');
            } else if (zip == '48399') {
                res.setBody('{"country abbreviation":"US","places":[{"place name":"FarPlace","state abbreviation":"MI","latitude":"43.2000","longitude":"-84.0000"}]}');
            } else {
                res.setStatusCode(404);
                res.setBody('Not Found');
            }
            return res;
        }
    }

    private class NearbyZipsMultiMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            String endpoint = req.getEndpoint();

            // Mock ZIP -> lat/long callout
            if (endpoint != null && endpoint.startsWith('https://api.zippopotam.us/us/')) {
                res.setStatusCode(200);
                String z = endpoint.substring(endpoint.lastIndexOf('/') + 1);
                if (z == '48306') {
                    res.setBody('{"country abbreviation":"US","places":[{"place name":"Rochester","state abbreviation":"MI","latitude":"42.7000","longitude":"-83.1500"}]}');
                } else if (z == '48326') {
                    res.setBody('{"country abbreviation":"US","places":[{"place name":"Auburn Hills","state abbreviation":"MI","latitude":"42.6800","longitude":"-83.2400"}]}');
                } else if (z == '48399') {
                    res.setBody('{"country abbreviation":"US","places":[{"place name":"FarPlace","state abbreviation":"MI","latitude":"43.2000","longitude":"-84.0000"}]}');
                } else if (z == '48307') {
                    res.setBody('{"country abbreviation":"US","places":[{"place name":"Rochester Hills","state abbreviation":"MI","latitude":"42.6600","longitude":"-83.1300"}]}');
                } else {
                    res.setStatusCode(404);
                    res.setBody('Not Found');
                }
                return res;
            }

            // Mock Overpass nearby postcode query
            if (endpoint != null && endpoint.startsWith('https://overpass-api.de/api/interpreter')) {
                res.setStatusCode(200);
                res.setBody('{"elements":[' +
                            '{"type":"node","id":1,"tags":{"addr:postcode":"48326"}},' +
                            '{"type":"node","id":2,"tags":{"addr:postcode":"48307-1234"}},' +
                            '{"type":"node","id":3,"tags":{"addr:postcode":"48399"}},' +
                            '{"type":"node","id":4,"tags":{"addr:postcode":"48326"}}' +
                            ']}');
                return res;
            }

            res.setStatusCode(500);
            res.setBody('Unexpected endpoint: ' + endpoint);
            return res;
        }
    }

    private class ZipGeoFailureMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            String endpoint = req.getEndpoint();

            if (endpoint != null && endpoint.startsWith('https://api.zippopotam.us/us/')) {
                // Simulate upstream outage.
                res.setStatusCode(500);
                res.setBody('Upstream error');
                return res;
            }

            if (endpoint != null && endpoint.startsWith('https://overpass-api.de/api/interpreter')) {
                // Should not be called if geocoding fails first, but keep deterministic behavior.
                res.setStatusCode(504);
                res.setBody('Gateway Timeout');
                return res;
            }

            res.setStatusCode(500);
            res.setBody('Unexpected endpoint: ' + endpoint);
            return res;
        }
    }

    @IsTest
    static void testWithinMiles_returnsNearbyZipWithin20Miles() {
        // Candidates are narrowed by prefix3 = 483.
        Account near = new Account(Name = 'Near Zip', BillingPostalCode = '48326');
        Account far = new Account(Name = 'Far Zip', BillingPostalCode = '48399');
        insert new List<Account>{ near, far };

        Test.setMock(HttpCalloutMock.class, new NearbyZipsMultiMock());

        Test.startTest();
        List<ZipAccountLocator.Result> results = ZipAccountLocator.findAccountsWithinMiles('48306', 20, 50);
        Test.stopTest();

        Map<String, ZipAccountLocator.Result> byName = new Map<String, ZipAccountLocator.Result>();
        for (ZipAccountLocator.Result r : results) {
            byName.put(r.name, r);
        }

        System.assertEquals(true, byName.containsKey('Near Zip'), 'Expected 48326 account to be within 20 miles');
        System.assertEquals(false, byName.containsKey('Far Zip'), 'Expected 48399 account to be outside 20 miles');
        System.assertEquals('WITHIN_RADIUS', byName.get('Near Zip').matchType);
        System.assertNotEquals(null, byName.get('Near Zip').distanceMiles);
    }

    @IsTest
    static void testFindNearbyZipsWithinMiles_returnsPostalCodes() {
        Test.setMock(HttpCalloutMock.class, new NearbyZipsMultiMock());

        Test.startTest();
        List<String> zips = ZipAccountLocator.findNearbyZipsWithinMiles('48306', 10, 10, 'myUser');
        // Also ensure the debug helper compiles and executes (logs aren't asserted in tests).
        ZipAccountLocator.debugNearbyZipsWithinMiles('48306', 10, 10, 'myUser');
        Test.stopTest();

        System.assertEquals(true, zips.contains('48326'));
        System.assertEquals(true, zips.contains('48307'));
    }

    @IsTest
    static void testFlowInvocable_radiusMode_returnsIds() {
        Account near = new Account(Name = 'Near Zip', BillingPostalCode = '48326');
        insert near;

        Test.setMock(HttpCalloutMock.class, new NearbyZipsMultiMock());

        ZipAccountLocatorFlowAction.Request req = new ZipAccountLocatorFlowAction.Request();
        req.zip = '48306';
        req.radiusMiles = 20;
        req.limitSize = 10;

        Test.startTest();
        List<ZipAccountLocatorFlowAction.Response> resp = ZipAccountLocatorFlowAction.findAccounts(new List<ZipAccountLocatorFlowAction.Request>{ req });
        Test.stopTest();

        System.assertEquals(1, resp.size());
        System.assertEquals('48306', resp[0].inputZip);
        System.assertEquals(1, resp[0].returnedCount);
        System.assertEquals(true, resp[0].accountIds.contains(near.Id));
    }

    @IsTest
    static void testRadiusMode_fallsBackToExactZip_whenGeoApiFails() {
        // If ZIP→geo lookup is down, we should still return accounts that match the input ZIP.
        Account exact = new Account(Name = 'Exact Billing', BillingPostalCode = '48306');
        insert exact;

        Test.setMock(HttpCalloutMock.class, new ZipGeoFailureMock());

        Test.startTest();
        List<ZipAccountLocator.Result> results = ZipAccountLocator.findAccountsWithinMiles('48306', 20, 50);
        Test.stopTest();

        System.assertEquals(1, results.size(), 'Expected fallback to exact ZIP match when geocoding fails');
        System.assertEquals('Exact Billing', results[0].name);
        System.assertEquals('EXACT_ZIP', results[0].matchType);
    }

    @IsTest
    static void testFlowInvocable_radiusMode_fallsBackToExactZip_whenGeoApiFails() {
        Account exact = new Account(Name = 'Exact Billing', BillingPostalCode = '48306');
        insert exact;

        Test.setMock(HttpCalloutMock.class, new ZipGeoFailureMock());

        ZipAccountLocatorFlowAction.Request req = new ZipAccountLocatorFlowAction.Request();
        req.zip = '48306';
        req.radiusMiles = 20;
        req.limitSize = 10;

        Test.startTest();
        List<ZipAccountLocatorFlowAction.Response> resp =
            ZipAccountLocatorFlowAction.findAccounts(new List<ZipAccountLocatorFlowAction.Request>{ req });
        Test.stopTest();

        System.assertEquals(1, resp.size());
        System.assertEquals(1, resp[0].returnedCount);
        System.assertEquals(true, resp[0].accountIds.contains(exact.Id));
    }

    @IsTest
    static void testFlowInvocable_nonRadiusMode_returnsIds() {
        Account a1 = new Account(Name='Exact Billing', BillingPostalCode='94105');
        insert a1;

        ZipAccountLocatorFlowAction.Request req = new ZipAccountLocatorFlowAction.Request();
        req.zip = '94105';
        req.includeZipPrefixMatches = false;
        req.limitSize = 10;

        Test.startTest();
        List<ZipAccountLocatorFlowAction.Response> resp = ZipAccountLocatorFlowAction.findAccounts(new List<ZipAccountLocatorFlowAction.Request>{ req });
        Test.stopTest();

        System.assertEquals(1, resp.size());
        System.assertEquals(1, resp[0].returnedCount);
        System.assertEquals(true, resp[0].accountIds.contains(a1.Id));
    }
}