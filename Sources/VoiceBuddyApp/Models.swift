import AudioCommon
import CohereTranscribeASR
import Foundation
import Qwen3ASR
import SpeechVAD
import Qwen3Chat
import VoiceBuddyCore
import WhisperASR

public struct SpeechModelSpec: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let size: String
    public let quantization: String
    public let latency: String
    public let speedRating: Int
    public let languagesZh: String
    public let languagesEn: String
    public let accuracyScore: String
    public let accuracyScoreEn: String
    public let memoryUsage: String
    public let bestForZh: String
    public let bestForEn: String
    public let description: String
    public let descriptionEn: String

    public static let allModels: [SpeechModelSpec] = [
        SpeechModelSpec(
            id: "qwen-asr-0.6b",
            name: "Qwen 3 ASR 0.6B",
            size: "960 MB",
            quantization: "MLX 8-bit",
            latency: "200~400ms",
            speedRating: 4,
            languagesZh: "中文、英文、中英双语混说",
            languagesEn: "Chinese, English, Mixed Speech",
            accuracyScore: "98 分 · 中英混说日常首选",
            accuracyScoreEn: "98 / 100 · Best for Chinglish",
            memoryUsage: "约 1.0 GB 统一内存",
            bestForZh: "日常快速打字、中英夹杂沟通，低资源消耗平衡首选",
            bestForEn: "Daily chat, Chinglish conversation, low memory footprint",
            description: "极速轻量 · 推荐日常快速听写与中英混说，显存占用极低，平衡首选",
            descriptionEn: "Fast & lightweight · Best for daily dictation & Chinglish, minimal memory footprint"
        ),
        SpeechModelSpec(
            id: "qwen-asr-1.7b",
            name: "Qwen 3 ASR 1.7B",
            size: "1.7 GB",
            quantization: "MLX 8-bit",
            latency: "500~900ms",
            speedRating: 3,
            languagesZh: "中英双语、专业术语、多国语种",
            languagesEn: "Chinese, English, Jargon, Global",
            accuracyScore: "99 分 · 专业术语与长句旗舰",
            accuracyScoreEn: "99 / 100 · Flagship for Jargon & Complex Speech",
            memoryUsage: "约 1.8 GB 统一内存",
            bestForZh: "长篇正式讲座、编程代码术语、学术论文等严谨听写",
            bestForEn: "Formal speeches, code dictation, academic and technical terms",
            description: "高精旗舰 · 适合长句、专业学术与编程术语，多语种更严谨细腻",
            descriptionEn: "Flagship precision · Highly accurate for long sentences, technical terms, and multilingual speech"
        ),
        SpeechModelSpec(
            id: "cohere-transcribe-2-nano",
            name: "Cohere Transcribe 2 Nano",
            size: "~510 MB",
            quantization: "MLX 8-bit",
            latency: "100~250ms",
            speedRating: 5,
            languagesZh: "14 语种自动识别（中、英、日、韩及主流欧语）",
            languagesEn: "14 Languages Auto-Detect (ZH, EN, JA, KO & European)",
            accuracyScore: "98 分 · 轻量多语与原生去口癖",
            accuracyScoreEn: "98 / 100 · Lightweight Multilingual & Clean Mode",
            memoryUsage: "约 1.2 GB 统一内存",
            bestForZh: "英文/欧语、中英混说、自动语种识别，且内置原生去口癖干净输出",
            bestForEn: "English/European, code-switching, auto language detection & built-in clean mode",
            description: "轻量多语 · 450M 参数支持 14 语种自动识别与原生去口癖，速度快、体积小",
            descriptionEn: "Lightweight multilingual · 450M params, 14 languages auto-detect & built-in clean transcript mode"
        ),
        SpeechModelSpec(
            id: "cohere-transcribe-2-2b",
            name: "Cohere Transcribe 2 (2B)",
            size: "~2.2 GB",
            quantization: "MLX 8-bit",
            latency: "300~700ms",
            speedRating: 3,
            languagesZh: "14 语种自动识别（中、英、日、韩及主流欧语）",
            languagesEn: "14 Languages Auto-Detect (ZH, EN, JA, KO & European)",
            accuracyScore: "99 分 · 多语种与远场抗噪旗舰",
            accuracyScoreEn: "99 / 100 · Flagship Multilingual & Far-Field ASR",
            memoryUsage: "约 2.6 GB 统一内存",
            bestForZh: "高精英文/欧语/多语混说、远场或嘈杂环境听写与原生干净输出",
            bestForEn: "High-accuracy English/European/mixed speech, far-field audio & clean output",
            description: "多语旗舰 · 2B 参数开源高精度榜首，支持 14 语种自动识别与原生去口癖",
            descriptionEn: "Multilingual flagship · 2B params top open-weight ASR, 14 languages auto-detect & clean mode"
        ),
        SpeechModelSpec(
            id: "whisper-large-v3-turbo",
            name: "Whisper Large v3 Turbo",
            size: "980 MB",
            quantization: "CoreML",
            latency: "300~600ms",
            speedRating: 4,
            languagesZh: "全球 90+ 语言全覆盖、专业纯英文",
            languagesEn: "90+ Global Languages, Native English",
            accuracyScore: "99 分 · 跨国语言与专业英文霸主",
            accuracyScoreEn: "99 / 100 · SOTA for 90+ Global Languages",
            memoryUsage: "约 1.0 GB 统一内存",
            bestForZh: "国际跨国会议、多语种互译办公、纯英文与专业学术场景",
            bestForEn: "Global meetings, multilingual dictation, and professional English",
            description: "多语旗舰 · 全球 90+ 语言高精听写（首次载入需神经引擎编译约 1~2 分钟，仅一次，后续秒开）",
            descriptionEn: "Multilingual flagship · 90+ languages (First load requires Neural Engine compilation ~1-2 mins, once only, instant thereafter)"
        ),
        SpeechModelSpec(
            id: "sensevoice-small",
            name: "SenseVoice Small",
            size: "230 MB",
            quantization: "CoreML",
            latency: "30~80ms (极速瞬时)",
            speedRating: 5,
            languagesZh: "普通话、粤语、英语、日语、韩语",
            languagesEn: "Mandarin, Cantonese, English, Japanese, Korean",
            accuracyScore: "96 分 · 毫秒级非自回归极速响应",
            accuracyScoreEn: "96 / 100 · Sub-100ms ultra-fast non-autoregressive",
            memoryUsage: "约 250 MB (超低显存)",
            bestForZh: "说话松开按键秒上屏！8GB 内存设备与粤语、日韩语首选",
            bestForEn: "Instant output on key release! Best for 8GB Macs, Cantonese, Japanese, and Korean",
            description: "毫秒极速 · 阿里 FunASR 出品，松键秒上屏，中英粤日韩五语首选，超低显存",
            descriptionEn: "Ultra-fast response · Alibaba FunASR, instant output on key release, ZH/EN/YUE/JA/KO, tiny footprint"
        ),
        SpeechModelSpec(
            id: "apple-speech",
            name: "Apple Speech (系统内置)",
            size: "0 MB (免下载)",
            quantization: "系统原生",
            latency: "100~200ms",
            speedRating: 4,
            languagesZh: "普通话、英语等系统语言",
            languagesEn: "Mandarin, English & System Locales",
            accuracyScore: "90 分 · 开箱即用免下载等待",
            accuracyScoreEn: "90 / 100 · Built-in zero-wait dictation",
            memoryUsage: "近乎 0 MB (系统共享)",
            bestForZh: "依赖系统「听写」开启；免等待下载、离线无网兜底、0 磁盘占用",
            bestForEn: "Requires macOS Dictation enabled; zero download waiting & 0 MB disk footprint",
            description: "系统内置 · 依赖 macOS 听写服务开启，0 磁盘占用，免下载即刻可用",
            descriptionEn: "macOS built-in · Requires macOS Dictation enabled, 0 MB download & disk footprint"
        )
    ]
}

