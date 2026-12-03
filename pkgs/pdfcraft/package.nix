# PdfCraft: storytold's PDF reader and editor (Rust/egui), the OFFICIAL release binary.
# Why it replaced Papers, and the OCR models it has to find: docs/notes/apps/craft-apps.md
{
  lib,
  mkCraftApp,
  libxrender,
}:

mkCraftApp {
  pname = "pdfcraft";
  description = "PDF reader and editor written from scratch in pure Rust (official release binary)";
  source = lib.importJSON ./source.json;
  # share/pdfcraft/models (the OCR) is found as ../share/pdfcraft/models from the binary,
  # which the wrapper keeps in $out/bin.
  runtimeLibs = [ libxrender ];
}
