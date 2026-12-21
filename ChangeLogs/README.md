## 变更记录

本文件夹保存每个版本的变更记录，文件名与版本号一致（如 `1.0.0.md`）。

- 当前版本号以仓库根目录的 `version.txt` 为准。
- 每个 `ChangeLogs/<版本>.md` 的第一行必须是 `# <版本>`，正文就是该版本 GitHub Release 的内容。
- 发布新版本的流程见 `MAINTAINING.md`「发布与版本」；推送到 `main` 后由 `.github/workflows/release.yml` 校验并创建版本 Tag 与 Release。
