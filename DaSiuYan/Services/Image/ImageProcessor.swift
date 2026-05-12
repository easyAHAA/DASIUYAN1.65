// ImageProcessor.swift
// 顶层装配器：Vision 人脸 / 人体检测 → 裁剪 → 调度 EffigyGenerator → 纸纹理 / 毛边后处理。
//
// 对应：
//  - requirements.md Requirement 1（尤其是 Effigy_Style_Spec + 1.6 回退策略 + 1.14 进度 / 取消）
//  - design.md "2. Image_Processor & Effigy_Generator"
//
// 回退策略：
//  1) 优先尝试 primary（默认 StableDiffusionGenerator）
//  2) 失败 / 超时 / 不可用 → fallback（默认 TemplateGenerator）
//  3) 顶层加 90s 硬超时；TemplateGenerator 作为永远可用的兜底，理论上不会抛 notAvailable

import Foundation
import UIKit
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - 协议

public protocol ImageProcessing {
    /// Vision 最大面积人脸 / 人体检测
    func detectSubject(in image: UIImage) async throws -> CGRect?

    /// 按归一化矩形裁剪
    func crop(_ image: UIImage, to normalizedRect: CGRect) -> UIImage

    /// 纸纹理 + 毛边 + 轻颗粒后处理（不改变 alpha）
    func applyPaperPostProcess(_ image: UIImage) async throws -> UIImage

    /// 主流水线：输入原始 UIImage，输出最终 Q 版纸片公仔。
    /// - Parameter progress: 0…1 的进度回调（任意队列）
    /// - Parameter onGeneratorResolved: 解析出最终使用的生成器类型后回调，UI 可据此提示"已降级"
    func buildPaperEffigyComposite(
        from image: UIImage,
        progress: @escaping (Double) -> Void,
        onGeneratorResolved: @escaping (EffigyGeneratorIdentifier) -> Void
    ) async throws -> UIImage

    /// 兼容旧调用（不带进度回调）
    func buildPaperEffigyComposite(from image: UIImage) async throws -> UIImage

    /// 旧 API：保留对外契约，内部重定向到 post-process
    func applyPaperStyle(_ image: UIImage) async throws -> UIImage

    /// 取消当前生成任务
    func cancel()
}

public enum ImageProcessingError: Error, LocalizedError {
    case filterFailed
    case allGeneratorsFailed(underlying: Error)
    case timeout

    public var errorDescription: String? {
        switch self {
        case .filterFailed:            return "图像滤镜处理失败"
        case .allGeneratorsFailed(let e): return "纸片公仔生成失败：\(e.localizedDescription)"
        case .timeout:                 return "纸片公仔生成超时"
        }
    }
}

// MARK: - 实现

public final class ImageProcessor: ImageProcessing {

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// 首选后端（默认 SD）
    private let primary: EffigyGenerating

    /// 兜底后端（必须永远可用）
    private let fallback: EffigyGenerating

    /// SD 硬超时（秒），与 Requirement 1.7 一致
    private let hardTimeoutSeconds: UInt64

    public init(
        primary: EffigyGenerating = StableDiffusionGenerator(),
        fallback: EffigyGenerating = TemplateGenerator(),
        hardTimeoutSeconds: UInt64 = 90
    ) {
        self.primary = primary
        self.fallback = fallback
        self.hardTimeoutSeconds = hardTimeoutSeconds
    }

    // MARK: - 主流水线

    public func buildPaperEffigyComposite(
        from image: UIImage,
        progress: @escaping (Double) -> Void,
        onGeneratorResolved: @escaping (EffigyGeneratorIdentifier) -> Void
    ) async throws -> UIImage {

        // 1) 先抠头 / 裁主体作为 reference
        progress(0.02)
        let reference: UIImage
        if let faceRect = try? await detectPrimaryFace(in: image) {
            reference = cropHeadRegion(image, faceRect: faceRect)
        } else if let subj = try? await detectSubject(in: image) {
            reference = crop(image, to: subj)
        } else {
            reference = image
        }
        progress(0.08)

        // 2) 按 primary.isAvailable 决定分支
        let raw: UIImage

        if primary.isAvailable {
            do {
                onGeneratorResolved(primary.identifier)
                raw = try await runWithTimeout(
                    seconds: hardTimeoutSeconds,
                    operation: { [primary] in
                        try await primary.generate(referencePortrait: reference) { p in
                            progress(0.08 + p * 0.80)
                        }
                    },
                    onTimeout: { [primary] in primary.cancel() }
                )
            } catch EffigyGenerationError.cancelled {
                // 用户显式取消 —— 不要回退，直接抛给 UI
                throw CancellationError()
            } catch {
                // primary 失败 / 超时 → 回退兜底后端；primary 的错误不再上抛
                _ = error
                onGeneratorResolved(fallback.identifier)
                raw = try await fallback.generate(referencePortrait: reference) { p in
                    progress(0.08 + p * 0.80)
                }
            }
        } else {
            onGeneratorResolved(fallback.identifier)
            raw = try await fallback.generate(referencePortrait: reference) { p in
                progress(0.08 + p * 0.80)
            }
        }
        progress(0.90)

        // 3) 纸纹理 / 毛边 / 轻颗粒后处理
        let finished = (try? await applyPaperPostProcess(raw)) ?? raw
        progress(1.0)
        return finished
    }

