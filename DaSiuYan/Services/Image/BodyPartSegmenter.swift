// BodyPartSegmenter.swift
// 把一张已生成好的 Q 版纸片公仔整图，切成 6 张带 alpha 的 PNG：头 / 左臂 / 右臂 / 躯干 / 左腿 / 右腿，
// 并附上每个部位的归一化 frame、中心点与关节锚点（用于 SpriteKit 骨骼组装）。
//
// 策略：
//   1) 先找人像分割 alpha mask → 得到主体 bounding box
//   2) 用 VNDetectFaceLandmarksRequest 找脸 → 定位头部顶点、下巴位置
//   3) 用 VNDetectHumanBodyPoseRequest（iOS 14+）拿 17 个关节点；若失败用启发式比例
//   4) 基于关键点切出 6 个矩形，保留 alpha，分别写入 Documents/PaperDolls/{id}/
//
// 注意：AI 生成的 chibi 插画在 Vision 人体姿态检测上命中率不稳，所以二级降级是纯比例模板。
// 这对 SpriteKit 打击体验够用，因为命中只要落在大致区域即可。

import Foundation
import UIKit
import Vision
import CoreImage

public protocol BodyPartSegmenting {
    /// 对整图做切分，输出 6 部位的分片（PNG 文件已落盘）。
    /// - Parameters:
    ///   - image: `ImageProcessor.buildPaperEffigyComposite` 返回的整图（带 alpha）
    ///   - effigyID: 关联的纸片人 id，用于在沙盒里建立目录
    ///   - baseDirectory: 写入 PNG 的根目录（相对 Documents/ 的路径需由上层转换）
    /// - Returns: `PaperDoll`（含 6 个部位元数据）
    func segment(
        image: UIImage,
        effigyID: UUID,
        baseDirectory: URL,
        generator: EffigyGeneratorIdentifier
    ) async throws -> PaperDoll
}

public enum BodyPartSegmentationError: Error, LocalizedError {
    case invalidImage
    case segmentationFailed
    case ioFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidImage: return "图像无效"
        case .segmentationFailed: return "身体部位切分失败"
        case .ioFailed(let m): return "文件写入失败：\(m)"
        }
    }
}

public final class BodyPartSegmenter: BodyPartSegmenting {

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let fileManager = FileManager.default

    public init() {}

    // MARK: - 公开 API

    public func segment(
        image: UIImage,
        effigyID: UUID,
        baseDirectory: URL,
        generator: EffigyGeneratorIdentifier
    ) async throws -> PaperDoll {

        guard let cg = image.cgImage else { throw BodyPartSegmentationError.invalidImage }
        let imageSize = CGSize(width: cg.width, height: cg.height)

        // 1) 主体 bounding box（人像分割）
        let subjectRect = (try? await detectSubjectBounds(cg: cg)) ?? CGRect(x: 0, y: 0, width: 1, height: 1)

        // 2) 脸矩形（归一化，Vision 坐标系 y 向上）
        let faceRectNormalized = (try? await detectFace(cg: cg))

        // 3) 人体关键点（可能失败 → nil）
        let pose = (try? await detectBodyPose(cg: cg))

        // 4) 得到 6 个归一化 UIKit 矩形（y 向下）+ 中心 + 关节锚点
        let layout = buildLayout(
            imageSize: imageSize,
            subjectRectVisionNormalized: subjectRect,
            faceRectVisionNormalized: faceRectNormalized,
            pose: pose
        )

        // 5) 为 effigy 建目录
        let dir = baseDirectory.appendingPathComponent(effigyID.uuidString, isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

        // 6) 先写整图
        let fullPathURL = dir.appendingPathComponent("full.png")
        guard let fullData = image.pngData() else {
            throw BodyPartSegmentationError.ioFailed("PNG encode failed")
        }
        try fullData.write(to: fullPathURL, options: .atomic)

        // 7) 按部位切片并写 PNG
        var parts: [PaperDollPart] = []
        for kind in PaperDollBodyPart.allCases {
            guard let box = layout.frames[kind],
                  let center = layout.centers[kind],
                  let joint = layout.joints[kind] else { continue }

            guard let pieceImage = cropAlpha(
                cgImage: cg,
                imageSize: imageSize,
                normalizedUIKitRect: box
            ) else { continue }

            let fileURL = dir.appendingPathComponent("\(kind.rawValue).png")
            guard let data = pieceImage.pngData() else { continue }
            try? data.write(to: fileURL, options: .atomic)

            let rel = relativeDocumentsPath(of: fileURL)
            parts.append(PaperDollPart(
                kind: kind,
                imageRelativePath: rel,
                normalizedFrame: box,
                normalizedCenter: center,
                jointAnchor: joint
            ))
        }

        guard parts.count == PaperDollBodyPart.allCases.count else {
            throw BodyPartSegmentationError.segmentationFailed
        }

        let fullRel = relativeDocumentsPath(of: fullPathURL)
        return PaperDoll(
            effigyID: effigyID,
            fullImageRelativePath: fullRel,
            imageSize: imageSize,
            parts: parts,
            generator: generator
        )
    }

    // MARK: - Vision helpers

    /// 人像分割 → 返回整图中非透明主体的 bounding box（Vision 坐标 y 向上，归一化）。
    private func detectSubjectBounds(cg: CGImage) async throws -> CGRect {
        if #available(iOS 15.0, *) {
            return try await withCheckedThrowingContinuation { cont in
                let req = VNGeneratePersonSegmentationRequest()
                req.qualityLevel = .fast
                req.outputPixelFormat = kCVPixelFormatType_OneComponent8
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                do {
                    try handler.perform([req])
                    if let mask = req.results?.first?.pixelBuffer,
                       let bounds = self.boundingRect(ofMask: mask) {
                        cont.resume(returning: bounds)
                    } else {
                        cont.resume(returning: CGRect(x: 0, y: 0, width: 1, height: 1))
                    }
                } catch {
                    cont.resume(returning: CGRect(x: 0, y: 0, width: 1, height: 1))
                }
            }
        } else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
    }

