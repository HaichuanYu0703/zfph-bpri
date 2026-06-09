-- Core: TyG + BPRI + outcomes + demographics
-- Usage: psql -d mimiciv -f sql/01a_mimic_core.sql > outputs/cache/mimic_core.csv

COPY (
WITH base AS (
    SELECT t.stay_id, t.subject_id, t.hadm_id, t.tyg, t.tyg_anchor_time,
           m.bpri_med, d.icu_intime, d.icu_outtime,
           d.admission_age AS age, d.gender,
           d.hospital_expire_flag,
           a.race, a.dischtime, pt.dod,
           CASE WHEN s3.sepsis3 THEN 1 ELSE 0 END AS sepsis3
    FROM mimiciv_derived.tyg_icustay t
    INNER JOIN mimiciv_derived.ty_bpri_med m ON m.stay_id = t.stay_id
    INNER JOIN mimiciv_derived.icustay_detail d ON d.stay_id = t.stay_id AND d.first_icu_stay
    INNER JOIN mimiciv_icu.icustays i ON i.stay_id = t.stay_id
    INNER JOIN mimiciv_hosp.admissions a ON a.subject_id = i.subject_id AND a.hadm_id = i.hadm_id
    INNER JOIN mimiciv_hosp.patients pt ON pt.subject_id = i.subject_id
    LEFT JOIN mimiciv_derived.sepsis3 s3 ON s3.stay_id = t.stay_id
),
charlson_agg AS (
    SELECT hadm_id, MAX(charlson_comorbidity_index) AS charlson
    FROM mimiciv_derived.charlson GROUP BY hadm_id
),
sofa_agg AS (
    SELECT stay_id, sofa_24hours AS sofa_score
    FROM mimiciv_derived.sofa WHERE sofa_24hours IS NOT NULL
)
SELECT b.stay_id, b.tyg, b.bpri_med,
    b.hospital_expire_flag::int AS death,
    CASE WHEN b.dod IS NOT NULL AND b.dod >= b.icu_intime AND b.dod < b.icu_intime + interval '28 days' THEN 1 ELSE 0 END::int AS death_28d,
    CASE WHEN b.hospital_expire_flag = 1
         THEN EXTRACT(EPOCH FROM (COALESCE(b.dod, b.dischtime) - b.icu_intime))/86400.0
         ELSE EXTRACT(EPOCH FROM (b.dischtime - b.icu_intime))/86400.0 END AS futime_ih_days,
    b.age, b.gender, NULLIF(TRIM(b.race), '') AS race,
    COALESCE(s.sofa_score, 0) AS sofa_score, COALESCE(c.charlson, 0) AS charlson,
    b.sepsis3
FROM base b
LEFT JOIN charlson_agg c ON c.hadm_id = b.hadm_id
LEFT JOIN sofa_agg s ON s.stay_id = b.stay_id
ORDER BY b.stay_id
) TO STDOUT WITH (FORMAT CSV, HEADER TRUE, NULL 'NA');
