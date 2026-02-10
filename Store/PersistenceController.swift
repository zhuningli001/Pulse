//
//  PersistenceController.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import Foundation
import CoreData

/// Core Data 容器管理器。
/// - 使用 NSPersistentContainer 加载 `Pulse.xcdatamodeld`
/// - 提供 SwiftUI 友好的 `viewContext`
/// - iOS 16 可用
public struct PersistenceController {

    /// 生产环境单例
    public static let shared = PersistenceController()

    /// SwiftUI 预览 / 单元测试用的内存版容器
    public static let preview: PersistenceController = {
        let controller = PersistenceController(inMemory: true)
        // 如有需要，可以在这里预填一些示例数据
        return controller
    }()

    /// 底层 NSPersistentContainer
    public let container: NSPersistentContainer

    /// 方便给 SwiftUI 注入的主线程上下文
    /// - 典型用法：
    ///   `.environment(\.managedObjectContext, persistenceController.viewContext)`
    public var viewContext: NSManagedObjectContext {
        container.viewContext
    }

    // MARK: - Init

    /// - Parameter inMemory: 是否仅使用内存存储（用于预览 / 测试）
    public init(inMemory: Bool = false) {
        // 名称必须与 `Pulse.xcdatamodeld` 文件（去掉扩展名）一致
        container = NSPersistentContainer(name: "Pulse")

        if inMemory {
            // 使用内存存储，避免在磁盘上留下文件
            if let description = container.persistentStoreDescriptions.first {
                description.url = URL(fileURLWithPath: "/dev/null")
            }
        }

        container.loadPersistentStores { _, error in
            if let error = error as NSError? {
                // 对于应用初始化阶段的致命错误，直接崩溃以便尽早发现问题。
                // 你也可以根据需要改成更温和的错误上报。
                fatalError("Unresolved error \(error), \(error.userInfo)")
            }
        }

        configureContexts()
    }

    // MARK: - Private

    /// 配置主线程上下文的一些默认行为
    private func configureContexts() {
        let context = container.viewContext
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        context.automaticallyMergesChangesFromParent = true
        context.shouldDeleteInaccessibleFaults = true
    }

    // MARK: - Helpers

    /// 便捷保存方法（防御性调用，避免无变化时无效保存）
    @discardableResult
    public func saveIfNeeded() -> Bool {
        let context = container.viewContext
        guard context.hasChanges else { return false }

        do {
            try context.save()
            return true
        } catch {
            let nserror = error as NSError
            assertionFailure("Unresolved Core Data save error: \(nserror), \(nserror.userInfo)")
            return false
        }
    }
}
