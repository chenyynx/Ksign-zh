//
//  ManifestBuilder.swift
//  Ksign
//
//  Ported from iPadn (github.com/mengangs/ipadn, GPL-2.0-or-later)
//  iPadn-iOS/iPadn/Services/InstallationService.swift (ManifestBuilder).
//  Adapted for Ksign: ksign.localtest.me hosts + Ksign install-server base.
//

import Foundation
import NimbleExtensions
import Network
import UIKit

enum ManifestBuilder {
    /// The installer does not open install links whose host is an IP
    /// address or "localhost". These public names resolve to 127.0.0.1, so
    /// the link carries a real domain while the connection stays on this
    /// device. The generated certificate covers all of them.
    /// The install prompt names this host ("ksign.localtest.me 想要安装…").
    static let defaultLocalHost = "ksign.localtest.me"
    /// Tried in order when the default is set: the first that resolves to
    /// this device on the current network is used.
    static let fallbackLocalHosts = [defaultLocalHost, "ksign.lvh.me", "127.0.0.1.sslip.io"]
    static let localHostNames = ["127.0.0.1.sslip.io", "localtest.me", "*.localtest.me", "lvh.me", "*.lvh.me", "localhost", LocalHostRecord.host]
    /// Hosts that earlier versions used; they are replaced by the default.
    static func migratedLocalHost(_ value: String) -> String {
        let host = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["", "127.0.0.1", "localhost", "127.0.0.1.sslip.io"].contains(host) ? defaultLocalHost : value
    }
    final class LoopbackHostCache: @unchecked Sendable {
        struct Key: Hashable {
            let hosts: [String]
            let proxied: Bool
        }
        private struct Entry {
            let host: String
            let resolvedAt: Date
        }
        private let lock = NSLock()
        private var entries: [Key: Entry] = [:]
        private var inFlight: [Key: Task<String?, Never>] = [:]
        private let ttl: TimeInterval

        init(ttl: TimeInterval = 30) { self.ttl = ttl }

        func freshHost(for key: Key, now: Date = Date()) -> String? {
            lock.lock(); defer { lock.unlock() }
            guard let entry = entries[key] else { return nil }
            if now.timeIntervalSince(entry.resolvedAt) < ttl { return entry.host }
            entries.removeValue(forKey: key)
            return nil
        }

        func store(_ host: String?, for key: Key, now: Date = Date()) {
            lock.lock(); defer { lock.unlock() }
            guard let host else { return }
            entries[key] = Entry(host: host, resolvedAt: now)
        }

        func invalidate() {
            lock.lock(); defer { lock.unlock() }
            entries.removeAll()
        }

        func existingTask(for key: Key) -> Task<String?, Never>? {
            lock.lock(); defer { lock.unlock() }
            return inFlight[key]
        }

        func setTask(_ task: Task<String?, Never>?, for key: Key) {
            lock.lock(); defer { lock.unlock() }
            inFlight[key] = task
        }
    }

    private static let loopbackHostCache: LoopbackHostCache = {
        let cache = LoopbackHostCache()
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { _ in
            cache.invalidate()
        }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { _ in cache.invalidate() }
        monitor.start(queue: DispatchQueue(label: "app.local.iPadn.loopback-path-monitor"))
        return cache
    }()

    static func invalidateLoopbackHostCache() {
        loopbackHostCache.invalidate()
    }

    /// The first of `hosts` (in order) that resolves to this device. The
    /// lookups run side by side and give up after `timeout`, so a network
    /// with broken DNS can't hold the install up. Uses a short-lived cache
    /// invalidated on foreground/network changes and deduplicates concurrent
    /// callers without caching negative results.
    static func firstLoopbackHost(_ hosts: [String], timeout: TimeInterval = 2, proxied: Bool? = nil) async -> String? {
        guard !hosts.isEmpty else { return nil }
        let isProxied = proxied ?? LocalHostRecord.proxyOrVPNActive
        let key = LoopbackHostCache.Key(hosts: hosts, proxied: isProxied)
        if let cached = loopbackHostCache.freshHost(for: key) {
            return cached
        }
        if let running = loopbackHostCache.existingTask(for: key) {
            return await running.value
        }
        let task = Task<String?, Never> {
            defer { loopbackHostCache.setTask(nil, for: key) }
            let resolved = await probeFirstLoopbackHost(hosts, timeout: timeout)
            loopbackHostCache.store(resolved, for: key)
            return resolved
        }
        loopbackHostCache.setTask(task, for: key)
        return await task.value
    }

