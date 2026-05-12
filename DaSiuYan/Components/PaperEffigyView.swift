// PaperEffigyView.swift
// Q 版插画小人视图（对齐参考图「烦人同事」风格）：
//  - 米色短袖衬衫 + 棕短裤 + 肉色四肢 + 黑色侧分发
//  - 张嘴惊恐表情，眉头紧蹙，整体暖棕描边
//  - 当提供 `image` 时，渲染由 `ImageProcessor.buildPaperEffigyComposite`
//    预先合成好的「卡通身板 + 用户头像」图，并按命中部位整体形变
//  - 当 `image == nil`，使用 SwiftUI Path 现画默认小人，支持分部位动画

import SwiftUI

// MARK: - 插画色板（与参考图对齐）

private enum EffigyPalette {
    static let skin         = Color(red: 0.95, green: 0.80, blue: 0.62)
    static let skinShade    = Color(red: 0.82, green: 0.65, blue: 0.47)
    static let shirt        = Color(red: 0.91, green: 0.84, blue: 0.70)
    static let shirtShade   = Color(red: 0.80, green: 0.72, blue: 0.55)
    static let shorts       = Color(red: 0.65, green: 0.47, blue: 0.28)
    static let shortsShade  = Color(red: 0.52, green: 0.36, blue: 0.19)
    static let hair         = Color(red: 0.18, green: 0.11, blue: 0.08)
    static let outline      = Color(red: 0.24, green: 0.13, blue: 0.07)
    static let shoe         = Color(red: 0.28, green: 0.16, blue: 0.09)
    static let mouthFill    = Color(red: 0.50, green: 0.12, blue: 0.10)
    static let blush        = Color(red: 0.95, green: 0.62, blue: 0.54).opacity(0.45)
}

// MARK: - 主视图

public struct PaperEffigyView: View {
    public let image: UIImage?
    public let hitPart: EffigyBodyPart?
    public let hitSalt: Int
    public let damage: Int

    // 分部位动画状态
    @State private var headShake: CGFloat = 0
    @State private var leftArmAngle: Angle = .zero
    @State private var rightArmAngle: Angle = .zero
    @State private var leftLegAngle: Angle = .zero
    @State private var rightLegAngle: Angle = .zero
    @State private var torsoShake: CGFloat = 0

    // 照片合成模式用的整体形变
    @State private var compositeShake: CGSize = .zero
    @State private var compositeTilt: Angle = .zero

    public init(image: UIImage? = nil, hitPart: EffigyBodyPart?, hitSalt: Int, damage: Int) {
        self.image = image
        self.hitPart = hitPart
        self.hitSalt = hitSalt
        self.damage = damage
    }

    public var body: some View {
        Group {
            if let image = image {
                photoEffigyBody(image)
            } else {
                defaultEffigyBody
            }
        }
        .onChange(of: hitSalt) { _ in
            triggerAnimation(for: hitPart)
        }
    }

    // MARK: - 照片合成模式

