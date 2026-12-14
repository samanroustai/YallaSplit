import SwiftUI
#if canImport(YallaSplitCore)
import YallaSplitCore
#endif

@main
struct YallaSplitApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            MainFlowView(viewModel: viewModel)
        }
    }
}
