select
    json ->> '$.id'                                           as medication_request_id,
    replace(json ->> '$.subject.reference', 'Patient/', '')     as patient_id,
    replace(json ->> '$.encounter.reference', 'Encounter/', '') as encounter_id,
    json ->> '$.status'                                       as status,
    json ->> '$.intent'                                       as intent,
    json ->> '$.medicationCodeableConcept.coding[0].system'   as code_system,
    json ->> '$.medicationCodeableConcept.coding[0].code'     as rxnorm_code,
    json ->> '$.medicationCodeableConcept.coding[0].display'  as medication_display,
    try_cast(json ->> '$.authoredOn' as timestamp)            as authored_at
from {{ source('raw', 'medicationrequest') }}
