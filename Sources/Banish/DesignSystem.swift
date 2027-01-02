import AppKit
import SwiftUI
import BanishCore

/// One place for spacing, radii, layout constants, type and colour so every
/// screen reads the same in light and dark mode. Colours are macOS semantic
/// colours, so the system adapts them to appearance and increased contrast.
enum DS {
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 6
        static let md: CGFloat = 8
        static let lg: CGFloat = 12
        static let xl: CGFloat = 16
        static let xxl: CGFloat = 20
        static let xxxl: CGFloat = 28
    }

    enum Radius {
        static let chip: CGFloat = 6
        static let control: CGFloat = 7
        static let card: CGFloat = 10
    }

    enum Layout {
        static let sidebarMin: CGFloat = 156
        static let sidebarIdeal: CGFloat = 160
        static let sidebarMax: CGFloat = 220
        static let appListWidth: CGFloat = 250
        static let rowMinHeight: CGFloat = 40
        static let appRowHeight: CGFloat = 42
        static let pagePadding: CGFloat = 16
        static let actionsGap: CGFloat = 8
    }

    /// Short, purposeful motion. Always pass these through `dsAnimation` so
    /// Reduce Motion turns them off.
    enum Motion {
        static let quick = Animation.easeOut(duration: 0.16)
        static let standard = Animation.easeOut(duration: 0.22)
    }
}

/// Semantic colour roles. System colours carry their own light/dark variants.
enum Palette {
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let raised = Color(nsColor: .controlBackgroundColor)
    static let sunken = Color(nsColor: .underPageBackgroundColor)
    /// Source-list column: a quiet step away from the canvas in both modes.
    static let sidebar = Color(nsColor: NSColor(name: "BanishSidebar") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.14, green: 0.14, blue: 0.15, alpha: 1)
            : NSColor(srgbRed: 0.898, green: 0.898, blue: 0.906, alpha: 1)
    })
    static let hairline = Color(nsColor: .separatorColor)
    static let textPrimary = Color(nsColor: .labelColor)
    /// Slightly stronger than secondaryLabelColor so captions and paths keep
    /// at least 4.5:1 contrast on the canvas in both modes.
    static let textSecondary = Color(nsColor: NSColor(name: "BanishSecondaryText") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.68)
            : NSColor(white: 0, alpha: 0.66)
    })
    static let textTertiary = Color(nsColor: NSColor(name: "BanishTertiaryText") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.45)
            : NSColor(white: 0, alpha: 0.45)
    })
    static let accent = Color.accentColor
    static let success = Color(nsColor: .systemGreen)
    static let warning = Color(nsColor: .systemOrange)
    static let danger = Color(nsColor: .systemRed)
    static let info = Color(nsColor: .systemBlue)
    static let neutral = Color(nsColor: .systemGray)
}

/// Type scale. Built on the system font so optical sizing and Dynamic Type
/// keep working.
extension Font {
    static let dsPageTitle = Font.system(.title2, weight: .semibold)
    static let dsSectionTitle = Font.system(.caption, weight: .semibold)
    static let dsRowTitle = Font.system(.body, weight: .medium)
    static let dsMeta = Font.system(.callout)
    static let dsCaption = Font.system(.caption)
    static let dsStat = Font.system(.callout, weight: .semibold)
    static let dsHeroNumber = Font.system(.title2, weight: .semibold)
}

/// A tinted capsule for certainty, source and status labels. The dot carries
/// the colour and the text stays label colour, so contrast holds in both modes.
struct StatusBadge: View {
    let text: String
    var color: Color = Palette.neutral
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }
            Text(verbatim: text)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.15), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.5))
        .fixedSize()
    }
}

/// Native-looking search field with a clear button and a visible focus ring.
struct SearchField: View {
    let placeholder: LocalizedStringKey
    @Binding var text: String
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.body)
                .focused(focus)
                .accessibilityLabel(Text(placeholder))
            if !text.isEmpty {
                Button {
                    text = ""
                    focus.wrappedValue = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.textTertiary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel(String(localized: "Clear search"))
            }
        }
        .padding(.horizontal, DS.Space.md)
        .padding(.vertical, 5)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: DS.Radius.control))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.control)
                .strokeBorder(focus.wrappedValue ? Palette.accent : Palette.hairline.opacity(0.9),
                              lineWidth: focus.wrappedValue ? 2 : 1)
        )
    }
}

/// Page heading for the main sections (Leftovers, History, Storage).
struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    private let trailing: Trailing

    init(title: String, subtitle: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.lg) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(verbatim: title)
                    .font(.dsPageTitle)
                Text(verbatim: subtitle)
                    .font(.dsMeta)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: DS.Space.md)
            trailing
        }
        .padding(.horizontal, DS.Layout.pagePadding)
        .padding(.top, DS.Space.lg)
        .padding(.bottom, DS.Space.md)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Small labelled number used in the app summary strip.
struct StatItem: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: title)
                .font(.dsCaption)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(verbatim: value)
                .font(.dsStat)
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A quiet icon-only row action with a real hit target and spoken label.
struct RowIconButton: View {
    let symbol: String
    let help: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(Palette.textSecondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// Rounded, hairline-bordered surface used for facts, summaries and cards.
struct CardSurface: ViewModifier {
    var padding: CGFloat = DS.Space.lg

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: DS.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.card)
                    .strokeBorder(Palette.hairline.opacity(0.7), lineWidth: 0.5)
            )
    }
}

extension View {
    func cardSurface(padding: CGFloat = DS.Space.lg) -> some View {
        modifier(CardSurface(padding: padding))
    }

    /// Applies an animation only when Reduce Motion is off.
    @ViewBuilder
    func dsAnimation<V: Equatable>(_ animation: Animation?, value: V, reduceMotion: Bool) -> some View {
        if reduceMotion {
            self
        } else {
            self.animation(animation, value: value)
        }
    }
}
