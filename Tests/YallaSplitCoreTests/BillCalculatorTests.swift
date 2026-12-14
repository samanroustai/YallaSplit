import Foundation
import Testing
#if canImport(YallaSplitCore)
@testable import YallaSplitCore
#else
@testable import YallaSplit
#endif

/// Deterministic SplitMix64 PRNG so fuzz tests are 100% reproducible across Linux and macOS Xcode.
private struct DeterministicRNG {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func int(in range: ClosedRange<Int>) -> Int {
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(nextUInt64() % span)
    }

    mutating func int64(in range: ClosedRange<Int64>) -> Int64 {
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int64(nextUInt64() % span)
    }

    mutating func bool() -> Bool {
        (nextUInt64() & 1) == 1
    }
}

@Suite("UAE Bill Calculator & Financial Controls Tests")
struct BillCalculatorTests {

    @Test("Control #1 & #2: Full 8-person Dubai dinner (Il Borro) with 15% discount, 7% Muni, 10% Service, 5% VAT,全-table & 3-of-8 shared items")
    func testEightPersonIlBorroFullReconciliation() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 8))
        store.loadReceipt(SampleDubaiBills.ilBorroJumeirahBill())

        let diners = store.session.diners
        #expect(diners.count == 8)

        // Items 0 & 1 (Burrata, Calamari): shared across ALL 8 people
        store.shareWithEntireTable(itemID: store.session.receipt.items[0].id)
        store.shareWithEntireTable(itemID: store.session.receipt.items[1].id)

        // Items 2..9 (8 main courses): 1 solo dish per person
        for personIdx in 0..<8 {
            let itemID = store.session.receipt.items[2 + personIdx].id
            store.assignSolo(dinerID: diners[personIdx].id, forItem: itemID)
        }

        // Item 10 (3x Acqua Panna 750ml — 105.00 AED): shared ONLY among 3 water drinkers (diners 0, 2, 5)
        let waterDrinkers = [diners[0].id, diners[2].id, diners[5].id]
        store.shareEqually(among: waterDrinkers, forItem: store.session.receipt.items[10].id)

        // Item 11 (4x Mocktail Passione — 180.00 AED): weighted sharing (diner 1 took 2, diner 3 took 1, diner 7 took 1)
        let mocktailID = store.session.receipt.items[11].id
        store.setShareWeight(2, forDiner: diners[1].id, onItem: mocktailID)
        store.setShareWeight(1, forDiner: diners[3].id, onItem: mocktailID)
        store.setShareWeight(1, forDiner: diners[7].id, onItem: mocktailID)

        // Item 12 (2x Tiramisu — 130.00 AED): shared among 5 dessert lovers (diners 0, 1, 3, 4, 6)
        let dessertLovers = [diners[0].id, diners[1].id, diners[3].id, diners[4].id, diners[6].id]
        store.shareEqually(among: dessertLovers, forItem: store.session.receipt.items[12].id)

        let result = store.calculation
        let report = result.report

        // Exact receipt totals
        #expect(report.itemsGrossSubtotalFils == 201_500)      // 2,015.00 AED
        #expect(report.totalDiscountFils == 30_225)            // -302.25 AED
        #expect(report.netSubtotalAfterDiscountFils == 171_275)// 1,712.75 AED
        #expect(report.totalExclusiveChargesFils == 39_137)    // 119.89 + 171.28 + 100.20 = 391.37 AED
        #expect(report.calculatedBillTotalFils == 210_412)     // 2,104.12 AED
        #expect(report.sumOfProposedItemTotalsFils == 210_412) // Control #1: sum of item prices == bill total!
        #expect(report.isItemSumExact)
        #expect(report.matchesPrintedReceiptTotal)
        #expect(report.isFullyAssignedAndReconciled)
        #expect(report.sumOfDinerFinalDuesFils == 210_412)

        // Verify non-water-drinkers (e.g. diner 1, 3, 4, 6, 7) do NOT have Acqua Panna on their bill
        let waterItemID = store.session.receipt.items[10].id
        for idx in [1, 3, 4, 6, 7] {
            let hasWater = result.people[idx].lines.contains { $0.itemID == waterItemID }
            #expect(!hasWater)
        }
        for idx in [0, 2, 5] {
            let waterLine = result.people[idx].lines.first { $0.itemID == waterItemID }
            #expect(waterLine != nil)
            #expect(waterLine?.shareDescription == "1/3")
        }

        // Verify vertical conservation for EVERY single person
        for person in result.people {
            #expect(person.grossSubtotalFils - person.discountSavedFils + person.taxAndFeesFils == person.billShareBeforeTipFils)
            #expect(person.lines.reduce(0) { $0 + $1.effectiveShareFils } == person.billShareBeforeTipFils)
            #expect(person.discountSavedFils > 0)
            #expect(person.taxAndFeesFils > 0)
        }

        // Verify horizontal conservation across all 8 people for EVERY sub-component
        #expect(result.people.reduce(0) { $0 + $1.grossSubtotalFils } == report.itemsGrossSubtotalFils)
        #expect(result.people.reduce(0) { $0 + $1.discountSavedFils } == report.totalDiscountFils)
        #expect(result.people.reduce(0) { $0 + $1.taxAndFeesFils } == report.totalExclusiveChargesFils)
    }

    @Test("VAT-Inclusive Dubai Marina bill never double-charges VAT while applying pro-rata discount")
    func testMarinaVATInclusiveBill() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 4))
        store.loadReceipt(SampleDubaiBills.marinaVATInclusiveBill())
        store.shareAllUnassignedItemsWithTable()

        let report = store.calculation.report
        #expect(report.itemsGrossSubtotalFils == 50_000)       // 500.00 AED
        #expect(report.totalDiscountFils == 10_000)            // -100.00 AED Fazaa
        #expect(report.totalExclusiveChargesFils == 0)         // 0 exclusive tax added!
        #expect(report.totalInclusiveChargesInfoFils == 1_905) // 19.05 AED informational VAT
        #expect(report.calculatedBillTotalFils == 40_000)      // 400.00 AED exact!
        #expect(report.isFullyAssignedAndReconciled)
        #expect(store.calculation.people.map(\.totalDueFils) == [10_000, 10_000, 10_000, 10_000])
    }

    @Test("Discount exceeding bill subtotal clamps safely to 0.00 AED without negative item prices")
    func testOversizedVoucherDiscountClamping() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 3))
        let i1 = store.addItem(name: "Pasta", lineTotalFils: 9_500)
        let i2 = store.addItem(name: "Water", lineTotalFils: 2_500)
        store.addDiscount(label: "Gift Voucher 500 AED", value: .fixed(fils: 50_000))
        store.assignSolo(dinerID: store.session.diners[0].id, forItem: i1.id)
        store.shareWithEntireTable(itemID: i2.id)

        let calc = store.calculation
        #expect(calc.report.itemsGrossSubtotalFils == 12_000)
        #expect(calc.report.totalDiscountFils == 12_000)
        #expect(calc.report.calculatedBillTotalFils == 0)
        #expect(calc.items.allSatisfy { $0.effectiveTotalFils == 0 && $0.netAfterDiscountFils == 0 })
        #expect(calc.people.allSatisfy { $0.totalDueFils == 0 })
        #expect(calc.report.isFullyAssignedAndReconciled)
    }

    @Test("Optional extra tip works in both prorated and equal modes, excluding 0-AED non-consumers in equal mode")
    func testTipProratedAndEqualModes() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 4))
        let diners = store.session.diners
        // Diner 0 orders 300 AED, Diner 1 orders 100 AED, Diner 2 orders 100 AED, Diner 3 ordered nothing (0 AED)
        let itemA = store.addItem(name: "Wagyu Steak", lineTotalFils: 30_000)
        let itemB = store.addItem(name: "Pasta", lineTotalFils: 10_000)
        let itemC = store.addItem(name: "Pizza", lineTotalFils: 10_000)
        store.assignSolo(dinerID: diners[0].id, forItem: itemA.id)
        store.assignSolo(dinerID: diners[1].id, forItem: itemB.id)
        store.assignSolo(dinerID: diners[2].id, forItem: itemC.id)

        // 10% prorated tip on 500 AED = 50 AED -> [30, 10, 10, 0]
        store.setTip(TipConfig(value: .percentage(10), splitStyle: .prorated))
        let proratedCalc = store.calculation
        #expect(proratedCalc.report.totalTipFils == 5_000)
        #expect(proratedCalc.people.map(\.tipShareFils) == [3_000, 1_000, 1_000, 0])
        #expect(proratedCalc.report.isFullyAssignedAndReconciled)

        // 30 AED equal tip among active consumers (Diners 0, 1, 2 -> 10 AED each, Diner 3 -> 0 AED)
        store.setTip(TipConfig(value: .fixed(fils: 3_000), splitStyle: .equal))
        let equalCalc = store.calculation
        #expect(equalCalc.people.map(\.tipShareFils) == [1_000, 1_000, 1_000, 0])
        #expect(equalCalc.report.sumOfDinerFinalDuesFils == 53_000)
        #expect(equalCalc.report.isFullyAssignedAndReconciled)
    }

    @Test("Empty receipt and partially unassigned items maintain exact accounting conservation")
    func testEmptyAndPartiallyUnassignedConservation() {
        let emptyStore = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 8))
        let emptyReport = emptyStore.calculation.report
        #expect(emptyReport.calculatedBillTotalFils == 0)
        #expect(emptyReport.isFullyAssignedAndReconciled)

        var partialStore = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 8))
        partialStore.loadReceipt(SampleDubaiBills.zumaDIFCBill())
        // Assign only first 3 items
        partialStore.shareWithEntireTable(itemID: partialStore.session.receipt.items[0].id)
        partialStore.assignSolo(dinerID: partialStore.session.diners[0].id, forItem: partialStore.session.receipt.items[1].id)
        partialStore.assignSolo(dinerID: partialStore.session.receipt.items[2].id, forItem: partialStore.session.receipt.items[2].id) // invalid diner ID ignored cleanly!

        let partialReport = partialStore.calculation.report
        #expect(partialReport.isItemSumExact)
        #expect(partialReport.isAccountingBalanced)
        #expect(!partialReport.isFullyAssignedAndReconciled)
        #expect(partialReport.unassignedItemsCount == 5)
        #expect(partialReport.assignedDinersBillSumFils + partialReport.unassignedItemsTotalFils == partialReport.calculatedBillTotalFils)
    }

    @Test("Fuzz Test: 500 randomized Dubai restaurant bills verify all horizontal & vertical accounting invariants")
    func testFiveHundredRandomizedBillsFuzz() {
        var rng = DeterministicRNG(seed: 0xD0BA1_2026_CAFE)

        for iteration in 0..<500 {
            let dinerCount = rng.int(in: 1...16)
            let diners = (0..<dinerCount).map { Diner(name: "D\($0)", colorIndex: $0) }

            let itemCount = rng.int(in: 1...28)
            let assignAll = (iteration % 4 != 0) // 75% fully assigned, 25% partially assigned

            var items: [BillItem] = []
            for idx in 0..<itemCount {
                let price = rng.int64(in: 0...45_799) // Odd prime-like fils amounts up to 457.99 AED
                var shares: [UUID: Int] = [:]

                if assignAll || rng.bool() {
                    let mode = rng.int(in: 0...2)
                    if mode == 0 {
                        // Solo
                        let chosen = diners[rng.int(in: 0...(dinerCount - 1))]
                        shares[chosen.id] = 1
                    } else if mode == 1 {
                        // Full table share
                        for d in diners { shares[d.id] = 1 }
                    } else {
                        // Random subset with random weights 1..4
                        let subsetSize = rng.int(in: 1...dinerCount)
                        for _ in 0..<subsetSize {
                            let chosen = diners[rng.int(in: 0...(dinerCount - 1))]
                            shares[chosen.id] = rng.int(in: 1...4)
                        }
                    }
                }

                items.append(
                    BillItem(
                        name: "Item \(idx)",
                        quantity: rng.int(in: 1...5),
                        lineTotalFils: price,
                        assignment: ItemAssignment(sharesByDiner: shares)
                    )
                )
            }

            let discountCount = rng.int(in: 0...3)
            let discounts: [BillDiscount] = (0..<discountCount).map { dIdx in
                if rng.bool() {
                    return BillDiscount(label: "Disc \(dIdx)", value: .fixed(fils: rng.int64(in: 0...30_000)))
                } else {
                    return BillDiscount(label: "Pct \(dIdx)", value: .percentage(Double(rng.int(in: 1...120))))
                }
            }

            let chargeCount = rng.int(in: 0...4)
            let charges: [BillCharge] = (0..<chargeCount).map { cIdx in
                let mode: ValueMode = rng.bool()
                    ? .fixed(fils: rng.int64(in: 0...15_000))
                    : .percentage(Double(rng.int(in: 1...15)))
                return BillCharge(
                    kind: ChargeKind.allCases[cIdx % ChargeKind.allCases.count],
                    label: "Charge \(cIdx)",
                    value: mode,
                    isInclusive: rng.bool()
                )
            }

            let tip: TipConfig
            if rng.bool() {
                tip = .none
            } else {
                let tMode: ValueMode = rng.bool()
                    ? .percentage(Double(rng.int(in: 1...15)))
                    : .fixed(fils: rng.int64(in: 1...8_000))
                tip = TipConfig(value: tMode, splitStyle: rng.bool() ? .prorated : .equal)
            }

            let session = BillSession(
                diners: diners,
                payerDinerID: diners.first?.id,
                receipt: BillReceipt(
                    restaurantName: "Fuzz Resto #\(iteration)",
                    items: items,
                    discounts: discounts,
                    charges: charges
                ),
                tip: tip
            )

            let calc = BillCalculator.calculate(session: session)
            let report = calc.report

            // Invariant 1: Item sum matches calculated bill total
            #expect(report.isItemSumExact)
            // Invariant 2: Assigned + Unassigned == Bill Total & Grand Total
            #expect(report.isAccountingBalanced)

            // Invariant 3: All item components non-negative and vertically exact
            for item in calc.items {
                #expect(item.grossFils >= 0)
                #expect(item.proratedDiscountFils >= 0)
                #expect(item.proratedDiscountFils <= item.grossFils)
                #expect(item.netAfterDiscountFils == item.grossFils - item.proratedDiscountFils)
                #expect(item.proratedTaxAndFeesFils >= 0)
                #expect(item.effectiveTotalFils == item.netAfterDiscountFils + item.proratedTaxAndFeesFils)
            }

            // Invariant 4: Every person's vertical receipt adds up to the exact fil without negative values
            for person in calc.people {
                #expect(person.grossSubtotalFils >= 0)
                #expect(person.discountSavedFils >= 0)
                #expect(person.taxAndFeesFils >= 0)
                #expect(person.tipShareFils >= 0)
                #expect(person.grossSubtotalFils - person.discountSavedFils + person.taxAndFeesFils == person.billShareBeforeTipFils)
                #expect(person.billShareBeforeTipFils + person.tipShareFils == person.totalDueFils)

                for line in person.lines {
                    #expect(line.grossShareFils >= 0)
                    #expect(line.discountShareFils >= 0)
                    #expect(line.taxAndFeesShareFils >= 0)
                    #expect(line.effectiveShareFils >= 0)
                    #expect(line.grossShareFils - line.discountShareFils + line.taxAndFeesShareFils == line.effectiveShareFils)
                }
            }

            // Invariant 5: When all items are assigned, horizontal sums match bill-level totals 100%
            if assignAll {
                #expect(report.isFullyAssignedAndReconciled)
                #expect(calc.people.reduce(0) { $0 + $1.grossSubtotalFils } == report.itemsGrossSubtotalFils)
                #expect(calc.people.reduce(0) { $0 + $1.discountSavedFils } == report.totalDiscountFils)
                #expect(calc.people.reduce(0) { $0 + $1.taxAndFeesFils } == report.totalExclusiveChargesFils)
                #expect(calc.people.reduce(0) { $0 + $1.tipShareFils } == report.totalTipFils)
                #expect(calc.people.reduce(0) { $0 + $1.totalDueFils } == report.grandTotalWithTipFils)
            }
        }
    }
}
