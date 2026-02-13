public with sharing class NearbyPostalCodeService {

    public class Result {
        @AuraEnabled public List<String> nearbyPostalCodes = new List<String>();
    }

    @AuraEnabled(cacheable=true)
    public static Result getNearbyPostalCodes(String postalCode, String countryCode) {
        if (String.isBlank(postalCode)) {
            throw new AuraHandledException('Postal code is required');
        }
        if (String.isBlank(countryCode)) {
            throw new AuraHandledException('Country code is required');
        }

        Decimal radiusMiles = 10;
        Decimal radiusKm = radiusMiles * 1.60934;

        String geoNamesUsername = 'rajeshsahoo2006';

        String endpoint =
            'https://secure.geonames.org/findNearbyPostalCodesJSON'
            + '?postalcode=' + EncodingUtil.urlEncode(postalCode.trim(), 'UTF-8')
            + '&country=' + EncodingUtil.urlEncode(countryCode.trim().toUpperCase(), 'UTF-8')
            + '&radius=' + String.valueOf(radiusKm)
            + '&maxRows=200'
            + '&username=' + EncodingUtil.urlEncode(geoNamesUsername, 'UTF-8');

        HttpRequest req = new HttpRequest();
        req.setMethod('GET');
        req.setEndpoint(endpoint);
        req.setTimeout(10000);

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AuraHandledException(
                'GeoNames failed. HTTP ' + res.getStatusCode()
                + ' ' + res.getStatus()
                + '. Body=' + res.getBody()
            );
        }


        Map<String, Object> payload =
            (Map<String, Object>) JSON.deserializeUntyped(res.getBody());

        Result out = new Result();
        if (payload.containsKey('postalCodes')) {
            for (Object o : (List<Object>) payload.get('postalCodes')) {
                Map<String, Object> row = (Map<String, Object>) o;
                out.nearbyPostalCodes.add(String.valueOf(row.get('postalCode')));
            }
        }
        return out;
    }
}