import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Restrained ChatGPT Blue-First Design System (White/Slate Base + ChatGPT Blue + Subtle Mic Amber)

enum ChatGPTPalette {
    static let canvasBG = Color(nsColor: NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.065, green: 0.068, blue: 0.080, alpha: 1.0)
            : NSColor(srgbRed: 0.960, green: 0.965, blue: 0.975, alpha: 1.0)
    })

    static let cardBG = Color(nsColor: NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.118, green: 0.122, blue: 0.140, alpha: 1.0)
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    })

    static let subtleChipBG = Color(nsColor: NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.175, green: 0.182, blue: 0.208, alpha: 1.0)
            : NSColor(srgbRed: 0.942, green: 0.946, blue: 0.956, alpha: 1.0)
    })

    static let segmentedPillActiveBG = Color(nsColor: NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.255, green: 0.265, blue: 0.300, alpha: 1.0)
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    })

    static let neutralSlate = Color(nsColor: NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.78, green: 0.80, blue: 0.85, alpha: 1.0)
            : NSColor(srgbRed: 0.30, green: 0.34, blue: 0.42, alpha: 1.0)
    })

    static let cardBorder = Color(nsColor: NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedWhite: 1.0, alpha: 0.075)
            : NSColor(srgbRed: 0.08, green: 0.12, blue: 0.22, alpha: 0.05)
    })

    static let switchTrackOff = Color(nsColor: NSColor(name: nil) { app in
        app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.22, green: 0.23, blue: 0.26, alpha: 1.0)
            : NSColor(srgbRed: 0.875, green: 0.885, blue: 0.905, alpha: 1.0)
    })

    // Disciplined 3-accent hierarchy:
    // 1. Primary Interactive Accent: ChatGPT Blue
    static let blue = Color(.sRGB, red: 0.145, green: 0.455, blue: 0.955, opacity: 1.0)
    // 2. Semantic Mic Indicator (matches macOS menu bar mic amber)
    static let amber = Color(.sRGB, red: 0.945, green: 0.520, blue: 0.160, opacity: 1.0)
    // 3. Subtle Live Guard Status Dot
    static let statusGreen = Color(.sRGB, red: 0.075, green: 0.635, blue: 0.490, opacity: 1.0)
}

/// ChatGPT Blue Capsule Switch
struct AccentSwitch: View {
    @Binding var isOn: Bool
    var compact: Bool = false

    var body: some View {
        let w: CGFloat = compact ? 35 : 41
        let h: CGFloat = compact ? 20 : 23.5
        let knob: CGFloat = compact ? 16 : 19.5

        Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? ChatGPTPalette.blue : ChatGPTPalette.switchTrackOff)
                    .frame(width: w, height: h)

                Circle()
                    .fill(Color.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.14), radius: 1.8, x: 0, y: 1)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Neutral Floating-White Segmented Pill (`中 | EN`)
struct LanguagePillPicker: View {
    @ObservedObject var store = AppStateStore.shared

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppLanguage.allCases) { item in
                let active = (store.language == item)
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                        store.language = item
                    }
                } label: {
                    Text(item.shortLabel)
                        .font(.system(size: 10.5, weight: active ? .semibold : .medium, design: .rounded))
                        .foregroundColor(active ? .primary : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(active ? ChatGPTPalette.segmentedPillActiveBG : Color.clear)
                                .shadow(color: active ? .black.opacity(0.07) : .clear, radius: 2, x: 0, y: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(
            Capsule(style: .continuous)
                .fill(ChatGPTPalette.subtleChipBG)
        )
    }
}

/// Modular Card Container
struct ModularTile<Content: View>: View {
    var padding: CGFloat = 15
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(ChatGPTPalette.cardBG)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(ChatGPTPalette.cardBorder, lineWidth: 1)
            )
            .shadow(color: Color(red: 0.06, green: 0.12, blue: 0.26).opacity(0.04), radius: 9, x: 0, y: 2)
    }
}

// MARK: - Main Modular Window (`504 × 572`)

struct SettingsView: View {
    @ObservedObject var store = AppStateStore.shared
    @ObservedObject var updater = UpdateManager.shared

    let onToggleLaunchAtLogin: (Bool) -> Void
    let onQuitApp: () -> Void

