// EffigyGenerating.swift
// Effigy_Generator 协议 + 一期固定视觉规范 + 错误类型。
// 对应 requirements.md Requirement 1 的 Effigy_Style_Spec 与 design.md "2. Image_Processor & Effigy_Generator"。

import Foundation
import UIKit

/// 一期固定的 Q 版纸片公仔视觉规范。
///
/// 任何 `EffigyGenerating` 的实现都 **必须** 保证输出满足这些约束：
/// - 纯 2D 扁平纸片风格、无立体阴影
/// - 柔和闭合卡通描边
/// - Q 版头大身小（头身比 ~1:1 至 1:1.3）
/// - 手脚展开、自然舒展随机姿态
/// - 透明背景、单独抠出主体、无杂物
/// - 受气包表情：讨厌 / 委屈 / 嘟嘴 / 翻白眼 / 闷闷不乐
/// - 尽量还原输入人像的脸型、五官、发型、穿搭主色
public enum EffigyStyleSpec {
    /// 主 prompt —— 给 Stable Diffusion 使用
    public static let positivePrompt = """
    Convert this real person into a cute flat 2D paper doll character.
    Preserve facial features accurately, preserve hairstyle and clothing, keep glasses and accessories,
    chibi proportions with large head and small body, arms and legs fully stretched outward in a natural spread pose,
    flat paper cutout sticker style, soft clean outline, subtle paper texture, kawaii paper puppet,
    annoyed pouting expression, rolling eyes, grumpy bullied feeling, reluctant face,
    centered isolated character, transparent background, PNG sticker border
    """

    /// 负 prompt
    public static let negativePrompt = """
    realistic, 3d render, photograph, photo, anime render, pixar, game character,
    cinematic lighting, dramatic shadow, ambient occlusion, dark horror, scary, gore, blood,
    extra limbs, missing limbs, deformed hands, fused fingers, blurry face, low detail,
    background, scenery, clutter, props, text, watermark, signature, logo
    """

    /// 采样步数（SD 1.5 + LoRA 经验值）
    public static let baseSteps: Int = 20

    /// 无分类引导强度
    public static let cfgScale: Float = 7.5

    /// 输出最短边像素
    public static let minOutputSide: Int = 768

    /// 随机受气包表情的 5 个子类型
    public enum GrumpyExpression: String, CaseIterable {
        case dislike     // 讨厌
        case aggrieved   // 委屈
        case pout        // 嘟嘴
        case rollEyes    // 翻白眼
        case sulky       // 闷闷不乐

        public var chineseName: String {
            switch self {
            case .dislike: return "讨厌"
            case .aggrieved: return "委屈"
            case .pout: return "嘟嘴"
            case .rollEyes: return "翻白眼"
            case .sulky: return "闷闷不乐"
            }
        }
    }
}

/// `EffigyGenerating` 错误
public enum EffigyGenerationError: Error, LocalizedError {
    case notAvailable         // 硬件 / 开关 / 模型就绪性不满足
    case modelMissing         // ODR 模型资源不可用
    case timeout              // 硬超时（90s）
    case cancelled            // 用户取消
    case inferenceFailed(String)
    case segmentationFailed
    case invalidInput

    public var errorDescription: String? {
        switch self {
        case .notAvailable:        return "当前设备或设置不支持 AI 生成"
        case .modelMissing:        return "AI 模型资源尚未就绪"
        case .timeout:             return "AI 生成超时"
        case .cancelled:           return "已取消生成"
        case .inferenceFailed(let m): return "AI 推理失败：\(m)"
        case .segmentationFailed:  return "人像抠像失败"
        case .invalidInput:        return "输入图像无效"
        }
    }
}

/// 纸片公仔生成后端协议。
///
/// - 一期默认实现：`StableDiffusionGenerator`（Core ML + LoRA + IP-Adapter，本机推理）
/// - 一期兜底实现：`TemplateGenerator`（Vision 分割 + 预制身板 + CIFilter）
///
/// 所有实现均 **必须** 满足：
/// - 输出带 alpha 通道
/// - 最短边 ≥ `EffigyStyleSpec.minOutputSide`
/// - 符合 `EffigyStyleSpec` 的全部视觉条款
/// - 纯本机运行，不向任何第三方服务发送数据（Requirement 3.3）
public protocol EffigyGenerating: AnyObject {
    /// 当前后端是否可用（硬件 + 设置 + 模型资源均就绪）
    var isAvailable: Bool { get }

    /// 标识后端类型，供上层提示
    var identifier: EffigyGeneratorIdentifier { get }

    /// 同步生成一张 Q 版纸片公仔
    /// - Parameters:
    ///   - referencePortrait: 已裁剪 / 抠像后的人像（RGB 即可，实现内部会做必要的 alpha 抠像）
    ///   - progress: 0.0…1.0 的进度回调，将会在任意队列上触发
    /// - Returns: 满足 `EffigyStyleSpec` 的结果（带 alpha）
    func generate(referencePortrait: UIImage,
                  progress: @escaping (Double) -> Void) async throws -> UIImage

    /// 取消当前正在进行的任务（支持重复调用）
    func cancel()
}

/// 后端类型标识（用于 UI 降级提示与日志）
public enum EffigyGeneratorIdentifier: String, Equatable {
    case stableDiffusion  // 默认
    case template         // 降级
}
