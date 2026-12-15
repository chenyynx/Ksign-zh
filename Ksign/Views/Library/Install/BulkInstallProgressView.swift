//
//  BulkInstallProgressView.swift
//  Ksign
//
//  Created by Nagata Asami on 27/1/26.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

struct BulkInstallProgressView: View {
    var app: AppInfoPresentable
    @StateObject var viewModel: InstallerStatusViewModel

    @State private var progressTask: Task<Void, Never>?
    /// 安装结束后要删掉的临时工作目录
    @State private var _archiveWorkDirectory: URL?

    init(app: AppInfoPresentable) {
        self.app = app
        let viewModel = InstallerStatusViewModel(isIdevice: InstallSettings.kind == .native)
        self._viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack {
            InstallProgressView(app: app, viewModel: viewModel)
        }
        .onReceive(viewModel.$status) { newStatus in
            if case .installing = newStatus {
                if progressTask == nil, let bundleID = app.identifier {
                    progressTask = startInstallProgressPolling(
                        bundleID: bundleID,
                        viewModel: viewModel
                    )
                }
            }

            switch newStatus {
            case .completed, .broken(_):
                progressTask?.cancel()
                progressTask = nil
                BackgroundAudioManager.shared.stop()
                if let directory = _archiveWorkDirectory {
                    try? FileManager.default.removeItem(at: directory)
                    _archiveWorkDirectory = nil
                }
            default:
                break
            }
        }
        .onAppear(perform: _install)
        .onAppear {
            BackgroundAudioManager.shared.start()
        }
        .onDisappear {
            progressTask?.cancel()
            progressTask = nil
            BackgroundAudioManager.shared.stop()
        }
    }

    private func _install() {
        Task.detached {
            let handler = await ArchiveHandler(app: app, viewModel: viewModel)
            do {
                try await handler.move()

                let packageUrl = try await handler.archive()
                let workDirectory = handler.workDirectory
                await MainActor.run { _archiveWorkDirectory = workDirectory }

                let kind = InstallSettings.kind
                let name = app.name ?? ""
                let bundleID = app.identifier ?? ""
                let version = app.version ?? ""

                if kind == .native {
                    await MainActor.run { viewModel.status = .sendingManifest }
                    _ = try await NativeInstaller.install(package: packageUrl, bundleID: bundleID) { phase in
                        Task { @MainActor in
                            switch phase {
                            case .connecting:
                                viewModel.status = .sendingManifest
                            case .uploading(let fraction):
                                viewModel.uploadProgress = fraction
                            case .installing(let fraction):
                                viewModel.installProgress = fraction
                            }
                        }
                    }
                    handler.clean()
                    await MainActor.run {
                        viewModel.installProgress = 1
                        viewModel.status = .completed(.success(()))
                    }
                    return
                }

                await MainActor.run { viewModel.status = .sendingManifest }
                let url: URL
                switch kind {
                case .automatic:
                    url = try await InstallationService.shared.automaticInstallURL(name: name, bundleID: bundleID, version: version, file: packageUrl)
                case .localCertificate:
                    url = try await InstallationService.shared.localInstallURL(name: name, bundleID: bundleID, version: version, file: packageUrl)
                case .proxy:
                    url = try await InstallationService.shared.proxyInstallURL(name: name, bundleID: bundleID, version: version, file: packageUrl, plistServer: InstallSettings.proxyManifestServer)
                case .native:
                    throw ToolError.message("unreachable")
                }

                let opened = await UIApplication.shared.open(url)
                if !opened {
                    throw ToolError.message(String.localized("无法打开安装链接。"))
                }
                await MainActor.run { viewModel.status = .installing }
            } catch {
                handler.clean()
                await MainActor.run {
                    viewModel.status = .broken(error)
                    HeartbeatManager.shared.start(true)
                }
            }
        }
    }

    private func startInstallProgressPolling(
        bundleID: String,
        viewModel: InstallerStatusViewModel
    ) -> Task<Void, Never> {
        Task.detached(priority: .background) {
            var hasStarted = false

            while !Task.isCancelled {
                let rawProgress = await UIApplication.installProgress(for: bundleID) ?? 0.0

                if rawProgress > 0 {
                    hasStarted = true
                }

                let progress = await hasStarted
                    ? _normalizeInstallProgress(rawProgress)
                    : 0.0

                Logger.misc.info("Install progress for \(bundleID): \(progress) - \(rawProgress) - \(viewModel.installProgress)")

                await MainActor.run {
                    viewModel.installProgress = progress
                }

                if hasStarted && rawProgress == 0 {
                    await MainActor.run {
                        viewModel.installProgress = 1.0
                        viewModel.status = .completed(.success(()))
                    }
                    break
                }

                try? await Task.sleep(nanoseconds: 1_000_000) // 1 ms
            }
        }
    }

    private func _normalizeInstallProgress(_ rawProgress: Double) -> Double {
        min(1.0, max(0.0, (rawProgress - 0.6) / 0.3))
    }
}
