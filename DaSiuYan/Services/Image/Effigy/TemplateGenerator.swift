// TemplateGenerator.swift
// Effigy_Generator 降级后端：Vision 人像分割抠头部 → 合成预制 Q 版身板 → 附加受气包覆盖层。
//
// 一期用来兜底（SD 不可用 / 模型未就绪 / 用户关闭 AI / SD 失败或超时）。
// 与旧 ImageProcessor.buildPaperEffigyComposite 的美术一致，保留手绘"双手展开"身板 + 米色衬衫 + 棕短裤，
// 头部使用 Vision 分割替换为用户照片的头。
//
// 注意：一期的 TemplateGenerator 无法还原发型与穿搭，这是 Requirement 1 第 6 条明确允许的降级。

import Foundation
import UIKit
import Vision
import CoreImage

public final class TemplateGenerator: EffigyGenerating {

    public let identifier: EffigyGeneratorIdentifier = .template
    public var isAvailable: Bool { true }

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var isCancelled: Bool = false
    private let lock = NSLock()

    public init() {}

    public func cancel() {
        lock.lock(); isCancelled = true; lock.unlock()
    }

    public func generate(
        referencePortrait: UIImage,
        progress: @escaping (Double) -> Void
    ) async throws -> UIImage {
        resetCancellation()

        progress(0.05)
        // 1) 抠出用户头部（Vision 人像分割，失败则直接用原图）
        let headCutout = (try? await segmentPerson(in: referencePortrait)) ?? referencePortrait
        try throwIfCancelled()
        progress(0.45)

        // 2) 画预制身板并贴头像
        let composite = drawEffigyCanvas(head: headCutout)
        try throwIfCancelled()
        progress(0.85)

        // 3) 返回带 alpha 的结果（画布本身就是 alpha 透明）
        progress(1.0)
        return composite
    }

    // MARK: - 取消

    private func resetCancellation() {
        lock.lock(); isCancelled = false; lock.unlock()
    }

    private func throwIfCancelled() throws {
        lock.lock(); let c = isCancelled; lock.unlock()
        if c { throw EffigyGenerationError.cancelled }
    }

    // MARK: - Person Segmentation

