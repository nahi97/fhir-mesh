"""Analysis of the BigQuery deid/gold snapshot exported to data/cloud_export/.

    python analysis/cloud_snapshot_analysis.py

Reads the Parquet export of the `deid` and `gold` BigQuery datasets (taken
2026-10-04, after the cloud deployment's last scheduled run) -- never silver
or raw, same boundary the gold marts follow.

Two parts:

1. Data-quality checks on the snapshot's gold marts -- definitions that bias
   any analysis built directly on them. These were fixed in the dbt models
   afterwards; the snapshot predates the fix, so it still shows them.
2. Question: among living adults, is an *unresolved* social risk associated
   with more acute care (emergency + inpatient encounters) in the last three
   years of the patient's record, once age and sex are accounted for?

Design notes for part 2:
- Lifetime encounter counts are confounded by record length (Synthea records
  span birth to death/simulation end, 9-61 years here), so utilization is
  measured over a fixed 3-year window ending at each patient's last
  encounter. Dates are per-patient shifted, so only within-patient intervals
  are meaningful -- which is all this window uses.
- Exposure is a social-need domain still active at end of record, using the
  same vocabulary seed as the dbt models (dbt/seeds/condition_category_map.csv),
  applied to the snapshot's codes. Counting every recorded finding (what the
  snapshot's mart_sdoh_risk did) scales with the number of screening visits,
  i.e. with utilization itself.
- Adjustment is Mantel-Haenszel rate ratios across age-group x sex strata,
  with a patient-level bootstrap for the 95% interval.

Every patient is Synthea-generated. These are associations in a simulator's
output -- they say how Synthea's modules interact, not anything clinical.
"""

from pathlib import Path

import duckdb
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
EXPORT = ROOT / "data" / "cloud_export"
VOCABULARY_SEED = ROOT / "dbt" / "seeds" / "condition_category_map.csv"
WINDOW_YEARS = 3
BOOTSTRAP_REPS = 1000


def connect() -> duckdb.DuckDBPyConnection:
    con = duckdb.connect()
    for path in sorted(EXPORT.glob("*/*")):
        con.sql(f"create view {path.name} as select * from read_parquet('{path.as_posix()}/*.parquet')")
    con.sql(f"create view vocab as select * from read_csv('{VOCABULARY_SEED.as_posix()}', all_varchar=true)")
    return con


def section(title: str) -> None:
    print(f"\n{'=' * 78}\n{title}\n{'=' * 78}")


def cohort_overview(con: duckdb.DuckDBPyConnection) -> None:
    section("Cohort overview")
    con.sql("""
        select count(*) as patients,
               count(*) filter (where is_deceased) as deceased,
               count(*) filter (where gender = 'female') as female,
               count(*) filter (where coalesce(try_cast(age_band as int), 90) >= 18) as adults
        from deid_patients
    """).show()
    con.sql("""
        select class_code, count(*) as encounters, count(distinct patient_key) as patients
        from deid_encounters group by 1 order by 2 desc
    """).show()


def data_quality(con: duckdb.DuckDBPyConnection) -> None:
    section("Data quality: the snapshot's gold marts (fixed in dbt since)")

    print("\n1. Conditions falling through the vocabulary seed ('uncategorized'):")
    con.sql("""
        select round(100.0 * avg(case when c.condition_category = 'uncategorized' then 1 else 0 end), 1)
                   as pct_snapshot_seed,
               round(100.0 * avg(case when v.condition_category is null then 1 else 0 end), 1)
                   as pct_current_seed
        from deid_conditions c left join vocab v using (snomed_code)
    """).show()

    print("2. Cardiometabolic cohort: snapshot's seed vs. current seed:")
    con.sql("""
        with flags as (
            select c.patient_key,
                   max(c.condition_category = 'cardiometabolic') as snapshot_cohort,
                   coalesce(max(v.condition_category = 'cardiometabolic'), false) as current_cohort,
                   max(regexp_matches(lower(c.condition_display),
                       'ischemic heart|myocardial infarction|heart failure|chronic kidney disease'))
                       as high_risk
            from deid_conditions c left join vocab v using (snomed_code)
            group by 1
        )
        select count(*) filter (where snapshot_cohort) as snapshot_cohort,
               count(*) filter (where current_cohort) as current_cohort,
               count(*) filter (where high_risk) as with_ihd_mi_hf_ckd,
               count(*) filter (where high_risk and not snapshot_cohort) as high_risk_missed_by_snapshot
        from flags
    """).show()

    print("3. mart_sdoh_risk.sdoh_finding_count tracks visit volume, not social risk:")
    con.sql("""
        with active as (
            select patient_key, count(distinct condition_display) as active_findings
            from deid_conditions where condition_category = 'sdoh' and is_active group by 1
        )
        select round(corr(s.sdoh_finding_count, p.encounter_count), 2)
                   as corr_finding_count_vs_encounters,
               round(corr(coalesce(a.active_findings, 0), p.encounter_count), 2)
                   as corr_active_findings_vs_encounters
        from mart_sdoh_risk s
        join mart_patient_360 p using (patient_key)
        left join active a using (patient_key)
    """).show()
    print("   The seed's 'sdoh' category also includes protective findings:")
    con.sql("""
        select condition_display, count(distinct patient_key) as patients
        from deid_conditions
        where condition_category = 'sdoh'
          and regexp_matches(lower(condition_display),
                             'full-time employment|part-time employment|higher education')
        group by 1 order by 2 desc
    """).show()

    print("4. deid_patients.age_band holds exact age as text, not a band:")
    con.sql("""
        select count(distinct age_band) as distinct_age_bands,
               min(age_band) as text_min, max(age_band) as text_max
        from deid_patients
    """).show()


