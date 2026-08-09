{% if target.type == 'bigquery' %}

select
    json_value(payload, '$.id')                                              as encounter_id,
    replace(json_value(payload, '$.subject.reference'), 'Patient/', '')      as patient_id,
    json_value(payload, '$.status')                                          as status,
    json_value(payload, '$.class.code')                                      as class_code,
    json_value(payload, '$.type[0].text')                                    as encounter_type,
    safe_cast(json_value(payload, '$.period.start') as timestamp)            as start_at,
    safe_cast(json_value(payload, '$.period.end') as timestamp)              as end_at
from {{ source('fhir_mesh_raw', 'synthea_raw') }}
where feed = 'Encounter'

{% else %}

select
    json ->> '$.id'                                        as encounter_id,
    replace(json ->> '$.subject.reference', 'Patient/', '')  as patient_id,
    json ->> '$.status'                                    as status,
    json ->> '$.class.code'                                as class_code,
    json ->> '$.type[0].text'                              as encounter_type,
    try_cast(json ->> '$.period.start' as timestamp)       as start_at,
    try_cast(json ->> '$.period.end' as timestamp)         as end_at
from {{ source('raw', 'encounter') }}

{% endif %}