    static func probeFirstLoopbackHost(_ hosts: [String], timeout: TimeInterval = 2) async -> String? {
        guard !hosts.isEmpty else { return nil }
        final class Race: @unchecked Sendable {
            private let lock = NSLock()
            private var answers: [Bool?]
            private var continuation: CheckedContinuation<String?, Never>?
            private var cancelled = false
            private let hosts: [String]
            init(_ hosts: [String], _ continuation: CheckedContinuation<String?, Never>) {
                self.hosts = hosts; answers = Array(repeating: nil, count: hosts.count); self.continuation = continuation
            }
            var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
            func record(_ index: Int, loopback: Bool) {
                lock.lock(); answers[index] = loopback
                // Decided once every host before the first loopback one has answered.
                let decided = answers.firstIndex { $0 != false }
                if decided == nil { finishLocked(nil) }
                else if let decided, answers[decided] == true { finishLocked(hosts[decided]) }
                lock.unlock()
            }
            func timeOut() {
                lock.lock(); finishLocked(answers.firstIndex { $0 == true }.map { hosts[$0] }); lock.unlock()
            }
            func cancel() {
                lock.lock(); cancelled = true; finishLocked(nil); lock.unlock()
            }
            private func finishLocked(_ host: String?) { continuation?.resume(returning: host); continuation = nil }
        }
        final class Holder: @unchecked Sendable {
            private let lock = NSLock()
            private var race: Race?
            private var cancelled = false
            func set(_ race: Race) {
                lock.lock(); self.race = race; let wasCancelled = cancelled; lock.unlock()
                if wasCancelled { race.cancel() }
            }
            func cancel() {
                lock.lock(); cancelled = true; let target = race; lock.unlock()
                target?.cancel()
            }
        }
        let holder = Holder()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let active = Race(hosts, continuation)
                holder.set(active)
                for (index, host) in hosts.enumerated() {
                    DispatchQueue.global(qos: .userInitiated).async {
                        if active.isCancelled { return }
                        let addresses = ManifestBuilder.addresses(of: host)
                        InstallLog.shared.add("\(host) resolves to \(addresses.isEmpty ? "nothing" : addresses.joined(separator: ", "))")
                        active.record(index, loopback: addresses.contains { $0.hasPrefix("127.") })
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { active.timeOut() }
            }
        } onCancel: {
            holder.cancel()
        }
    }
    /// Numeric addresses the system resolves `host` to.
    static func addresses(of host: String) -> [String] {
        var hints = addrinfo(); hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else { return [] }
        defer { freeaddrinfo(first) }
        var addresses: [String] = []
        for info in sequence(first: first, next: { $0.pointee.ai_next }) {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                addresses.append(String(cString: buffer))
            }
        }
        return addresses
    }
    static func localHost(_ value: String) throws -> String {
        let host = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty, host.utf8.count <= 253, !host.contains(".."),
              host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }),
              !host.hasPrefix("-"), !host.hasSuffix("-") else {
            throw ToolError.message(String.localized("请填写有效的服务器地址"))
        }
        return host
    }
    static func manifest(name: String, bundleID: String, version: String, packageURL: URL, images: (small: URL, large: URL)? = nil) throws -> Data {
        guard !bundleID.isEmpty, !version.isEmpty, packageURL.scheme == "https",
              packageURL.host != nil, packageURL.user == nil, packageURL.password == nil else {
            throw ToolError.message(String.localized("无法生成安装链接"))
        }
        var assets = [["kind": "software-package", "url": packageURL.absoluteString]]
        if let images {
            assets.append(["kind": "display-image", "url": images.small.absoluteString])
            assets.append(["kind": "full-size-image", "url": images.large.absoluteString])
        }
        return try PropertyListSerialization.data(fromPropertyList: ["items": [[
            "assets": assets,
            // ManifestURL is an enterprise/web-distribution transport. Keep its
            // documented metadata faithful to the package; private App Store
            // metadata keys here are ignored and cannot change the install source.
            "metadata": ["bundle-identifier": bundleID, "bundle-version": version,
                         "kind": "software", "title": name]
        ]]], format: .xml, options: 0)
    }

    /// Opens the install link as soon as Safari loads it, with a button in
    /// case Safari asks first.
    static func browserPage(installURL: URL, name: String) -> String {
        func escape(_ value: String) -> String {
            value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }
        let link = escape(installURL.absoluteString), title = escape(name)
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        return """
        <!doctype html><html lang="\(language)"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="refresh" content="0;url=\(link)"><title>\(escape(String.localized("安装 \(title)")))</title>
        <style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;font-family:-apple-system,system-ui;background:#f2f2f7;color:#000}
        main{text-align:center;padding:24px;max-width:420px}p{color:#6e6e73;line-height:1.5}
        a{display:inline-block;margin-top:12px;padding:12px 40px;border-radius:999px;background:#007aff;color:#fff;font-weight:600;text-decoration:none}
        @media(prefers-color-scheme:dark){body{background:#000;color:#fff}p{color:#98989d}}</style></head>
        <body><main><h2>\(title)</h2><p>\(escape(String.localized("如果没有出现安装提示，请点按下方按钮。确认安装后请回到 Ksign，等待安装完成。")))</p>
        <a href="\(link)">\(escape(String.localized("安装")))</a></main></body></html>
        """
    }

    /// RFC 3986 unreserved characters only (ASCII), so '&', '=' and non-ASCII
    /// text survive being nested inside another URL's query.
    private static let strictQuery = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func externalInstallURL(name: String, bundleID: String, version: String, packageURL: URL, manifestBase: String = InstallServer.effectiveBase) throws -> URL {
        guard !bundleID.isEmpty, !version.isEmpty else {
            throw ToolError.message(String.localized("安装包信息不完整，无法安装"))
        }
        guard let scheme = packageURL.scheme, ["http", "https"].contains(scheme),
              packageURL.host != nil, packageURL.user == nil, packageURL.password == nil else {
            throw ToolError.message(String.localized("无法生成安装链接"))
        }
        func encode(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: strictQuery) ?? "" }
        let query = [("bundleid", bundleID), ("name", name.isEmpty ? bundleID : name),
                     ("version", version), ("fetchurl", packageURL.absoluteString)]
            .map { "\($0.0)=\(encode($0.1))" }.joined(separator: "&")
        guard let manifest = URL(string: manifestBase + "/genPlist?" + query),
              let url = URL(string: "itms-services://?action=download-manifest&url=" + encode(manifest.absoluteString)) else {
            throw ToolError.message(String.localized("无法生成安装链接"))
        }
        return url
    }

    static func systemURL(manifestURL: URL) throws -> URL {
        guard manifestURL.scheme == "https", manifestURL.host != nil, manifestURL.user == nil, manifestURL.password == nil else {
            throw ToolError.message(String.localized("清单服务地址需以 https 开头"))
        }
        var installer = URLComponents()
        installer.scheme = "itms-services"; installer.host = ""
        installer.queryItems = [URLQueryItem(name: "action", value: "download-manifest"), URLQueryItem(name: "url", value: manifestURL.absoluteString)]
        guard let url = installer.url else { throw ToolError.message(String.localized("无法生成安装链接")) }
        return url
    }

    static func installURL(name: String, bundleID: String, version: String, filename: String, plistServer: String) throws -> URL {
        guard !bundleID.isEmpty, !version.isEmpty else {
            throw ToolError.message(String.localized("安装包信息不完整，无法安装"))
        }
        guard let remote = URLComponents(string: plistServer.trimmingCharacters(in: .whitespacesAndNewlines)),
              remote.scheme == "https", remote.host != nil, remote.user == nil, remote.password == nil, remote.query == nil, remote.fragment == nil else {
            throw ToolError.message(String.localized("请先在安装方式中填写清单服务地址"))
        }
        var metadata = URLComponents()
        metadata.queryItems = [
            URLQueryItem(name: "name", value: name), URLQueryItem(name: "bundleId", value: bundleID),
            URLQueryItem(name: "displayVersion", value: version), URLQueryItem(name: "fileName", value: filename)
        ]
        // Preserve the original service contract: the entire metadata query is URL-encoded once.
        let query = metadata.percentEncodedQuery ?? ""
        var allowed = CharacterSet.urlQueryAllowed; allowed.remove(charactersIn: "&=?+#%")
        let wrapped = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let manifest = (remote.string ?? plistServer) + "?" + wrapped
        var installer = URLComponents()
        installer.scheme = "itms-services"
        installer.host = ""
        installer.queryItems = [URLQueryItem(name: "action", value: "download-manifest"), URLQueryItem(name: "url", value: manifest)]
        guard let url = installer.url else { throw ToolError.message(String.localized("无法生成安装链接")) }
        return url
    }

}