//
//  InstallationView.swift
//  Ksign
//
//  安装设置：一键安装 / 原生安装 / 本机证书 / 代理服务。
//  与其他设置页统一使用 NBList + 系统分组列表；每种方式顶部是状态卡，
//  下面按「第 1 步 / 第 2 步…」引导，做完的步骤打勾，前置没完成的步骤锁住。
//

import SwiftUI
import NimbleViews
import UniformTypeIdentifiers

// MARK: - 页面

struct InstallationView: View {
    @State private var _kind: InstallMethodKind = InstallSettings.kind

    var body: some View {
        NBList("安装设置") {
            Section {
                Picker("安装方式", selection: $_kind) {
                    ForEach(InstallMethodKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("选中的方式会用于之后的所有安装。")
            }

            switch _kind {
            case .automatic:
                AutomaticInstallSection()
            case .native:
                NativeInstallSection()
            case .localCertificate:
                LocalCertificateSection()
            case .proxy:
                ProxyServiceSection()
            }
        }
        .onChange(of: _kind) { kind in
            UISelectionFeedbackGenerator().selectionChanged()
            InstallSettings.kind = kind
        }
    }
}

// MARK: - 通用组件

/// 状态级别：决定状态卡和徽标的颜色。
enum InstallReadiness {
    case ready
    case pending
    case problem
    case checking

    var color: Color {
        switch self {
        case .ready: return .green
        case .pending: return .orange
        case .problem: return .red
        case .checking: return .secondary
        }
    }

    var symbol: String {
        switch self {
        case .ready: return "checkmark.circle.fill"
        case .pending: return "exclamationmark.circle.fill"
        case .problem: return "xmark.circle.fill"
        case .checking: return "ellipsis.circle.fill"
        }
    }
}

/// 每种安装方式顶部的状态卡：图标、名称、一句话说明、当前状态、特点。
struct InstallStatusHeader: View {
    let kind: InstallMethodKind
    let summary: String
    let status: String
    let readiness: InstallReadiness
    var progress: (done: Int, total: Int)? = nil
    var features: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: kind.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.accentColor.gradient)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.title)
                        .font(.headline)
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                if readiness == .checking {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: readiness.symbol)
                        .font(.system(size: 13, weight: .semibold))
                }
                Text(status)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let progress {
                    Text("\(progress.done)/\(progress.total)")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                }
            }
            .foregroundStyle(readiness.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(readiness.color.opacity(0.12))
            )

            if let progress, progress.total > 0 {
                ProgressView(value: Double(progress.done), total: Double(progress.total))
                    .tint(readiness.color)
            }

            if !features.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(features, id: \.self) { feature in
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.accentColor)
                            Text(feature)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
}

/// 一步操作所处的状态。
enum InstallStepState {
    case todo
    case done
    case locked
}

