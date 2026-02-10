//
//  SpikeButton.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import SwiftUI
import CoreData

/// ⚡ 锚点按钮（存在标记，不是操作控件）
///
/// - 使用 Core Data context 创建 `SpikeEventEntity`
/// - 自动记录当前节律状态（从最近的 `RhythmSegmentEntity.state` 推断）
/// - 无弹窗、无提示，仅有轻微的缩放动画
/// - UI 符号化，低存在感
struct SpikeButton: View {

    @Environment(\.managedObjectContext) private var context

    /// 轻微缩放动画状态
    @State private var isPressed: Bool = false

    var body: some View {
        ZStack {
            // 触摸区域（透明，仅用于扩大可点范围）
            Circle()
                .fill(Color.clear)
                .frame(width: 44, height: 44)

            // ⚡ 符号本体
            Image(systemName: "bolt.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color.yellow.opacity(0.7))
                .shadow(color: Color.yellow.opacity(0.25), radius: 6, x: 0, y: 0)
                .scaleEffect(isPressed ? 0.85 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isPressed)
        }
        .contentShape(Circle())       // 点击区域为圆形
        .onTapGesture {
            // 先触发一次轻微缩放动画
            isPressed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                isPressed = false
            }

            recordSpike()
        }
        .allowsHitTesting(true)
        .accessibilityHidden(true)    // 作为背景标记，不打扰无障碍焦点
    }

    // MARK: - Core Data: 记录 SpikeEvent

    /// 创建一个新的 SpikeEventEntity，并尝试保存到 Core Data。
    private func recordSpike() {
        let timestamp = Date()
        let rhythmState = currentRhythmState(at: timestamp) ?? "unknown"

        context.perform {
            let spike = SpikeEventEntity(context: context)
            spike.time = timestamp
            spike.rhythmState = rhythmState
            spike.preContextSummary = ""        // 保持空字符串，由上层按需填充
            spike.audioPath = nil               // 可选字段，此处不使用

            do {
                if context.hasChanges {
                    try context.save()
                }
            } catch {
                // 无提示、无弹窗：仅在 Debug 场景下记录
                #if DEBUG
                print("Failed to save SpikeEventEntity: \(error)")
                #endif
            }
        }
    }

    /// 根据当前时间，从 Core Data 中推断“当前节律状态”。
    ///
    /// - 策略：取最近一条 `RhythmSegmentEntity` 的 `state` 作为当前状态。
    ///   这样不需要额外依赖 RhythmEngine 或 SensorManager，保持模块简单。
    private func currentRhythmState(at date: Date) -> String? {
        var result: String?

        context.performAndWait {
            let request: NSFetchRequest<RhythmSegmentEntity> = RhythmSegmentEntity.fetchRequest()
            // 最近的在前
            request.sortDescriptors = [
                NSSortDescriptor(keyPath: \RhythmSegmentEntity.start, ascending: false)
            ]
            // 仅需要一条
            request.fetchLimit = 1

            // 如果你希望严格要求“覆盖当前时间”的段，可以加上 end >= now 的条件；
            // 这里为了稳健，仅按 start <= now 过滤最近状态。
            request.predicate = NSPredicate(format: "start <= %@", date as NSDate)

            if let segment = try? context.fetch(request).first {
                if let state = segment.state, !state.isEmpty {
                    result = state
                }
            }
        }

        return result
    }
}

// MARK: - Preview

#Preview {
    struct PreviewContainer: View {
        let context: NSManagedObjectContext

        init() {
            let controller = PersistenceController.preview
            context = controller.viewContext

            // 构造一点简单的节律段，方便 currentRhythmState 推断
            let calendar = Calendar(identifier: .gregorian)
            let now = Date()
            let start = calendar.date(byAdding: .minute, value: -30, to: now) ?? now

            let segment = RhythmSegmentEntity(context: context)
            segment.start = start
            segment.end = now
            segment.state = "active"
            segment.intensity = 0.8

            try? context.save()
        }

        var body: some View {
            ZStack {
                Color.black.opacity(0.95).ignoresSafeArea()
                SpikeButton()
                    .environment(\.managedObjectContext, context)
            }
        }
    }

    return PreviewContainer()
}
