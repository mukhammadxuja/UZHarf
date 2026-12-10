import AppKit
import ServiceManagement
import SwiftUI

private enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case apps = "Apps"
    case rules = "Rules"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .apps: return "square.grid.2x2.fill"
        case .rules: return "character.book.closed.fill"
        }
    }
}

private enum SettingsPalette {
    static let background = Color(red: 0.125, green: 0.145, blue: 0.17)
    static let panel = Color(red: 0.25, green: 0.27, blue: 0.31)
    static let line = Color.white.opacity(0.11)
    static let secondary = Color.white.opacity(0.57)
    static let accent = Color(red: 0.19, green: 0.57, blue: 0.99)
}

private struct SettingsGlass: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    let currentShortcut: (Shortcut) -> Bool
    let openAccessibility: () -> Void

    @State private var page: SettingsPage = .general
    @State private var recording = false
    @State private var keyMonitor: Any?
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var testInput = "O' g' sh ch"

    var body: some View {
        ZStack {
            SettingsGlass()
                .ignoresSafeArea()
            SettingsPalette.background.opacity(0.28)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    pageHeader
                    switch page {
                    case .general: generalPage
                    case .apps: appsPage
                    case .rules: rulesPage
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.top, 52)
                .padding(.bottom, 105)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            VStack {
                Spacer()
                tabBar
                    .padding(.bottom, 18)
            }
        }
        .frame(minWidth: 470, minHeight: 600)
        .preferredColorScheme(.dark)
        .tint(SettingsPalette.accent)
        .onAppear { loginStatus = SMAppService.mainApp.status }
        .onDisappear { stopRecording() }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(page.rawValue)
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(headerDetail)
                    .font(.system(size: 12))
                    .foregroundStyle(SettingsPalette.secondary)
            }
            Spacer()
        }
        .padding(.bottom, 3)
    }

    private var headerDetail: String {
        switch page {
        case .general: return "Typing and access"
        case .apps: return "Choose where conversion runs"
        case .rules: return "Choose the letters you use"
        }
    }

    private var generalPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group {
                row("Launch at login") {
                    nativeSwitch("Launch at login", isOn: Binding(
                        get: { loginStatus == .enabled },
                        set: { setLaunchAtLogin($0) }
                    ))
                }
                divider
                row("Keyboard shortcut", detail: "Toggle conversion in any app") {
                    pillButton(recording ? "Press keys…" : model.shortcut.title) {
                        startRecording()
                    }
                }
                divider
                row("Undo replacement", detail: "Backspace immediately after a converted letter") {
                    Image(systemName: "delete.left")
                        .font(.system(size: 17))
                        .foregroundStyle(SettingsPalette.secondary)
                }
                divider
                row("Convert selection", detail: "Select text, then press ⌃⌥Y") {
                    Image(systemName: "text.cursor")
                        .foregroundStyle(SettingsPalette.secondary)
                }
                divider
                row("Skip next word", detail: "Press ⌃⌥B before typing a word") {
                    Image(systemName: "forward.fill")
                        .foregroundStyle(SettingsPalette.secondary)
                }
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
            }

            sectionTitle("Access")
            group {
                row("Accessibility", detail: "Needed for instant replacement") {
                    pillButton("Open Settings", action: openAccessibility)
                }
            }
        }
    }

    private var appsPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            group {
                if model.appRules.isEmpty {
                    row("All apps enabled", detail: "Add an app to control it separately") {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(SettingsPalette.accent)
                    }
                } else {
                    ForEach(Array(model.appRules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 { divider }
                        row(rule.name, detail: rule.enabled
                            ? (rule.enabledGroups == nil ? "Using general rules" : "Custom letter rules")
                            : "Conversion paused") {
                            nativeSwitch("Conversion in \(rule.name)", isOn: Binding(
                                get: { model.appRules.first(where: { $0.id == rule.id })?.enabled ?? false },
                                set: { value in
                                    guard let offset = model.appRules.firstIndex(where: { $0.id == rule.id }) else { return }
                                    model.appRules[offset].enabled = value
                                }
                            ))
                            Button {
                                model.appRules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(SettingsPalette.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove \(rule.name)")
                        }
                        if rule.enabled {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("LETTER RULES")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(SettingsPalette.secondary)
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                                    ForEach(RuleGroup.allCases) { group in
                                        HStack {
                                            Text(group.title)
                                                .font(.system(size: 11))
                                                .foregroundStyle(.white)
                                            Spacer()
                                            nativeSwitch(group.title, isOn: Binding(
                                                get: {
                                                    guard let current = model.appRules.first(where: { $0.id == rule.id })
                                                    else { return false }
                                                    return model.groups(for: current).contains(group)
                                                },
                                                set: { enabled in
                                                    guard let offset = model.appRules.firstIndex(where: { $0.id == rule.id })
                                                    else { return }
                                                    var groups = model.groups(for: model.appRules[offset])
                                                    if enabled { groups.insert(group) } else { groups.remove(group) }
                                                    model.appRules[offset].enabledGroups = groups
                                                }
                                            ))
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                        }
                    }
                }
            }
            HStack {
                Spacer()
                pillButton("＋  Add App", action: addApplication)
            }
            if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
        }
    }

    private var rulesPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            group {
                ForEach(Array(RuleGroup.allCases.enumerated()), id: \.element.id) { index, rule in
                    if index > 0 { divider }
                    row(rule.title, detail: rule.example) {
                        nativeSwitch(rule.title, isOn: Binding(
                            get: { model.enabledGroups.contains(rule) },
                            set: { enabled in
                                if enabled {
                                    model.enabledGroups.insert(rule)
                                } else {
                                    model.enabledGroups.remove(rule)
                                }
                            }
                        ))
                    }
                }
            }
            sectionTitle("Try it")
            group {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Type or paste text")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SettingsPalette.secondary)
                    TextEditor(text: $testInput)
                        .font(.system(size: 13))
                        .frame(height: 78)
                        .scrollContentBackground(.hidden)
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 10).fill(SettingsPalette.panel))
                    Text("Result")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SettingsPalette.secondary)
                    Text(TextConverter.convert(testInput, groups: model.enabledGroups))
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsPage.allCases) { item in
                Button {
                    stopRecording()
                    withAnimation(.easeInOut(duration: 0.18)) { page = item }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.icon)
                            .font(.system(size: 15, weight: .semibold))
                        if page == item {
                            Text(item.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                    .foregroundStyle(page == item ? Color.white : SettingsPalette.secondary)
                    .frame(minWidth: page == item ? 108 : 42, minHeight: 40)
                    .background {
                        if page == item {
                            Capsule()
                                .fill(Color.white.opacity(0.13))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.13)))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.rawValue)
            }
        }
        .padding(6)
        .background {
            SettingsGlass(material: .popover, blendingMode: .withinWindow)
                .clipShape(Capsule())
            Capsule().fill(Color.white.opacity(0.09))
        }
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16)))
        .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
    }

    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background {
                SettingsGlass(material: .popover, blendingMode: .withinWindow)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color.white.opacity(0.06))
            }
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(SettingsPalette.line))
    }

    private func row<Trailing: View>(
        _ title: String, detail: String? = nil, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(SettingsPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            trailing()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: detail == nil ? 51 : 65)
    }

    private var divider: some View {
        Rectangle()
            .fill(SettingsPalette.line)
            .frame(height: 1)
            .padding(.horizontal, 16)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(SettingsPalette.secondary)
            .padding(.leading, 10)
    }

    private func nativeSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(SettingsPalette.accent)
            .accessibilityLabel(title)
    }

    private func pillButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(Capsule().fill(SettingsPalette.panel))
                .overlay(Capsule().strokeBorder(SettingsPalette.line))
        }
        .buttonStyle(.plain)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginStatus = SMAppService.mainApp.status
            model.errorMessage = nil
        } catch {
            model.errorMessage = error.localizedDescription
            loginStatus = SMAppService.mainApp.status
        }
    }

    private func addApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url {
            model.addApplication(url)
        }
    }

    private func startRecording() {
        stopRecording()
        recording = true
        model.errorMessage = nil
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                DispatchQueue.main.async { stopRecording() }
                return nil
            }
            guard let shortcut = Shortcut(event: event) else {
                model.errorMessage = "Control, Option yoki Command bilan tugma bosing."
                return nil
            }
            DispatchQueue.main.async {
                if currentShortcut(shortcut) { stopRecording() }
            }
            return nil
        }
    }

    private func stopRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        recording = false
    }
}
