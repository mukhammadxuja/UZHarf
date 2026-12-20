import AppKit
import ServiceManagement
import SwiftUI

private enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case apps
    case rules

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .apps: return "square.grid.2x2.fill"
        case .rules: return "character.book.closed.fill"
        }
    }

    @MainActor
    func title(_ model: SettingsModel) -> String {
        switch self {
        case .general: return model.tr("Umumiy", "General")
        case .apps: return model.tr("Ilovalar", "Apps")
        case .rules: return model.tr("Qoidalar", "Rules")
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
    @ObservedObject var updateChecker: UpdateChecker
    let currentShortcut: (Shortcut) -> Bool
    let openAccessibility: () -> Void

    @State private var page: SettingsPage = .general
    @State private var recording = false
    @State private var keyMonitor: Any?
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var testInput = "O' g' sh ch chatgpt https://example.com"
    @State private var newException = ""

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
        .frame(minWidth: 470, minHeight: 620)
        .preferredColorScheme(.dark)
        .tint(SettingsPalette.accent)
        .onAppear { loginStatus = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }
        .onDisappear { stopRecording() }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(page.title(model))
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
        case .general: return model.tr("Yozish rejimi va ruxsatlar", "Typing mode and access")
        case .apps: return model.tr("Almashtirish qaysi ilovalarda ishlashini tanlang", "Choose where conversion runs")
        case .rules: return model.tr("Harflar, istisnolar va sinov", "Letters, exceptions, and preview")
        }
    }

    private var generalPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            group {
                row(
                    model.tr("Tizim bilan ishga tushish", "Launch at login"),
                    detail: launchAtLoginDetail
                ) {
                    if loginStatus == .requiresApproval {
                        pillButton(model.tr("Tasdiqlash", "Approve")) {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                    nativeSwitch(model.tr("Tizim bilan ishga tushish", "Launch at login"), isOn: Binding(
                        get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                        set: { setLaunchAtLogin($0) }
                    ))
                }
                divider
                row(
                    model.tr("Interfeys tili", "Interface language"),
                    detail: model.tr("Menyu va sozlamalar tili", "Language for menu and settings")
                ) {
                    Picker("", selection: $model.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
                divider
                row(
                    model.tr("Alifbo rejimi", "Conversion mode"),
                    detail: model.direction == .toNew
                        ? model.tr("Eski → Yangi (ö, ğ, ş, ç)", "Old → New (ö, ğ, ş, ç)")
                        : model.tr("Yangi → Eski (o', g', sh, ch)", "New → Old (o', g', sh, ch)")
                ) {
                    Picker("", selection: $model.direction) {
                        Text("ö ğ ş ç").tag(ConversionDirection.toNew)
                        Text("o' g' sh").tag(ConversionDirection.toOld)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                divider
                row(
                    model.tr("Aqlli chetlab o‘tish", "Smart bypass"),
                    detail: model.tr("URL, email, kod va camelCase’ni o‘zgartirmaydi", "Skips URLs, emails, code, and camelCase")
                ) {
                    nativeSwitch("Smart bypass", isOn: $model.smartBypass)
                }
                divider
                row(
                    model.tr("Paste paytida o‘girish", "Auto-convert on paste"),
                    detail: model.tr("⌘V bosilganda clipboard matnini o‘giradi", "Converts clipboard text on ⌘V")
                ) {
                    nativeSwitch("Auto-convert on paste", isOn: $model.autoConvertPaste)
                }
            }

            sectionTitle(model.tr("Qisqa tugmalar", "Shortcuts"))
            group {
                row(
                    model.tr("Yoqish / o‘chirish", "Toggle conversion"),
                    detail: model.tr("Istalgan ilovada almashtirishni boshqarish", "Toggle conversion in any app")
                ) {
                    pillButton(recording ? model.tr("Tugma bosing…", "Press keys…") : model.shortcut.title) {
                        startRecording()
                    }
                }
                divider
                row(
                    model.tr("Oxirgisini qaytarish", "Undo replacement"),
                    detail: model.tr("Almashtirilgan harfdan darhol keyin Backspace", "Backspace immediately after a converted letter")
                ) {
                    Image(systemName: "delete.left")
                        .font(.system(size: 16))
                        .foregroundStyle(SettingsPalette.secondary)
                }
                divider
                row(
                    model.tr("Belgilangan matnni o‘girish", "Convert selection"),
                    detail: model.tr("Matnni belgilab ⌃⌥Y bosing", "Select text, then press ⌃⌥Y")
                ) {
                    Text("⌃⌥Y")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(SettingsPalette.secondary)
                }
                divider
                row(
                    model.tr("Teskari o‘girish", "Reverse convert"),
                    detail: model.tr("Qarama-qarshi yo‘nalishda ⌃⌥⇧Y bosing", "Convert in opposite direction with ⌃⌥⇧Y")
                ) {
                    Text("⌃⌥⇧Y")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(SettingsPalette.secondary)
                }
                divider
                row(
                    model.tr("Keyingi so‘zni o‘tkazish", "Skip next word"),
                    detail: model.tr("So‘z yozishdan oldin ⌃⌥B bosing", "Press ⌃⌥B before typing a word")
                ) {
                    Text("⌃⌥B")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(SettingsPalette.secondary)
                }
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
            }

            sectionTitle(model.tr("Ruxsat va yangilanish", "Access & Updates"))
            group {
                row(
                    "Accessibility",
                    detail: model.tr("Tezkor almashtirish uchun kerak", "Needed for instant replacement")
                ) {
                    pillButton(model.tr("Sozlamalarni ochish", "Open Settings"), action: openAccessibility)
                }
                divider
                row(
                    model.tr("Yangilanishlar", "Updates"),
                    detail: updateStatusDetail
                ) {
                    if case .updateAvailable = updateChecker.status {
                        pillButton(model.tr("Yuklab olish", "Download")) {
                            updateChecker.openLatestRelease()
                        }
                    } else {
                        pillButton(model.tr("Tekshirish", "Check")) {
                            updateChecker.check()
                        }
                    }
                }
            }
        }
    }

    private var updateStatusDetail: String {
        switch updateChecker.status {
        case .idle:
            return model.tr("Joriy versiya: v\(updateChecker.currentVersion)", "Current version: v\(updateChecker.currentVersion)")
        case .checking:
            return model.tr("Tekshirilmoqda…", "Checking…")
        case .upToDate(let version):
            return model.tr("Eng so‘nggi versiya (v\(version))", "Up to date (v\(version))")
        case .updateAvailable(let version, _):
            return model.tr("Yangi versiya mavjud: v\(version)", "Update available: v\(version)")
        case .failed:
            return model.tr("Tekshirib bo‘lmadi", "Could not check for updates")
        }
    }

    private var appsPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle(model.tr("Tezkor andozalar (pauza qilish)", "Quick presets (pause)"))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(AppPreset.common) { preset in
                    let isPaused = model.isAppPaused(preset.bundleID)
                    Button {
                        if isPaused {
                            model.appRules.removeAll { $0.bundleID == preset.bundleID }
                        } else {
                            model.addPreset(preset)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: preset.icon)
                                .font(.system(size: 12, weight: .semibold))
                            Text(preset.name)
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Image(systemName: isPaused ? "pause.circle.fill" : "plus.circle")
                                .foregroundStyle(isPaused ? SettingsPalette.accent : SettingsPalette.secondary)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(isPaused ? 0.14 : 0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isPaused ? SettingsPalette.accent.opacity(0.6) : SettingsPalette.line))
                    }
                    .buttonStyle(.plain)
                }
            }

            group {
                if model.appRules.isEmpty {
                    row(
                        model.tr("Barcha ilovalar faol", "All apps enabled"),
                        detail: model.tr("Alohida boshqarish uchun ilova qo‘shing", "Add an app to control it separately")
                    ) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(SettingsPalette.accent)
                    }
                } else {
                    ForEach(Array(model.appRules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 { divider }
                        row(rule.name, detail: rule.enabled
                            ? (rule.enabledGroups == nil
                                ? model.tr("Umumiy qoidalar ishlaydi", "Using general rules")
                                : model.tr("Maxsus harf qoidalari", "Custom letter rules"))
                            : model.tr("Almashtirish to‘xtatilgan", "Conversion paused")) {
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
                                Text(model.tr("HARF QOIDALARI", "LETTER RULES"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(SettingsPalette.secondary)
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                                    ForEach(RuleGroup.allCases) { group in
                                        HStack {
                                            Text(model.direction == .toNew ? group.title : group.reverseTitle)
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
                pillButton(model.tr("＋  Ilova qo‘shish", "＋  Add App"), action: addApplication)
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
                    row(
                        model.direction == .toNew ? rule.title : rule.reverseTitle,
                        detail: rule.example
                    ) {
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

            sectionTitle(model.tr("Istisno so‘zlar (o‘zgartirilmaydi)", "Exceptions (never converted)"))
            group {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        TextField(model.tr("So‘z qo‘shish (masalan: chatgpt)", "Add word (e.g. chatgpt)"), text: $newException)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 10).fill(SettingsPalette.panel))
                            .onSubmit { submitException() }
                        pillButton(model.tr("Qo‘shish", "Add")) {
                            submitException()
                        }
                    }
                    if model.exceptions.isEmpty {
                        Text(model.tr("Istisno so‘zlar yo‘q", "No exception words"))
                            .font(.system(size: 12))
                            .foregroundStyle(SettingsPalette.secondary)
                    } else {
                        FlowLayout(spacing: 6) {
                            ForEach(model.exceptions, id: \.self) { word in
                                HStack(spacing: 5) {
                                    Text(word)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.white)
                                    Button {
                                        model.removeException(word)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(SettingsPalette.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.white.opacity(0.1)))
                                .overlay(Capsule().strokeBorder(SettingsPalette.line))
                            }
                        }
                    }
                }
                .padding(16)
            }

            sectionTitle(model.tr("Sinab ko‘rish", "Try it"))
            group {
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.tr("Matn yozing yoki joylang", "Type or paste text"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SettingsPalette.secondary)
                    TextEditor(text: $testInput)
                        .font(.system(size: 13))
                        .frame(height: 78)
                        .scrollContentBackground(.hidden)
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 10).fill(SettingsPalette.panel))
                    Text(model.tr("Natija", "Result"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SettingsPalette.secondary)
                    Text(TextConverter.convert(
                        testInput,
                        groups: model.enabledGroups,
                        direction: model.direction,
                        smartBypass: model.smartBypass,
                        exceptions: Set(model.exceptions)
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
        }
    }

    private func submitException() {
        model.addException(newException)
        newException = ""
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
                            Text(item.title(model))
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
                .accessibilityLabel(item.title(model))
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
            .padding(.leading, 2)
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

    private var launchAtLoginDetail: String? {
        switch loginStatus {
        case .requiresApproval:
            return model.tr(
                "System Settings → Login Items bo‘limida tasdiqlang",
                "Approve in System Settings → Login Items"
            )
        case .notFound:
            return model.tr(
                "Faqat /Applications dan ochilganda ishlaydi",
                "Only available when running from /Applications"
            )
        default:
            return nil
        }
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
            let status = SMAppService.mainApp.status
            loginStatus = status
            if status == .requiresApproval {
                model.errorMessage = nil
                SMAppService.openSystemSettingsLoginItems()
            } else {
                model.errorMessage = model.tr(
                    "Tizim bilan ishga tushishni yoqib bo‘lmadi: \(error.localizedDescription)",
                    "Could not update Launch at Login: \(error.localizedDescription)"
                )
            }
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
                model.errorMessage = model.tr(
                    "Control, Option yoki Command bilan tugma bosing.",
                    "Press a key with Control, Option, or Command."
                )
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

private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 400
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
