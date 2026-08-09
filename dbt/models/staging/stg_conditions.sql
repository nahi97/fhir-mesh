{% if target.type == 'bigquery' %}

select
    json_value(payload, '$.id')                                              as condition_id,
    replace(json_value(payload, '$.subject.reference'), 'Patient/', '')      as patient_id,
    replace(json_value(payload, '$.encounter.reference'), 'Encounter/', '')  as encounter_id,
    json_value(payload, '$.clinicalStatus.coding[0].code')                   as clinical_status,
    json_value(payload, '$.code.coding[0].system')                           as code_system,
    json_value(payload, '$.code.coding[0].code')                             as snomed_code,
    json_value(payload, '$.code.coding[0].display')                          as condition_display,
    safe_cast(json_value(payload, '$.onsetDateTime') as timestamp)           as onset_at,
    safe_cast(json_value(payload, '$.abatementDateTime') as timestamp)       as abatement_at,
    safe_cast(json_value(payload, '$.recordedDate') as timestamp)            as recorded_at
from {{ source('fhir_mesh_raw', 'synthea_raw') }}
where feed = 'Condition'

{% else %}

select
    json ->> '$.id'                                          as condition_id,
    replace(json ->> '$.subject.reference', 'Patient/', '')    as patient_id,
    replace(json ->> '$.encounter.reference', 'Encounter/', '') as encounter_id,
    json ->> '$.clinicalStatus.coding[0].code'               as clinical_status,
    json ->> '$.code.coding[0].system'                       as code_system,
    json ->> '$.code.coding[0].code'                         as snomed_code,
    json ->> '$.code.coding[0].display'                      as condition_display,
    try_cast(json ->> '$.onsetDateTime' as timestamp)        as onset_at,
    try_cast(json ->> '$.abatementDateTime' as timestamp)    as abatement_at,
    try_cast(json ->> '$.recordedDate' as timestamp)         as recorded_at
from {{ source('raw', 'condition') }}

{% endif %}
