//
//  VoiceRecorder.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import Foundation
import AVFoundation

/// 本地语音录制器
/// - 使用 AVAudioRecorder
/// - 录制 .m4a 到 Documents/voice/
/// - 完全本地，不转文字、不分析
final class VoiceRecorder: NSObject {

    enum State {
        case idle
        case preparing
        case recording(URL)   // 当前录制文件路径
        case stopped(URL)
        case failed(Error)
    }

    enum VoiceRecorderError: Error {
        case microphonePermissionDenied
        case microphonePermissionRestricted
        case cannotConfigureSession
        case cannotCreateRecorder
        case recordingAlreadyInProgress
        case notRecording
    }

    // MARK: - Public

    static let shared = VoiceRecorder()

    private(set) var state: State = .idle

    /// 当前正在录制的文件 URL（仅在 .recording 状态下有效）
    var currentFileURL: URL? {
        if case let .recording(url) = state {
            return url
        }
        return nil
    }

    // MARK: - Private

    private var recorder: AVAudioRecorder?
    private let session = AVAudioSession.sharedInstance()
    private let queue = DispatchQueue(label: "com.pulse.voicerecorder")

    // MARK: - Public API

    /// 请求权限并开始录制
    /// - Parameter completion: 回调是否成功开始录制以及错误信息
    func start(completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            guard case .idle = self.state else {
                completion(.failure(VoiceRecorderError.recordingAlreadyInProgress))
                return
            }

            self.state = .preparing

            self.requestMicrophonePermission { granted in
                guard granted else {
                    self.state = .failed(VoiceRecorderError.microphonePermissionDenied)
                    completion(.failure(VoiceRecorderError.microphonePermissionDenied))
                    return
                }

                do {
                    try self.configureAudioSession()
                    let fileURL = try self.prepareRecorderFileURL()
                    try self.createAndStartRecorder(at: fileURL)
                    self.state = .recording(fileURL)
                    completion(.success(fileURL))
                } catch {
                    self.state = .failed(error)
                    completion(.failure(error))
                }
            }
        }
    }

    /// 停止录制
    /// - Parameter completion: 回调最终录音文件 URL
    func stop(completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            guard case let .recording(url) = self.state else {
                completion(.failure(VoiceRecorderError.notRecording))
                return
            }

            self.recorder?.stop()
            self.recorder = nil

            do {
                try self.session.setActive(false, options: [.notifyOthersOnDeactivation])
            } catch {
                // 即使停用失败，也仍然返回录音文件
            }

            self.state = .stopped(url)
            completion(.success(url))
        }
    }

    /// 立即丢弃当前录音，不做任何保存逻辑（物理文件仍然存在，按需由上层清理）
    func cancel() {
        queue.async {
            self.recorder?.stop()
            self.recorder = nil
            self.state = .idle

            do {
                try self.session.setActive(false, options: [.notifyOthersOnDeactivation])
            } catch {
                // 忽略
            }
        }
    }

    // MARK: - Permissions & Session

    private func requestMicrophonePermission(completion: @escaping (Bool) -> Void) {
        switch session.recordPermission {
        case .undetermined:
            session.requestRecordPermission { granted in
                DispatchQueue.main.async {
                    completion(granted)
                }
            }
        case .denied:
            completion(false)
        case .granted:
            completion(true)
        @unknown default:
            completion(false)
        }
    }

    private func configureAudioSession() throws {
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.duckOthers])
            try session.setActive(true, options: [])
        } catch {
            throw VoiceRecorderError.cannotConfigureSession
        }
    }

    // MARK: - File & Recorder

    /// 创建 Documents/voice/ 目录并返回唯一文件 URL
    private func prepareRecorderFileURL() throws -> URL {
        let fileManager = FileManager.default

        let documentsURL = try fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        let voiceDirectory = documentsURL.appendingPathComponent("voice", isDirectory: true)

        if !fileManager.fileExists(atPath: voiceDirectory.path) {
            try fileManager.createDirectory(at: voiceDirectory, withIntermediateDirectories: true)
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let timestamp = formatter.string(from: Date())

        let fileName = "recording_\(timestamp).m4a"
        return voiceDirectory.appendingPathComponent(fileName)
    }

    private func createAndStartRecorder(at url: URL) throws {
        // m4a（AAC）配置
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = false
            recorder.prepareToRecord()
            guard recorder.record() else {
                throw VoiceRecorderError.cannotCreateRecorder
            }
            self.recorder = recorder
        } catch {
            throw VoiceRecorderError.cannotCreateRecorder
        }
    }
}

// MARK: - AVAudioRecorderDelegate

extension VoiceRecorder: AVAudioRecorderDelegate {
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        if let error = error {
            state = .failed(error)
        }
    }

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        // 若外层主动调用了 stop，状态会在 stop 中更新。
        // 这里仅在异常结束时进行兜底。
        guard !flag else { return }

        let url = recorder.url
        state = .stopped(url)
    }
}
