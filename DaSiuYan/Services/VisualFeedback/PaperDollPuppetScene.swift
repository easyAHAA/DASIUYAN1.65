// PaperDollPuppetScene.swift
// SpriteKit 场景：把 PaperDoll 的 6 张部位 PNG 组装成一个骨骼化的纸片公仔。
// 支持：
//   - strike(part:) 对任意部位播放随机受击动画（位移 + 旋转 + 回弹）
//   - 命中测试：根据触点返回所在 part（给 StrikeSceneVM 用）
//   - 轻呼吸待机动画（idle bob）
//   - damage 升级时叠加半透明裂痕覆盖层
//
// 坐标：UIKit 归一化 → SpriteKit 像素（y 翻转）；每个部位 SKSpriteNode 的位置 = 该部位在整图中的中心点。

import SpriteKit
import UIKit

public final class PaperDollPuppetScene: SKScene {

    // MARK: - 公开 API

    public private(set) var paperDoll: PaperDoll?
    public private(set) var damage: Int = 0

    /// 加载一组新的 PaperDoll 资产（自动释放旧的）
    public func load(paperDoll: PaperDoll, storage: StorageServicing) {
        self.paperDoll = paperDoll
        rebuild(paperDoll: paperDoll, storage: storage)
        startIdleAnimation()
    }

    /// 对某个部位播放打击反馈
    public func strike(part: PaperDollBodyPart, heavy: Bool = false) {
        guard let node = partNodes[part] else { return }
        let spring = SKAction.sequence([
            impactAction(for: part, heavy: heavy),
            SKAction.run { [weak self] in self?.emitShredsFallback(at: node.position) }
        ])
        node.removeAction(forKey: ActionKeys.strike)
        node.run(spring, withKey: ActionKeys.strike)
    }

    /// 触点 → 命中的部位（触点是 SpriteKit 坐标）
    public func hitPart(at point: CGPoint) -> PaperDollBodyPart? {
        // 按 zPosition 倒序命中：头最优先
        let ordered = PaperDollBodyPart.allCases.sorted { $0.zPosition > $1.zPosition }
        for kind in ordered {
            if let node = partNodes[kind], node.contains(point) {
                return kind
            }
        }
        return nil
    }

    /// 更新受损等级 → 叠加裂痕（0…100）
    public func updateDamage(_ newDamage: Int) {
        let clamped = max(0, min(100, newDamage))
        damage = clamped
        crackLayer?.alpha = CGFloat(clamped) / 200.0
    }

    // MARK: - 内部状态

    private var rootNode: SKNode?
    private var partNodes: [PaperDollBodyPart: SKSpriteNode] = [:]
    private var crackLayer: SKNode?

    private enum ActionKeys {
        static let strike = "strike"
        static let idle = "idle"
    }

    // MARK: - 生命周期

