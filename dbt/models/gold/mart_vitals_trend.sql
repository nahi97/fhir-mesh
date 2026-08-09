-- Longitudinal vitals/labs for the cardiometabolic cohort: BMI, glucose,
-- HbA1c, body weight, heart rate. `effective_at_shifted` preserves each
-- patient's real time ordering and spacing (see deidentify.sql's
-- shift_date) so trend shape is meaningful even though the calendar dates
-- are not real.

select
    o.patient_key,
    o.loinc_code,
    o.observation_display,
    o.effective_at_shifted,
    o.value_numeric,
    o.value_unit
from {{ ref('deid_observations') }} o
where o.loinc_code in (
    '39156-5',  -- Body mass index (BMI)
    '2339-0',   -- Glucose [Mass/volume] in Blood
    '4548-4',   -- Hemoglobin A1c
    '29463-7',  -- Body Weight
    '8867-4'    -- Heart rate
)
and o.value_numeric is not null
order by o.patient_key, o.effective_at_shifted
