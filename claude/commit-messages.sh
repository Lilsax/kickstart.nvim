#!/usr/bin/env bash
# Prints 3 suggested commit messages for the staged changes, one per line.
# lazygit runs this from the Files panel (Ctrl-a), see lazygit's config.yml.
# Files that look like secrets are listed by name only: their contents are never sent.
set -uo pipefail

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  echo "Not inside a git repository." >&2
  exit 1
fi
if git diff --cached --quiet; then
  echo "Nothing is staged. Stage some changes first." >&2
  exit 1
fi

SKIP=(
  ':(exclude,glob)**/.env*'
  ':(exclude,glob)**/env.ts'
  ':(exclude,glob)**/env.js'
  ':(exclude,glob)**/*.pem'
  ':(exclude,glob)**/*.p8'
  ':(exclude,glob)**/*.p12'
  ':(exclude,glob)**/*.key'
  ':(exclude,glob)**/*.keystore'
  ':(exclude,glob)**/*.jks'
  ':(exclude,glob)**/*.mobileprovision'
  ':(exclude,glob)**/google-services.json'
  ':(exclude,glob)**/GoogleService-Info.plist'
  ':(exclude,glob)**/*secret*'
  ':(exclude,glob)**/*credential*'
  ':(exclude,glob)**/*.lock'
  ':(exclude,glob)**/package-lock.json'
)

branch=$(git branch --show-current 2>/dev/null)
recent=$(git log -n 12 --no-merges --pretty='%s' 2>/dev/null)
files=$(git diff --cached --no-color --stat=120 | tail -n 60)
diff=$(git diff --cached --no-color --no-ext-diff -U2 -- . "${SKIP[@]}" | head -c 40000)

SYSTEM='You write git commit messages. Reply with exactly 3 different one-line commit messages, one per line, and nothing else: no numbering, no bullets, no quotes, no blank lines, no explanation.'

PROMPT='Write 3 commit messages for the staged changes given below.
- Match the style of the recent commits. If they use a type prefix such as "fix:", "feat:", "refactor:" or "chore:", use one too.
- Imperative mood, lowercase after the prefix, at most 72 characters, no trailing period.
- Say what changed and why it matters; do not just list file names.'

out=$(
  printf 'Branch: %s\n\nRecent commits:\n%s\n\nStaged files:\n%s\n\nStaged diff:\n%s\n' \
    "$branch" "$recent" "$files" "$diff" |
    claude -p "$PROMPT" \
      --model haiku \
      --system-prompt "$SYSTEM" \
      --tools "" \
      --strict-mcp-config \
      --setting-sources user \
      --disable-slash-commands \
      --no-session-persistence 2>&1
)
status=$?
if [ $status -ne 0 ] || [ -z "$out" ]; then
  echo "Could not get suggestions: ${out:-no reply}" >&2
  exit 1
fi

# Keep clean one-line messages only.
printf '%s\n' "$out" |
  sed -E 's/^[[:space:]]*([0-9]+[.)]|[-*•])[[:space:]]+//; s/^["`]+//; s/["`]+[[:space:]]*$//; s/[[:space:]]+$//' |
  grep -vE '^[[:space:]]*$' |
  cut -c1-100 |
  head -n 3
