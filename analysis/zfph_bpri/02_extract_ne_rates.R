# ============================================================
# ZFPH BPRI Step 2: NLP提取去甲肾上腺素输注速率
# ============================================================

library(data.table)

DATA_DIR <- "/Volumes/Elements/zfph_infect-1.1/DataTables"
OUT_DIR  <- "/Users/yuhaichuan/Documents/bpri&glu/outputs/cache/zfph_bpri"

# ---- 1. Load full nursing chart ----
cat("\n========== Loading dtNursingChart ==========\n")
nc <- fread(file.path(DATA_DIR, "dtNursingChart.csv"))
cat(sprintf("Total rows: %d\n", nrow(nc)))

# ---- 2. Identify NE-related entries ----
# Search for norepinephrine-related keywords in NURSING_DESC
ne_keywords <- c("去甲", "去甲肾上腺素", "norepinephrine", "NE", "正肾")
ne_pattern <- paste(ne_keywords, collapse = "|")

nc[, has_ne := grepl(ne_pattern, NURSING_DESC, ignore.case = TRUE)]
ne_rows <- nc[has_ne == TRUE, ]
cat(sprintf("NE-related nursing entries: %d (%.1f%%)\n",
    nrow(ne_rows), nrow(ne_rows)/nrow(nc)*100))
cat(sprintf("Unique patients with NE mentions: %d\n", length(unique(ne_rows$INP_NO))))

# Sample for verification
cat("\nSample NE entries:\n")
set.seed(42)
samples <- ne_rows[sample(.N, min(20, .N)), .(INP_NO, ChartTime, NURSING_DESC)]
for (i in 1:nrow(samples)) {
  cat(sprintf("[INP_NO=%s, ChartTime=%s] %s\n",
      samples$INP_NO[i], samples$ChartTime[i],
      substr(samples$NURSING_DESC[i], 1, 300)))
}

# ---- 3. Extract NE infusion rates ----
# Pattern 1: "去甲肾上腺素组以 X ml/h"  → µg/min = X × 2000/60
# (Concentration: 2mg/ml = 2000µg/ml pure NE injection)
# Pattern 2: "去甲肾上腺素... X ug/min" → X directly
# Pattern 3: "去甲肾上腺素... X ug/kg.min" → extract X but mark (no weight)
# Pattern 4: "暂停/停止" → rate = 0

extract_ne_rate <- function(text) {
  if (is.na(text) || text == "") return(NA_real_)

  # Pattern 4: stop/pause keywords
  if (grepl("暂停去甲|去甲.*暂停|停用去甲|去甲.*停用|停止.*去甲|去甲.*停止", text)) {
    return(0)
  }

  # Pattern 2: X ug/min (direct rate, most reliable)
  m <- regexec("(\\d+\\.?\\d*)\\s*ug\\s*/\\s*min", text, ignore.case = TRUE)
  if (m[[1]][1] > 0) {
    val <- as.numeric(regmatches(text, m)[[1]][2])
    if (!is.na(val) && val > 0 && val < 500) return(val)
  }

  # Pattern 3: X ug/kg.min (weight-adjusted, extract rate but mark)
  m <- regexec("(\\d+\\.?\\d*)\\s*ug\\s*/\\s*kg\\s*\\.?\\s*min", text, ignore.case = TRUE)
  if (m[[1]][1] > 0) {
    # Weight-adjusted but we don't have weight; still extract as approximate
    val <- as.numeric(regmatches(text, m)[[1]][2])
    if (!is.na(val) && val > 0 && val < 20) return(val * 70)  # assume ~70kg
  }

  # Pattern 1: X ml/h → µg/min = X * 2000 / 60
  # Looking for "X ml/h" near "去甲" context
  m <- regexec("(\\d+\\.?\\d*)\\s*ml\\s*/\\s*h", text, ignore.case = TRUE)
  if (m[[1]][1] > 0) {
    val <- as.numeric(regmatches(text, m)[[1]][2])
    if (!is.na(val) && val > 0 && val < 100) return(val * 2000 / 60)
  }

  # Also try "以 X ml" near 去甲 context
  m <- regexec("(\\d+\\.?\\d*)\\s*ml[/小时泵入]|[以调].*(\\d+\\.?\\d*)\\s*ml", text)
  if (m[[1]][1] > 0) {
    # Try simpler: any number followed by ml/h or ml 泵入
    m2 <- regexec("(\\d+\\.?\\d*)\\s*ml\\s*[/h小时泵]", text, ignore.case = TRUE)
    if (m2[[1]][1] > 0) {
      val <- as.numeric(regmatches(text, m2)[[1]][2])
      if (!is.na(val) && val > 0 && val < 100) return(val * 2000 / 60)
    }
  }

  return(NA_real_)
}

