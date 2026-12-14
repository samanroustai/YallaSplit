import Foundation

/// Detailed pro-rata financial breakdown of a single item on the receipt.
public struct ItemCalculation: Identifiable, Equatable, Sendable {
    public let itemID: UUID
    public let name: String
    public let quantity: Int
    public let category: ItemCategory
    /// Menu price before bottom-line discounts & taxes.
    public let grossFils: Int64
    /// Pro-rata share of bottom-line discounts deducted from this item (>= 0).
    public let proratedDiscountFils: Int64
    /// Net price after discount (`grossFils - proratedDiscountFils`).
    public let netAfterDiscountFils: Int64
    /// Pro-rata share of exclusive UAE taxes & fees (Municipality 7%, Service 10%, VAT 5%, etc.) (>= 0).
    public let proratedTaxAndFeesFils: Int64
    /// Exact all-in amount proposed for this item (`grossFils - proratedDiscountFils + proratedTaxAndFeesFils`).
    /// Guarantee: `sum(all items' effectiveTotalFils) == calculatedBillTotalFils` down to 0.01 AED (1 fil).
    public let effectiveTotalFils: Int64
    public let assignment: ItemAssignment

    public var id: UUID { itemID }
}

/// One line inside a specific diner's personal itemized receipt.
public struct PersonItemLine: Identifiable, Equatable, Sendable {
    public let itemID: UUID
    public let itemName: String
    public let isShared: Bool
    /// Human-readable share label, e.g. "1/8", "1/3", "2/5", or "Solo".
    public let shareDescription: String
    public let grossShareFils: Int64
    public let discountShareFils: Int64
    public let taxAndFeesShareFils: Int64
    /// Exact all-in share for this diner on this item (`grossShareFils - discountShareFils + taxAndFeesShareFils`).
    public let effectiveShareFils: Int64

    public var id: UUID { itemID }
}

/// Complete financial summary for a single diner.
public struct PersonCalculation: Identifiable, Equatable, Sendable {
    public let diner: Diner
    public let lines: [PersonItemLine]
    /// Sum of `grossShareFils` across all items assigned to this diner.
    public let grossSubtotalFils: Int64
    /// Sum of `discountShareFils` across all items assigned to this diner.
    public let discountSavedFils: Int64
    /// Sum of `taxAndFeesShareFils` across all items assigned to this diner.
    public let taxAndFeesFils: Int64
    /// Exact bill amount owed before optional extra tip (`grossSubtotalFils - discountSavedFils + taxAndFeesFils`).
    public let billShareBeforeTipFils: Int64
    /// Share of optional extra tip (>= 0).
    public let tipShareFils: Int64
    /// Final total owed by this diner (`billShareBeforeTipFils + tipShareFils`).
    public let totalDueFils: Int64

    public var id: UUID { diner.id }
}

/// Explicit mathematical audit report checked on every calculation pass.
public struct ReconciliationReport: Equatable, Sendable {
    /// Sum of gross menu prices of all items.
    public let itemsGrossSubtotalFils: Int64
    /// Total effective discount applied (clamped to `itemsGrossSubtotalFils`).
    public let totalDiscountFils: Int64
    /// Net subtotal after discount (`itemsGrossSubtotalFils - totalDiscountFils`).
    public let netSubtotalAfterDiscountFils: Int64
    /// Sum of all exclusive (non-inclusive) taxes and fees.
    public let totalExclusiveChargesFils: Int64
    /// Sum of informational inclusive taxes (e.g. VAT already included in item prices).
    public let totalInclusiveChargesInfoFils: Int64
    /// Calculated bill total before extra tip (`netSubtotalAfterDiscountFils + totalExclusiveChargesFils`).
    public let calculatedBillTotalFils: Int64
    /// Sum of every item's `effectiveTotalFils` (Control #1: must equal `calculatedBillTotalFils`).
    public let sumOfProposedItemTotalsFils: Int64
    /// Optional printed total read from the paper receipt by Gemini AI.
    public let printedReceiptTotalFils: Int64?
    /// Difference between `calculatedBillTotalFils` and `printedReceiptTotalFils` (nil if no printed total set).
    public let receiptOCRDiscrepancyFils: Int64?
    /// Sum of `billShareBeforeTipFils` across all diners.
    public let assignedDinersBillSumFils: Int64
    /// Sum of `effectiveTotalFils` across items not yet assigned to any diner.
    public let unassignedItemsTotalFils: Int64
    public let unassignedItemsCount: Int
    /// Optional extra tip total.
    public let totalTipFils: Int64
    /// Final grand total including extra tip (`calculatedBillTotalFils + totalTipFils`).
    public let grandTotalWithTipFils: Int64
    /// Sum of `totalDueFils` across all diners.
    public let sumOfDinerFinalDuesFils: Int64

