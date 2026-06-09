\copy (
SELECT t.patientunitstayid AS stay_id,
    p.age::float AS age,
    p.gender::text AS gender,
    a.heartrate AS hr_admission, a.respiratoryrate AS rr_admission,
    a.meanbp AS mbp_admission, a.temperature AS temp_admission,
    a.wbc, a.creatinine, a.bilirubin, a.bun, a.glucose AS glucose_admission,
    a.albumin, a.sodium, a.hematocrit,
    ap.diabetes::int AS diabetes_flag
FROM eicuii.tyg_icustay t
INNER JOIN eicuii.ty_bpri_med m ON m.patientunitstayid = t.patientunitstayid
INNER JOIN eicuii.patient p ON p.patientunitstayid = t.patientunitstayid
LEFT JOIN eicuii.apacheapsvar a ON a.patientunitstayid = t.patientunitstayid
LEFT JOIN eicuii.apachepredvar ap ON ap.patientunitstayid = t.patientunitstayid
ORDER BY t.patientunitstayid
) TO '/Users/yuhaichuan/Documents/bpri&glu/outputs/cache/eicu_covariates.csv' WITH (FORMAT CSV, HEADER TRUE, NULL 'NA');
