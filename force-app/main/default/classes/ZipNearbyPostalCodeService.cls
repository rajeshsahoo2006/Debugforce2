/**
 * ZipNearbyPostalCodeService
 *
 * Returns nearby ZIP codes within a radius using free, no-key APIs:
 * - Zippopotam.us: ZIP -> lat/long (ZipGeocodingService)
 * - OpenStreetMap Overpass API: postcodes around a lat/long radius
 *
 * Overpass endpoint:
 *   POST https://overpass-api.de/api/interpreter
 *
 * Notes:
 * - Overpass radius is meters; this service accepts radiusKm.
 * - Results come from OSM data (may be incomplete; can include ZIP+4, which we normalize to ZIP5).
 * - Be mindful of Overpass fair-use/rate limits.
 */
public with sharing class ZipNearbyPostalCodeService {
    public class NearbyPostalCode {
        public String postalCode;
        public String placeName;
        public String adminCode1;
        public Decimal distanceKm;
        public Decimal latitude;
        public Decimal longitude;
    }

    /**
     * Finds nearby postal codes by postal code and country.
     *
     * @param postalCode The origin postal code (e.g., 48326)
     * @param country Two-letter ISO country code (e.g., US). Only 'US' supported for now.
     * @param radiusKm Radius in kilometers
     * @param maxRows Max rows to return
     * @param geoNamesUsername (unused) kept for backward compatibility
     */
    public static List<NearbyPostalCode> findNearbyPostalCodes(
        String postalCode,
        String country,
        Decimal radiusKm,
        Integer maxRows,
        String geoNamesUsername
    ) {
        // Note: AuraHandledException can only be thrown from Aura/VF context.
        // This service is used by Flow invocable code paths, so we throw standard Apex exceptions here.
        if (String.isBlank(postalCode)) throw new IllegalArgumentException('postalCode is required.');
        if (String.isBlank(country)) throw new IllegalArgumentException('country is required.');
        if (country.trim().toUpperCase() != 'US') {
            throw new IllegalArgumentException('Only country=US is supported.');
        }

        Decimal safeRadiusKm = (radiusKm == null || radiusKm <= 0) ? 10 : radiusKm;
        Integer safeMaxRows = (maxRows == null || maxRows <= 0) ? 10 : Math.min(maxRows, 500);

        // Step 1: get origin lat/long from free ZIP API.
        ZipGeocodingService.ZipGeo origin = ZipGeocodingService.getUsZip(extractZip5(postalCode));

        return findNearbyPostalCodesByLatLong(origin.latitude, origin.longitude, safeRadiusKm, safeMaxRows);
    }

    /**
     * Find nearby postal codes around a lat/long (Overpass only; no ZIP->geo lookup).
     */
    public static List<NearbyPostalCode> findNearbyPostalCodesByLatLong(
        Decimal latitude,
        Decimal longitude,
        Decimal radiusKm,
        Integer maxRows
    ) {
        if (latitude == null || longitude == null) throw new IllegalArgumentException('latitude/longitude are required.');
        Decimal safeRadiusKm = (radiusKm == null || radiusKm <= 0) ? 10 : radiusKm;
        Integer safeMaxRows = (maxRows == null || maxRows <= 0) ? 10 : Math.min(maxRows, 500);

        // Query Overpass for nearby postcodes (meters).
        Integer radiusMeters = (Integer)Math.round(((Double)safeRadiusKm) * 1000.0);

        // Attempt 1: `place=postcode` nodes (postcode centroids).
        String qlPostcodeCentroids =
            '[out:json][timeout:25];' +
            'node(around:' + radiusMeters + ',' + latitude + ',' + longitude + ')["place"="postcode"];' +
            'out tags ' + safeMaxRows + ';';

        // Fallback: address nodes with `addr:postcode` (more common in the US).
        String qlAddrPostcodes =
            '[out:json][timeout:25];' +
            'node(around:' + radiusMeters + ',' + latitude + ',' + longitude + ')["addr:postcode"];' +
            'out tags ' + safeMaxRows + ';';

        List<NearbyPostalCode> out = parseOverpassIntoNearbyZips(runOverpassQuery(qlPostcodeCentroids), safeMaxRows);
        if (out.isEmpty()) {
            out = parseOverpassIntoNearbyZips(runOverpassQuery(qlAddrPostcodes), safeMaxRows);
        }
        return out;
    }

    public static List<String> findNearbyPostalCodeStringsByLatLong(
        Decimal latitude,
        Decimal longitude,
        Decimal radiusKm,
        Integer maxRows
    ) {
        List<NearbyPostalCode> rows = findNearbyPostalCodesByLatLong(latitude, longitude, radiusKm, maxRows);
        List<String> out = new List<String>();
        for (NearbyPostalCode r : rows) out.add(r.postalCode);
        return out;
    }

    private static String runOverpassQuery(String ql) {
        HttpRequest req = new HttpRequest();
        req.setMethod('POST');
        req.setEndpoint('https://overpass-api.de/api/interpreter');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
        req.setTimeout(20000);
        req.setBody('data=' + EncodingUtil.urlEncode(ql, 'UTF-8'));

        Http http = new Http();
        HttpResponse res = http.send(req);
        Integer status = res.getStatusCode();
        if (status < 200 || status >= 300) {
            String body = res.getBody();
            if (body != null && body.length() > 500) body = body.substring(0, 500) + '...';
            throw new CalloutException('Overpass error: HTTP ' + status + ' - ' + res.getStatus() + ' body=' + body);
        }
        return res.getBody();
    }

    private static List<NearbyPostalCode> parseOverpassIntoNearbyZips(String responseBody, Integer safeMaxRows) {
        if (String.isBlank(responseBody)) return new List<NearbyPostalCode>();
        Map<String, Object> payload = (Map<String, Object>)JSON.deserializeUntyped(responseBody);
        Object elsObj = payload.get('elements');
        if (elsObj == null) return new List<NearbyPostalCode>();

        List<Object> els = (List<Object>)elsObj;
        Set<String> seen = new Set<String>();
        List<NearbyPostalCode> out = new List<NearbyPostalCode>();

        for (Object o : els) {
            if (o == null) continue;
            Map<String, Object> el = (Map<String, Object>)o;
            Map<String, Object> tags = (Map<String, Object>)el.get('tags');
            if (tags == null) continue;

            // Different OSM conventions:
            // - place=postcode nodes often store the postcode in `name`
            // - some also have `postcode`, `postal_code`, or `addr:postcode`
            String raw =
                (String)(
                    tags.containsKey('postal_code') ? tags.get('postal_code') :
                    (tags.containsKey('postcode') ? tags.get('postcode') :
                    (tags.containsKey('addr:postcode') ? tags.get('addr:postcode') :
                    tags.get('name')))
                );

            String zip5 = extractZip5(raw);
            if (zip5 == null) continue;
            if (seen.contains(zip5)) continue;
            seen.add(zip5);

            NearbyPostalCode npc = new NearbyPostalCode();
            npc.postalCode = zip5;
            out.add(npc);

            if (out.size() >= safeMaxRows) break;
        }

        return out;
    }

    /**
     * Convenience method that returns only the postal code strings.
     * This keeps callers from needing to reference the inner NearbyPostalCode type.
     */
    public static List<String> findNearbyPostalCodeStrings(
        String postalCode,
        String country,
        Decimal radiusKm,
        Integer maxRows,
        String geoNamesUsername
    ) {
        List<NearbyPostalCode> rows = findNearbyPostalCodes(postalCode, country, radiusKm, maxRows, geoNamesUsername);
        List<String> out = new List<String>();
        for (NearbyPostalCode r : rows) out.add(r.postalCode);
        return out;
    }

    private static String extractZip5(String postalCode) {
        if (String.isBlank(postalCode)) return null;
        String z = postalCode.trim();
        Integer dashIdx = z.indexOf('-');
        if (dashIdx > 0) z = z.substring(0, dashIdx);
        if (z.length() != 5 || !Pattern.matches('^\\d{5}$', z)) return null;
        return z;
    }

    private static Decimal tryParseDecimal(Object v) {
        if (v == null) return null;
        try {
            if (v instanceof Decimal) return (Decimal)v;
            if (v instanceof Double) return (Decimal)(Double)v;
            if (v instanceof Integer) return (Decimal)(Integer)v;
            return Decimal.valueOf(String.valueOf(v));
        } catch (Exception e) {
            return null;
        }
    }
}