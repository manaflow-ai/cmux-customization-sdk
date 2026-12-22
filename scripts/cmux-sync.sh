#!/usr/bin/env bash
# Copies the pane SDK from cmux, where it is developed, into this repository. CMUX_SOURCE says from where, and which
# cmux commit the code here is. Every file here comes from cmux except the ones in REPO_ONLY.
#
#   cmux-sync.sh target        print the newest cmux commit that changed the SDK
#   cmux-sync.sh verify [REV]  fail unless REV (default HEAD) holds exactly the code of the cmux commit it names
#   cmux-sync.sh commit SHA    make the commit that brings HEAD to cmux commit SHA; prints it, or nothing when HEAD
#                              already has that code. Moves no branch and touches no file.
#   cmux-sync.sh drift         fail when cmux changed the SDK over MAX_LAG_HOURS (3) ago and it is not here
#
# Needs git, and gh with a token (any: cmux is public).
set -Eeuo pipefail

REPO_ONLY=".github CMUX_SOURCE LICENSE README.md RELEASING.md SECURITY.md scripts"
# GitHub turns a public repository's schedules off after 60 days without a commit; the sync makes one before that.
KEEPALIVE_DAYS=30

cd "$(git rev-parse --show-toplevel)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'echo "cmux-sync: failed at line $LINENO: $BASH_COMMAND" >&2' ERR

die() {
  echo "cmux-sync: $*" >&2
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error title=cmux sync::${1%%$'\n'*}" >&2
  exit 1
}

field() { git show "$1:CMUX_SOURCE" | sed -n "s/^$2: //p"; }

api() {
  local try
  for try in 1 2 3; do
    gh api "$@" && return 0
    [ "$try" = 3 ] || sleep $((try * 5))
  done
  return 1
}

repository=$(field HEAD repository)
branch=$(field HEAD branch)
path=$(field HEAD path)
slug=${repository#https://github.com/}

is_repo_only() { case " $REPO_ONLY " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

# The top-level entries of tree $1: "copied" ones, or "ours" (REPO_ONLY).
entries() {
  local meta name kind
  git ls-tree "$1" | while IFS=$'\t' read -r meta name; do
    kind=copied
    ! is_repo_only "$name" || kind=ours
    [ "$kind" != "$2" ] || printf '%s\t%s\n' "$meta" "$name"
  done
}

# Brings the SDK of cmux commit $1 into this clone and prints its tree.
fetch_package() {
  local cmux=$work/cmux-$1 tree
  if [ ! -d "$cmux" ]; then
    git init -q "$cmux"
    git -C "$cmux" remote add origin "$repository"
    git -C "$cmux" fetch -q --depth 1 --filter=blob:none origin "$1" || die "cannot fetch cmux commit $1"
    git -C "$cmux" sparse-checkout set --no-cone "/$path/"
    git -C "$cmux" checkout -q "$1"
  fi
  tree=$(git -C "$cmux" rev-parse -q --verify "$1:$path") || die "cmux commit $1 has no $path"
  git -C "$cmux" rev-list --objects --no-object-names "$tree" | git -C "$cmux" pack-objects -q --stdout |
    git unpack-objects -q
  echo "$tree"
}

# Fails unless cmux commit $1 is $2 or an ancestor of it.
require_ancestor() {
  local status
  status=$(api "repos/$slug/compare/$1...$2?per_page=1" --jq .status) || die "cannot compare cmux $1 with $2"
  case "$status" in
    ahead | identical) ;;
    *) die "cmux commit $1 is not in the history of $2 ($status)" ;;
  esac
}

target() {
  local sha
  sha=$(api "repos/$slug/commits?sha=$branch&path=$path&per_page=1" --jq '.[0].sha // empty') ||
    die "cannot read cmux's $branch: was the branch renamed or deleted? CMUX_SOURCE names it"
  [ -n "$sha" ] || die "no commit on cmux's $branch touches $path: did the SDK move? CMUX_SOURCE names it"
  echo "$sha"
}