    /// Control #1: Does the sum of proposed all-in item prices match the bill total to the exact fil?
    public var isItemSumExact: Bool {
        sumOfProposedItemTotalsFils == calculatedBillTotalFils
    }

    /// Control #2: Does `sum(diners) + unassigned == calculatedBillTotal` to the exact fil?
    public var isAccountingBalanced: Bool {
        (assignedDinersBillSumFils + unassignedItemsTotalFils) == calculatedBillTotalFils &&
        (sumOfDinerFinalDuesFils + unassignedItemsTotalFils) == grandTotalWithTipFils
    }

    /// Control #3: If a printed receipt total is present, does our calculated bill total match it within 0 fils?
    public var matchesPrintedReceiptTotal: Bool {
        guard let diff = receiptOCRDiscrepancyFils else { return true }
        return diff == 0
    }

    /// True when every item is assigned to at least one existing diner AND all accounting checks pass with 0 fil error.
    public var isFullyAssignedAndReconciled: Bool {
        unassignedItemsCount == 0 &&
        unassignedItemsTotalFils == 0 &&
        isItemSumExact &&
        isAccountingBalanced &&
        sumOfDinerFinalDuesFils == grandTotalWithTipFils &&
        assignedDinersBillSumFils == calculatedBillTotalFils
    }
}

/// Resolved monetary value of a bottom-line discount for a specific receipt subtotal.
public struct ResolvedDiscount: Identifiable, Equatable, Sendable {
    public let discount: BillDiscount
    public let amountFils: Int64

    public var id: UUID { discount.id }

    public init(discount: BillDiscount, amountFils: Int64) {
        self.discount = discount
        self.amountFils = amountFils
    }
}

/// Resolved monetary value of a UAE tax or fee for a specific receipt net subtotal.
public struct ResolvedCharge: Identifiable, Equatable, Sendable {
    public let charge: BillCharge
    public let amountFils: Int64

    public var id: UUID { charge.id }

    public init(charge: BillCharge, amountFils: Int64) {
        self.charge = charge
        self.amountFils = amountFils
    }
}

/// Complete immutable output of `BillCalculator.calculate(session:)`.
public struct BillCalculationResult: Equatable, Sendable {
    public let items: [ItemCalculation]
    public let resolvedDiscounts: [ResolvedDiscount]
    public let resolvedCharges: [ResolvedCharge]
    public let people: [PersonCalculation]
    public let report: ReconciliationReport
}

/// Pure, deterministic, two-level pro-rata financial calculator for UAE restaurant bills.
public enum BillCalculator {