    /// 旧 API：透传 noop 回调
    public func buildPaperEffigyComposite(from image: UIImage) async throws -> UIImage {
        try await buildPaperEffigyComposite(
            from: image,
            progress: { _ in },
            onGeneratorResolved: { _ in }
        )
    }

    public func cancel() {
        primary.cancel()
        fallback.cancel()
    }

    // MARK: - 硬超时 helper

    private func runWithTimeout<T>(
        seconds: UInt64,
        operation: @escaping () async throws -> T,
        onTimeout: @escaping () -> Void
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                onTimeout()
                throw ImageProcessingError.timeout
            }
            guard let first = try await group.next() else {
                throw ImageProcessingError.timeout
            }
            group.cancelAll()
            return first
        }
    }

    // MARK: - Vision 检测

    public func detectSubject(in image: UIImage) async throws -> CGRect? {
        guard let cgImage = image.cgImage else { return nil }
        async let faces = detectFaces(cgImage: cgImage)
        async let humans = detectHumans(cgImage: cgImage)
        let faceRects = (try? await faces) ?? []
        let humanRects = (try? await humans) ?? []
        let all = faceRects + humanRects
        return all.max(by: { $0.width * $0.height < $1.width * $1.height })
    }

    private func detectPrimaryFace(in image: UIImage) async throws -> CGRect? {
        guard let cg = image.cgImage else { return nil }
        let rects = (try? await detectFaces(cgImage: cg)) ?? []
        return rects.max(by: { $0.width * $0.height < $1.width * $1.height })
    }

    private func detectFaces(cgImage: CGImage) async throws -> [CGRect] {
        try await withCheckedThrowingContinuation { cont in
            let req = VNDetectFaceRectanglesRequest { request, error in
                if let error = error { cont.resume(throwing: error); return }
                let rects = (request.results as? [VNFaceObservation])?.map { $0.boundingBox } ?? []
                cont.resume(returning: rects)
            }
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do { try handler.perform([req]) } catch { cont.resume(throwing: error) }
        }
    }

    private func detectHumans(cgImage: CGImage) async throws -> [CGRect] {
        try await withCheckedThrowingContinuation { cont in
            let req = VNDetectHumanRectanglesRequest { request, error in
                if let error = error { cont.resume(throwing: error); return }
                let rects = (request.results as? [VNHumanObservation])?.map { $0.boundingBox } ?? []
                cont.resume(returning: rects)
            }
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do { try handler.perform([req]) } catch { cont.resume(throwing: error) }
        }
    }

    // MARK: - 裁剪

    public func crop(_ image: UIImage, to normalizedRect: CGRect) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)

        let padding: CGFloat = 0.12
        let expanded = normalizedRect.insetBy(dx: -padding, dy: -padding)
        let clipped = expanded.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))

        let rect = CGRect(
            x: clipped.origin.x * w,
            y: (1 - clipped.origin.y - clipped.height) * h,
            width: clipped.width * w,
            height: clipped.height * h
        )
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    /// 裁出"头 + 少许肩颈"的方形区域
    private func cropHeadRegion(_ image: UIImage, faceRect: CGRect) -> UIImage {
        var expanded = faceRect
        expanded = expanded.insetBy(dx: -faceRect.width * 0.45, dy: -faceRect.height * 0.45)
        expanded.origin.y -= faceRect.height * 0.12
        let side = max(expanded.width, expanded.height)
        expanded = CGRect(
            x: expanded.midX - side / 2,
            y: expanded.midY - side / 2,
            width: side, height: side
        ).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return crop(image, to: expanded)
    }

    // MARK: - 纸纹理 / 毛边 后处理

    public func applyPaperPostProcess(_ image: UIImage) async throws -> UIImage {
        try await Task.detached(priority: .userInitiated) { [ciContext] in
            guard let input = CIImage(image: image) else { throw ImageProcessingError.filterFailed }
            let originalExtent = input.extent

            // 1) 轻度色彩调整
            let controls = CIFilter.colorControls()
            controls.inputImage = input
            controls.saturation = 0.92
            controls.brightness = 0.02
            controls.contrast = 1.04
            guard var stage = controls.outputImage else { throw ImageProcessingError.filterFailed }

            // 2) 暖色纸黄蒙版
            let mono = CIFilter.colorMonochrome()
            mono.inputImage = stage
            mono.color = CIColor(red: 0.95, green: 0.86, blue: 0.70)
            mono.intensity = 0.06
            if let out = mono.outputImage { stage = out }

            let cropped = stage.cropped(to: originalExtent)
            guard let cg = ciContext.createCGImage(cropped, from: cropped.extent) else {
                throw ImageProcessingError.filterFailed
            }
            return UIImage(cgImage: cg, scale: image.scale, orientation: .up)
        }.value
    }

    /// 旧 API：语义转成 post-process
    public func applyPaperStyle(_ image: UIImage) async throws -> UIImage {
        try await applyPaperPostProcess(image)
    }
}
