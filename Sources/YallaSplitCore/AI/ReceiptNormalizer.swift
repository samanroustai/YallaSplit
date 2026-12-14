import Foundation

/// Post-OCR sanitizer and UAE tax/discount normalizer.
/// Ensures:
/// 1. Negative items (if Gemini placed a discount inside `items`) are converted into bottom-line `BillDiscount`s.
/// 2. Unit-price vs extended-line-total confusion on multi-quantity lines is auto-corrected when `printedSubtotal` confirms it.
/// 3. Inclusive vs exclusive UAE taxes (e.g. 5% VAT already included in menu prices vs 7% Municipality Fee + 10% Service Charge added on top)
///    are cross-checked against `printedGrandTotal` so taxes are NEVER double-charged or omitted.
public enum ReceiptNormalizer {

    public static func normalize(_ dto: RawParsedReceiptDTO) throws -> BillReceipt {
        var normalizedItems: [BillItem] = []
        var normalizedDiscounts: [BillDiscount] = []

        // First pass: separate genuine positive items from negative discount lines
        struct CandidateItem {
            var name: String
            var quantity: Int
            var unitFils: Int64?
            var lineFils: Int64
            var category: ItemCategory
        }

        var candidates: [CandidateItem] = []

        for rawItem in dto.items {
            let cleanName = rawItem.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { continue }
            guard rawItem.lineTotal.isFinite else { continue }

            let signedFils = Int64((rawItem.lineTotal * 100.0).rounded(.toNearestOrAwayFromZero))
            if signedFils < 0 {
                // Convert negative item line into a proper pro-rata discount
                normalizedDiscounts.append(
                    BillDiscount(
                        label: cleanName,
                        value: .fixed(fils: abs(signedFils))
                    )
                )
                continue
            }
            // Skip zero-priced modifier lines (e.g. "Medium Rare 0.00", "No Ice 0.00") unless all items are 0
            if signedFils == 0 {
                continue
            }

            let rawQty = rawItem.quantity ?? 1.0
            let qty: Int
            if rawQty.isFinite && rawQty >= 1.0 && abs(rawQty.rounded() - rawQty) < 0.05 {
                qty = max(1, Int(rawQty.rounded()))
            } else {
                qty = 1
            }

            let unitFils: Int64?
            if let u = rawItem.unitPrice, u.isFinite, u > 0 {
                unitFils = Money.toFils(u)
            } else {
                unitFils = nil
            }

            candidates.append(
                CandidateItem(
                    name: cleanName,
                    quantity: qty,
                    unitFils: unitFils,
                    lineFils: signedFils,
                    category: mapCategory(rawItem.category, itemName: cleanName)
                )
            )
        }

        guard !candidates.isEmpty else {
            throw GeminiServiceError.noItemsDetected
        }

        // Second pass: check if Gemini put unitPrice into lineTotal on multi-qty items when printedSubtotal is available
        if let printedSub = dto.printedSubtotal, printedSub.isFinite, printedSub > 0 {
            let printedSubFils = Money.toFils(printedSub)
            let asIsSum = candidates.reduce(Int64(0)) { $0 + $1.lineFils }

            if abs(asIsSum - printedSubFils) > 5 {
                // Check if multiplying lines where lineFils == unitFils && quantity > 1 matches printedSubtotal
                let multipliedCandidates = candidates.map { c -> CandidateItem in
                    if c.quantity > 1 {
                        if let u = c.unitFils, abs(u - c.lineFils) <= 2 {
                            var fixed = c
                            fixed.lineFils = c.lineFils * Int64(c.quantity)
                            return fixed
                        }
                    }
                    return c
                }
                let multipliedSum = multipliedCandidates.reduce(Int64(0)) { $0 + $1.lineFils }
                if abs(multipliedSum - printedSubFils) <= 5 {
                    candidates = multipliedCandidates
                }
            }
        }

        for c in candidates {
            normalizedItems.append(
                BillItem(
                    name: c.name,
                    quantity: c.quantity,
                    lineTotalFils: c.lineFils,
                    category: c.category
                )
            )
        }

        // Explicit discounts from DTO
        if let rawDiscounts = dto.discounts {
            for rawDisc in rawDiscounts {
                guard rawDisc.amount.isFinite else { continue }
                let fils = abs(Int64((rawDisc.amount * 100.0).rounded(.toNearestOrAwayFromZero)))
                let label = rawDisc.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanLabel = label.isEmpty ? "Remise" : label

                if fils > 0 {
                    normalizedDiscounts.append(
                        BillDiscount(label: cleanLabel, value: .fixed(fils: fils))
                    )
                } else if let pct = rawDisc.percentage, pct.isFinite, pct > 0 {
                    normalizedDiscounts.append(
                        BillDiscount(label: cleanLabel, value: .percentage(pct))
                    )
                }
            }
        }

        // Charges (Taxes & Fees)
        var normalizedCharges: [BillCharge] = []
        if let rawCharges = dto.charges {
            for rawCharge in rawCharges {
                let cleanLabel = rawCharge.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let kind = inferChargeKind(explicitKind: rawCharge.kind, label: cleanLabel)
                let finalLabel = cleanLabel.isEmpty ? kind.defaultFrenchLabel : cleanLabel
                let inclusiveFlag = rawCharge.isInclusive ?? inferInclusiveFromLabel(finalLabel)

                let amountFils = rawCharge.amount.isFinite ? Money.toFils(abs(rawCharge.amount)) : 0
                if amountFils > 0 {
                    normalizedCharges.append(
                        BillCharge(
                            kind: kind,
                            label: finalLabel,
                            value: .fixed(fils: amountFils),
                            isInclusive: inclusiveFlag
                        )
                    )
                } else if let pct = rawCharge.percentage, pct.isFinite, pct > 0 {
                    normalizedCharges.append(
                        BillCharge(
                            kind: kind,
                            label: finalLabel,
                            value: .percentage(pct),
                            isInclusive: inclusiveFlag
                        )
                    )
                }
            }
        }

        let printedGrandTotalFils: Int64?
        if let gt = dto.printedGrandTotal, gt.isFinite, gt > 0 {
            printedGrandTotalFils = Money.toFils(gt)
        } else {
            printedGrandTotalFils = nil
        }

        // Third pass: Smart UAE Inclusive/Exclusive Tax Subset Reconciliation!
        // In Dubai, receipts frequently list informational "5% VAT Included: 23.81" alongside exclusive "10% Service Charge: 45.00"
        // or vice versa. If `printedGrandTotalFils` is known and we have <= 8 charges, check if current `isInclusive` flags already
        // match `printedGrandTotalFils` (within 3 fils). If not, test all 2^K inclusive/exclusive combinations to see if an exact
        // combination matches the printed receipt total!
        if let targetTotal = printedGrandTotalFils, !normalizedCharges.isEmpty, normalizedCharges.count <= 8 {
            let grossSum = normalizedItems.reduce(Int64(0)) { $0 + $1.lineTotalFils }
            let totalDisc = min(
                grossSum,
                normalizedDiscounts.reduce(Int64(0)) { $0 + $1.value.resolvedFils(baseFils: grossSum) }
            )
            let netBase = grossSum - totalDisc

            let chargeAmounts = normalizedCharges.map { $0.value.resolvedFils(baseFils: netBase) }
            let currentExclusiveSum = zip(normalizedCharges, chargeAmounts).reduce(Int64(0)) { acc, pair in
                pair.0.isInclusive ? acc : (acc + pair.1)
            }

            if abs((netBase + currentExclusiveSum) - targetTotal) > 3 {
                // Search for a subset of charges that, treated as exclusive, hits `targetTotal` within <= 3 fils
                let count = normalizedCharges.count
                var bestMask: Int? = nil
                var bestDiff: Int64 = Int64.max

                for mask in 0..<(1 << count) {
                    var exclusiveSum: Int64 = 0
                    for bit in 0..<count {
                        if (mask & (1 << bit)) != 0 {
                            exclusiveSum += chargeAmounts[bit]
                        }
                    }
                    let diff = abs((netBase + exclusiveSum) - targetTotal)
                    if diff <= 3 && diff < bestDiff {
                        bestDiff = diff
                        bestMask = mask
                        if diff == 0 { break }
                    }
                }

                if let winningMask = bestMask {
                    for bit in 0..<count {
                        let isExclusive = (winningMask & (1 << bit)) != 0
                        normalizedCharges[bit].isInclusive = !isExclusive
                    }
                }
            }
        }

        let cleanCurrency = (dto.currency ?? Money.defaultCurrencyCode)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let finalCurrency = (cleanCurrency == "DHS" || cleanCurrency == "DH" || cleanCurrency.isEmpty)
            ? Money.defaultCurrencyCode
            : cleanCurrency

        return BillReceipt(
            restaurantName: (dto.restaurantName ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            currency: finalCurrency,
            items: normalizedItems,
            discounts: normalizedDiscounts,
            charges: normalizedCharges,
            printedGrandTotalFils: printedGrandTotalFils
        )
    }

    private static func mapCategory(_ raw: String?, itemName: String) -> ItemCategory {
        let token = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch token {
        case "drink", "drinks", "beverage", "beverages":
            return .drink
        case "dessert", "desserts", "sweet":
            return .dessert
        case "shisha", "hookah":
            return .shisha
        case "other":
            return .other
        case "food", "main", "starter":
            // Double-check common drink names in case LLM labeled water/cocktail as food
            if looksLikeDrink(itemName) { return .drink }
            return .food
        default:
            if looksLikeDrink(itemName) { return .drink }
            if looksLikeShisha(itemName) { return .shisha }
            if looksLikeDessert(itemName) { return .dessert }
            return .food
        }
    }

    private static func looksLikeDrink(_ name: String) -> Bool {
        let lower = name.lowercased()
        let keywords = [
            "acqua panna", "san pellegrino", "pellegrino", "evian", "perrier", "water", "eau ",
            "coca", "coke", "pepsi", "sprite", "espresso", "latte", "cappuccino", "tea ", "mojito",
            "negroni", "spritz", "mocktail", "cocktail", "peroni", "heineken", "prosecco", "champagne",
            "chardonnay", "cabernet", "merlot", "rosé", "rose glass", "fresh juice", "lemonade"
        ]
        return keywords.contains { lower.contains($0) }
    }

    private static func looksLikeShisha(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("shisha") || lower.contains("chicha") || lower.contains("hookah")
    }

    private static func looksLikeDessert(_ name: String) -> Bool {
        let lower = name.lowercased()
        let keywords = ["tiramisu", "cheesecake", "gelato", "sorbet", "fondant", "baklava", "kunafa", "creme brulee"]
        return keywords.contains { lower.contains($0) }
    }

    private static func inferChargeKind(explicitKind: String?, label: String) -> ChargeKind {
        let raw = (explicitKind ?? "").lowercased()
        if let matched = ChargeKind(rawValue: raw) {
            return matched
        }
        let lower = label.lowercased()
        if lower.contains("municip") || lower.contains("baladiya") || lower.contains("7%") {
            return .municipalityFee
        }
        if lower.contains("service") || lower.contains("svc") {
            return .serviceCharge
        }
        if lower.contains("vat") || lower.contains("tva") || lower.contains("tax") || lower.contains("ضريبة") {
            return .vat
        }
        if lower.contains("difc") || lower.contains("tourism") || lower.contains("authority") {
            return .tourismOrDIFC
        }
        return .deliveryOrOther
    }

    private static func inferInclusiveFromLabel(_ label: String) -> Bool {
        let lower = label.lowercased()
        return lower.contains("incl") || lower.contains("compris") || lower.contains("included")
    }
}
