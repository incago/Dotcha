import SwiftUI

enum WorkspaceLayout: Equatable {
    case single, columns

    // A keyboard can make a portrait view wider than it is tall. Prefer the
    // actual fold axis, including when the inner display is completely flat.
    static func resolve(size: CGSize, division: CGRect?) -> Self {
        guard size.width > size.height else { return .single }
        if let fold = division {
            guard fold.height > fold.width,
                  fold.minX >= 260, size.width - fold.maxX >= 260 else { return .single }
            return .columns
        }
        return size.width >= 620 ? .columns : .single
    }

    static func division(in proxy: GeometryProxy) -> CGRect? {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .division, options: .includeInactive).first?.frame
        }
        #endif
        return nil
    }

    init(proxy: GeometryProxy) {
        self = Self.resolve(size: proxy.size, division: Self.division(in: proxy))
    }
}

// Keep scrolling inside each pane. The system places them around the actual
// division so neither needs to assume a fixed hinge width or equal insets.
struct WorkspacePanes<Primary: View, Secondary: View>: View {
    @ViewBuilder let primary: () -> Primary
    @ViewBuilder let secondary: () -> Secondary

    @ViewBuilder var body: some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            ArrangementView {
                first
            } secondary: {
                second
            }.arrangementViewStyle(.split.axes(.horizontal))
        } else {
            fallback
        }
        #else
        fallback
        #endif
    }

    private var first: some View {
        primary().frame(maxWidth: .infinity, maxHeight: .infinity).padding(.trailing, 10)
    }

    private var second: some View {
        secondary().frame(maxWidth: .infinity, maxHeight: .infinity).padding(.leading, 10)
    }

    private var fallback: some View {
        HStack(spacing: 0) { first; second }
    }
}
