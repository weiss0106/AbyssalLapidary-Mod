return {
    version = "1.1",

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
        weight     = { call = "GetNetWeight", out = "Value" },
        category   = { call = "@category" },
        color      = { call = "@mineral", pick = "color" },
        name       = { call = "@mineral", pick = "name" },
        activation = { call = "@activation" },
        quality    = { call = "@quality" },
    },

    otherCategoryName = "其他",
    otherColorName = "其他",
    rockCategory = "岩石",
    rawOreRank = 2147483647,

    colorRules = { whiteMaxSaturation = 0.18, blackMaxValue = 0.2, pinkMaxSaturation = 0.6, pinkMinValue = 0.6 },

    filterPanel = {
        title = "筛选",
        noneText = "不限",
        countText = "%d 项",
        clearText = "清空",
        buttons = {
            { key = "damage", title = "破损", kind = "range", ranges = {
                { text = "0%",     max = 1e-6 },
                { text = "≤8%",    min = 1e-6, minExclusive = true, max = 0.08 + 1e-6 },
                { text = "8%~30%", min = 0.08 + 1e-6, minExclusive = true, max = 0.30 + 1e-6 },
                { text = ">30%",   min = 0.30 + 1e-6, minExclusive = true },
            } },
            { key = "weight", title = "重量", kind = "range", ranges = {
                { text = "≤7g",     max = 7.5 - 1e-6 },
                { text = "7~19g",   min = 7.5 - 1e-6, minExclusive = true, max = 19.5 - 1e-6 },
                { text = "19~27g",  min = 19.5 - 1e-6, minExclusive = true, max = 27.5 - 1e-6 },
                { text = "27~51g",  min = 27.5 - 1e-6, minExclusive = true, max = 51.5 - 1e-6 },
                { text = ">51g",    min = 51.5 - 1e-6, minExclusive = true },
            } },
            { key = "category", title = "分类", kind = "is", multi = true },
            { key = "color",    title = "颜色", kind = "is", multi = true },
            { key = "name",     title = "名称", kind = "is", multi = true },
            -- 品质等级 1~6：粗劣、普通、优良、卓越、完美、绝品
            { key = "quality", title = "品质", kind = "range", multi = true, ranges = {
                { text = "绝品", min = 6, max = 6 },
                { text = "完美", min = 5, max = 5 },
                { text = "卓越", min = 4, max = 4 },
                { text = "优良", min = 3, max = 3 },
                { text = "普通", min = 2, max = 2 },
                { text = "粗劣", min = 1, max = 1 },
            } },
            { key = "activation", title = "活化率", kind = "range", ranges = {
                { text = "有",   min = 0.005 },
                { text = "无",   max = 0.005, maxExclusive = true },
            } },
        },
    },

    ui = {
        sortWindowName = "WBP_GCMCWindow_自动整理_排序规则",
        buttonWidth = 90,
        listButtonWidth = 80,
        listButtonHeight = 36,
        listColumns = 2,
        listGap = 2,
        mainIcon = "filter.png",
        clearIcon = "filter_clear.png",
    },
}
