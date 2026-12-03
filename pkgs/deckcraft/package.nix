# DeckCraft: storytold's presentation editor for .pptx (Rust/egui), the OFFICIAL release binary.
# The shared builder and why the release binary: docs/notes/apps/craft-apps.md
{
  lib,
  mkCraftApp,
  vulkan-loader,
  alsa-lib,
}:

mkCraftApp {
  pname = "deckcraft";
  description = "Presentation editor for .pptx written from scratch in pure Rust (official release binary)";
  source = lib.importJSON ./source.json;
  runtimeLibs = [ vulkan-loader ]; # wgpu asks for libvulkan before falling back to GL
  extraBuildInputs = [ alsa-lib ]; # libasound.so.2 is NEEDED by the binary itself
}
