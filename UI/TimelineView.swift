//
//  TimelineView.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import SwiftUI
import CoreData

/// 主时间线视图（Core Data + SwiftUI）
/// - 深色背景
/// - 上方为节律波形（RhythmWaveView）
/// - 下方只显示若干 ⚡ 锚点（无文字、无坐标）
/// - 极简、低存在感
struct TimelineView: View {

    @Environment(\.managedObjectContext) private var context

    /// 只查询“今天”的 RhythmSegmentEntity
    @FetchRequest private var todaySegments: FetchedResults<RhythmSegmentEntity>

    init(calendar: Calendar = .current) {
        let now = Date()
        let startOfDay = calendar.startOfDay(for: now)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? now

        let predicate = NSPredicate(
            format: "start >= %@ AND start < %@",
            startOfDay as NSDate,
            endOfDay as NSDate
        )

        _todaySegments = FetchRequest<RhythmSegmentEntity>(
            sortDescriptors: [
                NSSortDescriptor(keyPath: \RhythmSegmentEntity.start, ascending: true)
            ],
            predicate: predicate,
            animation: .easeInOut
        )
    }

    var body: some View {
        ZStack {
            // 深色背景
            Color.black.opacity(0.95)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                // 上方：节律波形
                RhythmWaveView(segments: Array(todaySegments))
                    .frame(height: 140)

                // 下方：极简 ⚡ 锚点时间线
                anchorStrip(segments: Array(todaySegments))
                    .frame(height: 28)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .drawingGroup()
    }

    // MARK: - Anchor strip

    @ViewBuilder
    private func anchorStrip(segments: [RhythmSegmentEntity]) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            let baselineY = size.height * 0.5
            let anchors = anchorPositions(for: segments, width: size.width)

            ZStack {
                // 基线：非常低对比度
                Path { path in
                    path.move(to: CGPoint(x: 0, y: baselineY))
                    path.addLine(to: CGPoint(x: size.width, y: baselineY))
                }
                .stroke(Color.white.opacity(0.08), lineWidth: 1)

                // ⚡ 锚点：只显示符号，低存在感
                ForEach(Array(anchors.enumerated()), id: \.offset) { _, x in
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color.yellow.opacity(0.55))
                        .shadow(color: Color.yellow.opacity(0.25), radius: 4, x: 0, y: 0)
                        .position(x: x, y: baselineY)
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// 根据今天的节律段计算 ⚡ 锚点的横向位置
    /// - 仅使用时间信息映射到 [0, width]，不显示具体刻度
    private func anchorPositions(for segments: [RhythmSegmentEntity], width: CGFloat) -> [CGFloat] {
        let valid = segments.compactMap { segment -> (start: Date, end: Date)? in
            guard let start = segment.start, let end = segment.end, end > start else { return nil }
            return (start, end)
        }

        guard !valid.isEmpty,
              let globalStart = valid.first?.start,
              let globalEnd = valid.map(\.end).max(),
              globalEnd > globalStart
        else {
            return []
        }

        let totalInterval = globalEnd.timeIntervalSince(globalStart)

        // 取每个段的中心时间作为一个潜在锚点位置
        var xs: [CGFloat] = valid.map { segment in
            let center = segment.start.addingTimeInterval(segment.end.timeIntervalSince(segment.start) / 2.0)
            let t = center.timeIntervalSince(globalStart) / totalInterval
            let clampedT = max(0.0, min(1.0, t))
            return width * clampedT
        }

        // 根据视图宽度做一次“去重”，避免锚点太多重叠
        xs.sort()
        var compressed: [CGFloat] = []
        let minGap: CGFloat = max(8, width * 0.04) // 最小间距

        for x in xs {
            if let last = compressed.last {
                if abs(x - last) >= minGap {
                    compressed.append(x)
                }
            } else {
                compressed.append(x)
            }
        }

        return compressed
    }
}

// MARK: - Preview

#Preview {
    struct PreviewContainer: View {
        @State private var segments: [RhythmSegmentEntity] = []

        let context: NSManagedObjectContext

        init() {
            let controller = PersistenceController.preview
            context = controller.viewContext

            let calendar = Calendar(identifier: .gregorian)
            let now = Date()
            let startOfDay = calendar.startOfDay(for: now)

            func addSegment(offsetMinutes: Int, durationMinutes: Int, state: String, intensity: Double) {
                let segment = RhythmSegmentEntity(context: context)
                segment.start = calendar.date(byAdding: .minute, value: offsetMinutes, to: startOfDay)
                segment.end = calendar.date(byAdding: .minute, value: offsetMinutes + durationMinutes, to: startOfDay)
                segment.state = state
                segment.intensity = intensity
            }

            addSegment(offsetMinutes: 0, durationMinutes: 40, state: "rest", intensity: 0.3)
            addSegment(offsetMinutes: 50, durationMinutes: 60, state: "active", intensity: 0.9)
            addSegment(offsetMinutes: 130, durationMinutes: 45, state: "active", intensity: 0.7)
            addSegment(offsetMinutes: 190, durationMinutes: 80, state: "rest", intensity: 0.4)

            try? context.save()
            let request: NSFetchRequest<RhythmSegmentEntity> = RhythmSegmentEntity.fetchRequest()
            request.sortDescriptors = [NSSortDescriptor(key: "start", ascending: true)]
            segments = (try? context.fetch(request)) ?? []
        }

        var body: some View {
            TimelineView()
                .environment(\.managedObjectContext, context)
        }
    }

    return PreviewContainer()
}
