# ZFPH-BPRI: BPRI Calculation for ZFPH ICU Database

## Overview
BPRI (Blood Pressure Response Index) calculation pipeline for the ZFPH (Zigong Fourth People's Hospital) critical care database. 
BPRI = MAP / VIS, where VIS is the vasoactive-inotropic score. Lower BPRI indicates vasoplegia (BPRI < 7).

## Data Source
- **ZFPH Database**: Critical care database comprising patients with infection at Zigong Fourth Peoples Hospital
- **Location**: `/Volumes/Elements/zfph_infect-1.1/DataTables/`

## Pipeline (3 Steps)

### Step 1: MAP Calculation (`01_calculate_map.R`)
- Extracts SBP/DBP from `dtNursingChart.csv`
- Calculates MAP = DBP + (SBP - DBP) / 3
- Aggregates to hourly level
- Outputs hourly MAP, 24h min/mean, 168h min/mean

### Step 2: NE Rate Extraction (`02_extract_ne_rates.R`)
- NLP extraction from NURSING_DESC free-text
- Extracts norepinephrine infusion rates from Chinese clinical notes
- Handles 3 rate formats: ml/h, ug/min, ug/kg.min
- Detects stop/pause keywords → rate = 0
- **Extraction rate: 99.3%**

### Step 3: BPRI Calculation & Merge (`03_calculate_bpri.R`)
- BPRI_approx = MAP_24h_min / (NE_24h_max + 1)
- Merges TyG, lactate, outcomes, albumin, HDL from `dtLab.csv`
- Merges demographics and mortality from `dtBaseline.csv` and `dtOutCome.csv`
- Filters adults (≥18 years)

## Key Output Variables
| Variable | Description |
|----------|-------------|
| bpri_24h | BPRI in first 24h (MAP_min / (NE_max + 1)) |
| bpri_168h | BPRI in first 168h |
| map_24h_min | Minimum hourly MAP in 24h |
| ne_24h_max | Max NE rate (µg/min) in 24h |
| tyg | TyG index = ln(TG × Glu / 2) |
| death | In-hospital mortality |
| lac_max_24h | Max lactate in 24h |

## Limitations
- NE rate is the only vasopressor used (no multi-drug VIS)
- No weight data → rates not weight-adjusted
- BPRI is an approximation (single vasopressor, no weight correction)
- Cohort limited to patients with infection (all had infection ICD codes)

## Output
`outputs/cache/zfph_bpri/zfph_bpri_complete.csv` — 23 columns, ~1700 patients
