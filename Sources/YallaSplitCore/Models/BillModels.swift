import Foundation

/// A participant at the restaurant table.
public struct Diner: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var colorIndex: Int

    public init(id: UUID = UUID(), name: String, colorIndex: Int = 0) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
    }

    /// Clean display name (falls back to "Convive" if blank).
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Convive" : trimmed
    }

    /// Up to 2 uppercase initials for avatar badges.
    public var initials: String {
        let words = displayName
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" })
            .filter { !$0.isEmpty }
        if words.count >= 2 {
            let first = words[0].prefix(1)
            let second = words[1].prefix(1)
            return "\(first)\(second)".uppercased()
        }
        return String(displayName.prefix(2)).uppercased()
    }
}

/// High-level item category for visual grouping and quick drink/shared filtering.
public enum ItemCategory: String, Codable, CaseIterable, Sendable {
    case food = "food"
    case drink = "drink"
    case dessert = "dessert"
    case shisha = "shisha"
    case other = "other"

    public var frenchLabel: String {
        switch self {
        case .food: return "Plat"
        case .drink: return "Boisson"
        case .dessert: return "Dessert"
        case .shisha: return "Chicha"
        case .other: return "Autre"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .food: return "fork.knife"
        case .drink: return "wineglass"
        case .dessert: return "birthday.cake"
        case .shisha: return "smoke"
        case .other: return "bag"
        }
    }
}

/// Defines how a single bill line item is assigned among diners.
/// Supports:
/// - Unassigned (`sharesByDiner` is empty)
/// - Solo assignment (`sharesByDiner` has 1 diner with weight 1)
/// - Shared across ALL diners or a SUBSET of diners (e.g. 3 out of 8 who shared sparkling water),
///   with either equal shares (all weights = 1) or custom portions (e.g. Karim: 2 glasses, Sarah: 1 glass).
public struct ItemAssignment: Codable, Equatable, Sendable {
    /// Maps Diner ID -> positive integer share weight (e.g. 1 for equal share, 2 for double portion).
    public var sharesByDiner: [UUID: Int]

    public init(sharesByDiner: [UUID: Int] = [:]) {
        // Keep only strictly positive weights
        self.sharesByDiner = sharesByDiner.filter { $0.value > 0 }
    }

    public static let unassigned = ItemAssignment()

    public static func solo(_ dinerID: UUID) -> ItemAssignment {
        ItemAssignment(sharesByDiner: [dinerID: 1])
    }

    public static func sharedEqually(among dinerIDs: [UUID]) -> ItemAssignment {
        var map: [UUID: Int] = [:]
        for id in dinerIDs {
            map[id] = 1
        }
        return ItemAssignment(sharesByDiner: map)
    }

    public var isAssigned: Bool {
        !sharesByDiner.isEmpty && totalWeight > 0
    }

    public var isShared: Bool {
        sharesByDiner.count > 1
    }

    public var assignedDinerIDs: Set<UUID> {
        Set(sharesByDiner.keys)
    }

    public var totalWeight: Int {
        sharesByDiner.values.reduce(0, +)
    }

    public var hasCustomWeights: Bool {
        sharesByDiner.values.contains { $0 > 1 }
    }

    public func weight(for dinerID: UUID) -> Int {
        sharesByDiner[dinerID] ?? 0
    }
}

/// A line item on the restaurant receipt (e.g., "Burrata Pizza", "3x Acqua Panna").
public struct BillItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// Quantity printed on the receipt (e.g. 1, 2, 3, or fractional 0.5 kg).
    public var quantity: Int
    /// Total gross line price in fils BEFORE bottom-line discounts and exclusive taxes.
    /// For example, if the line is "3x Peroni" for 135.00 AED total, `quantity = 3` and `lineTotalFils = 13500`.
    public var lineTotalFils: Int64
    public var category: ItemCategory
    public var assignment: ItemAssignment
    public var notes: String?

    public init(
        id: UUID = UUID(),
        name: String,
        quantity: Int = 1,
        lineTotalFils: Int64,
        category: ItemCategory = .food,
        assignment: ItemAssignment = .unassigned,
        notes: String? = nil
    ) {
        self.id = id
        self.name = name
        self.quantity = max(1, quantity)
        self.lineTotalFils = max(0, lineTotalFils)
        self.category = category
        self.assignment = assignment
        self.notes = notes
    }

    /// Approximate unit price in fils when `quantity > 1`.
    public var approximateUnitFils: Int64 {
        guard quantity > 1 else { return lineTotalFils }
        return Int64((Double(lineTotalFils) / Double(quantity)).rounded())
    }
}

/// Represents either a fixed AED amount in fils or a percentage (e.g. 7.0 for 7%).
public enum ValueMode: Codable, Equatable, Sendable {
    /// Exact amount printed on the bill in fils (e.g. 4200 for 42.00 AED).
    case fixed(fils: Int64)
    /// Percentage rate (e.g. 7.0 for 7% Municipality Fee, or 20.0 for 20% Zomato discount).
    case percentage(Double)

