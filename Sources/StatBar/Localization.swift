import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case chinese = "zh-Hans"
    case english = "en"

    var id: String { rawValue }
    var title: String { self == .chinese ? "简体中文" : "English" }
    var locale: Locale { Locale(identifier: rawValue) }
}

enum L10n {
    private static let englishLabels = [
        "用户": "User", "系统": "System", "空闲": "Idle", "平均负载": "Load Average",
        "各核心": "Per-Core Usage", "单核心历史": "Per-Core History", "占用最高的进程": "Top Processes",
        "渲染器": "Renderer", "显存占用": "GPU Memory", "温度": "Temperature",
        "转速历史": "RPM History", "范围": "Range", "内存压力历史": "Memory Pressure History",
        "内存压力": "Memory Pressure", "严重": "Critical", "警告": "Warning", "正常": "Normal",
        "App 内存": "App Memory", "联动内存": "Wired Memory", "已压缩": "Compressed",
        "缓存文件": "Cached Files", "交换": "Swap", "卷宗": "Volume", "启动卷宗": "Startup Volume",
        "未挂载": "Not Mounted", "已用": "Used", "可用": "Available", "总容量": "Total Capacity",
        "接口": "Interface", "当前选择已下载": "Downloaded (selected interface)",
        "当前选择已上传": "Uploaded (selected interface)", "电量历史": "Battery History", "状态": "Status",
        "充电中": "Charging", "已接通电源": "On AC Power", "使用电池": "On Battery",
        "充满还需": "Time to Full", "剩余时间": "Time Remaining", "功率": "Power",
        "健康度": "Battery Health", "循环次数": "Cycle Count", "电池温度": "Battery Temperature",
        "热状态": "Thermal State", "轻微": "Fair", "危急": "Critical"
    ]

    static var language: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.chinese.rawValue) ?? .chinese
    }

    static var locale: Locale { language.locale }

    static func text(_ chinese: String, _ english: String) -> String {
        language == .english ? english : chinese
    }

    static func text(_ chinese: String, _ english: String, using locale: Locale) -> String {
        locale.identifier.lowercased().hasPrefix("en") ? english : chinese
    }

    static func text(_ chinese: String) -> String {
        text(chinese, using: locale)
    }

    static func text(_ chinese: String, using locale: Locale) -> String {
        locale.identifier.lowercased().hasPrefix("en") ? englishLabels[chinese] ?? chinese : chinese
    }
}
