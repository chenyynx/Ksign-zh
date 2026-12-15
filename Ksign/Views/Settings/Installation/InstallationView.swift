//
//  InstallationView.swift
//  Ksign
//
//  安装设置：一键安装 / 原生安装 / 本机证书 / 代理服务。
//  与其他设置页一致，使用 NBList + 系统分组列表，不做额外装饰：
//  状态用一行灰字表示，引导靠分组顺序、置灰和脚注。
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

/// 左侧图标 + 标题，右侧灰色值，与系统设置的信息行一致。
struct InstallValueRow: View {
    let title: String
    let systemImage: String
    let value: String
    var valueColor: Color = .secondary

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

/// 系统风格的操作行，可显示转圈。
struct InstallActionRow: View {
    let title: String
    let systemImage: String
    var role: ButtonRole? = nil
    var spinner: Bool = false
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer(minLength: 8)
                if spinner { ProgressView() }
            }
        }
        .disabled(spinner)
    }
}

/// 一次检查的结果。
enum InstallCheckResult: Equatable {
    case none
    case checking
    case ok
    case failed(String)
}

/// 长按可拷贝的值行（域名、地址）。
struct InstallCopyableRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = value
            } label: {
                Label("拷贝", systemImage: "doc.on.doc")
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

    var body: some View {
        Group {
            Section {
                ForEach(InstallServer.candidates, id: \.self) { base in
                    Button {
                        guard InstallServer.effectiveBase != base else { return }
                        UISelectionFeedbackGenerator().selectionChanged()
                        InstallServer.setSelected(base)
                        _selected = InstallServer.effectiveBase
                    } label: {
                        HStack {
                            Text(host(base))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            _latency(for: base)
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .opacity(_selected == base ? 1 : 0)
                        }
                    }
                }

                TextField("自定义服务地址", text: $_customBase)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                InstallActionRow(title: "重新测速", systemImage: "arrow.clockwise", spinner: _probe.isProbing) {
                    _probe.probe()
                }
            } header: {
                Text("清单服务")
            } footer: {
                if !InstallServer.isCustomInputValid {
                    Text("地址无效：请填写以 https:// 开头的完整地址。")
                        .foregroundStyle(.red)
                } else {
                    Text("推荐。无需证书或配对，安装时需要联网。安装包由本机提供，不会上传；清单服务只收到包名、版本和本机地址。打开此页会自动选择延迟最低的服务器。")
                }
            }

            Section {
                InstallCopyableRow(title: "直连域名", value: host(_selected))
            } footer: {
                Text("使用 Surge、Loon 等代理工具时，请为这个域名添加 DIRECT 规则。安装完成前请勿退出 Ksign。")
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
    private func _latency(for base: String) -> some View {
        switch _probe.states[base] {
        case .none:
            Text("—").foregroundStyle(.secondary)
        case .some(.probing):
            ProgressView()
        case .some(.ok(let milliseconds)):
            Text("\(milliseconds) ms")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        case .some(.failed):
            Text("不可用").foregroundStyle(.red)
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

    private var _connectionText: (String, Color) {
        switch _connection {
        case .none: return (_hasPairingFile ? "未检查" : "—", .secondary)
        case .checking: return ("正在检查…", .secondary)
        case .ok: return ("正常", .green)
        case .failed: return ("失败", .red)
        }
    }

    var body: some View {
        Group {
            Section {
                InstallValueRow(title: "配对文件", systemImage: "key",
                                value: _hasPairingFile ? "已导入" : "未导入")
                InstallActionRow(title: _hasPairingFile ? "重新配对" : "在本机配对", systemImage: "iphone.and.arrow.forward") {
                    _showPairingSheet = true
                }
                .disabled(!canPairOnDevice)
                InstallActionRow(title: "导入配对文件", systemImage: "square.and.arrow.down", spinner: _working) {
                    _showImporter = true
                }
            } header: {
                Text("配对")
            } footer: {
                if canPairOnDevice {
                    Text("通过系统安装服务安装，效果与用电脑安装相同，App Store 能识别并更新。点按「在本机配对」后，打开「设置 › 隐私与安全性 › 开发者模式」，点按「与 Ksign 配对」并输入配对码。看不到开发者模式时，需要先开启并重启设备。")
                } else {
                    Text("通过系统安装服务安装，效果与用电脑安装相同，App Store 能识别并更新。在本机配对需要 iOS 27 及以上，当前系统请导入电脑生成的配对文件。")
                }
            }

            Section {
                InstallValueRow(title: "连接", systemImage: "antenna.radiowaves.left.and.right",
                                value: _connectionText.0, valueColor: _connectionText.1)
                InstallActionRow(title: "检查连接", systemImage: "arrow.clockwise", spinner: _connection == .checking) {
                    checkConnection()
                }
                .disabled(!supported || !_hasPairingFile)
            } header: {
                Text("连接")
            } footer: {
                if case .failed(let reason) = _connection {
                    Text(reason).foregroundStyle(.red)
                } else {
                    Text("安装前先在 LocalDevVPN 中点按连接，或使用已配置好环回路由的代理工具。")
                }
            }

            if _hasPairingFile {
                Section {
                    Button(role: .destructive) {
                        _showRemoveConfirm = true
                    } label: {
                        Text("移除配对文件")
                    }
                    .disabled(_working)
                } footer: {
                    Text("修改锁屏密码或还原系统后需要重新配对。")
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
                _connection = .ok
            } catch {
                _connection = .failed(error.localizedDescription)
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

    private var _trustText: (String, Color) {
        switch _trust {
        case .none: return (_hasCertificate ? "未检查" : "—", .secondary)
        case .checking: return ("正在检查…", .secondary)
        case .ok: return ("已信任", .green)
        case .failed: return ("未信任", .red)
        }
    }

    var body: some View {
        Group {
            Section {
                InstallValueRow(title: "HTTPS 证书", systemImage: "checkmark.seal",
                                value: _certificateName ?? "未创建")
                InstallActionRow(title: _hasCertificate ? "重新创建证书" : "创建证书", systemImage: "lock.shield",
                                 spinner: _working == "create") { createCertificate() }
                    .disabled(busy && _working != "create")
                InstallActionRow(title: "导入 HTTPS 证书", systemImage: "square.and.arrow.down",
                                 spinner: _working == "import") { _showImporter = true }
                    .disabled(busy && _working != "import")
            } header: {
                Text("证书")
            } footer: {
                Text("清单和安装包都由本机通过 HTTPS 提供，安装时不需要联网。这里的证书只用于本机 HTTPS 服务，与签名证书无关。首次使用请先创建。")
            }

            Section {
                InstallActionRow(title: "安装描述文件", systemImage: "doc.badge.gearshape",
                                 spinner: _working == "profile") { installProfile() }
                    .disabled(!_hasCertificate || (busy && _working != "profile"))
                InstallValueRow(title: "信任状态", systemImage: "checkmark.shield",
                                value: _trustText.0, valueColor: _trustText.1)
                InstallActionRow(title: "检查证书", systemImage: "arrow.clockwise",
                                 spinner: _working == "check") { checkCertificate() }
                    .disabled(!_hasCertificate || (busy && _working != "check"))
            } header: {
                Text("信任")
            } footer: {
                if case .failed(let reason) = _trust {
                    Text(reason).foregroundStyle(.red)
                } else {
                    Text("安装描述文件后，在「设置 › 通用 › 关于本机 › 证书信任设置」中开启信任，再回来检查。")
                }
            }

            Section {
                InstallCopyableRow(title: "本机域名", value: ManifestBuilder.defaultLocalHost)
            } footer: {
                Text("使用代理工具时，请为这个域名添加 DIRECT 规则。")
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
                _trust = .ok
            } catch {
                _trust = .failed(error.localizedDescription)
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

    var body: some View {
        Group {
            Section {
                TextField("https://", text: $_plistServer)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("清单服务")
            } footer: {
                if !_trimmed.isEmpty && !_valid {
                    Text("地址无效：请填写以 https:// 开头的完整地址。")
                        .foregroundStyle(.red)
                } else {
                    Text("适用于已配置 Surge、Loon 等代理规则的用户。填写你自己的 https 清单服务地址。")
                }
            }

            Section {
                InstallCopyableRow(title: "安装包地址", value: "http://127.0.0.1:8000/<文件名>")
            } footer: {
                Text("清单需指向这个地址，Ksign 会在本机 8000 端口按文件名提供安装包。")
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
