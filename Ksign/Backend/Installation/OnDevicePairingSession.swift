//
//  OnDevicePairingSession.swift
//  Ksign
//
//  Ported from iPadn (github.com/mengangs/ipadn, GPL-2.0-or-later)
//  iPadn-iOS/iPadn/Services/OnDevicePairing.swift — simplified without
//  Live Activities: silent audio + background task keep the listener alive
//  while the user pairs from Settings.
//
//  iOS 27+ 在机配对：Ksign 假装成一台电脑，在 Bonjour 上广播
//  `_remotepairing-pairable-host._tcp`，用户在「设置 › 隐私与安全性 ›
//  开发者模式 › 与 Ksign 配对」里输入配对码，走完后得到同一份
//  RpPairingFile，不必再借助电脑。
//

import Foundation
import NimbleExtensions
import Combine
import AVFoundation
import UIKit

@MainActor
final class OnDevicePairingSession: ObservableObject {
    enum Phase: Equatable {
        case idle
        case waiting          // 等待用户在设置里选择 Ksign
        case connected        // 设备已连上，正在配对
        case code(String)     // 显示配对码
        case finished
        case failed(String)
    }

    static let serviceType = "_remotepairing-pairable-host._tcp."
    static let hostName = "Ksign"

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var code: String = ""

    private var service: NetService?
    private var pairTask: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private let keepAlive = PairingKeepAlive()

    var isActive: Bool {
        switch phase {
        case .waiting, .connected, .code: return true
        default: return false
        }
    }

    static func formattedCode(_ raw: String) -> String {
        let digits = raw.filter { $0.isNumber || $0.isLetter }
        guard digits.count > 3 else { return raw }
        let mid = digits.index(digits.startIndex, offsetBy: digits.count / 2)
        return "\(digits[..<mid]) \(digits[mid...])"
    }

    func start() {
        guard !isActive else { return }
        code = ""
        phase = .waiting
        keepAlive.start()
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Ksign pairing") { [weak self] in
                Task { @MainActor in self?.handleBackgroundExpiry() }
            }
        }
        pairTask = Task { [weak self] in
            do {
                let data = try await NativeInstaller.pair(name: Self.hostName) { [weak self] event in
                    Task { @MainActor in self?.handle(event) }
                }
                try NativeInstaller.importPairingFile(data)
                self?.finish(.finished)
            } catch is CancellationError {
                self?.finish(.idle)
            } catch {
                self?.finish(.failed(error.localizedDescription))
            }
        }
    }

    func cancel() {
        NativeInstaller.cancelPairing()
        pairTask?.cancel()
        finish(.idle)
    }

    func reset() {
        guard !isActive else { return }
        phase = .idle
        code = ""
    }

    private func handleBackgroundExpiry() {
        // 后台时间到期：停下来，等用户回来再重新开始。
        if isActive { cancel() }
        endBackgroundTask()
    }

    private func handle(_ event: NativeInstaller.PairingEvent) {
        guard isActive else { return }
        switch event {
        case .ready(let port, let identifier, let txt):
            advertise(port: port, identifier: identifier, txt: txt)
        case .connected:
            phase = .connected
        case .code(let value):
            code = value
            phase = .code(value)
        }
    }

    private func advertise(port: Int, identifier: String, txt: [String: String]) {
        let service = NetService(domain: "local.", type: Self.serviceType, name: identifier, port: Int32(port))
        service.includesPeerToPeer = true
        service.setTXTRecord(NetService.data(fromTXTRecord: txt.mapValues { Data($0.utf8) }))
        service.publish()
        self.service = service
        InstallLog.shared.add("pairable host advertised on port \(port)")
    }

    private func finish(_ newPhase: Phase) {
        pairTask = nil
        service?.stop()
        service = nil
        keepAlive.stop()
        endBackgroundTask()
        phase = newPhase
        if newPhase == .finished { code = "" }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

/// 配对时用户要切到「设置」，靠静音音频让 Ksign 留在后台继续监听。
private final class PairingKeepAlive {
    private let engine = AVAudioEngine()
    private var started = false

    func start() {
        guard !started else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            let silence = AVAudioSourceNode { _, _, _, audioBufferList -> OSStatus in
                let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
                for buffer in ablPointer {
                    memset(buffer.mData, 0, Int(buffer.mDataByteSize))
                }
                return noErr
            }
            engine.attach(silence)
            engine.connect(silence, to: engine.mainMixerNode, format: nil)
            try engine.start()
            started = true
        } catch {
            print("pairing keep alive failed:", error)
        }
    }

    func stop() {
        guard started else { return }
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false)
        started = false
    }
}
