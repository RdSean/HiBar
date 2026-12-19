import Foundation

/// v1 的网站分类（coding / socialMedia / news …）已并入 `AppCategory`：App 和网站共用一套类别。
/// 旧数据里的字符串在 `AppCategory(storedValue:)` 中自动映射。保留这个别名只为兼容旧代码引用。
typealias WebCategory = AppCategory

extension AppCategory {
    /// 兼容 v1：WebCategory 曾需要映射到 AppCategory，现在两者是同一类型
    var appCategory: AppCategory { self }
}
