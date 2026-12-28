---
name: exam-paper-organizer
description: Recognize exam or math problems from one or more uploaded photos and aggregate them into a single printable HTML page with SVG diagrams, Grade 8 (初二) solutions, exam-only mode, and one-click Microsoft Word (.doc) export with native OMML equations. Use whenever the user says "整理试卷", "整理错题", or uploads problem photos to compile or append to a printable test paper or study sheet.
---

# exam-paper-organizer

Recognize math or exam problems from one or multiple uploaded photos and compile all of them into a single self-contained HTML page with accurate vector diagrams, Grade 8 (初二) level solutions, print-safe rendering, and one-click Word export with native editable equations.

## When to Use

- The user says "整理试卷" or "整理错题" (with or without additional instructions).
- The user uploads one or more photos of math or exam problems to be digitized, solved, printed, exported to Word, or appended to an existing compiled sheet.

## Steps

1. **Recognize and Aggregate All Problems**
   - Inspect every uploaded image and transcribe all problem statements, sub-questions, and mathematical expressions accurately.
   - Ignore handwritten student scribbles or draft markings unless the user asks to review them.
   - Aggregate all recognized problems from all uploaded images into **one single HTML file** in sequential order. If the user appends additional photos in a follow-up turn, merge them into the same unified HTML file with continuous numbering.

2. **Write Curriculum-Appropriate Solutions (初二 / 人教版)**
   - Default to Grade 8 (初二) People's Education Press (人教版) math knowledge.
   - Use learned methods such as 全等三角形 (SSS/SAS/ASA/AAS/HL), 等腰三角形 (三线合一), 轴对称, and 平行线性质.
   - Avoid unlearned Grade 9 concepts (such as 相似三角形, 锐角三角函数, or 圆的性质) unless the user explicitly requests them.
   - When a problem has multiple clean approaches, include alternative methods (一题多解) for deeper understanding.

3. **Draw Accurate Inline SVG Diagrams & Vector Math Formulas**
   - Recreate every original geometry figure from the photos as a crisp, properly proportioned inline SVG with clear vertex labels, right-angle markers, and figure captions.
   - For geometry solutions that require auxiliary lines, draw dedicated auxiliary-line SVG diagrams using dashed colored lines (for example, red or blue dashed lines) to distinguish constructions from original segments.
   - **No CSS Flex for Fractions or Radicals**: Never use CSS flexbox/HTML stacked spans to render fractions (e.g., $\frac{6}{2x+1}$) or nested radicals (e.g., $\sqrt{\frac{1}{x+2}}$). Always render fractions and radicals as crisp inline SVGs in the web view so radical bars never misalign and layouts never collapse.

4. **Build Dual-Mode Interactive HTML (A4 Layout)**
   - Include a top control bar (hidden during printing via `@media print`) with four buttons:
     - **打印当前页面**: Triggers `window.print()`.
     - **切换试卷模式 / 完整解析模式**: Toggles a CSS class on the document body.
     - **另存为 Word (含解析)**: Exports the full version (all problems, solutions, original diagrams, and auxiliary-line diagrams) as a `.doc` file.
     - **一键保存为试卷**: Exports the clean exam version (original problem statements, original diagrams, and blank answer areas only; no solutions or auxiliary-line diagrams) as a `.doc` file.
   - In **试卷模式 (Exam Mode)**, hide all solution sections and auxiliary-line diagrams, and reveal clean answer blank areas for each problem.
   - In **完整解析模式 (Solution Mode)**, display all original problems, original diagrams, full proofs/solutions, and auxiliary-line diagrams.

5. **Ensure Print-Safe Diagrams & Formulas (SVG + 3x PNG Fallback)**
   - On page load, automatically render every inline SVG (both geometry figures and inline formula SVGs) onto an offscreen HTML5 Canvas at 3x resolution and populate a paired `<img class="print-fallback">` element with the resulting PNG data URL.
   - Inside `@media print`, hide inline `<svg>` elements and display their `.print-fallback` PNG images instead so browsers never drop vector graphics when printing or saving as PDF.
   - Apply `break-inside: avoid` to diagram containers and problem cards so figures do not split across page breaks.
   - Ensure print output strictly respects the active mode: Exam Mode prints only original diagrams and answer blanks; Solution Mode prints all original and auxiliary-line diagrams with full solutions.

6. **Implement High-Resolution Word (.doc) Export with Native OMML Equations**
   - Generate Word-compatible HTML wrapped with standard Word and OMML XML namespaces (`xmlns:w="urn:schemas-microsoft-com:office:word"` and `xmlns:m="http://schemas.openxmlformats.org/officeDocument/2004/12/omml"`) and trigger a `.doc` Blob download.
   - **Native Word Equations (OMML)**: During `.doc` export, automatically replace all math formula nodes (fractions, radicals, exponents, etc.) with Microsoft Word native OMML wrapped in conditional comments, keeping the 3x PNG fallback. This ensures formulas open in Microsoft Word as native editable Equation Editor objects (supporting Unicode/LaTeX editing) with proper baseline alignment.
   - Embed the 3x Canvas-rendered PNG data URLs directly for all geometry diagrams so figures render sharply in Microsoft Word.

## Gotchas

- **Collapsed fractions or misaligned radicals**: Never use CSS `flex` or inline-block stacking for fractions/radicals—Word strips flex layouts and merges numerator/denominator text (e.g., turning $\frac{6}{2x+1}$ into `62x+1`). Always use inline SVG for web/print and native OMML (`<m:oMath>`) for Word export.
- **Missing diagrams when printing**: Never rely solely on raw inline `<svg>` for `@media print`. Always pre-render to 3x PNG `<img>` fallbacks and swap them in print CSS.
- **Over-level math proofs**: Double-check every geometric proof to ensure no Grade 9 theorems (especially 相似三角形) slip in.
- **Multi-image ordering**: When multiple photos are uploaded at once or appended later, keep all problems in one unified HTML file rather than generating separate files per photo.
- **Clean exam export**: Verify that "一键保存为试卷" strips out all solution blocks and auxiliary-line figures completely while retaining every original figure and sufficient writing space.
