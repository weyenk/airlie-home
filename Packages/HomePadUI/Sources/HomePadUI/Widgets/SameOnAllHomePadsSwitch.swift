import HomePadCore
import SwiftUI

/// Same on All Airlie Homes, on Edit Widget under the preview. On, the widget's
/// settings are the same on every Airlie Home in the household. Off, each Airlie Home
/// keeps its own, such as each room's lights in Home Favorites, and the widget
/// still sits in the same place on all of them
/// (`WidgetSettings.isSameOnAllHomePads`). The switch itself is shared.
struct SameOnAllHomePadsSwitch: View {
    @Binding var settings: WidgetSettings

    /// Shown while this Airlie Home shares its setup with another one, so a
    /// Airlie Home on its own has no extra control, and while the switch is off,
    /// so a widget is never left off with no way back.
    static func isShown(for settings: WidgetSettings, homePadsSharingSetup: Int) -> Bool {
        homePadsSharingSetup > 0 || !settings.isSameOnAllHomePads
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Toggle("Same on All Airlie Homes", isOn: isOn)
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: Theme.Size.tapTarget)
                .background(.groupedRow, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            Text("When off, each Airlie Home keeps its own settings for this widget, and changes made here stay on this Airlie Home. The widget still sits in the same place on every Airlie Home.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Spacing.m)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { settings.isSameOnAllHomePads },
            set: { settings.setSameOnAllHomePads($0) }
        )
    }
}
