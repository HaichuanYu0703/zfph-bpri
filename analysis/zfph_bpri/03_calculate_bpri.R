# ============================================================
# ZFPH BPRI Step 3-5: BPRI计算 + 合并TyG/乳酸/结局/协变量
# ============================================================

library(data.table)

DATA_DIR <- "/Volumes/Elements/zfph_infect-1.1/DataTables"
OUT_DIR  <- "/Users/yuhaichuan/Documents/bpri&glu/outputs/cache/zfph_bpri"

# ---- 1. Load MAP and NE summaries ----
cat("\n========== Loading MAP + NE data ==========\n")

map_24h <- fread(file.path(OUT_DIR, "01_map_24h_summary.csv"))
ne_24h  <- fread(file.path(OUT_DIR, "02_ne_24h_summary.csv"))
map_168h <- fread(file.path(OUT_DIR, "01_map_168h_summary.csv"))
ne_168h  <- fread(file.path(OUT_DIR, "02_ne_168h_summary.csv"))
map_hourly <- fread(file.path(OUT_DIR, "01_map_hourly.csv"))
ne_hourly  <- fread(file.path(OUT_DIR, "02_ne_hourly.csv"))

cat(sprintf("MAP 24h: %d patients\n", nrow(map_24h)))
cat(sprintf("NE 24h: %d patients\n", nrow(ne_24h)))

# ---- 2. Merge MAP + NE per patient ----
cat("\n========== Merging MAP + NE ==========\n")
bpri_24h <- merge(map_24h, ne_24h, by = "INP_NO", all = TRUE)
bpri_168h <- merge(map_168h, ne_168h, by = "INP_NO", all = TRUE)

cat(sprintf("MAP+NE merged (24h): %d patients\n", nrow(bpri_24h)))

# ---- 3. Calculate BPRI ----
# BPRI_approx = MAP_min / (NE_max + 1)
# +1 avoids division by zero when NE=0 (no vasopressor)
bpri_24h[, bpri_24h := map_24h_min / (ne_24h_max + 1)]
bpri_24h[is.na(ne_24h_max), bpri_24h := map_24h_min]  # no NE → BPRI = MAP (no vasopressor resistance)
bpri_24h[is.infinite(bpri_24h), bpri_24h := NA]

bpri_168h[, bpri_168h := map_168h_min / (ne_168h_max + 1)]
bpri_168h[is.na(ne_168h_max), bpri_168h := map_168h_min]
bpri_168h[is.infinite(bpri_168h), bpri_168h := NA]

# Filter to patients with valid BPRI (MAP available)
bpri_24h <- bpri_24h[!is.na(map_24h_min) & map_24h_min > 0, ]
bpri_168h <- bpri_168h[!is.na(map_168h_min) & map_168h_min > 0, ]

cat(sprintf("\nPatients with valid BPRI_24h: %d\n", nrow(bpri_24h)))
cat(sprintf("BPRI_24h distribution:\n"))
print(summary(bpri_24h$bpri_24h))
cat(sprintf("BPRI_24h < 7: %d (%.1f%%)\n",
    sum(bpri_24h$bpri_24h < 7, na.rm = TRUE),
    mean(bpri_24h$bpri_24h < 7, na.rm = TRUE)*100))

# ---- 4. Load and merge TyG data ----
cat("\n========== Loading TyG data ==========\n")

lab <- fread(file.path(DATA_DIR, "dtLab.csv"))
lab[, LabValue := suppressWarnings(as.numeric(LabValue))]
lab[, LabTime := suppressWarnings(as.numeric(LabTime))]
lab <- lab[!is.na(LabValue)]
cat(sprintf("dtLab: %d rows (after numeric conversion)\n", nrow(lab)))

# Pivot: Glucose and Triglyceride per patient
glu <- lab[Item == "Glucose (Glu)" & LabValue > 0,
           .(glu_first = LabValue[1],
             glu_mean = mean(LabValue),
             n_glu = .N,
             glu_time_first = LabTime[1]),
           by = INP_NO]

