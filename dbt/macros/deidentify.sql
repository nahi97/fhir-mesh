{#
    Two building blocks for the de-identification gate (dbt/models/deid/),
    modeled on HIPAA Safe Harbor + DSGVO-style pseudonymization:

    - pseudonymize_id: replaces a record identifier with a salted,
      irreversible-without-the-salt token. The salt lives in `deid_salt`
      (dbt/dbt_project.yml `vars`, overridable via --vars or env_var()) --
      never commit a real salt to source control.

    - shift_date: shifts every date for a given patient by the SAME
      pseudo-random offset (deterministic from hash(patient_id), so it's
      stable across runs), derived from --730..+730 days. This preserves
      clinically meaningful intervals (time between two visits for the same
      patient is unchanged) while breaking the link to real calendar dates,
      which is what actually matters for cohort/trend analysis downstream.
#}

{% macro pseudonymize_id(column) %}
    ('p_' || substr(md5({{ column }} || '{{ var("deid_salt") }}'), 1, 16))
{% endmacro %}

{% macro shift_date(date_column, patient_id_column) %}
    (case
        when {{ date_column }} is null then null
        else {{ date_column }} + ((((hash({{ patient_id_column }}) % 731)::bigint) - 365) || ' days')::interval
    end)
{% endmacro %}
