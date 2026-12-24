# 仇人名单（VendettaForever）

面向《魔兽世界：无限》（WoW: Forever，Interface 16001）的野外 PvP 插件：野外被敌对玩家击杀后自动记录仇人，之后在附近再次遇见时自动弹出提示，选择“是”即在对方姓名板上标记骷髅。

## 下载

前往 [Releases](https://github.com/Lenny1998/VendettaForever/releases/latest) 下载 `VendettaForever-1.6.1.zip`，或直接复制仓库中的 `VendettaForever/` 文件夹。

## 安装

1. 退出游戏。
2. 把 `VendettaForever` 文件夹复制到 `World of Warcraft\_forever_\Interface\AddOns\`。
3. 确认路径为 `...\AddOns\VendettaForever\VendettaForever.toc`。
4. 重启客户端，在角色选择界面启用“仇人名单”。

## 功能

- **自动记录**：野外被敌对玩家击杀后记录对方名字、最近击杀时间、次数和地点。
- **独立名单**：`/vf` 打开窗口，可查看详情、移除单个仇人、连续点击两次清空、拖动并保存位置。
- **手动录入**：名单窗口点“手动添加”，或输入 `/vf add 名 姓`，可直接把玩家加入仇人名单；手动条目不会伪造击杀时间。
- **小地图按钮**：小地图外圈默认右上方显示骷髅小圆钮；左键打开/关闭名单，左键或右键拖动时图标始终贴着小地图边缘，沿边缘跟随鼠标的速度和方向移动，松开后保存位置。
- **再次遇见提示**：仇人进入姓名板范围、成为目标或鼠标悬停目标时自动弹窗：

  > 当前有仇人在附近，是否标记？

- **骷髅标记**：选择“是”后在对方姓名板上方显示骷髅；离开 30 秒后再遇见会重新提示。

## 两个限制

- 无限服不允许插件读取战斗日志，击杀者来自游戏自带的“死亡回顾”；只记录**敌对玩家本人致命一击**，宠物或环境补刀不会被误记成玩家击杀。
- 游戏自带的团队标记接口已对插件封闭。骷髅是插件绘制在姓名板上方的图标，**只有自己可见**，不是团队标记。

附近提示依赖姓名板，请开启“显示敌方姓名板”和“总是显示姓名板”。

完整说明、记录规则、排错和限制见 [`VendettaForever/README.md`](VendettaForever/README.md)。

## 发版流程（GitHub Release 自动，CurseForge 手动确认）

推送形如 `v1.6.1` 的 tag 后，[`.github/workflows/release.yml`](.github/workflows/release.yml) 会自动执行：

1. 运行 Lua 离线测试、Python 发布脚本测试和 `forever-lint` 静态检查；
2. 校验 tag、TOC `## Version`、`Core.lua` 的 `ns.VERSION` 三者一致；
3. 打包 `dist/VendettaForever-<version>.zip`，并从 `CHANGELOG.md` 提取对应版本的发布说明；
4. 创建 GitHub Release 并上传 zip。

**不会自动上传 CurseForge。** 等你实际进游戏测试确认没问题后，再到 GitHub Actions 手动运行 [`Publish to CurseForge`](.github/workflows/publish-curseforge.yml)：

- 输入要发布的 tag（例如 `v1.6.0`）；
- 在 `confirm` 输入框里键入 `PUBLISH`；
- 工作流会下载该 GitHub Release 里已经测试过的同一个 zip，再通过 CurseForge 官方 Upload API 上传到项目 **Grudge-WoWForever**（项目 ID `1891349`，写在插件 TOC 的 `## X-Curse-Project-ID` 中）。

### 首次配置（只需一次）

1. 在 [CurseForge 作者后台的 API Tokens 页面](https://authors.curseforge.com/#/settings/api-tokens) 生成一个用于该项目上传的 token。
2. 打开 GitHub 仓库的 **Settings → Secrets and variables → Actions → New repository secret**，名称填 `CF_API_TOKEN`，值填上一步的 token。
3. 可选：在 **Variables** 页新建 `CF_GAME_VERSION_NAMES`（默认 `1.60.1,1.60.2`），用逗号分隔要关联的无限服版本名。

### 发布新版本

1. 同时修改 `VendettaForever/VendettaForever.toc` 的 `## Version` 和 `VendettaForever/Core.lua` 的 `ns.VERSION`，两处必须一致。
2. 在 `CHANGELOG.md` 最上方新增对应版本的段落，写清中英文更新说明。
3. 提交并推送 `main`，然后创建并推送 tag：

   ```bash
   # 把 1.7.0 换成你要发布的新版本号（tag 必须与 TOC/Core 版本一致）
   git tag -a v1.7.0 -m "v1.7.0"
   git push origin v1.7.0
   ```

4. 在 GitHub 的 **Actions → Build GitHub Release** 中确认测试、打包和 GitHub Release 成功。
5. 进游戏测试新版本。确认没问题后，到 **Actions → Publish to CurseForge → Run workflow**，填入同一个 tag，并输入 `PUBLISH` 完成 CurseForge 上传。

> 如果 `Publish to CurseForge` 失败：先检查 Secret 是否配置正确，再重跑这个手动工作流。重跑前先查看 CurseForge 项目的 Files 页，避免“响应丢失但文件其实已上传”时产生重复文件。
>
> CurseForge 的 API 只负责上传文件和对应 changelog；项目简介、详情页正文、截图仍需在网页后台维护。

### 本地干跑与手动上传

```bash
python scripts/package_addon.py --version 1.6.1 --out-dir dist
python scripts/extract_changelog.py --version 1.6.1 --out dist/release-notes.md

# 只校验，不上传（没有 token 也可以）
python scripts/curseforge_upload.py --zip dist/VendettaForever-1.6.1.zip --version 1.6.1 --changelog-file dist/release-notes.md --dry-run

# 设置 token 后手动上传
# PowerShell: $env:CF_API_TOKEN = "你的 token"
python scripts/curseforge_upload.py --zip dist/VendettaForever-1.6.1.zip --version 1.6.1 --changelog-file dist/release-notes.md
```

## 开发与测试

需要 Python 3.10+：

```bash
pip install lupa==2.8 forever-lint==0.2.0
python tests/run_tests.py
python tests/test_scripts.py
forever-lint VendettaForever
```
