# pins-check

Modules: [`tools/pins-check/pins_check.py`](../../../tools/pins-check/pins_check.py),
[`tools/pins-check/package.nix`](../../../tools/pins-check/package.nix),
[`.github/workflows/pins.yml`](../../../.github/workflows/pins.yml)

Once a day, after the nightly: is every URL the bumps pinned still at its origin, and has any bump
been failing for three nights?

## Why

From 10/12/2026 to 24/12/2026 the Horizon launcher's bump failed every night, and its pinned URL
went 404 at some point in between ([horizon](../apps/horizon.md)). The nightly stayed green all
along: a failed bump is only a warning there, and the R2 cache ([nix-cache](nix-cache.md)) still
held the build, so nobody asked the origin. A push whose runner did not have the build was what
failed. The [outdated](outdated.md) report did list the bump, but a row is only seen by whoever
reads it.

## What raises the alarm

| Finding                                    | Alarm                                           |
| ------------------------------------------ | ----------------------------------------------- |
| 404 or 410, and again a minute later       | the same night                                  |
| A timeout, a 5xx, a 403, a 429, a web page | only for the same URL, three nights in a row    |
| `bump failed` in the outdated report       | only three nights in a row, on the same version |
| No outdated report in 7 days               | yes, or the row above would go blind            |

Several runs in one day count as one night. A bump whose package changed on `main` after the last
report is left for the next nightly to judge, so a fix does not ring once more. "Behind, on a
different version each night" is upstream releasing between the bump and the report, not a failure.

The alarm is a red run (GitHub's email) plus an ntfy push, the path the canary uses
([flake](flake.md)), and it repeats daily until the pin is fixed.

## Design

- **Its own workflow, not a last step of `cache.yml`.** `upgrade` reads whether `cache.yml` passed
  to say if the last lock was applied ([`zsh.nix`](../../../modules/home/shell/zsh.nix)), so a red
  step after the push would make it say something false. Apart, it also cannot stop the lock, the
  push or another bump, and it runs on a read-only token instead of the nightly's `contents: write`.
- **No new state.** The streaks come from artifacts: the `outdated` one the nightly already keeps
  for 30 days, and a `pins` one with the URLs that gave no clear answer. Only artifacts of `main`
  count, since a fork's pull request could upload one with the same name.
- **An issue updated in place** (the holiday sources' pattern) was the alternative. It needs
  `issues: write` and code to close it, for what the red run and the push already say.
- **The request is the one a fetch would send**, closed before the body, with a User-Agent that
  names no repo and no person. A `Range` header would save nothing and lies: forgecdn's redirector
  answers 404 to one, and the first version called 52 live add-ons dead (24/12/2026).
- The runner's `python3` runs the script, so no Nix is installed there. `nix run .#pins-check` is
  the same script, and building it runs the lint, the types and the tests in the gate.

## What it does not see

- Pins written by hand in a `.nix` (`azure-mcp`, `python-validity`, the themes, the models on
  Hugging Face, the `fetchFromGitHub` ones): only `source.json` and `sources.json` are read. All of
  them answered on 24/12/2026.
- A URL that answers with OTHER bytes. That needs the whole download, and `curseforge` is a pointer
  that changes on purpose ([curseforge](../apps/curseforge.md)).
- A CurseForge add-on whose bump fails: the report step has no API key, so `wow-addons` counts
  those as `not checked` instead of failed. Their URLs are checked here like the others.
