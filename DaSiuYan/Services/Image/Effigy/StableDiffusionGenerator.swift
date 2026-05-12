// StableDiffusionGenerator.swift
// Effigy_Generator 默认后端：Core ML Stable Diffusion + 纸片公仔 LoRA + IP-Adapter。
//
// 一期实现策略：
//   - 代码侧打桩与真实接线同构，由编译标志 `STABLE_DIFFUSION_ENABLED` 门控
//   - 未启用时 `isAvailable == false`，ImageProcessor 会自动回退到 TemplateGenerator
//   - 启用后需要：
//     1) 在 project.yml 增加 SPM 依赖 `https://github.com/apple/ml-stable-diffusion` 并打开 `STABLE_DIFFUSION_ENABLED`
//     2) 通过 NSBundleResourceRequest 加载 ODR 标签：
//        `sd-base-v1-5`, `paper-effigy-lora`, `ip-adapter`
//     3) 使用 `StableDiffusionPipeline.generateImages` 驱动推理
//
// 对应 design.md "2.1 StableDiffusionGenerator"。

import Foundation
import UIKit
import CoreImage
import Vision
#if canImport(Metal)
import Metal
#endif

#if STABLE_DIFFUSION_ENABLED
import StableDiffusion
import CoreML
#endif

public final class StableDiffusionGenerator: EffigyGenerating {

    public let identifier: EffigyGeneratorIdentifier = .stableDiffusion

    // MARK: - 可用性

    /// 硬件 + 设置 + 模型资源 均就绪才算可用
    public var isAvailable: Bool {
        #if STABLE_DIFFUSION_ENABLED
        return hardwareSupported && userOptIn && modelReady
        #else
        return false
        #endif
    }

    private var hardwareSupported: Bool {
        #if canImport(Metal)
        guard let device = MTLCreateSystemDefaultDevice() else { return false }
        // A14 / M1 及以上：supportsFamily(.apple7)
        if device.supportsFamily(.apple7) == false { return false }
        // 物理内存 ≥ 6 GB
        let mem = ProcessInfo.processInfo.physicalMemory
        if mem < 6 * 1024 * 1024 * 1024 { return false }
        return true
        #else
        return false
        #endif
    }

    /// 运行时读取当前用户偏好（由上层注入的闭包决定），支持开关热切换
    private var userOptIn: Bool { aiGenerationEnabledProvider() }

    private var modelReady: Bool {
        #if STABLE_DIFFUSION_ENABLED
        return pipelineCache != nil
        #else
        return false
        #endif
    }

    // MARK: - 依赖

    /// 运行时查询「AI 生成」开关 —— 由 AppEnvironment 注入 `{ settings.aiGenerationEnabled }`
    private let aiGenerationEnabledProvider: () -> Bool
    private let resourceTags: [String]
    private let minFreeDiskBytes: Int64

    // 缓存加载过的 pipeline（首次推理后再填充）
    #if STABLE_DIFFUSION_ENABLED
    private var pipelineCache: StableDiffusionPipeline?
    #else
    private var pipelineCache: NSObject?
    #endif

    // 取消 token
    private var isCancelled: Bool = false
    private let lock = NSLock()

    // MARK: - 初始化

    public init(
        aiGenerationEnabled: @autoclosure @escaping () -> Bool = true,
        resourceTags: [String] = ["sd-base-v1-5", "paper-effigy-lora", "ip-adapter"],
        minFreeDiskBytes: Int64 = 2 * 1024 * 1024 * 1024
    ) {
        self.aiGenerationEnabledProvider = aiGenerationEnabled
        self.resourceTags = resourceTags
        self.minFreeDiskBytes = minFreeDiskBytes
    }

    // MARK: - 公开 API

    public func generate(
        referencePortrait: UIImage,
        progress: @escaping (Double) -> Void
    ) async throws -> UIImage {

        #if STABLE_DIFFUSION_ENABLED
        resetCancellation()
        try checkAvailability()

        // 1) 请求 ODR 模型资源
        progress(0.02)
        try await ensureModelResources()
        try throwIfCancelled()

        // 2) Vision 抠人像 → 送 IP-Adapter 作参考
        progress(0.08)
        let portraitCutout = try await segmentPerson(in: referencePortrait)
        try throwIfCancelled()

        // 3) 加载 pipeline（仅首次）
        progress(0.15)
        let pipeline = try await loadPipelineIfNeeded()
        try throwIfCancelled()

        // 4) 驱动推理
        let image = try await runPipeline(
            pipeline: pipeline,
            reference: portraitCutout,
            progressHandler: { step, total in
                let base = 0.2
                let span = 0.7
                let p = base + span * Double(step) / Double(max(1, total))
                progress(p)
            }
        )
        try throwIfCancelled()

        // 5) 输出后再做一次人像分割，强制写回 alpha 以保证透明背景
        progress(0.92)
        let transparent = try await writeAlphaByPersonSegmentation(image)

        progress(1.0)
        return transparent
        #else
        throw EffigyGenerationError.notAvailable
        #endif
    }