tg <- lab[Item == "Triglyceride (TG)" & LabValue > 0,
          .(tg_first = LabValue[1],
            n_tg = .N,
            tg_time_first = LabTime[1]),
          by = INP_NO]

# Also albumin (for GAR)
alb <- lab[Item == "Albumin (ALB)" & LabValue > 0,
           .(alb_first = LabValue[1]),
           by = INP_NO]

# HDL (for TG/HDL-C)
hdl <- lab[Item == "High density lipoprotein cholesterol (HDL)" & LabValue > 0,
           .(hdl_first = LabValue[1]),
           by = INP_NO]

# Lactate
lac <- lab[Item %in% c("Lactic acid (LAC)", "Lactic acid concentration (CLAC)")  ,
           .(lac_max_24h = max(LabValue[LabTime >= 0 & LabTime < 24], na.rm = TRUE),
             lac_first = LabValue[1]),
           by = INP_NO]

cat(sprintf("Patients with glucose: %d\n", nrow(glu)))
cat(sprintf("Patients with TG: %d\n", nrow(tg)))
cat(sprintf("Patients with albumin: %d\n", nrow(alb)))
cat(sprintf("Patients with HDL: %d\n", nrow(hdl)))
cat(sprintf("Patients with lactate: %d\n", nrow(lac)))

# Calculate TyG
tyg <- merge(glu, tg, by = "INP_NO", all = FALSE)
tyg[, tyg := log(tg_first * glu_first / 2)]  # TG and Glu already in mg/dL per data dict
cat(sprintf("Patients with TyG: %d\n", nrow(tyg)))

# ---- 5. Load outcomes and baseline ----
cat("\n========== Loading Outcomes + Baseline ==========\n")

oc <- fread(file.path(DATA_DIR, "dtOutCome.csv"))
base <- fread(file.path(DATA_DIR, "dtBaseline.csv"))

# Merge baseline + outcome
demo <- merge(base, oc[, .(PATIENT_ID, Follow_Vital, Death_Date)], by = "PATIENT_ID", all.x = TRUE)
demo[, death := as.integer(Follow_Vital == "Death" | (!is.na(Death_Date) & Death_Date != ""))]
demo[, age := as.numeric(Age)]
demo[demo$SEX == "male", sex := "M"]
demo[demo$SEX == "female", sex := "F"]

cat(sprintf("Baseline patients: %d\n", nrow(demo)))
cat(sprintf("Mortality: %.1f%%\n", mean(demo$death, na.rm = TRUE)*100))

# ---- 6. Final merge: BPRI + TyG + Outcomes ----
cat("\n========== Final Merge ==========\n")

# BPRI needs INP_NO, TyG needs INP_NO
# Map BPRI (INP_NO) to PATIENT_ID via baseline
id_map <- base[, .(PATIENT_ID, INP_NO)]

final <- merge(bpri_24h, id_map, by = "INP_NO", all.x = TRUE)
final <- merge(final, demo, by = "PATIENT_ID", all.x = TRUE, suffixes = c("", ".demo"))

# Drop duplicate INP_NO columns from demo
dup_cols <- grep("\\.demo$", names(final), value = TRUE)
if (length(dup_cols) > 0) final[, (dup_cols) := NULL]

final <- merge(final, tyg, by = "INP_NO", all.x = TRUE, suffixes = c("", ".tyg"))
dup_cols <- grep("\\.tyg$", names(final), value = TRUE)
if (length(dup_cols) > 0) final[, (dup_cols) := NULL]

final <- merge(final, alb, by = "INP_NO", all.x = TRUE, suffixes = c("", ".alb"))
dup_cols <- grep("\\.alb$", names(final), value = TRUE)
if (length(dup_cols) > 0) final[, (dup_cols) := NULL]

