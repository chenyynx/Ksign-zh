//
//  InstallationView.swift
//  Ksign
//
//  安装设置：一键安装 / 原生安装 / 本机证书 / 代理服务。
//  布局参考 iPadn 的安装设置页（顶部胶囊分段 + 圆角卡片）。
//

import SwiftUI
import NimbleViews
import UniformTypeIdentifiers

// MARK: - 页面

struct InstallationView: View {
    @State private var _kind: InstallMethodKind = InstallSettings.kind

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                _methodPicker()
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
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("安装设置")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.easeInOut(duration: 0.22), value: _kind)
    }

    // MARK: 顶部胶囊分段

    private func _methodPicker() -> some View {
        HStack(spacing: 2) {
            ForEach(InstallMethodKind.allCases) { kind in
                Button {
                    guard _kind != kind else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    InstallSettings.kind = kind
                    _kind = kind
                } label: {
                    Text(kind.title)
                        .font(.system(size: 14.5, weight: _kind == kind ? .semibold : .medium))
                        .foregroundStyle(_kind == kind ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if _kind == kind {
                                Capsule(style: .continuous)
                                    .fill(Color(UIColor.systemBackground))
                                    .shadow(color: .black.opacity(0.09), radius: 7, y: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(_kind == kind ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule(style: .continuous).fill(Color(UIColor.secondarySystemGroupedBackground)))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.05), lineWidth: 1))
    }
}

// MARK: - 通用组件

struct InstallCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct InstallRowDivider: View {
    var body: some View {
        Divider()
            .padding(.leading, 58)
    }
}

struct InstallRow: View {
    var icon: String
    var iconColor: Color = .accentColor
    var title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    var trailingColor: Color? = nil
    var destructive: Bool = false
    var spinner: Bool = false
    var showsChevron: Bool = false
    var disabled: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        if let action {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .disabled(disabled || spinner)
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill((destructive ? Color.red : iconColor).opacity(disabled ? 0.06 : 0.13))
                    .frame(width: 30, height: 30)
                if spinner {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle((destructive ? Color.red : iconColor).opacity(disabled ? 0.4 : 1))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundStyle(destructive ? Color.red : Color.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .opacity(disabled ? 0.45 : 1)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 15))
                    .foregroundStyle(trailingColor ?? .secondary)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

struct InstallSectionFooter: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineSpacing(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 2)
    }
}

struct InstallSectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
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
    @State private var _message: String?

    private var serverHost: String {
        URL(string: InstallServer.effectiveBase)?.host ?? InstallServer.effectiveBase
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InstallSectionTitle("一键安装（推荐）")

            InstallCard {
                InstallRow(icon: "checkmark.seal.fill", iconColor: .green, title: "无需描述文件或证书")
                InstallRowDivider()
                InstallRow(icon: "iphone", iconColor: .blue, title: "安装包不会离开这台设备")
            }

            InstallSectionFooter("安装时需要联网。安装完成前请勿退出 Ksign。使用代理工具时，请为 \(serverHost) 添加直连（DIRECT）规则。")

            InstallSectionTitle("清单服务")

            InstallCard {
                ForEach(InstallServer.candidates, id: \.self) { base in
                    Button {
                        guard InstallServer.effectiveBase != base else { return }
                        UISelectionFeedbackGenerator().selectionChanged()
                        InstallServer.setSelected(base)
                        _selected = InstallServer.effectiveBase
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.13))
                                    .frame(width: 30, height: 30)
                                Image(systemName: "server.rack")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(URL(string: base)?.host ?? base)
                                    .font(.system(size: 16))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(base)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            _latencyBadge(for: base)
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(Color.accentColor)
                                .opacity(InstallServer.effectiveBase == base ? 1 : 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    InstallRowDivider()
                }

                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.13))
                            .frame(width: 30, height: 30)
                        Image(systemName: "link")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    TextField("自定义服务地址", text: $_customBase)
                        .font(.system(size: 15))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)

                if !InstallServer.isCustomInputValid {
                    Text("地址无效：请填写以 https:// 开头的完整地址。")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 56)
                        .padding(.bottom, 10)
                }

                InstallRowDivider()

                InstallRow(icon: "arrow.clockwise", iconColor: .blue, title: "重新测速", spinner: _probe.isProbing) {
                    _probe.probe()
                }
            }

            InstallSectionFooter("打开此页会自动测速，使用延迟最低的一台。当前使用：\(InstallServer.effectiveBase)")
        }
        .onAppear {
            _selected = InstallServer.effectiveBase
            _probe.probe()
        }
        .onChange(of: _customBase) { _ in
            _pendingProbe?.cancel()
            let work = DispatchWorkItem { _probe.probe() }
            _pendingProbe = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        }
        .installMessageAlert($_message)
    }

    @ViewBuilder
    private func _latencyBadge(for base: String) -> some View {
        switch _probe.states[base] {
        case .none:
            Text("—")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .some(.probing):
            ProgressView()
                .controlSize(.small)
        case .some(.ok(let milliseconds)):
            Text("\(milliseconds) ms")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.green)
        case .some(.failed):
            Text("不可用")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }
}

