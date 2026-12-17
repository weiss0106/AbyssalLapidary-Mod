return {
    version = "1.0",

    storageClass = "StorageMgr",
    viewedStorageFunction = "GetViewedStorage",

    itemSource = {
        class = "BP_VoxelWorldCtl_C",
        where = { InStorage = true },
        storageField = "CurrentStorageMgr",
    },

    -- call = 游戏函数名（out = 输出参数名），"@名字" = 适配层自定义读取
    attributes = {
        damage     = { call = "GetDamagedRatio", out = "Value" },
        category   = { call = "@category" },
        color      = { call = "@mineral", pick = "color" },
        name       = { call = "@mineral", pick = "name" },
        activation = { call = "@activation" },
    },

    otherCategoryName = "其他",
    otherColorName = "其他",
    rockCategory = "岩石",
    rawOreRank = 2147483647,

    colorRules = { whiteMaxSaturation = 0.18, blackMaxValue = 0.2, pinkMaxSaturation = 0.6, pinkMinValue = 0.6 },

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
            { key = "activation", title = "活化率", kind = "range", ranges = {
                { text = "0%",     max = 0.005 },
                { text = "1%~99%", min = 0.005, max = 0.995 },
                { text = "100%",   min = 0.995, minExclusive = true },
                { text = "其他",   unknownOnly = true },
            } },
        },
    },

    ui = {
        sortWindowName = "WBP_GCMCWindow_自动整理_排序规则",
        buttonWidth = 80,
        listButtonWidth = 80,
        listButtonHeight = 36,
        listMaxHeight = 260,
    },
}