    private func segmentPerson(in image: UIImage) async throws -> UIImage {
        guard #available(iOS 15.0, *), let cg = image.cgImage else {
            throw EffigyGenerationError.invalidInput
        }
        return try await withCheckedThrowingContinuation { cont in
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .balanced
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            do {
                try handler.perform([request])
                guard let mask = request.results?.first?.pixelBuffer else {
                    cont.resume(throwing: EffigyGenerationError.segmentationFailed); return
                }
                guard let out = self.applyMask(mask, to: cg, scale: image.scale, orientation: image.imageOrientation) else {
                    cont.resume(throwing: EffigyGenerationError.segmentationFailed); return
                }
                cont.resume(returning: out)
            } catch {
                cont.resume(throwing: EffigyGenerationError.segmentationFailed)
            }
        }
    }

    private func applyMask(_ mask: CVPixelBuffer, to cgImage: CGImage,
                           scale: CGFloat, orientation: UIImage.Orientation) -> UIImage? {
        let input = CIImage(cgImage: cgImage)
        var maskCI = CIImage(cvPixelBuffer: mask)
        let sx = input.extent.width / maskCI.extent.width
        let sy = input.extent.height / maskCI.extent.height
        maskCI = maskCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy))

        let filter = CIFilter(name: "CIBlendWithMask")
        filter?.setValue(input, forKey: kCIInputImageKey)
        filter?.setValue(maskCI, forKey: "inputMaskImage")
        filter?.setValue(CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0))
            .cropped(to: input.extent), forKey: kCIInputBackgroundImageKey)

        guard let output = filter?.outputImage,
              let cg = ciContext.createCGImage(output, from: output.extent) else {
            return nil
        }
        return UIImage(cgImage: cg, scale: scale, orientation: orientation)
    }

    // MARK: - 预制身板（双手展开 + 米衬衫 + 棕短裤 + 贴头像）

    private func drawEffigyCanvas(head: UIImage) -> UIImage {
        let size = CGSize(width: 768, height: 1024) // 满足 minOutputSide = 768
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 1.0 // 固定 scale 避免不同设备差异

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext

            // —— 色板 ——
            let skin        = UIColor(red: 0.95, green: 0.80, blue: 0.62, alpha: 1.0)
            let skinShade   = UIColor(red: 0.82, green: 0.65, blue: 0.47, alpha: 1.0)
            let shirt       = UIColor(red: 0.91, green: 0.84, blue: 0.70, alpha: 1.0)
            let shirtShade  = UIColor(red: 0.80, green: 0.72, blue: 0.55, alpha: 1.0)
            let shorts      = UIColor(red: 0.65, green: 0.47, blue: 0.28, alpha: 1.0)
            let shortsShade = UIColor(red: 0.52, green: 0.36, blue: 0.19, alpha: 1.0)
            let outline     = UIColor(red: 0.24, green: 0.13, blue: 0.07, alpha: 0.90)
            let shoeColor   = UIColor(red: 0.28, green: 0.16, blue: 0.09, alpha: 1.0)

            func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x * size.width, y: y * size.height,
                       width: w * size.width, height: h * size.height)
            }

            func strokeFill(_ path: UIBezierPath, fill: UIColor, width: CGFloat = 3) {
                fill.setFill(); path.fill()
                outline.setStroke(); path.lineWidth = width; path.stroke()
            }

            // —— 腿 ——
            let legW: CGFloat = 0.11
            let legTop: CGFloat = 0.62
            let legH: CGFloat = 0.22
            let leftLeg  = UIBezierPath(roundedRect: R(0.40, legTop, legW, legH), cornerRadius: 26)
            let rightLeg = UIBezierPath(roundedRect: R(0.49, legTop, legW, legH), cornerRadius: 26)
            strokeFill(leftLeg, fill: skin, width: 2.6)
            strokeFill(rightLeg, fill: skin, width: 2.6)

            // 鞋
            drawShoe(in: R(0.375, 0.83, 0.17, 0.045), fill: shoeColor, outline: outline)
            drawShoe(in: R(0.455, 0.83, 0.17, 0.045), fill: shoeColor, outline: outline)

            // —— 短裤 ——
            let shortsPath = UIBezierPath()
            let st = R(0.32, 0.54, 0.36, 0.12)
            shortsPath.move(to: CGPoint(x: st.minX, y: st.minY))
            shortsPath.addLine(to: CGPoint(x: st.maxX, y: st.minY))
            shortsPath.addLine(to: CGPoint(x: st.maxX - st.width * 0.04, y: st.maxY))
            shortsPath.addQuadCurve(
                to: CGPoint(x: st.midX, y: st.maxY - st.height * 0.18),
                controlPoint: CGPoint(x: st.midX + st.width * 0.2, y: st.maxY - st.height * 0.1)
            )
            shortsPath.addQuadCurve(
                to: CGPoint(x: st.minX + st.width * 0.04, y: st.maxY),
                controlPoint: CGPoint(x: st.midX - st.width * 0.2, y: st.maxY - st.height * 0.1)
            )
            shortsPath.close()
            strokeFill(shortsPath, fill: shorts)

            shortsShade.setFill()
            UIBezierPath(rect: R(0.32, 0.54, 0.36, 0.006)).fill()
            UIBezierPath(rect: CGRect(x: st.midX - 0.8, y: st.minY, width: 1.6, height: st.height * 0.85)).fill()

            // —— 衬衫 ——
            let shirtPath = drawShirtPath(in: R(0.20, 0.32, 0.60, 0.26))
            strokeFill(shirtPath, fill: shirt)

            shirtShade.withAlphaComponent(0.6).setStroke()
            let hemPath = UIBezierPath()
            hemPath.move(to: CGPoint(x: size.width * 0.22, y: size.height * 0.56))
            hemPath.addLine(to: CGPoint(x: size.width * 0.78, y: size.height * 0.56))
            hemPath.lineWidth = 3
            hemPath.stroke()

            outline.setStroke()
            let pocket = UIBezierPath(roundedRect: R(0.34, 0.40, 0.05, 0.03), cornerRadius: 2)
            pocket.lineWidth = 1.8; pocket.stroke()

            // 领口 V
            outline.setStroke()
            let vPath = UIBezierPath()
            vPath.move(to: CGPoint(x: size.width * 0.46, y: size.height * 0.335))
            vPath.addLine(to: CGPoint(x: size.width * 0.50, y: size.height * 0.37))
            vPath.addLine(to: CGPoint(x: size.width * 0.54, y: size.height * 0.335))
            vPath.lineWidth = 2.2
            vPath.stroke()

            // —— 手臂 ——
            let armY: CGFloat = 0.34
            let armH: CGFloat = 0.07
            let leftSleeve = UIBezierPath(roundedRect: R(0.14, armY, 0.09, armH + 0.01), cornerRadius: 14)
            let rightSleeve = UIBezierPath(roundedRect: R(0.77, armY, 0.09, armH + 0.01), cornerRadius: 14)
            strokeFill(leftSleeve, fill: shirt, width: 2.4)
            strokeFill(rightSleeve, fill: shirt, width: 2.4)

            let leftArmSkin = UIBezierPath(roundedRect: R(0.04, armY + 0.005, 0.12, armH), cornerRadius: 18)
            let rightArmSkin = UIBezierPath(roundedRect: R(0.84, armY + 0.005, 0.12, armH), cornerRadius: 18)
            strokeFill(leftArmSkin, fill: skin, width: 2.6)
            strokeFill(rightArmSkin, fill: skin, width: 2.6)

            let leftHand = UIBezierPath(ovalIn: R(0.005, armY - 0.005, 0.07, armH + 0.02))
            let rightHand = UIBezierPath(ovalIn: R(0.925, armY - 0.005, 0.07, armH + 0.02))
            strokeFill(leftHand, fill: skin, width: 2.6)
            strokeFill(rightHand, fill: skin, width: 2.6)

            // 脖子
            let neckPath = UIBezierPath(roundedRect: R(0.465, 0.29, 0.07, 0.05), cornerRadius: 4)
            strokeFill(neckPath, fill: skin, width: 2.4)

            skinShade.withAlphaComponent(0.6).setFill()
            UIBezierPath(rect: R(0.465, 0.335, 0.07, 0.008)).fill()

            // —— 头像区 ——
            let headRect = R(0.33, 0.05, 0.34, 0.26)

            skin.setFill()
            UIBezierPath(ovalIn: headRect.insetBy(dx: -3, dy: -3)).fill()

            cg.saveGState()
            let clipPath = UIBezierPath(ovalIn: headRect).cgPath
            cg.addPath(clipPath); cg.clip()
            let drawRect = aspectFillRect(source: head.size, target: headRect)
            head.draw(in: drawRect)
            cg.restoreGState()

            outline.setStroke()
            let headOutline = UIBezierPath(ovalIn: headRect)
            headOutline.lineWidth = 3
            headOutline.stroke()

            // 耳朵
            let earSize = headRect.width * 0.14
            strokeFill(
                UIBezierPath(ovalIn: CGRect(x: headRect.minX - earSize * 0.5,
                                            y: headRect.midY - earSize * 0.5,
                                            width: earSize, height: earSize * 1.2)),
                fill: skinShade, width: 2
            )
            strokeFill(
                UIBezierPath(ovalIn: CGRect(x: headRect.maxX - earSize * 0.5,
                                            y: headRect.midY - earSize * 0.5,
                                            width: earSize, height: earSize * 1.2)),
                fill: skinShade, width: 2
            )

            // —— 受气包表情覆盖（随机挑一种，叠在头部下方 1/3）——
            drawGrumpyOverlay(in: headRect, outline: outline)
        }
    }

    // MARK: - 受气包表情覆盖层

    private func drawGrumpyOverlay(in headRect: CGRect, outline: UIColor) {
        let kind = EffigyStyleSpec.GrumpyExpression.allCases.randomElement()!
        let eyeY = headRect.minY + headRect.height * 0.52
        let mouthY = headRect.minY + headRect.height * 0.76
        let cx = headRect.midX
        let eyeGap = headRect.width * 0.22
        let eyeW = headRect.width * 0.11

        outline.setStroke()

        switch kind {
        case .rollEyes:
            // 翻白眼：眼睛是小圆 + 高位圆点
            let lEye = UIBezierPath(ovalIn: CGRect(x: cx - eyeGap - eyeW/2, y: eyeY - eyeW*0.4, width: eyeW, height: eyeW))
            let rEye = UIBezierPath(ovalIn: CGRect(x: cx + eyeGap - eyeW/2, y: eyeY - eyeW*0.4, width: eyeW, height: eyeW))
            UIColor.white.setFill(); lEye.fill(); rEye.fill()
            lEye.lineWidth = 2; lEye.stroke(); rEye.lineWidth = 2; rEye.stroke()
            outline.setFill()
            UIBezierPath(ovalIn: CGRect(x: cx - eyeGap - eyeW*0.25, y: eyeY - eyeW*0.38, width: eyeW*0.5, height: eyeW*0.4)).fill()
            UIBezierPath(ovalIn: CGRect(x: cx + eyeGap - eyeW*0.25, y: eyeY - eyeW*0.38, width: eyeW*0.5, height: eyeW*0.4)).fill()
            // 嘟嘴
            drawPoutMouth(cx: cx, y: mouthY, width: headRect.width * 0.10, outline: outline)

        case .pout:
            drawSulkyEyes(cx: cx, y: eyeY, gap: eyeGap, width: eyeW, outline: outline)
            drawPoutMouth(cx: cx, y: mouthY, width: headRect.width * 0.14, outline: outline)

        case .aggrieved:
            drawSulkyEyes(cx: cx, y: eyeY, gap: eyeGap, width: eyeW, outline: outline)
            // 下弯嘴（委屈）
            let p = UIBezierPath()
            p.move(to: CGPoint(x: cx - headRect.width * 0.10, y: mouthY))
            p.addQuadCurve(to: CGPoint(x: cx + headRect.width * 0.10, y: mouthY),
                           controlPoint: CGPoint(x: cx, y: mouthY + headRect.height * 0.05))
            p.lineWidth = 3
            p.stroke()

        case .dislike:
            drawSulkyEyes(cx: cx, y: eyeY, gap: eyeGap, width: eyeW, outline: outline)
            // 歪嘴斜线
            let p = UIBezierPath()
            p.move(to: CGPoint(x: cx - headRect.width * 0.10, y: mouthY + 3))
            p.addLine(to: CGPoint(x: cx + headRect.width * 0.10, y: mouthY - 4))
            p.lineWidth = 3; p.stroke()

        case .sulky:
            drawSulkyEyes(cx: cx, y: eyeY, gap: eyeGap, width: eyeW, outline: outline)
            // 一字嘴
            let p = UIBezierPath()
            p.move(to: CGPoint(x: cx - headRect.width * 0.10, y: mouthY))
            p.addLine(to: CGPoint(x: cx + headRect.width * 0.10, y: mouthY))
            p.lineWidth = 3; p.stroke()
        }

        // 紧蹙眉毛
        outline.setStroke()
        let lBrow = UIBezierPath()
        lBrow.move(to: CGPoint(x: cx - eyeGap - eyeW*0.8, y: eyeY - eyeW*1.2))
        lBrow.addLine(to: CGPoint(x: cx - eyeGap + eyeW*0.3, y: eyeY - eyeW*0.8))
        lBrow.lineWidth = 3; lBrow.stroke()

        let rBrow = UIBezierPath()
        rBrow.move(to: CGPoint(x: cx + eyeGap + eyeW*0.8, y: eyeY - eyeW*1.2))
        rBrow.addLine(to: CGPoint(x: cx + eyeGap - eyeW*0.3, y: eyeY - eyeW*0.8))
        rBrow.lineWidth = 3; rBrow.stroke()
    }

    private func drawSulkyEyes(cx: CGFloat, y: CGFloat, gap: CGFloat, width: CGFloat, outline: UIColor) {
        // 眯眼：下弯弧
        outline.setStroke()
        let l = UIBezierPath()
        l.move(to: CGPoint(x: cx - gap - width/2, y: y))
        l.addQuadCurve(to: CGPoint(x: cx - gap + width/2, y: y),
                       controlPoint: CGPoint(x: cx - gap, y: y + width * 0.4))
        l.lineWidth = 2.8; l.stroke()

        let r = UIBezierPath()
        r.move(to: CGPoint(x: cx + gap - width/2, y: y))
        r.addQuadCurve(to: CGPoint(x: cx + gap + width/2, y: y),
                       controlPoint: CGPoint(x: cx + gap, y: y + width * 0.4))
        r.lineWidth = 2.8; r.stroke()
    }

    private func drawPoutMouth(cx: CGFloat, y: CGFloat, width: CGFloat, outline: UIColor) {
        let mouth = UIBezierPath(ovalIn: CGRect(x: cx - width/2, y: y - width*0.4, width: width, height: width*0.8))
        UIColor(red: 0.85, green: 0.45, blue: 0.45, alpha: 1.0).setFill()
        mouth.fill()
        outline.setStroke()
        mouth.lineWidth = 2.2
        mouth.stroke()
    }

    // MARK: - Shirt / Shoe / Helpers

    private func drawShirtPath(in rect: CGRect) -> UIBezierPath {
        let w = rect.width, h = rect.height, x = rect.minX, y = rect.minY
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x + w * 0.10, y: y + h * 0.10))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.22, y: y),
                          controlPoint: CGPoint(x: x + w * 0.12, y: y))
        path.addLine(to: CGPoint(x: x + w * 0.42, y: y + h * 0.08))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.58, y: y + h * 0.08),
                          controlPoint: CGPoint(x: x + w * 0.50, y: y + h * 0.22))
        path.addLine(to: CGPoint(x: x + w * 0.78, y: y))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.90, y: y + h * 0.10),
                          controlPoint: CGPoint(x: x + w * 0.88, y: y))
        path.addLine(to: CGPoint(x: x + w * 0.95, y: y + h * 0.95))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.88, y: y + h),
                          controlPoint: CGPoint(x: x + w * 0.93, y: y + h))
        path.addLine(to: CGPoint(x: x + w * 0.12, y: y + h))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.05, y: y + h * 0.95),
                          controlPoint: CGPoint(x: x + w * 0.07, y: y + h))
        path.close()
        return path
    }

    private func drawShoe(in rect: CGRect, fill: UIColor, outline: UIColor) {
        let path = UIBezierPath()
        let w = rect.width, h = rect.height, x = rect.minX, y = rect.minY
        path.move(to: CGPoint(x: x + w * 0.10, y: y))
        path.addLine(to: CGPoint(x: x + w * 0.75, y: y))
        path.addQuadCurve(to: CGPoint(x: x + w, y: y + h * 0.60),
                          controlPoint: CGPoint(x: x + w, y: y + h * 0.10))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.88, y: y + h),
                          controlPoint: CGPoint(x: x + w, y: y + h))
        path.addLine(to: CGPoint(x: x + w * 0.08, y: y + h))
        path.addQuadCurve(to: CGPoint(x: x, y: y + h * 0.50),
                          controlPoint: CGPoint(x: x, y: y + h))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.10, y: y),
                          controlPoint: CGPoint(x: x, y: y))
        path.close()
        fill.setFill(); path.fill()
        outline.setStroke(); path.lineWidth = 2.2; path.stroke()
    }

    private func aspectFillRect(source: CGSize, target: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else { return target }
        let sourceRatio = source.width / source.height
        let targetRatio = target.width / target.height
        if sourceRatio > targetRatio {
            let w = target.height * sourceRatio
            return CGRect(x: target.midX - w / 2, y: target.origin.y, width: w, height: target.height)
        } else {
            let h = target.width / sourceRatio
            return CGRect(x: target.origin.x, y: target.midY - h / 2, width: target.width, height: h)
        }
    }
}