    /// 对分割 mask 算非零像素的包围盒（Vision 归一化，y 向上）。
    private func boundingRect(ofMask mask: CVPixelBuffer) -> CGRect? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }

        let w = CVPixelBufferGetWidth(mask)
        let h = CVPixelBufferGetHeight(mask)
        let bpr = CVPixelBufferGetBytesPerRow(mask)
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        var minX = w, minY = h, maxX = -1, maxY = -1
        let stride = max(1, min(w, h) / 128) // 下采样加速
        var y = 0
        while y < h {
            var x = 0
            while x < w {
                if ptr[y * bpr + x] > 64 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
                x += stride
            }
            y += stride
        }

        guard maxX > 0, maxY > 0 else { return nil }
        // Vision 归一化，y 从底部起
        let nx = CGFloat(minX) / CGFloat(w)
        let nw = CGFloat(maxX - minX) / CGFloat(w)
        let ny = 1 - CGFloat(maxY) / CGFloat(h)
        let nh = CGFloat(maxY - minY) / CGFloat(h)
        return CGRect(x: nx, y: ny, width: nw, height: nh)
    }

    /// 最大脸 bounding box（Vision 归一化 y 向上）
    private func detectFace(cg: CGImage) async throws -> CGRect? {
        try await withCheckedThrowingContinuation { cont in
            let req = VNDetectFaceRectanglesRequest { request, error in
                if let error = error { cont.resume(throwing: error); return }
                let rects = (request.results as? [VNFaceObservation])?.map { $0.boundingBox } ?? []
                cont.resume(returning: rects.max(by: { $0.width * $0.height < $1.width * $1.height }))
            }
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            do { try handler.perform([req]) } catch { cont.resume(throwing: error) }
        }
    }

    /// 人体姿态（iOS 14+），Vision 归一化 y 向上。返回的是关节点字典。
    @available(iOS 14.0, *)
    private func detectBodyPose(cg: CGImage) async throws -> [VNHumanBodyPoseObservation.JointName: CGPoint]? {
        try await withCheckedThrowingContinuation { cont in
            let req = VNDetectHumanBodyPoseRequest { request, error in
                if let error = error { cont.resume(throwing: error); return }
                guard let observation = (request.results as? [VNHumanBodyPoseObservation])?.first else {
                    cont.resume(returning: nil); return
                }
                var map: [VNHumanBodyPoseObservation.JointName: CGPoint] = [:]
                if let all = try? observation.recognizedPoints(.all) {
                    for (name, point) in all where point.confidence > 0.2 {
                        map[name] = CGPoint(x: point.location.x, y: point.location.y)
                    }
                }
                cont.resume(returning: map.isEmpty ? nil : map)
            }
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            do { try handler.perform([req]) } catch { cont.resume(returning: nil) }
        }
    }

    // MARK: - Layout 计算

    /// 把 Vision 空间的点 / 矩形转为 UIKit 归一化坐标（y 向下）。
    private func vTouUIKit(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.origin.x, y: 1 - rect.origin.y - rect.height, width: rect.width, height: rect.height)
    }

    private func vTouIKit(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: 1 - p.y)
    }

    private struct Layout {
        var frames: [PaperDollBodyPart: CGRect] = [:]
        var centers: [PaperDollBodyPart: CGPoint] = [:]
        var joints: [PaperDollBodyPart: CGPoint] = [:]
    }

    private func buildLayout(
        imageSize: CGSize,
        subjectRectVisionNormalized: CGRect,
        faceRectVisionNormalized: CGRect?,
        pose: [VNHumanBodyPoseObservation.JointName: CGPoint]?
    ) -> Layout {
        var layout = Layout()

        // 1) 主体 UIKit 归一化包围盒 + 1%~4% 外扩，方便把描边吃进来
        let subjUI = vTouIKit(rect: subjectRectVisionNormalized).insetBy(dx: -0.01, dy: -0.01)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))

        // 2) 优先用脸矩形定头部；找不到就按"主体顶端到 35% 比例"兜底
        let headFrame: CGRect
        if let faceV = faceRectVisionNormalized {
            let face = vTouIKit(rect: faceV)
            // 头部比脸大：向上留发际，向下留下巴，向左右留耳朵
            let padX = face.width * 0.35
            let padTop = face.height * 0.55
            let padBottom = face.height * 0.20
            headFrame = CGRect(
                x: max(subjUI.minX, face.minX - padX),
                y: max(subjUI.minY, face.minY - padTop),
                width: min(subjUI.width, face.width + padX * 2),
                height: face.height + padTop + padBottom
            ).intersection(subjUI)
        } else {
            let h = subjUI.height * 0.32
            headFrame = CGRect(x: subjUI.minX, y: subjUI.minY, width: subjUI.width, height: h)
        }
        layout.frames[.head] = headFrame
        layout.centers[.head] = CGPoint(x: headFrame.midX, y: headFrame.midY)
        // 颈根锚点：头部底边中点
        layout.joints[.head] = CGPoint(x: headFrame.midX, y: headFrame.maxY)

        // 3) 躯干 = 头部下方 → 腰线
        let torsoTop = headFrame.maxY
        let torsoBottom: CGFloat
        if let pose = pose,
           let lh = pose[.leftHip],
           let rh = pose[.rightHip] {
            let hipY = vTouIKit(p: CGPoint(x: (lh.x + rh.x) / 2, y: (lh.y + rh.y) / 2)).y
            torsoBottom = min(subjUI.maxY - subjUI.height * 0.02, max(torsoTop + subjUI.height * 0.15, hipY))
        } else {
            torsoBottom = torsoTop + subjUI.height * 0.36
        }
        let torsoFrame = CGRect(
            x: subjUI.minX + subjUI.width * 0.25,
            y: torsoTop,
            width: subjUI.width * 0.50,
            height: max(0.05, torsoBottom - torsoTop)
        ).intersection(subjUI)
        layout.frames[.torso] = torsoFrame
        layout.centers[.torso] = CGPoint(x: torsoFrame.midX, y: torsoFrame.midY)
        // 躯干连头：顶边中点；作为 root 自己的 anchor 取中心
        layout.joints[.torso] = CGPoint(x: torsoFrame.midX, y: torsoFrame.midY)

        // 4) 手臂：平展姿态，水平横跨躯干左右两侧
        let armY = torsoTop + (torsoBottom - torsoTop) * 0.18
        let armHeight = (torsoBottom - torsoTop) * 0.42

        let leftArmEnd = pose.flatMap { p -> CGPoint? in
            if let lw = p[.leftWrist] { return vTouIKit(p: CGPoint(x: lw.x, y: lw.y)) }
            return nil
        } ?? CGPoint(x: subjUI.minX + 0.005, y: armY + armHeight / 2)

        let rightArmEnd = pose.flatMap { p -> CGPoint? in
            if let rw = p[.rightWrist] { return vTouIKit(p: CGPoint(x: rw.x, y: rw.y)) }
            return nil
        } ?? CGPoint(x: subjUI.maxX - 0.005, y: armY + armHeight / 2)

        let leftArmFrame = CGRect(
            x: min(leftArmEnd.x, torsoFrame.minX),
            y: armY,
            width: max(torsoFrame.minX - leftArmEnd.x, subjUI.width * 0.15),
            height: armHeight
        ).intersection(subjUI)
        let rightArmFrame = CGRect(
            x: torsoFrame.maxX,
            y: armY,
            width: max(rightArmEnd.x - torsoFrame.maxX, subjUI.width * 0.15),
            height: armHeight
        ).intersection(subjUI)

        layout.frames[.leftArm] = leftArmFrame
        layout.frames[.rightArm] = rightArmFrame
        layout.centers[.leftArm] = CGPoint(x: leftArmFrame.midX, y: leftArmFrame.midY)
        layout.centers[.rightArm] = CGPoint(x: rightArmFrame.midX, y: rightArmFrame.midY)
        // 肩关节：靠近躯干那一端的中点
        layout.joints[.leftArm] = CGPoint(x: leftArmFrame.maxX, y: leftArmFrame.midY)
        layout.joints[.rightArm] = CGPoint(x: rightArmFrame.minX, y: rightArmFrame.midY)

        // 5) 腿：躯干底边 → 主体底边；以躯干中轴分左右
        let legTop = torsoBottom
        let legBottom = subjUI.maxY
        let legHeight = legBottom - legTop

        let leftLegFrame = CGRect(
            x: torsoFrame.minX,
            y: legTop,
            width: torsoFrame.width / 2 + subjUI.width * 0.02,
            height: legHeight
        ).intersection(subjUI)
        let rightLegFrame = CGRect(
            x: torsoFrame.midX - subjUI.width * 0.02,
            y: legTop,
            width: torsoFrame.width / 2 + subjUI.width * 0.02,
            height: legHeight
        ).intersection(subjUI)

        layout.frames[.leftLeg] = leftLegFrame
        layout.frames[.rightLeg] = rightLegFrame
        layout.centers[.leftLeg] = CGPoint(x: leftLegFrame.midX, y: leftLegFrame.midY)
        layout.centers[.rightLeg] = CGPoint(x: rightLegFrame.midX, y: rightLegFrame.midY)
        // 胯关节：腿顶边靠近中线的点
        layout.joints[.leftLeg] = CGPoint(x: leftLegFrame.maxX, y: leftLegFrame.minY)
        layout.joints[.rightLeg] = CGPoint(x: rightLegFrame.minX, y: rightLegFrame.minY)

        return layout
    }

    // 命名空间转换（与上面的 helpers 保持一致）
    private func vTouIKit(rect: CGRect) -> CGRect { vTouUIKit(rect) }
    private func vTouIKit(p: CGPoint) -> CGPoint { vTouIKit(p) }

    // MARK: - 裁剪与写盘

    /// 对整图以 alpha 感知方式裁剪一个归一化 UIKit 矩形，返回带 alpha 的 UIImage。
    private func cropAlpha(cgImage: CGImage, imageSize: CGSize, normalizedUIKitRect: CGRect) -> UIImage? {
        let pixelRect = CGRect(
            x: normalizedUIKitRect.origin.x * imageSize.width,
            y: normalizedUIKitRect.origin.y * imageSize.height,
            width: normalizedUIKitRect.width * imageSize.width,
            height: normalizedUIKitRect.height * imageSize.height
        ).integral

        let safeRect = pixelRect.intersection(CGRect(origin: .zero, size: imageSize))
        guard safeRect.width >= 1, safeRect.height >= 1,
              let piece = cgImage.cropping(to: safeRect) else { return nil }
        return UIImage(cgImage: piece)
    }

    private func relativeDocumentsPath(of url: URL) -> String {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        let full = url.path
        let base = docs.path
        if full.hasPrefix(base) {
            var rel = String(full.dropFirst(base.count))
            if rel.hasPrefix("/") { rel.removeFirst() }
            return rel
        }
        return url.lastPathComponent
    }
}
