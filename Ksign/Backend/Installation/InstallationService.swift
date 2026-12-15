//
//  InstallationService.swift
//  Ksign
//
//  Ported from iPadn (github.com/mengangs/ipadn, GPL-2.0-or-later)
//  iPadn-iOS/iPadn/Services/InstallationService.swift.
//
//  一键安装 / 本机证书 / 代理服务三条 OTA 通道的本机服务端管理。
//

import Foundation
import NimbleExtensions
import UIKit
import Combine

@MainActor
final class InstallationService: ObservableObject {
    static let shared = InstallationService()

    @Published private(set) var isHosting = false
    // 最近几次安装的 server 同时保留：installd 可能回头找较早的那一个（重试、Range 请求）。
    private var hosted: [LoopbackServer] = []
    private var profileFiles: LoopbackServer?
    /// 最新一次安装链接所属的 server，也负责提供 Safari 安装页。
    private weak var installServer: LoopbackServer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func stopHosting() {
        hosted = []; profileFiles = nil; isHosting = false
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    private func keepHosting(_ server: LoopbackServer) {
        hosted.append(server)
        installServer = server
        if hosted.count > 3 { hosted.removeFirst(hosted.count - 3) }
        isHosting = true
        keepServingInBackground()
    }

    /// installd 会在 Ksign 退到后台之后来取包，申请后台时间继续服务。
    private func keepServingInBackground() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Ksign installation") { [weak self] in
            Task { @MainActor in self?.stopHosting() }
        }
    }

    func profileURL(data: Data) async throws -> URL {
        let server = LoopbackServer()
        try await server.start()
        let url = try server.register(data: data, contentType: "application/x-apple-aspen-config")
        profileFiles = server
        keepServingInBackground()
        return url
    }

    /// 一键安装。installd 只要求清单是 HTTPS；安装包本身可以走明文 HTTP。
    /// IPA 由本机 127.0.0.1 提供，公网清单服务只收到包名、bundleID、版本和本机地址，
    /// 安装包永远不会离开这台设备。
    func automaticInstallURL(name: String, bundleID: String, version: String, file: URL) async throws -> URL {
        let server = LoopbackServer()
        try await server.start()
        let packageURL = try server.register(file)
        let url = try ManifestBuilder.externalInstallURL(name: name, bundleID: bundleID, version: version, packageURL: packageURL)
        keepHosting(server)
        return url
    }

    /// 本机证书。自签 CA + 叶子证书（SAN 覆盖 *.localtest.me 等回环域名），
    /// 本机 HTTPS 服务提供清单和安装包；首次使用要先创建证书并安装、信任描述文件。
    func localInstallURL(name: String, bundleID: String, version: String, file: URL, icon: URL? = nil) async throws -> URL {
        async let iconTask = Self.iconImages(icon)
        let setup = try await Task.detached(priority: .userInitiated) { () -> (certificate: InstallationCertificate.Identity, candidates: [String], proxied: Bool) in
            try Task.checkCancellation()
            guard let certificate = try InstallationCertificate.load() else {
                throw ToolError.message(String.localized("请先在安装方式中创建证书"))
            }
            do { try certificate.validate(host: ManifestBuilder.defaultLocalHost) }
            catch InstallationCertificate.CheckFailure.outdated where (try? InstallationCertificate.localProfile()) != nil {
                throw ToolError.message(String.localized("证书需要更新。请在「安装设置」中重新创建证书，并安装、信任新的描述文件。"))
            }
            // 服务器监听 127.0.0.1；解析结果不是 127.* 的域名（没有网络，或被代理工具接管 DNS）不能用。
            // 回退域名只有证书也覆盖时才列入。
            var candidates = ManifestBuilder.fallbackLocalHosts.filter {
                $0 == ManifestBuilder.defaultLocalHost || (try? certificate.validate(host: $0)) != nil
            }
            if candidates.isEmpty { candidates = [ManifestBuilder.defaultLocalHost] }
            // 开着代理或 VPN 时公网域名会被代理接管；ksign.local 只在本机生效，代理工具不会碰 *.local。
            let proxied = LocalHostRecord.proxyOrVPNActive
            let coversLocal = (try? certificate.validate(host: LocalHostRecord.host)) != nil
            InstallLog.shared.add("proxy or VPN: \(proxied ? "on" : "off"), certificate covers ksign.local: \(coversLocal)")
            if proxied, coversLocal, LocalHostRecord.shared.publish() {
                candidates.insert(LocalHostRecord.host, at: 0)
            }
            return (certificate, candidates, proxied)
        }.value
        try Task.checkCancellation()

        var found = await ManifestBuilder.firstLoopbackHost(setup.candidates, proxied: setup.proxied)
        try Task.checkCancellation()
        if found == nil, setup.proxied {
            // 代理工具会用假 IP 回答 DNS，却仍能把标记为 DIRECT 的连接打到本机；
            // 交给系统去试，连不上会在打开链接后报错。
            found = setup.candidates.first { $0 != LocalHostRecord.host } ?? ManifestBuilder.defaultLocalHost
            InstallLog.shared.add("no loopback answer behind the proxy; trying \(found ?? ManifestBuilder.defaultLocalHost)")
        }
        guard let reachable = found else {
            throw ToolError.message(String.localized("当前网络下无法连接本机安装服务，请检查网络后重试，或改用一键安装。"))
        }

        let server = LoopbackServer(identity: setup.certificate.identity, certificates: setup.certificate.certificates, publicHost: reachable)
        try await server.start()
        try Task.checkCancellation()
        let packageURL = try server.register(file)

        // 主屏幕安装时显示的图标
        var images: (small: URL, large: URL)?
        if let icon = await iconTask {
            images = try (server.register(data: icon.small, contentType: "image/png"),
                          server.register(data: icon.large, contentType: "image/png"))
        }
        let data = try ManifestBuilder.manifest(name: name, bundleID: bundleID, version: version, packageURL: packageURL, images: images)
        let manifestURL = try server.register(data: data, contentType: "application/xml")
        InstallLog.shared.add("local install link created (host \(reachable), port \(manifestURL.port ?? 0), chain \(setup.certificate.certificates.count))")
        keepHosting(server)
        return try ManifestBuilder.systemURL(manifestURL: manifestURL)
    }

    /// 安装清单里 display-image / full-size-image 需要的两种尺寸 PNG。
    nonisolated private static func iconImages(_ url: URL?) async -> (small: Data, large: Data)? {
        guard let url else { return nil }
        return await Task.detached(priority: .utility) { () -> (small: Data, large: Data)? in
            var data: Data?
            if url.isFileURL { data = try? Data(contentsOf: url) }
            else if url.scheme == "https" {
                var request = URLRequest(url: url, timeoutInterval: 4)
                request.cachePolicy = .returnCacheDataElseLoad
                data = try? await URLSession.shared.data(for: request).0
            }
            guard !Task.isCancelled, let data, let image = UIImage(data: data) else { return nil }
            func png(_ side: CGFloat) -> Data {
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
                    image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
                }
            }
            return (png(57), png(512))
        }.value
    }

    /// 本机上的安装页面，Safari 一打开就跳转安装链接；不弹安装提示时用来兜底。
    func browserPage(installURL: URL, name: String) throws -> URL {
        guard let server = installServer, server.baseURL != nil else {
            throw ToolError.message(String.localized("安装服务未就绪，请重试"))
        }
        let page = Data(ManifestBuilder.browserPage(installURL: installURL, name: name).utf8)
        let url = try server.register(data: page, contentType: "text/html; charset=utf-8")
        InstallLog.shared.add("browser install page created")
        return url
    }

    // 旧的 Surge / Loon 规则期望 http://127.0.0.1:8000/<filename>。
    private let files = LoopbackServer(port: 8000, compatibilityMode: true)

    /// 代理服务：用户自己的清单服务 + 8000 端口按文件名提供安装包。
    func proxyInstallURL(name: String, bundleID: String, version: String, file: URL, plistServer: String) async throws -> URL {
        let url = try ManifestBuilder.installURL(name: name, bundleID: bundleID, version: version, filename: file.lastPathComponent, plistServer: plistServer)
        try await files.start()
        _ = try files.register(file)
        installServer = files
        keepServingInBackground()
        return url
    }
}
