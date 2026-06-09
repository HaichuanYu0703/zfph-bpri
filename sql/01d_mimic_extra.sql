-- Additional labs + vitals + comorbidities + BMI per stay
-- Usage: psql -d mimiciv -f sql/01d_mimic_extra.sql > outputs/cache/mimic_extra.csv

COPY (
WITH base AS (
    SELECT t.stay_id, t.subject_id, t.hadm_id, t.tyg_anchor_time, d.icu_intime, d.icu_outtime
    FROM mimiciv_derived.tyg_icustay t
    INNER JOIN mimiciv_derived.ty_bpri_med m ON m.stay_id = t.stay_id
    INNER JOIN mimiciv_derived.icustay_detail d ON d.stay_id = t.stay_id AND d.first_icu_stay
),
-- Labs in pre-TyG window [intime, tyg_anchor_time]
labs_pre AS (
    SELECT DISTINCT ON (b.stay_id)
           b.stay_id,
           c.wbc, c.hemoglobin AS hgb_first, c.platelet AS platelet_first,
           c.bun AS bun_first, c.creatinine AS creatinine_first,
           c.potassium AS potassium_first, c.sodium AS sodium_first,
           c.bicarbonate AS bicarb_first, c.albumin AS albumin_pre_first,
           c.glucose AS glucose_pre_first
    FROM base b
    INNER JOIN mimiciv_derived.chemistry c
        ON c.hadm_id = b.hadm_id
       AND c.charttime >= b.icu_intime
       AND c.charttime <= LEAST(b.tyg_anchor_time, b.icu_outtime)
       AND c.charttime IS NOT NULL
    ORDER BY b.stay_id, c.charttime
),
-- Extra labs: HbA1c, lipids (first 24h ICU)
labs_extra AS (
    SELECT b.stay_id,
        MAX(CASE WHEN le.itemid = 50852 AND le.valuenum > 0 AND le.valuenum <= 30
            THEN le.valuenum END) AS hba1c_first,
        MAX(CASE WHEN le.itemid = 50907 AND le.valuenum > 0
            THEN le.valuenum END) AS tc_first,
        MAX(CASE WHEN le.itemid = 50904 AND le.valuenum > 0
            THEN le.valuenum END) AS hdl_first,
        MAX(CASE WHEN le.itemid IN (50905, 52533) AND le.valuenum > 0
            THEN le.valuenum END) AS ldl_first,
        MAX(CASE WHEN le.itemid = 50862 AND le.valuenum > 0
            THEN le.valuenum END) AS albumin_first
    FROM base b
    INNER JOIN mimiciv_hosp.labevents le ON le.hadm_id = b.hadm_id
       AND le.charttime >= b.icu_intime
       AND le.charttime < b.icu_intime + interval '24 hours'
       AND le.valuenum IS NOT NULL AND le.valuenum > 0
    GROUP BY b.stay_id
),
-- Vitals in pre-TyG window
vitals_pre AS (
    SELECT b.stay_id,
        AVG(v.heart_rate) AS hr_mean,
        AVG(v.sbp) AS sbp_mean, AVG(v.dbp) AS dbp_mean,
        AVG(v.resp_rate) AS rr_mean, AVG(v.spo2) AS spo2_mean,
        AVG(v.mbp) AS mbp_mean, AVG(v.temperature) AS temp_mean
    FROM base b
    INNER JOIN mimiciv_derived.vitalsign v
        ON v.subject_id = b.subject_id AND v.stay_id = b.stay_id
       AND v.charttime >= b.icu_intime
       AND v.charttime <= LEAST(b.tyg_anchor_time, b.icu_outtime)
    GROUP BY b.stay_id
),
-- BMI from OMR
bmi_data AS (
    SELECT b.stay_id,
        MAX(CASE WHEN omr.result_name = 'BMI (kg/m2)' THEN omr.result_value::double precision END) AS bmi,
        MAX(CASE WHEN omr.result_name = 'Weight (kg)' THEN omr.result_value::double precision END) AS weight_kg,
        MAX(CASE WHEN omr.result_name = 'Height (cm)' THEN omr.result_value::double precision END) AS height_cm
    FROM base b
    INNER JOIN mimiciv_hosp.omr omr ON omr.subject_id = b.subject_id
    WHERE omr.result_name IN ('BMI (kg/m2)', 'Weight (kg)', 'Height (cm)')
      AND omr.result_value IS NOT NULL
    GROUP BY b.stay_id
),
-- Comorbidities from diagnoses_icd
comorb AS (
    SELECT b.stay_id,
        MAX(CASE WHEN di.icd_code ~ '^(I1[0-3]|40[1-5])' THEN 1 ELSE 0 END)::int AS dx_hypertension,
        MAX(CASE WHEN di.icd_code ~ '^(I48|427\.3)' THEN 1 ELSE 0 END)::int AS dx_atrial_fib,
        MAX(CASE WHEN di.icd_code ~ '^(E1[0-4]|250)' THEN 1 ELSE 0 END)::int AS dx_diabetes,
        MAX(CASE WHEN di.icd_code ~ '^(I50|428)' THEN 1 ELSE 0 END)::int AS dx_chf,
        MAX(CASE WHEN di.icd_code ~ '^(N18|585)' THEN 1 ELSE 0 END)::int AS dx_renal,
        MAX(CASE WHEN di.icd_code ~ '^C[0-9]' THEN 1 ELSE 0 END)::int AS dx_malignancy,
        MAX(CASE WHEN di.icd_code ~ '^(J4[34]|496)' THEN 1 ELSE 0 END)::int AS dx_chronic_lung,
        MAX(CASE WHEN di.icd_code ~ '^(K7[0-4]|571)' THEN 1 ELSE 0 END)::int AS dx_liver_disease,
        MAX(CASE WHEN di.icd_code ~ '^(E78|272)' THEN 1 ELSE 0 END)::int AS dx_dyslipidemia
    FROM base b
    LEFT JOIN mimiciv_hosp.diagnoses_icd di ON di.hadm_id = b.hadm_id
    GROUP BY b.stay_id
)
SELECT b.stay_id,
    lp.wbc_first, lp.hgb_first, lp.platelet_first, lp.bun_first,
    lp.creatinine_first, lp.potassium_first, lp.sodium_first,
    lp.bicarb_first, lp.albumin_pre_first, lp.glucose_pre_first,
    le.hba1c_first, le.tc_first, le.hdl_first, le.ldl_first, le.albumin_first,
    vp.hr_mean, vp.sbp_mean, vp.dbp_mean, vp.rr_mean, vp.spo2_mean,
    vp.mbp_mean, vp.temp_mean,
    bmi.bmi, bmi.weight_kg, bmi.height_cm,
    COALESCE(cb.dx_hypertension, 0) AS dx_hypertension,
    COALESCE(cb.dx_atrial_fib, 0) AS dx_atrial_fib,
    COALESCE(cb.dx_diabetes, 0) AS dx_diabetes,
    COALESCE(cb.dx_chf, 0) AS dx_chf,
    COALESCE(cb.dx_renal, 0) AS dx_renal,
    COALESCE(cb.dx_malignancy, 0) AS dx_malignancy,
    COALESCE(cb.dx_chronic_lung, 0) AS dx_chronic_lung,
    COALESCE(cb.dx_liver_disease, 0) AS dx_liver_disease,
    COALESCE(cb.dx_dyslipidemia, 0) AS dx_dyslipidemia
FROM base b
LEFT JOIN labs_pre lp ON lp.stay_id = b.stay_id
LEFT JOIN labs_extra le ON le.stay_id = b.stay_id
LEFT JOIN vitals_pre vp ON vp.stay_id = b.stay_id
LEFT JOIN bmi_data bmi ON bmi.stay_id = b.stay_id
LEFT JOIN comorb cb ON cb.stay_id = b.stay_id
ORDER BY b.stay_id
) TO STDOUT WITH (FORMAT CSV, HEADER TRUE, NULL 'NA');
