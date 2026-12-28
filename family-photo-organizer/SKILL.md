---
name: family-photo-organizer
description: >-
  Organizes new family photos and videos on Drive F: (F:\Family) using standardized
  deduplication, WeChat thumbnail cleanup, event date normalization, and year/month
  archiving rules. Use this skill whenever the user asks to organize, sort, clean up,
  or deduplicate new photos/videos on F:\ or inside F:\03_待整理中转池.
---

# Family Photo Organizer (F 盘家庭影像整理规范)

本技能固化了 **F 盘（`F:\`）家庭照片与视频库** 的标准整理规则。以后每次有新照片/手机导出文件放入 `F:\03_待整理中转池\`（或指定待整理目录）时，直接按本流程执行即可。

---

## 一、F 盘标准目录架构（不可破坏）

```text
F:\
├── 01_年度事件\<YYYY>\          # 按年份归拢的单次出游/活动，统一前缀 YYYY-MM-DD_事件名 或 YYYY-MM_事件名
├── 02_长期专题\                 # 跨年份/成套专题合集（如【NEVER FORGET】、成长的足迹、圣诞有个老爷爷、证件照等）
├── 03_按年月归档\<YYYY>\<YYYY-MM>\  # 无特定事件名的日常散落照片与视频，按拍摄/创建时间自动分拣
│   └── _非影像文件\             # 中转池里混入的文档/压缩包等非媒体文件
├── 03_待整理中转池\             # 新导入照片的唯一入口（整理完成后应保持为空）
├── 04_其他杂项\                 # 抖音短视频等非家庭影像
└── 99_待删隔离区\               # 去重移出的多余副本与还原日志（绝不直接永久删除）
```

---

## 二、核心整理规则（严格遵守）

### 规则 1：精确去重优先 + 隔离区安全兜底（绝不直接删除重复文件）
- 使用「精确文件大小 + 首/中/尾 64KB SHA-256（≤192KB 则全量哈希）」对新文件与全盘已有文件比对。
- **保留优先级（排在前面的优先保留，后面的重复副本移入 `F:\99_待删隔离区\`）**：
  1. `01_年度事件\`（最高优先）
  2. `02_长期专题\`（内部若冲突，优先保留 `【NEVER FORGET】` > 其他专题；`Alisa's Photo` > `Alisa's Work`）
  3. `03_按年月归档\`
  4. `03_待整理中转池\`（最低优先，重复的直接进隔离区）
  5. 同目录内部自重复：优先保留文件名不含 `(1)`/`（1）`/`副本`/`copy`、路径更浅更短、修改时间更早的原文件。
- **还原保障**：每次移入隔离区都必须写入 `restore_manifest.csv` 与 `一键还原.ps1`，保留原相对路径。**未经用户明确同意，严禁清空 `99_待删隔离区\`。**

### 规则 2：微信缩略图与系统缓存可直接删除
仅对以下**高确定性缩略图/缓存残渣**执行直接删除（删除前自动清除 `ReadOnly` 只读属性）：
- 微信 `Video\` 目录下 **32 位 MD5 命名的视频封面 `.jpg/.jpeg`**（如 `086e5e3a27b7ffce3ce9a7c0a170e446.jpg`）；
- 文件名含 `pic_thumb`、`_thumb.`，或扩展名为 `.thumbnail` 的缩略图；
- macOS 隐藏残渣 `._*`、Windows `Thumbs.db`，以及未完成/临时碎片 `.downloading`、`.emptyshow`、`.outside`、`.inside`。
- **严禁误删**：`mmexport*.jpg`、`微信图片_*.jpg` 等正常微信保存图片必须保留！

### 规则 3：文件夹日期规范化与「同日事件」自动识别
处理 `03_待整理中转池\` 中带名字的子文件夹时：
1. **名称已带日期的文件夹**：统一改为标准前缀 `YYYY-MM-DD_事件名`（或 `YYYY-MM_事件名`），移入 `F:\01_年度事件\<YYYY>\`（同名目录安全合并，文件名冲突自动加 `_2`/`_3` 后缀，绝不覆盖）。
2. **名称不带日期的文件夹**：检测文件夹内全部媒体文件的拍摄日期（优先 EXIF `DateTimeOriginal` → 文件名日期/Unix 毫秒时间戳 → `min(LastWriteTime, CreationTime)`）：
   - 若**全部照片为同一天**（`DistinctDays == 1`）**且年份 ≠ 2000**：自动补全 `YYYY-MM-DD_` 日期前缀，移入 `F:\01_年度事件\<YYYY>\`。
   - **2000 年豁免原则**：若照片日期为 **2000 年**（相机未校准时钟导致），**忽略该规则，不自动改名也不移入年度事件**。
   - **短期出游提醒**：若跨 2–4 天（如周末/小长假出游），在报告中列出请用户确认是否一并归入 `01_年度事件\`。
3. **其余多日命名相册**：保留原相册名，不打散，移入 `F:\02_长期专题\`（若需处理已有 `02_长期专题\` 的深层子目录，必须先只读扫描列出清单并保护成套体系如 `宝宝成长记录`、`Parent's Wedding`、`证件照`、`圣诞有个老爷爷` 等，**严禁未经确认拆散成套专题**）。

