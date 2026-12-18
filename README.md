# Union-FileStorage

UnionX 的文件存储仓库，给聊天和开发者接口当图床用。

- **聊天**里小于 1MB 的文件走这里，按 `files/<YYYY-MM-DD>/<uuid>.<ext>` 存放，**保留 10 天**，Actions 每天自动清理过期目录
- **开发者接口**传的文件存在 `dev/`，**永久保留，不参与清理**
- 访问地址：`https://cdn.jsdelivr.net/gh/AoLanXiang/Union-FileStorage@main/files/...`
- 大于 1MB 的文件不放这里（国内拉 GitHub 大文件太慢），走 UnionX 自己的 KV

请不要手动往 `files/` 里提交内容，会被清理任务一起删掉。
