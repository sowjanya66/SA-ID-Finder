/**
 * @description       Test class for SAIDHolidayController.
 * @author            CloudSmiths Assessment
 * @group             SA ID Holiday Finder
 *
 * Best Practices Applied:
 *  ✅ @TestSetup      — shared data created once, reused across all methods
 *  ✅ HttpCalloutMock — no live API calls; verifies Named Credential usage
 *  ✅ Configurable mock  — accepts status code + body for positive/negative tests
 *  ✅ parseHolidays via @TestVisible  — tests JSON parsing without HTTP
 *  ✅ Constants for test IDs  — no magic strings scattered in tests
 *  ✅ Negative test for every validation branch
 *  ✅ DB assertions alongside result assertions
 *  ✅ Descriptive failure messages on every System.assertEquals
 *  ✅ Test.startTest/stopTest wraps callout + DML
 *
 * Valid test IDs (Luhn-verified):
 *   9001015000002 → 1990-01-01, Male,   SA Citizen
 *   0106150000102 → 2001-06-15, Female, Permanent Resident
 *   9001015000009 → Bad Luhn checksum (invalid)
 */
@IsTest
private class SAIDHolidayControllerTest {

    // =========================================================================
    // Constants
    // =========================================================================

    private static final String MALE_CITIZEN_ID    = '9001015000002';
    private static final String FEMALE_RESIDENT_ID = '0106150000102';
    private static final String BAD_LUHN_ID        = '9001015000009';
    private static final String SHORT_ID           = '12345';
    private static final String NON_NUMERIC_ID     = 'ABCDEFGHIJKLM';

    private static final String MOCK_JSON =
        '{"meta":{"code":200},"response":{"holidays":['
        + '{"name":"New Year\'s Day","description":"First day of the year",'
        +  '"date":{"iso":"1990-01-01","datetime":{"year":1990,"month":1,"day":1}},'
        +  '"type":["National holiday"]},'
        + '{"name":"Human Rights Day","description":"Human Rights Day",'
        +  '"date":{"iso":"1990-03-21","datetime":{"year":1990,"month":3,"day":21}},'
        +  '"type":["National holiday"]}'
        + ']}}';

    // =========================================================================
    // HTTP Mock — configurable status code and body
    // =========================================================================

    private class CalendarificMock implements HttpCalloutMock {
        private final Integer statusCode;
        private final String  body;

        CalendarificMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body       = body;
        }

