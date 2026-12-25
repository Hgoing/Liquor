// Native macOS 14+ SwiftUI views for Liquor (NavigationSplitView + unified toolbar + native inspector).
import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum NavSection: String, CaseIterable, Identifiable {
    case programs, graphics, patches, resources, snapshots
    var id: String { rawValue }

    var title: String {
        switch self {
        case .programs: return L("Programs", "프로그램")
        case .graphics: return L("Graphics & Display", "그래픽·화면")
        case .patches: return L("Patches", "호환성 패치")
        case .resources: return L("Resources", "자원·정리")
        case .snapshots: return L("Snapshots", "스냅샷")
        }
    }

    var icon: String {
        switch self {
        case .programs: return "square.grid.2x2"
        case .graphics: return "sparkles.tv"
        case .patches: return "puzzlepiece.extension"
        case .resources: return "gauge.with.dots.needle.33percent"
        case .snapshots: return "clock.arrow.circlepath"
        }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var pc: PC
    @Binding var selection: NavSection
    let onNewPC: () -> Void
    let onDeletePC: () -> Void
    let onConfirmUpdate: () -> Void
    let onConfirmRestart: () -> Void
    let onConfirmShutdown: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            pcSwitcherHeader
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

            List(NavSection.allCases, selection: $selection) { item in
                HStack(spacing: 8) {
                    Label(item.title, systemImage: item.icon)
                    Spacer()
                    sidebarBadge(for: item)
                }
                .tag(item)
            }
            .listStyle(.sidebar)

            Divider()
            sidebarFooter
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
        }
    }

    private var pcSwitcherHeader: some View {
        Menu {
            ForEach(pc.pcs, id: \.self) { name in
                Button {
                    pc.switchPC(name)
                } label: {
                    if name == pc.current {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
            Divider()
            Button { onNewPC() } label: {
                Label(L("New PC…", "새 컴퓨터…"), systemImage: "plus")
            }
            .disabled(pc.busy != nil || !pc.engineReady)
            Button(role: .destructive) { onDeletePC() } label: {
                Label(L("Delete PC…", "다른 컴퓨터 삭제…"), systemImage: "trash")
            }
            .disabled(pc.busy != nil || pc.pcs.count < 2)
        } label: {
            HStack(spacing: 9) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 28, height: 28)
                        .overlay(
                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.tint)
                        )
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(pc.current)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(pcShortState)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .disabled(pc.busy != nil)
    }

    private var statusDotColor: Color {
        if !pc.engineReady { return .orange }
        if !pc.running.isEmpty { return .green }
        if pc.usage.processCount > 0 { return .blue.opacity(0.75) }
        return .secondary.opacity(0.45)
    }

    private var pcShortState: String {
        if !pc.engineReady { return L("Engine Not Installed", "엔진 미설치") }
        if !pc.running.isEmpty { return L("Running \(pc.running.count)", "실행 중 \(pc.running.count)개") }
        if pc.usage.processCount > 0 { return L("Warm Standby", "대기 예열") }
        return L("Sleeping", "절전")
    }

    @ViewBuilder
    private func sidebarBadge(for item: NavSection) -> some View {
        switch item {
        case .programs where !pc.apps.isEmpty:
            Text("\(pc.apps.count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        case .graphics where pc.savedScreenShare:
            Circle().fill(Color.green).frame(width: 6, height: 6)
                .help(L("Screens · AirPlay Mode Active", "화면 공유·AirPlay 모드 활성"))
        case .snapshots where !pc.snapshots.isEmpty:
            Text("\(pc.snapshots.count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let upd = pc.availableAppUpdate {
                Button {
                    if EngineManager.canSelfUpdate() && upd.zipURL != nil { onConfirmUpdate() }
                    else if let url = URL(string: upd.releaseURL) { NSWorkspace.shared.open(url) }
                } label: {
                    Label(L("Update v\(upd.latestVersion)", "v\(upd.latestVersion) 업데이트"), systemImage: "arrow.up.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .disabled(pc.busy != nil)
            } else if pc.engineUpdateAvailable {
                Button { pc.downloadEngine() } label: {
                    Label(L("Engine \(EngineManager.engineVersion) Available", "엔진 \(EngineManager.engineVersion) 업데이트"), systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .disabled(pc.busy != nil)
            }

            HStack(spacing: 6) {
                Menu {
                    Button(L("Restart PC", "다시 시작")) { onConfirmRestart() }
                        .disabled(pc.busy != nil || !pc.engineReady)
                    Button(L("Sleep Idle Engine", "대기 엔진 절전")) { pc.sleepNow() }
                        .disabled(pc.busy != nil || !pc.running.isEmpty || pc.usage.processCount == 0)
                    Divider()
                    Button(role: .destructive) { onConfirmShutdown() } label: {
                        Label(L("Shut Down PC…", "전원 끄기…"), systemImage: "power")
                    }
                    .disabled(pc.busy != nil || !pc.engineReady)
                } label: {
                    Label(L("Power", "전원"), systemImage: "power")
                        .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(pc.busy != nil || !pc.engineReady)

                Spacer()

                Menu {
                    Button(L("System Default", "시스템 기본")) { pc.language = .system }
                    Button("English") { pc.language = .en }
                    Button("한국어") { pc.language = .ko }
                } label: {
                    Label(
                        pc.language == .en ? "EN" : (pc.language == .ko ? "한국어" : (L10n.isKorean ? "자동·한" : "Auto")),
                        systemImage: "globe"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(L("Switch UI Language (English / Korean)", "UI 언어 전환 (English / 한국어)"))
            }
        }
    }
}

// MARK: - Programs Grid

struct ProgramsView: View {
    @EnvironmentObject var pc: PC
    @Binding var query: String
    @Binding var inspectorOpen: Bool
    @State private var dropTargeted = false
    @State private var gridWidth: CGFloat = 560
    @FocusState private var gridFocused: Bool

    private let cols = [GridItem(.adaptive(minimum: 132, maximum: 158), spacing: 16)]

    private var columnsPerRow: Int {
        max(1, Int((gridWidth - 40 + 16) / 148))
    }

    private var filteredApps: [AppItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? pc.apps : pc.apps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private var pinnedApps: [AppItem] { filteredApps.filter(\.pinned) }
    private var regularApps: [AppItem] { filteredApps.filter { !$0.pinned } }

    var body: some View {
        Group {
            if !pc.engineReady {
                engineMissingEmptyState
            } else if pc.pcs.isEmpty {
                noPCEmptyState
            } else if pc.apps.isEmpty {
                noAppsEmptyState
            } else if filteredApps.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                programGridScroll
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.35))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(dropTargeted ? 0.7 : 0), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .padding(8)
                .allowsHitTesting(false)
        )
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for pr in providers {
                _ = pr.loadObject(ofClass: URL.self) { url, _ in
                    if let u = url { DispatchQueue.main.async { pc.launch(u.path) } }
                }
            }
            return true
        }
    }

    private var programGridScroll: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if !pinnedApps.isEmpty {
                            sectionBlock(title: L("Pinned", "고정됨"), items: pinnedApps)
                        }
                        if !regularApps.isEmpty {
                            sectionBlock(title: pinnedApps.isEmpty ? L("Programs", "프로그램") : L("All Programs", "모든 프로그램"), items: regularApps)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
                    .background(
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { pc.selectedAppPath = nil }
                    )
                }
                .focusable()
                .focusEffectDisabled()
                .focused($gridFocused)
                .onMoveCommand { dir in
                    moveSelection(dir)
                    if let sel = pc.selectedAppPath { proxy.scrollTo(sel, anchor: .center) }
                }
                .onKeyPress(.return) {
                    if let path = pc.selectedAppPath { pc.launch(path); return .handled }
                    return .ignored
                }
            }
            .onAppear { gridWidth = geo.size.width }
            .onChange(of: geo.size.width) { _, w in gridWidth = w }
        }
    }

    private func sectionBlock(title: String, items: [AppItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(items.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Spacer()
            }
            LazyVGrid(columns: cols, alignment: .leading, spacing: 16) {
                ForEach(items) { item in
                    AppCardView(
                        item: item,
                        icon: pc.icons[item.path],
                        preflight: pc.preflights[item.path],
                        isSelected: pc.selectedAppPath == item.path,
                        isRunning: isAppRunning(item),
                        onSelect: {
                            pc.selectedAppPath = item.path
                            gridFocused = true
                        },
                        onLaunch: {
                            pc.selectedAppPath = item.path
                            pc.launch(item.path)
                        }
                    )
                    .id(item.path)
                    .contextMenu { appContextMenu(item) }
                }
            }
        }
    }

    private func isAppRunning(_ item: AppItem) -> Bool {
        guard !pc.running.isEmpty, let exe = PC.exeName(item.path) else { return false }
        return pc.running.contains { $0.lowercased() == exe }
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        let sections = [pinnedApps, regularApps].filter { !$0.isEmpty }
        guard !sections.isEmpty else { return }
        let flat = sections.flatMap { $0 }
        guard let cur = pc.selectedAppPath else {
            pc.selectedAppPath = flat.first?.path
            return
        }
        let step = columnsPerRow
        for (sIdx, sec) in sections.enumerated() {
            if let idx = sec.firstIndex(where: { $0.path == cur }) {
                switch direction {
                case .left:
                    if idx > 0 { pc.selectedAppPath = sec[idx - 1].path }
                    else if sIdx > 0 { pc.selectedAppPath = sections[sIdx - 1].last?.path }
                case .right:
                    if idx + 1 < sec.count { pc.selectedAppPath = sec[idx + 1].path }
                    else if sIdx + 1 < sections.count { pc.selectedAppPath = sections[sIdx + 1].first?.path }
                case .up:
                    if idx - step >= 0 { pc.selectedAppPath = sec[idx - step].path }
                    else if sIdx > 0 {
                        let prev = sections[sIdx - 1]
                        let col = idx % step
                        let lastRowStart = ((prev.count - 1) / step) * step
                        pc.selectedAppPath = prev[min(prev.count - 1, lastRowStart + col)].path
                    }
                case .down:
                    if idx + step < sec.count { pc.selectedAppPath = sec[idx + step].path }
                    else if sIdx + 1 < sections.count {
                        let next = sections[sIdx + 1]
                        let col = idx % step
                        pc.selectedAppPath = next[min(next.count - 1, col)].path
                    }
                @unknown default:
                    break
                }
                return
            }
        }
        pc.selectedAppPath = flat.first?.path
    }

    private var engineMissingEmptyState: some View {
        ContentUnavailableView {
            Label(L("Liquor Engine Required", "Liquor 엔진 필요"), systemImage: "arrow.down.circle")
        } description: {
            Text(L("Downloads and SHA-256-verifies the open-source Liquor Engine (Wine 10 + DXMT + DXVK + GStreamer, ~284 MB) from GitHub Releases.",
                   "GitHub Releases에서 오픈소스 Liquor 엔진(Wine 10 + DXMT + DXVK + GStreamer, 약 284 MB)을 자동으로 내려받아 설치합니다."))
                .frame(maxWidth: 420)
        } actions: {
            Button { pc.downloadEngine() } label: {
                Label(L("Download & Install Engine", "엔진 자동 다운로드·설치"), systemImage: "arrow.down.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(pc.busy != nil)
        }
    }

    private var noPCEmptyState: some View {
        ContentUnavailableView {
            Label(L("No Windows PC Yet", "생성된 Windows PC 없음"), systemImage: "desktopcomputer")
        } description: {
            Text(L("Creates an isolated Windows 11 environment sharing only ~/Downloads (takes 1–2 minutes).",
                   "다운로드 폴더만 공유되는 독립된 Windows 11 호환 환경이 1~2분 내에 생성됩니다."))
                .frame(maxWidth: 400)
        } actions: {
            Button { pc.createPC(firstPCName) } label: {
                Label(L("Create First Windows PC", "첫 Windows PC 생성"), systemImage: "plus.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(pc.busy != nil)
        }
    }

    private var noAppsEmptyState: some View {
        ContentUnavailableView {
            Label(L("No Programs Installed", "설치된 프로그램 없음"), systemImage: "square.grid.2x2")
        } description: {
            Text(L("Click Run… in the toolbar, install Steam, or drop any .exe / .msi installer here.",
                   "상단 툴바의 [실행…]을 누르거나 Steam을 설치하고, .exe / .msi 파일을 이 화면으로 끌어다 놓으십시오."))
                .frame(maxWidth: 420)
        } actions: {
            HStack(spacing: 10) {
                Button { if let f = pickFile(["exe", "msi", "bat", "cmd"]) { pc.launch(f) } } label: {
                    Label(L("Run Installer…", "설치 파일 실행…"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .disabled(pc.busy != nil)
                Button { pc.installSteam() } label: {
                    Label(L("Install Steam", "Steam 설치"), systemImage: "gamecontroller")
                }
                .disabled(pc.busy != nil)
            }
        }
    }

    @ViewBuilder
    private func appContextMenu(_ a: AppItem) -> some View {
        Button(L("Launch", "실행")) { pc.launch(a.path) }
        Button(L("Inspect Compatibility & Settings", "호환성 분석·개별 설정")) {
            pc.selectedAppPath = a.path
            inspectorOpen = true
        }
        Button(L("Reveal in Finder", "Finder에서 보기")) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)])
        }
        Divider()
        Menu(L("Graphics Backend", "그래픽 엔진 지정")) {
            Button(L("Auto (PE Analysis)", "자동 (PE 분석)")) { pc.setGraphics(a.path, nil) }
            Button("D3DMetal") { pc.setGraphics(a.path, "d3dmetal") }
            Button("DXMT") { pc.setGraphics(a.path, "dxmt") }
            Button("DXVK") { pc.setGraphics(a.path, "dxvk") }
            Button("WineD3D") { pc.setGraphics(a.path, "wined3d") }
        }
        Menu(L("Locale", "언어(로케일) 지정")) {
            Button(L("PC Default", "컴퓨터 기본")) { pc.setLocale(a.path, nil) }
            Button(L("Japanese (Shift-JIS · Visual Novels)", "일본어 (Shift-JIS · 비주얼 노벨)")) { pc.setLocale(a.path, "ja_JP.UTF-8") }
            Button(L("Korean", "한국어")) { pc.setLocale(a.path, "ko_KR.UTF-8") }
            Button(L("English", "영어")) { pc.setLocale(a.path, "en_US.UTF-8") }
        }
        Menu(L("Compatibility Options", "호환 옵션")) {
            let hiddenNow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.hideWine } == true
            let noIMENow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.noIME } == true
            let ssNow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.screenShare } == true
            Button(ssNow ? L("Disable Screens / AirPlay Mode", "화면 공유·AirPlay 모드 끄기") : L("Enable Screens / AirPlay Mode", "화면 공유·AirPlay 모드 켜기")) {
                pc.setScreenShare(a.path, !ssNow)
            }
            Button(noIMENow ? L("Disable Game Keyboard Mode", "게임 키보드 모드 끄기 (한글 입력 허용)") : L("Enable Game Keyboard Mode (IME-free WASD)", "게임 키보드 모드 켜기 (한/영 무관 WASD)")) {
                pc.setNoIME(a.path, !noIMENow)
            }
            Button(hiddenNow ? L("Disable Hide Wine Environment", "Wine 환경 숨김 끄기") : L("Enable Hide Wine Environment", "Wine 환경 숨김 켜기 (런처·안티탬퍼 우회)")) {
                pc.setHideWine(a.path, !hiddenNow)
            }
            Divider()
            Button(L("CEF/Electron Safe Mode (--no-sandbox)", "CEF/Electron 안전 모드 (--no-sandbox)")) { pc.setArgs(a.path, "--no-sandbox --in-process-gpu --disable-gpu") }
            Button(L("Force DX11 (-dx11)", "DX11 강제 (-dx11)")) { pc.setArgs(a.path, "-dx11") }
            Button(L("Disable EAC — Offline Only (-noeac)", "EAC 끄기 — 싱글/오프라인 (-noeac)")) { pc.setArgs(a.path, "-noeac") }
            Button(L("Disable BattlEye — Offline Only (-nobattleye)", "BattlEye 끄기 — 싱글/오프라인 (-nobattleye)")) { pc.setArgs(a.path, "-nobattleye") }
            Button(L("Clear Launch Args", "옵션 초기화")) { pc.setArgs(a.path, nil) }
        }
        if let exe = PC.exeName(a.path), pc.profiles[exe] != nil {
            Divider()
            Button(L("Reset All Per-App Overrides", "개별 설정 모두 초기화")) { pc.clearProfile(a.path) }
        }
        if a.pinned { Button(L("Unpin", "고정 해제")) { pc.unpin(a.path) } }
    }
}

struct AppCardView: View {
    let item: AppItem
    let icon: NSImage?
    let preflight: AppPreflight?
    let isSelected: Bool
    let isRunning: Bool
    let onSelect: () -> Void
    let onLaunch: () -> Void

    @State private var hovered = false
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let icon {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    } else {
                        Image(systemName: "app.dashed")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .foregroundStyle(.secondary.opacity(0.7))
                            .padding(8)
                    }
                }
                .frame(width: 60, height: 60)
                .shadow(color: .black.opacity(0.16), radius: 4, y: 2)

                if isRunning {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        .offset(x: 4, y: -2)
                }
            }

            VStack(spacing: 4) {
                Text(item.name)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                if let pf = preflight {
                    let badge = pf.gridBadge
                    Text(badgeLabel(pf: pf, badge: badge))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(badge.isWarning ? Color.orange : Color.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(badge.isWarning ? Color.orange.opacity(0.14) : Color.primary.opacity(0.06))
                        )
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : (hovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .scaleEffect(pressed && !reduceMotion ? 0.98 : 1.0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pressed)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovered = $0 }
        .onTapGesture(count: 1) {
            pressed = true
            onSelect()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pressed = false }
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded { onLaunch() })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onLaunch() }
    }

    private var accessibilityText: String {
        var parts = [item.name]
        if isRunning { parts.append(L("Running", "실행 중")) }
        if let pf = preflight { parts.append(badgeLabel(pf: pf, badge: pf.gridBadge)) }
        return parts.joined(separator: ", ")
    }

    private func badgeLabel(pf: AppPreflight, badge: (text: String, isWarning: Bool)) -> String {
        if badge.isWarning { return badge.text }
        if let pe = pf.pe {
            let arch = pe.is32Bit ? "x86" : "x64"
            return "\(arch) · \(badge.text)"
        }
        return badge.text
    }
}

// MARK: - Right Inspector (App Inspector or This PC Overview)

struct PCInspectorView: View {
    @EnvironmentObject var pc: PC
    private let host = Resources.hostSummary()

    var body: some View {
        Form {
            Section(L("This PC", "이 PC")) {
                LabeledContent(L("Name", "이름"), value: pc.current)
                LabeledContent(L("Engine", "엔진")) {
                    if !pc.engineReady {
                        Text(L("Not Installed", "미설치")).foregroundStyle(.orange)
                    } else {
                        Text(pc.d3dmetalReady ? "Wine 10 · DXMT · D3DMetal" : "Wine 10 · DXMT")
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent(L("Auto-Routing", "자동 라우팅"), value: "PE32 / PE32+")
                LabeledContent(L("CPU Extensions", "CPU 확장"), value: pc.advertiseAVX ? "AVX / AVX2" : L("Off", "끔"))
                LabeledContent(L("Input", "입력기"), value: pc.noIME ? L("Game Keyboard", "게임 키보드") : L("CJK IME · Auto Bypass", "한글 IME · 자동 보정"))
                LabeledContent(L("Folder Access", "폴더 접근")) {
                    Text(pc.isolated ? L("~/Downloads only (D:)", "다운로드(D:) 전용 격리") : L("Pending Shutdown", "종료 후 적용"))
                        .foregroundStyle(pc.isolated ? Color.secondary : Color.orange)
                }
                LabeledContent(L("AirPlay / Screens", "화면 공유·AirPlay")) {
                    if pc.savedScreenShare {
                        Text(L("Remote Mode ON", "원격 모드 켬")).foregroundStyle(Color.green)
                    } else if let ext = pc.externalDisplayName {
                        Text("\(ext) · \(L("Auto Safe", "자동 보호"))").foregroundStyle(Color.secondary)
                    } else {
                        Text(L("Auto (AirPlay Safe)", "자동 (AirPlay 보호)")).foregroundStyle(Color.secondary)
                    }
                }
            }

            Section(L("Status", "상태")) {
                LabeledContent(L("Snapshots", "스냅샷"), value: L("\(pc.snapshots.count) APFS", "APFS \(pc.snapshots.count)개"))
                LabeledContent(L("Mac Hardware", "맥 하드웨어"), value: L("\(host.cpuCores) Cores · \(host.totalRAMGB) GB", "\(host.cpuCores)코어 · \(host.totalRAMGB) GB"))
                LabeledContent(L("Disk Free", "디스크 여유")) {
                    Text(String(format: "%.1f GB", pc.freeGB))
                        .foregroundStyle(pc.freeGB < 15 ? Color.orange : Color.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AppInspectorPanel: View {
    @EnvironmentObject var pc: PC
    let item: AppItem
    let preflight: AppPreflight?
    @State private var argsDraft = ""

    private var exeKey: String? { PC.exeName(item.path) }
    private var profile: Profile? { exeKey.flatMap { pc.profiles[$0] } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    Spacer()
                    Group {
                        if let i = pc.icons[item.path] {
                            Image(nsImage: i)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                        } else {
                            Image(systemName: "app.dashed").resizable().aspectRatio(contentMode: .fit).foregroundStyle(.secondary).padding(8)
                        }
                    }
                    .frame(width: 68, height: 68)
                    .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
                    Spacer()
                }
                .overlay(alignment: .topTrailing) {
                    Button { pc.selectedAppPath = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help(L("Back to PC Info", "PC 정보로 돌아가기"))
                }

                VStack(spacing: 2) {
                    Text(item.name)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    if let pe = preflight?.pe {
                        Text("\(preflight?.exeName ?? "") · \(pe.architectureLabel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let exe = exeKey {
                        Text(exe).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }

                HStack(spacing: 8) {
                    Button { pc.launch(item.path) } label: {
                        Label(L("Launch", "실행"), systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(pc.busy != nil || !pc.engineReady)

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .controlSize(.large)
                    .help(L("Reveal in Finder", "Finder에서 보기"))
                }
            }
            .padding(16)

            Divider()

            Form {
                Section(L("PE Preflight", "PE 사전 분석")) {
                    if let pf = preflight {
                        LabeledContent(L("Detected APIs", "감지된 API")) {
                            Text(pf.pe?.detectedAPIs.isEmpty == false ? pf.pe!.detectedAPIs.joined(separator: " · ") : L("Dynamic", "동적 로드"))
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent(L("Backend", "실행 백엔드")) {
                            Text(pf.resolvedBackend.uppercased())
                                .fontWeight(.semibold)
                                .foregroundStyle(pf.needsD3DMetalWarning ? Color.orange : Color.primary)
                        }
                        Text(pf.routingReason)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if pf.needsD3DMetalWarning {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L("DX12 executable without Apple D3DMetal (falling back to DXMT).",
                                       "DX12 실행 파일이지만 Apple D3DMetal이 없어 DXMT로 폴백됩니다."))
                                    .font(.caption).foregroundStyle(.orange)
                                Button(L("Import Apple GPTK…", "Apple GPTK 가져오기…")) { pc.importGPTK() }
                                    .controlSize(.small).disabled(pc.busy != nil || !pc.engineReady)
                            }
                        }

                        if pf.autoCEFArgs {
                            Label(L("CEF safe flags auto-injected", "CEF 샌드박스 안전 옵션 자동 적용"), systemImage: "checkmark.shield")
                                .font(.caption).foregroundStyle(.secondary)
                        }

                        antiCheatRow(pf.antiCheat)
                        LabeledContent(L("Locale", "로케일"), value: pf.effectiveLocale)
                    } else {
                        Text(L("Analyzing…", "분석 중…")).foregroundStyle(.secondary)
                    }
                }

                Section(L("Per-App Overrides", "개별 호환성 설정")) {
                    Picker(L("Graphics", "그래픽"), selection: Binding(
                        get: { profile?.graphics ?? "auto" },
                        set: { pc.setGraphics(item.path, $0 == "auto" ? nil : $0) }
                    )) {
                        Text(L("Auto (PE Analysis)", "자동 (PE 분석)")).tag("auto")
                        Text("D3DMetal").tag("d3dmetal")
                        Text("DXMT").tag("dxmt")
                        Text("DXVK").tag("dxvk")
                        Text("WineD3D").tag("wined3d")
                    }

                    Picker(L("Locale", "로케일"), selection: Binding(
                        get: { profile?.locale ?? "auto" },
                        set: { pc.setLocale(item.path, $0 == "auto" ? nil : $0) }
                    )) {
                        Text(L("Auto", "자동")).tag("auto")
                        Text(L("Japanese (Shift-JIS)", "일본어 (Shift-JIS)")).tag("ja_JP.UTF-8")
                        Text(L("Korean", "한국어")).tag("ko_KR.UTF-8")
                        Text(L("English", "영어")).tag("en_US.UTF-8")
                    }

                    Toggle(L("Game Keyboard Mode", "게임 키보드 모드 (영문키)"), isOn: Binding(
                        get: { profile?.noIME == true },
                        set: { pc.setNoIME(item.path, $0) }
                    ))

                    Toggle(L("Screens / AirPlay Mode", "화면 공유·AirPlay 모드"), isOn: Binding(
                        get: { profile?.screenShare == true },
                        set: { pc.setScreenShare(item.path, $0) }
                    ))

                    Toggle(L("Hide Wine Environment", "Wine 환경 숨김"), isOn: Binding(
                        get: { profile?.hideWine == true },
                        set: { pc.setHideWine(item.path, $0) }
                    ))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            TextField(L("Launch args (e.g. -dx11)", "실행 옵션 (예: -dx11)"), text: $argsDraft)
                                .textFieldStyle(.roundedBorder)
                            Button(L("Apply", "적용")) {
                                let clean = argsDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                pc.setArgs(item.path, clean.isEmpty ? nil : clean)
                            }.controlSize(.small)
                        }
                        HStack(spacing: 4) {
                            Button("-dx11") { argsDraft = "-dx11"; pc.setArgs(item.path, "-dx11") }
                            Button("-noeac") { argsDraft = "-noeac"; pc.setArgs(item.path, "-noeac") }
                            Button("-nobattleye") { argsDraft = "-nobattleye"; pc.setArgs(item.path, "-nobattleye") }
                        }.controlSize(.mini)
                    }

                    if profile != nil {
                        Button(L("Reset Per-App Overrides", "개별 설정 초기화"), role: .destructive) {
                            argsDraft = ""
                            pc.clearProfile(item.path)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .onAppear { argsDraft = profile?.args ?? "" }
        .onChange(of: item.path) { argsDraft = profile?.args ?? "" }
        .onChange(of: profile?.args) { _, new in argsDraft = new ?? "" }
    }

    @ViewBuilder
    private func antiCheatRow(_ ac: AntiCheatPreflight) -> some View {
        switch ac {
        case .clear:
            Label(L("No kernel anti-cheat detected", "커널 안티치트 미감지"), systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(.green)
        case .offlineOnly(let name, let arg):
            VStack(alignment: .leading, spacing: 4) {
                Label(L("\(name) (offline only)", "\(name) (싱글·오프라인만 가능)"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                Button(L("Apply \(arg)", "\(arg) 옵션 적용")) { pc.setArgs(item.path, arg) }
                    .controlSize(.small)
            }
        case .unsupportedKernel(let name):
            Label(L("\(name) — unsupported on macOS", "\(name) — macOS 실행 불가"), systemImage: "xmark.octagon.fill")
                .font(.caption).foregroundStyle(.red)
        case .strictDRM(let name):
            Label(L("\(name) DRM detected", "\(name) 보호 DRM 감지"), systemImage: "exclamationmark.shield.fill")
                .font(.caption).foregroundStyle(.orange)
        }
    }
}

// MARK: - Graphics & Display

struct GraphicsTab: View {
    @EnvironmentObject var pc: PC
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(L("Quick Presets", "빠른 프리셋")) {
                    HStack(spacing: 8) {
                        Button(L("Quiet / Cool", "저소음·발열 억제")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                            pc.dxr = false; pc.hud = false; pc.singleGamepad = true; pc.idleSleepMinutes = 5
                            pc.screenShare = false; pc.virtualDesktop = "off"
                        }
                        Button(L("Balanced", "균형 (권장)")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                            pc.dxr = false; pc.hud = false; pc.singleGamepad = true; pc.idleSleepMinutes = 10
                            pc.screenShare = false; pc.virtualDesktop = "off"
                        }
                        Button(L("Max Performance", "최대 성능")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 0
                            pc.singleGamepad = true; pc.idleSleepMinutes = 10
                            pc.screenShare = false; pc.virtualDesktop = "off"
                        }
                        Button(L("Screens · AirPlay", "화면 공유·AirPlay")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                            pc.dxr = false; pc.hud = false; pc.singleGamepad = true; pc.idleSleepMinutes = 10
                            pc.screenShare = true; pc.virtualDesktop = "1920x1080"
                        }
                        Spacer()
                    }
                    Text(L("AirPlay, Sidecar, and display switches are automatically protected by Liquor Engine 1.0.3. Use the Screens · AirPlay preset if you want VNC cursor unlock and a 1080p Virtual Desktop.",
                           "AirPlay·Sidecar 보호와 화면 전환 시 전체화면 자동 리사이즈는 Liquor 엔진 1.0.3에서 기본 자동 동작합니다. VNC 커서 잠금 해제와 1080p 가상 데스크톱까지 켜려면 [화면 공유·AirPlay] 프리셋을 선택하십시오."))
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section(L("Display, AirPlay & Screen Sharing", "디스플레이 · AirPlay · 화면 공유")) {
                    Toggle(L("VNC / Screens Remote Mode (WINPC_SCREEN_SHARE)", "화면 공유·VNC 원격 모드 (WINPC_SCREEN_SHARE)"), isOn: $pc.screenShare)
                    Picker(L("Virtual Desktop", "가상 데스크톱 (창 모드 강제)"), selection: $pc.virtualDesktop) {
                        Text(L("Off (Direct macOS Windows)", "끔 (기본 · 개별 macOS 창)")).tag("off")
                        Text(L("1280×720 (HD)", "1280×720 (HD · 저대역폭)")).tag("1280x720")
                        Text("1600×900").tag("1600x900")
                        Text(L("1920×1080 (Full HD)", "1920×1080 (Full HD · 권장)")).tag("1920x1080")
                    }
                    Toggle(L("High-DPI Retina Mode (auto MetalFX for DX11)", "고해상도 레티나 모드 (DX11은 MetalFX 자동 업스케일링)"), isOn: $pc.retina)
                    Picker(L("Frame Rate Cap", "프레임 상한"), selection: $pc.fpsCap) {
                        Text(L("Unlimited", "제한 없음")).tag(0)
                        Text("30 FPS").tag(30)
                        Text(L("60 FPS (Recommended)", "60 FPS (권장)")).tag(60)
                        Text("90 FPS").tag(90)
                        Text("120 FPS").tag(120)
                    }
                }

                Section(L("Renderer", "그래픽 렌더러")) {
                    Picker(L("DirectX Translation", "DirectX 변환"), selection: $pc.backend) {
                        Text(pc.d3dmetalReady
                             ? L("Auto — PE routing (DX12→D3DMetal, DX11→DXMT, DX9→WineD3D)", "자동 — 실행 파일별 자동 선택 (DX12→D3DMetal, DX11→DXMT, DX9→WineD3D)")
                             : L("Auto — PE routing (DX10–11→DXMT, DX9→WineD3D)", "자동 — 실행 파일별 자동 선택 (DX10~11→DXMT, DX9→WineD3D)")).tag("auto")
                        Text(pc.d3dmetalReady
                             ? L("D3DMetal — DX11/12 (Installed)", "D3DMetal — DX11/12 (설치됨)")
                             : L("D3DMetal — Not installed (import GPTK DMG below)", "D3DMetal — 미설치 (아래에서 공식 GPTK DMG 가져오기)")).tag("d3dmetal")
                        Text(L("DXMT — DX10/11 to Metal (Default)", "DXMT — DX10/11 → Metal (기본·오픈소스)")).tag("dxmt")
                        Text(L("DXVK — DX10–11 Vulkan alternative", "DXVK — DX10~11 대안")).tag("dxvk")
                        Text(L("WineD3D — Legacy compatibility", "WineD3D — 구형 호환성 우선")).tag("wined3d")
                    }.pickerStyle(.radioGroup)
                    Toggle(L("Ray Tracing (DXR · D3DMetal only)", "레이 트레이싱 (DXR · D3DMetal 전용)"), isOn: $pc.dxr)
                        .disabled(!pc.d3dmetalReady || !["auto", "d3dmetal"].contains(pc.backend))
                    Toggle(L("Async Shader Compile (DXVK only)", "셰이더 비동기 컴파일 (DXVK 전용)"), isOn: $pc.dxvkAsync)
                        .disabled(!["auto", "dxvk"].contains(pc.backend))
                    Toggle(L("Metal Performance HUD (FPS & GPU)", "성능 표시 (Metal HUD: FPS·GPU)"), isOn: $pc.hud)
                    HStack(spacing: 10) {
                        Button(pc.d3dmetalReady
                               ? L("Re-import Apple GPTK (D3DMetal)", "Apple GPTK (D3DMetal) 다시 가져오기")
                               : L("Import Apple GPTK (D3DMetal) DMG…", "Apple GPTK (D3DMetal) DMG 가져오기…")) {
                            pc.importGPTK()
                        }.disabled(pc.busy != nil || !pc.engineReady)
                        if pc.d3dmetalReady {
                            Label(L("Installed", "설치됨"), systemImage: "checkmark.circle.fill")
                                .font(.caption).foregroundStyle(.green)
                        }
                        Spacer()
                        Button(L("profiles.json", "개별 설정 파일")) {
                            if !FileManager.default.fileExists(atPath: profilesFile) {
                                try? "{\n  \"example.exe\": { \"graphics\": \"dxvk\", \"args\": \"\" }\n}\n".write(toFile: profilesFile, atomically: true, encoding: .utf8)
                            }
                            NSWorkspace.shared.open(URL(fileURLWithPath: profilesFile))
                        }
                    }
                }

                Section(L("Compatibility, Locale & Input", "호환성 · 언어 · 입력기")) {
                    Toggle(L("MSync (CPU sync acceleration)", "MSync (CPU 동기화 가속)"), isOn: $pc.msync)
                    Toggle(L("Advertise AVX / AVX2 (ROSETTA_ADVERTISE_AVX)", "AVX / AVX2 CPU 확장 노출"), isOn: $pc.advertiseAVX)
                    Toggle(L("32-bit Large Address Aware (4 GB)", "32비트 대용량 메모리 4GB 허용"), isOn: $pc.largeAddress)
                    Toggle(L("Hide Wine Environment (user-mode launchers)", "Wine 환경 숨김 (유저모드 런처)"), isOn: $pc.hideWine)
                    Picker(L("Default Locale", "기본 언어 (로케일)"), selection: $pc.defaultLocale) {
                        Text(L("System Default", "기본 (macOS 설정)")).tag("default")
                        Text(L("Japanese (Shift-JIS)", "일본어 (Shift-JIS)")).tag("ja_JP.UTF-8")
                        Text(L("Korean (ko_KR.UTF-8)", "한국어 (ko_KR.UTF-8)")).tag("ko_KR.UTF-8")
                        Text(L("English (en_US.UTF-8)", "영어 (en_US.UTF-8)")).tag("en_US.UTF-8")
                    }
                    Toggle(L("Map ⌘ Command to Ctrl", "⌘ Command → Ctrl"), isOn: $pc.cmdIsCtrl)
                    Toggle(L("Map ⌥ Option to Alt", "⌥ Option → Alt"), isOn: $pc.optIsAlt)
                    Toggle(L("Game Keyboard Mode (IME-free WASD)", "게임 키보드 모드 (한/영 무관 WASD)"), isOn: $pc.noIME)
                    Toggle(L("Single Gamepad Input (SDL2 only)", "게임패드 중복 입력 방지 (SDL2 단독)"), isOn: $pc.singleGamepad)
                }

                Section(L("Custom Environment Variables (NAME=VALUE)", "사용자 지정 환경 변수 (이름=값)")) {
                    TextEditor(text: $pc.customEnv).font(.system(.body, design: .monospaced)).frame(minHeight: 72)
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Text(L("Saving restarts the PC so changes apply on the next launch.",
                       "저장 시 실행 중인 Windows 프로그램이 종료되고 다음 실행부터 적용됩니다."))
                    .foregroundStyle(.secondary).font(.caption)
                Spacer()
                Button(L("Save Settings", "설정 저장")) { pc.saveGraphicsAsking() }
                    .keyboardShortcut("s")
                    .buttonStyle(.borderedProminent)
                    .disabled(pc.busy != nil || !pc.engineReady)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
        }
    }
}

// MARK: - Compatibility Patches

struct CompatTab: View {
    @EnvironmentObject var pc: PC
    @Binding var picked: Set<String>
    @Binding var custom: String
    @Binding var filter: String

    private var presets: [(title: String, note: String, verbs: [String])] {
        [
            (L("Game Essentials", "게임 기본 세트"), L("VC++ · DX9 · Shader Compiler · Audio · CJK Fonts", "VC++ · DX9 · 셰이더 · 오디오 · 한중일 글꼴"), ["vcrun2022", "d3dx9", "d3dcompiler_47", "xact", "cjkfonts"]),
            (L("Video Codecs", "동영상 코덱"), L("Fixes black screens in intros and cutscenes", "오프닝·컷신 검은 화면 해결"), ["directshow", "lavfilters", "mf"]),
            (L("Fix Fonts", "글꼴 깨짐 해결"), L("Fixes Korean/Japanese missing glyphs (□□)", "한글·일본어 □□ 표시 해결"), ["cjkfonts", "fakejapanese", "corefonts"]),
        ]
    }

    private var customVerbs: [String] { custom.split(separator: " ").map(String.init) }
    private var totalSelectedCount: Int { picked.count + customVerbs.count }
    private var allVerbIDs: [String] { verbGroups.flatMap { $0.1.map(\.id) } }
    private var installedListedCount: Int { allVerbIDs.filter { pc.installed.contains($0) }.count }

    private var filteredGroups: [(String, [Verb])] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return verbGroups }
        return verbGroups.compactMap { group in
            let matches = group.1.filter {
                $0.id.localizedCaseInsensitiveContains(q)
                || $0.title.localizedCaseInsensitiveContains(q)
                || $0.note.localizedCaseInsensitiveContains(q)
            }
            return matches.isEmpty ? nil : (group.0, matches)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text(L("Compatibility Patches", "호환성 패치")).font(.headline)
                    Text("\(installedListedCount) / \(allVerbIDs.count)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                    Spacer()
                    TextField(L("Filter patches", "패치 검색"), text: $filter)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 190)
                }
                HStack(spacing: 8) {
                    ForEach(presets, id: \.title) { preset in
                        let remaining = preset.verbs.filter { !pc.installed.contains($0) }
                        Button {
                            picked.formUnion(remaining.isEmpty ? preset.verbs : remaining)
                        } label: {
                            HStack(spacing: 4) {
                                Text(preset.title)
                                Text(remaining.isEmpty ? "✓" : "+\(remaining.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(remaining.isEmpty ? Color.green : Color.secondary)
                            }
                        }
                        .help(preset.note)
                        .disabled(pc.busy != nil || !pc.engineReady)
                    }
                    Spacer()
                    if !picked.isEmpty {
                        Button(L("Clear", "선택 해제")) { picked.removeAll() }.controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.bar)

            Divider()

            List {
                ForEach(filteredGroups, id: \.0) { g in
                    Section(g.0) {
                        ForEach(g.1) { v in
                            let isDone = pc.installed.contains(v.id)
                            let isWinVer = ["win11", "win10", "win7"].contains(v.id)
                            HStack(spacing: 10) {
                                Toggle(isOn: Binding(
                                    get: { picked.contains(v.id) },
                                    set: { if $0 { picked.insert(v.id) } else { picked.remove(v.id) } }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.title).font(.body)
                                        Text(v.note).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .toggleStyle(.checkbox)
                                Spacer()
                                if isDone {
                                    Label(isWinVer ? L("Active", "적용됨") : L("Installed", "설치됨"), systemImage: "checkmark.circle.fill")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.green)
                                } else {
                                    Text(v.id).font(.caption.monospaced()).foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))

            Divider()
            HStack(spacing: 8) {
                TextField(L("Custom winetricks verbs (space-separated)", "추가 항목 직접 입력 (공백 구분)"), text: $custom)
                    .textFieldStyle(.roundedBorder)
                Button(totalSelectedCount > 0 ? L("Install Selected (\(totalSelectedCount))", "선택 항목 설치 (\(totalSelectedCount))") : L("Install Selected", "선택 항목 설치")) {
                    let all = Array(picked).sorted() + customVerbs
                    picked.removeAll(); custom = ""
                    pc.installVerbs(all)
                }
                .buttonStyle(.borderedProminent)
                .disabled(pc.busy != nil || !pc.engineReady || totalSelectedCount == 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
        }
    }
}

// MARK: - Resources & Cleanup (with 3 macOS Gauges & Normalized 0-100% CPU)

struct ResourceTab: View {
    @EnvironmentObject var pc: PC
    private let host = Resources.hostSummary()
    private let diskTotalGB = totalDiskGB()

    private var ramFraction: Double {
        let totalMB = Double(max(1, host.totalRAMGB * 1024))
        return min(1.0, max(0.0, Double(pc.usage.totalRAMMB) / totalMB))
    }

    private var diskUsedFraction: Double {
        guard diskTotalGB > 0 else { return 0 }
        return min(1.0, max(0.0, 1.0 - (pc.freeGB / diskTotalGB)))
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    metricCard(
                        title: L("CPU Load", "CPU 사용량"),
                        value: String(format: "%.0f%%", pc.usage.totalCPU),
                        subtitle: L("of \(host.cpuCores) Mac cores", "Mac \(host.cpuCores)코어 전체 기준"),
                        progress: min(1.0, max(0.0, pc.usage.totalCPU / 100.0)),
                        tint: pc.usage.totalCPU > 75 ? .orange : .accentColor
                    )
                    .help(L("Normalized to total Mac CPU (100% = all cores)", "Mac 전체 CPU 기준 (100% = 전체 코어)"))

                    metricCard(
                        title: L("Bottle Memory", "PC 메모리"),
                        value: Resources.formatRAM(pc.usage.totalRAMMB),
                        subtitle: L("of \(host.totalRAMGB) GB Mac RAM", "Mac \(host.totalRAMGB) GB 중"),
                        progress: ramFraction,
                        tint: ramFraction > 0.75 ? .orange : .green
                    )

                    metricCard(
                        title: L("Disk Free", "디스크 여유"),
                        value: String(format: "%.1f GB", pc.freeGB),
                        subtitle: pc.storageLoading ? L("Calculating PC size…", "PC 용량 계산 중…") : L("PC uses \(Resources.formatBytes(pc.storage.pcBytes))", "이 PC \(Resources.formatBytes(pc.storage.pcBytes))"),
                        progress: diskUsedFraction,
                        tint: pc.freeGB < 15 ? .orange : .secondary
                    )
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section(L("Running Processes (\(pc.usage.processCount))", "실행 중인 프로세스 (\(pc.usage.processCount)개)")) {
                        if pc.usage.apps.isEmpty {
                            HStack {
                                Text(pc.usage.processCount == 0
                                     ? L("Engine is sleeping (0 MB RAM).", "엔진이 절전 상태입니다 (메모리 0 MB).")
                                     : L("Warm standby — no Windows apps running.", "대기 예열 중 — 실행 중인 Windows 앱 없음."))
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                        } else {
                            ForEach(pc.usage.apps) { app in
                                HStack {
                                    Text(app.name).font(.body)
                                    Spacer()
                                    Text(String(format: "%@ · CPU %.0f%%", Resources.formatRAM(app.ramMB), app.cpu))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        HStack {
                            Picker(L("Auto-Sleep When Idle", "유휴 자동 절전"), selection: $pc.idleSleepMinutes) {
                                Text(L("Off", "끔")).tag(0)
                                Text(L("5 min", "5분")).tag(5)
                                Text(L("10 min (Recommended)", "10분 (권장)")).tag(10)
                                Text(L("30 min", "30분")).tag(30)
                            }
                            Spacer()
                            Button(L("Sleep Now", "지금 절전")) { pc.sleepNow() }
                                .disabled(pc.busy != nil || !pc.running.isEmpty || pc.usage.processCount == 0)
                            Button { pc.refreshRunning(); pc.refreshStorage() } label: { Image(systemName: "arrow.clockwise") }
                                .help(L("Refresh", "새로고침")).disabled(pc.busy != nil)
                        }
                    }

                    Section(L("Disk & Cache Cleanup", "디스크·캐시 정리")) {
                        cleanupRow(
                            title: L("Shader & Video Caches", "셰이더·영상 캐시"),
                            note: L("DXMT/DXVK shaders and GStreamer cache (rebuilt automatically)", "DXMT·DXVK 셰이더 및 GStreamer 캐시 (다음 실행 시 자동 재생성)"),
                            bytes: pc.storage.cacheBytes,
                            disabled: pc.busy != nil || !pc.running.isEmpty || pc.storage.cacheBytes == 0,
                            action: { pc.clearCaches() }
                        )
                        cleanupRow(
                            title: L("Temporary Installer Files", "임시 설치 파일"),
                            note: L("C:\\windows\\temp (winetricks cache) and C:\\설치 파일", "C:\\windows\\temp (winetricks 캐시 포함) 및 C:\\설치 파일"),
                            bytes: pc.storage.tempBytes,
                            disabled: pc.busy != nil || !pc.running.isEmpty || pc.storage.tempBytes == 0,
                            action: { pc.clearTempFiles() }
                        )
                    cleanupRow(
                        title: L("Run Logs", "실행 기록 (로그)"),
                        note: L("Past .log files used for crash diagnosis", "오류 진단에 사용된 과거 .log 파일"),
                        bytes: pc.storage.logBytes,
                        disabled: pc.busy != nil || pc.storage.logBytes == 0,
                        action: { pc.clearRunLogs() }
                    )
                }
        }
        .formStyle(.grouped)
        .onAppear { pc.refreshRunning(); pc.refreshStorage() }
    }

    private func metricCard(title: String, value: String, subtitle: String, progress: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.title3.weight(.semibold).monospacedDigit())
            }
            Gauge(value: progress, in: 0...1) { EmptyView() }
                .gaugeStyle(.linearCapacity)
                .tint(tint)
            Text(subtitle).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }

    private func cleanupRow(title: String, note: String, bytes: Int64, disabled: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Resources.formatBytes(bytes))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Button(L("Clear", "정리"), action: action)
                .disabled(disabled)
        }
    }
}

// MARK: - APFS Snapshots

struct SnapTab: View {
    @EnvironmentObject var pc: PC
    @Binding var name: String
    enum Ask: Identifiable { case create(String), restore(String), delete(String); var id: String { "\(self)" } }
    @State var ask: Ask? = nil

    private func requestCreate() {
        let label = name
        if pc.running.isEmpty {
            pc.takeSnapshot(label)
            name = ""
        } else {
            ask = .create(label)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField(L("Snapshot label (optional, e.g. before-patch)", "스냅샷 이름 (선택, 예: 패치 전)"), text: $name)
                    .textFieldStyle(.roundedBorder)
                Button(L("Create Snapshot", "스냅샷 생성")) { requestCreate() }
                    .buttonStyle(.borderedProminent)
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.bar)

            Divider()

            if pc.snapshots.isEmpty {
                ContentUnavailableView {
                    Label(L("No Snapshots Yet", "저장된 스냅샷 없음"), systemImage: "clock.arrow.circlepath")
                } description: {
                    Text(L("APFS copy-on-write snapshots capture this PC in under a second with near-zero extra disk usage.",
                           "APFS 복제 방식으로 추가 용량 부담 없이 1초 이내에 현재 PC 상태를 저장하고 복구할 수 있습니다."))
                        .frame(maxWidth: 420)
                } actions: {
                    Button(L("Create First Snapshot", "첫 스냅샷 생성")) { requestCreate() }
                        .buttonStyle(.borderedProminent)
                        .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                }
            } else {
                List(pc.snapshots, id: \.self) { s in
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary)
                        Text(s).font(.body.monospacedDigit())
                        Spacer()
                        Button(L("Restore…", "복구…")) { if ask == nil { ask = .restore(s) } }
                            .disabled(pc.busy != nil || ask != nil)
                        Button(role: .destructive) { if ask == nil { ask = .delete(s) } } label: {
                            Image(systemName: "trash")
                        }
                        .disabled(pc.busy != nil || ask != nil)
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset)
            }
        }
        .alert(askTitle, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            switch a {
            case .create(let label):
                Button(L("Close & Create", "종료 후 생성"), role: .destructive) { pc.takeSnapshot(label); name = "" }
            case .restore(let s): Button(L("Restore", "복구"), role: .destructive) { pc.restoreSnapshot(s) }
            case .delete(let s): Button(L("Delete", "삭제"), role: .destructive) { pc.deleteSnapshot(s) }
            }
            Button(L("Cancel", "취소"), role: .cancel) {}.keyboardShortcut(.defaultAction)
        } message: { a in
            switch a {
            case .create: Text(L("Creating a snapshot closes running programs: \(pc.running.joined(separator: ", "))", "스냅샷 생성을 위해 실행 중인 프로그램이 종료됩니다: \(pc.running.joined(separator: ", "))"))
            case .restore(let s): Text(L("\(s)\nShuts down the current PC and replaces it with this snapshot.", "\(s)\n현재 Windows PC를 종료하고 선택한 스냅샷 상태로 덮어씁니다."))
            case .delete(let s): Text(L("\(s)\nMoves the selected snapshot to the Trash.", "\(s)\n선택한 스냅샷을 휴지통으로 이동합니다."))
            }
        }
    }

    private var askTitle: String {
        switch ask {
        case .create: return L("Create Snapshot?", "스냅샷 생성 확인")
        case .restore: return L("Restore Snapshot?", "스냅샷 복구 확인")
        case .delete, .none: return L("Delete Snapshot?", "스냅샷 삭제 확인")
        }
    }
}

// MARK: - Bottom Bar & Collapsible Activity Log Drawer

struct StatusFooterAndDrawer: View {
    @EnvironmentObject var pc: PC
    @Binding var logOpen: Bool
    @State private var errorsOnly = false

    private var filteredLog: [String] {
        let lines = Array(pc.log.suffix(200))
        guard errorsOnly else { return lines }
        return lines.filter { $0.contains("✗") || $0.localizedCaseInsensitiveContains("error") || $0.localizedCaseInsensitiveContains("fail") }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Crash / diagnosis inline banner (only when an actionable diagnosis exists)
            if let r = pc.retry {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.diagnosis.summary).font(.callout.weight(.medium))
                        if let detail = r.diagnosis.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer()
                    switch r.diagnosis.action {
                    case .installVerbs(_, let label), .setLocale(_, let label), .setArgs(_, let label), .setGraphics(_, let label), .setHideWine(_, let label):
                        Button(label) { pc.applyFix(r.path, r.diagnosis.action) }
                            .buttonStyle(.borderedProminent).controlSize(.small).disabled(pc.busy != nil)
                    case .infoOnly:
                        EmptyView()
                    }
                    Button(L("View Log", "로그 보기")) { logOpen = true }.controlSize(.small)
                    Button(L("Dismiss", "닫기")) { pc.retry = nil }.controlSize(.small)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color.orange.opacity(0.08))
            }

            // Collapsible Activity Log Drawer (closed by default)
            if logOpen {
                Divider()
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Text(L("Activity Log", "활동 로그")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Picker("", selection: $errorsOnly) {
                            Text(L("All", "전체")).tag(false)
                            Text(L("Errors", "오류만")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.mini)
                        .frame(width: 110)
                        Spacer()
                        Button(L("Copy", "복사")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(filteredLog.joined(separator: "\n"), forType: .string)
                        }.controlSize(.mini)
                        Button(L("Clear", "지우기")) { pc.log.removeAll() }.controlSize(.mini)
                        Button(L("Open Folder", "폴더 열기")) {
                            try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(URL(fileURLWithPath: logDir))
                        }.controlSize(.mini)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.bar)

                    Divider()
                    ScrollViewReader { r in
                        ScrollView {
                            Text(filteredLog.isEmpty ? L("No log entries.", "기록된 로그가 없습니다.") : filteredLog.joined(separator: "\n"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(filteredLog.isEmpty ? Color.secondary : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .padding(10)
                                .id("log-end")
                        }
                        .defaultScrollAnchor(.bottom)
                        .onChange(of: pc.log) { r.scrollTo("log-end", anchor: .bottom) }
                    }
                }
                .frame(height: 150)
                .background(Color(nsColor: .textBackgroundColor))
            }

            Divider()

            // Slim 28pt macOS status bar
            HStack(spacing: 8) {
                if let b = pc.busy {
                    ProgressView().controlSize(.mini)
                    Text(b).lineLimit(1)
                } else {
                    if !pc.engineReady || !pc.isolated || pc.freeGB < 15 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help(!pc.engineReady ? L("Liquor Engine not installed", "Liquor 엔진 미설치")
                                  : (!pc.isolated ? L("Folder isolation pending PC shutdown", "폴더 격리 대기 중 (PC 종료 후 적용)")
                                     : L("Low disk space (\(String(format: "%.1f", pc.freeGB)) GB free)", "디스크 여유 공간 부족 (\(String(format: "%.1f", pc.freeGB)) GB)")))
                    }
                    Text(pc.log.last ?? L("Ready", "준비됨"))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if pc.usage.processCount > 0 {
                    Text(String(format: L("CPU %.0f%% · RAM %@", "CPU %.0f%% · 메모리 %@"),
                                pc.usage.totalCPU, Resources.formatRAM(pc.usage.totalRAMMB)))
                        .foregroundStyle(.secondary)
                        .help(L("Normalized to total Mac CPU (100% = all cores)", "Mac 전체 CPU 기준 (100% = 전체 코어)"))
                } else {
                    Text(L("Sleeping", "절전")).foregroundStyle(.tertiary)
                }

                Button {
                    logOpen.toggle()
                } label: {
                    Image(systemName: logOpen ? "text.alignleft" : "terminal")
                        .foregroundStyle(logOpen ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(L("Toggle Activity Log (⇧⌘L)", "활동 로그 열기·닫기 (⇧⌘L)"))
            }
            .font(.caption.monospacedDigit())
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(.bar)
        }
    }
}

// MARK: - Sheets

struct PreflightSheet: View {
    let preflight: AppPreflight
    let launch: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "stethoscope").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Compatibility Preflight", "호환성 사전 점검")).font(.headline)
                    Text((preflight.sourcePath as NSString).lastPathComponent)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text(L("Architecture", "아키텍처")).foregroundStyle(.secondary)
                    Text(preflight.pe?.architectureLabel ?? L("Unable to inspect PE header", "PE 헤더 확인 불가"))
                }
                GridRow {
                    Text(L("Detected APIs", "감지된 API")).foregroundStyle(.secondary)
                    Text(preflight.pe?.detectedAPIs.isEmpty == false ? preflight.pe!.detectedAPIs.joined(separator: " · ") : L("Dynamic / Default", "동적 로드 / 기본"))
                }
                GridRow {
                    Text(L("Auto-Routing", "자동 라우팅")).foregroundStyle(.secondary)
                    Text("\(preflight.resolvedBackend.uppercased()) — \(preflight.routingReason)")
                }
                GridRow {
                    Text(L("Locale & Input", "로케일·입력기")).foregroundStyle(.secondary)
                    Text("\(preflight.effectiveLocale) · \(preflight.gameKeyboardMode ? L("Game Keyboard Mode", "게임 키보드 모드") : L("CJK IME Patch", "한글 IME 패치"))")
                }
            }.font(.callout)

            switch preflight.antiCheat {
            case .clear:
                Label(L("No kernel anti-cheat or strict DRM detected.", "커널 안티치트 및 보호 DRM이 감지되지 않았습니다."), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).font(.callout)
            case .offlineOnly(let name, let arg):
                Label(L("\(name) detected — online unsupported; offline may need \(arg).", "\(name) 감지됨 — 온라인 매칭 불가, 싱글 모드는 \(arg) 옵션이 필요할 수 있습니다."), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout)
            case .unsupportedKernel(let name):
                Label(L("\(name) kernel anti-cheat — cannot run under Wine on macOS.", "\(name) 커널 안티치트 — macOS(Wine)에서 실행할 수 없습니다."), systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red).font(.callout)
            case .strictDRM(let name):
                Label(L("\(name) DRM detected — activation may fail.", "\(name) 보호 DRM 감지됨 — 인증에 실패할 수 있습니다."), systemImage: "exclamationmark.shield.fill")
                    .foregroundStyle(.orange).font(.callout)
            }

            if preflight.needsD3DMetalWarning {
                Label(L("DX12 executable without Apple D3DMetal (falls back to DXMT).", "DirectX 12 실행 파일입니다. Apple D3DMetal 미설치 시 DXMT로 폴백됩니다."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.caption)
            }

            HStack {
                Spacer()
                Button(L("Close", "닫기"), action: close).keyboardShortcut(.cancelAction)
                Button(L("Launch", "실행"), action: launch).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 480)
    }
}

struct NewPCSheet: View {
    @Binding var name: String
    let create: (String) -> Void, cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Create New PC", "새 컴퓨터 생성")).font(.headline)
            Text(L("Creates an isolated Windows environment (1–2 minutes) with its own drive, settings, and snapshots.",
                   "독립된 Windows 환경을 새로 생성합니다(약 1~2분 소요). 기존 PC의 프로그램·설정과 분리됩니다."))
                .font(.callout).foregroundStyle(.secondary)
            TextField(L("Name (e.g. Gaming)", "이름 (예: 게임용)"), text: $name)
            HStack {
                Spacer()
                Button(L("Cancel", "취소"), action: cancel).keyboardShortcut(.cancelAction)
                Button(L("Create", "생성")) { create(name) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }.padding(20).frame(width: 400)
        .onExitCommand { cancel() }
    }
}

struct DeletePCSheet: View {
    let names: [String]
    let delete: (String) -> Void, cancel: () -> Void
    @State var pick = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Delete PC", "컴퓨터 삭제")).font(.headline)
            Text(L("Moves the selected PC and its snapshots to the Trash. The active PC cannot be deleted.",
                   "선택한 컴퓨터와 연결된 스냅샷을 휴지통으로 이동합니다. 현재 선택된 컴퓨터는 삭제할 수 없습니다."))
                .font(.callout).foregroundStyle(.secondary)
            Picker(L("PC to Delete", "삭제 대상"), selection: $pick) {
                Text(L("Select", "선택")).tag("")
                ForEach(names, id: \.self) { Text($0).tag($0) }
            }
            HStack {
                Spacer()
                Button(L("Cancel", "취소"), action: cancel).keyboardShortcut(.defaultAction)
                Button(L("Move to Trash", "휴지통으로 이동"), role: .destructive) { delete(pick) }.disabled(pick.isEmpty)
            }
        }.padding(20).frame(width: 400)
        .onExitCommand { cancel() }
    }
}
