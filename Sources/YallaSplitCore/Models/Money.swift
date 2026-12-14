import Foundation

/// Exact monetary representation in UAE Fils (1 AED = 100 Fils) to eliminate
/// all floating-point rounding drift during pro-rata discount, tax, and shared-item splits.
public enum Money {
    public static let filsPerUnit: Int64 = 100
    public static let defaultCurrencyCode = "AED"

    /// Converts a Decimal amount in AED (e.g. 145.50) to integer fils (14550) using half-even / half-up standard POS rounding.
    public static func toFils(_ decimal: Decimal) -> Int64 {
        var scaled = decimal * Decimal(filsPerUnit)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    /// Converts a Double amount in AED to integer fils safely.
    public static func toFils(_ doubleValue: Double) -> Int64 {
        guard doubleValue.isFinite else { return 0 }
        return Int64((doubleValue * Double(filsPerUnit)).rounded(.toNearestOrAwayFromZero))
    }

    /// Parses a user-entered string (supports both "145.50" and French comma "145,50", plus currency labels like "AED 1,240.50") into integer fils.
    public static func parseFils(_ text: String) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Strip common currency tokens and spaces
        var cleaned = trimmed
            .replacingOccurrences(of: "AED", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "DHS", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "DH", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "د.إ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: " ", with: "")

        // Handle thousand separators vs decimal comma:
        // - If both ',' and '.' exist: e.g. "1,250.50" -> remove ',' or "1.250,50" -> swap
        if cleaned.contains(",") && cleaned.contains(".") {
            if let lastComma = cleaned.lastIndex(of: ","),
               let lastDot = cleaned.lastIndex(of: ".") {
                if lastComma > lastDot {
                    // European format: 1.250,50
                    cleaned = cleaned.replacingOccurrences(of: ".", with: "")
                        .replacingOccurrences(of: ",", with: ".")
                } else {
                    // US/UAE format: 1,250.50
                    cleaned = cleaned.replacingOccurrences(of: ",", with: "")
                }
            }
        } else if cleaned.contains(",") {
            // Check if comma is decimal separator (e.g. "45,5" or "45,50") vs thousands ("1,250")
            let parts = cleaned.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2 && parts[1].count <= 2 {
                cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
            } else {
                cleaned = cleaned.replacingOccurrences(of: ",", with: "")
            }
        }

        guard let decimal = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        return toFils(decimal)
    }

    /// Converts integer fils back to exact Decimal AED.
    public static func toDecimal(_ fils: Int64) -> Decimal {
        Decimal(fils) / Decimal(filsPerUnit)
    }

    /// Formats integer fils as a clean human-readable string, e.g. "145.50 AED" or "-20.00 AED".
    public static func format(
        _ fils: Int64,
        currency: String = defaultCurrencyCode,
        includeCurrency: Bool = true,
        showPositiveSign: Bool = false
    ) -> String {
        let isNegative = fils < 0
        let absFils: UInt64 = fils == Int64.min ? UInt64(Int64.max) + 1 : UInt64(abs(fils))
        let whole = absFils / UInt64(filsPerUnit)
        let fraction = absFils % UInt64(filsPerUnit)

        let wholeFormatted = formatGrouping(whole)
        let sign: String
        if isNegative {
            sign = "-"
        } else if showPositiveSign && fils > 0 {
            sign = "+"
        } else {
            sign = ""
        }

        let numberPart = String(format: "%@%@.%02llu", sign, wholeFormatted, fraction)
        return includeCurrency ? "\(numberPart) \(currency)" : numberPart
    }

    /// Formats whole integer part with standard comma grouping (e.g. 1,488) deterministically across locales.
    private static func formatGrouping(_ value: UInt64) -> String {
        let digits = Array(String(value))
        guard digits.count > 3 else { return String(digits) }
        var result: [Character] = []
        result.reserveCapacity(digits.count + digits.count / 3)
        for (idx, ch) in digits.reversed().enumerated() {
            if idx > 0 && idx % 3 == 0 {
                result.append(",")
            }
            result.append(ch)
        }
        return String(result.reversed())
    }
}
