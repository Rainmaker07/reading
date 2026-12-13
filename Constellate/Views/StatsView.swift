import SwiftUI
import SwiftData
import ConstellateCore

struct StatsView: View {
    @Query private var books: [Book]

    private var thisYear: [Book] {
        let year = Calendar.current.component(.year, from: Date())
        return books.filter { book in
            guard book.status == .read, let finished = book.dateFinished else { return false }
            return Calendar.current.component(.year, from: finished) == year
        }
    }

    private struct MoodCount {
        let tag: TagRef
        let count: Int
    }

    private var topMoods: [MoodCount] {
        var counts: [TagRef: Int] = [:]
        for book in books where book.status == .read {
            for tag in book.tagRefs where tag.facet == .mood {
                counts[tag, default: 0] += 1
            }
        }
        var items: [MoodCount] = []
        for (tag, count) in counts {
            items.append(MoodCount(tag: tag, count: count))
        }
        items.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.tag < rhs.tag
        }
        return Array(items.prefix(5))
    }

    private var ratingCounts: [Int] {
        (1...5).map { stars in
            books.filter { book in
                guard let rating = book.rating else { return false }
                return Int(rating.rounded(.down)) == stars || (stars == 5 && rating >= 5)
            }.count
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        StatTile(value: "\(thisYear.count)", label: "Books read this year")
                        StatTile(value: thisYear.compactMap(\.pageCount).reduce(0, +).formatted(), label: "Pages this year")
                        StatTile(value: "\(books.filter { $0.status == .reading }.count)", label: "Reading now")
                        StatTile(value: "\(books.filter { $0.status == .wantToRead }.count)", label: "Want to read")
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Your moods").sectionTitleStyle()
                        if topMoods.isEmpty {
                            Text("Tag the moods of books you've read to see what you reach for.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        } else {
                            let most = topMoods.first?.count ?? 1
                            ForEach(topMoods, id: \.tag) { item in
                                BarRow(label: item.tag.name, count: item.count, fraction: Double(item.count) / Double(most),
                                       color: Theme.colors(for: .mood).text)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Your ratings").sectionTitleStyle()
                        let counts = ratingCounts
                        let most = max(counts.max() ?? 1, 1)
                        ForEach(Array((1...5).reversed()), id: \.self) { stars in
                            BarRow(label: String(repeating: "★", count: stars), count: counts[stars - 1],
                                   fraction: Double(counts[stars - 1]) / Double(most), color: Theme.accent)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background { WarmBackground() }
            .navigationTitle("Stats")
        }
    }
}

private struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(Theme.serif(.largeTitle))
                .foregroundStyle(Theme.ink)
            Text(label)
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 20)
        .accessibilityElement(children: .combine)
    }
}

private struct BarRow: View {
    let label: String
    let count: Int
    let fraction: Double
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .frame(width: 96, alignment: .leading)
            GeometryReader { geo in
                Capsule()
                    .fill(color.opacity(0.8))
                    .frame(width: max(4, geo.size.width * fraction), height: 10)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 16)
            Text("\(count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.muted)
                .frame(width: 28, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
