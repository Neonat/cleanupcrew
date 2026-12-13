import SwiftUI

struct ResultTable<Item: Identifiable, Content: View>: View {
    let items: [Item]
    var onPageChange: () -> Void = {}
    @ViewBuilder let table: ([Item]) -> Content
    @State private var requested = 0

    var body: some View {
        let page = ResultPage(count: items.count, requested: requested)
        VStack(spacing: 0) {
            table(Array(items[page.range])).id(page.index)
            if page.last > 0 {
                Divider()
                HStack(spacing: 10) {
                    Text("\(page.range.lowerBound + 1)–\(page.range.upperBound) of \(items.count)")
                        .monospacedDigit()
                    Text("Actions apply across pages.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Group {
                        Button("First page", systemImage: "chevron.left.2") { turn(to: 0) }
                        Button("Previous page", systemImage: "chevron.left") { turn(to: page.index - 1) }
                    }
                    .disabled(page.index == 0)
                    Text("Page \(page.index + 1) of \(page.last + 1)")
                        .monospacedDigit()
                    Group {
                        Button("Next page", systemImage: "chevron.right") { turn(to: page.index + 1) }
                        Button("Last page", systemImage: "chevron.right.2") { turn(to: page.last) }
                    }
                    .disabled(page.index == page.last)
                }
                .labelStyle(.iconOnly)
                .font(.callout)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
        }
        .onChange(of: items.first?.id) { requested = 0 }
    }

    private func turn(to index: Int) {
        onPageChange()
        requested = index
    }
}
