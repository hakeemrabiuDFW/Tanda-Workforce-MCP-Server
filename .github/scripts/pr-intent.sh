#!/bin/bash
# shellcheck disable=SC2001 # sed on a here-string reads clearer than ${var//} for these edits
# pr-intent.sh: the business-intent rule every factory PR must pass.
#
# Every PR says which user outcome it serves, in a "## Intent" block:
#
#   ## Intent
#
#   **Type:** feature | bugfix | ci | codebase
#   **Issue:** #12              the issue this PR does (this repo)
#   **Serves:** #12             the business-intent issue it serves
#   **Users get:** <who> can now <do what>, in one sentence
#   **Proven by:** <the test, screenshot, smoke or live run that shows it works for users>
#
# Rules, all mechanical (no judgement), one refusal line per broken rule:
#   1. The body has a "## Intent" section.
#   2. Type is exactly one of feature, bugfix, ci, codebase. "release" is
#      allowed only on a PR into main from staging or release/*, and then
#      nothing else is needed: each PR it carries already passed this rule.
#   3. Issue names an issue in this repo (#N or its URL).
#   4. Serves names an issue (#N, owner/repo#N or URL) in one of the factory
#      repos below. A ci or codebase PR must serve a different issue than the
#      one it does, so tooling work always points at the user work it is for.
#   5. Users get is a real sentence: 6 words or more, no <placeholder>, no TBD.
#   6. Proven by is 3 words or more, no <placeholder>, and names its proof:
#      a test, screenshot, smoke, UAT, live run, check, log or recording.
# Online (GH_TOKEN set, no --offline), Issue and Serves must also exist as
# issues, not PRs. An issue in another private factory repo that the token
# cannot read is accepted on its format, with a note.
#
# This file is identical in the four factory repos (route-bid-mcp,
# Tanda-Workforce-MCP-Server, martinez-ops-hub, Martinez-WhatsApp-Connector).
# Change all four together. GitHub runs it from the target branch
# (pull_request_target), so a PR cannot loosen the rule it is judged by.
#
#   pr-intent.sh --repo owner/name --base staging --head factory/12-x body.md
#   pr-intent.sh --offline --repo owner/name --base staging --head x body.md
#   pr-intent.sh --self-test
#
# Exits 0 when the body passes, 1 with reasons when it fails, 2 on bad usage.

set -euo pipefail

FACTORY_REPOS="hakeemrabiudfw/route-bid-mcp hakeemrabiudfw/tanda-workforce-mcp-server hakeemrabiudfw/martinez-ops-hub hakeemrabiudfw/martinez-whatsapp-connector"
PROOF_WORDS='test|tests|tested|screenshot|screenshots|smoke|uat|live|run|check|checks|log|logs|recording'

usage() {
  echo "usage: pr-intent.sh [--offline] --repo owner/name --base <branch> --head <branch> <body-file> | --self-test" >&2
  exit 2
}

lower() { tr '[:upper:]' '[:lower:]'; }