    public static func calculate(session: BillSession) -> BillCalculationResult {
        let receipt = session.receipt
        let validDinerIDs = Set(session.diners.map(\.id))
        let dinerIndexByID: [UUID: Int] = Dictionary(
            uniqueKeysWithValues: session.diners.enumerated().map { ($0.element.id, $0.offset) }
        )

        // 1. Gross item totals
        let grossWeights = receipt.items.map { max(0, $0.lineTotalFils) }
        let itemsGrossSubtotal = grossWeights.reduce(0, +)

        // 2. Resolve bottom-line discounts against gross subtotal (clamped so net subtotal >= 0)
        var rawDiscounts: [ResolvedDiscount] = []
        var remainingDiscountCap = itemsGrossSubtotal
        for discount in receipt.discounts {
            let requested = discount.value.resolvedFils(baseFils: itemsGrossSubtotal)
            let applied = min(remainingDiscountCap, max(0, requested))
            remainingDiscountCap -= applied
            rawDiscounts.append(ResolvedDiscount(discount: discount, amountFils: applied))
        }
        let totalDiscountFils = rawDiscounts.reduce(0) { $0 + $1.amountFils }
        let netSubtotalAfterDiscount = itemsGrossSubtotal - totalDiscountFils

        // Allocate total discount pro-rata across items based on grossWeights.
        // Since 0 <= totalDiscountFils <= sum(grossWeights), each itemDiscount[i] <= grossWeights[i] is mathematically guaranteed.
        let itemDiscounts = LargestRemainderAllocator.allocate(
            total: totalDiscountFils,
            weights: grossWeights
        )
        let itemNets: [Int64] = zip(grossWeights, itemDiscounts).map { gross, disc in
            max(0, gross - disc)
        }

        // 3. Resolve UAE taxes & charges (exclusive charges are added on top of netSubtotalAfterDiscount;
        //    inclusive charges are tracked for transparency without double-charging).
        var resolvedCharges: [ResolvedCharge] = []
        var totalExclusiveCharges: Int64 = 0
        var totalInclusiveChargesInfo: Int64 = 0

        for charge in receipt.charges {
            if charge.isInclusive {
                // For inclusive VAT (e.g. 5% included in gross/net price), if percentage mode, VAT inside price = net * rate / (100 + rate)
                let infoFils: Int64
                switch charge.value {
                case .fixed(let fils):
                    infoFils = max(0, fils)
                case .percentage(let pct):
                    if pct > 0 && netSubtotalAfterDiscount > 0 {
                        let extracted = (Double(netSubtotalAfterDiscount) * pct) / (100.0 + pct)
                        infoFils = max(0, Int64(extracted.rounded()))
                    } else {
                        infoFils = 0
                    }
                }
                totalInclusiveChargesInfo += infoFils
                resolvedCharges.append(ResolvedCharge(charge: charge, amountFils: infoFils))
            } else {
                let chargeFils = charge.value.resolvedFils(baseFils: netSubtotalAfterDiscount)
                totalExclusiveCharges += chargeFils
                resolvedCharges.append(ResolvedCharge(charge: charge, amountFils: chargeFils))
            }
        }

        // Allocate exclusive taxes & fees pro-rata across items based on post-discount net weights (fallback to grossWeights if net == 0)
        let taxAllocationWeights = netSubtotalAfterDiscount > 0 ? itemNets : grossWeights
        let itemTaxes = LargestRemainderAllocator.allocate(
            total: totalExclusiveCharges,
            weights: taxAllocationWeights
        )

        // 4. Build Level-1 ItemCalculations (Control #1: sum(effectiveTotalFils) == netSubtotalAfterDiscount + totalExclusiveCharges)
        var itemCalculations: [ItemCalculation] = []
        itemCalculations.reserveCapacity(receipt.items.count)

        for idx in receipt.items.indices {
            let item = receipt.items[idx]
            let gross = grossWeights[idx]
            let disc = itemDiscounts[idx]
            let net = itemNets[idx]
            let tax = itemTaxes[idx]
            let effective = net + tax

            // Filter assignment to only diners currently present in `session.diners`
            let validShares = item.assignment.sharesByDiner.filter { validDinerIDs.contains($0.key) && $0.value > 0 }
            let cleanAssignment = ItemAssignment(sharesByDiner: validShares)

            itemCalculations.append(
                ItemCalculation(
                    itemID: item.id,
                    name: item.name,
                    quantity: item.quantity,
                    category: item.category,
                    grossFils: gross,
                    proratedDiscountFils: disc,
                    netAfterDiscountFils: net,
                    proratedTaxAndFeesFils: tax,
                    effectiveTotalFils: effective,
                    assignment: cleanAssignment
                )
            )
        }

        let calculatedBillTotalFils = netSubtotalAfterDiscount + totalExclusiveCharges
        let sumOfProposedItemTotals = itemCalculations.reduce(0) { $0 + $1.effectiveTotalFils }

        // 5. Level-2 Allocation: Split each assigned item across its selected diners
        //    with cumulative rounding-bias balancing AND exact vertical component conservation:
        //    grossShare - discountShare + taxShare == effectiveShare for EVERY diner on EVERY item!
        var linesByDinerIndex: [[PersonItemLine]] = Array(repeating: [], count: session.diners.count)
        // Cumulative rounding bias per diner: sum(allocatedFils - exactQuotaFils)
        var cumulativeBias = Array(repeating: Double(0), count: session.diners.count)

        var unassignedItemsTotalFils: Int64 = 0
        var unassignedItemsCount = 0

        for itemCalc in itemCalculations {
            guard itemCalc.assignment.isAssigned else {
                unassignedItemsTotalFils += itemCalc.effectiveTotalFils
                unassignedItemsCount += 1
                continue
            }

            // Order participating diners deterministically by their order at the table (`session.diners`)
            let participants: [(dinerIndex: Int, dinerID: UUID, weight: Int64)] = itemCalc.assignment.sharesByDiner
                .compactMap { dinerID, weight -> (Int, UUID, Int64)? in
                    guard let idx = dinerIndexByID[dinerID], weight > 0 else { return nil }
                    return (idx, dinerID, Int64(weight))
                }
                .sorted { $0.dinerIndex < $1.dinerIndex }

            guard !participants.isEmpty else {
                unassignedItemsTotalFils += itemCalc.effectiveTotalFils
                unassignedItemsCount += 1
                continue
            }

            let participantWeights = participants.map(\.weight)
            let totalWeight = participantWeights.reduce(0, +)
            let participantPriorBiases = participants.map { cumulativeBias[$0.dinerIndex] }

            // 5a. Allocate effective all-in item price across participating diners with bias balancing
            let effectiveShares = LargestRemainderAllocator.allocate(
                total: itemCalc.effectiveTotalFils,
                weights: participantWeights,
                priorBias: participantPriorBiases
            )

            // Update cumulative bias for participating diners
            if totalWeight > 0 && itemCalc.effectiveTotalFils > 0 {
                for (localIdx, p) in participants.enumerated() {
                    let exactQuota = (Double(itemCalc.effectiveTotalFils) * Double(p.weight)) / Double(totalWeight)
                    cumulativeBias[p.dinerIndex] += Double(effectiveShares[localIdx]) - exactQuota
                }
            }

            // 5b. Decompose effectiveShares[k] = netShares[k] + taxShares[k] with 0 <= taxShares[k] <= effectiveShares[k]
            // Since 0 <= itemCalc.proratedTaxAndFeesFils <= itemCalc.effectiveTotalFils = sum(effectiveShares),
            // allocating tax using `effectiveShares` (or `participantWeights` when effective == 0) guarantees
            // 0 <= taxShares[k] <= effectiveShares[k] and netShares[k] >= 0!
            let taxWeights = itemCalc.effectiveTotalFils > 0 ? effectiveShares : participantWeights
            let taxShares = LargestRemainderAllocator.allocate(
                total: itemCalc.proratedTaxAndFeesFils,
                weights: taxWeights
            )
            let netShares: [Int64] = zip(effectiveShares, taxShares).map { eff, tax in
                eff - tax
            }

            // 5c. Allocate discountShares[k] >= 0 across participantWeights, and set grossShares[k] = netShares[k] + discountShares[k].
            // Guarantee:
            // - sum(grossShares) = sum(netShares) + sum(discountShares) = net + discount = grossFils
            // - grossShares[k] - discountShares[k] + taxShares[k] = netShares[k] + taxShares[k] = effectiveShares[k]!
            let discountShares = LargestRemainderAllocator.allocate(
                total: itemCalc.proratedDiscountFils,
                weights: participantWeights
            )
            let grossShares: [Int64] = zip(netShares, discountShares).map { net, disc in
                net + disc
            }

            let isShared = participants.count > 1
            for (localIdx, p) in participants.enumerated() {
                let shareDesc: String
                if !isShared {
                    shareDesc = "Solo"
                } else {
                    shareDesc = "\(p.weight)/\(totalWeight)"
                }

                let line = PersonItemLine(
                    itemID: itemCalc.itemID,
                    itemName: itemCalc.name,
                    isShared: isShared,
                    shareDescription: shareDesc,
                    grossShareFils: grossShares[localIdx],
                    discountShareFils: discountShares[localIdx],
                    taxAndFeesShareFils: taxShares[localIdx],
                    effectiveShareFils: effectiveShares[localIdx]
                )
                linesByDinerIndex[p.dinerIndex].append(line)
            }
        }

        // 6. Aggregate per-diner totals before optional tip
        let dinerPreTipTotals: [Int64] = linesByDinerIndex.map { lines in
            lines.reduce(0) { $0 + $1.effectiveShareFils }
        }
        let assignedDinersBillSum = dinerPreTipTotals.reduce(0, +)

        // 7. Optional Extra Tip allocation
        //    Base for percentage tip is `calculatedBillTotalFils` (or if items are partially assigned,
        //    note that tip is only allocated among diners when at least some items/diners exist;
        //    Wait: what if some items are unassigned and tip > 0? If all items are unassigned and tip > 0,
        //    Wait — to keep `sum(dinerFinalDues) + unassignedTotal == grandTotalWithTip` ALWAYS true:
        //    let's check! If tip is active and `session.diners` is non-empty, diners share the tip;
        //    what if `session.diners` is empty? Then `totalTipFils = 0` until diners exist!).
        let rawTipFils: Int64
        if session.diners.isEmpty || calculatedBillTotalFils == 0 && {
            if case .percentage = session.tip.value { return true }
            return false
        }() {
            rawTipFils = session.diners.isEmpty ? 0 : session.tip.value.resolvedFils(baseFils: calculatedBillTotalFils)
        } else {
            rawTipFils = session.tip.value.resolvedFils(baseFils: calculatedBillTotalFils)
        }

        let tipWeights: [Int64]
        switch session.tip.splitStyle {
        case .prorated:
            // Proportional to each diner's consumption (falls back to equal across diners if no items assigned yet)
            tipWeights = assignedDinersBillSum > 0
                ? dinerPreTipTotals
                : Array(repeating: 1, count: session.diners.count)
        case .equal:
            // Equal among active diners who ordered something (or all diners at table if nobody assigned yet)
            let activeMask = dinerPreTipTotals.map { $0 > 0 ? Int64(1) : Int64(0) }
            tipWeights = activeMask.contains(1)
                ? activeMask
                : Array(repeating: 1, count: session.diners.count)
        }

        let dinerTipShares = LargestRemainderAllocator.allocate(
            total: rawTipFils,
            weights: tipWeights,
            priorBias: cumulativeBias
        )
        let totalTipFils = dinerTipShares.reduce(0, +)

        // 8. Assemble PersonCalculation records
        var people: [PersonCalculation] = []
        people.reserveCapacity(session.diners.count)

        for idx in session.diners.indices {
            let diner = session.diners[idx]
            let lines = linesByDinerIndex[idx]
            let grossSum = lines.reduce(0) { $0 + $1.grossShareFils }
            let discSum = lines.reduce(0) { $0 + $1.discountShareFils }
            let taxSum = lines.reduce(0) { $0 + $1.taxAndFeesShareFils }
            let billShare = dinerPreTipTotals[idx]
            let tipShare = dinerTipShares[idx]

            people.append(
                PersonCalculation(
                    diner: diner,
                    lines: lines,
                    grossSubtotalFils: grossSum,
                    discountSavedFils: discSum,
                    taxAndFeesFils: taxSum,
                    billShareBeforeTipFils: billShare,
                    tipShareFils: tipShare,
                    totalDueFils: billShare + tipShare
                )
            )
        }

        let sumOfDinerFinalDues = people.reduce(0) { $0 + $1.totalDueFils }
        let grandTotalWithTip = calculatedBillTotalFils + totalTipFils

        let ocrDiscrepancy: Int64?
        if let printed = receipt.printedGrandTotalFils {
            ocrDiscrepancy = calculatedBillTotalFils - printed
        } else {
            ocrDiscrepancy = nil
        }

        let report = ReconciliationReport(
            itemsGrossSubtotalFils: itemsGrossSubtotal,
            totalDiscountFils: totalDiscountFils,
            netSubtotalAfterDiscountFils: netSubtotalAfterDiscount,
            totalExclusiveChargesFils: totalExclusiveCharges,
            totalInclusiveChargesInfoFils: totalInclusiveChargesInfo,
            calculatedBillTotalFils: calculatedBillTotalFils,
            sumOfProposedItemTotalsFils: sumOfProposedItemTotals,
            printedReceiptTotalFils: receipt.printedGrandTotalFils,
            receiptOCRDiscrepancyFils: ocrDiscrepancy,
            assignedDinersBillSumFils: assignedDinersBillSum,
            unassignedItemsTotalFils: unassignedItemsTotalFils,
            unassignedItemsCount: unassignedItemsCount,
            totalTipFils: totalTipFils,
            grandTotalWithTipFils: grandTotalWithTip,
            sumOfDinerFinalDuesFils: sumOfDinerFinalDues
        )

        return BillCalculationResult(
            items: itemCalculations,
            resolvedDiscounts: rawDiscounts,
            resolvedCharges: resolvedCharges,
            people: people,
            report: report
        )
    }
}
