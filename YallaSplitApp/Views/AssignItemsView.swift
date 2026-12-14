import SwiftUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Step 3: Intuitive selection of who ate/drank what, including 1-tap full-table sharing (e.g. 8 people),
/// subset sharing (e.g. 3 out of 8 friends who shared sparkling water), custom portion weights, and per-person mode.
struct AssignItemsView: View {
    enum AssignmentMode: String, CaseIterable {
        case byDish = "Par Plat"
        case byPerson = "Par Convive"
    }

    enum ItemFilter: String, CaseIterable {
        case all = "Tous"
        case unassigned = "À attribuer"
        case shared = "Partagés"
        case drinks = "Boissons"
    }

    @ObservedObject var viewModel: AppViewModel
    @State private var mode: AssignmentMode = .byDish
    @State private var filter: ItemFilter = .all
    @State private var selectedDinerID: UUID? = nil
    @State private var portionSheetItemID: UUID? = nil

    var body: some View {
        Group {
            if viewModel.session.receipt.items.isEmpty {
                emptyBillPlaceholder
            } else {
                VStack(spacing: 0) {
                    assignmentToolbarHeader

                    Divider()

                    if mode == .byDish {
                        byDishListView
                    } else {
                        byPersonListView
                    }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { portionSheetItemID != nil },
            set: { if !$0 { portionSheetItemID = nil } }
        )) {
            if let itemID = portionSheetItemID {
                CustomPortionsSheet(viewModel: viewModel, itemID: itemID)
            }
        }
        .onAppear {
            if selectedDinerID == nil || !viewModel.session.diners.contains(where: { $0.id == selectedDinerID }) {
                selectedDinerID = viewModel.session.diners.first?.id
            }
        }
    }

    // MARK: - Empty Placeholder

    private var emptyBillPlaceholder: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text.viewfinder")
                .font(.system(size: 52))
                .foregroundStyle(.secondary)
            Text("Aucun article sur la facture")
                .font(.headline)
            Text("Prenez en photo votre bill avec Gemini ou chargez un exemple de Dubaï à l'étape 2.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                withAnimation { viewModel.currentStep = .receipt }
            } label: {
                Label("Aller à l'étape Facture", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Top Progress, Mode Toggle & Filter Pills

    private var assignmentToolbarHeader: some View {
        let calc = viewModel.calculation
        let totalCount = calc.items.count
        let unassignedCount = calc.report.unassignedItemsCount
        let assignedCount = totalCount - unassignedCount
        let currency = viewModel.session.receipt.currency

        return VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(assignedCount) / \(totalCount) articles attribués")
                        .font(.subheadline.weight(.bold))
                    if unassignedCount > 0 {
                        Text("Reste \(Money.format(calc.report.unassignedItemsTotalFils, currency: currency)) à attribuer")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Text("100% de la facture est attribuée !")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }

                Spacer()

                Picker("Mode", selection: $mode) {
                    ForEach(AssignmentMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 195)
            }

            if mode == .byDish {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ItemFilter.allCases, id: \.self) { f in
                            let active = filter == f
                            let badgeCount = countForFilter(f, items: calc.items)
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) { filter = f }
                            } label: {
                                Text("\(f.rawValue) (\(badgeCount))")
                                    .font(.caption.weight(active ? .bold : .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(active ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                                    )
                                    .foregroundStyle(active ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }

                        if unassignedCount > 0 {
                            Button {
                                viewModel.mutate({ $0.shareAllUnassignedItemsWithTable() }, haptic: true)
                                viewModel.showToast("Articles restants partagés sur toute la table")
                            } label: {
                                Label("Partager le reste (\(viewModel.session.diners.count))", systemImage: "person.3.fill")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Color.orange.opacity(0.16)))
                                    .foregroundStyle(.orange)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(uiColor: .systemBackground))
    }

    // MARK: - Mode A: Dish-by-Dish Cards (Fastest for Solo + Shared Starters/Drinks)

    private var byDishListView: some View {
        let calc = viewModel.calculation
        let filteredItems = calc.items.filter { matchesFilter(filter, item: $0) }
        let currency = viewModel.session.receipt.currency
        let diners = viewModel.session.diners

        return ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(filteredItems) { itemCalc in
                    DishAssignmentCard(
                        itemCalc: itemCalc,
                        diners: diners,
                        currency: currency,
                        onToggleDiner: { dinerID in
                            viewModel.mutate({ $0.toggleDiner(dinerID, forItem: itemCalc.itemID) }, haptic: true)
                        },
                        onShareEntireTable: {
                            viewModel.mutate({ $0.shareWithEntireTable(itemID: itemCalc.itemID) }, haptic: true)
                        },
                        onClear: {
                            viewModel.mutate({ $0.clearAssignment(forItem: itemCalc.itemID) }, haptic: true)
                        },
                        onOpenPortions: {
                            portionSheetItemID = itemCalc.itemID
                        },
                        onSplitUnits: itemCalc.quantity > 1 ? {
                            viewModel.mutate({ _ = $0.splitMultiQuantityItemIntoUnits(itemID: itemCalc.itemID) }, haptic: true)
                            viewModel.showToast("Séparé en \(itemCalc.quantity) articles individuels")
                        } : nil
                    )
                }
            }
            .padding(14)
        }
    }

    // MARK: - Mode B: Person-by-Person Selector

    private var byPersonListView: some View {
        let calc = viewModel.calculation
        let currency = viewModel.session.receipt.currency
        let diners = viewModel.session.diners
        let activeDiner = diners.first(where: { $0.id == selectedDinerID }) ?? diners.first

        return VStack(spacing: 0) {
            // Horizontal diner selector strip with live running total per person
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(calc.people) { personCalc in
                        let isSelected = personCalc.diner.id == activeDiner?.id
                        Button {
                            selectedDinerID = personCalc.diner.id
                        } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    Circle()
                                        .fill(DinerPalette.color(for: personCalc.diner.colorIndex))
                                        .frame(width: 40, height: 40)
                                    Text(personCalc.diner.initials)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                                .overlay(
                                    Circle()
                                        .stroke(isSelected ? Color.primary : Color.clear, lineWidth: 2.5)
                                        .padding(-3)
                                )

                                Text(personCalc.diner.displayName)
                                    .font(.caption.weight(isSelected ? .bold : .medium))
                                    .lineLimit(1)

                                Text(Money.format(personCalc.billShareBeforeTipFils, currency: currency))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            }
                            .frame(width: 82)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color(uiColor: .secondarySystemGroupedBackground))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(Color(uiColor: .systemBackground))

            Divider()

            if let targetDiner = activeDiner {
                List {
                    Section {
                        ForEach(calc.items) { itemCalc in
                            let isChecked = itemCalc.assignment.assignedDinerIDs.contains(targetDiner.id)
                            let totalSharers = itemCalc.assignment.sharesByDiner.count

                            Button {
                                viewModel.mutate({ $0.toggleDiner(targetDiner.id, forItem: itemCalc.itemID) }, haptic: true)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(isChecked ? Color.accentColor : .secondary)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(itemCalc.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        if totalSharers > 1 {
                                            Text("Partagé à \(totalSharers) convives")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.blue)
                                        } else if totalSharers == 1, !isChecked {
                                            let otherID = itemCalc.assignment.sharesByDiner.keys.first
                                            let otherName = diners.first(where: { $0.id == otherID })?.displayName ?? "Autre"
                                            Text("Déjà pris par \(otherName) (touchez pour partager)")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        } else if totalSharers == 0 {
                                            Text("Non attribué")
                                                .font(.caption2)
                                                .foregroundStyle(.orange)
                                        }
                                    }

                                    Spacer()

                                    Text(Money.format(itemCalc.effectiveTotalFils, currency: currency))
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Cochez ce que \(targetDiner.displayName) a consommé (seul ou partagé)")
                    }
                }
            }
        }
    }

    private func matchesFilter(_ filter: ItemFilter, item: ItemCalculation) -> Bool {
        switch filter {
        case .all: return true
        case .unassigned: return !item.assignment.isAssigned
        case .shared: return item.assignment.isShared
        case .drinks: return item.category == .drink
        }
    }

    private func countForFilter(_ filter: ItemFilter, items: [ItemCalculation]) -> Int {
        items.filter { matchesFilter(filter, item: $0) }.count
    }
}

// MARK: - Individual Dish Card with 1-Tap Table Share & Multi-Person Selection

private struct DishAssignmentCard: View {
    let itemCalc: ItemCalculation
    let diners: [Diner]
    let currency: String
    let onToggleDiner: (UUID) -> Void
    let onShareEntireTable: () -> Void
    let onClear: () -> Void
    let onOpenPortions: () -> Void
    let onSplitUnits: (() -> Void)?

    var body: some View {
        let assignedIDs = itemCalc.assignment.assignedDinerIDs
        let isAllSelected = !diners.isEmpty && assignedIDs.count == diners.count && !itemCalc.assignment.hasCustomWeights
        let sharerCount = assignedIDs.count

        VStack(alignment: .leading, spacing: 10) {
            // Card top row: name + all-in effective price
            HStack(alignment: .top) {
                HStack(spacing: 8) {
                    Image(systemName: itemCalc.category.sfSymbolName)
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if itemCalc.quantity > 1 {
                                Text("\(itemCalc.quantity)×")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.orange.opacity(0.18)))
                                    .foregroundStyle(.orange)
                            }
                            Text(itemCalc.name)
                                .font(.subheadline.weight(.bold))
                        }

                        HStack(spacing: 5) {
                            Text("Menu \(Money.format(itemCalc.grossFils, includeCurrency: false))")
                            if itemCalc.proratedDiscountFils > 0 {
                                Text("-\(Money.format(itemCalc.proratedDiscountFils, includeCurrency: false)) remise")
                                    .foregroundStyle(.green)
                            }
                            if itemCalc.proratedTaxAndFeesFils > 0 {
                                Text("+\(Money.format(itemCalc.proratedTaxAndFeesFils, includeCurrency: false)) taxes")
                            }
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(Money.format(itemCalc.effectiveTotalFils, currency: currency))
                        .font(.headline.monospacedDigit())
                    statusBadge(sharerCount: sharerCount)
                }
            }

            // Quick action row: "Toute la table (8)" + optional Portions +/- + optional Split Qty + Reset
            HStack(spacing: 8) {
                Button(action: isAllSelected ? onClear : onShareEntireTable) {
                    HStack(spacing: 5) {
                        Image(systemName: isAllSelected ? "checkmark.circle.fill" : "person.3.fill")
                        Text("Toute la table (\(diners.count))")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(isAllSelected ? Color.accentColor : Color.accentColor.opacity(0.13))
                    )
                    .foregroundStyle(isAllSelected ? .white : Color.accentColor)
                }
                .buttonStyle(.plain)

                if sharerCount > 1 {
                    Button(action: onOpenPortions) {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3")
                            Text(itemCalc.assignment.hasCustomWeights ? "Portions (perso)" : "Portions")
                        }
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                    }
                    .buttonStyle(.plain)
                }

                if let splitAction = onSplitUnits {
                    Button(action: splitAction) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.branch")
                            Text("Séparer ×\(itemCalc.quantity)")
                        }
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                        .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if sharerCount > 0 {
                    Button("Effacer", action: onClear)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                }
            }

            // Wrapping grid of Diner chips: tap 1 person for solo, tap 3 people to share across those 3!
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                ForEach(diners) { diner in
                    let weight = itemCalc.assignment.weight(for: diner.id)
                    let selected = weight > 0
                    let color = DinerPalette.color(for: diner.colorIndex)

                    Button {
                        onToggleDiner(diner.id)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(selected ? Color.white.opacity(0.28) : color)
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Text(diner.initials)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                )

                            Text(diner.displayName)
                                .font(.caption.weight(selected ? .bold : .medium))
                                .lineLimit(1)

                            Spacer(minLength: 0)

                            if weight > 1 {
                                Text("×\(weight)")
                                    .font(.caption2.weight(.heavy))
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? color : Color(uiColor: .tertiarySystemFill))
                        )
                        .foregroundStyle(selected ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(!itemCalc.assignment.isAssigned ? Color.orange.opacity(0.45) : Color.clear, lineWidth: 1.5)
        )
    }

