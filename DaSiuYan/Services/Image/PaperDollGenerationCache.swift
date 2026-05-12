// PaperDollGenerationCache.swift
// 用源照片内容哈希（SHA-256，按缩略图像素算）作为 key 缓存整图生成结果。
// 同一张照片二次导入直接命中缓存，跳过 SD 推理。
//
// 缓存目录：Documents/PaperDollCache/{hash}.png + .json（记录 generator / size）。

import Foundation
import UIKit
import CryptoKit

public protocol PaperDollGenerationCaching {
    /// 计算源照片在本缓存里的 key（异步，避免阻塞主线程）
    func cacheKey(for image: UIImage) async -> String

    /// 查询整图生成结果
    func lookup(key: String) -> (image: UIImage, generator: EffigyGeneratorIdentifier)?

    /// 写入整图生成结果
    func store(image: UIImage, generator: EffigyGeneratorIdentifier, key: String) throws

    /// 清空缓存
    func clear() throws
}

public final class PaperDollGenerationCache: PaperDollGenerationCaching {

    private let fileManager = FileManager.default

    public init() {
        try? fileManager.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    private var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    private var cacheDir: URL {
        documentsURL.appendingPathComponent("PaperDollCache", isDirectory: true)
    }

    private struct Meta: Codable {
        let generator: EffigyGeneratorIdentifier
        let width: Int
        let height: Int
        let savedAt: Date
    }

    public func cacheKey(for image: UIImage) async -> String {
        await Task.detached(priority: .utility) {
            let thumb = downsampled(image: image, maxSide: 128)
            guard let data = thumb.pngData() else {
                return UUID().uuidString   // 兜底不复用
            }
            let digest = SHA256.hash(data: data)
            return digest.compactMap { String(format: "%02x", $0) }.joined()
        }.value
    }

    public func lookup(key: String) -> (image: UIImage, generator: EffigyGeneratorIdentifier)? {
        let png = cacheDir.appendingPathComponent("\(key).png")
        let json = cacheDir.appendingPathComponent("\(key).json")
        guard fileManager.fileExists(atPath: png.path),
              let data = try? Data(contentsOf: png),
              let image = UIImage(data: data),
              let metaData = try? Data(contentsOf: json),
              let meta = try? JSONDecoder().decode(Meta.self, from: metaData) else {
            return nil
        }
        return (image, meta.generator)
    }

    public func store(image: UIImage, generator: EffigyGeneratorIdentifier, key: String) throws {
        guard let data = image.pngData() else { return }
        let png = cacheDir.appendingPathComponent("\(key).png")
        try data.write(to: png, options: .atomic)

        let meta = Meta(
            generator: generator,
            width: Int(image.size.width * image.scale),
            height: Int(image.size.height * image.scale),
            savedAt: Date()
        )
        let metaData = try JSONEncoder().encode(meta)
        try metaData.write(to: cacheDir.appendingPathComponent("\(key).json"), options: .atomic)
    }

    public func clear() throws {
        let files = (try? fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)) ?? []
        for f in files {
            try? fileManager.removeItem(at: f)
        }
    }
}

// MARK: - 私有下采样

private func downsampled(image: UIImage, maxSide: CGFloat) -> UIImage {
    let src = image.size
    guard max(src.width, src.height) > maxSide, src.width > 0, src.height > 0 else {
        return image
    }
    let scale = maxSide / max(src.width, src.height)
    let target = CGSize(width: src.width * scale, height: src.height * scale)
    let format = UIGraphicsImageRendererFormat()
    format.opaque = false
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: target, format: format)
    return renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: target))
    }
}
