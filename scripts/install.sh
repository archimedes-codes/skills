#!/usr/bin/env bash
# Install the kit's skills and agents into the harness directories by symlink.
#
# Copies are the failure this exists to prevent: a hand-copied SKILL.md drifts from the repo the
# moment either side is edited, and the agent keeps loading the stale one with no error anywhere.
# Linking makes drift structurally impossible — one file, two paths.
#
# SAFE AGAINST FOREIGN CONTENT: the harness skill directory is shared. Skills that are not from this
# kit (installed separately, or hand-written) live beside the kit's and MUST survive. This script
# replaces only the directories this repo owns; a blanket `ln -s skills ~/.agents/skills` would delete
# all of them, so it never does that.
#
# Usage:  ./scripts/install.sh [--dry-run] [--replace-copies]
#
#         --replace-copies   replace a skill directory that DIFFERS from the kit. Off by default,
#                            because "differs" is ambiguous: it is either a stale copy (replace it)
#                            or local work you have not committed (keep it), and the script cannot
#                            tell which. Only pass this when you know the tree is clean.
#         --dry-run          print what would change and change nothing.

set -euo pipefail

KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DRY=0
REPLACE=0
for arg in "$@"; do
  case "$arg" in
    --dry-run)        DRY=1 ;;
    --replace-copies) REPLACE=1 ;;
    *) echo "unknown argument: $arg"; exit 2 ;;
  esac
done

SKILL_DIRS=( "$HOME/.agents/skills" "$HOME/.claude/skills" )
AGENT_DIR="$HOME/.config/opencode/agents"

run() { if [ "$DRY" = 1 ]; then echo "  [dry-run] $*"; else eval "$@"; fi; }

# Is this skills root already serving this kit's skills? Checked by CONTENT, not by path identity:
# ~/.claude/skills resolves to ~/.agents/skills, which is not this repo — yet it is entirely correct,
# because that directory holds per-skill links into the kit. So "is it linked?" can only be answered
# by asking whether every kit skill resolves into the kit through this root.
serving_kit() {
  local root="$1" name
  for skill in "$KIT"/skills/*/; do
    name="$(basename "$skill")"
    [ -f "$root/$name/SKILL.md" ] || return 1
    [ "$(readlink -f "$root/$name")" = "$KIT/skills/$name" ] || return 1
  done
  return 0
}

echo "kit: $KIT"

for skills_root in "${SKILL_DIRS[@]}"; do
  [ -e "$skills_root" ] || { echo "skip (absent): $skills_root"; continue; }

  if serving_kit "$skills_root"; then
    echo "ok (already serving the kit): $skills_root"
    continue
  fi

  if [ -L "$skills_root" ]; then
    echo "SKIP: $skills_root is a symlink to $(readlink -f "$skills_root") and does not serve this kit."
    echo "      Leaving it alone — resolve by hand."
    continue
  fi

  echo "installing into $skills_root"
  for skill in "$KIT"/skills/*/; do
    name="$(basename "$skill")"
    dest="$skills_root/$name"

    if [ -L "$dest" ]; then
      # Already a link — repair it only if it points somewhere else.
      [ "$(readlink -f "$dest")" = "$KIT/skills/$name" ] && continue
      echo "  relink $name"
      run "rm -f '$dest' && ln -s '$KIT/skills/$name' '$dest'"
      continue
    fi

    if [ -d "$dest" ]; then
      # A real directory. Identical to the kit → a stale copy, always safe to replace.
      # Different → stale copy OR uncommitted local work; only --replace-copies overrides.
      if diff -rq "$KIT/skills/$name" "$dest" >/dev/null 2>&1; then
        echo "  link $name (was an identical copy)"
        run "rm -rf '$dest' && ln -s '$KIT/skills/$name' '$dest'"
      elif [ "$REPLACE" = 1 ]; then
        echo "  REPLACE $name — differs from the kit (--replace-copies given). Backup:"
        echo "           tar -czf ~/skills-$name-backup.tgz '$dest'"
        run "rm -rf '$dest' && ln -s '$KIT/skills/$name' '$dest'"
      else
        echo "  KEEP $name — a real directory that differs from the kit. Not touching it."
        echo "         this is either a stale copy or local work: diff -rq '$KIT/skills/$name' '$dest'"
        echo "         then re-run with --replace-copies if the difference is only staleness."
      fi
      continue
    fi

    echo "  link $name"
    run "ln -s '$KIT/skills/$name' '$dest'"
  done
done

# Agents are not a shared namespace in the same way, but the same rule applies: replace only the
# files this repo ships, and never abort the loop on an ordinary "file exists".
if [ -d "$AGENT_DIR" ] || [ -L "$AGENT_DIR" ]; then
  echo "installing agents into $AGENT_DIR"
  for agent in "$KIT"/agents/*.md; do
    name="$(basename "$agent")"
    dest="$AGENT_DIR/$name"

    if [ -L "$dest" ] && [ "$(readlink -f "$dest")" = "$KIT/agents/$name" ]; then
      continue                                   # already correctly linked
    fi
    if [ -e "$dest" ] && ! diff -q "$agent" "$dest" >/dev/null 2>&1; then
      echo "  KEEP $name — differs from the kit. Not touching it."
      continue
    fi
    echo "  link $name"
    run "rm -f '$dest' && ln -s '$agent' '$dest'"
  done
fi

echo "done. verify with:  ls -l $HOME/.agents/skills | grep '^l'"