/// 带序号的引导步骤行：未完成显示序号，完成显示对勾，前置没完成时锁住。
struct InstallStepRow: View {
    let index: Int
    let title: String
    var subtitle: String? = nil
    var state: InstallStepState = .todo
    var trailing: String? = nil
    var trailingColor: Color = .secondary
    var spinner: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        if let action, state != .locked {
            Button(action: action) { label }
                .disabled(spinner)
        } else {
            label
        }
    }

    private var label: some View {
        HStack(alignment: .center, spacing: 12) {
            _badge
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(state == .locked ? Color.secondary : (action != nil ? Color.accentColor : Color.primary))
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if spinner {
                ProgressView()
            } else if let trailing {
                Text(trailing)
                    .font(.subheadline)
                    .foregroundStyle(trailingColor)
                    .lineLimit(1)
            } else if state == .locked {
                Image(systemName: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var _badge: some View {
        ZStack {
            Circle()
                .fill(state == .done ? Color.green : (state == .locked ? Color.secondary.opacity(0.15) : Color.accentColor.opacity(0.15)))
                .frame(width: 26, height: 26)
            if state == .done {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Text("\(index)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(state == .locked ? Color.secondary : Color.accentColor)
            }
        }
    }
}

/// 普通操作行（系统列表风格：图标 + 文字，可带转圈和右侧文字）。
struct InstallActionRow: View {
    let title: String
    let systemImage: String
    var role: ButtonRole? = nil
    var trailing: String? = nil
    var spinner: Bool = false
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer(minLength: 8)
                if spinner {
                    ProgressView()
                } else if let trailing {
                    Text(trailing)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(spinner)
    }
}

/// 一次检查的结果，直接显示在列表里，不再只靠弹窗。
enum InstallCheckResult: Equatable {
    case none
    case checking
    case ok(String)
    case failed(String)
}

struct InstallCheckResultRow: View {
    let result: InstallCheckResult

    var body: some View {
        switch result {
        case .none:
            EmptyView()
        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                Text("正在检查…").foregroundStyle(.secondary)
            }
        case .ok(let text):
            Label {
                Text(text)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        case .failed(let text):
            Label {
                Text(text)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }
}

/// 可复制的一行值（域名、地址）。
struct InstallCopyRow: View {
    let title: String
    let value: String
    @State private var _copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = value
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation { _copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation { _copied = false } }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Image(systemName: _copied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(_copied ? Color.green : Color.accentColor)
            }
        }
    }
}

extension View {
    func installMessageAlert(_ message: Binding<String?>) -> some View {
        self.alert("安装设置", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

// MARK: - 一键安装

private struct AutomaticInstallSection: View {
    @AppStorage(InstallServer.Keys.custom) private var _customBase: String = ""
    @ObservedObject private var _probe = InstallServerProbe.shared
    @State private var _pendingProbe: DispatchWorkItem?
    @State private var _selected: String = InstallServer.effectiveBase

    private func host(_ base: String) -> String {
        URL(string: base)?.host ?? base
    }

    private var _status: (String, InstallReadiness) {
        switch _probe.states[_selected] {
        case .some(.ok(let ms)):
            return ("可以使用 · \(host(_selected)) · \(ms) ms", .ready)
        case .some(.failed):
            let anyOK = InstallServer.candidates.contains {
                if case .some(.ok) = _probe.states[$0] { return true }
                return false
            }
            return (anyOK ? "当前服务器不可用，请换一台" : "清单服务都连不上，请检查网络", .problem)
        case .some(.probing):
            return ("正在测速…", .checking)
        case .none:
            return (_probe.isProbing ? "正在测速…" : "可以使用 · \(host(_selected))", _probe.isProbing ? .checking : .ready)
        }
    }

    var body: some View {
        Group {
            Section {
                InstallStatusHeader(
                    kind: .automatic,
                    summary: "推荐。不用证书、不用配对，联网就能装。",
                    status: _status.0,
                    readiness: _status.1,
                    features: ["无需描述文件或证书", "安装包只在本机传输，不会上传"]
                )
            } footer: {
                Text("安装完成前请勿退出 Ksign。")
            }

            NBSection("清单服务") {
                ForEach(InstallServer.candidates, id: \.self) { base in
                    Button {
                        guard InstallServer.effectiveBase != base else { return }
                        UISelectionFeedbackGenerator().selectionChanged()
                        InstallServer.setSelected(base)
                        _selected = InstallServer.effectiveBase
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .opacity(_selected == base ? 1 : 0)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(host(base))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(base)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            _latencyBadge(for: base)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    TextField("自定义服务地址（https://）", text: $_customBase)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                InstallActionRow(title: "重新测速", systemImage: "arrow.clockwise", spinner: _probe.isProbing) {
                    _probe.probe()
                }
            } footer: {
                if !InstallServer.isCustomInputValid {
                    Text("地址无效：请填写以 https:// 开头的完整地址。")
                        .foregroundStyle(.red)
                } else {
                    Text("打开此页会自动测速并使用延迟最低的一台，也可以手动选。")
                }
            }

            NBSection("使用代理工具时") {
                InstallCopyRow(title: "为这个域名添加直连（DIRECT）规则", value: host(_selected))
            } footer: {
                Text("否则代理可能拦截安装请求，导致一直「正在等待」。")
            }
        }
        .onAppear {
            _selected = InstallServer.effectiveBase
            _probe.probe()
        }
        .onChange(of: _customBase) { _ in
            _pendingProbe?.cancel()
            let work = DispatchWorkItem {
                _probe.probe()
                _selected = InstallServer.effectiveBase
            }
            _pendingProbe = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        }
        .onChange(of: _probe.isProbing) { probing in
            if !probing { _selected = InstallServer.effectiveBase }
        }
    }

    @ViewBuilder
    private func _latencyBadge(for base: String) -> some View {
        switch _probe.states[base] {
        case .none:
            Text("—")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .some(.probing):
            ProgressView()
        case .some(.ok(let milliseconds)):
            HStack(spacing: 4) {
                Circle()
                    .fill(milliseconds < 150 ? Color.green : (milliseconds < 400 ? Color.orange : Color.red))
                    .frame(width: 7, height: 7)
                Text("\(milliseconds) ms")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        case .some(.failed):
            Text("不可用")
                .font(.subheadline)
                .foregroundStyle(.red)
        }
    }
}

// MARK: - 原生安装

private struct NativeInstallSection: View {
    @State private var _hasPairingFile = NativeInstaller.hasPairingFile
    @State private var _working = false
    @State private var _connection: InstallCheckResult = .none
    @State private var _message: String?
    @State private var _showPairingSheet = false
    @State private var _showImporter = false
    @State private var _showRemoveConfirm = false
    @StateObject private var _pairing = OnDevicePairingSession()

    private var supported: Bool { NativeInstaller.isSystemVersionSupported }
    private var canPairOnDevice: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
            && NativeInstaller.pairingIsAvailable
    }
    private var _connected: Bool {
        if case .ok = _connection { return true }
        return false
    }

    private var _status: (String, InstallReadiness, Int) {
        if !supported { return ("当前系统版本不支持原生安装", .problem, 0) }
        if !_hasPairingFile { return ("还差 2 步：配对、连接", .pending, 0) }
        switch _connection {
        case .ok: return ("可以使用", .ready, 2)
        case .checking: return ("正在检查连接…", .checking, 1)
        case .failed: return ("连接失败，见第 2 步", .problem, 1)
        case .none: return ("还差 1 步：检查连接", .pending, 1)
        }
    }

    var body: some View {
        Group {
            Section {
                InstallStatusHeader(
                    kind: .native,
                    summary: "通过系统自带的安装服务安装，效果和用电脑装一样。",
                    status: _status.0,
                    readiness: _status.1,
                    progress: supported ? (done: _status.2, total: 2) : nil,
                    features: ["App Store 能识别并更新装好的应用", "可直接覆盖 App Store 版本，数据保留"]
                )
            }

            NBSection("第 1 步 · 配对") {
                if _hasPairingFile {
                    InstallStepRow(index: 1, title: "已配对", subtitle: "配对文件已保存在本机", state: .done)
                    InstallActionRow(title: "重新配对", systemImage: "iphone.and.arrow.forward") {
                        _showPairingSheet = true
                    }
                    .disabled(!canPairOnDevice)
                    InstallActionRow(title: "更换配对文件", systemImage: "square.and.arrow.down", spinner: _working) {
                        _showImporter = true
                    }
                } else {
                    InstallStepRow(
                        index: 1,
                        title: "在本机配对",
                        subtitle: canPairOnDevice ? "按提示在「开发者模式」里输入配对码" : "需要 iOS 27 及以上；可以改用下面的配对文件",
                        state: canPairOnDevice ? .todo : .locked
                    ) {
                        _showPairingSheet = true
                    }
                    InstallActionRow(title: "导入电脑生成的配对文件", systemImage: "square.and.arrow.down", spinner: _working) {
                        _showImporter = true
                    }
                }
            } footer: {
                if !_hasPairingFile {
                    Text("在「设置 › 隐私与安全性」里看不到「开发者模式」时，需要先开启它并重启设备。")
                }
            }

            NBSection("第 2 步 · 连接") {
                InstallStepRow(
                    index: 2,
                    title: _connected ? "连接正常" : "检查连接",
                    subtitle: _hasPairingFile ? "先在 LocalDevVPN 中点按「连接」" : "完成第 1 步后可用",
                    state: _connected ? .done : (_hasPairingFile && supported ? .todo : .locked),
                    spinner: _connection == .checking
                ) {
                    checkConnection()
                }
                if case .failed = _connection {
                    InstallCheckResultRow(result: _connection)
                }
            } footer: {
                Text("也可以使用已配置好环回路由的代理工具代替 LocalDevVPN。")
            }

            if _hasPairingFile {
                Section {
                    InstallActionRow(title: "移除配对文件", systemImage: "trash", role: .destructive) {
                        _showRemoveConfirm = true
                    }
                    .disabled(_working)
                } footer: {
                    Text("修改锁屏密码或还原系统后需要重新配对。安装包不会离开这台设备。")
                }
            }
        }
        .onAppear { _hasPairingFile = NativeInstaller.hasPairingFile }
        .sheet(isPresented: $_showPairingSheet) {
            NativePairingSheet(session: _pairing) {
                _hasPairingFile = NativeInstaller.hasPairingFile
                _connection = .none
            }
            .presentationDetents([.medium, .large])
        }
        .fileImporter(isPresented: $_showImporter, allowedContentTypes: [.data, .item], allowsMultipleSelection: false) { result in
            importPairingFile(result)
        }
        .confirmationDialog("移除配对文件？", isPresented: $_showRemoveConfirm, titleVisibility: .visible) {
            Button("移除", role: .destructive) {
                do {
                    try NativeInstaller.removePairingFile()
                    _hasPairingFile = NativeInstaller.hasPairingFile
                    _connection = .none
                } catch { _message = error.localizedDescription }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("之后使用原生安装需要重新导入或重新配对。")
        }
        .installMessageAlert($_message)
    }

    private func importPairingFile(_ result: Result<[URL], Error>) {
        guard !_working else { return }
        _working = true
        Task {
            defer { _working = false }
            do {
                guard let url = try result.get().first else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 64 * 1024 else {
                    throw ToolError.message(String.localized("这不是有效的配对文件。"))
                }
                try NativeInstaller.importPairingFile(try Data(contentsOf: url))
                _hasPairingFile = NativeInstaller.hasPairingFile
                _connection = .none
            } catch {
                _message = error.localizedDescription
            }
        }
    }

    private func checkConnection() {
        guard _connection != .checking else { return }
        _connection = .checking
        Task {
            do {
                let bundleID = Bundle.main.bundleIdentifier ?? "com.ksign.app"
                _ = try await NativeInstaller.lookup(bundleID: bundleID)
                _connection = .ok(String.localized("连接正常，可以安装。"))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                _connection = .failed(error.localizedDescription)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}

// MARK: - 本机证书

private struct LocalCertificateSection: View {
    @State private var _certificateName: String?
    @State private var _hasLocalProfile = false
    @State private var _working: String?
    @State private var _trust: InstallCheckResult = .none
    @State private var _message: String?
    @State private var _showImporter = false
    @State private var _pendingData: Data?
    @State private var _password = ""
    @State private var _showPasswordPrompt = false

    private var busy: Bool { _working != nil }
    private var _hasCertificate: Bool { _certificateName != nil }
    private var _trusted: Bool {
        if case .ok = _trust { return true }
        return false
    }

    private var _status: (String, InstallReadiness, Int) {
        if !_hasCertificate { return ("还差 3 步：创建证书、安装描述文件、信任", .pending, 0) }
        switch _trust {
        case .ok: return ("可以使用", .ready, 3)
        case .checking: return ("正在检查证书…", .checking, 2)
        case .failed: return ("证书还没被信任，见第 3 步", .problem, 2)
        case .none: return ("还差 1 步：信任证书并检查", .pending, 2)
        }
    }

    var body: some View {
        Group {
            Section {
                InstallStatusHeader(
                    kind: .localCertificate,
                    summary: "清单和安装包都在本机，不需要联网。",
                    status: _status.0,
                    readiness: _status.1,
                    progress: (done: _status.2, total: 3),
                    features: ["完全离线可用", "一次设置，长期有效"]
                )
            }

            NBSection("设置步骤") {
                InstallStepRow(
                    index: 1,
                    title: _hasCertificate ? "证书已就绪" : "创建证书",
                    subtitle: _certificateName,
                    state: _hasCertificate ? .done : .todo,
                    spinner: _working == "create"
                ) {
                    createCertificate()
                }
                InstallStepRow(
                    index: 2,
                    title: "安装描述文件",
                    subtitle: _hasCertificate ? "在「设置」中点按「安装」" : "完成第 1 步后可用",
                    state: _hasCertificate ? (_trusted ? .done : .todo) : .locked,
                    spinner: _working == "profile"
                ) {
                    installProfile()
                }
                InstallStepRow(
                    index: 3,
                    title: _trusted ? "证书已被信任" : "开启信任并检查",
                    subtitle: _hasCertificate ? "「设置 › 通用 › 关于本机 › 证书信任设置」" : "完成前两步后可用",
                    state: _trusted ? .done : (_hasCertificate ? .todo : .locked),
                    spinner: _working == "check"
                ) {
                    checkCertificate()
                }
                if case .failed = _trust {
                    InstallCheckResultRow(result: _trust)
                }
            } footer: {
                Text("描述文件装好后，还要在「证书信任设置」里打开 Ksign 证书的开关，再回来点第 3 步。")
            }

            NBSection("其他") {
                if _hasCertificate {
                    InstallActionRow(title: "重新创建证书", systemImage: "arrow.triangle.2.circlepath", spinner: _working == "create") {
                        createCertificate()
                    }
                }
                InstallActionRow(title: "导入已有证书（.p12）", systemImage: "square.and.arrow.down", spinner: _working == "import") {
                    _showImporter = true
                }
                InstallCopyRow(title: "本机域名 · 使用代理工具时请添加直连（DIRECT）规则", value: ManifestBuilder.defaultLocalHost)
            }
        }
        .onAppear {
            Task { await refreshCertificate() }
        }
        .fileImporter(isPresented: $_showImporter, allowedContentTypes: [.data, .item], allowsMultipleSelection: false) { result in
            do {
                guard let url = try result.get().first else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                _pendingData = try Data(contentsOf: url)
                _password = ""
                _showPasswordPrompt = true
            } catch { _message = error.localizedDescription }
        }
        .sheet(isPresented: $_showPasswordPrompt) {
            CertificatePasswordSheet(password: $_password) {
                importCertificate()
            } onCancel: {
                _pendingData = nil
            }
            .presentationDetents([.height(260)])
        }
        .installMessageAlert($_message)
    }

    private func refreshCertificate() async {
        let loaded = try? await Task.detached(priority: .userInitiated) { () -> (String?, Bool) in
            let name = try InstallationCertificate.load()?.name
            let hasProfile = try InstallationCertificate.localProfile() != nil
            return (name, hasProfile)
        }.value
        _certificateName = loaded?.0
        _hasLocalProfile = loaded?.1 ?? false
    }

    private func createCertificate() {
        guard !busy else { return }
        _working = "create"
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            defer { _working = nil }
            do {
                let material = try await Task.detached(priority: .userInitiated) { try LocalInstallationIdentityFactory.create() }.value
                try await Task.detached(priority: .userInitiated) {
                    try InstallationCertificate.save(data: material.pkcs12, password: material.password,
                                                     localRoot: material.rootCertificate, localIdentifier: material.identifier)
                }.value
                InstallationService.shared.stopHosting()
                ManifestBuilder.invalidateLoopbackHostCache()
                await refreshCertificate()
                _trust = .none
                _message = String.localized("证书已创建，下一步：安装描述文件。")
            } catch { _message = error.localizedDescription }
        }
    }

    private func installProfile() {
        guard !busy else { return }
        _working = "profile"
        Task {
            defer { _working = nil }
            do {
                guard let profile = try await Task.detached(priority: .userInitiated) { try InstallationCertificate.localProfile() }.value else {
                    throw ToolError.message(String.localized("请先创建证书"))
                }
                let url = try await InstallationService.shared.profileURL(data: profile)
                UIApplication.shared.open(url, options: [:]) { accepted in
                    Task { @MainActor in
                        if accepted {
                            _message = String.localized("请在「设置」中安装描述文件，然后在「通用 › 关于本机 › 证书信任设置」中开启信任。")
                        } else {
                            _message = String.localized("无法打开描述文件，请稍后重试。")
                        }
                    }
                }
            } catch { _message = error.localizedDescription }
        }
    }

    private func importCertificate() {
        guard let data = _pendingData else { return }
        let password = _password
        _showPasswordPrompt = false
        _pendingData = nil
        _working = "import"
        Task {
            defer { _working = nil }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try InstallationCertificate.save(data: data, password: password)
                }.value
                InstallationService.shared.stopHosting()
                ManifestBuilder.invalidateLoopbackHostCache()
                await refreshCertificate()
                _trust = .none
                _message = String.localized("证书已导入。")
            } catch { _message = error.localizedDescription }
        }
    }

    private func checkCertificate() {
        guard !busy else { return }
        _working = "check"
        _trust = .checking
        Task {
            defer { _working = nil }
            do {
                guard let certificate = try await Task.detached(priority: .userInitiated) { try InstallationCertificate.load() }.value else {
                    throw ToolError.message(String.localized("尚未创建或导入证书。"))
                }
                try await Task.detached(priority: .userInitiated) {
                    try certificate.validate(host: ManifestBuilder.defaultLocalHost)
                }.value
                _trust = .ok(String.localized("证书有效，且已被系统信任。"))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                _trust = .failed(error.localizedDescription)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}

private struct CertificatePasswordSheet: View {
    @Binding var password: String
    let onImport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Capsule()
                .fill(Color.secondary.opacity(0.3))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
            Text("导入证书")
                .font(.headline)
            SecureField("证书密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 20)
            HStack(spacing: 12) {
                Button("取消", role: .cancel) { onCancel() }
                    .buttonStyle(.bordered)
                Button("导入") { onImport() }
                    .buttonStyle(.borderedProminent)
                    .disabled(password.isEmpty)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
    }
}


// MARK: - 代理服务

private struct ProxyServiceSection: View {
    @AppStorage("Feather.proxyManifestServer") private var _plistServer: String = ""

    private var _trimmed: String { _plistServer.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var _valid: Bool {
        guard let url = URL(string: _trimmed), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else { return false }
        return true
    }

    private var _status: (String, InstallReadiness) {
        if _trimmed.isEmpty { return ("还差 1 步：填写清单服务地址", .pending) }
        if !_valid { return ("地址格式不对，需要 https:// 开头", .problem) }
        return ("可以使用 · \(URL(string: _trimmed)?.host ?? _trimmed)", .ready)
    }

    var body: some View {
        Group {
            Section {
                InstallStatusHeader(
                    kind: .proxy,
                    summary: "给已配置 Surge、Loon 等代理规则的用户，自己提供清单服务。",
                    status: _status.0,
                    readiness: _status.1,
                    progress: (done: _valid ? 1 : 0, total: 1)
                )
            }

            NBSection("第 1 步 · 清单服务") {
                HStack(spacing: 12) {
                    Image(systemName: "link")
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 22)
                    TextField("https://your-server.example/manifest", text: $_plistServer)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !_trimmed.isEmpty {
                        Image(systemName: _valid ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(_valid ? Color.green : Color.red)
                    }
                }
            } footer: {
                if !_trimmed.isEmpty && !_valid {
                    Text("地址无效：请填写以 https:// 开头的完整地址。")
                        .foregroundStyle(.red)
                } else {
                    Text("系统只接受 https 的安装清单。")
                }
            }

            NBSection("清单要怎么写") {
                InstallCopyRow(title: "清单里的安装包地址", value: "http://127.0.0.1:8000/<文件名>")
            } footer: {
                Text("Ksign 会在本机 8000 端口按文件名提供安装包，你的清单服务只需返回指向这个地址的清单。")
            }
        }
    }
}

// MARK: - 在机配对

struct NativePairingSheet: View {
    @ObservedObject var session: OnDevicePairingSession
    var onFinished: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.secondary.opacity(0.3))
                .frame(width: 36, height: 5)
                .padding(.top, 8)

            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.top, 18)

                    Text("与 Ksign 配对")
                        .font(.title3.weight(.bold))

                    switch session.phase {
                    case .waiting, .connected:
                        _waitingCard(connected: session.phase == .connected)
                    case .code(let value):
                        _codeCard(value)
                    case .finished:
                        _successCard
                    case .failed(let reason):
                        _failedCard(reason)
                    case .idle:
                        EmptyView()
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        _step(1, "打开「设置 › 隐私与安全性 › 开发者模式」")
                        _step(2, "点按「与 Ksign 配对」")
                        _step(3, "输入 Ksign 显示的配对码")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(UIColor.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }

            if session.phase == .finished {
                Button {
                    dismiss()
                    onFinished()
                } label: {
                    Text("完成")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            } else {
                Button(role: .cancel) {
                    session.cancel()
                    dismiss()
                } label: {
                    Text("取消")
                        .font(.system(size: 17, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            if session.phase == .idle || session.phase == .finished || isFailed { session.start() }
        }
        .onDisappear {
            if session.isActive { session.cancel() }
        }
        .onChange(of: session.phase) { phase in
            if case .finished = phase {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = session.phase { return true }
        return false
    }

    @ViewBuilder
    private func _waitingCard(connected: Bool) -> some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(connected ? "已连接，正在配对…" : "等待在「设置」中选择 Ksign…")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private func _codeCard(_ value: String) -> some View {
        VStack(spacing: 10) {
            Text("配对码")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(OnDevicePairingSession.formattedCode(value))
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .monospacedDigit()
                .tracking(4)
                .foregroundStyle(Color.accentColor)
                .contentTransition(.numericText())
            Text("在「设置」中输入这个配对码。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var _successCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(.green)
            Text("配对完成")
                .font(.system(size: 17, weight: .semibold))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private func _failedCard(_ reason: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 24))
                .foregroundStyle(.orange)
            Text(reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重试") { session.start() }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func _step(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.accentColor.opacity(0.14)))
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
    }
}
