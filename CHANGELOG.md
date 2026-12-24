# Changelog

All notable changes to this addon are documented here. Each release section is
used as the GitHub Release notes and as the CurseForge file changelog.

## [1.6.1] - 2026-12-24

- Fixed a manual-entry dialog error that could prevent the minimap skull button from loading. The dialog now starts empty every time and handles Enter/Escape correctly.
- 修复手动录入弹窗的错误（可能导致小地图骷髅按钮不显示）；弹窗现在每次打开都是空白，并修正回车和 Esc 的按键处理。

## [1.6.0] - 2026-12-24

- Added manual entry: the list window now has a “Manual Add” button, and `/vf add <name>` works as a shortcut. Manual entries keep their source and never fake a kill time or kill count.
- 新增手动录入：名单窗口增加“手动添加”按钮，也可用 `/vf add 名 姓`。手动条目会显示来源，不会伪造击杀时间或击杀次数。

## [1.5.2] - 2026-12-23

- Removed the `/vf test` debug command now that the addon is live. `/vf` and `/vf help` remain; unknown subcommands now show a short hint instead of opening the list.
- 正式上线后移除 `/vf test` 测试命令；`/vf` 和 `/vf help` 保留，输入未知子命令时会提示查看帮助。

## [1.5.1] - 2026-12-23

- Automated release pipeline (GitHub Actions): tests, addon zip build, GitHub Release and CurseForge upload. No in-game changes.
- 发布流程自动化（GitHub Actions）：自动测试、打包、创建 GitHub Release 并上传 CurseForge；游戏内功能无变化。

## [1.5.0] - 2026-12-15

- Restored rim-constrained dragging of the minimap button and fixed the movement speed by using the minimap's effective scale; the button follows the cursor along the minimap edge again.
- 恢复小地图按钮“贴着地图边缘拖动”，并改用小地图自身的缩放换算鼠标位置，修正拖动速度与方向。

## [1.4.0] - 2026-12-15

- Temporarily changed dragging to free 1:1 cursor movement (later superseded by the rim-constrained drag in 1.5.0).
- 曾短暂改为自由跟随鼠标的拖动方式（后续版本已恢复贴边拖动）。

## [1.3.0] - 2026-12-15

- Fixed a jump when a drag starts; dragging now begins from the button's current position.
- 修复开始拖动时图标跳动的问题，改为从当前位置开始拖动。

## [1.2.0] - 2026-12-15

- Left-button dragging now works on the minimap button, in addition to right-button dragging; finishing a left drag no longer opens the list by accident.
- 小地图按钮现在也支持左键拖动，左键拖动结束不会误触打开名单。

## [1.1.0] - 2026-12-15

- Added the skull button on the minimap rim: left-click opens/closes the grudge list; drag to move it around the minimap.
- 新增小地图外圈的骷髅按钮：左键打开/关闭仇人名单，拖动可调整位置。

## [1.0.0] - 2026-12-15

- First release: records enemy players who kill you in the open world, provides a grudge list, alerts you when a listed player is nearby, and lets you draw a skull above their nameplate.
- 首个版本：野外被敌对玩家击杀后自动记录仇人，提供仇人名单，再遇时弹窗提示并可标记姓名板骷髅。
