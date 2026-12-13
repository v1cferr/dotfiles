# context-sync

`modules/home/services/context-sync.nix`, plus one timer in `modules/nixos/services/hermes/`. It
keeps the context repository current without me: an export that lands is registered, imported and
classified, and I am told when a provider goes stale. The design is the context repo's
(`docs/decisions/0016-continuous-synchronization.md`); this note covers how this machine runs it.
Written on 13/12/2026 and built, not yet switched.

## What runs

| Unit                              | When                    | What it does                                                 |
| --------------------------------- | ----------------------- | ------------------------------------------------------------ |
| `context-sync` (user)             | a file lands, and daily | `context acquire`, then `context classify` for what is new   |
| `context-takeout` (user)          | daily                   | copies new `takeout-*` archives from Drive into the incoming |
| `context-status` (user)           | daily                   | pushes one line through `notify` when something needs me     |
| `hermes-sessions-export` (system) | daily, as `hermes`      | dumps every Hermes session into `/var/lib/hermes-exports`    |

`context-sync` reads `~/context-incoming` and, when Hermes is on, `/var/lib/hermes-exports`; a
path unit on both wakes it. Every timer is `Persistent`, so a powered-off day is caught up.

## What it never does

- **It never reviews.** The local model proposes a scope; accepting it is `just review` in the
  repo, by me. Facts are extracted only from what I reviewed.
- **It never calls a remote model.** `classify` talks to llama-swap on loopback and refuses any
  other address in its own code.
- **It never deletes at a provider.** `context-takeout` copies from Drive and keeps a list of the
  names it already took (`~/.local/state/context/sync/takeout-seen`), so an archive is copied once.
- **It never requests an export.** Asking ChatGPT or Microsoft for one is a click in their page,
  and that is the context repo's `provider-export` skill, not a unit here.

## The push says counts, nothing else

`context status` prints provider names, dates and counts, never a title or a line of text, so the
ntfy message cannot leak a conversation.

## Where an export has to land

`~/context-incoming` (0700). Google's recurring Takeout reaches it through `context-takeout`, if
Takeout is set to deliver to Drive. A ChatGPT or Copilot download reaches it when the browser
saves there, which is what the export browser profile (`just export-browser`) should be set to.