        public HttpResponse respond(HttpRequest req) {
            System.assert(
                req.getEndpoint().startsWith('callout:Calendarific_API'),
                'Endpoint must use Named Credential, got: ' + req.getEndpoint()
            );
            System.assertEquals('GET',              req.getMethod(),         'HTTP method must be GET');
            System.assertEquals('application/json', req.getHeader('Accept'), 'Accept header must be set');

            HttpResponse res = new HttpResponse();
            res.setStatusCode(statusCode);
            res.setHeader('Content-Type', 'application/json');
            res.setBody(body);
            return res;
        }
    }

    // =========================================================================
    // @TestSetup — runs once; data shared across all test methods
    // =========================================================================

    @TestSetup
    static void setupTestData() {
        // Pre-existing record with count 3 — used by increment test
        insert new SA_ID_Record__c(
            ID_Number__c     = MALE_CITIZEN_ID,
            Search_Count__c  = 3,
            Gender__c        = 'Male',
            SA_Citizen__c    = true,
            Birth_Year__c    = 1990,
            Date_of_Birth__c = Date.newInstance(1990, 1, 1)
        );
    }

    // =========================================================================
    // Test Methods
    // =========================================================================

    /**
     * @description Existing record — search count increments from 3 to 4.
     */
    @IsTest
    static void testSearchCountIncrements() {
        Test.setMock(HttpCalloutMock.class, new CalendarificMock(200, MOCK_JSON));

        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(MALE_CITIZEN_ID);
        Test.stopTest();

        System.assertEquals(true,   r.isValid,     'Result should be valid');
        System.assertEquals('Male', r.gender,      'Gender should be Male');
        System.assertEquals(true,   r.isSACitizen, 'Should be SA Citizen');
        System.assertEquals(1990,   r.birthYear,   'Birth year should be 1990');
        System.assertEquals(4,      r.searchCount, 'Count should increment from 3 → 4');

        SA_ID_Record__c db = [
            SELECT Search_Count__c, Gender__c, SA_Citizen__c, Birth_Year__c
            FROM   SA_ID_Record__c WHERE ID_Number__c = :MALE_CITIZEN_ID
        ];
        System.assertEquals(4,      (Integer) db.Search_Count__c, 'DB count should be 4');
        System.assertEquals('Male', db.Gender__c,                  'DB gender should be Male');
        System.assertEquals(true,   db.SA_Citizen__c,              'DB citizen flag should be true');
        System.assertEquals(1990,   (Integer) db.Birth_Year__c,    'DB birth year should be 1990');
    }

    /**
     * @description New record — female permanent resident inserted with count 1.
     */
    @IsTest
    static void testNewRecordFemaleResident() {
        Test.setMock(HttpCalloutMock.class, new CalendarificMock(200, MOCK_JSON));

        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(FEMALE_RESIDENT_ID);
        Test.stopTest();

        System.assertEquals(true,     r.isValid,     'Result should be valid');
        System.assertEquals('Female', r.gender,      'Gender should be Female');
        System.assertEquals(false,    r.isSACitizen, 'Should be Permanent Resident');
        System.assertEquals(2001,     r.birthYear,   'Birth year should be 2001');
        System.assertEquals(1,        r.searchCount, 'New record count should be 1');

        List<SA_ID_Record__c> recs = [
            SELECT Gender__c, SA_Citizen__c, Search_Count__c
            FROM   SA_ID_Record__c WHERE ID_Number__c = :FEMALE_RESIDENT_ID
        ];
        System.assertEquals(1,        recs.size(),                       'Exactly one record should exist');
        System.assertEquals('Female', recs[0].Gender__c,                 'DB gender should be Female');
        System.assertEquals(false,    recs[0].SA_Citizen__c,             'DB citizen flag should be false');
        System.assertEquals(1, (Integer) recs[0].Search_Count__c,        'DB count should be 1');
    }

    /**
     * @description Verifies 2 holidays returned and fields mapped correctly.
     */
    @IsTest
    static void testHolidaysReturnedAndMapped() {
        Test.setMock(HttpCalloutMock.class, new CalendarificMock(200, MOCK_JSON));

        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(MALE_CITIZEN_ID);
        Test.stopTest();

        System.assertNotEquals(null, r.holidays,        'Holidays list must not be null');
        System.assertEquals(2,       r.holidays.size(), 'Should return 2 mock holidays');

        SAIDHolidayController.HolidayWrapper h1 = r.holidays[0];
        System.assertEquals('New Year\'s Day',  h1.name,        'First holiday name should match');
        System.assertEquals('1990-01-01',        h1.holidayDate, 'First holiday date should match');
        System.assertEquals('National holiday',  h1.holidayType, 'First holiday type should match');

        SAIDHolidayController.HolidayWrapper h2 = r.holidays[1];
        System.assertEquals('Human Rights Day', h2.name,        'Second holiday name should match');
        System.assertEquals('1990-03-21',        h2.holidayDate, 'Second holiday date should match');
    }

    /**
     * @description API returns 500 — holidays list empty, decode still succeeds.
     */
    @IsTest
    static void testHolidaysEmptyOnApiError() {
        Test.setMock(HttpCalloutMock.class,
            new CalendarificMock(500, '{"error":"internal server error"}'));

        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(MALE_CITIZEN_ID);
        Test.stopTest();

        System.assertEquals(true, r.isValid,          'ID decode should still succeed on API error');
        System.assertNotEquals(null, r.holidays,       'Holidays list should not be null');
        System.assertEquals(0,    r.holidays.size(),   'Holidays should be empty when API returns 500');
    }

    /**
     * @description Tests parseHolidays() directly via @TestVisible — no HTTP needed.
     */
    @IsTest
    static void testParseHolidaysDirectly() {
        Test.startTest();
            List<SAIDHolidayController.HolidayWrapper> holidays =
                SAIDHolidayController.parseHolidays(MOCK_JSON);
        Test.stopTest();

        System.assertEquals(2,               holidays.size(),            '2 holidays should be parsed');
        System.assertEquals('New Year\'s Day', holidays[0].name,         'Name should match');
        System.assertEquals('1990-01-01',      holidays[0].holidayDate,   'Date should be ISO formatted');
        System.assertEquals('National holiday',holidays[0].holidayType,   'Type should be joined string');
        System.assertEquals('Human Rights Day',holidays[1].name,          'Second name should match');
        System.assertEquals('1990-03-21',      holidays[1].holidayDate,   'Second date should match');
    }

    /**
     * @description ID shorter than 13 digits — rejected before DB or callout.
     */
    @IsTest
    static void testInvalidIDTooShort() {
        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(SHORT_ID);
        Test.stopTest();

        System.assertEquals(false, r.isValid,        'Short ID should be invalid');
        System.assertNotEquals(null, r.errorMessage, 'Error message should be set');
        assertNoRecord(SHORT_ID);
    }

    /**
     * @description 13 digits but Luhn checksum fails.
     */
    @IsTest
    static void testInvalidIDLuhnFail() {
        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(BAD_LUHN_ID);
        Test.stopTest();

        System.assertEquals(false, r.isValid,        'Bad Luhn should be invalid');
        System.assertNotEquals(null, r.errorMessage, 'Error message should be set');
        assertNoRecord(BAD_LUHN_ID);
    }

    /**
     * @description Null input — handled gracefully.
     */
    @IsTest
    static void testNullInput() {
        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(null);
        Test.stopTest();

        System.assertEquals(false, r.isValid,        'Null should be invalid');
        System.assertNotEquals(null, r.errorMessage, 'Error message should be set');
    }

    /**
     * @description Blank/whitespace input — handled gracefully.
     */
    @IsTest
    static void testBlankInput() {
        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber('   ');
        Test.stopTest();

        System.assertEquals(false, r.isValid,        'Blank input should be invalid');
        System.assertNotEquals(null, r.errorMessage, 'Error message should be set');
    }

    /**
     * @description Non-numeric 13-character string — rejected at format check.
     */
    @IsTest
    static void testNonNumericInput() {
        Test.startTest();
            SAIDHolidayController.IDDecodeResult r =
                SAIDHolidayController.processIDNumber(NON_NUMERIC_ID);
        Test.stopTest();

        System.assertEquals(false, r.isValid,        'Non-numeric should be invalid');
        System.assertNotEquals(null, r.errorMessage, 'Error message should be set');
        assertNoRecord(NON_NUMERIC_ID);
    }

    // =========================================================================
    // Private Assertion Helper
    // =========================================================================

    private static void assertNoRecord(String idNumber) {
        List<SA_ID_Record__c> recs = [
            SELECT Id FROM SA_ID_Record__c WHERE ID_Number__c = :idNumber
        ];
        System.assertEquals(0, recs.size(),
            'No SA_ID_Record__c should exist for invalid ID: ' + idNumber);
    }
}