# Apply extraction
ne_rows[, ne_rate := sapply(NURSING_DESC, extract_ne_rate)]

# Count how many got valid rates
n_extracted <- sum(!is.na(ne_rows$ne_rate))
cat(sprintf("\nNE rates extracted: %d / %d (%.1f%%)\n",
    n_extracted, nrow(ne_rows), n_extracted/nrow(ne_rows)*100))

# Show distribution
cat("\nExtracted NE rate distribution (µg/min):\n")
print(summary(ne_rows$ne_rate[!is.na(ne_rows$ne_rate)]))

# Count rates > 0 vs = 0
cat(sprintf("\nNE rate = 0 (stopped): %d\n", sum(ne_rows$ne_rate == 0, na.rm = TRUE)))
cat(sprintf("NE rate > 0: %d\n", sum(ne_rows$ne_rate > 0, na.rm = TRUE)))

# ---- 4. Convert ChartTime and aggregate hourly ----
ne_rows[, ChartTime_num := suppressWarnings(as.numeric(ChartTime))]
ne_valid <- ne_rows[!is.na(ChartTime_num) & !is.na(ne_rate) & ChartTime_num >= 0, ]
ne_valid[, hour := round(ChartTime_num)]
ne_valid <- ne_valid[hour >= 0 & hour <= 168]

cat(sprintf("\nNE records in 0-168h window: %d\n", nrow(ne_valid)))
cat(sprintf("Unique patients: %d\n", length(unique(ne_valid$INP_NO))))

# Hourly: take maximum NE rate within each hour
ne_hourly <- ne_valid[, .(
  ne_rate_max = max(ne_rate, na.rm = TRUE),
  ne_rate_mean = mean(ne_rate, na.rm = TRUE),
  n_ne_records = .N
), by = .(INP_NO, hour)]

cat(sprintf("Hourly NE records: %d\n", nrow(ne_hourly)))

# ---- 5. Patient-level NE summary (first 24h) ----
ne_24h <- ne_hourly[hour >= 0 & hour < 24, .(
  ne_24h_max = max(ne_rate_max, na.rm = TRUE),
  ne_24h_mean = mean(ne_rate_max, na.rm = TRUE),
  ne_24h_max_hour = hour[which.max(ne_rate_max)],
  n_ne_hours_24h = .N
), by = INP_NO]

# Also 168h
ne_168h <- ne_hourly[, .(
  ne_168h_max = max(ne_rate_max, na.rm = TRUE),
  n_ne_hours_168h = .N
), by = INP_NO]

# ---- 6. Save ----
fwrite(ne_hourly, file.path(OUT_DIR, "02_ne_hourly.csv"))
fwrite(ne_24h, file.path(OUT_DIR, "02_ne_24h_summary.csv"))
fwrite(ne_168h, file.path(OUT_DIR, "02_ne_168h_summary.csv"))

cat("\n========== Step 2 Complete ==========\n")
cat(sprintf("Patients with NE in 24h: %d\n", nrow(ne_24h)))
cat(sprintf("NE_24h_max (µg/min): mean=%.1f median=%.1f max=%.1f\n",
    mean(ne_24h$ne_24h_max), median(ne_24h$ne_24h_max), max(ne_24h$ne_24h_max)))
cat(sprintf("Saved hourly NE to: %s/02_ne_hourly.csv\n", OUT_DIR))
