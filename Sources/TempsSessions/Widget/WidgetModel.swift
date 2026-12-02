import SwiftUI

/// État observé par la vue : ce qui est affiché, si c'est visible, où en est la barre.
@MainActor
final class WidgetModel: ObservableObject {
    @Published var content = WidgetContent(title: "", subtitle: nil, tint: .white, isActive: false)
    @Published var isVisible = false
    @Published var progress: Double = 1
}
