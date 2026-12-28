---
name: pdf-white-background
description: Remove colored or gray page backgrounds from PDF files and turn them pure white for ink-saving printing while preserving vector text sharpness and colored graphics. Use whenever the user asks to make a PDF background white, remove PDF gray/colored background, save ink for printing a PDF, or says "PDF去底色", "PDF背景变白", "打印省墨", or "去掉PDF灰底".
---

# pdf-white-background

Convert PDF page backgrounds (such as light gray, beige, or tinted magazine/document backdrops) to pure white for ink-saving printing, preserving original text sharpness, selectability, and colored illustrations.

## When to Use

- The user uploads a PDF and asks to change its background to white or remove gray/tinted backgrounds for printing.
- The user mentions "PDF去底色", "背景变白", "打印省墨", "去掉灰底", or "保留文字和图画颜色".

## Steps

1. **Never Use Image Generation Tools**
   
   - Do not invoke AI image generation or editing tools for PDF background removal. AI image models distort text, alter charts, and drop pages. Always use Python scripts (`pypdf`, `pypdfium2`, `numpy`, `PIL`).

2. **Inspect Page Structure and Sample Background Color**
   
   - Open the PDF with `pypdfium2`, render each page at `scale=1`, and sample margin/corner pixels to identify the background RGB color (and confirm whether the background is uniform).
   - Inspect the raw PDF content stream with `pypdf` (`page.get_contents().get_data()`) to check if the page uses vector text and vector background fills.

3. **Method A (Preferred): Lossless Vector Stream Replacement**
   
   - Use this method whenever the PDF contains vector text and vector background rectangles. Modifying the content stream directly keeps all fonts 100% crisp, selectable, and lossless.
   - Locate the background fill color operator in the page content stream (typically `r g b rg` for RGB, `c m y k k` for CMYK, or `g g` for grayscale) that matches the sampled background color and is used to fill full-page or large background rectangles (`re f`).
   - Replace only that exact background fill color command with pure white (`1.000 1.000 1.000 rg`, `0 0 0 0 k`, or `1 g`) across all pages (and check referenced Form XObjects if the background persists).
   - Write the modified streams back via `pypdf.PdfWriter` and save the output PDF in the current working directory.

4. **Method B (Fallback): High-Resolution Pixel Replacement for Scanned PDFs**
   
   - Use this fallback only if the PDF pages are scanned images (no vector background fill commands) or if vector replacement cannot isolate the background.
   - Render pages one by one using `pypdfium2` at `scale=2` (or higher if memory permits for short documents).
   - Build a tight pixel mask targeting the sampled background color (for neutral gray backgrounds, filter by low chroma and high brightness, e.g., `chroma <= 8` and `min_c >= target_min`) so colored charts, highlights, and dark text remain untouched.
   - Replace masked pixels with `[255, 255, 255]` and save all pages back into a multi-page PDF at matching DPI (`resolution=72.0 * scale`) to preserve original page dimensions.

5. **Verify Output Before Delivering**
   
   - Render the generated PDF with `pypdfium2` at `scale=1` and check corner/margin RGB values to confirm they are `[255, 255, 255]`.
   - Confirm the output page count matches the input PDF and export the file from the current working directory using a clean relative filename (for example, `output_white_bg.pdf`).

## Gotchas

- **Blurry text from unnecessary rasterization**: Always inspect the PDF content stream with `pypdf` first. Rasterizing a vector magazine or textbook PDF degrades small text noticeably compared to editing the vector fill command.
- **Accidentally erasing colored charts or pastel fills**: When using the pixel-replacement fallback, always include a chroma (saturation) threshold so light pink, light green, or light blue chart regions are not turned white.
- **Memory limits on multi-page PDFs**: Process and close each `pypdfium2` page bitmap one at a time, and keep `scale <= 2` when rendering multi-page documents.