    public override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        view.allowsTransparency = true
        view.backgroundColor = .clear
    }

    public override func didChangeSize(_ oldSize: CGSize) {
        guard let doll = paperDoll else { return }
        layoutNodes(for: doll)
    }

    // MARK: - 构建 / 重建

    private func rebuild(paperDoll doll: PaperDoll, storage: StorageServicing) {
        rootNode?.removeFromParent()
        partNodes.removeAll()

        let root = SKNode()
        root.name = "paperDollRoot"
        addChild(root)
        rootNode = root

        for part in doll.parts {
            guard let image = storage.loadImage(relativePath: part.imageRelativePath) else { continue }
            let texture = SKTexture(image: image)
            texture.filteringMode = .linear
            let node = SKSpriteNode(texture: texture)
            node.name = part.kind.rawValue
            node.zPosition = part.kind.zPosition
            // anchorPoint 默认 (0.5, 0.5)；这里改成关节锚点（转到节点局部坐标）
            let localAnchor = localAnchorPoint(for: part)
            node.anchorPoint = localAnchor
            root.addChild(node)
            partNodes[part.kind] = node
        }

        // 裂痕图层：放在 root 之上，随 damage 调 alpha
        let crack = SKNode()
        crack.zPosition = 10
        crack.alpha = CGFloat(damage) / 200.0
        root.addChild(crack)
        crackLayer = crack

        layoutNodes(for: doll)
    }

    /// 每个部位 anchorPoint 用关节锚点（在本 sprite 的局部 0…1 坐标里）
    private func localAnchorPoint(for part: PaperDollPart) -> CGPoint {
        let f = part.normalizedFrame
        guard f.width > 0, f.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        let relX = (part.jointAnchor.x - f.minX) / f.width
        let relY = (part.jointAnchor.y - f.minY) / f.height
        // UIKit y 向下 → SpriteKit y 向上
        return CGPoint(x: min(max(relX, 0), 1), y: 1 - min(max(relY, 0), 1))
    }

    /// 根据当前 scene size 把 6 个 sprite 摆到正确位置
    private func layoutNodes(for doll: PaperDoll) {
        guard size.width > 0, size.height > 0, doll.imageSize.width > 0 else { return }

        // 以 aspectFit 的方式把整图嵌到 scene 里
        let scale = min(
            size.width / doll.imageSize.width,
            size.height / doll.imageSize.height
        )
        let drawnW = doll.imageSize.width * scale
        let drawnH = doll.imageSize.height * scale
        let originX = (size.width - drawnW) / 2
        let originY = (size.height - drawnH) / 2

        for part in doll.parts {
            guard let node = partNodes[part.kind] else { continue }
            // sprite.anchorPoint 已经设为 joint 在本地的比例；
            // 因此 sprite.position 直接放在场景里 joint 的绝对点，就能正确对齐相邻部位。
            let jointScenePoint = CGPoint(
                x: originX + part.jointAnchor.x * drawnW,
                y: size.height - (originY + part.jointAnchor.y * drawnH)
            )
            node.position = jointScenePoint
            node.setScale(scale)
        }
    }

    // MARK: - 待机动画

    private func startIdleAnimation() {
        guard let root = rootNode else { return }
        let up = SKAction.moveBy(x: 0, y: 4, duration: 1.4)
        up.timingMode = .easeInEaseOut
        let down = up.reversed()
        let bob = SKAction.repeatForever(SKAction.sequence([up, down]))
        root.removeAction(forKey: ActionKeys.idle)
        root.run(bob, withKey: ActionKeys.idle)
    }

    // MARK: - 打击动画

    private func impactAction(for part: PaperDollBodyPart, heavy: Bool) -> SKAction {
        let mag: CGFloat = heavy ? 22 : 12
        let rotation: CGFloat = heavy ? 0.35 : 0.18
        let dur = heavy ? 0.12 : 0.09

        switch part {
        case .head:
            let shake = SKAction.sequence([
                SKAction.moveBy(x: mag, y: 0, duration: dur),
                SKAction.moveBy(x: -mag * 1.8, y: 0, duration: dur * 1.2),
                SKAction.moveBy(x: mag * 0.8, y: 0, duration: dur),
            ])
            return shake

        case .torso:
            return SKAction.sequence([
                SKAction.scale(to: heavy ? 0.94 : 0.97, duration: dur),
                SKAction.scale(to: 1.0, duration: dur * 1.4),
            ])

        case .leftArm:
            return rotateAndBack(-rotation, duration: dur)
        case .rightArm:
            return rotateAndBack(rotation, duration: dur)
        case .leftLeg:
            return rotateAndBack(-rotation * 0.6, duration: dur)
        case .rightLeg:
            return rotateAndBack(rotation * 0.6, duration: dur)
        }
    }

    private func rotateAndBack(_ angle: CGFloat, duration: TimeInterval) -> SKAction {
        SKAction.sequence([
            SKAction.rotate(byAngle: angle, duration: duration),
            SKAction.rotate(byAngle: -angle, duration: duration * 1.4),
        ])
    }

    // MARK: - 碎纸粒子（兜底，脱离 StrikeSpriteScene）

    private func emitShredsFallback(at point: CGPoint) {
        for _ in 0..<6 {
            let node = SKShapeNode(rectOf: CGSize(width: 5, height: 8))
            node.fillColor = UIColor(white: 0.95, alpha: 1)
            node.strokeColor = .clear
            node.position = point
            node.zPosition = 20
            addChild(node)
            let angle = CGFloat.random(in: 0...(.pi * 2))
            let speed: CGFloat = .random(in: 60...110)
            let move = SKAction.move(by: CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed + 30), duration: 0.5)
            let fade = SKAction.fadeOut(withDuration: 0.5)
            node.run(SKAction.sequence([
                SKAction.group([move, fade]),
                SKAction.removeFromParent()
            ]))
        }
    }
}
