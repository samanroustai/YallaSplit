import Foundation

/// Pure Swift, deterministic state reducer & business workflow store for `BillSession`.
/// Encapsulates all mutations (managing 8+ diners, editing items/discounts/taxes, splitting multi-qty lines,
/// sharing items across all or selected diners, and auto-reconciling OCR totals) so every user action can be unit-tested.
public struct BillSessionStore: Sendable, Equatable {
    public private(set) var session: BillSession

    public init(session: BillSession = BillSessionStore.makeDefaultSession()) {
        self.session = session
    }

    public static func makeDefaultSession(dinerCount: Int = 4) -> BillSession {
        let clamped = max(1, min(30, dinerCount))
        let diners = (0..<clamped).map { idx in
            let defaultName = idx < SampleDubaiBills.defaultEightFriends.count
                ? SampleDubaiBills.defaultEightFriends[idx]
                : "Ami \(idx + 1)"
            return Diner(name: defaultName, colorIndex: idx)
        }
        return BillSession(
            diners: diners,
            payerDinerID: diners.first?.id,
            receipt: BillReceipt()
        )
    }

    /// Always-up-to-date financial calculation and reconciliation report.
    public var calculation: BillCalculationResult {
        BillCalculator.calculate(session: session)
    }

    // MARK: - Step 1: Diners Management

    /// Adjusts total diner count (e.g. user taps "8 personnes" at the start of dinner).
    /// Preserves existing diner names and assignments when growing; cleans up removed diner IDs when shrinking.
    public mutating func setDinerCount(_ targetCount: Int, suggestedNames: [String] = SampleDubaiBills.defaultEightFriends) {
        let clamped = max(1, min(30, targetCount))
        let currentCount = session.diners.count
        if clamped == currentCount { return }

        if clamped > currentCount {
            for idx in currentCount..<clamped {
                let candidateName: String
                if idx < suggestedNames.count {
                    let preset = suggestedNames[idx]
                    let alreadyUsed = session.diners.contains { $0.displayName.caseInsensitiveCompare(preset) == .orderedSame }
                    candidateName = alreadyUsed ? "Personne \(idx + 1)" : preset
                } else {
                    candidateName = "Personne \(idx + 1)"
                }
                session.diners.append(Diner(name: candidateName, colorIndex: idx))
            }
            if session.payerDinerID == nil {
                session.payerDinerID = session.diners.first?.id
            }
        } else {
            let kept = Array(session.diners.prefix(clamped))
            let keptIDs = Set(kept.map(\.id))
            session.diners = kept
            purgeRemovedDiners(keeping: keptIDs)
        }
    }

    @discardableResult
    public mutating func addDiner(name: String) -> Diner {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Personne \(session.diners.count + 1)" : trimmed
        let diner = Diner(name: finalName, colorIndex: session.diners.count)
        session.diners.append(diner)
        if session.payerDinerID == nil {
            session.payerDinerID = diner.id
        }
        return diner
    }

    public mutating func renameDiner(id: UUID, newName: String) {
        guard let idx = session.diners.firstIndex(where: { $0.id == id }) else { return }
        session.diners[idx].name = newName
    }

    public mutating func removeDiner(id: UUID) {
        // Keep at least 1 diner so a session never becomes empty unexpectedly in UI
        guard session.diners.count > 1 else { return }
        session.diners.removeAll { $0.id == id }
        let keptIDs = Set(session.diners.map(\.id))
        purgeRemovedDiners(keeping: keptIDs)
    }

    public mutating func setPayer(dinerID: UUID?) {
        if let id = dinerID, session.diners.contains(where: { $0.id == id }) {
            session.payerDinerID = id
        } else {
            session.payerDinerID = nil
        }
    }

    // MARK: - Step 2: Receipt Loading & Editing

