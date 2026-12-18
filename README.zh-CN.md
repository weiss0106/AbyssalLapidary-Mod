# GemFilter

[English](README.md) | 简体中文

《地渊珠宝匠》（Abyssal Lapidary）矿石仓库筛选模组，基于 [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua。

在仓库「自动整理设置」的「排序规则」右侧加入「筛选」窗口，不符合条件的石头会被隐藏。

| 筛选项 | 选项 |
| --- | --- |
| 破损 | 0% / ≤8% / 8%\~30% / >30% |
| 重量 | ≤7g / 7\~19g / 19\~27g / 27\~51g / >51g |
| 分类 | 12 个矿物大类、其他（未处理原石），可多选 |
| 颜色 | 游戏内颜色名、其他（未处理原石），可多选 |
| 名称 | 当前房间里的矿物名，可多选 |
| 品质 | 绝品 / 完美 / 卓越 / 优良 / 普通 / 粗劣，可多选 |
| 活化率 | 有 / 无 |

- 点漏斗按钮弹出筛选列表；旁边的清空按钮清除全部筛选
- 同一项多选时满足任一即可，不同项同时生效；自动整理后保持筛选；切换房间时清空
- 石头里有多种矿物时，分类、颜色、名称按品质最高的已鉴定矿物算；没有已鉴定矿物时按游戏的主要矿物
- `Ctrl+F` 清除筛选，`Ctrl+F6` 重建面板

## 安装
- 安装器：退出游戏后运行 Releases 里的安装器。没有 UE4SS 时会一并安装。
- 手动：把 [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases)（experimental 版）解压到 `GCMC\Binaries\Win64\`，再把 `GemFilter` 文件夹复制到 `Win64\ue4ss\Mods\`。

## 结构
| 文件 | 作用 |
| --- | --- |
| `main.lua` | 入口：面板接线、热键 |
| `adapter_ue4ss.lua` | 适配层：所有 UE4SS 调用 |
| `controller.lua` | 读取属性、应用筛选 |
| `filter_panel.lua` | 筛选面板状态 |
| `gem_logic.lua` | 属性读取与条件匹配 |
| `config.lua` | 配置 |

只有 `main.lua` 和 `adapter_ue4ss.lua` 依赖 UE4SS。

## TimePause

时间暂停模组。在「设置 → 游戏性」的「操作提示」下面加入「时间暂停」开关。

- 开启后加工、切面、打造饰品等操作不消耗游戏时间
- 睡觉和怀表照常推进时间
- 开关状态会保存，重启游戏后保持

安装：把 `TimePause` 文件夹复制到 `Win64\ue4ss\Mods\`（需要已安装 UE4SS）。

| 文件 | 作用 |
| --- | --- |
| `main.lua` | 入口 |
| `adapter_ue4ss.lua` | 适配层：所有 UE4SS 调用 |
| `time_pause.lua` | 开关状态与保存 |
| `config.lua` | 配置 |

## 测试与打包
```
lua5.4 tests/test_time_pause.lua
lua5.4 tests/test_gem_logic.lua
lua5.4 tests/test_filter_panel.lua
lua5.4 tests/test_controller.lua
installer/build.sh <payload目录> <输出目录>   # 需要 makensis，payload 结构见脚本开头
```
