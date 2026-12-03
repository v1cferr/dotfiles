# GridCraft: storytold's spreadsheet for .xlsx (Rust/egui), the OFFICIAL release binary.
# The shared builder and why the release binary: docs/notes/apps/craft-apps.md
{
  lib,
  mkCraftApp,
  vulkan-loader,
}:

mkCraftApp {
  pname = "gridcraft";
  description = "Spreadsheet for .xlsx written from scratch in pure Rust (official release binary)";
  source = lib.importJSON ./source.json;
  runtimeLibs = [ vulkan-loader ]; # wgpu asks for libvulkan before falling back to GL
}