    @ViewBuilder
    private func photoEffigyBody(_ uiImage: UIImage) -> some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                groundShadow(in: size)

                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width, height: size.height)
                    .offset(compositeShake)
                    .rotationEffect(compositeTilt, anchor: .center)
            }
            .frame(width: size.width, height: size.height)
            .brightness(-Double(damage) / 500.0)
            .saturation(1.0 - Double(damage) / 400.0)
            .overlay(
                Group {
                    if damage >= 30 {
                        CrackOverlay(layer: min(5, damage / 20))
                            .opacity(0.55)
                            .allowsHitTesting(false)
                    }
                }
            )
        }
    }

    // MARK: - 默认卡通小人

    private var defaultEffigyBody: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                groundShadow(in: size)

                // 后层腿（先画，被身板遮挡）
                leg(size: size, side: .left, rotation: leftLegAngle)
                leg(size: size, side: .right, rotation: rightLegAngle)

                // 后层手臂
                arm(size: size, side: .left, rotation: leftArmAngle)
                arm(size: size, side: .right, rotation: rightArmAngle)

                // 躯干（衬衫）
                torso(size: size)
                    .offset(x: torsoShake)

                // 头部（含头发、脸、五官）
                headGroup(size: size)
                    .offset(x: headShake, y: -size.height * 0.28)
            }
            .frame(width: size.width, height: size.height)
            .brightness(-Double(damage) / 500.0)
            .saturation(1.0 - Double(damage) / 380.0)
        }
    }

    // MARK: - 地面阴影

    @ViewBuilder
    private func groundShadow(in size: CGSize) -> some View {
        Ellipse()
            .fill(
                RadialGradient(
                    colors: [Color.black.opacity(0.28), Color.black.opacity(0.0)],
                    center: .center,
                    startRadius: 2,
                    endRadius: size.width * 0.28
                )
            )
            .frame(width: size.width * 0.62, height: 22)
            .offset(y: size.height * 0.46)
            .blur(radius: 4)
    }

    // MARK: - 头部组合

    @ViewBuilder
    private func headGroup(size: CGSize) -> some View {
        let headSize = size.width * 0.44
        ZStack {
            // 脖子
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(EffigyPalette.skin)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(EffigyPalette.outline, lineWidth: 1.4)
                )
                .frame(width: headSize * 0.32, height: headSize * 0.22)
                .offset(y: headSize * 0.52)

            // 脸（略椭圆，下巴微尖）
            FaceShape()
                .fill(EffigyPalette.skin)
                .overlay(
                    FaceShape().stroke(EffigyPalette.outline, lineWidth: 1.6)
                )
                .frame(width: headSize, height: headSize * 1.08)

            // 耳朵
            Circle()
                .fill(EffigyPalette.skinShade)
                .overlay(Circle().stroke(EffigyPalette.outline, lineWidth: 1.2))
                .frame(width: headSize * 0.14, height: headSize * 0.18)
                .offset(x: -headSize * 0.46, y: headSize * 0.06)
            Circle()
                .fill(EffigyPalette.skinShade)
                .overlay(Circle().stroke(EffigyPalette.outline, lineWidth: 1.2))
                .frame(width: headSize * 0.14, height: headSize * 0.18)
                .offset(x: headSize * 0.46, y: headSize * 0.06)

            // 头发（侧分短发覆盖头顶）
            HairShape()
                .fill(EffigyPalette.hair)
                .overlay(HairShape().stroke(EffigyPalette.outline, lineWidth: 1.2))
                .frame(width: headSize * 1.08, height: headSize * 0.62)
                .offset(y: -headSize * 0.30)

            // 腮红
            HStack(spacing: headSize * 0.38) {
                Circle().fill(EffigyPalette.blush).frame(width: headSize * 0.14, height: headSize * 0.10).blur(radius: 2)
                Circle().fill(EffigyPalette.blush).frame(width: headSize * 0.14, height: headSize * 0.10).blur(radius: 2)
            }
            .offset(y: headSize * 0.14)

            // 眉毛（紧蹙 —— 生气受气感）
            HStack(spacing: headSize * 0.22) {
                browShape(flip: false)
                    .frame(width: headSize * 0.22, height: headSize * 0.08)
                browShape(flip: true)
                    .frame(width: headSize * 0.22, height: headSize * 0.08)
            }
            .offset(y: -headSize * 0.06)

            // 眼睛（紧闭 / 害怕 —— 下弧表示紧皱）
            HStack(spacing: headSize * 0.22) {
                EyeShape()
                    .stroke(EffigyPalette.outline, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .frame(width: headSize * 0.18, height: headSize * 0.08)
                EyeShape()
                    .stroke(EffigyPalette.outline, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .frame(width: headSize * 0.18, height: headSize * 0.08)
            }
            .offset(y: headSize * 0.06)

            // 嘴（随 damage 变化 — 从一字到大张嘴喊）
            mouthView(width: headSize)
                .offset(y: headSize * 0.26)
        }
        .frame(width: headSize * 1.1, height: headSize * 1.4)
    }

    private func browShape(flip: Bool) -> some View {
        Capsule()
            .fill(EffigyPalette.outline)
            .frame(height: 3)
            .rotationEffect(.degrees(flip ? -18 : 18))
    }

    @ViewBuilder
    private func mouthView(width: CGFloat) -> some View {
        if damage < 25 {
            // 微张，像叹气
            Capsule()
                .stroke(EffigyPalette.outline, lineWidth: 2)
                .frame(width: width * 0.18, height: 4)
        } else if damage < 65 {
            // 中等张嘴喊
            ZStack {
                Ellipse()
                    .fill(EffigyPalette.mouthFill)
                Ellipse()
                    .stroke(EffigyPalette.outline, lineWidth: 1.8)
            }
            .frame(width: width * 0.22, height: width * 0.16)
        } else {
            // 大张嘴惊叫
            ZStack {
                Ellipse()
                    .fill(EffigyPalette.mouthFill)
                Ellipse()
                    .stroke(EffigyPalette.outline, lineWidth: 2)
                // 小舌头
                Ellipse()
                    .fill(Color(red: 0.85, green: 0.35, blue: 0.35))
                    .frame(width: width * 0.10, height: width * 0.06)
                    .offset(y: width * 0.05)
            }
            .frame(width: width * 0.28, height: width * 0.22)
        }
    }

    // MARK: - 躯干（短袖衬衫）

    @ViewBuilder
    private func torso(size: CGSize) -> some View {
        ZStack {
            // 衬衫主体
            ShirtShape()
                .fill(EffigyPalette.shirt)
                .overlay(ShirtShape().stroke(EffigyPalette.outline, lineWidth: 1.8))
                .frame(width: size.width * 0.52, height: size.height * 0.34)

            // 领口 V
            CollarShape()
                .stroke(EffigyPalette.outline, lineWidth: 1.6)
                .frame(width: size.width * 0.14, height: size.height * 0.06)
                .offset(y: -size.height * 0.13)

            // 胸前小口袋
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .stroke(EffigyPalette.outline, lineWidth: 1.2)
                .frame(width: size.width * 0.06, height: size.height * 0.04)
                .offset(x: -size.width * 0.10, y: -size.height * 0.06)

            // 衬衫下摆阴影（体现立体）
            ShirtShape()
                .trim(from: 0.65, to: 1.0)
                .stroke(EffigyPalette.shirtShade.opacity(0.6), lineWidth: 3)
                .frame(width: size.width * 0.52, height: size.height * 0.34)

            // 裤子（短裤）
            ShortsShape()
                .fill(EffigyPalette.shorts)
                .overlay(ShortsShape().stroke(EffigyPalette.outline, lineWidth: 1.8))
                .frame(width: size.width * 0.46, height: size.height * 0.16)
                .offset(y: size.height * 0.22)

            // 裤中缝
            Rectangle()
                .fill(EffigyPalette.shortsShade)
                .frame(width: 1.4, height: size.height * 0.14)
                .offset(y: size.height * 0.22)

            // 腰带线
            Rectangle()
                .fill(EffigyPalette.shortsShade)
                .frame(width: size.width * 0.46, height: 2)
                .offset(y: size.height * 0.145)

            // 裂痕（damage 高时）
            if damage >= 30 {
                CrackOverlay(layer: min(5, damage / 20))
                    .frame(width: size.width * 0.5, height: size.height * 0.34)
                    .mask(
                        ShirtShape()
                            .frame(width: size.width * 0.52, height: size.height * 0.34)
                    )
                    .allowsHitTesting(false)
            }
        }
        .offset(y: size.height * 0.02)
    }

    // MARK: - 手臂

    @ViewBuilder
    private func arm(size: CGSize, side: Side, rotation: Angle) -> some View {
        let upperH = size.height * 0.18
        let armW = size.width * 0.085
        let sign: CGFloat = side == .left ? -1 : 1
        let baseAngle = Angle.degrees(sign * 28)

        ZStack(alignment: .top) {
            // 衬衫短袖（袖口深一点）
            RoundedRectangle(cornerRadius: armW * 0.5, style: .continuous)
                .fill(EffigyPalette.shirt)
                .overlay(
                    RoundedRectangle(cornerRadius: armW * 0.5, style: .continuous)
                        .stroke(EffigyPalette.outline, lineWidth: 1.6)
                )
                .frame(width: armW * 1.3, height: upperH * 0.45)
                .offset(y: -upperH * 0.02)

            // 手臂皮肤段 + 手
            VStack(spacing: -armW * 0.2) {
                Capsule()
                    .fill(EffigyPalette.skin)
                    .overlay(Capsule().stroke(EffigyPalette.outline, lineWidth: 1.5))
                    .frame(width: armW, height: upperH * 0.7)

                Circle()
                    .fill(EffigyPalette.skin)
                    .overlay(Circle().stroke(EffigyPalette.outline, lineWidth: 1.5))
                    .frame(width: armW * 1.5, height: armW * 1.5)
            }
            .offset(y: upperH * 0.38)
        }
        .frame(width: armW * 1.5, height: upperH * 1.25)
        .rotationEffect(baseAngle + rotation, anchor: .top)
        .offset(x: sign * size.width * 0.17, y: -size.height * 0.10)
    }

    // MARK: - 腿

    @ViewBuilder
    private func leg(size: CGSize, side: Side, rotation: Angle) -> some View {
        let legW = size.width * 0.11
        let legH = size.height * 0.24
        let sign: CGFloat = side == .left ? -1 : 1

        VStack(spacing: -2) {
            // 大腿（皮肤）
            Capsule()
                .fill(EffigyPalette.skin)
                .overlay(Capsule().stroke(EffigyPalette.outline, lineWidth: 1.6))
                .frame(width: legW, height: legH)

            // 鞋
            ShoeShape()
                .fill(EffigyPalette.shoe)
                .overlay(ShoeShape().stroke(EffigyPalette.outline, lineWidth: 1.6))
                .frame(width: legW * 1.6, height: legH * 0.22)
        }
        .frame(width: legW * 1.6, height: legH * 1.22)
        .rotationEffect(.degrees(sign * 3) + rotation, anchor: .top)
        .offset(x: sign * size.width * 0.07, y: size.height * 0.22)
    }

    // MARK: - 动画调度

    private func triggerAnimation(for part: EffigyBodyPart?) {
        guard let part = part else { return }
        let spring = Animation.interpolatingSpring(stiffness: 300, damping: 10)

        switch part {
        case .head:
            withAnimation(spring) { headShake = 14 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                withAnimation(spring) { headShake = -10 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
                withAnimation(spring) { headShake = 0 }
            }

        case .torso:
            withAnimation(spring) { torsoShake = 9 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(spring) { torsoShake = -7 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                withAnimation(spring) { torsoShake = 0 }
            }

        case .leftArm:
            withAnimation(spring) { leftArmAngle = .degrees(-35) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                withAnimation(spring) { leftArmAngle = .zero }
            }

        case .rightArm:
            withAnimation(spring) { rightArmAngle = .degrees(35) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                withAnimation(spring) { rightArmAngle = .zero }
            }

        case .leftLeg:
            withAnimation(spring) { leftLegAngle = .degrees(-18) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                withAnimation(spring) { leftLegAngle = .zero }
            }

        case .rightLeg:
            withAnimation(spring) { rightLegAngle = .degrees(18) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                withAnimation(spring) { rightLegAngle = .zero }
            }
        }

        // 照片合成模式：整体抖动 + 轻倾斜
        if image != nil {
            let offset: CGSize
            let tilt: Angle
            switch part {
            case .head:     offset = CGSize(width: 0, height: -8);  tilt = .degrees(5)
            case .torso:    offset = CGSize(width: 10, height: 0);  tilt = .degrees(0)
            case .leftArm:  offset = CGSize(width: -14, height: -3); tilt = .degrees(-6)
            case .rightArm: offset = CGSize(width: 14, height: -3);  tilt = .degrees(6)
            case .leftLeg:  offset = CGSize(width: -7, height: 7);   tilt = .degrees(-3)
            case .rightLeg: offset = CGSize(width: 7, height: 7);    tilt = .degrees(3)
            }
            withAnimation(spring) {
                compositeShake = offset
                compositeTilt = tilt
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                withAnimation(spring) {
                    compositeShake = CGSize(width: -offset.width * 0.5, height: -offset.height * 0.5)
                    compositeTilt = -tilt * 0.4
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) {
                withAnimation(spring) {
                    compositeShake = .zero
                    compositeTilt = .zero
                }
            }
        }
    }

    private enum Side { case left, right }
}

// MARK: - 自定义 Shape：脸 / 头发 / 衬衫 / 短裤 / 鞋 / 领口

/// 眼（害怕、紧闭时的下弧）
struct EyeShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            p.move(to: CGPoint(x: 0, y: h * 0.3))
            p.addQuadCurve(to: CGPoint(x: w, y: h * 0.3),
                           control: CGPoint(x: w * 0.5, y: h * 1.3))
        }
    }
}

