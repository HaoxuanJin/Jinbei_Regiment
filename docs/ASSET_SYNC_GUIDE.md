# 3D 美术资产版本管理与 Google Drive 协作指南

本项目采用 **「类 Git LFS 指针模式」**：**Git 管版本指针（`assets_lock.json`），Google Drive 管不可变对象库（`objects/`）**。既让 GitHub 保持几 MB 轻量化，又能让多名协作者安全地共同修改 3D 模型、支持分支切换、历史回滚与冲突检测。

## 工作原理

| 组件 | 存放位置 | 作用 |
| --- | --- | --- |
| `assets_lock.json` | **GitHub**（极小文本 JSON） | 记录当前 Git commit 对应的每个 `.glb` / PBR 贴图的精确 `sha256` 版本号 |
| `Jinbei_Regiment_Assets/objects/<前2位>/<sha256>.glb` | **Google Drive 共享目录** | **不可变对象库**：每次修改都会按新哈希保存一份，**永不覆盖旧版本** |
| `Jinbei_Regiment_Assets/raw_sources/` | **Google Drive 共享目录** | 原始高模、Blender `.blend` 源文件、散装贴图归档（程序协作者无需下载） |

### 为什么这样能解决多人共同开发冲突？
1. **不会静默覆盖**：A 和 B 同时改了同一个模型并各自 `push`，云盘 `objects/` 会同时保留 A 的哈希版本和 B 的哈希版本；两人合并 Git 代码时，`assets_lock.json` 会在该模型那一行触发清晰的 **Git Merge Conflict**，团队可明确决定保留哪一版（或重新合并后再 `push`）。
2. **分支与历史回滚 100% 同步**：切到任何旧分支或旧 commit 后，执行 `python tools/sync_assets.py pull`，会自动从云盘 `objects/` 拉回那个历史 commit 当时的模型版本。

---

## 新协作者上手（3 步）

1. 安装 **Google Drive 桌面端（Google Drive for Desktop）**，将团队共享的 `Jinbei_Regiment_Assets` 文件夹添加到「我的云端硬盘」（默认路径 `G:\我的云端硬盘\Jinbei_Regiment_Assets`）。
2. 克隆代码仓库：
   ```bash
   git clone https://github.com/HaoxuanJin/Jinbei_Regiment.git
   ```
3. 按当前分支的 `assets_lock.json` 一键拉取对应版本的 3D 与 PBR 资产：
   ```powershell
   python tools/sync_assets.py pull
   ```
   （若云盘路径不在默认位置，先运行一次 `python tools/sync_assets.py set-dir "你的路径"` 即可。）

---

## 协作者修改 / 新增 3D 素材的标准流程

1. 本地替换或新增 `.glb` / PBR 贴图（并在 Godot 中确认效果）。
2. 查看本地资产变更：
   ```powershell
   python tools/sync_assets.py status
   ```
3. 将新版本写入 Google Drive 不可变对象库并更新 `assets_lock.json`：
   ```powershell
   python tools/sync_assets.py push
   ```
   （如果删除了某个废弃资产，可加 `--prune` 从 `assets_lock.json` 中移除记录。）
4. **提交指针到 GitHub**：
   ```bash
   git add assets_lock.json assets/models/tripo/manifest.json
   git commit -m "[assets] 更新 xxx 模型"
   git push
   ```
5. 队友执行 `git pull` + `python tools/sync_assets.py pull` 即可无缝同步到最新精确版本。
