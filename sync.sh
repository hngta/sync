#!/usr/bin/env bash
set -euo pipefail
export GIT_TERMINAL_PROMPT=0 LC_ALL=C

# Validate the entire file before making any remote changes.
jobs=()
line_no=0
repo_pattern='^[a-zA-Z0-9-]+/[a-zA-Z0-9_.-]+$'
valid_repo() {
  [[ $1 =~ $repo_pattern && ${1#*/} != . && ${1#*/} != .. ]]
}
valid_branch() {
  [[ $1 != -* ]] && git check-ref-format "refs/heads/$1"
}
while IFS= read -r line || [[ -n $line ]]; do
  ((++line_no))
  read -r src from dst to extra <<< "${line%$'\r'}"
  [[ -z $src || $src == '#'* ]] && continue
  if [[ -n $extra ]] || ! valid_repo "$src" || ! valid_repo "$dst" ||
     ! valid_branch "$from" || ! valid_branch "$to"; then
    echo "::error file=jobs.txt,line=$line_no::Expected: owner/repo source_branch owner/repo target_branch"
    exit 1
  fi
  jobs+=("$src $from $dst $to")
done < "$(dirname -- "${BASH_SOURCE[0]}")/jobs.txt"

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cat > "$work/askpass" <<'SH'
#!/usr/bin/env bash
case "$1" in
  Username*) printf '%s\n' x-access-token ;;
  Password*) printf '%s\n' "$SYNC_TOKEN" ;;
  *) exit 1 ;;
esac
SH
chmod 700 "$work/askpass"

summary() { printf '%s\n' "$*" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"; }

merge_job() (
  local src=$1 from=$2 dst=$3 to=$4
  local target="https://github.com/$dst.git" ref="refs/heads/$to"
  local source_sha dest_sha result tree remote_line verified rc=0
  summary "### $src:$from → $dst:$to"
  git init --bare --quiet "$work/repo-$5"
  cd "$work/repo-$5"
  git -c credential.helper= fetch --no-tags "https://github.com/$src.git" "refs/heads/$from"
  source_sha="$(git rev-parse --verify 'FETCH_HEAD^{commit}')"
  result=$source_sha
  remote_line="$(git -c credential.helper= ls-remote --exit-code --refs "$target" "$ref")" || rc=$?
  case "$rc" in
    0)
      git -c credential.helper= fetch --no-tags "$target" "$ref"
      dest_sha="$(git rev-parse --verify 'FETCH_HEAD^{commit}')"
      if [[ $remote_line != "$dest_sha"$'\t'"$ref" ]]; then
        echo "::error::Target changed during fetch. No push."
        exit 1
      fi
      if git merge-base --is-ancestor "$source_sha" "$dest_sha"; then
        summary "Already contains $source_sha. No push."
        exit 0
      fi
      if ! git merge-base --is-ancestor "$dest_sha" "$source_sha"; then
        if ! tree="$(git merge-tree --write-tree "$dest_sha" "$source_sha")"; then
          printf '%s\n' "$tree"
          echo "::error::Cannot merge cleanly. No push."
          exit 1
        fi
        result="$(git -c user.name='Branch Sync' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
          commit-tree "$tree" -p "$dest_sha" -p "$source_sha" -m "Merge $src:$from into $dst:$to")"
      fi
      git merge-base --is-ancestor "$dest_sha" "$result"
      ;;
    2) summary "Creating $ref at $source_sha." ;;
    *) echo "::error::Cannot read target (Git exit code $rc)."; exit "$rc" ;;
  esac
  git merge-base --is-ancestor "$source_sha" "$result"
  : "${SYNC_TOKEN:?Configure the SP_RELEASE_SYNC_TOKEN Actions secret}"
  GIT_ASKPASS="$work/askpass" git -c credential.helper= -c push.followTags=false \
    push --porcelain "$target" "$result:$ref"
  verified="$(git -c credential.helper= ls-remote --exit-code --refs "$target" "$ref")"
  if [[ $verified != "$result"$'\t'"$ref" ]]; then
    echo "::error::Post-push verification failed; expected $result."
    exit 1
  fi
  summary "Verified $result containing $source_sha."
)

for i in "${!jobs[@]}"; do
  read -r src from dst to <<< "${jobs[i]}"
  merge_job "$src" "$from" "$dst" "$to" "$i"
  rm -rf -- "$work/repo-$i"
done
