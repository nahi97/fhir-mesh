-- Panel/component observations (e.g. the blood-pressure panel, which reports
-- systolic/diastolic as child `component` entries rather than a top-level
-- value) are intentionally left with a null value here -- this project only
-- trends single-value vitals/labs (BMI, glucose, HbA1c, weight, heart rate).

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