    private var l10n: L10n { store.l10n }

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 24)

            VStack(spacing: 13) {
                headerModule
                heroStageModule
                modularFeatureGrid
                bottomDualModules
                footerBar
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .frame(width: 504, height: 572)
        .background(ChatGPTPalette.canvasBG)
    }

    // MARK: - 1. Top Header Bar

    private var headerModule: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .shadow(color: ChatGPTPalette.blue.opacity(0.20), radius: 5, x: 0, y: 2)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Text(l10n.appTitle)
                        .font(.system(size: 18, weight: .bold))
                        .tracking(-0.3)
                    statusCapsule
                }
                Text(l10n.appSubtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }

            Spacer()

            LanguagePillPicker()

            AccentSwitch(isOn: $store.masterEnabled)
        }
        .padding(.bottom, 3)
    }

    private var statusCapsule: some View {
        let (label, color): (String, Color) = {
            if !store.masterEnabled { return (l10n.statusPaused, .secondary) }
            if store.isMicInterrupting { return (l10n.statusMicActive, ChatGPTPalette.amber) }
            return (l10n.statusGuarding, ChatGPTPalette.statusGreen)
        }()
        return HStack(spacing: 4.5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(color.opacity(0.11))
        .clipShape(Capsule())
    }

    // MARK: - 2. Hero Live Stage Module

    private var heroStageModule: some View {
        ModularTile(padding: 15) {
            HStack(spacing: 13) {
                if !store.masterEnabled {
                    neutralBadge("pause.fill", size: 40, iconSize: 15)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.stagePausedTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(.secondary)
                        Text(l10n.stagePausedHint)
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary.opacity(0.8))
                    }
                } else if store.isMicInterrupting {
                    tintedBadge("mic.fill", color: ChatGPTPalette.amber, size: 40, iconSize: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.stageMicTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(ChatGPTPalette.amber)
                        Text(l10n.stageMicHint)
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                } else if let active = store.currentFocusApp {
                    Image(nsImage: active.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.08), radius: 3, x: 0, y: 1)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(active.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                        Text(l10n.stagePlayingHint)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(ChatGPTPalette.blue)
                    }
                } else {
                    tintedBadge("waveform", color: ChatGPTPalette.blue, size: 40, iconSize: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.stageIdleTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(l10n.stageIdleHint)
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                if store.masterEnabled && !store.waitingStackApps.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(store.waitingStackApps.prefix(2)) { app in
                            Image(nsImage: app.icon)
                                .resizable()
                                .frame(width: 19, height: 19)
                                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        }
                        Text(l10n.stageWaitingBadge)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(ChatGPTPalette.subtleChipBG)
                    .clipShape(Capsule())
                } else if store.masterEnabled && store.currentFocusApp != nil && !store.isMicInterrupting {
                    equalizerBadge
                }
            }
        }
    }

    private var equalizerBadge: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach([8.0, 15.0, 11.0, 6.0], id: \.self) { h in
                Capsule()
                    .fill(ChatGPTPalette.blue)
                    .frame(width: 2.8, height: h)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(ChatGPTPalette.blue.opacity(0.09))
        .clipShape(Capsule())
    }

    // MARK: - 3. Restrained 2x2 Modular Bento Grid

    private var modularFeatureGrid: some View {
        let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: cols, spacing: 12) {
            // Mic: Warm macOS Mic Amber
            featureBentoCard(
                symbol: "mic.fill",
                badgeTint: ChatGPTPalette.amber,
                title: l10n.micCardTitle,
                desc: l10n.micCardDesc,
                isOn: $store.micPauseEnabled,
                enabled: store.masterEnabled
            )

            // Window Focus: ChatGPT Blue
            featureBentoCard(
                symbol: "macwindow.on.rectangle",
                badgeTint: ChatGPTPalette.blue,
                title: l10n.focusCardTitle,
                desc: l10n.focusCardDesc,
                isOn: $store.singleFocusEnabled,
                enabled: store.masterEnabled
            )

            // Auto Resume: ChatGPT Blue (cohesive media focus family!)
            featureBentoCard(
                symbol: "arrow.uturn.backward",
                badgeTint: ChatGPTPalette.blue,
                title: l10n.resumeCardTitle,
                desc: l10n.resumeCardDesc,
                isOn: $store.stackAutoResumeEnabled,
                enabled: store.masterEnabled && store.singleFocusEnabled
            )

            // Allowlist: Calm Neutral Slate
            allowlistBentoCard
        }
    }

    private func featureBentoCard(
        symbol: String,
        badgeTint: Color,
        title: String,
        desc: String,
        isOn: Binding<Bool>,
        enabled: Bool
    ) -> some View {
        ModularTile(padding: 15) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    tintedBadge(symbol, color: badgeTint, size: 35, iconSize: 14.5)
                    Spacer()
                    AccentSwitch(isOn: isOn, compact: true)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(desc)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.48)
    }

    private var allowlistBentoCard: some View {
        ModularTile(padding: 15) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 6) {
                    tintedBadge("checkmark.shield.fill", color: ChatGPTPalette.statusGreen, size: 35, iconSize: 15)

                    if !store.whitelistedApps.isEmpty {
                        HStack(spacing: -5) {
                            ForEach(store.whitelistedApps.prefix(3)) { item in
                                Button {
                                    store.removeWhitelistApp(bundleID: item.bundleID)
                                } label: {
                                    Image(nsImage: AppIconCache.shared.icon(forAppPath: item.appPath, bundleID: item.bundleID))
                                        .resizable()
                                        .frame(width: 22, height: 22)
                                        .clipShape(Circle())
                                        .overlay(Circle().stroke(ChatGPTPalette.cardBG, lineWidth: 1.5))
                                }
                                .buttonStyle(.plain)
                                .help(item.displayName)
                            }
                        }
                        .padding(.leading, 2)
                    }

                    Spacer()

                    Button {
                        pickApplicationForWhitelist()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text(l10n.addButton)
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(ChatGPTPalette.neutralSlate)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(ChatGPTPalette.subtleChipBG)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(l10n.allowlistCardTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(store.whitelistedApps.isEmpty
                         ? l10n.allowlistEmptyDesc
                         : l10n.allowlistCountDesc(store.whitelistedApps.count))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - 4. Calm Neutral Bottom Dual Modules

    private var bottomDualModules: some View {
        HStack(spacing: 12) {
            ModularTile(padding: 13) {
                VStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Text(l10n.shortcutLabel)
                            .font(.system(size: 12.5, weight: .medium))
                        Text("⌃⌥M")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(ChatGPTPalette.subtleChipBG)
                            .clipShape(Capsule())
                        Spacer()
                        AccentSwitch(isOn: $store.globalHotkeyEnabled, compact: true)
                    }

                    HStack {
                        Text(l10n.launchAtLoginLabel)
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        AccentSwitch(
                            isOn: Binding(
                                get: { store.launchAtLogin },
                                set: { onToggleLaunchAtLogin($0) }
                            ),
                            compact: true
                        )
                    }
                }
            }

            ModularTile(padding: 13) {
                VStack(spacing: 10) {
                    HStack {
                        Text("v\(updater.currentVersion)")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(ChatGPTPalette.subtleChipBG)
                            .clipShape(Capsule())
                        Spacer()
                        Text(l10n.autoUpdateLabel)
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                        AccentSwitch(isOn: $store.autoCheckUpdates, compact: true)
                    }

                    updateActionPill
                }
            }
        }
    }

    @ViewBuilder
    private var updateActionPill: some View {
        switch updater.state {
        case .idle:
            Button {
                updater.checkForUpdates(isManual: true)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11, weight: .medium))
                    Text(l10n.checkUpdateButton)
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(ChatGPTPalette.neutralSlate)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background(ChatGPTPalette.subtleChipBG)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
                Text(l10n.checkingUpdateLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background(ChatGPTPalette.subtleChipBG)
            .clipShape(Capsule())

        case .upToDate:
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundColor(ChatGPTPalette.statusGreen)
                Text(l10n.upToDateLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(ChatGPTPalette.statusGreen)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(ChatGPTPalette.statusGreen.opacity(0.10))
            .clipShape(Capsule())

        case let .available(ver, _, _):
            Button {
                updater.performOneClickUpdate()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 11.5))
                    Text(l10n.updateAvailableButton(ver))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background(ChatGPTPalette.blue)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

        case let .downloading(pct):
            Text(l10n.updatingProgressLabel(pct))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(ChatGPTPalette.blue)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background(ChatGPTPalette.blue.opacity(0.10))
                .clipShape(Capsule())

        case let .error(fallbackURL):
            Button {
                NSWorkspace.shared.open(fallbackURL)
                updater.state = .idle
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.right.circle")
                        .font(.system(size: 11))
                    Text(l10n.updateFailedLabel)
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundColor(ChatGPTPalette.neutralSlate)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background(ChatGPTPalette.subtleChipBG)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 5. Quiet Neutral Footer

    private var footerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 10.5))
                Text(l10n.zeroPermFooter)
                    .font(.system(size: 11))
            }
            .foregroundColor(.secondary.opacity(0.78))

            Spacer()

            Button {
                NSWorkspace.shared.open(updater.repoHomeURL)
            } label: {
                Text(l10n.githubLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)

            Text("·")
                .foregroundColor(.secondary.opacity(0.4))

            Button(action: onQuitApp) {
                Text(l10n.quitAppButton)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private func tintedBadge(_ symbol: String, color: Color, size: CGFloat, iconSize: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.10))
                .frame(width: size, height: size)
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundColor(color)
        }
    }

    private func neutralBadge(_ symbol: String, size: CGFloat, iconSize: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(ChatGPTPalette.subtleChipBG)
                .frame(width: size, height: size)
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundColor(ChatGPTPalette.neutralSlate)
        }
    }

    private func pickApplicationForWhitelist() {
        let panel = NSOpenPanel()
        panel.title = l10n.pickAllowlistPanelTitle
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            let bundle = Bundle(url: url)
            let bid = bundle?.bundleIdentifier ?? ""
            let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            if !bid.isEmpty {
                store.addWhitelistApp(bundleID: bid, displayName: name, appPath: url.path)
            }
        }
    }
}
