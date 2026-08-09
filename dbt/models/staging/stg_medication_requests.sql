{% if target.type == 'bigquery' %}

select
    json_value(payload, '$.id')                                              as medication_request_id,
    replace(json_value(payload, '$.subject.reference'), 'Patient/', '')      as patient_id,
    replace(json_value(payload, '$.encounter.reference'), 'Encounter/', '')  as encounter_id,
    json_value(payload, '$.status')                                          as status,
    json_value(payload, '$.intent')                                          as intent,
    json_value(payload, '$.medicationCodeableConcept.coding[0].system')      as code_system,
    json_value(payload, '$.medicationCodeableConcept.coding[0].code')        as rxnorm_code,
    json_value(payload, '$.medicationCodeableConcept.coding[0].display')     as medication_display,
    safe_cast(json_value(payload, '$.authoredOn') as timestamp)              as authored_at
from {{ source('fhir_mesh_raw', 'synthea_raw') }}
where feed = 'MedicationRequest'

{% else %}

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

{% endif %}
