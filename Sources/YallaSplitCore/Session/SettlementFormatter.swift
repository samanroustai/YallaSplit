import Foundation

/// Generates clean, ready-to-paste WhatsApp / iMessage settlement summaries in French (or English)
/// showing the exact verified total, who paid the restaurant, and what each friend owes.
public enum SettlementFormatter {

    public static func formatWhatsAppSummary(
        session: BillSession,
        calculation: BillCalculationResult,
        includeItemDetails: Bool = true
    ) -> String {
        let currency = session.receipt.currency
        let report = calculation.report
        var lines: [String] = []

        let title = session.receipt.restaurantName.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty {
            lines.append("🧾 *YallaSplit — Récapitulatif Addition*")
        } else {
            lines.append("🧾 *\(title)*")
        }

        lines.append("━━━━━━━━━━━━━━━━━━━━")
        lines.append("Sous-total articles : \(Money.format(report.itemsGrossSubtotalFils, currency: currency))")
        if report.totalDiscountFils > 0 {
            lines.append("Remises (prorata) : -\(Money.format(report.totalDiscountFils, currency: currency))")
        }
        if report.totalExclusiveChargesFils > 0 {
            lines.append("Taxes & frais UAE : +\(Money.format(report.totalExclusiveChargesFils, currency: currency))")
        } else if report.totalInclusiveChargesInfoFils > 0 {
            lines.append("TVA incluse : \(Money.format(report.totalInclusiveChargesInfoFils, currency: currency)) (déjà comprise)")
        }
        if report.totalTipFils > 0 {
            lines.append("Pourboire : +\(Money.format(report.totalTipFils, currency: currency))")
        }
        lines.append("*Total Facture : \(Money.format(report.grandTotalWithTipFils, currency: currency))*")

        if report.isFullyAssignedAndReconciled {
            lines.append("✅ _Contrôle exact : 100% réparti au fil près_")
        } else if report.unassignedItemsCount > 0 {
            lines.append("⚠️ _Attention : \(report.unassignedItemsCount) article(s) non attribué(s) (\(Money.format(report.unassignedItemsTotalFils, currency: currency)))_")
        }

        let payer = session.diners.first { $0.id == session.payerDinerID }
        if let payer = payer {
            lines.append("💳 Réglé au resto par : *\(payer.displayName)*")
        }

        lines.append("━━━━━━━━━━━━━━━━━━━━")

        for personCalc in calculation.people where personCalc.totalDueFils > 0 || !personCalc.lines.isEmpty {
            let isPayer = (personCalc.diner.id == payer?.id)
            let headerSuffix: String
            if isPayer {
                headerSuffix = " _(a réglé la note — sa part)_"
            } else if let payer = payer {
                headerSuffix = " → doit à \(payer.displayName)"
            } else {
                headerSuffix = ""
            }

            lines.append("👤 *\(personCalc.diner.displayName)* : *\(Money.format(personCalc.totalDueFils, currency: currency))*\(headerSuffix)")

            if includeItemDetails && !personCalc.lines.isEmpty {
                for itemLine in personCalc.lines {
                    let shareTag = itemLine.isShared ? " (\(itemLine.shareDescription))" : ""
                    lines.append("   • \(itemLine.itemName)\(shareTag) : \(Money.format(itemLine.effectiveShareFils, currency: currency))")
                }
                if personCalc.tipShareFils > 0 {
                    lines.append("   • Pourboire : \(Money.format(personCalc.tipShareFils, currency: currency))")
                }
            }
        }

        return lines.joined(separator: "\n")
    }
}
