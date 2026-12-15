# 仇人名单（VendettaForever）

面向《魔兽世界：无限》（WoW: Forever，Interface 16001）的野外 PvP 插件：野外被敌对玩家击杀后自动记录仇人，之后在附近再次遇见时自动弹出提示，选择“是”即在对方姓名板上标记骷髅。

## 下载

前往 [Releases](https://github.com/Lenny1998/VendettaForever/releases/latest) 下载 `VendettaForever-1.5.0.zip`，或直接复制仓库中的 `VendettaForever/` 文件夹。

## 安装

1. 退出游戏。
2. 把 `VendettaForever` 文件夹复制到 `World of Warcraft\_forever_\Interface\AddOns\`。
3. 确认路径为 `...\AddOns\VendettaForever\VendettaForever.toc`。
4. 重启客户端，在角色选择界面启用“仇人名单”。

## 功能

- **自动记录**：野外被敌对玩家击杀后记录对方名字、最近击杀时间、次数和地点。
- **独立名单**：`/vf` 打开窗口，可查看详情、移除单个仇人、连续点击两次清空、拖动并保存位置。
- **小地图按钮**：小地图外圈默认右上方显示骷髅小圆钮；左键打开/关闭名单，左键或右键拖动时图标始终贴着小地图边缘，沿边缘跟随鼠标的速度和方向移动，松开后保存位置。
- **再次遇见提示**：仇人进入姓名板范围、成为目标或鼠标悬停目标时自动弹窗：

  > 当前有仇人在附近，是否标记？

- **骷髅标记**：选择“是”后在对方姓名板上方显示骷髅；离开 30 秒后再遇见会重新提示。
- **测试命令**：`/vf test` 弹出测试提示（不会写入名单）。

## 两个限制

- 无限服不允许插件读取战斗日志，击杀者来自游戏自带的“死亡回顾”；只记录**敌对玩家本人致命一击**，宠物或环境补刀不会被误记成玩家击杀。
- 游戏自带的团队标记接口已对插件封闭。骷髅是插件绘制在姓名板上方的图标，**只有自己可见**，不是团队标记。

附近提示依赖姓名板，请开启“显示敌方姓名板”和“总是显示姓名板”。

完整说明、记录规则、排错和限制见 [`VendettaForever/README.md`](VendettaForever/README.md)。

## 开发与测试

需要 Python 3.10+：

```bash
pip install lupa forever-lint
python tests/run_tests.py
forever-lint VendettaForever
```
