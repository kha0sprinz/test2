import SwiftUI

// MARK: - Button-Stile

/// Hauptaktion: dunkle Fläche, beim Fokus bernsteinfarben gefüllt.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        PillBody(configuration: configuration)
    }

    private struct PillBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.headline.weight(.semibold))
                .padding(.horizontal, 36)
                .padding(.vertical, 18)
                .foregroundStyle(focused ? Theme.background : Theme.text)
                .background(Capsule().fill(focused ? Theme.accent : Theme.surface))
                .scaleEffect(focused ? 1.06 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// Kleine Auswahl-Chips (Staffeln, Sendergruppen).
struct ChipButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        ChipBody(configuration: configuration, selected: selected)
    }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.callout.weight(.medium))
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .foregroundStyle(focused ? Theme.background : (selected ? Theme.accent : Theme.muted))
                .background(Capsule().fill(focused ? Theme.text : (selected ? Theme.accent.opacity(0.16) : .clear)))
                .scaleEffect(focused ? 1.05 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

// MARK: - Bilder

struct PosterImage: View {
    let url: URL?
    let title: String

    var body: some View {
        Theme.surface
            .overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Text(title)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                            .padding(16)
                    }
                }
            }
            .clipped()
    }
}

struct BackdropImage: View {
    let url: URL?

    var body: some View {
        Theme.surface
            .overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
            .clipped()
    }
}

// MARK: - Karten und Reihen

struct PosterCard: View {
    let item: MediaItem
    static let size = CGSize(width: 240, height: 360)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: item) {
                PosterImage(url: item.poster, title: item.title)
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.borderless)

            Text(item.title)
                .font(.callout)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .frame(width: Self.size.width, alignment: .leading)
        }
    }
}

struct ShelfView: View {
    let row: HomeRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.title)
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 80)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(row.items) { PosterCard(item: $0) }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
    }
}

struct HeroView: View {
    let item: MediaItem

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            BackdropImage(url: item.backdrop ?? item.poster)
            LinearGradient(colors: [.clear, Theme.background.opacity(0.92)], startPoint: .center, endPoint: .bottom)
            LinearGradient(colors: [Theme.background.opacity(0.75), .clear], startPoint: .leading, endPoint: .center)

            VStack(alignment: .leading, spacing: 18) {
                Text(item.title)
                    .font(Theme.title(60))
                    .lineLimit(2)
                if let overview = item.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.callout)
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .lineLimit(3)
                        .frame(maxWidth: 820, alignment: .leading)
                }
                NavigationLink(value: item) {
                    Label("Ansehen", systemImage: "play.fill")
                }
                .buttonStyle(PillButtonStyle())
            }
            .padding(56)
        }
        .frame(height: 540)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 80)
    }
}

struct EmptyHint: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 16) {
            Text(title).font(Theme.title(44))
            Text(text)
                .font(.callout)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 760)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
