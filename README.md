# Git branch sync

`main` contains both sync stages and their configuration:

- `sp/` mirrors `sunnypilot/sunnypilot:master` to `hngta/openpilot:sp-release`. It verifies the SHA and stops if a fast-forward is not possible.
- `op/` applies `sp-release` to `sp-dev`, preserving dev commits. It stops on conflicts and never force-pushes.

GitHub Actions entry points stay in `.github/workflows/` and load scripts and configuration from the same commit as the running workflow. The first stage is scheduled daily at 09:17 Asia/Shanghai. Its successful completion triggers the second stage, including when no mirror push is needed. Both can also run manually from `main`. Direct pushes to `sp-release` do not trigger the second stage.
