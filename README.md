# Ascension / 升格

《饥荒联机版》玩法模组。升格为持续世界加入敌人与角色成长、难度预设、按参战人数调整的 Boss 生命，以及重新设计的 Boss 连招和独立灾难招式。服务器负责战斗结算，每位连接的玩家需要同一版本来加载相应表现。

## 本地开发与试玩

1. 克隆仓库，从 `develop` 创建自己的修复或功能分支。
2. 将 `ascension/` 复制到本地 DST 安装的 `mods/` 下，确保 `mods/ascension/modinfo.lua` 可见。需要独立测试时，用单独目录放置该副本，并在测试世界只启用其中一份。专服与测试客户端使用同一份运行文件。
3. 在测试世界通过游戏内入口复现问题。记录实际游戏 Build、模组提交、配置和复现步骤。改到存档、客户端表现或兼容性时，验证对应路径，并说明使用了哪些测试条件。

## 源码导航

| 要找什么 | 从哪里开始 |
| --- | --- |
| 版本、玩家配置显示 | [`ascension/modinfo.lua`](ascension/modinfo.lua)，这里的 `version` 是模组版本的唯一声明 |
| 启动、引擎挂载及联机入口 | [`ascension/modmain.lua`](ascension/modmain.lua) |
| Boss 安装顺序 | [`scripts/ascension/boss_registry.lua`](ascension/scripts/ascension/boss_registry.lua) |
| 某只 Boss 的逻辑 | [Boss 目录](ascension/scripts/ascension/bosses/)下的 `<内部名称>/install.lua`，沿 `require` 找控制器、普通连招或 M7 |
| Boss 资源 | `install.lua` 中的 `Asset()` 和 `PrefabFiles`。随模组分发的动画在 [`anim/<归属名>/`](ascension/anim/)，特效实体入口在 [`scripts/prefabs/`](ascension/scripts/prefabs/) |
| 预设与配置生效规则 | [`scripts/ascension/config.lua`](ascension/scripts/ascension/config.lua) |

例如修改龙蝇时，从[龙蝇安装器](ascension/scripts/ascension/bosses/dragonfly/install.lua)进入 [`normal.lua`](ascension/scripts/ascension/bosses/dragonfly/normal.lua) 或 [`m7_fireflow.lua`](ascension/scripts/ascension/bosses/dragonfly/m7_fireflow.lua)。安装器登记的 [`asc_df_slice_fx`](ascension/scripts/prefabs/asc_df_slice_fx.lua) 声明了该特效所用的原版动画。暗影三王共用 [`shadow_chess/install.lua`](ascension/scripts/ascension/bosses/shadow_chess/install.lua)，遭遇接口在同目录的 [`encounter.lua`](ascension/scripts/ascension/bosses/shadow_chess/encounter.lua)。普通及悲惨蟾蜍共用 [`toadstool/install.lua`](ascension/scripts/ascension/bosses/toadstool/install.lua)。

## 提交改动

- 以 `develop` 为 PR 目标，`main` 用于正式版本。版本号由维护者在发布时调整。小修提升最后一位，新增 Boss 提升中间一位，主版本由作者决定。
- Lua 按 5.1 编写，使用四空格缩进、UTF-8 无 BOM、LF 和末尾换行。让格式整理与行为修改容易分别审查。提交前运行 `git diff --check`，并在 DST 中核对受影响的正常入口。
- 改动涉及 prefab、动画标识、配置键、存档字段、网络或跨模组事件时，在 PR 说明现有调用方与兼容影响。新增资源注明来源、使用位置和分发权限。
- PR 写明问题、影响、实际验证与未覆盖项。有专服验证或单客户端验证时，注明所用环境。GitHub 源码中的 [`ascension/`](ascension/) 是游戏运行目录，安装副本使用这一层。

## 许可与署名

《升格》项目原创部分以[非商业许可](LICENSE)提供，允许个人游玩、本地修改和在本仓库协作。游戏原生代码、资源及其他第三方材料适用各自的权利条款。随模组分发的部分动画包含对 DST 动作或原生符号的适配，DST 相关原始内容归 Klei Entertainment 所有。项目作者已取得 Klei 对《升格》在 GitHub 和 Steam 创意工坊非商业发布的许可。参见 [Klei 模组与用户内容指南](https://support.klei.com/hc/en-us/articles/360029556052-General-Mod-and-UGC-Guidelines)。
