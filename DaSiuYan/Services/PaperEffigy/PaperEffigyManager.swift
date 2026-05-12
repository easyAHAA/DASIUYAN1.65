// PaperEffigyManager.swift
// 纸片人 CRUD + 默认命名 + 10 存档上限。
// 修复：create/delete 后在 MainActor 上用 withAnimation 更新 effigies，
// HomeView 通过 @EnvironmentObject 级联的 objectWillChange 立即刷新。

import Foundation
import UIKit
import SwiftUI

@MainActor
public final class PaperEffigyManager: ObservableObject {

    @Published public private(set) var effigies: [PaperEffigy] = []

    public var count: Int { effigies.count }
    public var canCreateMore: Bool { count < 10 }

    private let storage: StorageServicing

    public init(storage: StorageServicing) {
        self.storage = storage
        refresh()
    }

    // MARK: - 默认命名（Property 1）

    private static let chineseOrdinals: [String] = [
        "甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"
    ]

    public static func generateDefaultName(existingCount: Int) -> String {
        if existingCount < chineseOrdinals.count {
            return "小人" + chineseOrdinals[existingCount]
        }
        return "小人 \(existingCount + 1)"
    }

    public func refresh() {
        effigies = (try? storage.fetchAllEffigies()) ?? []
    }

    @discardableResult
    public func create(
        id: UUID = UUID(),
        name customName: String? = nil,
        note: String = "",
        image: UIImage?,
        paperDollMetaRelativePath: String? = nil
    ) throws -> PaperEffigy {
        guard canCreateMore else { throw StorageError.effigyCapReached }
        let finalName = (customName?.isEmpty == false ? customName! : Self.generateDefaultName(existingCount: count))
        let effigy = PaperEffigy(
            id: id,
            name: finalName,
            note: note,
            paperDollMetaRelativePath: paperDollMetaRelativePath
        )
        let saved = try storage.saveEffigy(effigy, image: image)
        // ★ 用 spring 动画插入到数组顶部，HomeView 立即看到
        withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) {
            effigies.insert(saved, at: 0)
        }
        return saved
    }

    public func update(_ effigy: PaperEffigy) throws {
        try storage.updateEffigy(effigy)
        if let idx = effigies.firstIndex(where: { $0.id == effigy.id }) {
            effigies[idx] = effigy
        }
    }

    public func delete(id: UUID) throws {
        try storage.deleteEffigy(id: id)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            effigies.removeAll { $0.id == id }
        }
    }

    public func markArchived(id: UUID) throws {
        try storage.markEffigyArchived(id: id)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            effigies.removeAll { $0.id == id }
        }
    }

    public func clearAll() throws {
        try storage.clearAll()
        withAnimation(.easeInOut(duration: 0.3)) {
            effigies = []
        }
    }
}
