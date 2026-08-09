{#
    Two building blocks for the de-identification gate (dbt/models/deid/),
    modeled on HIPAA Safe Harbor + DSGVO-style pseudonymization. Both branch
    on target.type -- DuckDB and BigQuery have no shared hashing/date-math
    functions here, unlike the staging layer where JSONPath strings were
    mostly reusable.

    - pseudonymize_id: replaces a record identifier with a salted,
      irreversible-without-the-salt token. The salt lives in `deid_salt`
      (dbt/dbt_project.yml `vars`, overridable via --vars or env_var()) --
      never commit a real salt to source control.

    - shift_date: shifts every date for a given patient by the SAME
      pseudo-random offset (deterministic from a hash of patient_id, so it's
      stable across runs), derived from --365..+365 days. This preserves
      clinically meaningful intervals (time between two visits for the same
      patient is unchanged) while breaking the link to real calendar dates,
      which is what actually matters for cohort/trend analysis downstream.
#}

{% macro pseudonymize_id(column) %}
{%- if target.type == 'bigquery' -%}
    ('p_' || substr(to_hex(md5({{ column }} || '{{ var("deid_salt") }}')), 1, 16))
{%- else -%}
    ('p_' || substr(md5({{ column }} || '{{ var("deid_salt") }}'), 1, 16))
{%- endif -%}
{% endmacro %}

{% macro shift_date(date_column, patient_id_column) %}
{%- if target.type == 'bigquery' -%}
    (case
        when {{ date_column }} is null then null
        else timestamp_add(
            {{ date_column }},
            interval cast(abs(mod(farm_fingerprint(cast({{ patient_id_column }} as string)), 731)) - 365 as int64) day
        )
    end)
{%- else -%}
    (case
        when {{ date_column }} is null then null
        else {{ date_column }} + ((((hash({{ patient_id_column }}) % 731)::bigint) - 365) || ' days')::interval
    end)
{%- endif -%}
{% endmacro %}
