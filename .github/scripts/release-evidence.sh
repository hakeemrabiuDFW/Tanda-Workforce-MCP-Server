#!/bin/bash
# release-evidence.sh: nothing reaches production unless every pull request it
# carries shows its change working. Every PR merged between <base> and <head>
# that changes what users get must have at least one screenshot under its
# "## Evidence" heading (a rendered diagram doesn't count). The workflow that
# calls this also runs the tests on <head>, so a release ships only when the
# tests pass and every change has screenshots.
#
# The same file is in every factory repo (route-bid-mcp, Martinez-WhatsApp-
# Connector, martinez-ops-hub, Tanda-Workforce-MCP-Server). It runs from the
# workflow, not from an agent, so a session can't skip it.
#
#   REPO=owner/name GH_TOKEN=... .github/scripts/release-evidence.sh <base-sha> <head-sha>
#
# Exits 1 and lists each PR that is missing screenshots, or each commit that
# reached the release without a PR. Exits 0 when everything is proven.
set -euo pipefail

base=${1:?usage: release-evidence.sh <base-sha> <head-sha>}
head=${2:?usage: release-evidence.sh <base-sha> <head-sha>}
: "${REPO:?set REPO=owner/name}"

if [[ "$base" =~ ^0+$ ]]; then
  echo "release-evidence: no previous commit to compare with; check this release by hand" >&2
  exit 1
fi

# Files that never change what a user gets: docs, tests, the factory's own
# rules and scripts. Everything else (code, views, config, dependencies) does.
not_user_facing() {
  case "$1" in
    *.md | docs/* | .github/* | .claude/* | .githooks/* | taste/* | scripts/* | \
    tests/* | test/* | testdata/* | */testdata/* | *_test.go | *.test.ts | *.test.js | \
    *.spec.ts | *.spec.js | .markdownlint* | .gitignore | LICENSE) return 0 ;;
  esac
  return 1
}

# The "## Evidence" section of a PR body, without fenced code or inline code.
# shellcheck disable=SC2016 # the backticks are literal, not expansions
evidence_section() {
  tr -d '\r' | awk '
    /^## / { inside = ($0 ~ /^## Evidence[[:space:]]*$/); next }
    /^[[:space:]]*```/ { fence = !fence; next }
    inside && !fence { print }
  ' | sed -E 's/`[^`]*`//g; s/<!--.*-->//g'
}

# Screenshot URLs in markdown or <img> tags: https images, or GitHub uploads.
# Diagrams that pr-visual.sh renders (pr-assets/pr-<n>/diagram-*) don't count.
screenshots() {
  grep -oE '!\[[^]]*\]\(https://[^)[:space:]]+|<[iI][mM][gG][^>]*[sS][rR][cC]="?https://[^"[:space:]>]+' |
    grep -oE 'https://[^)"[:space:]>]+' |
    grep -E '\.([pP][nN][gG]|[jJ][pP][eE]?[gG]|[wW][eE][bB][pP]|[gG][iI][fF])([?#].*)?$|^https://github\.com/user-attachments/assets/' |
    grep -v '/diagram-' || true
}

commits=$(gh api "repos/$REPO/compare/$base...$head" --jq '.commits[] | "\(.sha) \(.parents | length)"')
if [ -z "$commits" ]; then
  echo "release-evidence: nothing new between $base and $head"
  exit 0
fi

declare -A seen=()
prs=() orphans=()
while read -r sha parents; do
  found=$(gh api "repos/$REPO/commits/$sha/pulls" \
    --jq '.[] | select(.merged_at != null) | select(.head.ref != "staging" and .head.ref != "release/next") | .number')
  if [ -z "$found" ]; then
    # A merge commit (a release or a sync between branches) carries other
    # commits' PRs; a plain commit with no PR was never reviewed.
    [ "$parents" -gt 1 ] || orphans+=("${sha:0:7}")
    continue
  fi
  for n in $found; do
    [ -n "${seen[$n]:-}" ] || { seen[$n]=1; prs+=("$n"); }
  done
done <<<"$commits"

fail=0 report=""
for n in "${prs[@]}"; do
  pr=$(gh api "repos/$REPO/pulls/$n")
  title=$(jq -r .title <<<"$pr")
  facing=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    not_user_facing "$f" || { facing=$f; break; }
  done < <(gh api --paginate "repos/$REPO/pulls/$n/files" --jq '.[].filename')
  if [ -z "$facing" ]; then
    report+="- #$n $title: ok (docs, tests or factory files only)"$'\n'
    continue
  fi
  count=$(jq -r '.body // ""' <<<"$pr" | evidence_section | screenshots | wc -l | tr -d ' ')
  if [ "$count" -gt 0 ]; then
    report+="- #$n $title: ok ($count screenshot(s) under ## Evidence)"$'\n'
  else
    fail=1
    report+="- #$n $title: MISSING screenshots under ## Evidence (it changes $facing)"$'\n'
  fi
done
for c in "${orphans[@]}"; do
  fail=1
  report+="- commit $c: reached the release without a pull request"$'\n'
done

printf 'Release evidence for %s...%s\n%s' "${base:0:7}" "${head:0:7}" "$report"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '## Release evidence\n\n%s' "$report" >>"$GITHUB_STEP_SUMMARY"
fi
if [ "$fail" -ne 0 ]; then
  echo "::error::Production is blocked: every user-facing PR in a release needs passing tests and screenshots under ## Evidence. Add the screenshots to the PRs listed above, then re-run this check."
  exit 1
fi
