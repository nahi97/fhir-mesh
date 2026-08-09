-- Flattens one JSON FHIR Patient resource per row into typed columns. This
-- is the ONLY layer allowed to touch direct identifiers -- everything
-- downstream either goes through deid/ or must justify why not.
--
-- Note: Synthea generates the `identifier` array in a fixed order (Synthea
-- system id, Medical Record Number, SSN, Driver's License, Passport), so we
-- index it positionally rather than pattern-matching on identifier.type --
-- neither DuckDB's `->>` nor BigQuery's json_value() do predicate filtering
-- inside a JSONPath. A loader built for arbitrary (non-Synthea) FHIR
-- sources would need to search by `identifier[*].type.coding[*].code`
-- instead.
--
-- Same branch-per-backend pattern as urban-mobility-lakehouse's staging
-- models: BigQuery reads the envelope-wrapped `payload` JSON column from
-- the external table (see infrastructure/main.tf); DuckDB reads the local
-- bundled sample untouched. Only the `--target gcp` branch is new here --
-- the local branch is byte-for-byte what was already tested.

{% if target.type == 'bigquery' %}

select
    json_value(payload, '$.id')                                    as patient_id,
    json_value(payload, '$.gender')                                as gender,
    safe_cast(json_value(payload, '$.birthDate') as date)          as birth_date,
    safe_cast(json_value(payload, '$.deceasedDateTime') as timestamp) as deceased_at,
    json_value(payload, '$.name[0].family')                        as family_name,
    json_value(payload, '$.name[0].given[0]')                      as given_name,
    json_value(payload, '$.identifier[2].value')                   as ssn,
    json_value(payload, '$.telecom[0].value')                      as phone,
    json_value(payload, '$.address[0].city')                       as city,
    json_value(payload, '$.address[0].state')                      as state,
    json_value(payload, '$.address[0].postalCode')                 as postal_code,
    json_value(payload, '$.address[0].country')                    as country
from {{ source('fhir_mesh_raw', 'synthea_raw') }}
where feed = 'Patient'

{% else %}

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

{% endif %}
