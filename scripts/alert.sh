#!/usr/bin/env bash
# One open issue per problem, assigned to a person, so a broken sync is seen without watching the Actions page.
#
#   alert.sh open TITLE BODY   open the issue, or update its body when it is open
#   alert.sh close TITLE       close it, if it is open
#   alert.sh fresh TITLE TEXT  succeed when it is open, updated in the last hour, and its body has TEXT
#
# Needs GH_TOKEN with issues: write, GH_REPO, and for `open` ALERT_ASSIGNEE.
set -euo pipefail
label=cmux-sync

find_issue() {
  gh issue list --label "$label" --state open --limit 50 --json number,title,updatedAt,body |
    jq -c --arg title "$1" '[.[] | select(.title == $title)][0] // empty'
}

issue=$(find_issue "$2")
number=$(jq -r '.number // empty' <<<"$issue")
case "$1" in
  open)
    if [ -n "$number" ]; then
      gh issue edit "$number" --body "$3"
    else
      gh label create "$label" --description "The copy from cmux is broken or late" --color b60205 --force
      gh issue create --title "$2" --label "$label" --assignee "$ALERT_ASSIGNEE" --body "$3"
    fi
    ;;
  close) [ -z "$number" ] || gh issue close "$number" --comment "Working again: ${RUN_URL:-}" ;;
  fresh) [ -n "$number" ] && jq -e --arg text "$3" \
    '(.body | contains($text)) and (now - (.updatedAt | fromdate) < 3600)' <<<"$issue" >/dev/null ;;
  *) sed -n '2,/^set/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit 2 ;;
esac
