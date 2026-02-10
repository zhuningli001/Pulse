//
//  SensorManager.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import Foundation
import Combine
import UIKit

/// 一个“存在但不打扰”的屏幕 / 前后台状态感知模块。
/// - 通过 NotificationCenter + Combine 被动监听应用生命周期变化
/// - 对外只暴露一个只读的 isActive（应用是否处于前台活跃状态）
/// - 不访问任何隐私 API，功耗极低，后台友好
public final class SensorManager: ObservableObject {

    /// 对外发布的活跃状态：
    /// - true: 应用在前台且处于 active 状态
    /// - false: 应用进入非 active / 后台 / 被遮挡状态
    @Published public private(set) var isActive: Bool

    /// 单例（可按需使用；如果你更偏好依赖注入，也可以不用这个 shared）
    public static let shared = SensorManager()

    private var cancellables = Set<AnyCancellable>()
    private let notificationCenter: NotificationCenter

    // MARK: - Init

    /// 可以注入自定义 NotificationCenter，便于单元测试
    public init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter

        // 初始化时，根据当前 applicationState 估算一个初始值
        if let app = UIApplication.sharedIfAvailable {
            self.isActive = (app.applicationState == .active)
        } else {
            // 理论上不会发生，仅作为安全兜底
            self.isActive = false
        }

        setupBindings()
    }

    deinit {
        cancellables.forEach { $0.cancel() }
        cancellables.removeAll()
    }

    // MARK: - Private

    private func setupBindings() {
        // 1. 应用变为 active
        let didBecomeActive = notificationCenter
            .publisher(for: UIApplication.didBecomeActiveNotification)
            .map { _ in true }

        // 2. 应用即将失去 active（来电话、弹系统弹窗等）
        let willResignActive = notificationCenter
            .publisher(for: UIApplication.willResignActiveNotification)
            .map { _ in false }

        // 3. 进入后台
        let didEnterBackground = notificationCenter
            .publisher(for: UIApplication.didEnterBackgroundNotification)
            .map { _ in false }

        // 4. 回到前台但还未 active（此时先不直接设为 true，交由 didBecomeActive 再置为 true）
        //   如果你希望“只要回到前台就认为 active”，也可以在这里 map { _ in true }
        let willEnterForeground = notificationCenter
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .map { _ in false }

        // 合并所有状态流，按时间顺序更新 isActive
        Publishers.MergeMany(
            didBecomeActive,
            willResignActive,
            didEnterBackground,
            willEnterForeground
        )
        .removeDuplicates()
        .receive(on: RunLoop.main)
        .sink { [weak self] newValue in
            self?.isActive = newValue
        }
        .store(in: &cancellables)
    }
}

// MARK: - 辅助：安全访问 UIApplication.shared

private extension UIApplication {
    /// 在大多数正常 iOS App 场景下都能拿到 shared；
    /// 在某些扩展 / 单元测试环境中为防止崩溃，这里做了一个可选封装。
    static var sharedIfAvailable: UIApplication? {
        guard
            let selector = NSSelectorFromString("sharedApplication"),
            self.responds(to: selector),
            let unmanaged = self.perform(selector),
            let application = unmanaged.takeUnretainedValue() as? UIApplication
        else {
            return nil
        }
        return application
    }
}
