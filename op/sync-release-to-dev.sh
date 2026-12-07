#!/usr/bin/env bash
set -euo pipefail
export GIT_TERMINAL_PROMPT=0 LC_ALL=C
source "$(dirname -- "${BASH_SOURCE[0]}")/sync.conf"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
git init --bare --quiet "$work/repo"
cd "$work/repo"
git -c credential.helper= fetch --no-tags "$remote" "refs/heads/$release:refs/sync/release" "refs/heads/$dev:refs/sync/dev"
source_sha="$(git rev-parse --verify 'refs/sync/release^{commit}')"
dev_sha="$(git rev-parse --verify 'refs/sync/dev^{commit}')"
summary() { printf '%s\n' "$*" | tee -a "$GITHUB_STEP_SUMMARY"; }
if git merge-base --is-ancestor "$source_sha" "$dev_sha"; then
  summary "$dev already contains $release ($source_sha). No push."
  exit 0
fi
if git merge-base --is-ancestor "$dev_sha" "$source_sha"; then
  result="$source_sha"
else
  if ! git merge-base "$dev_sha" "$source_sha" >/dev/null; then
    echo "::error::$release and $dev have no common ancestor. No push."
    exit 1
  fi
  if ! tree="$(git merge-tree --write-tree "$dev_sha" "$source_sha")"; then
    printf '%s\n' "$tree"
    echo "::error::Cannot merge $release ($source_sha) into $dev ($dev_sha) cleanly. No push."
    exit 1
  fi
  result="$(git -c user.name='Branch Sync' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' commit-tree "$tree" -p "$dev_sha" -p "$source_sha" -m "Merge $release into $dev")"
fi
git merge-base --is-ancestor "$dev_sha" "$result"
git merge-base --is-ancestor "$source_sha" "$result"
: "${SYNC_TOKEN:?Configure the existing SP_RELEASE_SYNC_TOKEN Actions secret}"
cat > "$work/askpass" <<'SH'
#!/usr/bin/env bash
case "$1" in
  Username*) printf '%s\n' x-access-token ;;
  Password*) printf '%s\n' "$SYNC_TOKEN" ;;
  *) exit 1 ;;
esac
SH
chmod 700 "$work/askpass"
if ! GIT_ASKPASS="$work/askpass" git -c credential.helper= -c push.followTags=false push --porcelain "$remote" "$result:refs/heads/$dev"; then
  echo "::error::Push to $dev failed. No force push or retry."
  exit 1
fi
verified="$(git -c credential.helper= ls-remote --exit-code --refs "$remote" "refs/heads/$dev")"
if [[ "$verified" != "$result"$'\t'"refs/heads/$dev" ]]; then
  echo "::error::$dev changed before post-push verification; expected $result."
  exit 1
fi
summary "Verified $dev at $result, containing $release ($source_sha) and previous $dev ($dev_sha)."
