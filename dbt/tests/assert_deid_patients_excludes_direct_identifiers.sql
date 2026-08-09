-- Privacy-gate regression guard: fails if a future edit reintroduces a
-- direct identifier column into deid_patients. Checked against the
-- warehouse's actual column catalog, not just by reading the model file --
-- this still catches it if someone `select *`s a wider upstream model in.

select column_name
from information_schema.columns
where table_schema = '{{ ref("deid_patients").schema }}'
  and table_name = 'deid_patients'
  and column_name in ('ssn', 'family_name', 'given_name', 'phone', 'city', 'birth_date', 'postal_code')
