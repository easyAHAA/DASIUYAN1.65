// PaperDollPuppetView.swift
// SwiftUI 桥接：把 PaperDollPuppetScene 塞进 StrikeScene。
// 对外暴露 @Binding 的 strikeIntent，让 ViewModel 命中部位后把事件喂进来。

import SwiftUI
import SpriteKit

/// 单次打击意图（SwiftUI → SpriteKit 的一次性事件）
public struct PaperDollStrikeIntent: Equatable {
    public let part: PaperDollBodyPart
    public let heavy: Bool
    public let salt: UUID

    public init(part: PaperDollBodyPart, heavy: Bool) {
        self.part = part
        self.heavy = heavy
        self.salt = UUID()
    }
}

public struct PaperDollPuppetView: UIViewRepresentable {
    public let doll: PaperDoll
    public let damage: Int
    @Binding public var strikeIntent: PaperDollStrikeIntent?
    public let storage: StorageServicing
    public let onHitTest: ((PaperDollBodyPart?) -> Void)?

    public init(
        doll: PaperDoll,
        damage: Int,
        strikeIntent: Binding<PaperDollStrikeIntent?>,
        storage: StorageServicing,
        onHitTest: ((PaperDollBodyPart?) -> Void)? = nil
    ) {
        self.doll = doll
        self.damage = damage
        self._strikeIntent = strikeIntent
        self.storage = storage
        self.onHitTest = onHitTest
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.allowsTransparency = true
        view.backgroundColor = .clear
        view.ignoresSiblingOrder = true
        view.isAsynchronous = true

        let scene = PaperDollPuppetScene(size: CGSize(width: 400, height: 600))
        scene.load(paperDoll: doll, storage: storage)
        scene.updateDamage(damage)
        view.presentScene(scene)

        context.coordinator.scene = scene
        context.coordinator.attach(to: view)
        return view
    }

    public func updateUIView(_ view: SKView, context: Context) {
        guard let scene = view.scene as? PaperDollPuppetScene else { return }
        if scene.size != view.bounds.size, view.bounds.size != .zero {
            scene.size = view.bounds.size
        }

        // 重新加载资产（doll 变更时）
        if scene.paperDoll?.id != doll.id {
            scene.load(paperDoll: doll, storage: storage)
        }
        scene.updateDamage(damage)

        // 消费 strike 意图
        if let intent = strikeIntent {
            scene.strike(part: intent.part, heavy: intent.heavy)
            DispatchQueue.main.async { self.strikeIntent = nil }
        }
    }

    public final class Coordinator: NSObject {
        let parent: PaperDollPuppetView
        weak var scene: PaperDollPuppetScene?
        private var tapRecognizer: UITapGestureRecognizer?

        init(parent: PaperDollPuppetView) {
            self.parent = parent
        }

        func attach(to view: SKView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(onTap(_:)))
            view.addGestureRecognizer(tap)
            self.tapRecognizer = tap
        }

        @objc func onTap(_ gr: UITapGestureRecognizer) {
            guard let view = gr.view as? SKView,
                  let scene = scene else { return }
            let location = gr.location(in: view)
            // UIKit → SpriteKit 坐标（y 翻转 + scene 坐标）
            let sceneLoc = scene.convertPoint(fromView: location)
            let hit = scene.hitPart(at: sceneLoc)
            parent.onHitTest?(hit)
        }
    }
}
