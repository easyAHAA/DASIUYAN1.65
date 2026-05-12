// DiffusedBackground.swift
// 全屏纸质 / 弥散背景。
// - `.paper` 走「纸面基调」：浅米纵向渐变 + 极弱颗粒纹理 + 柔和落地光晕
// - 其它 preset 保留原本的漂移光晕逻辑（供用户主动切换）
// Requirement 12.2 / 12.3 / 12.13。

import SwiftUI

public struct DiffusedBackground: View {
    public let mode: BackgroundMode

    public init(mode: BackgroundMode) {
        self.mode = mode
    }

    public var body: some View {
        ZStack {
            switch mode {
            case .preset(let palette):
                LinearGradient(
                    colors: palette.stops,
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                if palette == .paper {
                    // 参考图的米白纸面：柔和光晕 + 极细颗粒 + 上方柔光
                    TopLightWash()
                    PaperGrain()
                    SoftGlows(tint: palette.glowTint, intensity: 0.35)
                } else {
                    AnimatedGlows(tint: palette.glowTint)
                }

            case .solid(let color):
                color.ignoresSafeArea()

            case .customImage(let url):
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 25)
                            .overlay(Color.black.opacity(0.35))
                    default:
                        Color.black
                    }
                }
                .ignoresSafeArea()
            }
        }
    }
}

// MARK: - 顶部柔光（模拟日光/室内暖光从上方弥漫）

private struct TopLightWash: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color.white.opacity(0.55),
                Color.white.opacity(0.0)
            ],
            startPoint: .top,
            endPoint: .center
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - 纸面颗粒（静态、低成本）

private struct PaperGrain: View {
    var body: some View {
        Canvas { ctx, size in
            let density = 1400
            var generator = SeededGenerator(seed: 20260512)
            for _ in 0..<density {
                let x = CGFloat(generator.nextUInt32()) / CGFloat(UInt32.max) * size.width
                let y = CGFloat(generator.nextUInt32()) / CGFloat(UInt32.max) * size.height
                let alpha = 0.015 + CGFloat(generator.nextUInt32()) / CGFloat(UInt32.max) * 0.025
                let r: CGFloat = 0.4 + CGFloat(generator.nextUInt32()) / CGFloat(UInt32.max) * 0.9
                let rect = CGRect(x: x, y: y, width: r, height: r)
                ctx.fill(
                    Path(ellipseIn: rect),
                    with: .color(Color(red: 0.22, green: 0.15, blue: 0.08).opacity(Double(alpha)))
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .blendMode(.multiply)
    }
}

// MARK: - 柔和静态光晕（纸面模式）

private struct SoftGlows: View {
    let tint: Color
    let intensity: CGFloat

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Circle()
                    .fill(tint)
                    .frame(width: size.width * 0.9, height: size.width * 0.9)
                    .blur(radius: 80)
                    .offset(x: -size.width * 0.2, y: -size.height * 0.25)
                    .opacity(intensity + 0.3)

                Circle()
                    .fill(tint)
                    .frame(width: size.width * 0.7, height: size.width * 0.7)
                    .blur(radius: 70)
                    .offset(x: size.width * 0.25, y: size.height * 0.3)
                    .opacity(intensity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .blendMode(.plusLighter)
    }
}

// MARK: - 漂移光晕（非纸面配色用）

private struct AnimatedGlows: View {
    let tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            Canvas { ctx, size in
                let time = context.date.timeIntervalSinceReferenceDate
                drawGlow(ctx, size: size, center: point(at: time * 0.07, in: size, seed: 0), radius: size.width * 0.6)
                drawGlow(ctx, size: size, center: point(at: time * 0.05, in: size, seed: 1.7), radius: size.width * 0.5)
                drawGlow(ctx, size: size, center: point(at: time * 0.09, in: size, seed: 3.3), radius: size.width * 0.45)
            }
            .blur(radius: 60)
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private func point(at t: TimeInterval, in size: CGSize, seed: Double) -> CGPoint {
        let x = size.width * (0.5 + 0.35 * CGFloat(sin(t + seed)))
        let y = size.height * (0.5 + 0.35 * CGFloat(cos(t * 0.8 + seed * 0.5)))
        return CGPoint(x: x, y: y)
    }

    private func drawGlow(_ ctx: GraphicsContext, size: CGSize, center: CGPoint, radius: CGFloat) {
        let path = Path(ellipseIn: CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
        ctx.fill(path, with: .color(tint))
    }
}

// MARK: - 确定性伪随机（使纸面颗粒稳定）

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed == 0 ? 1 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
    /// 重命名的 UInt32 helper，避免与 `RandomNumberGenerator.next() -> UInt64` 以及
    /// 自动合成的 `next<T: FixedWidthInteger>() -> T` 产生重载歧义（Swift 6 编译器更严格）
    mutating func nextUInt32() -> UInt32 {
        let v: UInt64 = next()
        return UInt32(truncatingIfNeeded: v)
    }
}

#if DEBUG
struct DiffusedBackground_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            DiffusedBackground(mode: .preset(.paper))
                .previewDisplayName("Paper")
            DiffusedBackground(mode: .preset(.warm))
                .previewDisplayName("Warm")
            DiffusedBackground(mode: .preset(.nightLamp))
                .previewDisplayName("NightLamp")
                .preferredColorScheme(.dark)
        }
    }
}
#endif
