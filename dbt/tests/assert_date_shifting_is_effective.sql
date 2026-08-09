-- Regression guard for the shift_date macro: fails only if EVERY shiftable
-- date in the encounter table comes back unchanged, which would mean the
-- macro silently became a no-op. (Per-row equality isn't tested -- a given
-- patient has roughly a 1/731 chance of a genuine zero-day offset, which is
-- correct behavior, not a bug.)

with shifted as (
    select
        start_at,
        {{ shift_date('start_at', 'patient_id') }} as start_at_shifted
    from {{ ref('silver_encounters') }}
    where start_at is not null
)
select count(*) as unshifted_rows
from shifted
having sum(case when start_at_shifted != start_at then 1 else 0 end) = 0
