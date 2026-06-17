# 🇿🇦 SA ID Holiday Finder — Salesforce LWC Project

A full-stack Salesforce solution that validates and decodes South African ID Numbers,
persists search data, and displays public holidays via the Calendarific API.

---

## 📁 Project Structure

```
sa-id-holiday-finder/
├── manifest/
│   └── package.xml                              ← Deployment manifest
├── sfdx-project.json
└── force-app/main/default/
    ├── classes/
    │   ├── SAIDHolidayController.cls            ← Apex controller
    │   └── SAIDHolidayControllerTest.cls        ← Test class (10 tests)
    ├── objects/
    │   ├── SA_ID_Record__c/                     ← Custom object + fields
    │   └── Calendarific_Setting__mdt/           ← Custom Metadata Type + fields
    ├── customMetadata/
    │   └── Calendarific_Setting.Default.md-meta.xml  ← API config record
    ├── lwc/
    │   └── saIdHolidayFinder/                   ← LWC component
    ├── namedCredentials/
    │   └── Calendarific_API.namedCredential-meta.xml
    ├── remoteSiteSettings/
    │   └── Calendarific_API.remoteSite-meta.xml
    ├── permissionsets/
    │   └── SA_ID_Holiday_Finder_Access.permissionset-meta.xml
    ├── tabs/
    │   └── saIdHolidayFinder.tab-meta.xml
    └── layouts/
        └── SA_ID_Record__c-SA ID Record Layout.layout-meta.xml
```

---

## ✅ Best Practices Implemented

| Area | Practice |
|---|---|
| **Apex** | `with sharing` enforces org sharing rules |
| **Apex** | `@AuraEnabled(cacheable=false)` — DML method never cached |
| **Apex** | Callout before DML — prevents uncommitted work error |
| **Apex** | `WITH SECURITY_ENFORCED` on all SOQL — FLS enforced |
| **Apex** | Explicit `insert`/`update` instead of `upsert` by external ID |
| **Apex** | Re-query after DML — guaranteed fresh field values |
| **Apex** | `@TestVisible` on `parseHolidays()` — testable without HTTP |
| **Apex** | `System.debug` with `LoggingLevel` — structured logging |
| **Apex** | `EncodingUtil.urlEncode` — safe query param encoding |
| **Apex** | `buildError()` helper — DRY error result construction |
| **Integration** | Named Credential — base URL never hardcoded in code |
| **Integration** | Custom Metadata Type — API key & config changeable without deployment |
| **Testing** | `@TestSetup` — shared data created once, reused across tests |
| **Testing** | Configurable `HttpCalloutMock` — tests both 200 and 500 responses |
| **Testing** | Named Credential verified in mock via `req.getEndpoint()` |
| **Testing** | DB assertions alongside result assertions |
| **Testing** | Negative test for every validation branch |
| **Testing** | `assertNoRecord()` helper — DRY DB negative assertions |
| **Security** | `ID_Number__c` excluded from permission set (required field rule) |
| **Security** | Delete permission disabled on object — preserves audit trail |
| **Metadata** | `package.xml` includes every deployed component |

---

## 🚀 Deployment

### Prerequisites
- Salesforce CLI installed (`sf` command)
- VS Code + Salesforce Extension Pack
- Developer or Sandbox org authorised as `Agent2`

### Step 1 — Authorise org
```bash
sf org login web --alias Agent2 --instance-url https://login.salesforce.com
```

### Step 2 — Deploy all metadata
```bash
sf project deploy start \
  --manifest manifest/package.xml \
  --target-org Agent2 \
  --wait 15
```

### Step 3 — Assign permission set
```bash
sf org assign permset \
  --name SA_ID_Holiday_Finder_Access \
  --target-org Agent2
```

### Step 4 — Run all tests
```bash
sf apex run test \
  --class-names SAIDHolidayControllerTest \
  --target-org Agent2 \
  --result-format human \
  --wait 10
```

### Step 5 — Open org
```bash
sf org open --target-org Agent2
```
Navigate to **App Launcher → SA ID Holiday Finder** tab.

---

## 🗃️ Custom Object — SA_ID_Record__c

| Field | API Name | Type | Notes |
|---|---|---|---|
| Record Name | `Name` | Auto Number | SAID-{00000} |
| ID Number | `ID_Number__c` | Text(13) | Unique External ID |
| Date of Birth | `Date_of_Birth__c` | Date | Decoded |
| Gender | `Gender__c` | Picklist | Male / Female |
| SA Citizen | `SA_Citizen__c` | Checkbox | true = citizen |
| Birth Year | `Birth_Year__c` | Number | Used for API call |
| Search Count | `Search_Count__c` | Number | Auto-incremented |

---

## ⚙️ Custom Metadata — Calendarific_Setting__mdt

| Field | Value |
|---|---|
| `API_Key__c` | `24c5e86734eb44dc4a962826324a5546e74dc42f` |
| `Country_Code__c` | `ZA` |
| `Holiday_Type__c` | `national` |

To change the API key or country, update the **Default** record in:
**Setup → Custom Metadata Types → Calendarific Setting → Manage Records**
No code deployment needed.

---

## 🔑 Valid Test IDs

| ID Number | DOB | Gender | Citizen |
|---|---|---|---|
| `9001015000002` | 1990-01-01 | Male | ✅ SA Citizen |
| `0106150000102` | 2001-06-15 | Female | ❌ Permanent Resident |
| `8503125000005` | 1985-03-12 | Male | ✅ SA Citizen |

---

## 🧪 Test Coverage — 10 Tests

| Test | What it verifies |
|---|---|
| `testSearchCountIncrements` | Existing record: count 3 → 4, DB asserted |
| `testNewRecordFemaleResident` | New record: Female, Permanent Resident, count = 1 |
| `testHolidaysReturnedAndMapped` | 2 holidays, all fields mapped correctly |
| `testHolidaysEmptyOnApiError` | API 500 → empty list, decode still succeeds |
| `testParseHolidaysDirectly` | `@TestVisible` parse test, no HTTP needed |
| `testInvalidIDTooShort` | < 13 digits → invalid, no record created |
| `testInvalidIDLuhnFail` | Bad checksum → invalid, no record created |
| `testNullInput` | null → invalid, graceful error message |
| `testBlankInput` | whitespace → invalid, graceful error message |
| `testNonNumericInput` | letters → invalid, no record created |
