import Foundation

/// 把 MB 变成给人看的数字。1 GB = 1024 MB，和接口的算法一致。
struct DataAmount: Equatable, Sendable {
    let number: String
    let unit: String

    var text: String { "\(number) \(unit)" }

    /// 80.4 GB、5.27 GB、900 MB。超过 100 GB 也留一位小数，不然剩余和总量会看着一样。
    init(megabytes: Double) {
        let megabytes = max(0, megabytes)
        guard megabytes.rounded() >= 1024 else {
            number = String(format: "%.0f", megabytes.rounded())
            unit = "MB"
            return
        }
        number = Self.gigabytes(megabytes)
        unit = "GB"
    }

    private init(number: String, unit: String) {
        self.number = number
        self.unit = unit
    }

    /// 套餐总量：整数就不带小数点，写成「100 GB」。
    static func total(megabytes: Double) -> DataAmount {
        let amount = DataAmount(megabytes: megabytes)
        guard amount.unit == "GB", let dot = amount.number.firstIndex(of: "."),
              amount.number[amount.number.index(after: dot)...].allSatisfy({ $0 == "0" }) else { return amount }
        return DataAmount(number: String(amount.number[..<dot]), unit: "GB")
    }

    /// 柱状图上方的短写法：900M、1.56G。
    static func short(megabytes: Double) -> String {
        let amount = DataAmount(megabytes: megabytes)
        return amount.number + amount.unit.prefix(1)
    }

    private static func gigabytes(_ megabytes: Double) -> String {
        let value = megabytes / 1024
        if (value * 100).rounded() < 1000 { return String(format: "%.2f", (value * 100).rounded() / 100) }
        if (value * 10).rounded() < 1000 { return String(format: "%.1f", (value * 10).rounded() / 10) }
        let text = String(format: "%.1f", (value * 10).rounded() / 10)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}
