# Task: Replace the `_Projects/Icarus` path match in `scripts/icarus.sh`

## Context
- Why this change is needed: `scripts/icarus.sh:34,40` decides dev vs prod by
  regex-matching `_Projects/Icarus`, the path of the Mac's Dropbox checkout.
  Any clone anywhere else (e.g. `~/workplace/Icarus` on the Pi) is
  misdetected as prod.
- Links (PR/issue/ticket): none (conversational request).
- Status: **complete and verified, uncommitted.** The user commits and
  publishes. Approved design: the git check plus `prod_install_dirs`, with
  every prod install at `~/.icarus`. The user then moved the
  `cwd_repo_root` assignment up next to `prod_install_dirs` (no logic
  change; re-verified).

## Discovery (done)
- The two exported vars answer two different questions:
  - `IS_ICARUS_DEV`: is the *running install* (`project_root_dir_abs`) a
    dev checkout?
  - `ICARUS_ENV`: is the *cwd* inside an Icarus dev checkout?
- Consumers: the guards at `icarus.sh:49` (prod icarus inside a dev tree),
  `:56` (`--update`) and `:83` (runtime auto-bootstrap), and
  `builder.sh:574` (`run_char_replacement` skips itself when
  `ICARUS_ENV == dev`). Nothing in Python reads either var.
