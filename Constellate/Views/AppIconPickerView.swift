import SwiftUI
import UIKit

/// One of the home-screen icons the app can wear.
struct AppIconChoice: Identifiable, Hashable {
    let id: String
    let title: String
    let blurb: String
    /// The name Xcode gives the alternate icon; nil is the original icon.
    let alternateName: String?

    var preview: String { "IconPreview-\(id)" }

    static let all: [AppIconChoice] = [
        AppIconChoice(id: "Constellation", title: "Constellation", blurb: "Stars joined by lines", alternateName: nil),
        AppIconChoice(id: "Lamplight", title: "Lamplight", blurb: "An open book in warm light", alternateName: "IconLamplight"),
        AppIconChoice(id: "Night", title: "Night reading", blurb: "A crescent moon and a few stars", alternateName: "IconNight"),
        AppIconChoice(id: "Bookmark", title: "Bookmark", blurb: "A ribbon marking your page", alternateName: "IconBookmark"),
        AppIconChoice(id: "Spines", title: "Shelf", blurb: "A row of well-loved spines", alternateName: "IconSpines"),
        AppIconChoice(id: "Glow", title: "Glow", blurb: "One bright star", alternateName: "IconGlow")
    ]
}

struct AppIconPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var currentName: String? = UIApplication.shared.alternateIconName
    @State private var message: String?

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Pick the icon that feels right on your home screen. iOS will confirm the change.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                    if !UIApplication.shared.supportsAlternateIcons {
                        Text("This device can't switch icons.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.accent)
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(Theme.accent)
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(AppIconChoice.all) { choice in
                            let selected = choice.alternateName == currentName
                            Button {
                                select(choice)
                            } label: {
                                VStack(spacing: 8) {
                                    Image(choice.preview)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 96, height: 96)
                                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                                .strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 3)
                                        }
                                        .shadow(color: Theme.ink.opacity(0.18), radius: 5, x: 0, y: 3)
                                    Text(choice.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.ink)
                                    Text(choice.blurb)
                                        .font(.caption)
                                        .foregroundStyle(Theme.muted)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2, reservesSpace: true)
                                }
                                .frame(maxWidth: .infinity)
                                .glassCard(cornerRadius: 22)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("icon-\(choice.id)")
                            .accessibilityLabel(choice.title)
                            .accessibilityHint(choice.blurb)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background { WarmBackground() }
            .navigationTitle("App icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func select(_ choice: AppIconChoice) {
        guard choice.alternateName != currentName else { return }
        Task { @MainActor in
            do {
                try await UIApplication.shared.setAlternateIconName(choice.alternateName)
                currentName = choice.alternateName
                message = nil
            } catch {
                message = "Couldn't change the icon: \(error.localizedDescription)"
            }
        }
    }
}
