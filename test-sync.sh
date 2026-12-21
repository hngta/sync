#!/usr/bin/env bash
set -euo pipefail
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cp "$(dirname -- "${BASH_SOURCE[0]}")/sync.sh" "$work/"
cd "$work"
export GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file
export SYNC_TOKEN=test GITHUB_STEP_SUMMARY="$work/summary"
git config --global url."file://$work/".insteadOf https://github.com/
git config --global user.name Test
git config --global user.email test@example.com
git init -q -b main upstream/source.git
git init -q --bare local/target.git
source_git() { git -C upstream/source.git "$@"; }
target_git() { git -C local/target.git "$@"; }
echo base > upstream/source.git/shared
source_git add shared
source_git commit -qm base
source_git switch -qc dev
echo dev > upstream/source.git/dev
source_git add dev
source_git commit -qm dev
source_git push -q "$work/local/target.git" dev
source_git switch -q main
echo upstream > upstream/source.git/shared
source_git commit -qam upstream
printf '# test\r\n\nupstream/source main local/target main  \r\nlocal/target main local/target dev' > jobs.txt
bash sync.sh
test "$(target_git rev-parse main)" = "$(source_git rev-parse main)"
merged="$(target_git rev-parse dev)"
test "$(target_git rev-parse dev^1)" = "$(source_git rev-parse dev)"
test "$(target_git rev-parse dev^2)" = "$(source_git rev-parse main)"
target_git cat-file -e dev:dev
bash sync.sh
test "$(target_git rev-parse dev)" = "$merged"

echo update > upstream/source.git/shared
source_git commit -qam update
printf '\ninvalid job\n' >> jobs.txt
if bash sync.sh; then exit 1; fi
test "$(target_git rev-parse main)" = "$(source_git rev-parse main^)"
echo 'upstream/source main local/target main' > jobs.txt
bash sync.sh
test "$(target_git rev-parse main)" = "$(source_git rev-parse main)"

source_git switch -q dev
echo conflict > upstream/source.git/shared
source_git commit -qam conflict
printf 'upstream/source dev local/target dev\nupstream/source main local/target skipped\n' > jobs.txt
if bash sync.sh; then exit 1; fi
test "$(target_git rev-parse dev)" = "$merged"
if target_git show-ref --verify --quiet refs/heads/skipped; then exit 1; fi
echo 'All sync tests passed.'
