# ZFPH-BPRI：自贡四院ICU数据库血压反应指数（BPRI）计算流水线

## 概述

本仓库实现了在 ZFPH（自贡市第四人民医院）重症数据库上计算 BPRI（Blood Pressure Response Index，血压反应指数）的完整流水线。

**BPRI 定义**：BPRI = MAP / VIS，其中 VIS 为血管活性-正性肌力评分（Vasoactive-Inotropic Score）。BPRI < 7 定义为血管麻痹（vasoplegia），与 Chen et al.（2024）在 eBioMedicine 提出的阈值一致。

## 数据来源

- **数据库**：自贡市第四人民医院感染患者重症数据库（Critical care database comprising patients with infection at Zigong Fourth Peoples Hospital）
- **原始路径**：`/Volumes/Elements/zfph_infect-1.1/DataTables/`
- **数据表**：dtNursingChart.csv（护理记录）、dtLab.csv（检验）、dtDrugs.csv（药物）、dtBaseline.csv（基线）、dtOutCome.csv（结局）、dtICD.csv（诊断编码）

## 流水线（3步）

### Step 1：MAP 计算（`01_calculate_map.R`）

- 从 `dtNursingChart.csv` 提取收缩压（SBP）和舒张压（DBP）
- 计算 MAP = DBP + (SBP − DBP) / 3
- 按小时聚合，输出逐小时 MAP、24h 最小值/均值、168h 最小值/均值
- 结果：**1,764 例患者，8,140 条小时记录**

### Step 2：去甲肾上腺素输注速率提取（`02_extract_ne_rates.R`）

- 从 NURSING_DESC 自由文本中经 NLP（正则表达式）提取去甲肾上腺素输注速率
- 支持三种中文护理记录格式：
  - `去甲肾上腺素组以 X ml/h 泵入` → 换算为 µg/min（× 2000/60）
  - `去甲肾上腺素... X ug/min` → 直接使用
  - `去甲肾上腺素... X ug/kg.min` → 假设体重 70kg 换算
- 识别"暂停/停止"关键词 → 速率归零
- **提取成功率：99.3%**（68,888/69,366 条）
- 结果：**532 例患者接受去甲肾上腺素治疗**

### Step 3：BPRI 计算与数据合并（`03_calculate_bpri.R`）

- **BPRI 近似值**：`BPRI_24h = MAP_24h_min / (NE_24h_max + 1)`
  - +1 避免零除（无血管活性药时）
  - 无NE患者 BPRI = MAP（代表无需血管活性药支持时的血压）
- 从 `dtLab.csv` 合并以下指标：
  - **TyG 指数** = ln(甘油三酯 × 血糖 / 2) — 胰岛素抵抗替代指标
  - **乳酸**（24h 最大值）
  - **白蛋白**（用于 GAR 计算）
  - **HDL**（用于 TG/HDL-C 计算）
- 从 `dtOutCome.csv` 合并死亡结局
- 筛选成人（≥18 岁）
- 结果：**1,736 例成人，1,070 例可计算 TyG，23 列**

## 关键输出变量

| 变量 | 说明 |
|----------|------|
| INP_NO | 住院号 |
| PATIENT_ID | 患者唯一编号 |
| bpri_24h | 入 ICU 24h 内 BPRI（MAP_24h_min / (NE_max + 1)） |
| bpri_168h | 入 ICU 168h 内 BPRI |
| map_24h_min | 24h 内最低小时 MAP（mmHg） |
| ne_24h_max | 24h 内最大 NE 速率（µg/min） |
| tyg | TyG 指数 = ln(TG × Glu / 2) |
| tg_first | 甘油三酯（mg/dL） |
| glu_first | 血糖（mg/dL） |
| alb_first | 白蛋白（g/L） |
| hdl_first | HDL（mg/dL） |
| death | 院内死亡（0/1） |
| age | 年龄 |
| sex | 性别 |
| lac_max_24h | 24h 内最高乳酸（mmol/L） |

## 队列特征

| 指标 | 数值 |
|----------|-------|
| 成人患者 | 1,736 |
| 有 TyG 数据 | 1,070（61.6%） |
| 血管麻痹（BPRI < 7） | 29.0% |
| 院内死亡 | 43.3% |
| NE 使用者 | 29.1% |

## 已知局限

1. **单药 VIS**：仅去甲肾上腺素纳入计算（缺乏多巴酚丁胺、肾上腺素等药物的联合提取），VIS 不等于标准定义
2. **无体重校正**：ZFPH 数据库无结构化的体重/身高字段，输注速率未按体重校正
3. **BPRI 为近似值**：`BPRI_approx` 不能与 MIMIC/eICU 的标准 VIS-BPRI 直接横向比较，方向可比但量级不同
4. **队列偏倚**：数据库仅纳入感染患者（均有感染 ICD 编码），非全 ICU 人群
5. **ChartTime 异常值**：部分 ChartTime 存在负值或极值，分析中已过滤 `ChartTime ≥ 0`

## 输出文件

`outputs/cache/zfph_bpri/zfph_bpri_complete.csv` — 23 列，约 1,700 例患者

## 许可证

PhysioNet 数据使用协议（ credentialed data ），代码采用 MIT 许可证。
