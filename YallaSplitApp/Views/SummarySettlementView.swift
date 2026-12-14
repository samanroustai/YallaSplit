import SwiftUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Step 4: Final mathematical audit check, optional tip, per-diner itemized breakdown, and WhatsApp / Messages export.
struct SummarySettlementView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var expandedDinerIDs: Set<UUID> = []
    @State private var customTipText: String = ""
    @State private var showCustomTipAlert: Bool = false
    @State private var includeDetailsInExport: Bool = true

    var body: some View {
        let calc = viewModel.calculation
        let report = calc.report
        let currency = viewModel.session.receipt.currency
        let shareText = SettlementFormatter.formatWhatsAppSummary(
            session: viewModel.session,
            calculation: calc,
            includeItemDetails: includeDetailsInExport
        )

        List {
            // Section 1: Triple Mathematical Control Card
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: report.isFullyAssignedAndReconciled ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(report.isFullyAssignedAndReconciled ? .green : .orange)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                report.isFullyAssignedAndReconciled
                                    ? "Contrôle Facture : 100% Exact au fil près"
                                    : "Articles en attente d'attribution"
                            )
                            .font(.subheadline.weight(.bold))

                            if report.unassignedItemsCount > 0 {
                                Text("\(report.unassignedItemsCount) article(s) non attribué(s) (\(Money.format(report.unassignedItemsTotalFils, currency: currency)))")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            } else {
                                Text("Somme des parts = Total facture (Écart : 0.00 \(currency))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if report.unassignedItemsCount > 0 {
                        HStack(spacing: 10) {
                            Button("Aller attribuer") {
                                withAnimation { viewModel.currentStep = .assign }
                            }
                            .font(.caption.weight(.bold))
                            .buttonStyle(.borderedProminent)

                            Button("Partager le reste sur les \(viewModel.session.diners.count)") {
                                viewModel.mutate({ $0.shareAllUnassignedItemsWithTable() }, haptic: true)
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }
                    }

                    Divider()

                    VStack(spacing: 6) {
                        summaryRow("Sous-total menu", Money.format(report.itemsGrossSubtotalFils, currency: currency))
                        if report.totalDiscountFils > 0 {
                            summaryRow(
                                "Remises appliquées au prorata",
                                "-\(Money.format(report.totalDiscountFils, currency: currency))",
                                valueColor: .green
                            )
                        }
                        if report.totalExclusiveChargesFils > 0 {
                            summaryRow(
                                "Taxes & frais UAE (prorata)",
                                "+\(Money.format(report.totalExclusiveChargesFils, currency: currency))"
                            )
                        } else if report.totalInclusiveChargesInfoFils > 0 {
                            summaryRow(
                                "Dont TVA déjà incluse",
                                "(\(Money.format(report.totalInclusiveChargesInfoFils, currency: currency)))",
                                valueColor: .secondary
                            )
                        }
                        summaryRow(
                            "Contrôle somme des prix par item",
                            Money.format(report.sumOfProposedItemTotalsFils, currency: currency),
                            valueColor: report.isItemSumExact ? .secondary : .red
                        )
                        if report.totalTipFils > 0 {
                            summaryRow("Pourboire ajouté", "+\(Money.format(report.totalTipFils, currency: currency))")
                        }

                        Divider()

                        HStack {
                            Text("Total Général")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            Text(Money.format(report.grandTotalWithTipFils, currency: currency))
                                .font(.headline.monospacedDigit())
                        }

                        HStack {
                            Text("Somme des parts des convives")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(Money.format(report.sumOfDinerFinalDuesFils, currency: currency))
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(report.sumOfDinerFinalDuesFils == report.grandTotalWithTipFils ? .green : .orange)
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Contrôle Mathématique")
            }

            // Section 2: Optional Extra Tip
            Section("Pourboire supplémentaire (Optionnel)") {
                VStack(alignment: .leading, spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            tipPresetButton(label: "Aucun", mode: .fixed(fils: 0))
                            tipPresetButton(label: "5%", mode: .percentage(5))
                            tipPresetButton(label: "10%", mode: .percentage(10))
                            tipPresetButton(label: "15%", mode: .percentage(15))
                            Button {
                                showCustomTipAlert = true
                            } label: {
                                Text("Montant libre…")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if viewModel.session.tip.isActive {
                        Picker(
                            "Répartition du pourboire",
                            selection: Binding(
                                get: { viewModel.session.tip.splitStyle },
                                set: { style in
                                    var updated = viewModel.session.tip
                                    updated.splitStyle = style
                                    viewModel.mutate({ $0.setTip(updated) }, haptic: true)
                                }
                            )
                        ) {
                            ForEach(TipSplitStyle.allCases, id: \.self) { s in
                                Text(s.frenchLabel).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .padding(.vertical, 2)
            }

            // Section 3: Per-Person Breakdown Cards
            Section {
                let payer = viewModel.session.diners.first { $0.id == viewModel.session.payerDinerID }

                ForEach(calc.people) { personCalc in
                    let isExpanded = expandedDinerIDs.contains(personCalc.diner.id)
                    let isPayer = (personCalc.diner.id == payer?.id)

                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                if isExpanded {
                                    expandedDinerIDs.remove(personCalc.diner.id)
                                } else {
                                    expandedDinerIDs.insert(personCalc.diner.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(DinerPalette.color(for: personCalc.diner.colorIndex))
                                        .frame(width: 38, height: 38)
                                    Text(personCalc.diner.initials)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(personCalc.diner.displayName)
                                            .font(.subheadline.weight(.bold))
                                        if isPayer {
                                            Text("Payeur")
                                                .font(.system(size: 10, weight: .bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(Color.green.opacity(0.18)))
                                                .foregroundStyle(.green)
                                        }
                                    }

                                    if isPayer {
                                        Text("Sa propre consommation • \(personCalc.lines.count) ligne(s)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    } else if let payer = payer, personCalc.totalDueFils > 0 {
                                        Text("À rembourser à \(payer.displayName) • \(personCalc.lines.count) ligne(s)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("\(personCalc.lines.count) article(s)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(Money.format(personCalc.totalDueFils, currency: currency))
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(personCalc.totalDueFils > 0 ? .primary : .secondary)
                                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        if isExpanded {
                            Divider()
                            if personCalc.lines.isEmpty {
                                Text("Aucun article sélectionné pour \(personCalc.diner.displayName).")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                VStack(spacing: 5) {
                                    ForEach(personCalc.lines) { line in
                                        HStack {
                                            Text(line.itemName)
                                                .font(.caption)
                                            if line.isShared {
                                                Text("(\(line.shareDescription))")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.blue)
                                            }
                                            Spacer()
                                            Text(Money.format(line.effectiveShareFils, currency: currency))
                                                .font(.caption.weight(.medium).monospacedDigit())
                                        }
                                    }

                                    Divider()

                                    summaryRow("Sous-total brut", Money.format(personCalc.grossSubtotalFils, currency: currency), isSmall: true)
                                    if personCalc.discountSavedFils > 0 {
                                        summaryRow(
                                            "Économie remise (prorata)",
                                            "-\(Money.format(personCalc.discountSavedFils, currency: currency))",
                                            valueColor: .green,
                                            isSmall: true
                                        )
                                    }
                                    if personCalc.taxAndFeesFils > 0 {
                                        summaryRow(
                                            "Part taxes & frais UAE",
                                            "+\(Money.format(personCalc.taxAndFeesFils, currency: currency))",
                                            isSmall: true
                                        )
                                    }
                                    if personCalc.tipShareFils > 0 {
                                        summaryRow(
                                            "Part pourboire",
                                            "+\(Money.format(personCalc.tipShareFils, currency: currency))",
                                            isSmall: true
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Ce que chacun doit payer (\(calc.people.count) pers.)")
            } footer: {
                Text("Touchez un convive pour afficher le détail ligne par ligne (plats, partages, remise au prorata et taxes UAE).")
            }

            // Section 4: WhatsApp & iMessage Share
            Section("Partager le récapitulatif aux amis") {
                Toggle("Inclure le détail des plats par personne", isOn: $includeDetailsInExport)
                    .font(.subheadline)

                ShareLink(item: shareText) {
                    HStack {
                        Spacer()
                        Label("Envoyer sur WhatsApp / Messages", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }

                Button {
                    viewModel.copyWhatsAppSummaryToClipboard(includeDetails: includeDetailsInExport)
                } label: {
                    HStack {
                        Spacer()
                        Label("Copier le texte formaté", systemImage: "doc.on.doc")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .alert("Pourboire personnalisé (\(currency))", isPresented: $showCustomTipAlert) {
            TextField("Ex: 50.00", text: $customTipText)
                .keyboardType(.decimalPad)
            Button("Annuler", role: .cancel) { customTipText = "" }
            Button("Appliquer") {
                if let fils = Money.parseFils(customTipText) {
                    var updated = viewModel.session.tip
                    updated.value = .fixed(fils: max(0, fils))
                    viewModel.mutate({ $0.setTip(updated) }, haptic: true)
                }
                customTipText = ""
            }
        }
    }

    private func tipPresetButton(label: String, mode: ValueMode) -> some View {
        let isSelected = viewModel.session.tip.value == mode
        return Button {
            var updated = viewModel.session.tip
            updated.value = mode
            viewModel.mutate({ $0.setTip(updated) }, haptic: true)
        } label: {
            Text(label)
                .font(.caption.weight(isSelected ? .bold : .medium))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(
                    Capsule().fill(isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func summaryRow(
        _ label: String,
        _ value: String,
        valueColor: Color = .primary,
        isSmall: Bool = false
    ) -> some View {
        HStack {
            Text(label)
                .font(isSmall ? .caption2 : .caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font((isSmall ? Font.caption2 : Font.caption).weight(.semibold).monospacedDigit())
                .foregroundStyle(valueColor)
        }
    }
}
