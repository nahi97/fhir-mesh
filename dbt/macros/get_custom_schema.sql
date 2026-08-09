{#
    By default dbt prefixes custom schemas with the target schema (e.g.
    "main_staging"). This project's schema names (raw/staging/silver/deid/gold)
    are the whole point of the medallion layout, so use them verbatim.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