    public func cancel() {
        lock.lock()
        isCancelled = true
        lock.unlock()
    }

    // MARK: - 私有

    private func resetCancellation() {
        lock.lock(); isCancelled = false; lock.unlock()
    }

    private func throwIfCancelled() throws {
        lock.lock(); let c = isCancelled; lock.unlock()
        if c { throw EffigyGenerationError.cancelled }
    }

    private func checkAvailability() throws {
        guard hardwareSupported else { throw EffigyGenerationError.notAvailable }
        guard userOptIn else { throw EffigyGenerationError.notAvailable }
        // 磁盘检查
        if let free = freeDiskSpaceBytes(), free < minFreeDiskBytes {
            throw EffigyGenerationError.modelMissing
        }
    }

    private func freeDiskSpaceBytes() -> Int64? {
        let url = URL(fileURLWithPath: NSHomeDirectory() as String)
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return free
    }

    #if STABLE_DIFFUSION_ENABLED

    /// 通过 On-Demand Resources 获取 .mlmodelc 目录
    private func ensureModelResources() async throws {
        let request = NSBundleResourceRequest(tags: Set(resourceTags))
        request.loadingPriority = NSBundleResourceRequestLoadingPriorityUrgent

        let available = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            request.conditionallyBeginAccessingResources { resourcesAvailable in
                cont.resume(returning: resourcesAvailable)
            }
        }

        if !available {
            do {
                try await request.beginAccessingResources()
            } catch {
                throw EffigyGenerationError.modelMissing
            }
        }
    }

    /// 加载 StableDiffusionPipeline
    private func loadPipelineIfNeeded() async throws -> StableDiffusionPipeline {
        if let cached = pipelineCache { return cached }

        guard let resourceURL = Bundle.main.url(
            forResource: "sd-base-v1-5",
            withExtension: nil
        ) else {
            throw EffigyGenerationError.modelMissing
        }

        do {
            let config = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine
            let pipeline = try StableDiffusionPipeline(
                resourcesAt: resourceURL,
                controlNet: [],
                configuration: config,
                disableSafety: false,
                reduceMemory: true
            )
            try pipeline.loadResources()
            pipelineCache = pipeline
            return pipeline
        } catch {
            throw EffigyGenerationError.inferenceFailed(error.localizedDescription)
        }
    }

    /// 运行 Stable Diffusion 推理
    private func runPipeline(
        pipeline: StableDiffusionPipeline,
        reference: UIImage,
        progressHandler: @escaping (Int, Int) -> Void
    ) async throws -> UIImage {

        var config = StableDiffusionPipeline.Configuration(prompt: EffigyStyleSpec.positivePrompt)
        config.negativePrompt = EffigyStyleSpec.negativePrompt
        config.stepCount = EffigyStyleSpec.baseSteps
        config.seed = UInt32.random(in: 0...UInt32.max)
        config.guidanceScale = EffigyStyleSpec.cfgScale
        config.schedulerType = .dpmSolverMultistepScheduler
        // TODO: 一期启用后，把 reference 的 embedding 注入 IP-Adapter 路径
        _ = reference

        let totalSteps = config.stepCount
        let cgOutput = try pipeline.generateImages(configuration: config) { progressInfo in
            progressHandler(progressInfo.step, totalSteps)
            // 在采样步之间检查取消
            self.lock.lock(); let c = self.isCancelled; self.lock.unlock()
            return !c
        }

        guard let first = cgOutput.first, let cg = first else {
            throw EffigyGenerationError.inferenceFailed("pipeline returned no image")
        }

        return UIImage(cgImage: cg)
    }
    #endif

    // MARK: - 人像分割（写回 alpha）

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
                guard let out = applyAlphaMask(mask, to: cg, scale: image.scale) else {
                    cont.resume(throwing: EffigyGenerationError.segmentationFailed); return
                }
                cont.resume(returning: out)
            } catch {
                cont.resume(throwing: EffigyGenerationError.segmentationFailed)
            }
        }
    }

    /// 对已生成的 SD 输出，再跑一次人像分割，保证背景完全透明
    private func writeAlphaByPersonSegmentation(_ image: UIImage) async throws -> UIImage {
        try await segmentPerson(in: image)
    }

    private func applyAlphaMask(_ mask: CVPixelBuffer, to cgImage: CGImage, scale: CGFloat) -> UIImage? {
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

        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        guard let output = filter?.outputImage,
              let cg = ctx.createCGImage(output, from: output.extent) else {
            return nil
        }
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }
}
