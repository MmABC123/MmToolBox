import Foundation

public enum AppLanguage: String, CaseIterable, Sendable {
    case en
    case zh

    /// First launch follows the system: Chinese if the preferred language is any Chinese variant, else English.
    public static var systemDefault: AppLanguage {
        (Locale.preferredLanguages.first ?? "en").hasPrefix("zh") ? .zh : .en
    }

    public var strings: Strings {
        switch self {
        case .en: return .en
        case .zh: return .zh
        }
    }
}

/// Every user-facing string. Each language is a full instance, so a missing translation fails to compile.
public struct Strings: Sendable {
    // Metric labels
    public let cpu: String
    public let pressure: String
    public let temp: String
    public let gpu: String
    public let gpuUsage: @Sendable (Int) -> String
    public let network: String
    public let systemPower: @Sendable (Double) -> String

    // Thermal insight
    public let thermalFair: String
    public let thermalSerious: String
    public let thermalCritical: String
    public let heatSource: String
    public let throttled: String
    public let switchToApp: String
    public let quitProcess: String
    public let forceQuitProcess: String

    // Menu bar density
    public let densityCompact: String
    public let densityBalanced: String
    public let densityFull: String
    public let menuBarDensityHelp: String
    public let menuBarSection: String
    public let menuBarPresets: String
    public let menuBarShow: String
    public let menuBarItemCPU: String
    public let menuBarItemMemory: String
    public let menuBarItemCPUTemp: String
    public let menuBarItemGPUTemp: String
    public let menuBarItemFan: String
    public let menuBarItemPower: String
    public let menuBarItemNetwork: String
    public let menuBarItemMode: String
    public let menuBarWidth: @Sendable (Int) -> String
    public let menuBarNotchWarning: String

    // Fan
    public let fan: String
    public let auto: String
    public let cool: String
    public let chill: String
    public let manual: String
    public let min: String
    public let max: String
    public let stopped: String
    public let noFans: String
    public let unlockFan: String
    public let unlockHint: String
    public let autoRule: String
    public let coolRule: String
    public let chillRule: String
    public let curveMacOS: String
    /// Chart label for the extra speed the case / interior adds, in percent.
    public let curveLift: @Sendable (Int) -> String
    /// Label on the dimension line spanning the climb to full speed.
    public let curveClimb: String
    public let targetRPM: @Sendable (Int) -> String

    // Window
    public let last5Minutes: String
    public let temperature: String
    public let fiveMinutesAgo: String
    public let now: String
    public let openWindow: String
    public let pinWindow: String

    // Footer
    public let launchAtLogin: String
    public let quit: String

    // Status / errors
    public let errNotAuthorized: String
    public let errHelperMissing: String
    public let errAuthorization: @Sendable (String) -> String
    public let errCommand: @Sendable (String) -> String
    /// (current °C, resume below °C)
    public let emergencyManual: @Sendable (Int, Int) -> String
    /// (current °C, resume below °C)
    public let emergencyFullSpeed: @Sendable (Int, Int) -> String
    public let batteryAutoFan: String
    public let batteryPaused: String
    public let launchAtLoginFailed: @Sendable (String) -> String

    // Toolbox: archives
    public let toolbox: String
    public let archiveTool: String
    public let archiveDropHint: String
    public let openArchive: String
    public let openArchiveMessage: String
    public let archiveLoading: String
    /// (format, file count, unpacked size)
    public let archiveSummary: @Sendable (String, Int, String) -> String
    public let archiveEmpty: String
    public let columnName: String
    public let columnSize: String
    public let columnModified: String
    public let selectAll: String
    public let selectNone: String
    public let quickLook: String
    public let listHint: String
    public let preparingPreview: String
    public let previewFailed: @Sendable (String) -> String
    /// (ticked file count, their size)
    public let selectionSummary: @Sendable (Int, String) -> String
    public let nothingSelected: String
    public let extractTo: String
    public let changeDestination: String
    public let chooseDestinationPrompt: String
    public let extractAll: String
    public let extractSelected: String
    public let cancel: String
    public let extracting: @Sendable (Int) -> String
    public let extractedTo: @Sendable (String) -> String
    public let extractFailures: @Sendable (Int) -> String
    public let showInFinder: String
    public let passwordRequired: String
    public let passwordWrong: String
    public let password: String
    public let ok: String
    public let archiveUnreadable: @Sendable (String) -> String
    public let archiveWriteFailed: @Sendable (String) -> String
    public let archiveHeaderPassword: String

