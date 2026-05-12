// PaperDollCoordinator.swift
// 顶层协调器：原始照片 → 生成整图 → 6 部位切分 → 保存 + 缓存 → 返回给 ViewModel。
//
// 这是 ViewModel 唯一需要调用的入口，内部把 ImageProcessor / BodyPartSegmenter /
// PaperDollGenerationCache / StorageService 串起来。

import Foundation
import UIKit

public protocol PaperDollCoordinating: AnyObject {
    /// 从一张原始照片生成一个完整的 PaperDoll（含分片）。
    /// - Parameters:
    ///   - sourceImage: 用户相册原图
    ///   - effigyID: 上层要关联的纸片人 id（用于建资源子目录）
    ///   - progress: 0…1 进度（任意队列触发）
    ///   - onGeneratorResolved: 报告最终使用的生成器
    /// - Returns: 生成好的 PaperDoll（整图 + 6 部位 PNG + 元数据）
    func buildPaperDoll(
        from sourceImage: UIImage,
        effigyID: UUID,
        progress: @escaping (Double) -> Void,
        onGeneratorResolved: @escaping (EffigyGeneratorIdentifier) -> Void
    ) async throws -> PaperDoll

    func cancel()
}

public final class PaperDollCoordinator: PaperDollCoordinating {

    private let imageProcessor: ImageProcessing
    private let segmenter: BodyPartSegmenting
    private let cache: PaperDollGenerationCaching
    private let baseDirectoryProvider: () -> URL

    public init(
        imageProcessor: ImageProcessing,
        segmenter: BodyPartSegmenting = BodyPartSegmenter(),
        cache: PaperDollGenerationCaching = PaperDollGenerationCache(),
        baseDirectoryProvider: @escaping () -> URL = {
            let docs = FileManager.default
                .urls(for: .documentDirectory, in: .userDomainMask).first!
            let dir = docs.appendingPathComponent("PaperDolls", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
    ) {
        self.imageProcessor = imageProcessor
        self.segmenter = segmenter
        self.cache = cache
        self.baseDirectoryProvider = baseDirectoryProvider
    }

    public func buildPaperDoll(
        from sourceImage: UIImage,
        effigyID: UUID,
        progress: @escaping (Double) -> Void,
        onGeneratorResolved: @escaping (EffigyGeneratorIdentifier) -> Void
    ) async throws -> PaperDoll {

        progress(0.01)

        // 1) 先查缓存（按原图内容哈希）
        let key = await cache.cacheKey(for: sourceImage)
        try Task.checkCancellation()

        let generatedImage: UIImage
        let generatorUsed: EffigyGeneratorIdentifier

        if let hit = cache.lookup(key: key) {
            onGeneratorResolved(hit.generator)
            generatorUsed = hit.generator
            generatedImage = hit.image
            progress(0.60)
        } else {
            // 2) 走完整生成流水线（SD 优先，失败自动降级）
            //    用 actor 隔离 id 的写入，闭包内回调可能来自任意队列
            let idBox = GeneratorIdBox()

            generatedImage = try await imageProcessor.buildPaperEffigyComposite(
                from: sourceImage,
                progress: { p in
                    progress(0.05 + p * 0.55)
                },
                onGeneratorResolved: { id in
                    idBox.set(id)
                    onGeneratorResolved(id)
                }
            )

            generatorUsed = idBox.get() ?? .template
            try? cache.store(image: generatedImage, generator: generatorUsed, key: key)
            progress(0.62)
        }

        try Task.checkCancellation()

        // 3) 切分 6 部位
        let base = baseDirectoryProvider()
        let doll = try await segmenter.segment(
            image: generatedImage,
            effigyID: effigyID,
            baseDirectory: base,
            generator: generatorUsed
        )
        progress(1.0)

        return doll
    }

    public func cancel() {
        imageProcessor.cancel()
    }
}


// MARK: - 线程安全的 generator id 盒子

private final class GeneratorIdBox: @unchecked Sendable {
    private var value: EffigyGeneratorIdentifier?
    private let lock = NSLock()

    func set(_ id: EffigyGeneratorIdentifier) {
        lock.lock(); value = id; lock.unlock()
    }

    func get() -> EffigyGeneratorIdentifier? {
        lock.lock(); defer { lock.unlock() }
        return value
    }
}