struct FaceShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            // 微胖的下巴蛋型
            let w = rect.width
            let h = rect.height
            p.move(to: CGPoint(x: w * 0.5, y: 0))
            p.addCurve(to: CGPoint(x: w, y: h * 0.48),
                       control1: CGPoint(x: w * 0.92, y: h * 0.02),
                       control2: CGPoint(x: w, y: h * 0.22))
            p.addCurve(to: CGPoint(x: w * 0.5, y: h),
                       control1: CGPoint(x: w, y: h * 0.88),
                       control2: CGPoint(x: w * 0.78, y: h))
            p.addCurve(to: CGPoint(x: 0, y: h * 0.48),
                       control1: CGPoint(x: w * 0.22, y: h),
                       control2: CGPoint(x: 0, y: h * 0.88))
            p.addCurve(to: CGPoint(x: w * 0.5, y: 0),
                       control1: CGPoint(x: 0, y: h * 0.22),
                       control2: CGPoint(x: w * 0.08, y: h * 0.02))
            p.closeSubpath()
        }
    }
}

/// 侧分短发 —— 覆盖头顶与两侧
struct HairShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            // 左前额一缕长，右前额短 — 侧分特征
            p.move(to: CGPoint(x: w * 0.06, y: h * 0.95))
            p.addCurve(to: CGPoint(x: w * 0.30, y: h * 0.15),
                       control1: CGPoint(x: w * -0.02, y: h * 0.50),
                       control2: CGPoint(x: w * 0.10, y: h * 0.18))
            // 顶部弧
            p.addCurve(to: CGPoint(x: w * 0.72, y: h * 0.10),
                       control1: CGPoint(x: w * 0.42, y: h * -0.05),
                       control2: CGPoint(x: w * 0.58, y: h * -0.05))
            // 右侧下落（较短）
            p.addCurve(to: CGPoint(x: w * 0.95, y: h * 0.82),
                       control1: CGPoint(x: w * 0.92, y: h * 0.20),
                       control2: CGPoint(x: w * 1.02, y: h * 0.55))
            // 右鬓
            p.addCurve(to: CGPoint(x: w * 0.62, y: h * 0.92),
                       control1: CGPoint(x: w * 0.82, y: h * 0.88),
                       control2: CGPoint(x: w * 0.72, y: h * 0.90))
            // 额前分界处凹下（刘海分缝）
            p.addCurve(to: CGPoint(x: w * 0.48, y: h * 0.70),
                       control1: CGPoint(x: w * 0.56, y: h * 0.76),
                       control2: CGPoint(x: w * 0.52, y: h * 0.72))
            // 左边那缕刘海垂下
            p.addCurve(to: CGPoint(x: w * 0.30, y: h * 0.96),
                       control1: CGPoint(x: w * 0.40, y: h * 0.85),
                       control2: CGPoint(x: w * 0.34, y: h * 0.95))
            p.addCurve(to: CGPoint(x: w * 0.06, y: h * 0.95),
                       control1: CGPoint(x: w * 0.22, y: h * 0.98),
                       control2: CGPoint(x: w * 0.12, y: h * 0.96))
            p.closeSubpath()
        }
    }
}

