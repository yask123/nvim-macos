#!/usr/bin/env bash

set -Eeuo pipefail

repo_root="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/nvim-macos-test.XXXXXX")"
source_status_before="$(git -C "$repo_root" status --porcelain=v1 --untracked-files=all)"

cleanup() {
  if [[ -n "$test_root" && -d "$test_root" ]]; then
    rm -rf -- "$test_root"
  fi
}
trap cleanup EXIT

mkdir -p "$test_root/config" "$test_root/data" "$test_root/state" "$test_root/cache"
cp -R "$repo_root" "$test_root/config/nvim"
test_config="$test_root/config/nvim"

export XDG_CONFIG_HOME="$test_root/config"
export XDG_DATA_HOME="$test_root/data"
export XDG_STATE_HOME="$test_root/state"
export XDG_CACHE_HOME="$test_root/cache"
export NVIM_SKIP_MASON_INSTALL=1

restore_log="$test_root/lazy-restore.log"
if ! "$test_config/scripts/restore-plugins.sh" "$test_config" >"$restore_log" 2>&1; then
  printf 'Lazy restore failed:\n' >&2
  tail -n 200 "$restore_log" >&2
  exit 1
fi
nvim -u NONE --headless -l "$test_config/tests/treesitter.lua"
nvim --headless -u "$test_config/init.lua" -l "$test_config/tests/smoke.lua"
# Headless Neovim 0.12 now and then crashes on its own in this test (a bus
# error, with or without changes to the config). A crash is tried again; a
# failed check is not.
attempt=1
until nvim --headless -u "$test_config/init.lua" -l "$test_config/tests/dojo.lua"; do
  status=$?
  if [[ $status -lt 128 || $attempt -ge 3 ]]; then
    exit "$status"
  fi
  attempt=$((attempt + 1))
  printf 'Neovim crashed (exit %d); running the editor test again (%d of 3)\n' "$status" "$attempt" >&2
done
printf '\n'
# The Mac-editor layer and the pull request review (same crash, same retry).
attempt=1
until nvim --headless -u "$test_config/init.lua" -l "$test_config/tests/parity.lua"; do
  status=$?
  if [[ $status -lt 128 || $attempt -ge 3 ]]; then
    exit "$status"
  fi
  attempt=$((attempt + 1))
  printf 'Neovim crashed (exit %d); running the parity test again (%d of 3)\n' "$status" "$attempt" >&2
done
# Learn: a course end to end, against a stand-in claude (tests/fixtures/claude).
attempt=1
until nvim --headless -u "$test_config/init.lua" -l "$test_config/tests/learn.lua"; do
  status=$?
  if [[ $status -lt 128 || $attempt -ge 3 ]]; then
    exit "$status"
  fi
  attempt=$((attempt + 1))
  printf 'Neovim crashed (exit %d); running the learn test again (%d of 3)\n' "$status" "$attempt" >&2
done
# Craft: Find/Replace, Go to Line, Vim Whisper, Vim Craft drills, studio themes.
attempt=1
until nvim --headless -u "$test_config/init.lua" -l "$test_config/tests/craft.lua"; do
  status=$?
  if [[ $status -lt 128 || $attempt -ge 3 ]]; then
    exit "$status"
  fi
  attempt=$((attempt + 1))
  printf 'Neovim crashed (exit %d); running the craft test again (%d of 3)\n' "$status" "$attempt" >&2
done
# The `code` command, against a running editor.
"$test_config/tests/cli.sh" "$test_config"

if ! cmp -s "$repo_root/lazy-lock.json" "$test_config/lazy-lock.json"; then
  printf 'Fresh restore changed lazy-lock.json:\n' >&2
  diff -u "$repo_root/lazy-lock.json" "$test_config/lazy-lock.json" >&2 || true
  exit 1
fi

source_status_after="$(git -C "$repo_root" status --porcelain=v1 --untracked-files=all)"
if [[ "$source_status_after" != "$source_status_before" ]]; then
  printf 'Smoke test mutated the source repository:\n' >&2
  diff -u <(printf '%s\n' "$source_status_before") <(printf '%s\n' "$source_status_after") >&2 || true
  exit 1
fi
