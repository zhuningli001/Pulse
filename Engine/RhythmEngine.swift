//
//  RhythmEngine.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import Foundation
import CoreData
import Combine

/// 节律引擎（Core Data 版）
///
/// - 使用 Combine 订阅屏幕 / 应用活跃状态（Bool）
/// - 按时间轴累计为节律段 RhythmSegmentEntity
/// - 规则：
///   - 最小节律段 ≥ 2 分钟（不足则丢弃）
///   - 夜间（22:00–06:00）更偏向标记为 "rest"
///   - 同状态、间隔 < 5 分钟的段自动合并
///   - 不生成评分、不生成建议、不做文本总结
public final class RhythmEngine {

    // MARK: - Public

    /// 使用的 Core Data 上下文（建议是主线程 viewContext 或自己管理队列的 context）
    private let context: NSManagedObjectContext

    /// 依赖注入的当前时间提供者，方便单元测试
    private let now: () -> Date

    /// Combine 订阅存放处
    private var cancellables = Set<AnyCancellable>()

    /// 当前正在累计的节律段起点
    private var currentStart: Date?
    /// 当前正在累计的节律状态字符串（例如 "active" / "rest"）
    private var currentState: String?

    /// 节律段最小持续时长（秒）
    private let minimumSegmentDuration: TimeInterval = 2 * 60 // 2 分钟
    /// 合并同状态段的最大间隔（秒）
    private let mergeGapThreshold: TimeInterval = 5 * 60 // 5 分钟

    // MARK: - Init

    /// - Parameters:
    ///   - context: Core Data 的 NSManagedObjectContext
    ///   - screenStatePublisher: 屏幕 / 应用活跃状态流（true = 活跃 / 使用中，false = 非活跃）
    ///   - now: 当前时间提供者，默认使用 Date()
    public init(
        context: NSManagedObjectContext,
        screenStatePublisher: AnyPublisher<Bool, Never>,
        now: @escaping () -> Date = Date.init
    ) {
        self.context = context
        self.now = now

        subscribe(to: screenStatePublisher)
    }

    deinit {
        cancellables.forEach { $0.cancel() }
        cancellables.removeAll()
    }

    // MARK: - Public control

    /// 主动停止引擎并尝试关闭当前正在累积的节律段（适合在 App 终止前调用）。
    public func stop() {
        let end = now()
        closeCurrentSegmentIfNeeded(endingAt: end)
    }

    // MARK: - Private: Combine

    private func subscribe(to screenStatePublisher: AnyPublisher<Bool, Never>) {
        screenStatePublisher
            .removeDuplicates()
            .sink { [weak self] isActive in
                self?.handleScreenStateChange(isActive: isActive)
            }
            .store(in: &cancellables)
    }

    // MARK: - Private: State handling

    private func handleScreenStateChange(isActive: Bool) {
        let timestamp = now()
        let newState = classifyState(isActive: isActive, at: timestamp)

        guard let currentState = currentState,
              let currentStart = currentStart
        else {
            // 第一次收到状态，开始新的节律段
            self.currentState = newState
            self.currentStart = timestamp
            return
        }

        // 状态未变化，继续累计当前节律段
        guard newState != currentState else { return }

        // 状态发生变化：先尝试关闭之前的节律段，再开启新的
        closeSegment(
            start: currentStart,
            end: timestamp,
            state: currentState
        )

        self.currentState = newState
        self.currentStart = timestamp
    }

    /// 根据当前时间和活跃状态给出节律状态字符串。
    /// - 夜间（22:00–06:00）统一偏向标记为 "rest"
    private func classifyState(isActive: Bool, at date: Date) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let hour = calendar.component(.hour, from: date)

        let isNight = (hour >= 22 || hour < 6)

        if isNight {
            return "rest"
        } else {
            return isActive ? "active" : "rest"
        }
    }

    // MARK: - Private: Segment closing

    private func closeCurrentSegmentIfNeeded(endingAt end: Date) {
        guard let start = currentStart, let state = currentState else { return }
        closeSegment(start: start, end: end, state: state)
        currentStart = nil
        currentState = nil
    }

    /// 关闭一个节律段并写入 / 合并到 Core Data。
    private func closeSegment(start: Date, end: Date, state: String) {
        let duration = end.timeIntervalSince(start)

        // 规则：最小节律段 ≥ 2 分钟，否则丢弃
        guard duration >= minimumSegmentDuration else { return }

        context.perform { [weak self] in
            guard let self = self else { return }

            // 先查找最近一条节律段，用于“同状态、间隔 < 5 分钟自动合并”
            let fetchRequest: NSFetchRequest<RhythmSegmentEntity> = RhythmSegmentEntity.fetchRequest()
            fetchRequest.sortDescriptors = [NSSortDescriptor(key: "end", ascending: false)]
            fetchRequest.fetchLimit = 1

            let lastSegment = (try? self.context.fetch(fetchRequest))?.first

            if let last = lastSegment,
               let lastEnd = last.end,
               last.state == state
            {
                let gap = start.timeIntervalSince(lastEnd)

                if gap >= 0, gap < self.mergeGapThreshold {
                    // 间隔 < 5 分钟，视为同一节律段，直接延长 end
                    last.end = end
                    // 强调“存在但不打扰”，intensity 保持原值或做一个温和加权都可，
                    // 这里选择保持已有值，减少复杂度。
                    // last.intensity = self.intensity(for: state, from: last.start ?? start, to: end)

                    if self.context.hasChanges {
                        try? self.context.save()
                    }
                    return
                }
            }

            // 否则，新建一条节律段
            let segment = RhythmSegmentEntity(context: self.context)
            segment.start = start
            segment.end = end
            segment.state = state
            segment.intensity = self.intensity(for: state, from: start, to: end)

            if self.context.hasChanges {
                try? self.context.save()
            }
        }
    }

    /// 计算一个非常简化的强度值，用于后续分析。
    /// 不做“评分”，只做机械的强度占位：
    /// - active: 1.0
    /// - rest（白天）: 0.3
    /// - rest（夜间）: 0.1
    private func intensity(for state: String, from start: Date, to end: Date) -> Double {
        let calendar = Calendar(identifier: .gregorian)
        let hour = calendar.component(.hour, from: start)
        let isNight = (hour >= 22 || hour < 6)

        switch state {
        case "active":
            return 1.0
        default:
            return isNight ? 0.1 : 0.3
        }
    }
}
