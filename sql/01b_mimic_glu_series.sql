-- Glucose time series: chemistry + blood gas in first 24h ICU
-- Usage: psql -d mimiciv -f sql/01b_mimic_glu_series.sql > outputs/cache/mimic_glu_series.csv

COPY (
WITH base AS (
    SELECT t.stay_id, t.hadm_id, d.icu_intime
    FROM mimiciv_derived.tyg_icustay t
    INNER JOIN mimiciv_derived.ty_bpri_med m ON m.stay_id = t.stay_id
    INNER JOIN mimiciv_derived.icustay_detail d ON d.stay_id = t.stay_id AND d.first_icu_stay
)
SELECT b.stay_id, c.charttime, c.glucose AS glucose_val, 'chemistry' AS source
FROM base b
INNER JOIN mimiciv_derived.chemistry c
    ON c.hadm_id = b.hadm_id
   AND c.charttime >= b.icu_intime
   AND c.charttime < b.icu_intime + interval '24 hours'
   AND c.glucose IS NOT NULL AND c.glucose > 0 AND c.glucose <= 10000

UNION ALL

SELECT b.stay_id, bg.charttime, bg.glucose AS glucose_val, 'bg' AS source
FROM base b
INNER JOIN mimiciv_derived.bg bg
    ON bg.hadm_id = b.hadm_id
   AND bg.charttime >= b.icu_intime
   AND bg.charttime < b.icu_intime + interval '24 hours'
   AND bg.glucose IS NOT NULL AND bg.glucose > 0 AND bg.glucose <= 10000

ORDER BY stay_id, charttime
) TO STDOUT WITH (FORMAT CSV, HEADER TRUE, NULL 'NA');