    public static let en = Strings(
        cpu: "CPU",
        pressure: "PRESSURE",
        temp: "TEMP",
        gpu: "GPU",
        gpuUsage: { "\($0)% busy" },
        network: "NETWORK",
        systemPower: { String(format: "%.1f W", $0) },
        thermalFair: "Running warm",
        thermalSerious: "Throttling",
        thermalCritical: "Heavy throttling",
        heatSource: "Heat source",
        throttled: "Throttled",
        switchToApp: "Show",
        quitProcess: "Quit",
        forceQuitProcess: "Force",
        densityCompact: "S",
        densityBalanced: "M",
        densityFull: "L",
        menuBarDensityHelp: "Menu bar width: Temp / CPU + Temp / Full",
        menuBarSection: "Menu bar",
        menuBarPresets: "Presets",
        menuBarShow: "Show",
        menuBarItemCPU: "CPU",
        menuBarItemMemory: "Memory",
        menuBarItemCPUTemp: "CPU temp",
        menuBarItemGPUTemp: "GPU temp",
        menuBarItemFan: "Fan speed",
        menuBarItemPower: "Power",
        menuBarItemNetwork: "Network",
        menuBarItemMode: "Fan mode",
        menuBarWidth: { "≈ \($0) pt" },
        menuBarNotchWarning: "May end up hidden behind the notch — try showing less",
        fan: "Fan",
        auto: "Auto",
        cool: "Cool",
        chill: "Chill",
        manual: "Manual",
        min: "Min",
        max: "Max",
        stopped: "stopped",
        noFans: "No fans — passively cooled",
        unlockFan: "Unlock fan control",
        unlockHint: "Asks for your administrator password once",
        autoRule: "Managed automatically by macOS",
        coolRule: "Always on · quiet · climbs gently from 90°C",
        chillRule: "Always ≥25% · case first · climbs from 85°C",
        curveMacOS: "Auto",
        curveLift: { "+\($0)% case" },
        curveClimb: "climb",
        targetRPM: { "Target ≈\($0) rpm" },
        last5Minutes: "Last 5 min",
        temperature: "Temp",
        fiveMinutesAgo: "−5 min",
        now: "now",
        openWindow: "Open window",
        pinWindow: "Keep on top",
        launchAtLogin: "Launch at login",
        quit: "Quit",
        errNotAuthorized: "Unlock fan control first",
        errHelperMissing: "mm-smc-helper not found. Run scripts/build_app.sh first.",
        errAuthorization: { "Authorization didn't finish: \($0)" },
        errCommand: { "Fan command failed: \($0)" },
        emergencyManual: { "Reached \($0)°C — fans at full speed, back to your setting below \($1)°C" },
        emergencyFullSpeed: { "Reached \($0)°C — fans at full speed until it's below \($1)°C" },
        batteryAutoFan: "Switched to battery — handed fans back to macOS",
        batteryPaused: "On battery — macOS has the fans until you plug in",
        launchAtLoginFailed: { "Couldn't change launch at login: \($0)" },
        toolbox: "Toolbox",
        archiveTool: "Unarchive",
        archiveDropHint: "drop an archive here or click to choose",
        openArchive: "Unarchive…",
        openArchiveMessage: "Choose an archive to look inside",
        archiveLoading: "Reading the archive…",
        archiveSummary: { "\($0) · \($1) files · \($2) unpacked" },
        archiveEmpty: "This archive is empty",
        columnName: "NAME",
        columnSize: "SIZE",
        columnModified: "MODIFIED",
        selectAll: "All",
        selectNone: "None",
        quickLook: "Quick Look",
        listHint: "Space or double-click to preview · ↩ ticks",
        preparingPreview: "Opening preview…",
        previewFailed: { "Couldn't preview: \($0)" },
        selectionSummary: { "\($0) ticked · \($1)" },
        nothingSelected: "Tick what you want to extract",
        extractTo: "Extract to",
        changeDestination: "Change…",
        chooseDestinationPrompt: "Extract Here",
        extractAll: "Extract all",
        extractSelected: "Extract ticked",
        cancel: "Cancel",
        extracting: { "Extracting… \($0)%" },
        extractedTo: { "Extracted to “\($0)”" },
        extractFailures: { "\($0) couldn't be extracted" },
        showInFinder: "Show in Finder",
        passwordRequired: "This archive has a password",
        passwordWrong: "Wrong password — try again",
        password: "Password",
        ok: "OK",
        archiveUnreadable: { "Couldn't read this archive: \($0)" },
        archiveWriteFailed: { "Couldn't write the files: \($0)" },
        archiveHeaderPassword: "Even the file list of this archive is password-protected, which isn't supported yet"
    )

