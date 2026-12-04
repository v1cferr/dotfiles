# OFFICE: storytold's Craft apps, one per format family, native Rust with OOXML as their own format.
# Why they replaced OnlyOffice, and the types left without a default: docs/notes/apps/craft-apps.md
{
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  inherit (pkgs) jq writeText;

  # The ONLY key Nix owns in WordCraft's ui.json: new documents in the FIRST spellcheck language
  # (pt-BR). detectLanguage stays on, so English text still gets en-US, the second one.
  want.editing.defaultLanguage = builtins.head osConfig.my.spellcheck.languages;
  wantJson = builtins.toJSON want;
  seed = writeText "wordcraft-ui.json" wantJson; # WordCraft fills in every other key on its start

  # The apps' .desktop files, used only in the associations below.
  app = {
    word = "ai.storyteller.wordcraft.desktop";
    grid = "ai.storyteller.gridcraft.desktop";
    deck = "ai.storyteller.deckcraft.desktop";
  };
in
{
  home.packages = with pkgs; [
    wordcraft # documents (.docx), the vendored release binary, pkgs/wordcraft
    gridcraft # spreadsheets (.xlsx), pkgs/gridcraft
    deckcraft # presentations (.pptx), pkgs/deckcraft
  ];

  # It merges with media.nix and xdg.nix into a single mimeapps.list. ONLY the types each app's
  # .desktop declares: csv/markdown/html stay with xdg.nix, .xls and .odp have no default.
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      # ── WordCraft ──
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document" = app.word; # .docx
      "application/vnd.openxmlformats-officedocument.wordprocessingml.template" = app.word; # .dotx
      "application/vnd.ms-word.document.macroEnabled.12" = app.word; # .docm
      "application/vnd.ms-word.template.macroEnabled.12" = app.word; # .dotm
      "application/msword" = app.word; # .doc (import)
      "application/msword-template" = app.word; # .dot
      "application/vnd.oasis.opendocument.text" = app.word; # .odt
      "application/rtf" = app.word; # .rtf
      # ── GridCraft ──
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" = app.grid; # .xlsx
      "application/vnd.ms-excel.sheet.macroEnabled.12" = app.grid; # .xlsm
      "application/vnd.ms-excel.sheet.binary.macroEnabled.12" = app.grid; # .xlsb (values only)
      "application/vnd.oasis.opendocument.spreadsheet" = app.grid; # .ods (values only)
      # ── DeckCraft ──
      "application/vnd.openxmlformats-officedocument.presentationml.presentation" = app.deck; # .pptx
      "application/vnd.openxmlformats-officedocument.presentationml.template" = app.deck; # .potx
      "application/vnd.openxmlformats-officedocument.presentationml.slideshow" = app.deck; # .ppsx
      "application/vnd.ms-powerpoint" = app.deck; # .ppt (import)
    };
  };

  # A merge, not a file: WordCraft rewrites ui.json at runtime (rule 14). Same shape as
  # youtube-music.nix: idempotent, and a file it cannot parse is left alone with a warning.
  home.activation.wordcraftDefaultLanguage = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    cfg="''${XDG_CONFIG_HOME:-$HOME/.config}/wordcraft/ui.json"
    if [ ! -e "$cfg" ]; then
      run install -Dm644 ${seed} "$cfg"
    elif ! ${lib.getExe jq} -e --argjson want '${wantJson}' '. * $want == .' "$cfg" >/dev/null 2>&1; then
      if merged=$(${lib.getExe jq} --argjson want '${wantJson}' '. * $want' "$cfg" 2>/dev/null); then
        run install -m644 /dev/stdin "$cfg" <<<"$merged"
      else
        warnEcho "WordCraft: $cfg is not valid JSON, left as is (new documents stay in its own default)"
      fi
    fi
  '';
}
