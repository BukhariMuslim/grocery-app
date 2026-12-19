import SwiftUI
import CoreModels
import DesignSystem

public struct SearchView: View {
    @Bindable private var model: SearchModel
    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 56   // the same metric ProductRow uses
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var scale

    public init(model: SearchModel) {
        self.model = model
    }

    public var body: some View {
        content
            .navigationTitle(Text("Shop", bundle: .module))
            .searchable(text: Binding(get: { model.query }, set: { model.queryChanged($0) }),
                        prompt: Text("Search products", bundle: .module))
            .task { await model.onAppear() }
    }

    /// The pixel size ProductImage asks the loader for, so prefetched thumbnails are the ones rows use.
    private var thumbnailPixels: Int {
        Int(ProductRow.imageSize(thumbnailSize, typeSize: typeSize) * scale)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .searching where model.rows.isEmpty:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            ContentUnavailableView.search(text: model.query)
        case .failed(let message):
            ContentUnavailableView {
                Label(message, systemImage: "wifi.exclamationmark")
            } actions: {
                Button(String(localized: "Try again", bundle: .module)) { model.retry() }
            }
        default:
            List {
                ForEach(model.rows) { row in
                    Button { model.didSelect(row.id) } label: { ProductRow(data: row) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("product.\(row.id.rawValue)")
                        .onAppear { model.rowAppeared(row.id, thumbnailPixels: thumbnailPixels) }
                }
                if model.isLoadingNextPage {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .listStyle(.plain)
        }
    }
}
