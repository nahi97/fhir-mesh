-- Flattens raw.patient (one JSON FHIR Patient resource per row) into typed
-- columns. This is the ONLY layer allowed to touch direct identifiers --
-- everything downstream either goes through deid/ or must justify why not.
--
-- Note: Synthea generates the `identifier` array in a fixed order (Synthea
-- system id, Medical Record Number, SSN, Driver's License, Passport), so we
-- index it positionally rather than pattern-matching on identifier.type --
-- DuckDB's JSONPath doesn't do predicate filtering inside `->>`. A loader
-- built for arbitrary (non-Synthea) FHIR sources would need to search by
-- `identifier[*].type.coding[*].code` instead.

select
    json ->> '$.id'                        as patient_id,
    json ->> '$.gender'                    as gender,
    try_cast(json ->> '$.birthDate' as date)   as birth_date,
    try_cast(json ->> '$.deceasedDateTime' as timestamp) as deceased_at,
    json ->> '$.name[0].family'            as family_name,
    json ->> '$.name[0].given[0]'          as given_name,
    json ->> '$.identifier[2].value'       as ssn,
    json ->> '$.telecom[0].value'          as phone,
    json ->> '$.address[0].city'           as city,
    json ->> '$.address[0].state'          as state,
    json ->> '$.address[0].postalCode'     as postal_code,
    json ->> '$.address[0].country'        as country
from {{ source('raw', 'patient') }}