// MARK: - 原生安装

private struct NativeInstallSection: View {
    @State private var _hasPairingFile = NativeInstaller.hasPairingFile
    @State private var _working = false
    @State private var _checking = false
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InstallSectionTitle("原生安装")

            InstallCard {
                InstallRow(icon: "checkmark.seal.fill", iconColor: .green, title: "App Store 能识别并更新安装的应用")
                InstallRowDivider()
                InstallRow(icon: "arrow.triangle.2.circlepath", iconColor: .blue, title: "可以直接覆盖 App Store 安装的应用，数据保留")
                InstallRowDivider()
                InstallRow(icon: "doc.badge.key", iconColor: .indigo, title: "配对文件",
                           trailing: _hasPairingFile ? "已导入" : "未导入",
                           trailingColor: _hasPairingFile ? .green : .secondary)
                InstallRowDivider()
                InstallRow(icon: "iphone.and.arrow.forward", iconColor: .purple,
                           title: _hasPairingFile ? "重新配对" : "在本机配对",
                           subtitle: canPairOnDevice ? "在「设置 › 隐私与安全性 › 开发者模式」中与 Ksign 配对" : "需要 iOS 27 及以上系统；也可以导入电脑生成的配对文件",
                           disabled: !canPairOnDevice) {
                    _showPairingSheet = true
                }
                InstallRowDivider()
                InstallRow(icon: "square.and.arrow.down", iconColor: .blue, title: "导入配对文件", disabled: _working) {
                    _showImporter = true
                }
                InstallRowDivider()
                InstallRow(icon: "antenna.radiowaves.left.and.right", iconColor: .blue, title: "检查连接",
                           spinner: _checking, disabled: !supported || !_hasPairingFile) {
                    checkConnection()
                }
                InstallRowDivider()
                InstallRow(icon: "trash", iconColor: .red, title: "移除配对文件", destructive: true,
                           disabled: !_hasPairingFile || _working) {
                    _showRemoveConfirm = true
                }
            }

