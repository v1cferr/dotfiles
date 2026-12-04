# Spellcheck: English and Brazilian Portuguese in every app

The conversation is in pt-BR and the code is in en-US, so every text box has to accept both at
once. There is no global switch on Linux: each app family has its own engine and reads its
languages from its own place. So there is ONE list, `my.spellcheck.languages` in
`modules/nixos/desktop/spellcheck.nix` (BCP 47 tags, rule 11), and one layer per family reads it.

**The ORDER is a decision** (03/12/2026): pt-BR first, en-US second. Documents are written in
pt-BR by default and English is the secondary language, while every app's INTERFACE stays in
en-US, so error messages and menus are searchable on the web. Where a layer has a "default
language" (WordCraft's new documents), it takes the first entry.

## Before (measured 03/11/2026)

`spellcheck.dictionaries` in each Chromium/Electron `Preferences`:

| App           | Languages                                     |
| ------------- | --------------------------------------------- |
| Obsidian      | `en-US`, `pt-BR` (picked in its own settings) |
| Discord       | `en-US`                                       |
| Google Chrome | `en-US`                                       |

`/run/current-system/sw/share/hunspell` existed and was EMPTY: no system app had a dictionary.

## The layers

| Layer                                | Apps                                          | Where                                                          |
| ------------------------------------ | --------------------------------------------- | -------------------------------------------------------------- |
| hunspell dictionaries plus `DICPATH` | GTK (gspell, libspelling), Qt (Sonnet), Gecko | `modules/nixos/desktop/spellcheck.nix`                         |
| `*_DICTIONARIES` to the same dicts   | WordCraft, DeckCraft                          | `modules/nixos/desktop/spellcheck.nix`                         |
| `spellchecker.dictionary` pref       | Zen, LibreWolf                                | `modules/home/apps/zen.nix`, `modules/home/apps/librewolf.nix` |
| managed policy `SpellcheckLanguage`  | Google Chrome (every channel)                 | `modules/nixos/desktop/spellcheck.nix`                         |
| `cSpell.language`                    | VS Code                                       | `modules/home/apps/vscode/settings.json`                       |

### hunspell dictionaries

`hunspellDicts.<lang>` for each language, in `environment.systemPackages`, so they land in
`/run/current-system/sw/share/hunspell`; `DICPATH` points there. Enchant (behind GTK's gspell and
libspelling) and Gecko both honor `DICPATH`. No `enchant.ordering` is declared: the default one
already falls through to hunspell/nuspell for every language we use.

**The Craft apps ignore `DICPATH`.** WordCraft and DeckCraft search their own
`WORDCRAFT_DICTIONARIES`/`DECKCRAFT_DICTIONARIES` and then FHS paths (`/usr/share/hunspell`,
LibreOffice's extensions), which do not exist on NixOS, so both variables point at the same folder
(read from the binaries' strings, 03/12/2026). GridCraft names no dictionary variable.

Check: `enchant-lsmod-2 -list-dicts` lists `en_US` and `pt_BR`.

### Gecko (Zen, LibreWolf)

`spellchecker.dictionary` takes a comma-separated list (`pt-BR,en-US`) since Firefox 98, and the
dictionaries themselves come from `DICPATH`. Zen gets it as a `Preferences` policy (the same
`extraPolicies` block as the start page), LibreWolf as a `defaultPref` in `extraPrefs`. Both are
DEFAULTS and not locked: the context menu can still toggle a language for the session.

A page that declares its own `lang` wins over the pref: Gecko checks that page in its language
only. That is upstream behavior, not something a pref changes.

### Chrome (managed policy)

`programs.chromium` only writes policy JSON (`/etc/opt/chrome/policies/managed/extra.json`, read
by every Chrome channel, dev included) and installs no browser. `SpellcheckLanguage` LOCKS the
list, so a click in Settings cannot drop a language. Check: `chrome://policy`.

Electron apps are Chromium inside, but they do NOT read this policy. Discord and Obsidian keep
their own list: pick the languages in Discord's text box context menu and in Obsidian's settings.

Until 08/11/2026 a seed layer wrote the list into the `Preferences` of Electron apps with no
language setting. Its one consumer was the ChatGPT desktop app, which left the repo that day
([chatgpt](../apps/chatgpt.md)); the web app runs in Zen and gets the Gecko layer above.

### VS Code

VS Code has no spellchecker of its own: it is the Code Spell Checker extension, and pt-BR is a
second extension with the dictionary. Extensions come from Settings Sync, not from Nix, so only
`cSpell.language` is versioned. Install once (Sync carries them to the other machines):
`streetsidesoftware.code-spell-checker` and
`streetsidesoftware.code-spell-checker-portuguese-brazilian`.

## Left by hand

| App        | Why                                                     | Where to pick the languages            |
| ---------- | ------------------------------------------------------- | -------------------------------------- |
| Discord    | rewrites `Preferences` from its own settings (measured) | right click in the text box            |
| Obsidian   | same, and it already has both                           | Settings, Editor, Spellcheck languages |
| Telegram   | settings live in `tdata`, binary state (rule 6)         | Settings, Advanced, Spell checker      |
