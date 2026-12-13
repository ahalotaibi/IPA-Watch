import SwiftUI

struct WatchLiquidChoice: Identifiable {
    let id: String
    let title: Text
    let icon: String
    var color: Color? = nil
    var selected = false
    let action: () -> Void
}

private struct WatchLiquidSurface: View {
    let compact: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 22 : 19, style: .continuous)
        ZStack {
            if opaque {
                shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
            } else {
                shape.fill(.regularMaterial)
            }
            shape.strokeBorder(Color.primary.opacity(opaque ? 0.24 : 0.11), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }
}

// Only the theme chooser uses this clear glass. Action sheets and Add pills
// keep their original, higher-opacity surface.
private struct WatchThemeSelectorGlass: View {
    let compact: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 22 : 19, style: .continuous)
        let light = scheme == .light
        ZStack {
            if opaque {
                shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
            } else {
                shape.fill(.ultraThinMaterial).opacity(compact ? 0.22 : 0.30)
                shape.fill(light ? Color.white.opacity(compact ? 0.16 : 0.23)
                                 : Color.black.opacity(compact ? 0.09 : 0.16))
            }
            shape.strokeBorder(LinearGradient(colors: [
                Color.white.opacity(opaque ? 0.31 : (light ? 0.54 : 0.34)),
                Color.primary.opacity(opaque ? 0.23 : 0.09),
                Color.primary.opacity(opaque ? 0.25 : 0.17)
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }
}

struct WatchLiquidThemeChooser: View {
    let themes: [WatchLiquidChoice]
    let selectedTheme: WatchLiquidChoice
    let details: [WatchLiquidChoice]
    let detailGroupID: String?
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func setExpanded(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) { expanded = value }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            trigger
            if expanded {
                panel
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -5)))
            }
        }
        .buttonStyle(.plain)
    }

    private var trigger: some View {
        Button {
            setExpanded(!expanded)
        } label: {
            HStack(spacing: 9) {
                Label { Text("theme-selection") } icon: { Image(systemName: selectedTheme.icon) }
                Spacer(minLength: 9)
                selectedTheme.title
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
            .background(WatchThemeSelectorGlass(compact: true))
        }
        .accessibilityLabel(Text("theme-selection"))
        .accessibilityValue(selectedTheme.title)
        .accessibilityHint(Text(expanded ? "liquid-collapse" : "liquid-expand"))
        .accessibilityIdentifier("ipa-watch-theme-picker")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(themes) { theme in
                Button {
                    theme.action()
                    if !["lighthouse", "snow", "glass"].contains(theme.id) { setExpanded(false) }
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: theme.icon).frame(width: 21)
                        theme.title
                        Spacer(minLength: 10)
                        if theme.selected { Image(systemName: "checkmark").font(.caption.weight(.semibold)) }
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .background(Color.primary.opacity(theme.selected ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 11))
                }
                .accessibilityLabel(theme.title)
                .accessibilityIdentifier("ipa-watch-liquid-theme-" + theme.id)
                .accessibilityAddTraits(theme.selected ? .isSelected : [])
            }
            if !details.isEmpty, let detailGroupID {
                detailRow
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(detailGroupID)
            }
        }
        .padding(7)
        .background(WatchThemeSelectorGlass(compact: false))
    }

    private var detailRow: some View {
        HStack(spacing: 8) {
            ForEach(details) { option in
                Button {
                    option.action()
                    setExpanded(false)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: option.icon)
                            .foregroundStyle(option.color ?? .primary)
                            .accessibilityHidden(true)
                        option.title.font(.caption.weight(option.selected ? .semibold : .regular))
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.primary.opacity(option.selected ? 0.09 : 0.025), in: Capsule())
                    .overlay {
                        if option.selected { Capsule().strokeBorder(Color.primary.opacity(0.27), lineWidth: 0.75) }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(option.selected ? .isSelected : [])
                .accessibilityIdentifier("ipa-watch-liquid-value-" + option.id)
            }
        }
        .padding(.top, 4)
    }
}

struct WatchLiquidActionMenu: View {
    let title: LocalizedStringKey
    let icon: String
    let identifier: String
    let actions: [WatchLiquidChoice]
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func setExpanded(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)) { expanded = value }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Button {
                setExpanded(!expanded)
            } label: {
                Image(systemName: expanded && icon != "plus" ? "xmark" : icon)
                    .font(.system(size: 17, weight: .semibold))
                    .rotationEffect(.degrees(expanded && icon == "plus" ? 45 : 0))
                    .frame(width: 44, height: 44)
                    .background(WatchLiquidSurface(compact: true))
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(title))
            .accessibilityHint(Text(expanded ? "liquid-collapse" : "liquid-expand"))
            .accessibilityIdentifier(identifier)
            if expanded {
                choices
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.90, anchor: .topTrailing)))
            }
        }
        .buttonStyle(.plain)
    }

    private var choices: some View {
        VStack(alignment: .trailing, spacing: 5) {
            ForEach(actions) { option in
                Button {
                    setExpanded(false)
                    option.action()
                } label: {
                    Label { option.title } icon: { Image(systemName: option.icon) }
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 44)
                        .background(WatchLiquidSurface(compact: true))
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier(identifier + "-" + option.id)
            }
        }
    }
}

/// The header is always laid out at its collapsed height. Only the search/list
/// layer gets a temporary overlay, so neither the search field nor scroll offset
/// moves when + opens. No hit-testing shield exists while the menu is closed.
struct WatchAddLiquidHeader: View {
    let content: AnyView
    let backdrop: AnyView
    let actions: [WatchLiquidChoice]
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func setExpanded(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)) { expanded = value }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content.overlay(alignment: .topTrailing) {
                if expanded { floatingActions }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("add-tab")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("ipa-watch-fixed-page-title")
            Spacer(minLength: 12)
            Button {
                setExpanded(!expanded)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .rotationEffect(.degrees(expanded ? 45 : 0))
                    .frame(width: 44, height: 44)
                    .background(WatchLiquidSurface(compact: true))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("add-tab"))
            .accessibilityHint(Text(expanded ? "liquid-collapse" : "liquid-expand"))
            .accessibilityIdentifier("ipa-watch-add-liquid")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 3)
        .background(backdrop)
    }

    private var floatingActions: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { setExpanded(false) }
                .accessibilityHidden(true)
            VStack(alignment: .trailing, spacing: 5) {
                ForEach(actions) { option in
                    Button {
                        setExpanded(false)
                        option.action()
                    } label: {
                        Label { option.title } icon: { Image(systemName: option.icon) }
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 44)
                            .background(WatchLiquidSurface(compact: true))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ipa-watch-add-liquid-" + option.id)
                }
            }
            .padding(.trailing, 20)
            .padding(.top, 5)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.90, anchor: .topTrailing)))
        }
    }
}