    /// Replaces the receipt (e.g. after Gemini AI scan or loading a Dubai sample bill) while keeping the table's diners intact.
    public mutating func loadReceipt(_ newReceipt: BillReceipt) {
        session.receipt = newReceipt
    }

    public mutating func setRestaurantName(_ name: String) {
        session.receipt.restaurantName = name
    }

    public mutating func setPrintedGrandTotal(fils: Int64?) {
        if let f = fils, f > 0 {
            session.receipt.printedGrandTotalFils = f
        } else {
            session.receipt.printedGrandTotalFils = nil
        }
    }

    @discardableResult
    public mutating func addItem(
        name: String,
        quantity: Int = 1,
        lineTotalFils: Int64,
        category: ItemCategory = .food
    ) -> BillItem {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = BillItem(
            name: cleanName.isEmpty ? "Article" : cleanName,
            quantity: max(1, quantity),
            lineTotalFils: max(0, lineTotalFils),
            category: category
        )
        session.receipt.items.append(item)
        return item
    }

    public mutating func updateItem(
        id: UUID,
        name: String? = nil,
        quantity: Int? = nil,
        lineTotalFils: Int64? = nil,
        category: ItemCategory? = nil
    ) {
        guard let idx = session.receipt.items.firstIndex(where: { $0.id == id }) else { return }
        if let name = name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                session.receipt.items[idx].name = trimmed
            }
        }
        if let quantity = quantity {
            session.receipt.items[idx].quantity = max(1, quantity)
        }
        if let lineTotalFils = lineTotalFils {
            session.receipt.items[idx].lineTotalFils = max(0, lineTotalFils)
        }
        if let category = category {
            session.receipt.items[idx].category = category
        }
    }

    public mutating func removeItem(id: UUID) {
        session.receipt.items.removeAll { $0.id == id }
    }

    /// Splits a multi-quantity item (e.g., "4x Mocktail Passione — 180.00 AED" or "3x Sliders — 100.00 AED")
    /// into `quantity` individual 1x items so each friend can select their own unit, while preserving the exact
    /// line total in fils (`sum(unitShares) == item.lineTotalFils`) via Largest Remainder!
    @discardableResult
    public mutating func splitMultiQuantityItemIntoUnits(itemID: UUID) -> [BillItem] {
        guard let idx = session.receipt.items.firstIndex(where: { $0.id == itemID }) else {
            return []
        }
        let original = session.receipt.items[idx]
        guard original.quantity > 1 && original.quantity <= 50 else {
            return [original]
        }

        let unitWeights = Array(repeating: Int64(1), count: original.quantity)
        let unitAmounts = LargestRemainderAllocator.allocate(
            total: original.lineTotalFils,
            weights: unitWeights
        )

        let splitItems: [BillItem] = unitAmounts.enumerated().map { unitIdx, fils in
            BillItem(
                name: "\(original.name) (#\(unitIdx + 1))",
                quantity: 1,
                lineTotalFils: fils,
                category: original.category,
                assignment: .unassigned
            )
        }

        session.receipt.items.replaceSubrange(idx...idx, with: splitItems)
        return splitItems
    }

    // MARK: - Discounts & UAE Taxes / Charges

    @discardableResult
    public mutating func addDiscount(label: String, value: ValueMode) -> BillDiscount {
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let disc = BillDiscount(label: clean.isEmpty ? "Remise" : clean, value: value)
        session.receipt.discounts.append(disc)
        return disc
    }

    public mutating func updateDiscount(id: UUID, label: String, value: ValueMode) {
        guard let idx = session.receipt.discounts.firstIndex(where: { $0.id == id }) else { return }
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        session.receipt.discounts[idx].label = clean.isEmpty ? "Remise" : clean
        session.receipt.discounts[idx].value = value
    }

    public mutating func removeDiscount(id: UUID) {
        session.receipt.discounts.removeAll { $0.id == id }
    }

    @discardableResult
    public mutating func addCharge(
        kind: ChargeKind,
        label: String? = nil,
        value: ValueMode,
        isInclusive: Bool = false
    ) -> BillCharge {
        let cleanLabel = (label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let charge = BillCharge(
            kind: kind,
            label: cleanLabel.isEmpty ? kind.defaultFrenchLabel : cleanLabel,
            value: value,
            isInclusive: isInclusive
        )
        session.receipt.charges.append(charge)
        return charge
    }

    public mutating func updateCharge(
        id: UUID,
        kind: ChargeKind? = nil,
        label: String? = nil,
        value: ValueMode? = nil,
        isInclusive: Bool? = nil
    ) {
        guard let idx = session.receipt.charges.firstIndex(where: { $0.id == id }) else { return }
        if let kind = kind {
            session.receipt.charges[idx].kind = kind
        }
        if let label = label {
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                session.receipt.charges[idx].label = trimmed
            }
        }
        if let value = value {
            session.receipt.charges[idx].value = value
        }
        if let isInclusive = isInclusive {
            session.receipt.charges[idx].isInclusive = isInclusive
        }
    }

    public mutating func removeCharge(id: UUID) {
        session.receipt.charges.removeAll { $0.id == id }
    }

    /// Quick preset for standard Dubai fine-dining taxes (7% Municipality Fee + 10% Service Charge + 5% VAT).
    /// Note: In Dubai where VAT applies on (Net + Muni + Service), 5% of 1.17 = 5.85% of Net!
    public mutating func applyStandardDubaiExclusiveTaxesPreset() {
        let calc = BillCalculator.calculate(session: session)
        let net = calc.report.netSubtotalAfterDiscountFils
        let muni = Int64((Double(net) * 0.07).rounded())
        let service = Int64((Double(net) * 0.10).rounded())
        let vatBase = net + muni + service
        let vat = Int64((Double(vatBase) * 0.05).rounded())

        session.receipt.charges = [
            BillCharge(kind: .municipalityFee, label: "Municipality Fee (7%)", value: .fixed(fils: muni), isInclusive: false),
            BillCharge(kind: .serviceCharge, label: "Service Charge (10%)", value: .fixed(fils: service), isInclusive: false),
            BillCharge(kind: .vat, label: "UAE VAT (5%)", value: .fixed(fils: vat), isInclusive: false)
        ]
    }

    /// If OCR had a minor rounding difference vs the printed total on the paper receipt, reconciles the bill
    /// to match `printedGrandTotalFils` to the exact fil by adding an explicit adjustment charge or discount.
    public mutating func reconcileToPrintedTotalIfNeeded() {
        let report = calculation.report
        guard let printed = report.printedReceiptTotalFils else { return }
        let current = report.calculatedBillTotalFils
        let diff = printed - current
        guard diff != 0 else { return }

        if diff > 0 {
            session.receipt.charges.append(
                BillCharge(
                    kind: .deliveryOrOther,
                    label: "Ajustement total ticket",
                    value: .fixed(fils: diff),
                    isInclusive: false
                )
            )
        } else {
            session.receipt.discounts.append(
                BillDiscount(
                    label: "Ajustement remise ticket",
                    value: .fixed(fils: abs(diff))
                )
            )
        }
    }

    // MARK: - Step 3: Item Assignment & Sharing

    /// Toggles a diner on an item:
    /// - If diner wasn't selected, adds them with weight 1 (creating a solo assignment if 1st person, or shared assignment if 2nd+ person!).
    /// - If diner was already selected, removes them.
    public mutating func toggleDiner(_ dinerID: UUID, forItem itemID: UUID) {
        guard session.diners.contains(where: { $0.id == dinerID }),
              let idx = session.receipt.items.firstIndex(where: { $0.id == itemID }) else {
            return
        }
        var shares = session.receipt.items[idx].assignment.sharesByDiner
        if shares[dinerID] != nil {
            shares.removeValue(forKey: dinerID)
        } else {
            shares[dinerID] = 1
        }
        session.receipt.items[idx].assignment = ItemAssignment(sharesByDiner: shares)
    }

    /// Assigns an item exclusively to a single diner (100% solo).
    public mutating func assignSolo(dinerID: UUID, forItem itemID: UUID) {
        guard session.diners.contains(where: { $0.id == dinerID }),
              let idx = session.receipt.items.firstIndex(where: { $0.id == itemID }) else {
            return
        }
        session.receipt.items[idx].assignment = .solo(dinerID)
    }

    /// Shares an item equally across ALL diners at the table (e.g. "Partager sur les 8 personnes").
    public mutating func shareWithEntireTable(itemID: UUID) {
        guard let idx = session.receipt.items.firstIndex(where: { $0.id == itemID }) else { return }
        let allIDs = session.diners.map(\.id)
        session.receipt.items[idx].assignment = .sharedEqually(among: allIDs)
    }

    /// Shares an item equally across a specific subset of diners (e.g. 3 out of 8 friends who shared sparkling water).
    public mutating func shareEqually(among dinerIDs: [UUID], forItem itemID: UUID) {
        guard let idx = session.receipt.items.firstIndex(where: { $0.id == itemID }) else { return }
        let validSet = Set(session.diners.map(\.id))
        let filtered = dinerIDs.filter { validSet.contains($0) }
        session.receipt.items[idx].assignment = .sharedEqually(among: filtered)
    }

    /// Sets custom portion weight for a diner on a shared item (e.g. Karim drank 2 glasses = weight 2, Sarah drank 1 = weight 1).
    /// Setting `weight <= 0` removes that diner from the item.
    public mutating func setShareWeight(_ weight: Int, forDiner dinerID: UUID, onItem itemID: UUID) {
        guard session.diners.contains(where: { $0.id == dinerID }),
              let idx = session.receipt.items.firstIndex(where: { $0.id == itemID }) else {
            return
        }
        var shares = session.receipt.items[idx].assignment.sharesByDiner
        if weight <= 0 {
            shares.removeValue(forKey: dinerID)
        } else {
            shares[dinerID] = min(99, weight)
        }
        session.receipt.items[idx].assignment = ItemAssignment(sharesByDiner: shares)
    }

    public mutating func clearAssignment(forItem itemID: UUID) {
        guard let idx = session.receipt.items.firstIndex(where: { $0.id == itemID }) else { return }
        session.receipt.items[idx].assignment = .unassigned
    }

    /// Shares all currently unassigned items equally across the entire table in 1 tap ("Partager le reste sur toute la table").
    public mutating func shareAllUnassignedItemsWithTable() {
        let allIDs = session.diners.map(\.id)
        guard !allIDs.isEmpty else { return }
        for idx in session.receipt.items.indices where !session.receipt.items[idx].assignment.isAssigned {
            session.receipt.items[idx].assignment = .sharedEqually(among: allIDs)
        }
    }

    // MARK: - Step 4: Tip & Reset

    public mutating func setTip(_ tip: TipConfig) {
        session.tip = tip
    }

    public mutating func resetForNewBill(keepDiners: Bool = true) {
        if keepDiners {
            session.receipt = BillReceipt()
            session.tip = .none
            session.createdAt = Date()
            session.id = UUID()
        } else {
            session = Self.makeDefaultSession()
        }
    }

    // MARK: - Private Cleanup

    private mutating func purgeRemovedDiners(keeping validIDs: Set<UUID>) {
        if let payer = session.payerDinerID, !validIDs.contains(payer) {
            session.payerDinerID = session.diners.first?.id
        }
        for idx in session.receipt.items.indices {
            let filtered = session.receipt.items[idx].assignment.sharesByDiner.filter { validIDs.contains($0.key) }
            session.receipt.items[idx].assignment = ItemAssignment(sharesByDiner: filtered)
        }
    }
}
