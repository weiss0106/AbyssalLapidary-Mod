# GemSorter：《地渊珠宝匠》矿石仓库筛选模组

给 Steam 游戏《地渊珠宝匠》（Abyssal Lapidary，Unreal Engine 5.7）做的 [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua 模组。
在游戏原生的「自动整理设置」窗口里，「排序规则」右边加一个「筛选」栏，不符合条件的石头隐藏。

## 功能
- 筛选项：破损、分类（12 个矿物大类）、颜色、名称（矿物名）、活化率，可同时生效
- 排序沿用游戏原生的 6 种规则；点「自动整理」后筛选自动重新生效
- 只处理当前查看的仓库房间，切换房间自动清空筛选
- 快捷键：`Ctrl+F` 清除筛选，`Ctrl+F6` 重建面板
- 界面复用游戏自己的控件（`WBP_ItemFilterBar` / `WBP_GCMCButton` 等），运行时创建，不改游戏资源和存档

## 安装
**一键安装**：在 Releases 下载 zip，退出游戏后运行里面的安装器。它会自动定位游戏目录，没有 UE4SS 时一并部署。

**手动安装**：
1. 从 [RE-UE4SS releases](https://github.com/UE4SS-RE/RE-UE4SS/releases)（experimental，支持 UE 5.7）下载 UE4SS，解压到 `GCMC\Binaries\Win64\`，使 `dwmapi.dll` 和 `ue4ss` 文件夹与 `GCMC-Win64-Shipping.exe` 同级。
2. 把本仓库的 `GemSorter` 文件夹复制到 `Win64\ue4ss\Mods\`。
3. 通过 Steam 启动游戏。

## 代码结构
越往下越通用。游戏以后有官方 Mod 接口时，只需重写上面两层。

| 文件 | 作用 | 依赖 UE4SS |
| --- | --- | --- |
| `GemSorter/Scripts/main.lua` | 入口：热键、面板接线、日志 | 是 |
| `GemSorter/Scripts/adapter_ue4ss.lua` | 适配层：找仓库、读属性、隐藏石头、创建原生控件 | 是 |
| `GemSorter/Scripts/controller.lua` | 流程：读属性、应用筛选 | 否 |
| `GemSorter/Scripts/filter_panel.lua` | 面板状态：档位、按钮文字、筛选条件 | 否 |
| `GemSorter/Scripts/gem_logic.lua` | 纯逻辑：属性计算、筛选、排序 | 否 |
| `GemSorter/Scripts/config.lua` | 字段名、档位、界面位置；`debugHotkeys = true` 打开调试热键 | 否 |

## 测试
```
lua5.4 tests/test_gem_logic.lua
lua5.4 tests/test_controller.lua
lua5.4 tests/test_filter_panel.lua
```

## 打包
`installer/build.sh <payload目录> <输出目录>`，需要 NSIS（`makensis`）。UE4SS 二进制不在仓库里，payload 结构见脚本开头。
