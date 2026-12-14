import SwiftUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif
#if canImport(UIKit)
import UIKit
#endif

struct MainFlowView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showResetConfirmation = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                stepHeaderBar

                Divider()

                Group {
                    switch viewModel.currentStep {
                    case .diners:
                        DinersSetupView(viewModel: viewModel)
                    case .receipt:
                        ScanAndVerifyBillView(viewModel: viewModel)
                    case .assign:
                        AssignItemsView(viewModel: viewModel)
                    case .summary:
                        SummarySettlementView(viewModel: viewModel)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomStickyBar
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("YallaSplit 🇦🇪")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showResetConfirmation = true
                    } label: {
                        Label("Nouvelle", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.medium))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.showSettingsSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(viewModel.hasConfiguredAPIKey ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            Image(systemName: "gearshape.fill")
                        }
                    }
                    .accessibilityLabel("Réglages Gemini IA")
                }
            }
            .sheet(isPresented: $viewModel.showSettingsSheet) {
                SettingsSheetView(viewModel: viewModel)
            }
            .confirmationDialog(
                "Commencer une nouvelle facture ?",
                isPresented: $showResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Nouvelle facture (garder les mêmes amis)") {
                    viewModel.mutate({ $0.resetForNewBill(keepDiners: true) }, haptic: true)
                    viewModel.currentStep = .receipt
                }
                Button("Tout réinitialiser (table + facture)", role: .destructive) {
                    viewModel.mutate({ $0.resetForNewBill(keepDiners: false) }, haptic: true)
                    viewModel.currentStep = .diners
                }
                Button("Annuler", role: .cancel) {}
            }
            .overlay(alignment: .top) {
                if let toast = viewModel.toastMessage {
                    Text(toast)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.85)))
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)
        }
    }

    // MARK: - Guided 4-Step Pill Header

    private var stepHeaderBar: some View {
        HStack(spacing: 6) {
            ForEach(SplitStep.allCases) { step in
                let isSelected = viewModel.currentStep == step
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        viewModel.currentStep = step
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: step.icon)
                            .font(.system(size: 14, weight: .semibold))
                        Text(step.title)
                            .font(.caption2.weight(isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground))
                    )
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }

    // MARK: - Bottom Live Status & Next Step Bar

    private var bottomStickyBar: some View {
        let calc = viewModel.calculation
        let report = calc.report
        let currency = viewModel.session.receipt.currency

        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(viewModel.session.diners.count) convives • \(viewModel.session.receipt.items.count) articles")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(Money.format(report.grandTotalWithTipFils, currency: currency))
                            .font(.headline.monospacedDigit())
                        if !viewModel.session.receipt.items.isEmpty {
                            Image(systemName: report.isFullyAssignedAndReconciled ? "checkmark.seal.fill" : "clock.fill")
                                .font(.caption)
                                .foregroundStyle(report.isFullyAssignedAndReconciled ? .green : .orange)
                        }
                    }
                }

                Spacer()

                if viewModel.currentStep != .diners {
                    Button {
                        if let prev = SplitStep(rawValue: viewModel.currentStep.rawValue - 1) {
                            withAnimation { viewModel.currentStep = prev }
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color(uiColor: .secondarySystemFill)))
                    }
                    .buttonStyle(.plain)
                }

                if let next = SplitStep(rawValue: viewModel.currentStep.rawValue + 1) {
                    Button {
                        withAnimation { viewModel.currentStep = next }
                    } label: {
                        HStack(spacing: 6) {
                            Text(nextButtonLabel(for: next))
                                .font(.subheadline.weight(.semibold))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.accentColor))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }

    private func nextButtonLabel(for next: SplitStep) -> String {
        switch next {
        case .diners: return "Table"
        case .receipt: return "Scanner la bill"
        case .assign: return "Qui a pris quoi"
        case .summary: return "Voir le résumé"
        }
    }
}
