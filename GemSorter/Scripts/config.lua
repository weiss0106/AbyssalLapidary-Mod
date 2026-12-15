-- config.lua
-- 字段和函数名来自 2026-12-14 的两次探测（GemSorter_dump.txt）。标【猜测】的还没在游戏里验证过。

return {
    -- 模组版本（发布包和日志里显示）
    version = "1.0",

    -- 仓库管理器的类名（UE4SS 里写类名时去掉 A/U 前缀）。
    -- 探测结果：OreStoragePages 只是总管，真正管格子和自动整理的是 StorageMgr（每个房间一个）。
    storageClass = "StorageMgr",
    -- 只处理玩家当前正在看的仓库房间：用 StorageMgr 的这个函数找到当前房间
    viewedStorageFunction = "GetViewedStorage",

    -- 仓库里的石头：场景里所有 BP_VoxelWorldCtl_C 对象中，InStorage 为 true、
    -- 并且 CurrentStorageMgr 指向当前房间的那些。
    itemSource = {
        mode = "findAll", class = "BP_VoxelWorldCtl_C",
        where = { InStorage = true },
        storageField = "CurrentStorageMgr",
    },

    -- 五个属性。两种写法：
    --   path = { "字段名" }                    直接读字段
    --   call = "函数名", out = "输出参数名"     调用游戏自己的函数（就是游戏界面显示用的值）
    --   call = "@名字"                         适配层里自定义的多步计算
    --   outs = 函数的输出参数总数（GetMajorMineral 有 3 个，只取其中的 MineralName）
    -- name 是控制台里显示的英文名（UE4SS 控制台显示不了中文），label 是中文说明。
    -- invert = true 表示取 1 - 值；scale 乘一个系数；order 是分类排序的自定义先后。
    attributes = {
        weight     = { name = "Weight",     label = "重量",   call = "GetNetWeight",    out = "Value", disabled = true },  -- 用户决定不筛重量
        damage     = { name = "Damage",     label = "破损",   call = "GetDamagedRatio", out = "Value" },
        -- 【猜测】杂质 = 1 - 纯度。GetPurity 没有参数，直接返回值
        impurity   = { name = "Impurity",   label = "杂质",   call = "GetPurity",       invert = true },
        -- 吸引力：从 Lua 调用 GetOreValue 会崩，暂时关掉（用户决定先跳过）
        attraction = { name = "Attraction", label = "吸引力", call = "@attraction", disabled = true },
        -- 分类/颜色/名称：借用游戏自动整理时给每块石头算的信息（BP_OreStorage_C:GetArrangeInfo）
        --   分类 = 12 个矿物大类之一（金刚石、刚玉、贵晶、水晶…），颜色 = ColorRank 分组，名称 = 矿物名
        category   = { name = "Category",   label = "分类",   call = "@arrange", pick = "category" },
        -- 颜色/名称：GetMajorMineral 第三个输出（主矿物资料）里的 Color 和中文 MineralName
        color      = { name = "Color",      label = "颜色",   call = "@mineral", pick = "color" },
        name       = { name = "Name",       label = "名称",   call = "@mineral", pick = "name" },
        -- 活化率：活化检测器组件的 CalculateActivationRatio（0~1）
        activation = { name = "Activation", label = "活化率", call = "@activation" },
        -- 诊断用：游戏整理时给的大类序号（未处理原矿 = 2147483647），不在面板上
        rank       = { name = "Rank",       label = "大类序号", call = "@arrange", pick = "rank" },
    },

    -- 颜色分类的阈值（sRGB 下的饱和度/明度，0~1）
    colorRules = { whiteMaxSaturation = 0.18, blackMaxValue = 0.2, pinkMaxSaturation = 0.6, pinkMinValue = 0.6 },

    -- 游戏内"筛选"面板：放在原生"自动整理设置"里"排序规则"的右边，每个按钮点一次换下一档
    -- damage / impurity 是 0~1 的比例，0.05 = 5%
    filterPanel = {
        title = "筛选",
        buttons = {
            -- 破损分四段，互不重叠：0%、大于 0 且 ≤8%、8%~30%、>30%（留一点浮点误差）
            { key = "damage",   title = "破损", kind = "range", ranges = {
                { text = "0%",  max = 1e-6 },
                { text = "≤8%", min = 1e-6, minExclusive = true, max = 0.08 + 1e-6 },
                { text = "8%~30%", min = 0.08 + 1e-6, minExclusive = true, max = 0.30 + 1e-6 },
                { text = ">30%", min = 0.30 + 1e-6, minExclusive = true },
            } },
            { key = "category", title = "分类", kind = "is" },
            { key = "color",    title = "颜色", kind = "is" },
            { key = "name",     title = "名称", kind = "is" },
            -- 活化率（替代杂质）。按实测分布分档：大多数是 0，加工后已活化的宝石约 100%，
            -- 原矿内部宝石在 8%~92% 之间，数量很少，所以中间只留一档（用户要求）。值与信息栏"活化率 +N%"一致，按四舍五入后的百分比分档。
            -- 读不到活化率的石头归"其他"。
            { key = "activation", title = "活化率", kind = "range", ranges = {
                { text = "0%",      max = 0.005 },
                { text = "1%~99%",  min = 0.005, max = 0.995 },
                { text = "100%",    min = 0.995, minExclusive = true },
                { text = "其他",    unknownOnly = true },
            } },
        },
    },

    -- 筛选条件（Ctrl+F 开关）。不写的属性不参与筛选。
    -- damage / impurity 是 0~1 的比例，0.1 = 10%。
    -- 诊断日志：每次读取时记录各属性读不到的数量和样例值
    diagnostics = false,
    -- 调试热键 Ctrl+F5/F7/F8（开发时用，发布版关闭）
    debugHotkeys = false,
    diagnosticsListAttr = "activation",

    -- 旧的热键筛选条件（现在由面板生成，留空）
    filters = {},

    -- 不命中筛选的石头："hide" 隐藏（再按 Ctrl+F 恢复）；"log" 只在控制台列出
    filterMode = "hide",

    -- 排序后怎么应用到仓库：
    --   "log"         只在控制台按顺序列出（现在只支持这个）
    --   "autoArrange" 调用游戏自带的自动整理（见 adapter_ue4ss.lua 的 apply_order，待实现）
    sortMode = "log",

    -- 探测（Ctrl+F8）时额外导出的对象：用来找“吸引力”
    -- follow = 往下再跟几层（例如信息面板 → 面板里正在显示的那块石头/宝石）
    -- Ctrl+F7 导出这些原生界面的控件树，用来找可复用的按钮和下拉框
    storageWidgetClasses = { "WBP_Storage_C", "WBP_ItemFilterBar_C", "WBP_GCMCComboBox_C" },
    -- Ctrl+F7 按这些关键字查找游戏函数并列出参数
    probeFunctionKeywords = { "Activation", "Activated" },
    widgetClassesToInspect = { "WBP_GCMCButton_C", "WBP_GCMCText_C", "WBP_GCMCWindow_C" },
    -- 界面插入位置（原生控件名，见 GemSorter_arrange.txt）
    ui = {
        sortWindowName = "WBP_GCMCWindow_自动整理_排序规则",
        sampleButtonName = "Button_排序规则_品质",
        -- 筛选按钮宽度（nil = 和原生图标按钮一样宽）
        buttonWidth = 80,
        -- 弹出列表里选项按钮的尺寸和列表最大高度（超出可滚动）
        listButtonWidth = 80,
        listButtonHeight = 36,
        listMaxHeight = 260,
    },
    arrangeFunctions = {
        "/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C:GetArrangeInfo",
        "/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C:GetArrangePriority",
        "/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C:GetArrangeQuote",
        "/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C:On_AutoArrange_Event",
        "/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C:UpdateLevel_AutoArrange",
        "/Game/AGCMC/OreAndGem/OreStorage/WBP_Storage.WBP_Storage_C:On_AutoArrange__DelegateSignature",
    },
    probeExtra = {
        { class = "WBP_InfoClickOre_C", follow = 1 },
        { class = "ShopAttractionSubsystem" },
        { path = "/Script/GCMC.Default__ShopAttractionLibrary" },
        { path = "/Script/GCMC.Default__MonolithBlueprintLibrary" },
        { path = "/Script/GCMC.Default__OreIntrinsicValueLibrary" },
        { class = "ShopAttractionWidget" },
    },

    -- Ctrl+F9 吸引力分步测试最多跑到第几步（1~3）。第 3 步要传 Map 参数，最可能是崩溃的那一步
    attractionTestStage = 2,

    -- 控制台里最多列出多少块
    maxListed = 30,
}