final <- merge(final, hdl, by = "INP_NO", all.x = TRUE, suffixes = c("", ".hdl"))
dup_cols <- grep("\\.hdl$", names(final), value = TRUE)
if (length(dup_cols) > 0) final[, (dup_cols) := NULL]

final <- merge(final, lac, by = "INP_NO", all.x = TRUE, suffixes = c("", ".lac"))
dup_cols <- grep("\\.lac$", names(final), value = TRUE)
if (length(dup_cols) > 0) final[, (dup_cols) := NULL]

# Also merge 168h BPRI
final <- merge(final,
    bpri_168h[, .(INP_NO, bpri_168h, map_168h_min, ne_168h_max, n_map_hours_168h, n_ne_hours_168h)],
    by = "INP_NO", all.x = TRUE, suffixes = c("", ".bpri168"))
dup_cols <- grep("\\.bpri168$", names(final), value = TRUE)
if (length(dup_cols) > 0) final[, (dup_cols) := NULL]

cat(sprintf("Final dataset: %d patients\n", nrow(final)))

# ---- 7. Select and clean columns ----
final_out <- final[, .(
  INP_NO, PATIENT_ID,
  # BPRI
  bpri_24h, map_24h_min, ne_24h_max, n_map_hours_24h, n_ne_hours_24h,
  bpri_168h, map_168h_min, ne_168h_max,
  # Glycemic
  tyg, tg_first, glu_first, glu_mean, n_glu,
  alb_first, hdl_first,
  # Outcomes
  death, age, sex, InfectionSite,
  # Lactate
  lac_max_24h, lac_first
)]

# Filter adults
final_out <- final_out[age >= 18 & !is.na(age), ]
cat(sprintf("Adult patients: %d\n", nrow(final_out)))

# Filter to those with TyG available
final_tyg <- final_out[!is.na(tyg), ]
cat(sprintf("With TyG available: %d\n", nrow(final_tyg)))
cat(sprintf("  Vasoplegia (BPRI<7): %d (%.1f%%)\n",
    sum(final_tyg$bpri_24h < 7, na.rm = TRUE),
    mean(final_tyg$bpri_24h < 7, na.rm = TRUE)*100))
cat(sprintf("  Death: %d (%.1f%%)\n",
    sum(final_tyg$death, na.rm = TRUE),
    mean(final_tyg$death, na.rm = TRUE)*100))

# ---- 8. Quality checks ----
cat("\n========== QC Summary ==========\n")

cat("\nBPRI distribution:\n")
print(summary(final_out$bpri_24h))

cat(sprintf("\nBPRI < 7: %d (%.1f%%)\n", sum(final_out$bpri_24h < 7, na.rm=TRUE), mean(final_out$bpri_24h < 7, na.rm=TRUE)*100))
cat(sprintf("BPRI < 3: %d (%.1f%%)\n", sum(final_out$bpri_24h < 3, na.rm=TRUE), mean(final_out$bpri_24h < 3, na.rm=TRUE)*100))
cat(sprintf("BPRI > 20: %d (%.1f%%)\n", sum(final_out$bpri_24h > 20, na.rm=TRUE), mean(final_out$bpri_24h > 20, na.rm=TRUE)*100))

cat(sprintf("\nNE_24h_max > 0: %d (%.1f%%)\n",
    sum(final_out$ne_24h_max > 0, na.rm=TRUE), mean(final_out$ne_24h_max > 0, na.rm=TRUE)*100))

cat(sprintf("\nColumns in final output: %s\n", paste(names(final_out), collapse=", ")))

# ---- 9. Save ----
fwrite(final_out, file.path(OUT_DIR, "zfph_bpri_complete.csv"))
cat(sprintf("\n========== BPRI Calculation Complete ==========\n"))
cat(sprintf("Saved: %s/zfph_bpri_complete.csv (%d patients, %d columns)\n",
    OUT_DIR, nrow(final_out), ncol(final_out)))