# intent_section: the lines under "## Intent" on stdin, up to the next ## heading,
# without HTML comments or fenced code (those are examples, not answers).
intent_section() {
  sed -E 's/<!--.*-->//g' | awk '
    /^[[:space:]]*```/ { fence = !fence; next }
    fence { next }
    { line = $0; sub(/[[:space:]]+$/, "", line) }
    on && line ~ /^##? / { exit }
    on { print }
    line ~ /^## Intent$/ { on = 1; found = 1 }
    END { if (!found) exit 3 }
  '
}

# field <name>: the value after "**<name>:**" on stdin, trimmed; empty if absent.
field() {
  awk -v f="**$1:**" '
    { i = index($0, f) }
    i { v = substr($0, i + length(f)); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); print v; exit }
  '
}

# issue_ref <value> <this-repo>: prints "owner/repo N" for the first issue
# reference in the value (#N, owner/repo#N or a github.com issue URL).
issue_ref() {
  local v=$1 here=$2
  if [[ "$v" =~ https://github\.com/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/issues/([0-9]+) ]]; then
    echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
  elif [[ "$v" =~ (^|[^A-Za-z0-9_./-])([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)#([0-9]+) ]]; then
    echo "${BASH_REMATCH[2]} ${BASH_REMATCH[3]}"
  elif [[ "$v" =~ (^|[^A-Za-z0-9_/])#([0-9]+) ]]; then
    echo "$here ${BASH_REMATCH[2]}"
  fi
}

is_factory_repo() { [[ " $FACTORY_REPOS " == *" $(lower <<<"$1") "* ]]; }

words() { wc -w <<<"$1" | tr -d ' '; }
placeholder() { [[ "$1" =~ \<[^\>]+\> ]] || grep -qiwE 'tbd|todo|n/a' <<<"$1"; }

# issue_exists <owner/repo> <n>: 0 issue, 1 not an issue (missing or a PR), 2 can't read.
issue_exists() {
  local out
  if ! out=$(gh api "repos/$1/issues/$2" --jq 'if .pull_request then "pr" else "issue" end' 2>&1); then
    if [[ "$out" == *"HTTP 404"* || "$out" == *"Not Found"* ]] && [ "$(lower <<<"$1")" = "$(lower <<<"$REPO")" ]; then
      return 1
    fi
    return 2
  fi
  [ "$out" = issue ]
}

# check <body-file>: prints one refusal per broken rule; notes go to stderr.
check() {
  local body=$1 section type issue serves users proof iref sref r n
  local -a bad=()
  if ! section=$(intent_section < "$body"); then
    echo "no \`## Intent\` section (add the Intent block from the PR template)"
    return
  fi
  type=$(field Type <<<"$section" | lower | tr -d '`*')
  issue=$(field Issue <<<"$section")
  serves=$(field Serves <<<"$section")
  users=$(field 'Users get' <<<"$section")
  proof=$(field 'Proven by' <<<"$section")

  case "$type" in
    feature|bugfix|ci|codebase) ;;
    release)
      if [ "$BASE" = main ] && { [ "$HEAD" = staging ] || [[ "$HEAD" == release/* ]]; }; then
        return
      fi
      bad+=("**Type:** release is only for a PR into main from staging or release/* (this is $HEAD → $BASE)") ;;
    '') bad+=("no **Type:** line (feature, bugfix, ci or codebase)") ;;
    *) bad+=("**Type:** is \`$type\`; it must be exactly feature, bugfix, ci or codebase") ;;
  esac

  iref=$(issue_ref "$issue" "$REPO")
  if [ -z "$iref" ]; then
    bad+=("**Issue:** must name the issue this PR does, as #N")
  elif [ "$(lower <<<"${iref% *}")" != "$(lower <<<"$REPO")" ]; then
    bad+=("**Issue:** must be an issue in this repo ($REPO), not ${iref% *}")
  fi

  sref=$(issue_ref "$serves" "$REPO")
  if [ -z "$sref" ]; then
    bad+=("**Serves:** must name the business-intent issue this PR serves, as #N or owner/repo#N")
  elif ! is_factory_repo "${sref% *}"; then
    bad+=("**Serves:** ${sref% *} is not a factory repo")
  elif [[ "$type" == ci || "$type" == codebase ]] && [ -n "$iref" ] &&
       [ "$(lower <<<"$sref")" = "$(lower <<<"$iref")" ]; then
    bad+=("**Serves:** a $type PR must serve a business-intent issue other than its own issue")
  fi

  if [ -z "$users" ]; then
    bad+=("no **Users get:** line (who can now do what, in one sentence)")
  elif placeholder "$users" || [ "$(words "$users")" -lt 6 ]; then
    bad+=("**Users get:** must be a real sentence of 6 words or more, with no <placeholder> or TBD")
  fi

  if [ -z "$proof" ]; then
    bad+=("no **Proven by:** line (the test, screenshot or live run that shows it works for users)")
  elif placeholder "$proof" || [ "$(words "$proof")" -lt 3 ]; then
    bad+=("**Proven by:** must be 3 words or more, with no <placeholder> or TBD")
  elif ! grep -qiwE "$PROOF_WORDS" <<<"$proof"; then
    bad+=("**Proven by:** must name its proof: a test, screenshot, smoke, UAT, live run, check, log or recording")
  fi

  if [ "$OFFLINE" -eq 0 ] && [ "${#bad[@]}" -eq 0 ]; then
    local seen=""
    for r in "$iref" "$sref"; do
      [ "$(lower <<<"$r")" != "$(lower <<<"$seen")" ] || continue
      seen=$r
      n=${r#* }
      set +e; issue_exists "${r% *}" "$n"; local rc=$?; set -e
      case $rc in
        0) ;;
        1) bad+=("${r% *}#$n is not an issue (it is missing, or it is a PR)") ;;
        *) echo "pr-intent: note, could not read ${r% *}#$n with this token; accepted on its format" >&2 ;;
      esac
    done
  fi

  for r in "${bad[@]+"${bad[@]}"}"; do echo "$r"; done
}

run() { # run <body-file>: check and report; exit status 0 pass, 1 fail
  local problems
  problems=$(check "$1")
  if [ -n "$problems" ]; then
    echo "pr-intent: FAIL. This PR does not say which user outcome it serves:"
    sed 's/^/- /' <<<"$problems"
    echo "Fix the ## Intent block in the PR body; editing the body re-runs this check."
    return 1
  fi
  echo "pr-intent: ok"
}

self_test() {
  local dir fails=0 total=0
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' RETURN
  OFFLINE=1 REPO=hakeemrabiuDFW/route-bid-mcp
  expect() { # expect <pass|fail> <base> <head> <name> <body>
    total=$((total + 1))
    printf '%s\n' "$5" > "$dir/b.md"
    BASE=$2 HEAD=$3
    if [ -z "$(check "$dir/b.md" 2>/dev/null)" ]; then got=pass; else got=fail; fi
    [ "$got" = "$1" ] || { echo "self-test: $4: want $1, got $got" >&2; check "$dir/b.md" >&2 || true; fails=$((fails + 1)); }
  }
  local ok='## Summary
x
## Intent

**Type:** feature
**Issue:** #12
**Serves:** #12
**Users get:** Office staff can price a job by phone without a walkthrough.
**Proven by:** unit test and a live run on staging with a screenshot

## Evidence
y'
  local s=staging h=factory/12-x
  expect pass $s $h "feature serving its own issue" "$ok"
  expect fail $s $h "no Intent section" '## Summary
x'
  expect fail $s $h "template placeholders left in" '## Intent
**Type:** feature | bugfix | ci | codebase
**Issue:** #
**Serves:** #
**Users get:** <who> can now <do what>, in one sentence
**Proven by:** <test, screenshot or live run>'
  expect fail $s $h "unknown type" "${ok/feature/chore}"
  expect pass $s $h "bugfix serving its own issue" "${ok/feature/bugfix}"
  expect fail $s $h "ci serving its own issue" "${ok/feature/ci}"
  expect pass $s $h "ci serving another issue" "$(sed 's/^\*\*Serves:\*\* #12/**Serves:** #7/; s/feature/ci/' <<<"$ok")"
  expect pass $s $h "codebase serving another factory repo" "$(sed 's|^\*\*Serves:\*\* #12|**Serves:** hakeemrabiuDFW/martinez-ops-hub#18|; s/feature/codebase/' <<<"$ok")"
  expect fail $s $h "serves a repo outside the factory" "$(sed 's|^\*\*Serves:\*\* #12|**Serves:** someone/else#3|' <<<"$ok")"
  expect fail $s $h "issue in another repo" "$(sed 's|^\*\*Issue:\*\* #12|**Issue:** hakeemrabiuDFW/martinez-ops-hub#12|' <<<"$ok")"
  expect fail $s $h "no issue" "$(sed '/^\*\*Issue:/d' <<<"$ok")"
  expect fail $s $h "users get too short" "$(sed 's/^\*\*Users get:\*\* .*/**Users get:** faster pricing/' <<<"$ok")"
  expect fail $s $h "users get TBD" "$(sed 's/^\*\*Users get:\*\* .*/**Users get:** TBD once the design is settled with the team/' <<<"$ok")"
  expect fail $s $h "proof names no evidence" "$(sed 's/^\*\*Proven by:\*\* .*/**Proven by:** it looks right to me/' <<<"$ok")"
  expect pass $s $h "issue as a URL" "$(sed 's|^\*\*Issue:\*\* #12|**Issue:** https://github.com/hakeemrabiuDFW/route-bid-mcp/issues/12|' <<<"$ok")"
  expect fail $s $h "intent only inside a comment" '## Intent
<!-- **Type:** feature -->'
  expect pass main staging "release from staging" '## Intent
**Type:** release'
  expect pass main release/next "release from release/next" '## Intent
**Type:** release'
  expect fail staging factory/9-x "release into staging" '## Intent
**Type:** release'
  if [ "$fails" -ne 0 ]; then echo "pr-intent self-test: $fails of $total failed" >&2; return 1; fi
  echo "pr-intent self-test: $total ok"
}

OFFLINE=0 REPO="" BASE="" HEAD=""
if [ "${1:-}" = --self-test ]; then self_test; exit; fi
while [ "$#" -gt 1 ]; do
  case "$1" in
    --offline) OFFLINE=1 ;;
    --repo) REPO=$2; shift ;;
    --base) BASE=$2; shift ;;
    --head) HEAD=$2; shift ;;
    *) usage ;;
  esac
  shift
done
[ "$#" -eq 1 ] && [ -f "$1" ] && [ -n "$REPO" ] && [ -n "$BASE" ] && [ -n "$HEAD" ] || usage
[ "$OFFLINE" -eq 1 ] || [ -n "${GH_TOKEN:-}" ] || { echo "pr-intent: GH_TOKEN unset; pass --offline to skip the issue lookups" >&2; exit 2; }
run "$1"
