//
//  RhythmWaveView.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import SwiftUI
import CoreData

/// 使用 Core Data 节律段数据绘制的“呼吸感”波形背景。
/// - 仅使用 Path + 贝塞尔曲线
/// - 不显示文字和坐标
/// - 低对比度，作为 UI 的背景而不是主角
struct RhythmWaveView: View {

    /// 输入的节律段（建议已按时间排序；若未排序，本视图内部会再排序一次）
    let segments: [RhythmSegmentEntity]

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let midY = size.height * 0.5

            if let points = makePoints(in: size), points.count > 1 {
                ZStack {
                    // 填充区域（柔和的“雾状呼吸”)
                    waveFillPath(points: points, midY: midY)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.blue.opacity(0.22),
                                    Color.purple.opacity(0.16)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .blur(radius: 4)

                    // 轮廓线（低对比度）
                    waveStrokePath(points: points)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.blue.opacity(0.35),
                                    Color.purple.opacity(0.25)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                        )
                        .blur(radius: 0.5)
                }
                .frame(width: size.width, height: size.height, alignment: .center)
            }
        }
        .drawingGroup() // 减少多次重绘开销
        .allowsHitTesting(false) // 完全不拦截交互，做真正的“背景”
    }

    // MARK: - Path builders

    /// 构建填充波形区域（闭合 Path）
    private func waveFillPath(points: [CGPoint], midY: CGFloat) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }

        // 从左下开始
        path.move(to: CGPoint(x: first.x, y: midY))
        // 上升到第一个点
        path.addLine(to: first)

        var previous = first
        for point in points.dropFirst() {
            let midX = (previous.x + point.x) / 2
            let cp1 = CGPoint(x: midX, y: previous.y)
            let cp2 = CGPoint(x: midX, y: point.y)
            path.addCurve(to: point, control1: cp1, control2: cp2)
            previous = point
        }

        // 落回基线并闭合
        path.addLine(to: CGPoint(x: last.x, y: midY))
        path.addLine(to: CGPoint(x: first.x, y: midY))
        path.closeSubpath()

        return path
    }

    /// 构建轮廓线（不闭合）
    private func waveStrokePath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }

        path.move(to: first)

        var previous = first
        for point in points.dropFirst() {
            let midX = (previous.x + point.x) / 2
            let cp1 = CGPoint(x: midX, y: previous.y)
            let cp2 = CGPoint(x: midX, y: point.y)
            path.addCurve(to: point, control1: cp1, control2: cp2)
            previous = point
        }

        return path
    }

    // MARK: - Data → Points

    /// 根据节律段生成用于绘制的点集。
    /// - X 轴：按时间线分布
    /// - Y 轴：根据 intensity / state 生成平滑起伏（看起来像“呼吸”，不是统计图表）
    private func makePoints(in size: CGSize) -> [CGPoint]? {
        // 筛掉没有有效时间的段
        let validSegments = segments.compactMap { segment -> (start: Date, end: Date, intensity: Double)? in
            guard
                let start = segment.start,
                let end = segment.end,
                end > start
            else { return nil }

            // 强度：如果没有设置或为 0，则根据 state 给一个默认基准
            let baseIntensity: Double
            if segment.intensity > 0 {
                baseIntensity = Double(segment.intensity)
            } else {
                let state = segment.state ?? ""
                if state.lowercased().contains("active") {
                    baseIntensity = 0.8
                } else {
                    baseIntensity = 0.4
                }
            }

            return (start, end, baseIntensity)
        }

        guard !validSegments.isEmpty else { return nil }

        // 按起始时间排序
        let sorted = validSegments.sorted { $0.start < $1.start }

        guard let globalStart = sorted.first?.start,
              let globalEnd = sorted.map(\.end).max(),
              globalEnd > globalStart
        else { return nil }

        let totalInterval = globalEnd.timeIntervalSince(globalStart)
        let width = size.width
        let height = size.height
        let midY = height * 0.5
        let amplitude = height * 0.35 // 波形高度，占视图高度的一部分

        // 取每个段的“中心时间点”映射成一个采样点
        let points: [CGPoint] = sorted.map { segment in
            let centerTime = segment.start.addingTimeInterval(segment.end.timeIntervalSince(segment.start) / 2.0)
            let t = centerTime.timeIntervalSince(globalStart) / totalInterval
            let clampedT = max(0.0, min(1.0, t))

            let x = width * clampedT

            // intensity 0~1 → -1~1，再映射到上下波动
            let normalized = max(0.0, min(1.0, segment.intensity))
            let yOffset = (normalized * 2.0 - 1.0) * Double(amplitude) * 0.6
            let y = midY - CGFloat(yOffset)

            return CGPoint(x: x, y: y)
        }

        // 边缘加一点点缓冲，使曲线更柔和
        if points.count >= 2 {
            var extended = [CGPoint]()
            let first = points[0]
            let second = points[1]
            let last = points[points.count - 1]
            let preFirst = CGPoint(
                x: max(0, first.x - (second.x - first.x)),
                y: first.y
            )
            let postLast = CGPoint(
                x: min(width, last.x + (last.x - first.x) * 0.05),
                y: last.y
            )

            extended.append(preFirst)
            extended.append(contentsOf: points)
            extended.append(postLast)
            return extended
        } else {
            return points
        }
    }
}

// MARK: - Preview

#Preview {
    // 构造几个假的 RhythmSegmentEntity 供预览使用
    struct PreviewContainer: View {
        @State private var segments: [RhythmSegmentEntity] = []

        let context: NSManagedObjectContext

        init() {
            let controller = PersistenceController.preview
            context = controller.viewContext

            let calendar = Calendar(identifier: .gregorian)
            let now = Date()
            let baseStart = calendar.date(byAdding: .hour, value: -6, to: now) ?? now

            func makeSegment(offsetMinutes: Int, durationMinutes: Int, state: String, intensity: Double) {
                let segment = RhythmSegmentEntity(context: context)
                segment.start = calendar.date(byAdding: .minute, value: offsetMinutes, to: baseStart)
                segment.end = calendar.date(byAdding: .minute, value: offsetMinutes + durationMinutes, to: baseStart)
                segment.state = state
                segment.intensity = intensity
            }

            makeSegment(offsetMinutes: 0, durationMinutes: 30, state: "rest", intensity: 0.3)
            makeSegment(offsetMinutes: 30, durationMinutes: 45, state: "active", intensity: 0.9)
            makeSegment(offsetMinutes: 80, durationMinutes: 40, state: "active", intensity: 0.7)
            makeSegment(offsetMinutes: 130, durationMinutes: 60, state: "rest", intensity: 0.4)

            try? context.save()
            let request: NSFetchRequest<RhythmSegmentEntity> = RhythmSegmentEntity.fetchRequest()
            request.sortDescriptors = [NSSortDescriptor(key: "start", ascending: true)]
            segments = (try? context.fetch(request)) ?? []
        }

        var body: some View {
            ZStack {
                Color.black.opacity(0.9).ignoresSafeArea()
                RhythmWaveView(segments: segments)
                    .frame(height: 160)
                    .padding()
            }
        }
    }

    return PreviewContainer()
}