def build_adult_cohort(con: duckdb.DuckDBPyConnection) -> list[str]:
    """Living adults with one 0/1 column per social-need domain; returns the domain names."""
    domains = [row[0] for row in con.sql(
        "select distinct sdoh_risk_domain from vocab where sdoh_risk_domain is not null order by 1"
    ).fetchall()]
    domain_flags = ",\n".join(
        f"max(c.is_active and v.sdoh_risk_domain = '{name}')::int as {name}" for name in domains
    )
    domain_cols = ", ".join(f"coalesce(d.{name}, 0) as {name}" for name in domains)
    con.sql(f"""
        create or replace table adult_cohort as
        with p as (
            select patient_key, gender,
                   case when age_band = '90+' then 90 else age_band::int end as age
            from deid_patients
            where not is_deceased
        ),
        d as (
            select c.patient_key, {domain_flags}
            from deid_conditions c join vocab v using (snomed_code)
            group by 1
        ),
        last_encounter as (
            select patient_key, max(start_at_shifted) as last_at from deid_encounters group by 1
        ),
        window_encounters as (
            select e.patient_key, count(*) as acute
            from deid_encounters e
            join last_encounter l using (patient_key)
            where e.class_code in ('EMER', 'IMP')
              and e.start_at_shifted > l.last_at - interval {WINDOW_YEARS} year
            group by 1
        )
        select p.patient_key, p.gender, p.age,
               case when p.age < 30 then '18-29' when p.age < 40 then '30-39'
                    when p.age < 50 then '40-49' when p.age < 65 then '50-64'
                    when p.age < 80 then '65-79' else '80+' end as age_group,
               {domain_cols},
               coalesce(w.acute, 0) as acute
        from p
        left join d using (patient_key)
        left join window_encounters w using (patient_key)
        where p.age >= 18
    """)
    con.sql("alter table adult_cohort add column active_domains int")
    con.sql(f"update adult_cohort set active_domains = {' + '.join(domains)}")
    return domains


def mantel_haenszel_rr(events: np.ndarray, exposed: np.ndarray, strata: np.ndarray, n_strata: int) -> float:
    """Stratified rate ratio; person-time is equal (WINDOW_YEARS) per patient, so it cancels."""
    cell = strata * 2 + exposed
    a = np.bincount(cell, weights=events, minlength=n_strata * 2).reshape(n_strata, 2)
    n = np.bincount(cell, minlength=n_strata * 2).reshape(n_strata, 2)
    total = n.sum(axis=1)
    keep = (n[:, 0] > 0) & (n[:, 1] > 0)
    num = (a[keep, 1] * n[keep, 0] / total[keep]).sum()
    den = (a[keep, 0] * n[keep, 1] / total[keep]).sum()
    return num / den if den else float("nan")


def domain_row(events: np.ndarray, exposed: np.ndarray, strata: np.ndarray,
               resamples: np.ndarray) -> str:
    n_strata = int(strata.max()) + 1
    rate1 = events[exposed == 1].sum() / ((exposed == 1).sum() * WINDOW_YEARS)
    rate0 = events[exposed == 0].sum() / ((exposed == 0).sum() * WINDOW_YEARS)
    rr = mantel_haenszel_rr(events, exposed, strata, n_strata)
    boot = [mantel_haenszel_rr(events[i], exposed[i], strata[i], n_strata) for i in resamples]
    lo, hi = np.nanpercentile(boot, [2.5, 97.5])
    return (f"{exposed.mean():>10.1%}{rate1:>11.3f}{rate0:>12.3f}{rate1 / rate0:>10.2f}{rr:>9.2f}"
            f"{f'{lo:.2f}-{hi:.2f}':>15s}")


