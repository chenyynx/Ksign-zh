//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss

	// Sharing
	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false

	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel
	@State var isSharing: Bool

	@State private var _isWebviewPresenting = false
	@State private var _webPageURL: URL?
	@State private var progressTask: Task<Void, Never>?
	/// 安装/导出结束后要删掉的临时工作目录
	@State private var _archiveWorkDirectory: URL?
	@State private var _errorMessage: String?

	init(app: AppInfoPresentable, isSharing: Bool = false) {
		self.app = app
		self.isSharing = isSharing
		let viewModel = InstallerStatusViewModel(isIdevice: InstallSettings.kind == .native)
		self._viewModel = StateObject(wrappedValue: viewModel)
	}

	// MARK: Body
	var body: some View {
		ZStack {
			InstallProgressView(app: app, viewModel: viewModel)
			_status()
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
		.sheet(isPresented: $_isWebviewPresenting) {
			if let url = _webPageURL {
				SafariRepresentableView(url: url).ignoresSafeArea()
			}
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
				// 安装结束（成功或失败）后，本地安装服务器不再读包，清掉临时目录。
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
		.alert("安装", isPresented: Binding(
			get: { _errorMessage != nil },
			set: { if !$0 { _errorMessage = nil } }
		)) {
			Button("好", role: .cancel) {}
		} message: {
			Text(_errorMessage ?? "")
		}
	}

	@ViewBuilder
	private func _status() -> some View {
		Label(viewModel.statusLabel, systemImage: viewModel.statusImage)
			.padding()
			.labelStyle(.titleAndIcon)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
			.animation(.easeInOut(duration: 0.2), value: viewModel.statusImage)
	}

	private func _install() {
		Task.detached {
			let handler = await ArchiveHandler(app: app, viewModel: viewModel)
			do {
				try await handler.move()

				let packageUrl = try await handler.archive()
				let workDirectory = handler.workDirectory
				await MainActor.run { _archiveWorkDirectory = workDirectory }

				if await isSharing {
					let package = try await handler.moveToArchive(packageUrl, shouldOpen: !_useShareSheet)
					handler.clean()

					if await !_useShareSheet {
						await MainActor.run { dismiss() }
					} else if let package {
						await MainActor.run {
							dismiss()
							UIActivityViewController.show(activityItems: [package])
						}
					}
					return
				}

				let kind = InstallSettings.kind
				let name = app.name ?? ""
				let bundleID = app.identifier ?? ""
				let version = app.version ?? ""

				if kind == .native {
					await MainActor.run { viewModel.status = .sendingManifest }
					let outcome = try await NativeInstaller.install(package: packageUrl, bundleID: bundleID) { phase in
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
					_ = outcome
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
					// 不弹安装提示时，用本机 Safari 页面兜底
					if let page = try? await InstallationService.shared.browserPage(installURL: url, name: name.isEmpty ? bundleID : name) {
						await MainActor.run {
							_webPageURL = page
							_isWebviewPresenting = true
						}
					} else {
						throw ToolError.message(String.localized("无法打开安装链接。"))
					}
				}
				await MainActor.run { viewModel.status = .installing }
			} catch {
				handler.clean()
				await MainActor.run {
					viewModel.status = .broken(error)
					_errorMessage = error.localizedDescription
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