/// 短袖衬衫轮廓
struct ShirtShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            // 肩 → 收腰 → 下摆
            p.move(to: CGPoint(x: w * 0.10, y: h * 0.10))
            // 左肩圆角
            p.addQuadCurve(to: CGPoint(x: w * 0.22, y: 0),
                           control: CGPoint(x: w * 0.12, y: 0))
            // 领口左
            p.addLine(to: CGPoint(x: w * 0.42, y: h * 0.04))
            p.addQuadCurve(to: CGPoint(x: w * 0.58, y: h * 0.04),
                           control: CGPoint(x: w * 0.50, y: h * 0.14))
            // 领口右
            p.addLine(to: CGPoint(x: w * 0.78, y: 0))
            // 右肩
            p.addQuadCurve(to: CGPoint(x: w * 0.90, y: h * 0.10),
                           control: CGPoint(x: w * 0.88, y: 0))
            // 右侧下摆
            p.addLine(to: CGPoint(x: w * 0.95, y: h * 0.95))
            p.addQuadCurve(to: CGPoint(x: w * 0.88, y: h),
                           control: CGPoint(x: w * 0.93, y: h))
            // 下摆
            p.addLine(to: CGPoint(x: w * 0.12, y: h))
            p.addQuadCurve(to: CGPoint(x: w * 0.05, y: h * 0.95),
                           control: CGPoint(x: w * 0.07, y: h))
            p.closeSubpath()
        }
    }
}