    public func resolvedFils(baseFils: Int64) -> Int64 {
        guard baseFils > 0 else {
            if case .fixed(let fils) = self {
                return max(0, fils)
            }
            return 0
        }
        switch self {
        case .fixed(let fils):
            return max(0, fils)
        case .percentage(let pct):
            guard pct.isFinite && pct > 0 else { return 0 }
            let raw = (Double(baseFils) * pct) / 100.0
            return max(0, Int64(raw.rounded(.toNearestOrAwayFromZero)))
        }
    }
}

/// Bottom-line discount (e.g. Entertainer 2-for-1, Zomato Gold 20%, Fazaa, Careem DineOut, Manager comp).
/// Prorated across all bill items according to their gross amounts.
public struct BillDiscount: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var label: String
    public var value: ValueMode

    public init(id: UUID = UUID(), label: String, value: ValueMode) {
        self.id = id
        self.label = label
        self.value = value
    }
}

/// Common UAE restaurant tax and fee categories.
public enum ChargeKind: String, Codable, CaseIterable, Sendable {
    case municipalityFee = "municipality_fee"   // Dubai 7% Municipality Fee
    case serviceCharge = "service_charge"       // 10% Restaurant / Hotel Service Charge
    case vat = "vat"                            // 5% UAE VAT
    case tourismOrDIFC = "tourism_difc_fee"     // Tourism Dirham / DIFC Authority Fee
    case deliveryOrOther = "other_fee"          // Corkage, cover, water, or POS rounding fee

    public var defaultFrenchLabel: String {
        switch self {
        case .municipalityFee: return "Municipality Fee (7%)"
        case .serviceCharge: return "Service Charge (10%)"
        case .vat: return "TVA / VAT UAE (5%)"
        case .tourismOrDIFC: return "Frais Tourisme / DIFC"
        case .deliveryOrOther: return "Autres frais"
        }
    }
}

/// A tax or fee printed at the bottom of the bill.
/// - When `isInclusive == false` (exclusive): added on top of the discounted item subtotal and prorated across items.
/// - When `isInclusive == true` (inclusive): already baked into menu item prices (informational line on receipt, NOT added twice).
public struct BillCharge: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: ChargeKind
    public var label: String
    public var value: ValueMode
    public var isInclusive: Bool

    public init(
        id: UUID = UUID(),
        kind: ChargeKind = .deliveryOrOther,
        label: String,
        value: ValueMode,
        isInclusive: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.value = value
        self.isInclusive = isInclusive
    }
}

/// Optional extra tip added on top of the printed bill (e.g. on card terminal).
public enum TipSplitStyle: String, Codable, CaseIterable, Sendable {
    case prorated = "prorated"   // Proportional to each person's consumption
    case equal = "equal"         // Split equally across participating diners

    public var frenchLabel: String {
        switch self {
        case .prorated: return "Au prorata"
        case .equal: return "À parts égales"
        }
    }
}

public struct TipConfig: Codable, Equatable, Sendable {
    public var value: ValueMode
    public var splitStyle: TipSplitStyle

    public init(value: ValueMode = .fixed(fils: 0), splitStyle: TipSplitStyle = .prorated) {
        self.value = value
        self.splitStyle = splitStyle
    }

    public static let none = TipConfig(value: .fixed(fils: 0), splitStyle: .prorated)

    public var isActive: Bool {
        switch value {
        case .fixed(let fils): return fils > 0
        case .percentage(let pct): return pct > 0
        }
    }
}

/// Complete receipt data extracted by Gemini AI (or entered/edited manually).
public struct BillReceipt: Codable, Equatable, Sendable {
    public var restaurantName: String
    public var currency: String
    public var items: [BillItem]
    public var discounts: [BillDiscount]
    public var charges: [BillCharge]
    /// If scanned from a physical receipt, the exact final "TOTAL" printed at the bottom of the bill (before extra card tip).
    /// Used as our primary reconciliation control against `sum(items) - discounts + exclusiveCharges`.
    public var printedGrandTotalFils: Int64?

    public init(
        restaurantName: String = "",
        currency: String = Money.defaultCurrencyCode,
        items: [BillItem] = [],
        discounts: [BillDiscount] = [],
        charges: [BillCharge] = [],
        printedGrandTotalFils: Int64? = nil
    ) {
        self.restaurantName = restaurantName
        self.currency = currency.isEmpty ? Money.defaultCurrencyCode : currency
        self.items = items
        self.discounts = discounts
        self.charges = charges
        self.printedGrandTotalFils = printedGrandTotalFils
    }
}

/// Full state of a restaurant bill-splitting session.
public struct BillSession: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var diners: [Diner]
    /// Optional ID of the diner who paid the restaurant card terminal (for "Who owes whom" summary).
    public var payerDinerID: UUID?
    public var receipt: BillReceipt
    public var tip: TipConfig

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        diners: [Diner] = [],
        payerDinerID: UUID? = nil,
        receipt: BillReceipt = BillReceipt(),
        tip: TipConfig = .none
    ) {
        self.id = id
        self.createdAt = createdAt
        self.diners = diners
        self.payerDinerID = payerDinerID
        self.receipt = receipt
        self.tip = tip
    }
}
