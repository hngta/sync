# Git branch sync

Edit [jobs.txt](jobs.txt) to define one merge per line:

```text
source_owner/repo source_branch target_owner/repo target_branch
```

Use spaces or tabs and short branch names. Blank lines and lines starting with
`#` are ignored. Invalid lines count as failed jobs without blocking valid ones. Jobs run
in file order, fetching each source afresh so that a later job can use a branch
updated by an earlier job. Prefix a job with `#` to disable it.

A missing target branch is created. Otherwise the script skips already merged
commits, fast-forwards when possible, or creates a two-parent merge commit with
the target as first parent. It never force-pushes and checks the remote SHA
after each push. Conflicts, unrelated histories and Git errors stop only the current job.
Later jobs still run against the current remote branches, even if an earlier
update failed. The log and Actions summary list each result. Up-to-date branches
count as successes; any failure makes the workflow fail after the last job.

[GitHub Actions](.github/workflows/sync.yml) loads the script and jobs from the
workflow revision daily at 09:00 Asia/Shanghai or on manual dispatch. Repositories
must be publicly readable. The existing `SP_RELEASE_SYNC_TOKEN` secret needs
write access to every target repository, including permission to update workflow
files if those change.

Run `bash test-sync.sh` for offline integration tests using temporary Git repositories.
