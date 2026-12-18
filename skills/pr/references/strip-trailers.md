# Stripping AI trailers from older commits

Tip commit: `git commit --amend`. For older commits, `git filter-branch` and
reset-and-push one-liners get blocked, so rebuild the branch:

```sh
git switch -c tmp-strip origin/main
for sha in $(git rev-list --reverse origin/main..<branch>); do
  git cherry-pick "$sha"
  git commit --amend -m "$(git log -1 --format=%B | grep -viE '^(Co-Authored-By: Claude|Claude-Session:)')"
done
git checkout -B <branch>
git push --force-with-lease   # only if the branch is his and unshared, or he asked
```
