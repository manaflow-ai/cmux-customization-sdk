# Releasing

1. A change lands on `main` through a pull request with green CI and one review by a maintainer.
2. A maintainer on the release list tags the merge commit `MAJOR.MINOR.PATCH` (no `v`: SwiftPM reads it as is) with
   a signed annotated tag (`git tag -s`). MAJOR equals `remoteLayerProtocolVersion`; CI refuses a tag where it does not.
3. Tags are never moved or deleted (repository rule). A bad release gets a new patch tag.
4. The GitHub release lists the changes and the commit SHA: consumers pin the SHA, not the tag.
5. cmux takes it by a pull request in manaflow-ai/cmux that bumps the pinned version and revision.
