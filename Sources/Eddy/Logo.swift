import LimitViews
import SwiftUI
import EddyCore

/// The colored dot beside a model's name, which is also the key to the charts.
/// A copy that was built with its own logo file shows the maker's logo in that color instead.
struct Logo: View {
    private let brand: Brand?
    private let id: String
    var size: CGFloat = 14
    var color: Color?
    @Environment(AppModel.self) private var app

    /// - Parameter model: a model's id, such as `claude-opus-5-6`, or its name, such as `Opus 5.6`.
    init(_ model: String, size: CGFloat = 14, color: Color? = nil) {
        brand = Brand(model)
        self.size = size
        self.color = color
        id = model
    }

    private var dot: CGFloat { min(size * 0.6, 9) }

    var body: some View {
        Group {
            if let brand {
                Image(nsImage: brand.image(size)).renderingMode(.template)
            } else {
                Circle().frame(width: dot, height: dot)
            }
        }
        .frame(width: Brand.outlines.isEmpty ? dot : size, height: size)
        .foregroundStyle(color ?? app.color(id))
        .accessibilityHidden(true)
    }
}
