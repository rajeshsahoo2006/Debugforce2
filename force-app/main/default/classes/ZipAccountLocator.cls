/**
 * ZipAccountLocator
 *
 * Uses a ZIP code input to find Accounts whose Billing or Shipping postal code
 * matches that ZIP (exact match, ZIP+4 supported), and optionally "nearby"
 * accounts by ZIP prefix (first 3 digits) as a lightweight approximation.
 *
 * Notes:
 * - This does NOT do true geospatial distance. For that, you'd need latitude/longitude
 *   for the input ZIP (e.g., Custom Metadata ZIP->lat/long) and geocoded Account
 *   fields (BillingLatitude/BillingLongitude, etc.).
 */
public with sharing class ZipAccountLocator {
    public class Result implements Comparable {
        @AuraEnabled public Id accountId;
        @AuraEnabled public String name;
        @AuraEnabled public String matchType; // 'EXACT_ZIP', 'ZIP_PREFIX', 'WITHIN_RADIUS'
        @AuraEnabled public Decimal distanceMiles; // only populated for WITHIN_RADIUS

        @AuraEnabled public String billingStreet;
        @AuraEnabled public String billingCity;
        @AuraEnabled public String billingState;
        @AuraEnabled public String billingPostalCode;
        @AuraEnabled public String billingCountry;

        @AuraEnabled public String shippingStreet;
        @AuraEnabled public String shippingCity;
        @AuraEnabled public String shippingState;
        @AuraEnabled public String shippingPostalCode;
        @AuraEnabled public String shippingCountry;

        // Natural sort: distanceMiles ascending (nulls last)
        public Integer compareTo(Object other) {
            Result r2 = (Result)other;
            if (this.distanceMiles == r2.distanceMiles) return 0;
            if (this.distanceMiles == null) return 1;
            if (r2.distanceMiles == null) return -1;
            return (this.distanceMiles < r2.distanceMiles) ? -1 : 1;
        }
    }

    /**
     * Find accounts near a ZIP.
     *
     * @param zip 5-digit ZIP code. (ZIP+4 input is accepted; we normalize to 5 digits.)
     * @param includeZipPrefixMatches If true, also include accounts whose postal code shares the same first 3 digits.
     * @param limitSize Max number of accounts returned (applies per query; final result may be <= limitSize).
     */
    @AuraEnabled(cacheable=true)
    public static List<Result> findAccountsNearZip(String zip, Boolean includeZipPrefixMatches, Integer limitSize) {
        String normalizedZip = normalizeZip(zip);
        Integer safeLimit = (limitSize == null || limitSize <= 0) ? 50 : Math.min(limitSize, 200);
        Boolean includePrefix = (includeZipPrefixMatches == null) ? false : includeZipPrefixMatches;

        // Exact match: also supports ZIP+4 stored on Account by matching "12345-" prefix.
        List<Account> exact = [
            SELECT Id, Name,
                   BillingStreet, BillingCity, BillingState, BillingPostalCode, BillingCountry,
                   ShippingStreet, ShippingCity, ShippingState, ShippingPostalCode, ShippingCountry
            FROM Account
            WHERE BillingPostalCode = :normalizedZip
               OR ShippingPostalCode = :normalizedZip
               OR BillingPostalCode LIKE :normalizedZip + '-%'
               OR ShippingPostalCode LIKE :normalizedZip + '-%'
            ORDER BY LastModifiedDate DESC
            LIMIT :safeLimit
        ];

        Map<Id, Result> resultsById = new Map<Id, Result>();
        for (Account a : exact) {
            resultsById.put(a.Id, toResult(a, 'EXACT_ZIP'));
        }

        if (includePrefix) {
            String prefix3 = normalizedZip.substring(0, 3);
            Set<Id> exactIds = new Set<Id>(resultsById.keySet());
            // Prefix match: accounts in same ZIP "region" (first 3 digits), excluding exact matches already captured.
            List<Account> prefixMatches = [
                SELECT Id, Name,
                       BillingStreet, BillingCity, BillingState, BillingPostalCode, BillingCountry,
                       ShippingStreet, ShippingCity, ShippingState, ShippingPostalCode, ShippingCountry
                FROM Account
                WHERE (BillingPostalCode LIKE :prefix3 + '%'
                    OR ShippingPostalCode LIKE :prefix3 + '%')
                  AND Id NOT IN :exactIds
                ORDER BY LastModifiedDate DESC
                LIMIT :safeLimit
            ];
            for (Account a : prefixMatches) {
                if (!resultsById.containsKey(a.Id)) {
                    resultsById.put(a.Id, toResult(a, 'ZIP_PREFIX'));
                }
            }
        }

        return resultsById.values();
    }

    /**
     * True radius search (miles) based on ZIP centroid latitude/longitude.
     *
     * Implementation notes:
     * - Uses a free ZIP→lat/long API under the hood (see ZipGeocodingService).
     * - For performance, we first narrow candidates to accounts sharing the same first 3 ZIP digits,
     *   then compute true distance in Apex using the ZIP centroid lat/long for each candidate.
     *
     * IMPORTANT ORG SETUP:
     * - Add Remote Site Settings (or Named Credential) for https://api.zippopotam.us
     */
    @AuraEnabled
    public static List<Result> findAccountsWithinMiles(String zip, Decimal radiusMiles, Integer limitSize) {
        String normalizedZip = normalizeZip(zip);
        Decimal safeRadius = (radiusMiles == null || radiusMiles <= 0) ? 20 : radiusMiles;
        Integer safeLimit = (limitSize == null || limitSize <= 0) ? 50 : Math.min(limitSize, 200);

        ZipGeocodingService.ZipGeo origin;
        try {
            origin = ZipGeocodingService.getUsZip(normalizedZip);
        } catch (Exception e) {
            // Fallback: if ZIP→lat/long API fails, still return Accounts matching the input ZIP.
            // This keeps Flow/Agent experiences usable even during external API outages.
            System.debug(LoggingLevel.WARN, 'ZIP geocoding failed, falling back to exact ZIP search. Error=' + e.getMessage());
            return findAccountsNearZip(normalizedZip, false, safeLimit);
        }
        Integer candidateLimit = Math.min(safeLimit * 10, 1000);

        // Use the nearby ZIP list (exact ZIP5) from our callout instead of a broad prefix match.
        // This allows us to query by exact matches (IN/=), reducing false positives.
        Integer nearbyZipMaxRows = Math.min(50, Math.max(10, safeLimit)); // cap to keep SOQL small
        Decimal radiusKm = safeRadius * 1.609344;

        Set<String> zip5s = new Set<String>();
        zip5s.add(normalizedZip);
        Boolean usedOverpass = true;
        try {
            for (String z : ZipNearbyPostalCodeService.findNearbyPostalCodeStringsByLatLong(origin.latitude, origin.longitude, radiusKm, nearbyZipMaxRows)) {
                if (z != null && Pattern.matches('^\\d{5}$', z)) zip5s.add(z);
                System.debug(LoggingLevel.INFO, 'Nearby zip: ' + z);
            }
        } catch (Exception e) {
            // Overpass is a best-effort dependency. If it errors/timeouts, fall back to a prefix3 candidate
            // search so the overall feature still works (with more false positives, filtered by haversine).
            usedOverpass = false;
            System.debug(LoggingLevel.WARN, 'Overpass nearby ZIP lookup failed, falling back to prefix match. Error=' + e.getMessage());
        }

        String whereClause;
        if (usedOverpass) {
            // Build dynamic SOQL to support both exact ZIP5 and ZIP+4 ("12345-6789") storage.
            List<String> zipLiterals = new List<String>();
            List<String> likeClauses = new List<String>();
            for (String z : zip5s) {
                zipLiterals.add('\'' + z + '\'');
                likeClauses.add('BillingPostalCode LIKE \'' + z + '-%\'');
                likeClauses.add('ShippingPostalCode LIKE \'' + z + '-%\'');
            }

            String inList = String.join(zipLiterals, ',');
            whereClause =
                '(BillingPostalCode IN (' + inList + ')' +
                ' OR ShippingPostalCode IN (' + inList + ')';
            if (!likeClauses.isEmpty()) {
                whereClause += ' OR ' + String.join(likeClauses, ' OR ');
            }
            whereClause += ')';
        } else {
            // Fallback: prefix-based candidates (includes ZIP+4), filtered by true haversine distance.
            String prefix3 = normalizedZip.substring(0, 3);
            whereClause =
                '(BillingPostalCode LIKE \'' + prefix3 + '%\'' +
                ' OR ShippingPostalCode LIKE \'' + prefix3 + '%\')';
        }

        String soql =
            'SELECT Id, Name,' +
            ' BillingStreet, BillingCity, BillingState, BillingPostalCode, BillingCountry,' +
            ' ShippingStreet, ShippingCity, ShippingState, ShippingPostalCode, ShippingCountry' +
            ' FROM Account' +
            ' WHERE ' + whereClause +
            ' ORDER BY LastModifiedDate DESC' +
            ' LIMIT ' + candidateLimit;

        List<Account> candidates = Database.query(soql);

        // Cache ZIP -> geo lookup to avoid repeat callouts.
        Map<String, ZipGeocodingService.ZipGeo> geoByZip = new Map<String, ZipGeocodingService.ZipGeo>();
        geoByZip.put(origin.zip, origin);

        List<Result> within = new List<Result>();

        // Keep callouts bounded; if you need more scale, preload ZIP geo into Custom Metadata / Custom Object.
        Integer maxPerTxnZipLookups = 40;
        Integer zipLookupsUsed = 0;

        for (Account a : candidates) {
            String billingZip5 = extractZip5(a.BillingPostalCode);
            String shippingZip5 = extractZip5(a.ShippingPostalCode);

            Decimal bestMiles = null;

            if (billingZip5 != null) {
                ZipGeocodingService.ZipGeo g = geoByZip.get(billingZip5);
                if (g == null && zipLookupsUsed < maxPerTxnZipLookups) {
                    g = ZipGeocodingService.getUsZip(billingZip5);
                    geoByZip.put(billingZip5, g);
                    zipLookupsUsed++;
                }
                if (g != null) {
                    bestMiles = haversineMiles(origin.latitude, origin.longitude, g.latitude, g.longitude);
                }
            }

            if (shippingZip5 != null) {
                ZipGeocodingService.ZipGeo g = geoByZip.get(shippingZip5);
                if (g == null && zipLookupsUsed < maxPerTxnZipLookups) {
                    g = ZipGeocodingService.getUsZip(shippingZip5);
                    geoByZip.put(shippingZip5, g);
                    zipLookupsUsed++;
                }
                if (g != null) {
                    Decimal miles = haversineMiles(origin.latitude, origin.longitude, g.latitude, g.longitude);
                    if (bestMiles == null || miles < bestMiles) {
                        bestMiles = miles;
                    }
                }
            }

            if (bestMiles != null && bestMiles <= safeRadius) {
                Result r = toResult(a, 'WITHIN_RADIUS');
                r.distanceMiles = bestMiles.setScale(2);
                within.add(r);
            }
        }

        within.sort(); // uses Result.compareTo()
        // Trim to safeLimit in a way that's compatible with older Apex API versions
        // (List.removeRange isn't available in some versions).
        while (within.size() > safeLimit) {
            within.remove(within.size() - 1);
        }
        return within;
    }

    /**
     * Returns nearby ZIP codes within a mile radius via API callout (GeoNames).
     *
     * GeoNames expects radius in kilometers; we convert miles -> km.
     * You must pass a valid GeoNames username (required by the service).
     */
    @AuraEnabled
    public static List<String> findNearbyZipsWithinMiles(String zip, Decimal radiusMiles, Integer maxRows, String geoNamesUsername) {
        String normalizedZip = normalizeZip(zip);
        Decimal safeMiles = (radiusMiles == null || radiusMiles <= 0) ? 20 : radiusMiles;
        Integer safeMaxRows = (maxRows == null || maxRows <= 0) ? 20 : Math.min(maxRows, 500);

        // Convert miles -> kilometers for GeoNames.
        Decimal radiusKm = safeMiles * 1.609344;
        return ZipNearbyPostalCodeService.findNearbyPostalCodeStrings(
            normalizedZip,
            'US',
            radiusKm,
            safeMaxRows,
            geoNamesUsername
        );
    }

    /**
     * Debug helper: prints the nearby ZIPs returned by the API callout.
     * Use this from Execute Anonymous to see the output in logs.
     */
    @AuraEnabled
    public static void debugNearbyZipsWithinMiles(String zip, Decimal radiusMiles, Integer maxRows, String geoNamesUsername) {
        try {
            List<String> zips = findNearbyZipsWithinMiles(zip, radiusMiles, maxRows, geoNamesUsername);
            System.debug(LoggingLevel.INFO, 'Nearby zips for ' + zip + ' within ' + radiusMiles + ' miles: ' + zips);
        } catch (Exception e) {
            // Keep Execute Anonymous readable: print the error instead of failing the whole script.
            System.debug(LoggingLevel.ERROR, 'Nearby zips call failed: ' + e.getMessage());
        }
    }

    private static Result toResult(Account a, String matchType) {
        Result r = new Result();
        r.accountId = a.Id;
        r.name = a.Name;
        r.matchType = matchType;

        r.billingStreet = a.BillingStreet;
        r.billingCity = a.BillingCity;
        r.billingState = a.BillingState;
        r.billingPostalCode = a.BillingPostalCode;
        r.billingCountry = a.BillingCountry;

        r.shippingStreet = a.ShippingStreet;
        r.shippingCity = a.ShippingCity;
        r.shippingState = a.ShippingState;
        r.shippingPostalCode = a.ShippingPostalCode;
        r.shippingCountry = a.ShippingCountry;
        return r;
    }

    @TestVisible
    private static String extractZip5(String postalCode) {
        if (String.isBlank(postalCode)) return null;
        String z = postalCode.trim();
        Integer dashIdx = z.indexOf('-');
        if (dashIdx > 0) z = z.substring(0, dashIdx);
        if (z.length() != 5 || !Pattern.matches('^\\d{5}$', z)) return null;
        return z;
    }

    @TestVisible
    private static Decimal haversineMiles(Decimal lat1, Decimal lon1, Decimal lat2, Decimal lon2) {
        Double R = 3958.7613; // Earth radius in miles
        Double dLat = degreesToRadians(((Double)lat2) - ((Double)lat1));
        Double dLon = degreesToRadians(((Double)lon2) - ((Double)lon1));
        Double a =
            Math.pow(Math.sin(dLat / 2), 2) +
            Math.cos(degreesToRadians((Double)lat1)) *
            Math.cos(degreesToRadians((Double)lat2)) *
            Math.pow(Math.sin(dLon / 2), 2);
        Double c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
        return (Decimal)(R * c);
    }

    private static Double degreesToRadians(Double degrees) {
        return degrees * (Math.PI / 180.0);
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
            // Note: AuraHandledException can only be thrown from Aura/VF context.
            // This class is used by Flow invocable code paths, so we throw standard Apex exceptions here.
            throw new IllegalArgumentException('ZIP code is required.');
        }
        String z = zip.trim();
        Integer dashIdx = z.indexOf('-');
        if (dashIdx > 0) {
            z = z.substring(0, dashIdx);
        }
        if (z.length() != 5 || !Pattern.matches('^\\d{5}$', z)) {
            throw new IllegalArgumentException('ZIP code must be 5 digits (e.g., 12345).');
        }
        return z;
    }
}