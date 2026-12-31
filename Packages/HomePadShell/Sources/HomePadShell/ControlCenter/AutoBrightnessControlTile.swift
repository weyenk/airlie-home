import HomePadCore
import HomePadUI
import SwiftUI

/// Control Center button for who sets the brightness for the room's light:
/// Airlie Home, iPadOS, or nobody. Tapping cycles Airlie Home -> iPad -> Off -> Airlie Home,
/// with a context menu to choose directly. It sits beside the brightness slider,
/// which raises or lowers Airlie Home's curve while Airlie Home's auto-brightness is on.
struct AutoBrightnessControlTile: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(KioskController.self) private var kiosk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var choice: AutoBrightnessChoice {
        settings[ShellSettings.autoBrightness]
    }

    var body: some View {
        Button {
            choose(choice.next)
        } label: {
            VStack(spacing: Theme.Spacing.xs) {
                Image(systemName: choice.systemImage)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(choice == .off ? Color.primary : Color.white)
                    .frame(width: Theme.Size.roundControl, height: Theme.Size.roundControl)
                    .background {
                        if choice != .off { Circle().fill(Color.blue) }
                    }
                    .glassEffect(choice == .off ? .regular.interactive() : .identity, in: Circle())
                    .editPulseBorder(in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce.down, options: .nonRepeating, value: reduceMotion ? "" : choice.rawValue)
                Text(choice.title)
                    .font(ToggleTile.roundLabelFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Auto-Brightness")
        .accessibilityValue(choice.title)
        .accessibilityHint("Switches between Airlie Home, iPad and off")
        .sensoryFeedback(.selection, trigger: choice)
        .contextMenu {
            ForEach(AutoBrightnessChoice.allCases) { option in
                Button {
                    choose(option)
                } label: {
                    Label(option == .off ? "Off" : "\(option.title) Auto-Brightness", systemImage: option.systemImage)
                }
            }
        }
    }

    /// Applies the choice at once instead of on the next tick.
    private func choose(_ option: AutoBrightnessChoice) {
        settings[ShellSettings.autoBrightness] = option
        kiosk.tick()
    }
}
