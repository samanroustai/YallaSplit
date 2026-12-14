import Foundation
import Testing
#if canImport(YallaSplitCore)
@testable import YallaSplitCore
#else
@testable import YallaSplit
#endif

@Suite("End-to-End User Journey & Session Workflow Tests")
struct BillSessionWorkflowTests {

    @Test("Multi-quantity item split preserves exact odd fils (e.g. 3x Sliders for 100.00 AED -> 33.34 + 33.33 + 33.33)")
    func testLosslessMultiQuantityItemSplit() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 3))
        let item = store.addItem(name: "Wagyu Sliders", quantity: 3, lineTotalFils: 10_000, category: .food)
        store.setPrintedGrandTotal(fils: 10_000)

        let splitUnits = store.splitMultiQuantityItemIntoUnits(itemID: item.id)
        #expect(splitUnits.count == 3)
        #expect(splitUnits.map(\.lineTotalFils) == [3_334, 3_333, 3_333])
        #expect(splitUnits.reduce(0) { $0 + $1.lineTotalFils } == 10_000)
        #expect(store.calculation.report.matchesPrintedReceiptTotal)
    }

    @Test("Removing or resizing diners mid-session cleans up payer and shared assignments without orphan state")
    func testDinerRemovalAndResizeCleanup() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 4))
        store.setDinerCount(8)
        #expect(store.session.diners.count == 8)

        let lastDiner = store.session.diners[7]
        store.setPayer(dinerID: lastDiner.id)

        let pizza = store.addItem(name: "Pizza Truffe", lineTotalFils: 16_000)
        let water = store.addItem(name: "Eau Gazeuse", lineTotalFils: 4_500)
        store.assignSolo(dinerID: lastDiner.id, forItem: pizza.id)
        store.shareEqually(among: [store.session.diners[0].id, lastDiner.id], forItem: water.id)

        // Remove diner #8 -> payer falls back to diner #1, pizza becomes unassigned, water becomes solo on diner #1!
        store.removeDiner(id: lastDiner.id)
        #expect(store.session.diners.count == 7)
        #expect(store.session.payerDinerID == store.session.diners[0].id)

        let calc = store.calculation
        let pizzaCalc = calc.items.first { $0.itemID == pizza.id }!
        let waterCalc = calc.items.first { $0.itemID == water.id }!
        #expect(!pizzaCalc.assignment.isAssigned)
        #expect(waterCalc.assignment.assignedDinerIDs == [store.session.diners[0].id])
        #expect(calc.report.isAccountingBalanced)
    }

    @Test("OCR discrepancy 1-tap auto-reconciliation aligns bill total to printed receipt total")
    func testReconcileToPrintedTotal() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 2))
        store.addItem(name: "Tagliata", lineTotalFils: 20_000)
        store.setPrintedGrandTotal(fils: 21_400) // e.g. 7% fee was missed on torn receipt edge
        #expect(!store.calculation.report.matchesPrintedReceiptTotal)

        store.reconcileToPrintedTotalIfNeeded()
        #expect(store.calculation.report.matchesPrintedReceiptTotal)
        #expect(store.calculation.report.calculatedBillTotalFils == 21_400)
    }

    @Test("WhatsApp settlement formatter outputs exact French breakdown, payer reimbursement arrows, and 100% check badge")
    func testWhatsAppSettlementFormatting() {
        var store = BillSessionStore(session: BillSessionStore.makeDefaultSession(dinerCount: 8))
        store.renameDiner(id: store.session.diners[0].id, newName: "Alexandre")
        store.renameDiner(id: store.session.diners[1].id, newName: "Sarah")
        store.setPayer(dinerID: store.session.diners[0].id)

        store.loadReceipt(SampleDubaiBills.zumaDIFCBill())
        // Assign first item to all 8, second to Sarah, rest to entire table
        store.shareWithEntireTable(itemID: store.session.receipt.items[0].id)
        store.assignSolo(dinerID: store.session.diners[1].id, forItem: store.session.receipt.items[1].id)
        store.shareAllUnassignedItemsWithTable()

        let calc = store.calculation
        #expect(calc.report.isFullyAssignedAndReconciled)

        let message = SettlementFormatter.formatWhatsAppSummary(
            session: store.session,
            calculation: calc,
            includeItemDetails: true
        )

        #expect(message.contains("Zuma — DIFC Dubai"))
        #expect(message.contains("970.20 AED"))
        #expect(message.contains("100% réparti au fil près"))
        #expect(message.contains("Réglé au resto par : *Alexandre*"))
        #expect(message.contains("*Sarah*"))
        #expect(message.contains("→ doit à Alexandre"))
        #expect(message.contains("(1/8)"))
    }
}
