select
    json ->> '$.id'                                        as encounter_id,
    replace(json ->> '$.subject.reference', 'Patient/', '')  as patient_id,
    json ->> '$.status'                                    as status,
    json ->> '$.class.code'                                as class_code,
    json ->> '$.type[0].text'                              as encounter_type,
    try_cast(json ->> '$.period.start' as timestamp)       as start_at,
    try_cast(json ->> '$.period.end' as timestamp)         as end_at
from {{ source('raw', 'encounter') }}