    public static let zh = Strings(
        cpu: "CPU",
        pressure: "压力",
        temp: "温度",
        gpu: "GPU",
        gpuUsage: { "使用率 \($0)%" },
        network: "网络",
        systemPower: { String(format: "功耗 %.1f W", $0) },
        thermalFair: "温度偏高",
        thermalSerious: "正在降频",
        thermalCritical: "严重降频",
        heatSource: "热源",
        throttled: "降频",
        switchToApp: "切换",
        quitProcess: "退出",
        forceQuitProcess: "强退",
        densityCompact: "简",
        densityBalanced: "中",
        densityFull: "全",
        menuBarDensityHelp: "菜单栏宽度：仅温度 / CPU+温度 / 完整",
        menuBarSection: "菜单栏",
        menuBarPresets: "快速预设",
        menuBarShow: "显示内容",
        menuBarItemCPU: "CPU",
        menuBarItemMemory: "内存",
        menuBarItemCPUTemp: "CPU 温度",
        menuBarItemGPUTemp: "GPU 温度",
        menuBarItemFan: "风扇转速",
        menuBarItemPower: "功耗",
        menuBarItemNetwork: "网速",
        menuBarItemMode: "风扇模式",
        menuBarWidth: { "约 \($0) pt" },
        menuBarNotchWarning: "刘海屏上可能被挡住，建议精简",
        fan: "风扇",
        auto: "原厂",
        cool: "冷静",
        chill: "清凉",
        manual: "手动",
        min: "最低",
        max: "最大",
        stopped: "停转",
        noFans: "本机无风扇，被动散热",
        unlockFan: "解锁风扇控制",
        unlockHint: "只需输入一次管理员密码",
        autoRule: "由 macOS 原生温控自动调节",
        coolRule: "常驻低速 · 安静 · 90°C 起平缓加速",
        chillRule: "常驻 ≥25% · 机身优先 · 85°C 起加速",
        curveMacOS: "原厂",
        curveLift: { "机身 +\($0)%" },
        curveClimb: "爬升",
        targetRPM: { "目标 ≈\($0) rpm" },
        last5Minutes: "近 5 分钟",
        temperature: "温度",
        fiveMinutesAgo: "5 分钟前",
        now: "现在",
        openWindow: "打开窗口",
        pinWindow: "窗口置顶",
        launchAtLogin: "开机启动",
        quit: "退出",
        errNotAuthorized: "需要先解锁风扇控制",
        errHelperMissing: "找不到 mm-smc-helper，请先运行 scripts/build_app.sh",
        errAuthorization: { "授权未完成：\($0)" },
        errCommand: { "风扇指令失败：\($0)" },
        emergencyManual: { "温度达到 \($0)°C，风扇全速，降到 \($1)°C 以下后恢复手动转速" },
        emergencyFullSpeed: { "温度达到 \($0)°C，风扇全速，降到 \($1)°C 以下后恢复曲线" },
        batteryAutoFan: "已切换电池供电，风扇交还系统自动温控",
        batteryPaused: "电池供电中，暂由系统温控，接上电源后恢复",
        launchAtLoginFailed: { "开机启动设置失败：\($0)" },
        toolbox: "工具箱",
        archiveTool: "解压缩",
        archiveDropHint: "把压缩包拖到这里，或点击选择",
        openArchive: "解压缩…",
        openArchiveMessage: "选择要查看的压缩包",
        archiveLoading: "正在读取压缩包…",
        archiveSummary: { "\($0) · \($1) 个文件 · 解压后 \($2)" },
        archiveEmpty: "压缩包是空的",
        columnName: "名称",
        columnSize: "大小",
        columnModified: "修改时间",
        selectAll: "全选",
        selectNone: "全不选",
        quickLook: "预览",
        listHint: "空格或双击预览 · 回车勾选",
        preparingPreview: "正在打开预览…",
        previewFailed: { "无法预览：\($0)" },
        selectionSummary: { "已勾选 \($0) 个 · \($1)" },
        nothingSelected: "勾选要解压的内容",
        extractTo: "解压到",
        changeDestination: "更改…",
        chooseDestinationPrompt: "解压到这里",
        extractAll: "全部解压",
        extractSelected: "解压所选",
        cancel: "取消",
        extracting: { "正在解压… \($0)%" },
        extractedTo: { "已解压到「\($0)」" },
        extractFailures: { "有 \($0) 项没能解压" },
        showInFinder: "在访达中显示",
        passwordRequired: "这个压缩包设有密码",
        passwordWrong: "密码不对，再试一次",
        password: "密码",
        ok: "确定",
        archiveUnreadable: { "读不了这个压缩包：\($0)" },
        archiveWriteFailed: { "写入文件失败：\($0)" },
        archiveHeaderPassword: "这个压缩包连文件列表都加了密码，暂不支持"
    )
}
