/**
 * ZipGeocodingService
 *
 * Free ZIP -> latitude/longitude lookup using the Zippopotam.us API:
 *   GET https://api.zippopotam.us/us/48306
 *
 * ORG SETUP:
 * - Add Remote Site Settings for https://api.zippopotam.us (or use a Named Credential + custom endpoint logic).
 *
 * Notes:
 * - This API has no API key for basic usage, but availability/limits are outside Salesforce control.
 * - For production-scale usage, cache ZIP geo results in Custom Metadata or a Custom Object to avoid callout limits.
 */
public with sharing class ZipGeocodingService {
    public class ZipGeo {
        @AuraEnabled public String zip;
        @AuraEnabled public Decimal latitude;
        @AuraEnabled public Decimal longitude;
        @AuraEnabled public String city;
        @AuraEnabled public String state;
        @AuraEnabled public String country;
    }

    public static ZipGeo getUsZip(String zip5) {
        if (String.isBlank(zip5) || !Pattern.matches('^\\d{5}$', zip5.trim())) {
            // Note: AuraHandledException can only be thrown from Aura/VF context.
            // This service is used by Flow invocable code paths, so we throw standard Apex exceptions here.
            throw new IllegalArgumentException('ZIP code must be 5 digits (e.g., 12345).');
        }
        String normalized = zip5.trim();

        HttpRequest req = new HttpRequest();
        req.setMethod('GET');
        req.setEndpoint('https://api.zippopotam.us/us/' + EncodingUtil.urlEncode(normalized, 'UTF-8'));
        req.setTimeout(10000);

        Http http = new Http();
        HttpResponse res;
        try {
            res = http.send(req);
        } catch (System.CalloutException e) {
            throw new CalloutException('ZIP lookup failed. Check Remote Site Settings / Named Credential and try again.');
        }

        Integer status = res.getStatusCode();
        if (status == 404) {
            throw new CalloutException('Unknown ZIP code: ' + normalized);
        }
        if (status >= 300) {
            throw new CalloutException('ZIP lookup failed (HTTP ' + status + ').');
        }

        Map<String, Object> payload = (Map<String, Object>)JSON.deserializeUntyped(res.getBody());
        List<Object> places = (List<Object>)payload.get('places');
        if (places == null || places.isEmpty()) {
            throw new CalloutException('ZIP lookup returned no places for: ' + normalized);
        }

        Map<String, Object> first = (Map<String, Object>)places[0];

        ZipGeo g = new ZipGeo();
        g.zip = normalized;
        g.city = (String)first.get('place name');
        g.state = (String)first.get('state abbreviation');
        g.country = (String)payload.get('country abbreviation');

        // API returns lat/long as strings.
        String latStr = (String)first.get('latitude');
        String lonStr = (String)first.get('longitude');
        g.latitude = (latStr == null) ? null : Decimal.valueOf(latStr);
        g.longitude = (lonStr == null) ? null : Decimal.valueOf(lonStr);

        if (g.latitude == null || g.longitude == null) {
            throw new CalloutException('ZIP lookup returned missing coordinates for: ' + normalized);
        }

        return g;
    }
}