            InstallSectionFooter("通过系统自带的安装服务安装，效果与用电脑安装相同。\n1. 点按「在本机配对」，然后打开「设置 › 隐私与安全性 › 开发者模式」，点按「与 Ksign 配对」，输入 Ksign 显示的配对码。看不到开发者模式时，需要先在该页面开启并重启设备。\n2. 安装前打开 LocalDevVPN 并点按连接，或使用已配置好环回路由的代理工具。\n修改锁屏密码、系统还原后需要重新配对。安装包不会离开这台设备。")
        }
        .onAppear { _hasPairingFile = NativeInstaller.hasPairingFile }
        .sheet(isPresented: $_showPairingSheet) {
            NativePairingSheet(session: _pairing) {
                _hasPairingFile = NativeInstaller.hasPairingFile
                _message = String.localized("配对完成。安装前请在 LocalDevVPN 中连接，可以点按「检查连接」确认。")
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
                    _message = String.localized("配对文件已移除。")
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
                _message = String.localized("配对文件已导入。请在 LocalDevVPN 中连接后点按「检查连接」。")
            } catch {
                _message = error.localizedDescription
            }
        }
    }

    private func checkConnection() {
        guard !_checking else { return }
        _checking = true
        Task {
            defer { _checking = false }
            do {
                let bundleID = Bundle.main.bundleIdentifier ?? "com.ksign.app"
                _ = try await NativeInstaller.lookup(bundleID: bundleID)
                _message = String.localized("连接正常，可以安装。")
            } catch {
                _message = error.localizedDescription
            }
        }
    }
}

// MARK: - 本机证书

private struct LocalCertificateSection: View {
    @State private var _certificateName: String?
    @State private var _hasLocalProfile = false
    @State private var _working: String?
    @State private var _message: String?
    @State private var _showImporter = false
    @State private var _pendingData: Data?
    @State private var _password = ""
    @State private var _showPasswordPrompt = false

    private var busy: Bool { _working != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InstallSectionTitle("本机证书")

            InstallCard {
                InstallRow(icon: "globe", iconColor: .blue, title: ManifestBuilder.defaultLocalHost)
                InstallRowDivider()
                InstallRow(icon: "checkmark.seal", iconColor: .green, title: "证书",
                           trailing: _certificateName ?? "未创建",
                           trailingColor: _certificateName == nil ? .secondary : .primary)
                InstallRowDivider()
                InstallRow(icon: "lock.shield", iconColor: .indigo, title: "创建证书",
                           spinner: _working == "create", disabled: busy) { createCertificate() }
                InstallRowDivider()
                InstallRow(icon: "doc.badge.gearshape", iconColor: .blue, title: "安装描述文件",
                           spinner: _working == "profile", disabled: busy) { installProfile() }
                InstallRowDivider()
                InstallRow(icon: "square.and.arrow.down", iconColor: .blue, title: "导入证书",
                           disabled: busy) { _showImporter = true }
                InstallRowDivider()
                InstallRow(icon: "checkmark.shield", iconColor: .green, title: "检查证书",
                           spinner: _working == "check", disabled: busy) { checkCertificate() }
            }

            InstallSectionFooter("首次使用需创建证书并安装描述文件，然后在「设置 › 通用 › 关于本机 › 证书信任设置」中开启信任。使用代理工具时，请为 \(ManifestBuilder.defaultLocalHost) 添加直连（DIRECT）规则。")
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
                _message = String.localized("证书已创建，请安装描述文件。")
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
                _message = String.localized("证书已导入。")
            } catch { _message = error.localizedDescription }
        }
    }

    private func checkCertificate() {
        guard !busy else { return }
        _working = "check"
        Task {
            defer { _working = nil }
            do {
                guard let certificate = try await Task.detached(priority: .userInitiated) { try InstallationCertificate.load() }.value else {
                    throw ToolError.message(String.localized("尚未创建或导入证书。"))
                }
                try await Task.detached(priority: .userInitiated) {
                    try certificate.validate(host: ManifestBuilder.defaultLocalHost)
                }.value
                _message = String.localized("证书有效，且已被系统信任。")
            } catch { _message = error.localizedDescription }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InstallSectionTitle("代理服务")

            InstallCard {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.13))
                            .frame(width: 30, height: 30)
                        Image(systemName: "link")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    TextField("清单服务地址", text: $_plistServer)
                        .font(.system(size: 15))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            }

            InstallSectionFooter("适用于已配置 Surge、Loon 等代理规则的用户。清单服务是 https 地址，返回的安装清单需指向 http://127.0.0.1:8000/<文件名>；安装包由 Ksign 在本机 8000 端口按文件名提供。")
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
