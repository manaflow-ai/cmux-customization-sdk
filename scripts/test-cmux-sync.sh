#!/usr/bin/env bash
# Tests cmux-sync.sh against a small stand-in for cmux: a local repository, and a `gh` that answers from it.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null CMUX=$t/cmux PATH="$t/bin:$PATH"
unset GITHUB_ACTIONS

mkdir "$t/bin"
cat >"$t/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
g() { git -C "$CMUX" "$@"; }
q() { sed -n "s/.*[?&]$1=\([^&]*\).*/\1/p" <<<"$url"; }
url=$2
case "$url" in
  */compare/*)
    pair=${url##*/compare/}; pair=${pair%%\?*}; a=${pair%%...*} b=${pair##*...}
    [ "$(g rev-parse "$a")" != "$(g rev-parse "$b")" ] || { echo identical; exit; }
    if g merge-base --is-ancestor "$a" "$b"; then echo ahead; else echo diverged; fi ;;
  */commits\?*)
    if [ "$(q per_page)" = 1 ]; then g log -1 --format=%H "$(q sha)" -- "$(q path)"
    else # and more than a pipe holds after the commits the sync reads: it must not stop reading early
      g log --format='%H %s' "$(q sha)" -- "$(q path)"; seq -f 'older %.0f' 1 20000; fi ;;
  */commits/*) g log -1 --format=%ct "${url##*/}" ;;
  *) echo main ;;
esac
GH
chmod +x "$t/bin/gh"

# cmux: `feat` has the SDK in sdk/, `main` does not.
git init -q -b main "$CMUX"
cm() { git -C "$CMUX" add -A; git -C "$CMUX" commit -q --allow-empty -m "$1"; git -C "$CMUX" rev-parse HEAD; }
git -C "$CMUX" config uploadpack.allowFilter true
git -C "$CMUX" config uploadpack.allowAnySHA1InWant true
echo app >"$CMUX/app"; cm start >/dev/null
git -C "$CMUX" switch -qc feat
mkdir -p "$CMUX/sdk/Sources"; echo one >"$CMUX/sdk/Sources/a"; echo gone >"$CMUX/sdk/Sources/old"; echo p >"$CMUX/sdk/Package.swift"
first=$(cm "SDK (#1)")
echo other >"$CMUX/app"; cm "not the SDK" >/dev/null

# The SDK repository, at cmux's first commit.
git init -q -b main "$t/sdk"; cd "$t/sdk"
cp -R "$CMUX/sdk/." .; mkdir scripts; cp "$root/scripts/cmux-sync.sh" scripts/; echo ours >README.md
printf 'repository: file://%s\nbranch: feat\npath: sdk\ncommit: %s\ncommitted: x\n' "$CMUX" "$first" >CMUX_SOURCE
git add -A; git commit -qm split
good=$(git rev-parse HEAD)

sync=$PWD/scripts/cmux-sync.sh
ok() { echo "ok: $1"; }
fails() { # NAME TEXT COMMAND...: the command fails and says TEXT
  local name=$1 text=$2 out; shift 2
  if out=$("$@" 2>&1); then echo "FAILED: $name: it succeeded: $out"; exit 1; fi
  grep -q -- "$text" <<<"$out" || { echo "FAILED: $name: it said: $out"; exit 1; }
  ok "$name"
}
is() { [ "$2" = "$3" ] || { echo "FAILED: $1: '$2' is not '$3'"; exit 1; }; ok "$1"; }

"$sync" verify >/dev/null; "$sync" drift >/dev/null; ok "matching code passes"
is "a cmux commit outside the SDK is no target" "$("$sync" target)" "$first"
is "nothing to do makes no commit" "$("$sync" commit "$first")" ""
is "an old repository gets a commit that changes nothing" \
  "$(git commit -q --amend --no-edit; GIT_COMMITTER_DATE='2020-01-01T00:00:00Z' git commit -q --amend --no-edit
     git rev-parse "$("$sync" commit "$first")^{tree}")" "$(git rev-parse 'HEAD^{tree}')"
git reset -q --hard "$good"

echo two >"$CMUX/sdk/Sources/a"; rm "$CMUX/sdk/Sources/old"; echo new >"$CMUX/sdk/tool"; chmod +x "$CMUX/sdk/tool"
second=$(cm "Second, for @someone (#2)")
new=$("$sync" commit "$("$sync" target)")
is "the sync leaves HEAD alone" "$(git rev-parse HEAD)" "$good"
is "the new commit follows HEAD" "$(git rev-parse "$new^")" "$good"
is "edits, new files and modes come over, removed files go, ours stay" \
  "$(git ls-tree -r "$new" | grep -vE 'CMUX_SOURCE$|scripts/' | awk '{ print $1, $4 }' | xargs)" \
  "100644 Package.swift 100644 README.md 100644 Sources/a 100755 tool"
is "the content is cmux's" "$(git show "$new:Sources/a")" two
is "it names the cmux commit" "$(git show "$new:CMUX_SOURCE" | sed -n 's/^commit: //p')" "$second"
is "its message names cmux's pull request and mentions nobody" "$(git log -1 --format=%b "$new" | head -1)" \
  "- ${second:0:10} Second, for someone (file://$CMUX#2)"
"$sync" verify "$new" >/dev/null; ok "the new commit verifies"
"$sync" drift >/dev/null; ok "a new cmux commit is not drift yet"
fails "an old one is" "it is not here" env MAX_LAG_HOURS=0 "$sync" drift

echo mine >>Sources/a; git commit -qam "edit here"
fails "a synced file edited here fails verify" "were changed here" "$sync" verify
fails "and stops the sync" "were changed here" "$sync" commit "$second"
git reset -q --hard "$good"; echo x >NOTES.md; git add -A; git commit -qm notes
fails "so does a new file nobody listed" "REPO_ONLY" "$sync" commit "$second"
git reset -q --hard "$good"

echo theirs >"$CMUX/sdk/README.md"; collide=$(cm "README in cmux")
fails "a cmux file never replaces one of ours" "has its own README.md" "$sync" commit "$collide"
git -C "$CMUX" reset -q --hard "$second"

git -C "$CMUX" switch -q main; git -C "$CMUX" checkout -q feat -- sdk; other=$(cm "SDK on main")
fails "a commit from another history is refused" "not in the history" "$sync" commit "$other"
fails "the SDK appearing on cmux's default branch is drift" "main has the SDK too" "$sync" drift
sed "s/^commit: .*/commit: $other/" CMUX_SOURCE >s; mv s CMUX_SOURCE; echo two >Sources/a; git rm -q Sources/old
git show "$new:tool" >tool; chmod +x tool; git add -A; git commit -qm "code from another branch"
fails "code from a commit off the branch fails verify" "not in the history" "$sync" verify
echo "all passed"