### 规则 4：无分类散落影像按拍摄/创建时间归档
对于中转池里无特定事件归属的散落导出文件（及 `DCIM / Camera / Pictures / WeiXin / Video` 里的散落文件）：
- 按日期提取优先级（`EXIF DateTimeOriginal` → 文件名 `YYYYMMDD` → 微信 13 位毫秒时间戳 → 父目录 `YYYY-MM` → `min(LastWriteTime, CreationTime)`）自动移入 **`F:\03_按年月归档\<YYYY>\<YYYY-MM>\`**；
- 无法识别有效日期（不在 1995–2027 之间）的放入 `F:\03_按年月归档\_未知日期\`；
- 非影像文档/压缩包放入 `F:\03_按年月归档\_非影像文件\`；
- 整理完毕后清理中转池内残留的空子目录。

---

## 三、标准执行流程（供 Agent 直接运行）

> **安全铁律**：每次执行前**必须先跑 `-DryRun` 预演模式**，向用户汇报预计清理/移动统计，确认无误（或用户明确要求直接执行）后再加 `-Execute` 执行。

### 第 1 步：只读预演（Dry-Run）
运行配套脚本 [organize_photos.ps1](./scripts/organize_photos.ps1)：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\organize_photos.ps1" -SourceDir "F:\03_待整理中转池" -LibraryRoot "F:\"
```

脚本会只读输出：
- 与全盘已有库精确重复的文件数与体积；
- 识别出的微信缩略图与缓存垃圾数量；
- 检测到的带日期事件目录、同一天无日期目录（自动排除 2000 年）、2–4 天短期出游提示、多日专题相册；
- 预计按年月归档的散落影像数量与年份分布。

### 第 2 步：正式执行（加 `-Execute`）
确认预演报告后，执行正式整理：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\organize_photos.ps1" -SourceDir "F:\03_待整理中转池" -LibraryRoot "F:\" -Execute
```

### 第 3 步：结果校验与可选后续
1. 核对脚本输出的错误数应为 `0`，并确认 `F:\03_待整理中转池\` 已清空；
2. 告知用户本次生成的还原清单路径（位于 `F:\99_待删隔离区\run_YYYYMMDD_HHMMSS_manifest.csv`）；
3. 提醒用户：
   - 如需清理连拍/微信压缩版**视觉相似照片**，可用 **Czkawka** 图形化人工核对（扫描时排除 `99_待删隔离区`）；
   - 抽查无误后再决定是否清空 `F:\99_待删隔离区\` 释放空间，并定期冷备份到移动硬盘。
