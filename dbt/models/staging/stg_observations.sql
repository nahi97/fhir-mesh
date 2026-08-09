-- Panel/component observations (e.g. the blood-pressure panel, which reports
-- systolic/diastolic as child `component` entries rather than a top-level
-- value) are intentionally left with a null value here -- this project only
-- trends single-value vitals/labs (BMI, glucose, HbA1c, weight, heart rate).

{% if target.type == 'bigquery' %}

select
    json_value(payload, '$.id')                                          as observation_id,
    replace(json_value(payload, '$.subject.reference'), 'Patient/', '')  as patient_id,
    replace(json_value(payload, '$.encounter.reference'), 'Encounter/', '') as encounter_id,
    json_value(payload, '$.code.coding[0].system')                       as code_system,
    json_value(payload, '$.code.coding[0].code')                         as loinc_code,
    json_value(payload, '$.code.coding[0].display')                      as observation_display,
    safe_cast(json_value(payload, '$.effectiveDateTime') as timestamp)   as effective_at,
    safe_cast(json_value(payload, '$.valueQuantity.value') as float64)   as value_numeric,
    json_value(payload, '$.valueQuantity.unit')                          as value_unit,
    json_value(payload, '$.valueString')                                 as value_text
from {{ source('fhir_mesh_raw', 'synthea_raw') }}
where feed = 'Observation'

{% else %}

select
    json ->> '$.id'                                           as observation_id,
    replace(json ->> '$.subject.reference', 'Patient/', '')     as patient_id,
    replace(json ->> '$.encounter.reference', 'Encounter/', '') as encounter_id,
    json ->> '$.code.coding[0].system'                        as code_system,
    json ->> '$.code.coding[0].code'                          as loinc_code,
    json ->> '$.code.coding[0].display'                       as observation_display,
    try_cast(json ->> '$.effectiveDateTime' as timestamp)     as effective_at,
    try_cast(json ->> '$.valueQuantity.value' as double)      as value_numeric,
    json ->> '$.valueQuantity.unit'                           as value_unit,
    json ->> '$.valueString'                                  as value_text
from {{ source('raw', 'observation') }}

{% endif %}
