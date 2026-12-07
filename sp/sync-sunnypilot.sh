#!/usr/bin/env bash
set -euo pipefail
export GIT_TERMINAL_PROMPT=0 LC_ALL=C
: "${SYNC_TOKEN:?Configure the SP_RELEASE_SYNC_TOKEN Actions secret}"
source "$(dirname -- "${BASH_SOURCE[0]}")/sync.conf"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
git init --bare --quiet "$work/repo"
cd "$work/repo"
git -c credential.helper= fetch --no-tags "$upstream" "$upstream_ref:refs/sync/upstream"
source_sha="$(git rev-parse --verify refs/sync/upstream^{commit})"
rc=0
dest_line="$(git -c credential.helper= ls-remote --exit-code --refs "$target" "$dest")" || rc=$?
case "$rc" in
  0)
    dest_sha="${dest_line%%$'\t'*}"
    if [[ "$dest_sha" == "$source_sha" ]]; then
      printf 'Already synchronized: %s\n' "$source_sha" >> "$GITHUB_STEP_SUMMARY"
      exit 0
    fi
    git -c credential.helper= fetch --no-tags "$target" "$dest:refs/sync/target"
    if [[ "$(git rev-parse --verify refs/sync/target^{commit})" != "$dest_sha" ]]; then
      echo '::error::sp-release changed during the check. Stopping without pushing.'
      exit 1
    fi
    if ! git merge-base --is-ancestor "$dest_sha" "$source_sha"; then
      echo "::error::Cannot fast-forward sp-release from $dest_sha to $source_sha. No push attempted."
      exit 1
    fi
    ;;
  2) echo 'sp-release does not exist; creating it at the upstream SHA.' ;;
  *) echo "::error::Cannot read sp-release (Git exit code $rc). No push attempted."; exit "$rc" ;;
esac
cat > "$work/askpass" <<'SH'
#!/usr/bin/env bash
case "$1" in
  Username*) printf '%s\n' x-access-token ;;
  Password*) printf '%s\n' "$SYNC_TOKEN" ;;
  *) exit 1 ;;
esac
SH
chmod 700 "$work/askpass"
if ! GIT_ASKPASS="$work/askpass" git -c credential.helper= -c push.followTags=false push --porcelain "$target" "$source_sha:$dest"; then
  echo '::error::Push failed. See the Git error above. No force push or retry.'
  exit 1
fi
verified="$(git -c credential.helper= ls-remote --exit-code --refs "$target" "$dest")"
if [[ "$verified" != "$source_sha"$'\t'"$dest" ]]; then
  echo "::error::Post-push verification failed; expected $source_sha and found ${verified%%$'\t'*}."
  exit 1
fi
printf 'Verified sp-release at upstream SHA %s\n' "$source_sha" >> "$GITHUB_STEP_SUMMARY"
