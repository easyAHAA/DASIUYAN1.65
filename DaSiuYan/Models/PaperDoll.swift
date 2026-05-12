// PaperDoll.swift
// 扩展数据结构：一张生成好的 Q 版纸片公仔 = 整图 + 6 部位分片 + 关节锚点。
// `PaperEffigy` 仍然是打击 / 焚化的领域实体；`PaperDoll` 是其视觉呈现层的数据，
// 由 `PaperDollCoordinator` 按需生成或从缓存读取。

import Foundation
import UIKit
import CoreGraphics

// MARK: - 六部位标签（打击命中用）

/// 分层命中的身体部位。与 `EffigyBodyPart` 一一对应。
public enum PaperDollBodyPart: String, CaseIterable, Identifiable, Codable {
    case head
    case leftArm
    case rightArm
    case torso
    case leftLeg
    case rightLeg

    public var id: String { rawValue }

    public init?(effigyPart: EffigyBodyPart) {
        switch effigyPart {
        case .head: self = .head
        case .leftArm: self = .leftArm
        case .rightArm: self = .rightArm
        case .torso: self = .torso
        case .leftLeg: self = .leftLeg
        case .rightLeg: self = .rightLeg
        }
    }

    public var effigyPart: EffigyBodyPart {
        switch self {
        case .head: return .head
        case .leftArm: return .leftArm
        case .rightArm: return .rightArm
        case .torso: return .torso
        case .leftLeg: return .leftLeg
        case .rightLeg: return .rightLeg
        }
    }

    /// SpriteKit 场景内的 zPosition（头在最上以便打击点击优先命中）
    public var zPosition: CGFloat {
        switch self {
        case .head: return 5
        case .torso: return 4
        case .leftArm, .rightArm: return 3
        case .leftLeg, .rightLeg: return 2
        }
    }
}

// MARK: - 单个部位分片

/// 一个部位切片：PNG 文件相对路径 + 在整图中的归一化 frame + 关节锚点。
///
/// 所有坐标都是相对整图归一化到 [0,1] 的 UIKit 坐标系（左上为原点），SpriteKit bridge 内部再做翻转。
public struct PaperDollPart: Equatable, Codable {
    public let kind: PaperDollBodyPart
    /// 分片 PNG 的沙盒相对路径（相对 Documents/）
    public let imageRelativePath: String
    /// 该部位在整图中占据的矩形（归一化 0…1）
    public let normalizedFrame: CGRect
    /// 该部位的中心点（用于 SpriteKit 节点定位）
    public let normalizedCenter: CGPoint
    /// 关节锚点（归一化）：该部位与父节点相连的点。如头连躯干（颈根），手臂连躯干（肩）。
    /// 用 (0.5, 0.0) 等相对 normalizedFrame 的比例表示 anchorPoint 更稳定，所以这里保留整图绝对点。
    public let jointAnchor: CGPoint

    public init(
        kind: PaperDollBodyPart,
        imageRelativePath: String,
        normalizedFrame: CGRect,
        normalizedCenter: CGPoint,
        jointAnchor: CGPoint
    ) {
        self.kind = kind
        self.imageRelativePath = imageRelativePath
        self.normalizedFrame = normalizedFrame
        self.normalizedCenter = normalizedCenter
        self.jointAnchor = jointAnchor
    }
}

// MARK: - 整个 PaperDoll

/// 完整的纸片公仔资产集合。
public struct PaperDoll: Equatable, Codable {
    public let id: UUID
    public let effigyID: UUID
    /// 原始整图（带 alpha），用于 `PaperEffigyView`
    public let fullImageRelativePath: String
    /// 整图像素尺寸
    public let imageSize: CGSize
    /// 6 个部位切片
    public let parts: [PaperDollPart]
    /// 使用的生成器后端
    public let generator: EffigyGeneratorIdentifier
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        effigyID: UUID,
        fullImageRelativePath: String,
        imageSize: CGSize,
        parts: [PaperDollPart],
        generator: EffigyGeneratorIdentifier,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.effigyID = effigyID
        self.fullImageRelativePath = fullImageRelativePath
        self.imageSize = imageSize
        self.parts = parts
        self.generator = generator
        self.createdAt = createdAt
    }

    public func part(_ kind: PaperDollBodyPart) -> PaperDollPart? {
        parts.first { $0.kind == kind }
    }

    /// 校验资产是否齐全（6 部位都有）
    public var isComplete: Bool {
        Set(parts.map(\.kind)) == Set(PaperDollBodyPart.allCases)
    }
}

// MARK: - EffigyGeneratorIdentifier Codable

extension EffigyGeneratorIdentifier: Codable {}
