import SwiftUI
import AppKit

/// Restrained ChatGPT Blue-First Menu Bar Popover (`312pt`)
struct MenuBarPopoverView: View {
    @ObservedObject var store = AppStateStore.shared
    @ObservedObject var updater = UpdateManager.shared

    let onOpenMainWindow: () -> Void
    let onQuitApp: () -> Void

    private var l10n: L10n { store.l10n }

    var body: some View {
        VStack(spacing: 12) {
            // 1. Header
            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(l10n.appTitle)
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                LanguagePillPicker()
                AccentSwitch(isOn: $store.masterEnabled, compact: true)
            }

            // 2. Stage Module
            HStack(spacing: 10) {
                if !store.masterEnabled {
                    popoverBadge("pause.fill", color: .secondary)
                    Text(l10n.stagePausedTitle)
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                } else if store.isMicInterrupting {
                    popoverBadge("mic.fill", color: ChatGPTPalette.amber)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.stageMicTitle).font(.system(size: 12.5, weight: .semibold)).foregroundColor(ChatGPTPalette.amber)
                        Text(l10n.stageMicHint).font(.system(size: 10.5)).foregroundColor(.secondary).lineLimit(1)
                    }
                } else if let active = store.currentFocusApp {
                    Image(nsImage: active.icon)
                        .resizable()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(active.displayName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        Text(store.waitingStackApps.isEmpty
                             ? l10n.stagePlayingHint
                             : l10n.waitingForApp(store.waitingStackApps.first!.displayName))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(store.waitingStackApps.isEmpty ? ChatGPTPalette.blue : .secondary)
                            .lineLimit(1)
                    }
                } else {
                    popoverBadge("waveform", color: ChatGPTPalette.blue)
                    Text(l10n.stageIdleTitle)
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )

            // 3. Restrained Modular Tiles
            VStack(spacing: 7) {
                popoverTile(symbol: "mic.fill", accent: ChatGPTPalette.amber, title: l10n.micCardTitle, isOn: $store.micPauseEnabled)
                popoverTile(symbol: "macwindow.on.rectangle", accent: ChatGPTPalette.blue, title: l10n.focusCardTitle, isOn: $store.singleFocusEnabled)
                popoverTile(symbol: "arrow.uturn.backward", accent: ChatGPTPalette.blue, title: l10n.resumeCardTitle, isOn: $store.stackAutoResumeEnabled)
                    .disabled(!store.singleFocusEnabled)
                    .opacity(store.singleFocusEnabled ? 1.0 : 0.45)
            }
            .disabled(!store.masterEnabled)
            .opacity(store.masterEnabled ? 1.0 : 0.48)

            // 4. Calm Footer
            HStack {
                Button(action: onOpenMainWindow) {
                    Text(l10n.openSettingsMenu)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)

                if case let .available(ver, _, _) = updater.state {
                    Button {
                        updater.performOneClickUpdate()
                    } label: {
                        Text("v\(ver)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(ChatGPTPalette.blue)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button(action: onQuitApp) {
                    Text(l10n.quitAppButton)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary.opacity(0.8))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
        }
        .padding(15)
        .frame(width: 312)
    }

    private var statusColor: Color {
        if !store.masterEnabled { return .secondary.opacity(0.5) }
        if store.isMicInterrupting { return ChatGPTPalette.amber }
        return ChatGPTPalette.statusGreen
    }

    private func popoverBadge(_ symbol: String, color: Color) -> some View {
        ZStack {
            Circle().fill(color.opacity(0.11)).frame(width: 32, height: 32)
            Image(systemName: symbol).font(.system(size: 13.5, weight: .semibold)).foregroundColor(color)
        }
    }

    private func popoverTile(symbol: String, accent: Color, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(accent.opacity(0.11)).frame(width: 26, height: 26)
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(accent)
            }
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
            Spacer()
            AccentSwitch(isOn: isOn, compact: true)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}
