# Union-FileStorage

UnionX 的文件存储仓库，给聊天和开发者接口当图床用。

- 小于 1MB 的文件走这里，按 `files/<YYYY-MM-DD>/<uuid>.<ext>` 存放
- **文件保留 10 天**，GitHub Actions 每天自动清理过期目录
- 访问地址：`https://cdn.jsdelivr.net/gh/AoLanXiang/Union-FileStorage@main/files/...`
- 大于 1MB 的文件不放这里（国内拉 GitHub 大文件太慢），走 UnionX 自己的 KV

请不要手动往 `files/` 里提交内容，会被清理任务一起删掉。