public struct TextModelSpec: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let size: String
    public let quantization: String
    public let description: String
    public let descriptionEn: String

    public static let allModels: [TextModelSpec] = [
        TextModelSpec(
            id: "qwen35-text-0.8b-int5",
            name: "Qwen 3.5 0.8B",
            size: "494 MB",
            quantization: "INT5",
            description: "极速轻量 · 显存占用极低，推荐日常快速听写与标点整理",
            descriptionEn: "Ultra-lightweight · Minimal memory footprint, recommended for fast dictation and punctuation"
        ),
        TextModelSpec(
            id: "qwen35-text-0.8b-int8",
            name: "Qwen 3.5 0.8B",
            size: "763 MB",
            quantization: "INT8",
            description: "高精量化 · 表达更加严谨细腻，推荐正式长文与重写润色",
            descriptionEn: "Higher precision · Rigorous and nuanced phrasing, recommended for long-form rewrite and polishing"
        ),
        TextModelSpec(
            id: "qwen3-text-1.7b-4bit",
            name: "Qwen 3 1.7B",
            size: "923 MB",
            quantization: "4-bit",
            description: "逻辑进阶 · Dense 架构，倒装句理顺与口语重构更自然，理解力强",
            descriptionEn: "Advanced logic · Dense transformer, natural spoken-syntax cleanup and strong comprehension"
        ),
        TextModelSpec(
            id: "qwen3-text-4b-4bit",
            name: "Qwen 3 4B",
            size: "2.26 GB",
            quantization: "4-bit",
            description: "深度重写 · 旗舰级指令遵循，深度段落逻辑重构与书面文风润色",
            descriptionEn: "Deep rewrite · Flagship instruction following, structural rewriting and polished prose"
        )
    ]
}

