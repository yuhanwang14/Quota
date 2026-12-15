import SwiftUI

struct LocalizedRootView<Content: View>: View {
    let store: AppStore
    private let content: () -> Content

    init(store: AppStore, @ViewBuilder content: @escaping () -> Content) {
        self.store = store
        self.content = content
    }

    var body: some View {
        content()
            .environment(\.locale, store.locale)
    }
}
