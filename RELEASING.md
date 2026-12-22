# Releasing

1. The code comes from cmux: a change to it lands there, and `sync.yml` brings it to `main` once it builds and passes
   the tests here. A change to this repository's own files lands through a pull request with green CI and one review by
   a maintainer.
2. A maintainer on the release list tags the merge commit `MAJOR.MINOR.PATCH` (no `v`: SwiftPM reads it as is) with
   a signed annotated tag (`git tag -s`). MAJOR equals `remoteLayerProtocolVersion`; CI refuses a tag where it does not.
3. Tags are never moved or deleted (repository rule). A bad release gets a new patch tag.
4. The GitHub release lists the changes and the commit SHA: consumers pin the SHA, not the tag.
5. cmux needs no update for a release: it builds this code from its own tree.

# When the sync fails

The issue the sync opened links the run. `gh workflow run sync.yml` tries again after a fix.

- **A build or test failed.** The candidate is on the `cmux-sync` branch. Fix the code in cmux; the sync picks the fix up.
- **"files copied from cmux were changed here".** Somebody changed copied code on `main`. Make that change in cmux, then
  restore the files here from the last sync commit by pull request.
- **"cmux now has X, and this repository has its own X".** Rename one of them.
- **The branch or the SDK moved in cmux.** Change `branch` or `path` in `CMUX_SOURCE` by pull request. The recorded
  commit must be in the new branch's history. If it is not, bring the code of a commit that is, in the same pull
  request, and name that commit in `CMUX_SOURCE`.
