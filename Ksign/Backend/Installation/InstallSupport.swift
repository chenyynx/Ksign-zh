//
//  InstallSupport.swift
//  Ksign
//
//  安装方式的共享定义：错误类型、四种安装方式、设置存取（含旧设置迁移）。
//

import Foundation
import NimbleExtensions

enum ToolError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let message):
            return message
        }
    }
}

enum InstallMethodKind: String, CaseIterable, Identifiable {
    case automatic
    case native
    case localCertificate
    case proxy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return String.localized("一键安装")
        case .native: return String.localized("原生安装")
        case .localCertificate: return String.localized("本机证书")
        case .proxy: return String.localized("代理服务")
        }
    }

    var icon: String {
        switch self {
        case .automatic: return "sparkles"
        case .native: return "cpu"
        case .localCertificate: return "checkmark.seal"
        case .proxy: return "network"
        }
    }
}

enum InstallSettings {
    private static let kindKey = "Feather.installKind"
    private static let proxyManifestKey = "Feather.proxyManifestServer"

    /// 当前安装方式。旧版本只有 installationMethod（0 Server / 1 idevice）+ serverMethod（0 完全本地 / 1 半本地），
    /// 没写过新 key 时按旧值迁移。
    static var kind: InstallMethodKind {
        get {
            if let raw = UserDefaults.standard.string(forKey: kindKey),
               let value = InstallMethodKind(rawValue: raw) {
                return value
            }
            let legacyMethod = UserDefaults.standard.object(forKey: "Feather.installationMethod") as? Int ?? 0
            if legacyMethod == 1 { return .native }
            let legacyServer = UserDefaults.standard.object(forKey: "Feather.serverMethod") as? Int ?? 1
            return legacyServer == 0 ? .localCertificate : .automatic
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: kindKey)
            // 同步旧 key，兼容仍读旧值的旧代码路径
            UserDefaults.standard.set(newValue == .native ? 1 : 0, forKey: "Feather.installationMethod")
            switch newValue {
            case .automatic: UserDefaults.standard.set(1, forKey: "Feather.serverMethod")
            case .localCertificate: UserDefaults.standard.set(0, forKey: "Feather.serverMethod")
            default: break
            }
        }
    }

    /// 代理服务模式下的自定义清单服务地址
    static var proxyManifestServer: String {
        get { UserDefaults.standard.string(forKey: proxyManifestKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: proxyManifestKey) }
    }
}