actor LocalModels: TranscriptionEngine, SpeechDetector, TextRefinementEngine {
    private static let cohereV2AdditionalFiles = ["tokenizer.json", "tokenizer_config.json", "processor_config.json"]

    private var asr: Qwen3ASRModel?
    private var cohere: CohereTranscribeV2Model?
    private var whisper: WhisperASRModel?
    private var senseVoice: SenseVoiceASRModel?
    private var appleSpeech: AppleSpeechEngine?
    private var vad: SileroVADModel?
    private var qwen35Editor: Qwen35MLXChat?
    private var denseEditor: Qwen3DenseChat?
    private var selectedID = ""
    private var selectedEditorID = ""
    private let root: URL
    init(root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("VoiceBuddy/Models", isDirectory: true)) {
        self.root = root
    }
    private func directory(_ name: String) -> URL { root.appendingPathComponent(name, isDirectory: true) }
    private func cohereHFModelId(_ id: String) -> String {
        id.contains("2b")
            ? "aufklarer/Cohere-Transcribe-2-2B-MLX-8bit"
            : "aufklarer/Cohere-Transcribe-2-Nano-MLX-8bit"
    }
    private func speechDirectory(_ id: String) -> URL {
        if id.contains("cohere") {
            return directory(id.contains("2b") ? "cohere-transcribe-2-2b" : "cohere-transcribe-2-nano")
        }
        if id.contains("sensevoice") {
            return directory("sensevoice-small")
        }
        if id.contains("whisper") {
            return directory("whisper-large-v3-turbo")
        }
        return directory(id.contains("1.7") ? "qwen-asr-1.7b" : "qwen-asr-0.6b")
    }
    private func textDirectory(_ id: String) -> URL { directory(id) }

    func isSpeechModelCached(id: String) -> Bool {
        if id == "apple-speech" {
            return true
        }
        let dir = speechDirectory(id)
        let vadDir = directory("silero-vad")
        let vadCached = hasSafetensors(in: vadDir)
        if id.contains("cohere") {
            return hasCohereV2Bundle(in: dir) && vadCached
        }
        if id.contains("sensevoice") {
            return SenseVoiceASRModel.hasCompleteBundle(in: dir) && vadCached
        }
        if id.contains("whisper") {
            return hasWhisperBundle(in: dir) && vadCached
        }
        return hasSafetensors(in: dir) && vadCached
    }

    private func hasCohereV2Bundle(in dir: URL) -> Bool {
        let required = ["config.json", "processor_config.json", "tokenizer.json", "tokenizer_config.json"]
        let fm = FileManager.default
        func isNonEmptyFile(_ relativePath: String) -> Bool {
            let path = dir.appendingPathComponent(relativePath).path
            guard fm.fileExists(atPath: path),
                  let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = attrs[.size] as? NSNumber,
                  size.int64Value > 0 else {
                return false
            }
            return true
        }
        for file in required {
            guard isNonEmptyFile(file) else { return false }
        }
        let indexURL = dir.appendingPathComponent("model.safetensors.index.json")
        if fm.fileExists(atPath: indexURL.path) {
            guard let data = try? Data(contentsOf: indexURL),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let weightMap = json["weight_map"] as? [String: String],
                  !weightMap.isEmpty else {
                return false
            }
            let shards = Set(weightMap.values)
            return shards.allSatisfy { shard in
                shard.hasPrefix("model") && shard.hasSuffix(".safetensors") && isNonEmptyFile(shard)
            }
        }
        guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { return false }
        return files.contains { file in
            file.hasPrefix("model") && file.hasSuffix(".safetensors") && isNonEmptyFile(file)
        }
    }

    private func hasWhisperBundle(in dir: URL) -> Bool {
        let required = [
            "MelSpectrogram.mlmodelc/weights/weight.bin",
            "AudioEncoder.mlmodelc/weights/weight.bin",
            "TextDecoder.mlmodelc/weights/weight.bin",
            "TextDecoderContextPrefill.mlmodelc/weights/weight.bin",
            "generation_config.json",
            "tokenizer.json"
        ]
        let fm = FileManager.default
        for file in required {
            let path = dir.appendingPathComponent(file).path
            guard fm.fileExists(atPath: path),
                  let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = attrs[.size] as? NSNumber,
                  size.int64Value > 0 else {
                return false
            }
        }
        return true
    }

    func isEditorModelCached(id: String? = nil) -> Bool {
        let targetId = id ?? "qwen35-text-0.8b-int5"
        var dir = textDirectory(targetId)
        if targetId == "qwen35-text-0.8b-int5" && !FileManager.default.fileExists(atPath: dir.path) {
            let legacy = directory("qwen35-text-0.8b")
            if FileManager.default.fileExists(atPath: legacy.path) {
                dir = legacy
            }
        }
        if targetId.hasPrefix("qwen35-text-0.8b") {
            let q = targetId.contains("int8") ? "int8" : "int5"
            let variantDir = dir.appendingPathComponent(q)
            if FileManager.default.fileExists(atPath: variantDir.appendingPathComponent("model.safetensors").path) {
                return true
            }
        }
        return hasSafetensors(in: dir)
    }

    private func hasSafetensors(in dir: URL) -> Bool {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return false }
        for f in files {
            if f.hasSuffix(".safetensors") && !f.hasPrefix(".") {
                let filePath = dir.appendingPathComponent(f).path
                if let attrs = try? FileManager.default.attributesOfItem(atPath: filePath),
                   let size = attrs[.size] as? NSNumber,
                   size.int64Value > 0 {
                    return true
                }
            }
            var isDir: ObjCBool = false
            let sub = dir.appendingPathComponent(f)
            if FileManager.default.fileExists(atPath: sub.path, isDirectory: &isDir), isDir.boolValue, !f.hasPrefix(".") {
                if hasSafetensors(in: sub) { return true }
            }
        }
        return false
    }

    func prepareSpeech(id: String, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        guard SpeechModelSpec.allModels.contains(where: { $0.id == id }) else {
            throw VoiceBuddyError.modelUnavailable("Invalid speech model identifier")
        }
        let isCached = isSpeechModelCached(id: id)
        if id == "apple-speech" {
            if appleSpeech == nil || selectedID != id {
                asr = nil
                cohere = nil
                whisper = nil
                senseVoice = nil
                appleSpeech = AppleSpeechEngine()
                selectedID = id
            }
            progress(0.9, "Apple Speech ready")
        } else if id.contains("cohere") {
            if cohere == nil || selectedID != id {
                asr = nil
                cohere = nil
                whisper = nil
                senseVoice = nil
                appleSpeech = nil
                selectedID = ""
                let hfModelId = cohereHFModelId(id)
                let dir = speechDirectory(id)
                try await HuggingFaceDownloader.downloadWeights(
                    modelId: hfModelId,
                    to: dir,
                    additionalFiles: Self.cohereV2AdditionalFiles,
                    offlineMode: isCached,
                    progressHandler: { value in progress(value * 0.85, "Downloading \(hfModelId)…") }
                )
                try Task.checkCancellation()
                progress(0.85, "Loading Cohere Transcribe 2…")
                cohere = try await CohereTranscribeV2Model.fromDirectory(dir)
                progress(0.9, "Cohere Transcribe 2 ready")
                selectedID = id
            }
        } else if id.contains("sensevoice") {
            if senseVoice == nil || selectedID != id {
                asr = nil
                cohere = nil
                whisper = nil
                appleSpeech = nil
                senseVoice = try await SenseVoiceASRModel.fromPretrained(
                    cacheDir: speechDirectory(id),
                    offlineMode: isCached,
                    progressHandler: { value, message in progress(value * 0.9, message) }
                )
                selectedID = id
            }
        } else if id.contains("whisper") {
            if whisper == nil || selectedID != id {
                asr = nil
                cohere = nil
                senseVoice = nil
                appleSpeech = nil
                whisper = try await WhisperASRModel.fromPretrained(
                    cacheDir: speechDirectory(id),
                    offlineMode: isCached,
                    progressHandler: { value, message in progress(value * 0.9, message) }
                )
                selectedID = id
            }
        } else {
            let hfModelId = id.contains("1.7") ? "mlx-community/Qwen3-ASR-1.7B-8bit" : "mlx-community/Qwen3-ASR-0.6B-8bit"
            if asr == nil || selectedID != id {
                cohere = nil
                whisper = nil
                senseVoice = nil
                appleSpeech = nil
                asr = try await Qwen3ASRModel.fromPretrained(
                    modelId: hfModelId,
                    cacheDir: speechDirectory(id),
                    offlineMode: isCached,
                    progressHandler: { value, message in progress(value * 0.9, message) }
                )
                selectedID = id
            }
        }
        if id == "apple-speech" {
            // Keep Apple Speech zero-download out of the box, while loading Silero VAD if already cached.
            let vadCached = hasSafetensors(in: directory("silero-vad"))
            if vad == nil && vadCached {
                vad = try? await SileroVADModel.fromPretrained(
                    cacheDir: directory("silero-vad"),
                    offlineMode: true,
                    progressHandler: { value, message in progress(0.9 + value * 0.1, message) }
                )
            }
            progress(1.0, "Apple Speech ready")
            return
        }
        if vad == nil {
            let vadCached = hasSafetensors(in: directory("silero-vad"))
            vad = try await SileroVADModel.fromPretrained(
                cacheDir: directory("silero-vad"),
                offlineMode: vadCached,
                progressHandler: { value, message in progress(0.9 + value * 0.1, message) }
            )
        }
    }

    func downloadSpeech(id: String, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        guard SpeechModelSpec.allModels.contains(where: { $0.id == id }) else {
            throw VoiceBuddyError.modelUnavailable("Invalid speech model identifier")
        }
        if id == "apple-speech" {
            progress(1.0, "Ready")
            return
        }
        let isCached = isSpeechModelCached(id: id)
        if id.contains("cohere") {
            let hfModelId = cohereHFModelId(id)
            try await HuggingFaceDownloader.downloadWeights(
                modelId: hfModelId,
                to: speechDirectory(id),
                additionalFiles: Self.cohereV2AdditionalFiles,
                offlineMode: isCached,
                progressHandler: { value in progress(value * 0.9, "Downloading \(hfModelId)…") }
            )
        } else if id.contains("sensevoice") {
            _ = try await SenseVoiceASRModel.fromPretrained(
                cacheDir: speechDirectory(id),
                offlineMode: isCached,
                progressHandler: { value, message in progress(value * 0.9, message) }
            )
        } else if id.contains("whisper") {
            _ = try await WhisperASRModel.fromPretrained(
                cacheDir: speechDirectory(id),
                offlineMode: isCached,
                progressHandler: { value, message in progress(value * 0.9, message) }
            )
        } else {
            let hfModelId = id.contains("1.7") ? "mlx-community/Qwen3-ASR-1.7B-8bit" : "mlx-community/Qwen3-ASR-0.6B-8bit"
            _ = try await Qwen3ASRModel.fromPretrained(
                modelId: hfModelId,
                cacheDir: speechDirectory(id),
                offlineMode: isCached,
                progressHandler: { value, message in progress(value * 0.9, message) }
            )
        }
        let vadCached = hasSafetensors(in: directory("silero-vad"))
        if !vadCached {
            _ = try await SileroVADModel.fromPretrained(
                cacheDir: directory("silero-vad"),
                offlineMode: vadCached,
                progressHandler: { value, message in progress(0.9 + value * 0.1, message) }
            )
        }
        progress(1.0, "Completed")
    }

    func downloadEditor(id: String, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        guard TextModelSpec.allModels.contains(where: { $0.id == id }) else {
            throw VoiceBuddyError.modelUnavailable("Invalid text model identifier")
        }
        let isCached = isEditorModelCached(id: id)
        var dir = textDirectory(id)

        if id.hasPrefix("qwen35-text-0.8b") {
            let q: Qwen35MLXChat.Quantization = id.contains("int8") ? .int8 : .int5
            if id == "qwen35-text-0.8b-int5" && !FileManager.default.fileExists(atPath: dir.path) {
                let legacy = directory("qwen35-text-0.8b")
                if FileManager.default.fileExists(atPath: legacy.path) {
                    dir = legacy
                }
            }
            _ = try await Qwen35MLXChat.fromPretrained(
                quantization: q,
                cacheDir: dir,
                offlineMode: isCached,
                progressHandler: progress
            )
        } else {
            let hfModelId = (id == "qwen3-text-4b-4bit")
                ? "aufklarer/Qwen3-4B-Instruct-2507-MLX-4bit"
                : "mlx-community/Qwen3-1.7B-4bit"
            _ = try await Qwen3DenseChat.fromPretrained(
                modelId: hfModelId,
                cacheDir: dir,
                offlineMode: isCached,
                progressHandler: progress
            )
        }
        progress(1.0, "Completed")
    }

    func prepareEditor(id: String? = nil, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        let targetId = id ?? "qwen35-text-0.8b-int5"
        guard TextModelSpec.allModels.contains(where: { $0.id == targetId }) else {
            throw VoiceBuddyError.modelUnavailable("Invalid text model identifier")
        }
        let isCached = isEditorModelCached(id: targetId)
        var dir = textDirectory(targetId)

        if targetId.hasPrefix("qwen35-text-0.8b") {
            let q: Qwen35MLXChat.Quantization = targetId.contains("int8") ? .int8 : .int5
            if targetId == "qwen35-text-0.8b-int5" && !FileManager.default.fileExists(atPath: dir.path) {
                let legacy = directory("qwen35-text-0.8b")
                if FileManager.default.fileExists(atPath: legacy.path) {
                    dir = legacy
                }
            }
            let variantDir = dir.appendingPathComponent(q.rawValue)
            let isLocalVariantCached = FileManager.default.fileExists(atPath: variantDir.appendingPathComponent("model.safetensors").path)

            if qwen35Editor == nil || selectedEditorID != targetId {
                denseEditor = nil
                if isLocalVariantCached {
                    qwen35Editor = try await Qwen35MLXChat.fromLocal(
                        directory: variantDir,
                        progressHandler: progress
                    )
                } else {
                    qwen35Editor = try await Qwen35MLXChat.fromPretrained(
                        quantization: q,
                        cacheDir: dir,
                        offlineMode: isCached,
                        progressHandler: progress
                    )
                }
                selectedEditorID = targetId
            }
        } else {
            let hfModelId = (targetId == "qwen3-text-4b-4bit")
                ? "aufklarer/Qwen3-4B-Instruct-2507-MLX-4bit"
                : "mlx-community/Qwen3-1.7B-4bit"
            let isDenseLocalCached = FileManager.default.fileExists(atPath: dir.appendingPathComponent("model.safetensors").path)

            if denseEditor == nil || selectedEditorID != targetId {
                qwen35Editor = nil
                if isDenseLocalCached {
                    denseEditor = try Qwen3DenseChat.fromDirectory(dir, progressHandler: { progress(0.5 + $0 * 0.5, $1) })
                } else {
                    denseEditor = try await Qwen3DenseChat.fromPretrained(
                        modelId: hfModelId,
                        cacheDir: dir,
                        offlineMode: isCached,
                        progressHandler: progress
                    )
                }
                selectedEditorID = targetId
            }
        }
    }

    func removeSpeech(id: String) throws {
        guard SpeechModelSpec.allModels.contains(where: { $0.id == id }) else {
            throw VoiceBuddyError.modelUnavailable("Invalid speech model identifier")
        }
        if id == "apple-speech" {
            // Built-in system model, cannot be removed from disk
            return
        }
        if selectedID == id {
            asr = nil
            cohere = nil
            whisper = nil
            senseVoice = nil
            appleSpeech = nil
            selectedID = ""
        }
        let path = speechDirectory(id)
        if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
    }

    func unloadEditor() {
        let hadLoadedModel = (qwen35Editor != nil || denseEditor != nil)
        qwen35Editor?.unload()
        qwen35Editor = nil
        denseEditor = nil
        selectedEditorID = ""
        if hadLoadedModel {
            Qwen35MLXChat.clearGPUCache()
        }
    }

    func removeEditor(id: String? = nil) throws {
        let targetId = id ?? selectedEditorID
        guard TextModelSpec.allModels.contains(where: { $0.id == targetId }) else {
            throw VoiceBuddyError.modelUnavailable("Invalid text model identifier")
        }
        if selectedEditorID == targetId {
            unloadEditor()
        }
        let path = textDirectory(targetId)
        if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
        if targetId == "qwen35-text-0.8b-int5" {
            let legacy = directory("qwen35-text-0.8b")
            if FileManager.default.fileExists(atPath: legacy.path) {
                try FileManager.default.removeItem(at: legacy)
            }
        }
    }
    func containsSpeech(_ samples: [Float]) async throws -> Bool {
        if let vad {
            vad.resetState()
            return !vad.detectSpeech(audio: samples, sampleRate: 16000).isEmpty
        }
        if selectedID == "apple-speech" {
            // Zero-download fallback when Silero VAD has not been downloaded yet:
            // 1. Quiet-contrast clips (`p20 < 0.005` and `maxRMS >= max(0.005, 2.5 * p20)`):
            //    gate against an adaptive noise floor capped at `0.02`.
            // 2. Continuous loud/normal speech-band clips (`maxRMS >= 0.025 && meanZCR >= 0.015`):
            //    pass with a `0.025` RMS threshold without requiring envelope modulation, so loud
            //    continuous speech/signals pass even in short or steady sustained segments (accepting
            //    that steady high-amplitude speech-band tones >= 0.025 AC RMS also pass, while
            //    60/100Hz mains hums are still rejected by ZCR).
            // 3. Moderate/soft continuous signals without silence frames: require both speech-band
            //    ZCR (`>= 0.015`) and frame-to-frame envelope modulation (`rmsCV >= 0.08`) against a
            //    `0.006` RMS floor, rejecting steady moderate hums while passing modulated soft speech.
            return Self.containsSpeechByEnergyGate(samples)
        }
        throw VoiceBuddyError.modelUnavailable("VAD")
    }

    static func containsSpeechByEnergyGate(_ samples: [Float], sampleRate: Int = 16_000) -> Bool {
        guard !samples.isEmpty else { return false }
        let frameSize = max(2, (sampleRate * 20) / 1000) // 20 ms frames
        let baseRmsThreshold: Float = 0.005
        let basePeakThreshold: Float = 0.010
        let minActiveFrames = 3

        var frameStats: [(acRMS: Float, peak: Float, zcr: Float)] = []
        frameStats.reserveCapacity((samples.count + frameSize - 1) / frameSize)

        var offset = 0
        while offset < samples.count {
            let end = min(samples.count, offset + frameSize)
            let countInt = end - offset
            guard countInt >= 2 else { break }
            let count = Float(countInt)
            var sum: Float = 0
            var peak: Float = 0
            for i in offset..<end {
                let s = samples[i]
                sum += s
                let a = abs(s)
                if a > peak { peak = a }
            }
            let mean = sum / count
            var sumSqAC: Float = 0
            var crossings = 0
            var prevCentered = samples[offset] - mean
            sumSqAC += prevCentered * prevCentered
            for i in (offset + 1)..<end {
                let centered = samples[i] - mean
                sumSqAC += centered * centered
                if (prevCentered < 0 && centered >= 0) || (prevCentered >= 0 && centered < 0) {
                    crossings += 1
                }
                prevCentered = centered
            }
            let zcr = Float(crossings) / Float(countInt - 1)
            frameStats.append((acRMS: sqrt(sumSqAC / count), peak: peak, zcr: zcr))
            offset = end
        }

        guard frameStats.count >= minActiveFrames else { return false }

        let sortedRMS = frameStats.map(\.acRMS).sorted()
        let p20Index = min(sortedRMS.count - 1, max(0, (sortedRMS.count - 1) / 5))
        let noiseFloorRMS = sortedRMS[p20Index]
        let maxRMS = sortedRMS.last ?? 0
        let meanZCR = frameStats.reduce(Float(0)) { $0 + $1.zcr } / Float(frameStats.count)

        let effectiveRmsThreshold: Float
        if noiseFloorRMS < baseRmsThreshold && maxRMS >= max(baseRmsThreshold, noiseFloorRMS * 2.5) {
            // Clip contains a quiet/silent baseline: gate against adaptive noise floor.
            effectiveRmsThreshold = min(0.02, max(baseRmsThreshold, noiseFloorRMS * 2.5))
        } else if maxRMS >= 0.025 && meanZCR >= 0.015 {
            // Continuous normal/loud speech-band signal above steady-hum floor.
            effectiveRmsThreshold = 0.025
        } else {
            // Moderate/soft continuous signal without silence frames: require speech-band ZCR
            // (rejects 60/100Hz mains hum) and frame-to-frame envelope modulation (rejects steady tones).
            let meanRMS = frameStats.reduce(Float(0)) { $0 + $1.acRMS } / Float(frameStats.count)
            let variance = frameStats.reduce(Float(0)) { acc, frame in
                let d = frame.acRMS - meanRMS
                return acc + d * d
            } / Float(frameStats.count)
            let rmsCV = meanRMS > 0 ? sqrt(variance) / meanRMS : 0
            guard meanZCR >= 0.015 && rmsCV >= 0.08 else {
                return false
            }
            effectiveRmsThreshold = 0.006
        }

        var activeFrames = 0
        for frame in frameStats where frame.acRMS >= effectiveRmsThreshold && frame.peak >= basePeakThreshold {
            activeFrames += 1
            if activeFrames >= minActiveFrames {
                return true
            }
        }
        return false
    }
    func transcribe(samples: [Float], language: String) async throws -> String {
        try await transcribe(samples: samples, language: language, context: nil)
    }

    func transcribe(samples: [Float], language: String, context: String?) async throws -> String {
        if selectedID == "apple-speech" {
            guard let appleSpeech else { throw VoiceBuddyError.modelUnavailable("Apple Speech") }
            let contextualStrings = ASRContextComposer.extractContextualStrings(from: context)
            return try await appleSpeech.transcribe(
                samples: samples,
                sampleRate: 16000,
                language: language,
                contextualStrings: contextualStrings
            )
        }
        if selectedID.contains("cohere") {
            guard let cohere else { throw VoiceBuddyError.modelUnavailable("Cohere Transcribe 2") }
            let cohereLang = language == "auto" ? nil : language
            return cohere.transcribe(audio: samples, sampleRate: 16000, language: cohereLang, mode: .clean)
        }
        if selectedID.contains("sensevoice") {
            guard let senseVoice else { throw VoiceBuddyError.modelUnavailable("SenseVoice") }
            return try await senseVoice.transcribe(audio: samples, sampleRate: 16000, language: language)
        }
        if selectedID.contains("whisper") {
            guard let whisper else { throw VoiceBuddyError.modelUnavailable("Whisper") }
            let whisperLang = whisperLanguageCode(from: language)
            return try await whisper.transcribeAudio(samples, sampleRate: 16000, language: whisperLang)
        }
        guard let asr else { throw VoiceBuddyError.modelUnavailable("ASR") }
        let options = Qwen3DecodingOptions(
            language: language == "auto" ? nil : language,
            context: Qwen3ASRContextNormalizer.normalize(context)
        )
        return try asr.transcribeThrowing(audio: samples, sampleRate: 16000, options: options)
    }

    private func whisperLanguageCode(from language: String) -> String? {
        if language == "auto" { return nil }
        switch language.lowercased() {
        case "chinese", "zh", "zh-cn", "zh-hans", "zh-hant":
            return "zh"
        case "cantonese", "yue":
            return "yue"
        case "english", "en", "en-us", "en-gb":
            return "en"
        case "japanese", "ja":
            return "ja"
        case "korean", "ko":
            return "ko"
        case "french", "fr":
            return "fr"
        default:
            return language
        }
    }
    func refine(_ text: String, mode: Refinement) async throws -> String {
        if mode == .light { return TextCleanup.light(text) }
        let prepared = TextCleanup.prepareForRefinement(text)
        guard !prepared.isEmpty else { return "" }
        if TextCleanup.shouldBypassLLMRefinement(prepared, mode: mode) {
            DiagnosticLog.shared.record("model.text.refine_bypassed mode=\(mode.rawValue) chars=\(prepared.count)")
            return prepared
        }
        guard let instruction = RefinementPrompts.prompt(for: mode, input: prepared) else {
            return prepared
        }
        let userMessage = RefinementPrompts.wrapUserTranscript(prepared)
        let tokenBudget = max(512, min(prepared.count * 4 + 128, 2048))
        let messages: [ChatMessage] = [
            .init(role: .system, content: instruction),
            .init(role: .user, content: userMessage),
            .init(role: .assistant, content: "<polished_text>")
        ]
        let sampling = ChatSamplingConfig(
            temperature: 0.15,
            maxTokens: tokenBudget,
            // Editing should reuse the source words. The sampler includes input
            // tokens in its repetition history, so do not penalize copying them.
            repetitionPenalty: 1.0
        )

        let startTime = CFAbsoluteTimeGetCurrent()
        let generated: String
        let tokenizer: ChatTokenizer

        if let editor = qwen35Editor {
            tokenizer = editor.tokenizer
            generated = try editor.generate(messages: messages, sampling: sampling)
        } else if let editor = denseEditor {
            tokenizer = editor.tokenizer
            var output = ""
            for try await chunk in editor.generateStream(messages: messages, sampling: sampling) {
                output += chunk
            }
            generated = output
        } else {
            throw VoiceBuddyError.modelUnavailable("Text model")
        }

        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)

        var trimmed = generated.trimmingCharacters(in: .whitespacesAndNewlines)
        if let thinkEnd = trimmed.range(of: "</think>") {
            trimmed = String(trimmed[thinkEnd.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if trimmed.hasPrefix("<think>") {
            // Unclosed think tag: model ran out of token budget inside reasoning block
            throw RefinementFailure(original: text, reason: "Model exceeded token budget inside reasoning block")
        }

        // Clean <polished_text> tags (both standard </polished_text> and quantized variant </p>)
        if let endTag = trimmed.range(of: "</polished_text>") {
            trimmed = String(trimmed[..<endTag.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let endP = trimmed.range(of: "</p>") {
            trimmed = String(trimmed[..<endP.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let startTag = trimmed.range(of: "<polished_text>") {
            trimmed = String(trimmed[startTag.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Clean any echoed <asr_text> or <asr_input> tags
        trimmed = trimmed.replacingOccurrences(of: "</?asr_(?:text|input)>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let tokenCount = tokenizer.encode(trimmed).count
        if tokenCount >= tokenBudget || (text.count >= 40 && trimmed.count < max(12, text.count / 3)) {
            throw RefinementFailure(original: text, reason: "Refinement output exceeded token budget (\(tokenCount)/\(tokenBudget)) or was truncated (\(trimmed.count) chars)")
        }
        DiagnosticLog.shared.record("model.text.refine_completed mode=\(mode.rawValue) duration_ms=\(elapsedMs) in_chars=\(text.count) out_chars=\(trimmed.count)")
        return trimmed
    }
}