    @ViewBuilder
    private func statusBadge(sharerCount: Int) -> some View {
        if sharerCount == 0 {
            Text("À attribuer")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
        } else if sharerCount == 1 {
            Text("Solo")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
        } else {
            let approxEach = itemCalc.effectiveTotalFils / Int64(max(1, itemCalc.assignment.totalWeight))
            Text("Partagé à \(sharerCount) (~\(Money.format(approxEach, includeCurrency: false))/part)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.blue)
        }
    }
}

// MARK: - Custom Portions Sheet (e.g. 2 glasses vs 1 glass on a shared bottle)

private struct CustomPortionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: AppViewModel
    let itemID: UUID

    var body: some View {
        let item = viewModel.session.receipt.items.first { $0.id == itemID }
        let totalWeight = max(1, item?.assignment.totalWeight ?? 1)
        let itemCalc = viewModel.calculation.items.first { $0.itemID == itemID }
        let currency = viewModel.session.receipt.currency

        NavigationStack {
            List {
                if let item = item {
                    Section {
                        ForEach(viewModel.session.diners) { diner in
                            let currentWeight = item.assignment.weight(for: diner.id)
                            HStack {
                                Circle()
                                    .fill(DinerPalette.color(for: diner.colorIndex))
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Text(diner.initials)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                    )
                                VStack(alignment: .leading) {
                                    Text(diner.displayName)
                                        .font(.subheadline.weight(.medium))
                                    if currentWeight > 0, let eff = itemCalc?.effectiveTotalFils {
                                        let approx = (eff * Int64(currentWeight)) / Int64(totalWeight)
                                        Text("Part : \(currentWeight)/\(totalWeight) (~\(Money.format(approx, currency: currency)))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Stepper(
                                    value: Binding(
                                        get: { currentWeight },
                                        set: { newW in
                                            viewModel.mutate({
                                                $0.setShareWeight(newW, forDiner: diner.id, onItem: itemID)
                                            }, haptic: true)
                                        }
                                    ),
                                    in: 0...20
                                ) {
                                    Text("\(currentWeight)")
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .frame(width: 26, alignment: .trailing)
                                }
                                .fixedSize()
                            }
                        }
                    } header: {
                        Text(item.name)
                    } footer: {
                        Text("Mettez 1 à chaque personne qui partage à parts égales, ou 2 si quelqu'un a pris une double portion.")
                    }
                }
            }
            .navigationTitle("Portions partagées")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
