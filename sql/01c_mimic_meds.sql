-- Medications: insulin, metformin, other antidiabetics (binary flags per stay)
-- Usage: psql -d mimiciv -f sql/01c_mimic_meds.sql > outputs/cache/mimic_meds.csv

COPY (
WITH base AS (
    SELECT t.stay_id, t.hadm_id, d.icu_intime
    FROM mimiciv_derived.tyg_icustay t
    INNER JOIN mimiciv_derived.ty_bpri_med m ON m.stay_id = t.stay_id
    INNER JOIN mimiciv_derived.icustay_detail d ON d.stay_id = t.stay_id AND d.first_icu_stay
),
-- IV insulin in first 24h
iv_insulin AS (
    SELECT DISTINCT b.stay_id, 1::int AS insulin_iv_24h
    FROM base b
    INNER JOIN mimiciv_icu.inputevents ie
        ON ie.stay_id = b.stay_id
       AND ie.starttime >= b.icu_intime
       AND ie.starttime < b.icu_intime + interval '24 hours'
       AND ie.itemid IN (223258, 222942)
),
-- SQ insulin in first 24h (from emar)
sq_insulin AS (
    SELECT DISTINCT b.stay_id, 1::int AS insulin_sq_24h
    FROM base b
    INNER JOIN mimiciv_hosp.emar e
        ON e.hadm_id = b.hadm_id
       AND e.charttime >= b.icu_intime
       AND e.charttime < b.icu_intime + interval '24 hours'
       AND LOWER(e.medication) LIKE '%insulin%'
),
-- Metformin (any during this hospitalization)
metformin_use AS (
    SELECT DISTINCT b.stay_id, 1::int AS metformin_any
    FROM base b
    INNER JOIN mimiciv_hosp.pharmacy p
        ON p.hadm_id = b.hadm_id
       AND LOWER(p.medication) LIKE '%metformin%'
),
-- Other oral antidiabetics
oad_use AS (
    SELECT DISTINCT b.stay_id, 1::int AS oad_any
    FROM base b
    INNER JOIN mimiciv_hosp.pharmacy p
        ON p.hadm_id = b.hadm_id
       AND (LOWER(p.medication) LIKE '%glipi%'
         OR LOWER(p.medication) LIKE '%glybur%'
         OR LOWER(p.medication) LIKE '%glimep%'
         OR LOWER(p.medication) LIKE '%sitaglip%'
         OR LOWER(p.medication) LIKE '%empagliflo%'
         OR LOWER(p.medication) LIKE '%dapagliflo%'
         OR LOWER(p.medication) LIKE '%pioglita%'
         OR LOWER(p.medication) LIKE '%rosiglita%'
         OR LOWER(p.medication) LIKE '%liraglu%'
         OR LOWER(p.medication) LIKE '%semaglu%'
         OR LOWER(p.medication) LIKE '%acarbose%')
)
SELECT b.stay_id,
    COALESCE(iv.insulin_iv_24h, 0) AS insulin_iv_24h,
    COALESCE(sq.insulin_sq_24h, 0) AS insulin_sq_24h,
    CASE WHEN COALESCE(iv.insulin_iv_24h, 0) + COALESCE(sq.insulin_sq_24h, 0) > 0 THEN 1 ELSE 0 END AS insulin_any_24h,
    COALESCE(mf.metformin_any, 0) AS metformin_any,
    COALESCE(od.oad_any, 0) AS oad_any
FROM base b
LEFT JOIN iv_insulin iv ON iv.stay_id = b.stay_id
LEFT JOIN sq_insulin sq ON sq.stay_id = b.stay_id
LEFT JOIN metformin_use mf ON mf.stay_id = b.stay_id
LEFT JOIN oad_use od ON od.stay_id = b.stay_id
ORDER BY b.stay_id
) TO STDOUT WITH (FORMAT CSV, HEADER TRUE, NULL 'NA');
