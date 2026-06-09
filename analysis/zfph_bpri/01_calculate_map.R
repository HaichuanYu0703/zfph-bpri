# ============================================================
# ZFPH BPRI Step 1: MAP计算 + 每小时聚合
# ============================================================

library(data.table)

DATA_DIR <- "/Volumes/Elements/zfph_infect-1.1/DataTables"
OUT_DIR  <- "/Users/yuhaichuan/Documents/bpri&glu/outputs/cache/zfph_bpri"
dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)

# ---- 1. Load nursing charts ----
cat("\n========== Loading dtNursingChart ==========\n")
nc <- fread(file.path(DATA_DIR, "dtNursingChart.csv"))
# Fix the extra column issue
setnames(nc, "V1", "row_idx")
cat(sprintf("Total rows: %d\n", nrow(nc)))
cat(sprintf("Columns: %s\n", paste(names(nc)[1:15], collapse=", ")))

# ---- 2. Extract valid BP measurements ----
cat("\n========== Extracting BP ==========\n")

# Convert to numeric
nc[, SBP := suppressWarnings(as.numeric(Blood_pressure_high))]
nc[, DBP := suppressWarnings(as.numeric(Blood_pressure_low))]
nc[, ChartTime_num := suppressWarnings(as.numeric(ChartTime))]

# Filter valid physiological ranges
bp <- nc[!is.na(SBP) & !is.na(DBP) & !is.na(ChartTime_num) &
          SBP > 30 & SBP < 300 & DBP > 10 & DBP < 200 &
          ChartTime_num >= 0]  # Start from hospital admission

cat(sprintf("Valid BP rows (after filtering): %d\n", nrow(bp)))
cat(sprintf("Unique patients: %d\n", length(unique(bp$INP_NO))))

# ---- 3. Calculate MAP ----
bp[, MAP := DBP + (SBP - DBP) / 3]

# Round ChartTime to nearest hour for hourly aggregation
bp[, hour := round(ChartTime_num)]

# Filter to ICU-relevant window: 0-168 hours (7 days)
bp_icu <- bp[hour >= 0 & hour <= 168]
cat(sprintf("BP rows in 0-168h window: %d\n", nrow(bp_icu)))
cat(sprintf("Unique patients: %d\n", length(unique(bp_icu$INP_NO))))

# ---- 4. Hourly aggregation ----
cat("\n========== Hourly MAP Aggregation ==========\n")

map_hourly <- bp_icu[, .(
  map_mean = mean(MAP, na.rm = TRUE),
  map_min  = min(MAP, na.rm = TRUE),
  map_max  = max(MAP, na.rm = TRUE),
  sbp_mean = mean(SBP, na.rm = TRUE),
  dbp_mean = mean(DBP, na.rm = TRUE),
  n_bp     = .N
), by = .(INP_NO, hour)]

cat(sprintf("Hourly MAP records: %d\n", nrow(map_hourly)))
cat(sprintf("Hours covered per patient: mean=%.1f median=%d\n",
    mean(map_hourly[, .N, by=INP_NO]$N),
    median(map_hourly[, .N, by=INP_NO]$N)))

# ---- 5. Patient-level MAP summary (first 24h) ----
map_24h <- map_hourly[hour >= 0 & hour < 24, .(
  map_24h_min  = min(map_mean, na.rm = TRUE),
  map_24h_mean = mean(map_mean, na.rm = TRUE),
  map_24h_min_hour = hour[which.min(map_mean)],
  n_map_hours_24h = .N
), by = INP_NO]

cat(sprintf("Patients with MAP in first 24h: %d\n", nrow(map_24h)))
cat(sprintf("MAP_24h_min: mean=%.1f median=%.1f\n",
    mean(map_24h$map_24h_min), median(map_24h$map_24h_min)))

# Also full 168h window
map_168h <- map_hourly[, .(
  map_168h_min = min(map_mean, na.rm = TRUE),
  map_168h_mean = mean(map_mean, na.rm = TRUE),
  n_map_hours_168h = .N
), by = INP_NO]

# ---- 6. Save intermediate outputs ----
fwrite(map_hourly, file.path(OUT_DIR, "01_map_hourly.csv"))
fwrite(map_24h, file.path(OUT_DIR, "01_map_24h_summary.csv"))
fwrite(map_168h, file.path(OUT_DIR, "01_map_168h_summary.csv"))

cat("\n========== Step 1 Complete ==========\n")
cat(sprintf("Saved: %s/01_map_hourly.csv (%d rows)\n", OUT_DIR, nrow(map_hourly)))
cat(sprintf("Saved: %s/01_map_24h_summary.csv (%d patients)\n", OUT_DIR, nrow(map_24h)))