struct CollarShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            p.move(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: w * 0.5, y: h))
            p.addLine(to: CGPoint(x: w, y: 0))
        }
    }
}

/// 短裤 —— 上宽下略内收
struct ShortsShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            p.move(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: w, y: 0))
            p.addLine(to: CGPoint(x: w * 0.92, y: h))
            // 裤裆凹口
            p.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.82),
                           control: CGPoint(x: w * 0.7, y: h * 0.88))
            p.addQuadCurve(to: CGPoint(x: w * 0.08, y: h),
                           control: CGPoint(x: w * 0.3, y: h * 0.88))
            p.closeSubpath()
        }
    }
}

/// 简易皮鞋（侧面）
struct ShoeShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            p.move(to: CGPoint(x: w * 0.10, y: 0))
            p.addLine(to: CGPoint(x: w * 0.75, y: 0))
            p.addQuadCurve(to: CGPoint(x: w, y: h * 0.60),
                           control: CGPoint(x: w, y: h * 0.10))
            p.addQuadCurve(to: CGPoint(x: w * 0.88, y: h),
                           control: CGPoint(x: w, y: h))
            p.addLine(to: CGPoint(x: w * 0.08, y: h))
            p.addQuadCurve(to: CGPoint(x: 0, y: h * 0.50),
                           control: CGPoint(x: 0, y: h))
            p.addQuadCurve(to: CGPoint(x: w * 0.10, y: 0),
                           control: CGPoint(x: 0, y: 0))
            p.closeSubpath()
        }
    }
}

// MARK: - 裂痕覆盖层

struct CrackOverlay: View {
    let layer: Int  // 1...5

    var body: some View {
        GeometryReader { geo in
            Path { p in
                let w = geo.size.width
                let h = geo.size.height
                for i in 0..<layer {
                    let y = h * (0.2 + CGFloat(i) * 0.15)
                    p.move(to: CGPoint(x: w * 0.15, y: y))
                    p.addLine(to: CGPoint(x: w * 0.35, y: y + 10))
                    p.addLine(to: CGPoint(x: w * 0.55, y: y - 5))
                    p.addLine(to: CGPoint(x: w * 0.85, y: y + 8))
                }
            }
            .stroke(Color.black.opacity(0.38), lineWidth: 1.2)
        }
    }
}
