return {
    version = "1.0",
    stateFile = "ue4ss/Mods/TimePause/state.txt",

    setting = {
        title = "时间暂停",
        detail = "开启后加工、打造饰品等操作不消耗游戏时间，睡觉和怀表照常推进时间。",
        offLabel = "关",
        onLabel = "开",
        -- 插在游戏性页这一行之后
        after = "Setting_InputHints_0",
    },
}