def social_risk_vs_acute_care(con: duckdb.DuckDBPyConnection) -> None:
    section(f"Social risk vs. acute care (ED + inpatient), last {WINDOW_YEARS} years, living adults")
    domains = build_adult_cohort(con)
    con.sql(f"""
        select count(*) as living_adults, round(avg(age), 1) as mean_age,
               round(sum(acute) / (count(*) * {WINDOW_YEARS}.0), 3) as acute_per_patient_year
        from adult_cohort
    """).show()

    df = con.sql("select * from adult_cohort order by patient_key").df()
    strata = (df["age_group"] + "|" + df["gender"]).astype("category").cat.codes.to_numpy()
    events = df["acute"].to_numpy(dtype=float)
    resamples = np.random.default_rng(2026).integers(0, len(df), size=(BOOTSTRAP_REPS, len(df)))

    print("Per domain, active at end of record. Rates are acute encounters per patient-year;\n"
          "RR is Mantel-Haenszel across age-group x sex strata, "
          f"95% CI from {BOOTSTRAP_REPS} bootstrap resamples.\n")
    print(f"{'domain':24s}{'prevalence':>11s}{'rate exp.':>11s}{'rate unexp.':>12s}"
          f"{'crude RR':>10s}{'adj. RR':>9s}{'95% CI':>15s}")
    for domain in domains:
        print(f"{domain:24s}{domain_row(events, df[domain].to_numpy(), strata, resamples)}")

    print("\nDose-response: number of active social-risk domains "
          "(age-group x sex standardized to the cohort):")
    con.sql(f"""
        with cells as (
            select least(active_domains, 3) as domains, age_group, gender,
                   count(*) as n, sum(acute) / (count(*) * {WINDOW_YEARS}.0) as rate
            from adult_cohort group by all
        ),
        std as (select age_group, gender, count(*) * 1.0 / sum(count(*)) over () as weight
                from adult_cohort group by all)
        select case when domains = 3 then '3+' else domains::varchar end as active_domains,
               sum(c.n) as patients,
               round(sum(c.rate * s.weight) / sum(s.weight), 3) as std_acute_per_patient_year
        from cells c join std s using (age_group, gender)
        group by domains order by domains
    """).show()


def criminal_record_drilldown(con: duckdb.DuckDBPyConnection) -> None:
    section("Drill-down: what drives the criminal-record association")
    con.sql(f"""
        create or replace table acute_window as
        with last_encounter as (
            select patient_key, max(start_at_shifted) as last_at from deid_encounters group by 1
        )
        select e.patient_key, e.encounter_type
        from deid_encounters e
        join last_encounter l using (patient_key)
        join adult_cohort c using (patient_key)
        where e.class_code in ('EMER', 'IMP')
          and e.start_at_shifted > l.last_at - interval {WINDOW_YEARS} year
    """)
    print("Acute encounter types, per patient-year:")
    con.sql(f"""
        with by_type as (
            select c.criminal_record, a.encounter_type, count(*) as encounters
            from acute_window a join adult_cohort c using (patient_key)
            group by 1, 2
        ),
        cohort_size as (select criminal_record, count(*) as patients from adult_cohort group by 1)
        select criminal_record, encounter_type, encounters,
               round(encounters / (patients * {WINDOW_YEARS}.0), 3) as per_patient_year
        from by_type join cohort_size using (criminal_record)
        qualify row_number() over (partition by criminal_record order by encounters desc) <= 4
        order by criminal_record, encounters desc
    """).show()
    print("Stratified by any recorded substance use (overdose, drug, opioid, alcohol):")
    con.sql(f"""
        with substance_use as (
            select distinct patient_key from deid_conditions
            where regexp_matches(lower(condition_display), 'overdose|drug|opioid|substance|alcohol')
        )
        select (s.patient_key is not null) as substance_use, c.criminal_record,
               count(*) as patients,
               round(sum(c.acute) / (count(*) * {WINDOW_YEARS}.0), 3) as acute_per_patient_year
        from adult_cohort c left join substance_use s using (patient_key)
        group by all order by all
    """).show()


def main() -> None:
    if not any(EXPORT.glob("*/*/*.parquet")):
        raise SystemExit(f"No Parquet export found under {EXPORT}")
    con = connect()
    cohort_overview(con)
    data_quality(con)
    social_risk_vs_acute_care(con)
    criminal_record_drilldown(con)


if __name__ == "__main__":
    main()