- `~/.icarus` is already the managed-install convention: `base.sh:112`
  (`this_cli_fullpath`, the update LaunchAgent's target),
  `auth_init.sh:135` (remote hosts) and `cli_version.py:67`.
- **Bug 1 (reproduced):** with `ICARUS_ENV=prod` in a dev tree, the
  `whitespaces` hook rewrites `builder.sh:597,603` from `s/<U+202F>/ /g` to
  `s/ / /g`, so the narrow-NBSP fixer becomes a no-op. This is live on the
  Pi today for `format` / `release` in `~/workplace/Icarus`.
- **Bug 2 (reproduced, also on the Mac):** `:56` and `:83` check the cwd,
  but `--update` resets `project_root_dir_abs`. A dev checkout's
  `--update`, run from outside its own tree, does
  `git reset --hard origin/HEAD` on that dev checkout.

## Proposed approach
- `IS_ICARUS_DEV=false` only when `project_root_dir_abs` equals
  `realpath ~/.icarus`.
- `ICARUS_ENV=dev` when walking up from `pwd -P` finds `scripts/icarus.sh`
  (the same signature the C launcher checks) at a root other than
  `~/.icarus`.
- `:56` and `:83` switch to `IS_ICARUS_DEV == true`. `:49` is unchanged.
  The exported names and values are unchanged, so `builder.sh:574` needs
  no edit.
- **Simpler equivalent (the user's rule plus one condition):** replace the
  walk-up loop with
  `cwd_repo_root="$(git rev-parse --show-toplevel)"`, giving
  `ICARUS_ENV=dev` iff `${cwd_repo_root}/scripts/icarus.sh` exists and
  `cwd_repo_root != ~/.icarus`. It matches the walk-up on all 14
  scenarios. Cost: a git dependency (icarus already needs git) and one
  fork.
- **Prod list (user request):** use `prod_install_dirs=("${HOME}/.icarus")`
  plus an `is_prod_install()` helper. Both checks use it, so adding a prod
  location is a one-line change. The name follows the file's convention:
  lowercase for script-local vars, uppercase only for the exported ones
  (the user suggested `PROD_ENV`). The list only drives classification:
  the update agent (`base.sh:112`), `auth_init.sh:135` and
  `cli_version.py:67` still hardcode `~/.icarus`.
- **Must stay bash 3.2-safe:** both launchers exec `/bin/bash`, which is
  3.2.57 on macOS. Not yet run under 3.2.

## TODO
- [x] Decision: approach approved (the git check plus `prod_install_dirs`;
      every prod install is at `~/.icarus`)
- [x] Implement: detection block, now `scripts/icarus.sh:32-65`
      (`prod_install_dirs` at `:36`, `is_prod_install()` at `:39`)
- [x] Implement: the `--update` and runtime guards (now `:75` and `:102`)
      check `IS_ICARUS_DEV`
- [x] Verification: `bash -n`, `shfmt -d` clean, then the harness matrix
      against the real file
- [x] Verification: real layout. Trace `ICARUS_ENV` / `IS_ICARUS_DEV` from
      inside the clone, outside it and inside `~/.icarus`, and check the
      `--update` refusal with stubbed git and bash as a safety net
- [x] Verification: the harness under bash 3.2.57 (macOS `/bin/bash`)
- [x] Verification: `./bin/icarus builder release` *after* the fix (run
      once the user closed vim): all 15 hooks PASS on the second run, and
      `builder.sh` kept 2× U+202F after both runs
- [x] Cleanup: restored the 7 files that only tool-version churn changed
      (see Verification Results). Scratch clones, the harness and the bash
      3.2 build stay in the session scratchpad, which is cleared
      automatically. Memory entry written.

## Blocked
- None. Sign-off received 2026-12-11.

## Decisions / Notes
- Rejected: an env-var opt-in such as `ICARUS_ENV=dev` via direnv or rc
  files. It fails open, so a shell without it treats a dev clone as prod.
- Rejected: a per-clone marker (gitignored file or `git config --local`).
  It needs a manual step on every clone, and the fail-safe variant also
  needs every existing install migrated.
- Not proposing a dirty-tree check before `reset --hard`. Throwing away
  local edits on managed installs is intended (build-host hand edits).
- Rollout caveat: the prod `~/.icarus` keeps the old regex until the change
  is published and `icarus --update` runs. Until then, use `./bin/icarus`
  in this checkout and never prod `icarus builder format|release`.
- Rollback: `git checkout scripts/icarus.sh`. No state, no migrations.

## Verification Results
- Prototype matrix (throwaway clones; git, build_runtime and python
  stubbed; harness at `<scratchpad>/proto/harness.sh`). Current vs
  proposed:
  - A managed `--update`: reset managed / reset managed
  - B managed run inside Pi dev tree: runs as prod / BLOCKED
  - C managed run inside Mac dev tree: BLOCKED / BLOCKED
  - E/F pi-dev run (root, subdir): `ICARUS_ENV=prod` / `ICARUS_ENV=dev`
  - G/H pi-dev `--update` (inside, `~`): **RESET pi-dev** / REFUSED
  - J mac-dev `--update` from `~`: **RESET mac-dev** / REFUSED
  - K pi-dev missing runtime: auto-install / REFUSED
  - L managed missing runtime: auto-install / auto-install
  - M host without `~/.icarus`, pi-dev `--update`: **RESET** / REFUSED
- First harness run was invalid: concurrent `paste <(…) <(…)` matrices
  raced on shared clones. Fixed by running them sequentially.
- Variant comparison (`harness2.sh`, 14 scenarios, run sequentially):
  - **(A) `ICARUS_ENV=dev` whenever the cwd is not `~/.icarus`:** breaks
    prod. Guard `:49` blocks prod `icarus` from `~`, from any other
    project, and for `--update` from `~` (the update agent and
    `deploy.sh`), and blocks runtime self-install.
  - **(B) both vars derived from the install:** guard `:49` can never
    fire. Prod `icarus` inside a dev clone runs with `ICARUS_ENV=prod`,
    which regresses the Mac (blocked today) and reopens the U+202F
    self-corruption.
  - **git variant:** identical to the walk-up on every row, including cwd
    entered through a symlink (git 2.47 `--show-toplevel` returns the
    physical path, verified directly).
- Array variant (`harness3.sh`, 17 scenarios). `final`, with only
  `~/.icarus` in the list, matches `git` on every row. `final2`, with a
  non-existent entry, `~/.icarus` and a second prod clone, matches on the
  14 base rows; for the second location, P1 gives `DEV=false`, P2 allows
  `--update` and P3 gives `ENV=prod` when standing inside it.
- Asked by the user: a seeded dev-marker file instead of the structural
  check? Not recommended. A fresh clone isn't dev until someone seeds it,
  which is the same failure as the regex. It would also need a
  `.gitignore` entry (a tracked marker would reach `~/.icarus` via pull)
  and a migration for the existing Mac clone. `scripts/icarus.sh` is
  already a marker that every clone has; it's the same idea as CPython's
  `sysconfig.is_python_build()`, which checks for `Modules/Setup*`.
- **Implementation (real file).** `bash -n` OK; `shfmt -d` empty (already
  formatted per `.editorconfig`). The diff against the tested prototype is
  comment wording only. `git diff --stat`: `scripts/icarus.sh` +29/−10.
- Harness on the real file: bash 5.2 matches `final` on all 17 rows.
  Under **GNU bash 3.2.57** (the macOS `/bin/bash` version, built in
  scratch from a gpgv-verified GNU tarball) the results are identical for
  both the original and the new file, and a `PS4='+[bash $BASH_VERSION]'`
  trace proves 3.2.57 executed it.
- Real layout (the actual `$HOME`, `~/.icarus` and this checkout): from
  the root or `src/icarus` of this checkout → `DEV=true ENV=dev`; from `~`
  or inside `~/.icarus` → `DEV=true ENV=prod`. `is_prod_install` says
  prod for the real `~/.icarus` and not prod for this checkout.
- Real launcher `./bin/icarus --update`, from inside the checkout and from
  `~`: both refused (exit 1). The stubbed git and bash logged nothing,
  HEAD and the working tree were unchanged, and no `log/` was created.
- After the user's edit (`cwd_repo_root` moved up): `bash -n` passes
  under 5.2 and 3.2.57, `shfmt -d` is clean, and the 17-row matrix is
  identical to the tested version under both shells. The real-layout
  trace and the real-launcher `--update` refusals were unchanged.
- **Release, run 1:** 14/15 PASS. `sphinx` FAILED on its only warning,
  `html_static_path entry '_static' does not exist`, with warnings
  treated as errors. `docs/conf.py:72` references `docs/_static/`, which
  git can't track while it's empty, so every fresh clone fails here.
  This is unrelated to the change. `builder.sh` kept 2× U+202F (the
  `whitespaces` hook passed and skipped it), which proves Bug 1 is fixed
  in practice.
- **Release, run 2** (after `mkdir docs/_static`, which is untracked and
  invisible to git): **15/15 PASS**, `builder.sh` still has 2× U+202F,
  and `scripts/icarus.sh` is byte-identical to the user's saved version.
- Both runs also rewrote 4 unrelated sources and 3 `docs/html` files.
  This is tool-version churn: `shfmt` 3.15.0 (linuxbrew) re-indents
  `|| {` bodies after multi-line commands, black 26.12.0 parenthesizes
  binary operators, and Sphinx 9.2.0 regenerated pages. `black`, `isort`
  and `sphinx` are unpinned in `requirements/dev-requirements.txt`, so
  this fresh build got the latest versions. All 7 files were clean
  before the runs and were restored with `git restore`. The final diff
  is `scripts/icarus.sh` only (+31/−10).
