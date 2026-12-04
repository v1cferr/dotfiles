# CHROME POLICY: machine-wide keys no other module owns. Merged into the same
# /etc/opt/chrome/policies JSON as spellcheck.nix and web-apps.nix. Why: docs/notes/boot-and-storage/disk-hygiene.md
_:

{
  # 1 = do not download the on-device Gemini Nano model. It sat at 4 GiB in
  # ~/.config/google-chrome/OptGuideOnDeviceModel (04/12/2026) and Chrome 147+ fetches it again
  # whenever the key is unset. Check with chrome://on-device-internals.
  programs.chromium.extraOpts.GenAILocalFoundationalModelSettings = 1;
}
