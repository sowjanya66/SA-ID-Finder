/**
 * @description       Controller for SA ID Holiday Finder LWC.
 *                    Validates and decodes a South African ID Number,
 *                    persists search data, and retrieves public holidays.
 * @author            CloudSmiths Assessment
 * @group             SA ID Holiday Finder
 *
 * Best Practices Applied:
 *  ✅ with sharing  — enforces org-level sharing rules
 *  ✅ Named Credential  — no hardcoded endpoint URL
 *  ✅ Custom Metadata Type  — no hardcoded API key or config values
 *  ✅ @AuraEnabled(cacheable=false)  — write operation, never cached
 *  ✅ Callout before DML  — prevents "uncommitted work pending" error
 *  ✅ Explicit insert/update  — avoids MISSING_ARGUMENT upsert bug
 *  ✅ Re-query after DML  — guarantees fresh field values returned
 *  ✅ @TestVisible  — parseHolidays testable without HTTP callout
 *  ✅ System.debug with LoggingLevel  — structured error logging
 *  ✅ EncodingUtil.urlEncode  — safe query parameter encoding
 *  ✅ No hardcoded SOQL strings  — bind variables throughout
 */
public with sharing class SAIDHolidayController {

    private static final String NAMED_CREDENTIAL  = 'callout:Calendarific_API';
    private static final String HOLIDAYS_PATH     = '/holidays';
    private static final String METADATA_DEV_NAME = 'Default';

    // =========================================================================
    // Inner Classes
    // =========================================================================

    /**
     * @description Wrapper returned to the LWC after processing an ID number.
     */
    public class IDDecodeResult {
        @AuraEnabled public Boolean              isValid      { get; set; }
        @AuraEnabled public String               errorMessage { get; set; }
        @AuraEnabled public String               idNumber     { get; set; }
        @AuraEnabled public String               dateOfBirth  { get; set; }
        @AuraEnabled public String               gender       { get; set; }
        @AuraEnabled public Boolean              isSACitizen  { get; set; }
        @AuraEnabled public Integer              birthYear    { get; set; }
        @AuraEnabled public Integer              searchCount  { get; set; }
        @AuraEnabled public List<HolidayWrapper> holidays     { get; set; }
    }

    /**
     * @description Represents a single public holiday from the Calendarific API.
     *              Field names avoid Apex reserved words (date, type).
     */
    public class HolidayWrapper {
        @AuraEnabled public String name        { get; set; }
        @AuraEnabled public String description { get; set; }
        @AuraEnabled public String holidayDate { get; set; }
        @AuraEnabled public String holidayType { get; set; }
    }

    // =========================================================================
    // Public AuraEnabled Methods
    // =========================================================================

    /**
     * @description Validates, decodes, persists and fetches holidays for an ID.
     *              cacheable=false because this method performs DML.
     * @param  idNumber  13-digit South African ID Number
     * @return           IDDecodeResult with decoded info and holiday list
     */
    @AuraEnabled(cacheable=false)
    public static IDDecodeResult processIDNumber(String idNumber) {
        IDDecodeResult result = new IDDecodeResult();

        // ── Step 1: Format validation ──────────────────────────────────────
        if (String.isBlank(idNumber) || idNumber.length() != 13 || !idNumber.isNumeric()) {
            return buildError('ID Number must be exactly 13 numeric digits.');
        }

        // ── Step 2: Luhn checksum validation ──────────────────────────────
        if (!isValidLuhn(idNumber)) {
            return buildError('Invalid ID Number — checksum verification failed.');
        }

        // ── Step 3: Decode ID segments ────────────────────────────────────
        String  yy           = idNumber.substring(0, 2);
        String  mm           = idNumber.substring(2, 4);
        String  dd           = idNumber.substring(4, 6);
        Integer genderSeq    = Integer.valueOf(idNumber.substring(6, 10));
        String  citizenDigit = idNumber.substring(10, 11);

        Integer currentYY = Integer.valueOf(String.valueOf(System.today().year()).substring(2));
        Integer yyyy      = (Integer.valueOf(yy) <= currentYY)
                                ? 2000 + Integer.valueOf(yy)
                                : 1900 + Integer.valueOf(yy);

        Integer monthInt = Integer.valueOf(mm);
        Integer dayInt   = Integer.valueOf(dd);

        if (monthInt < 1 || monthInt > 12 || dayInt < 1 || dayInt > 31) {
            return buildError('ID Number contains an invalid date of birth.');
        }

        Date dob;
        try {
            dob = Date.newInstance(yyyy, monthInt, dayInt);
        } catch (Exception ex) {
            return buildError('ID Number contains an invalid date of birth.');
        }

        String  gender    = (genderSeq >= 5000) ? 'Male' : 'Female';
        Boolean isCitizen = (citizenDigit == '0');

        // ── Step 4: HTTP Callout FIRST (must precede all DML) ─────────────
        List<HolidayWrapper> holidays = fetchHolidays(yyyy);

        // ── Step 5: Persist record (DML after callout) ────────────────────
        SA_ID_Record__c rec = saveIDRecord(idNumber, dob, gender, isCitizen, yyyy);

        // ── Step 6: Build success result ───────────────────────────────────
        result.isValid     = true;
        result.idNumber    = idNumber;
        result.dateOfBirth = String.valueOf(dob);
        result.gender      = gender;
        result.isSACitizen = isCitizen;
        result.birthYear   = yyyy;
        result.searchCount = (Integer) rec.Search_Count__c;
        result.holidays    = holidays;

        return result;
    }

    // =========================================================================
    // Private Helper Methods
    // =========================================================================

    /**
     * @description Builds a failed IDDecodeResult with an error message.
     * @param  message  User-facing error message
     * @return          IDDecodeResult with isValid = false
     */
    private static IDDecodeResult buildError(String message) {
        IDDecodeResult r = new IDDecodeResult();
        r.isValid        = false;
        r.errorMessage   = message;
        return r;
    }

    /**
     * @description Validates the 13-digit ID using the Luhn algorithm.
     *              Reference: https://www.westerncape.gov.za/general-publication/
     *                         decoding-your-south-african-id-number-0
     * @param  idNum  13-digit numeric string
     * @return        true if checksum passes
     */
    private static Boolean isValidLuhn(String idNum) {
        Integer total     = 0;
        Boolean alternate = false;
        for (Integer i = idNum.length() - 1; i >= 0; i--) {
            Integer digit = Integer.valueOf(idNum.substring(i, i + 1));
            if (alternate) {
                digit *= 2;
                if (digit > 9) digit -= 9;
            }
            total    += digit;
            alternate = !alternate;
        }
        return Math.mod(total, 10) == 0;
    }

    /**
     * @description Inserts or updates SA_ID_Record__c using explicit DML.
     *              Avoids upsert-by-external-ID to prevent MISSING_ARGUMENT
     *              errors when the sObject already carries a Salesforce Id.
     *              Re-queries after DML to return guaranteed fresh values.
     * @param  idNumber   SA ID Number string
     * @param  dob        Decoded date of birth
     * @param  gender     'Male' or 'Female'
     * @param  isCitizen  true = SA citizen, false = permanent resident
     * @param  birthYear  4-digit birth year
     * @return            Updated SA_ID_Record__c with fresh field values
     */
    private static SA_ID_Record__c saveIDRecord(
            String  idNumber,
            Date    dob,
            String  gender,
            Boolean isCitizen,
            Integer birthYear) {

        List<SA_ID_Record__c> existing = [
            SELECT Id, Search_Count__c
            FROM   SA_ID_Record__c
            WHERE  ID_Number__c = :idNumber
            WITH   SECURITY_ENFORCED
            LIMIT  1
        ];

        SA_ID_Record__c rec;

        if (!existing.isEmpty()) {
            rec                  = existing[0];
            rec.Search_Count__c  = (rec.Search_Count__c == null ? 0 : rec.Search_Count__c) + 1;
            rec.Date_of_Birth__c = dob;
            rec.Gender__c        = gender;
            rec.SA_Citizen__c    = isCitizen;
            rec.Birth_Year__c    = birthYear;
            update rec;
        } else {
            rec = new SA_ID_Record__c(
                ID_Number__c     = idNumber,
                Search_Count__c  = 1,
                Date_of_Birth__c = dob,
                Gender__c        = gender,
                SA_Citizen__c    = isCitizen,
                Birth_Year__c    = birthYear
            );
            insert rec;
        }

        return [
            SELECT Id, ID_Number__c, Search_Count__c,
                   Date_of_Birth__c, Gender__c, SA_Citizen__c, Birth_Year__c
            FROM   SA_ID_Record__c
            WHERE  Id = :rec.Id
            WITH   SECURITY_ENFORCED
            LIMIT  1
        ];
    }

    /**
     * @description Fetches SA public holidays from Calendarific API.
     *              Uses Named Credential for the base URL and
     *              Custom Metadata for the API key and parameters.
     *              Returns empty list gracefully on any failure.
     * @param  year  4-digit birth year
     * @return       List of HolidayWrapper records
     */
    private static List<HolidayWrapper> fetchHolidays(Integer year) {
        List<HolidayWrapper> holidays = new List<HolidayWrapper>();

        // Load config from Custom Metadata — no hardcoded keys
        List<Calendarific_Setting__mdt> configs = [
            SELECT API_Key__c, Country_Code__c, Holiday_Type__c
            FROM   Calendarific_Setting__mdt
            WHERE  DeveloperName = :METADATA_DEV_NAME
            LIMIT  1
        ];

        if (configs.isEmpty()) {
            System.debug(LoggingLevel.ERROR,
                'SAIDHolidayController: No Calendarific_Setting__mdt record found with DeveloperName = ' + METADATA_DEV_NAME);
            return holidays;
        }

        Calendarific_Setting__mdt config = configs[0];

        // Named Credential prefix ensures base URL is managed in Setup,
        // never hardcoded in source code
        String endpoint = NAMED_CREDENTIAL + HOLIDAYS_PATH
            + '?api_key=' + EncodingUtil.urlEncode(config.API_Key__c,     'UTF-8')
            + '&country=' + EncodingUtil.urlEncode(config.Country_Code__c, 'UTF-8')
            + '&year='    + String.valueOf(year)
            + '&type='    + EncodingUtil.urlEncode(config.Holiday_Type__c, 'UTF-8');

        HttpRequest req = new HttpRequest();
        req.setEndpoint(endpoint);
        req.setMethod('GET');
        req.setTimeout(20000);
        req.setHeader('Accept', 'application/json');

        Http         http = new Http();
        HttpResponse res;

        try {
            res = http.send(req);
        } catch (Exception ex) {
            System.debug(LoggingLevel.ERROR,
                'SAIDHolidayController.fetchHolidays callout failed: ' + ex.getMessage());
            return holidays;
        }

        if (res.getStatusCode() != 200) {
            System.debug(LoggingLevel.WARN,
                'SAIDHolidayController.fetchHolidays HTTP ' + res.getStatusCode()
                + ' — body: ' + res.getBody());
            return holidays;
        }

        return parseHolidays(res.getBody());
    }

    /**
     * @description Parses raw Calendarific JSON into HolidayWrapper list.
     *              Extracted into its own method and marked @TestVisible
     *              so unit tests can validate parsing logic without an HTTP callout.
     * @param  jsonBody  Raw JSON string from Calendarific API
     * @return           Parsed list of HolidayWrapper
     */
    @TestVisible
    private static List<HolidayWrapper> parseHolidays(String jsonBody) {
        List<HolidayWrapper> holidays = new List<HolidayWrapper>();
        try {
            Map<String, Object> root        = (Map<String, Object>) JSON.deserializeUntyped(jsonBody);
            Map<String, Object> responseMap = (Map<String, Object>) root.get('response');
            List<Object>        rawList     = (List<Object>) responseMap.get('holidays');

            if (rawList == null) return holidays;

            for (Object obj : rawList) {
                Map<String, Object> h       = (Map<String, Object>) obj;
                Map<String, Object> dateMap = (Map<String, Object>) h.get('date');
                Map<String, Object> isoMap  = (Map<String, Object>) dateMap.get('datetime');

                // Iterate type list manually — direct cast List<Object>→List<String> throws at runtime
                List<Object> typeList = (List<Object>) h.get('type');
                List<String> typeStrs = new List<String>();
                if (typeList != null) {
                    for (Object t : typeList) {
                        typeStrs.add(String.valueOf(t));
                    }
                }

                HolidayWrapper hw = new HolidayWrapper();
                hw.name           = (String) h.get('name');
                hw.description    = (String) h.get('description');
                hw.holidayType    = String.join(typeStrs, ', ');

                Integer hYear  = (Integer) isoMap.get('year');
                Integer hMonth = (Integer) isoMap.get('month');
                Integer hDay   = (Integer) isoMap.get('day');
                hw.holidayDate = hYear + '-'
                    + String.valueOf(hMonth).leftPad(2, '0') + '-'
                    + String.valueOf(hDay).leftPad(2, '0');

                holidays.add(hw);
            }
        } catch (Exception ex) {
            System.debug(LoggingLevel.ERROR,
                'SAIDHolidayController.parseHolidays failed: ' + ex.getMessage());
        }
        return holidays;
    }
}
