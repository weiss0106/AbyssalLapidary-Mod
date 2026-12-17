-- config.lua：游戏对象名、属性读取方式、筛选档位、界面参数

return {
    version = "1.0",

    -- 每个仓库房间一个 StorageMgr；GetViewedStorage 返回当前查看的房间
    storageClass = "StorageMgr",
    viewedStorageFunction = "GetViewedStorage",

    -- 仓库里的石头：InStorage 为 true，且 CurrentStorageMgr 是当前房间
    itemSource = {
        class = "BP_VoxelWorldCtl_C",
        where = { InStorage = true },
        storageField = "CurrentStorageMgr",
    },

    -- 属性读取：call = 游戏函数名（out = 输出参数名），或 "@名字" 表示适配层里的自定义读取
    attributes = {
        damage     = { call = "GetDamagedRatio", out = "Value" },
        category   = { call = "@category" },
        color      = { call = "@mineral", pick = "color" },
        name       = { call = "@mineral", pick = "name" },
        activation = { call = "@activation" },
    },

    -- 未处理原石的分类和颜色名
    otherCategoryName = "其他",
    otherColorName = "其他",
    rockCategory = "岩石",
    rawOreRank = 2147483647,

    -- 游戏取不到颜色名时，按 sRGB 饱和度/明度（0~1）自行分类的阈值
    colorRules = { whiteMaxSaturation = 0.18, blackMaxValue = 0.2, pinkMaxSaturation = 0.6, pinkMinValue = 0.6 },

    -- 筛选栏按钮，按顺序排列。比例值 0~1，边界留 1e-6 的浮点余量
    filterPanel = {
        title = "筛选",
        buttons = {
            { key = "damage", title = "破损", kind = "range", ranges = {
                { text = "0%",     max = 1e-6 },
                { text = "≤8%",    min = 1e-6, minExclusive = true, max = 0.08 + 1e-6 },
                { text = "8%~30%", min = 0.08 + 1e-6, minExclusive = true, max = 0.30 + 1e-6 },
                { text = ">30%",   min = 0.30 + 1e-6, minExclusive = true },
            } },
            { key = "category", title = "分类", kind = "is" },
            { key = "color",    title = "颜色", kind = "is" },
            { key = "name",     title = "名称", kind = "is" },
            -- 与信息栏"活化率 +N%"一致，按四舍五入后的百分比分档；读不到的归"其他"
            { key = "activation", title = "活化率", kind = "range", ranges = {
                { text = "0%",     max = 0.005 },
                { text = "1%~99%", min = 0.005, max = 0.995 },
                { text = "100%",   min = 0.995, minExclusive = true },
                { text = "其他",   unknownOnly = true },
            } },
        },
    },

    -- 界面：筛选窗口放在原生"排序规则"窗口右边
    ui = {
        sortWindowName = "WBP_GCMCWindow_自动整理_排序规则",
        buttonWidth = 80,
        listButtonWidth = 80,
        listButtonHeight = 36,
        listMaxHeight = 260,
    },
}
