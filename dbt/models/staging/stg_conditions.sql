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