# Fails unless the code in $1 is the code of the cmux commit $1 names.
same_code() {
  local recorded theirs ours
  recorded=$(field "$1" commit)
  theirs=$(fetch_package "$recorded")
  ours=$(entries "$1" copied | git mktree)
  [ "$ours" = "$theirs" ] || die "files copied from cmux were changed here.
$(git diff --stat "$theirs" "$ours")
The code is developed in cmux ($path) and the sync would lose this change. Make it in a cmux pull request
and take it out of here; the sync brings it back. A new file that belongs only to this repository goes in REPO_ONLY
in scripts/cmux-sync.sh."
}

verify() {
  same_code "$1"
  require_ancestor "$(field "$1" commit)" "$branch"
  echo "the code is cmux $(field "$1" commit)'s"
}

make_commit() {
  local new=$1 recorded theirs name tree committed commits changes age parent
  parent=$(git rev-parse HEAD)
  recorded=$(field HEAD commit)
  same_code HEAD
  if [ "$new" = "$recorded" ]; then
    age=$((($(date +%s) - $(git log -1 --format=%ct HEAD)) / 86400))
    [ "$age" -ge "$KEEPALIVE_DAYS" ] || return 0
    git commit-tree "HEAD^{tree}" -p "$parent" -F - <<MESSAGE
Still the SDK of cmux ${new:0:10}

Nothing changed in cmux. GitHub stops the sync's schedule after 60 days without a commit; this one keeps it.

Cmux-Commit: $new
MESSAGE
    return 0
  fi
  require_ancestor "$recorded" "$new"
  theirs=$(fetch_package "$new")
  for name in $(git ls-tree --name-only "$theirs"); do
    ! is_repo_only "$name" || die "cmux now has $path/$name, and this repository has its own $name"
  done
  # Subjects as text only: cmux's pull request numbers named as cmux's, and nobody mentioned.
  commits=$(api "repos/$slug/commits?sha=$new&path=$path&per_page=100" --jq '.[] | "\(.sha) \(.commit.message | split("\n")[0])"') ||
    die "cannot list the cmux commits up to $new"
  changes=$(awk -v last="$recorded" '$1 == last { known = 1 } !known { $1 = substr($1, 1, 10); print "- " $0 }' <<<"$commits" |
    sed -E "s/@//g; s,(^|[^A-Za-z0-9_-])#([0-9]+),\1$slug#\2,g")
  committed=$(git -C "$work/cmux-$new" log -1 --format=%cI "$new")
  git show HEAD:CMUX_SOURCE | sed -e "s/^commit: .*/commit: $new/" -e "s/^committed: .*/committed: $committed/" >"$work/source"
  tree=$({
    entries HEAD ours | awk -F'\t' '$2 != "CMUX_SOURCE"'
    printf '100644 blob %s\tCMUX_SOURCE\n' "$(git hash-object -w "$work/source")"
    git ls-tree "$theirs"
  } | git mktree)
  git commit-tree "$tree" -p "$parent" -F - <<MESSAGE
Sync from cmux ${new:0:10}

$changes

Cmux-Commit: $new
MESSAGE
}

drift() {
  local recorded newest at hours default moved
  recorded=$(field HEAD commit)
  newest=$(target)
  default=$(api "repos/$slug" --jq .default_branch)
  if [ "$default" != "$branch" ]; then
    moved=$(api "repos/$slug/commits?sha=$default&path=$path&per_page=1" --jq '.[0].sha // empty')
    [ -z "$moved" ] || die "cmux's $default has the SDK too ($moved). If it is developed there now, name $default in CMUX_SOURCE"
  fi
  if [ "$newest" != "$recorded" ]; then
    at=$(api "repos/$slug/commits/$newest" --jq '.commit.committer.date | fromdate')
    hours=$((($(date +%s) - at) / 3600))
    [ "$hours" -lt "${MAX_LAG_HOURS:-3}" ] || die "cmux changed the SDK $hours hours ago ($newest) and it is not here (at $recorded)"
    echo "cmux $newest is ${hours}h old; the sync has it next"
  fi
  verify HEAD
}

case "${1:-}" in
  target) target ;;
  verify) verify "${2:-HEAD}" ;;
  commit) make_commit "${2:?the cmux commit}" ;;
  drift) drift ;;
  *) sed -n '2,/^set/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit 2 ;;
esac
