import Foundation
import os.log

/// 解析 `agy` CLI 桥接脚本写入的本地额度快照（`tokenwatch_quota.json`）。
///
/// 设计原因：
/// 1. Antigravity 目前不将服务端配额持久化到磁盘，仅通过 `statusLine` / `title` 脚本
///    的 stdin 暴露实时 `quota` 字典。桥接脚本将最小快照原子写入 `~/.gemini/antigravity-cli/`。
/// 2. Antigravity 按模型家族分桶（Gemini / Claude / GPT 等），本解析器只提取 Gemini 桶，
///    避免与 TokenWatch 中已独立展示的 Claude、Codex 额度重复或混淆。
/// 3. 与 Claude / Codex 读取器一致，必须有明确的 `recordedAtMs`（或 `recordedAt`）来源时间，
///    绝不把读文件时刻冒充为快照记录时间。
enum AntigravityQuotaParser {
    /// 6 小时阈值，用于无法从桶名直接判断周期时区分 5 小时窗口与一周窗口。
    static let sessionWindowUpperBoundSeconds: TimeInterval = 6 * 3_600
    private static let logger = Logger(subsystem: "com.xiaoao.TokenWatch", category: "AntigravityQuotaParser")

    /// 从桥接快照 JSON 数据中提取当前账号的 Gemini 额度快照。
    /// - Parameter data: `tokenwatch_quota.json` 的完整内容。
    /// - Returns: 有效 Gemini 快照；缺少来源时间或无可用 Gemini 桶时返回 `.noRecord`。
    /// - Throws: 数据不是合法 JSON 对象（例如写入中的半截文件）时抛出，由调用方保留最后有效值。
    static func parse(_ data: Data) throws -> SubscriptionQuotaReadResult {
        let document = try JSONDecoder().decode(AntigravityQuotaBridgeDocument.self, from: data)
        guard let recordedAt = document.resolvedRecordedAt else {
            logger.info("Antigravity 额度快照缺少来源记录时间，按无记录处理")
            return .noRecord
        }
        guard let rawBuckets = document.quota, !rawBuckets.isEmpty else {
            return .noRecord
        }

        // 只关注未禁用的 Gemini 桶，屏蔽 Claude / GPT 等第三方模型桶。
        let geminiCandidates = rawBuckets.compactMap { key, bucket -> GeminiBucketCandidate? in
            let normalizedKey = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard normalizedKey.contains("gemini"),
                  bucket.disabled != true,
                  let fraction = bucket.remainingFraction,
                  fraction.isFinite else {
                return nil
            }
            let clampedFraction = min(max(fraction, 0), 1)
            let usedPercent = (1 - clampedFraction) * 100
            let resetsAt = resolvedResetDate(bucket: bucket, recordedAt: recordedAt)
            let remainingSeconds = resolvedResetSeconds(bucket: bucket, recordedAt: recordedAt, resetsAt: resetsAt)
            guard let kind = classifyWindowKind(normalizedKey: normalizedKey, resetSeconds: remainingSeconds),
                  let window = SubscriptionQuotaWindow(usedPercent: usedPercent, resetsAt: resetsAt) else {
                return nil
            }
            return GeminiBucketCandidate(
                bucketKey: key,
                normalizedKey: normalizedKey,
                kind: kind,
                remainingFraction: clampedFraction,
                window: window
            )
        }

        var selectedByKind: [SubscriptionQuotaWindowKind: GeminiBucketCandidate] = [:]
        for candidate in geminiCandidates {
            if let existing = selectedByKind[candidate.kind] {
                if isHigherPriority(candidate, than: existing) {
                    selectedByKind[candidate.kind] = candidate
                }
            } else {
                selectedByKind[candidate.kind] = candidate
            }
        }

        guard !selectedByKind.isEmpty else {
            return .noRecord
        }

        let windows = selectedByKind.mapValues(\.window)
        let bucketID = SubscriptionQuotaWindowKind.allCases
            .compactMap { selectedByKind[$0]?.bucketKey }
            .joined(separator: ",")

        return .snapshot(SubscriptionQuotaSnapshot(
            provider: .antigravity,
            accountID: document.resolvedAccountID,
            bucketID: bucketID.isEmpty ? nil : bucketID,
            recordedAt: recordedAt,
            windows: windows
        ))
    }

    /// 判断同一窗口下两个 Gemini 子桶的优先级。
    ///
    /// 设计原因：当同时存在主 Gemini 桶（如 `gemini-pro` / `gemini`）与轻量 `flash` 桶时，
    /// 优先展示更能反映主力配额的主桶；同优先级内按剩余更少优先，再按桶名字典序确保确定性。
    private static func isHigherPriority(_ lhs: GeminiBucketCandidate, than rhs: GeminiBucketCandidate) -> Bool {
        let lhsIsFlash = lhs.normalizedKey.contains("flash")
        let rhsIsFlash = rhs.normalizedKey.contains("flash")
        if lhsIsFlash != rhsIsFlash {
            return !lhsIsFlash
        }
        if lhs.remainingFraction != rhs.remainingFraction {
            return lhs.remainingFraction < rhs.remainingFraction
        }
        return lhs.normalizedKey < rhs.normalizedKey
    }

    /// 先按桶名关键字区分 5 小时与一周窗口；桶名未标明时按重置时长兜底。
    private static func classifyWindowKind(
        normalizedKey: String,
        resetSeconds: TimeInterval?
    ) -> SubscriptionQuotaWindowKind? {
        let weeklyTokens = ["week", "7d"]
        let fiveHourTokens = ["5h", "5hr", "session", "hour", "short", "rolling"]

        if weeklyTokens.contains(where: { normalizedKey.contains($0) }) {
            return .sevenDay
        }
        if fiveHourTokens.contains(where: { normalizedKey.contains($0) }) {
            return .fiveHour
        }
        guard let resetSeconds, resetSeconds.isFinite, resetSeconds >= 0 else {
            return nil
        }
        return resetSeconds > sessionWindowUpperBoundSeconds ? .sevenDay : .fiveHour
    }

    private static func resolvedResetDate(
        bucket: AntigravityQuotaBucketPayload,
        recordedAt: Date
    ) -> Date? {
        if let resetTime = bucket.resetTime {
            return resetTime
        }
        if let resetInSeconds = bucket.resetInSeconds, resetInSeconds.isFinite, resetInSeconds >= 0 {
            return recordedAt.addingTimeInterval(resetInSeconds)
        }
        return nil
    }

    private static func resolvedResetSeconds(
        bucket: AntigravityQuotaBucketPayload,
        recordedAt: Date,
        resetsAt: Date?
    ) -> TimeInterval? {
        if let resetInSeconds = bucket.resetInSeconds, resetInSeconds.isFinite, resetInSeconds >= 0 {
            return resetInSeconds
        }
        if let resetsAt {
            return max(0, resetsAt.timeIntervalSince(recordedAt))
        }
        return nil
    }
}

private struct GeminiBucketCandidate {
    let bucketKey: String
    let normalizedKey: String
    let kind: SubscriptionQuotaWindowKind
    let remainingFraction: Double
    let window: SubscriptionQuotaWindow
}

/// 桥接脚本快照的最小解码模型；字段缺失或子结构损坏时局部容错。
private struct AntigravityQuotaBridgeDocument: Decodable {
    let recordedAtMs: Double?
    let recordedAt: Date?
    let account: String?
    let email: String?
    let quota: [String: AntigravityQuotaBucketPayload]?

    private enum CodingKeys: String, CodingKey {
        case recordedAtMs
        case recordedAtMsSnake = "recorded_at_ms"
        case recordedAt
        case recordedAtSnake = "recorded_at"
        case account
        case email
        case quota
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let camelMs = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyNumber.self,
            forKey: .recordedAtMs
        ))?.value
        let snakeMs = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyNumber.self,
            forKey: .recordedAtMsSnake
        ))?.value
        recordedAtMs = camelMs ?? snakeMs

        let camelDate = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyDate.self,
            forKey: .recordedAt
        ))?.date
        let snakeDate = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyDate.self,
            forKey: .recordedAtSnake
        ))?.date
        recordedAt = camelDate ?? snakeDate

        account = try? container.decodeIfPresent(String.self, forKey: .account)
        email = try? container.decodeIfPresent(String.self, forKey: .email)

        // 单个桶结构异常时跳过该桶，不影响其余合法桶。
        if let rawQuota = try? container.decodeIfPresent([String: AntigravityQuotaLossyBucket].self, forKey: .quota) {
            var decoded: [String: AntigravityQuotaBucketPayload] = [:]
            for (key, wrapper) in rawQuota {
                if let bucket = wrapper.bucket {
                    decoded[key] = bucket
                }
            }
            quota = decoded
        } else {
            quota = nil
        }
    }

    var resolvedRecordedAt: Date? {
        if let recordedAtMs, recordedAtMs.isFinite, recordedAtMs > 0 {
            return Date(timeIntervalSince1970: recordedAtMs / 1_000)
        }
        return recordedAt
    }

    var resolvedAccountID: String? {
        for raw in [account, email] {
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmed, !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }
}

private struct AntigravityQuotaLossyBucket: Decodable {
    let bucket: AntigravityQuotaBucketPayload?

    init(from decoder: Decoder) throws {
        bucket = try? AntigravityQuotaBucketPayload(from: decoder)
    }
}

private struct AntigravityQuotaBucketPayload: Decodable {
    let remainingFraction: Double?
    let resetTime: Date?
    let resetInSeconds: Double?
    let disabled: Bool?

    private enum CodingKeys: String, CodingKey {
        case remainingFraction = "remaining_fraction"
        case remainingFractionCamel = "remainingFraction"
        case resetTime = "reset_time"
        case resetTimeCamel = "resetTime"
        case resetInSeconds = "reset_in_seconds"
        case resetInSecondsCamel = "resetInSeconds"
        case disabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fracSnake = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyNumber.self,
            forKey: .remainingFraction
        ))?.value
        let fracCamel = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyNumber.self,
            forKey: .remainingFractionCamel
        ))?.value
        remainingFraction = fracSnake ?? fracCamel

        let timeSnake = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyDate.self,
            forKey: .resetTime
        ))?.date
        let timeCamel = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyDate.self,
            forKey: .resetTimeCamel
        ))?.date
        resetTime = timeSnake ?? timeCamel

        let secsSnake = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyNumber.self,
            forKey: .resetInSeconds
        ))?.value
        let secsCamel = (try? container.decodeIfPresent(
            SubscriptionQuotaLossyNumber.self,
            forKey: .resetInSecondsCamel
        ))?.value
        resetInSeconds = secsSnake ?? secsCamel

        disabled = try? container.decodeIfPresent(Bool.self, forKey: .disabled)
    }
}

/// 在用户已授权的 Antigravity 数据目录下查找并读取桥接额度快照，文件未变化时复用缓存。
final class AntigravityQuotaReader: @unchecked Sendable {
    /// 约定桥接快照文件名。
    static let snapshotFileName = "tokenwatch_quota.json"

    private struct CachedParse {
        let path: String
        let size: UInt64
        let modificationDate: Date?
        let result: SubscriptionQuotaReadResult
    }

    private let lock = NSLock()
    private var cachedParse: CachedParse?
    private let logger = Logger(subsystem: "com.xiaoao.TokenWatch", category: "AntigravityQuotaReader")

    /// 读取已授权 Antigravity 数据根下的桥接额度快照。
    ///
    /// 同时兼容授权 `~/.gemini/antigravity-cli`（直接位于根目录）与 `~/.gemini`
    /// （位于 `antigravity-cli/` 子目录）两种授权形态；文件不存在时返回 `.noRecord`。
    /// - Parameter antigravityRoot: 已开始 security-scoped 访问的 Antigravity 数据目录。
    /// - Returns: 当前账号的 Gemini 额度读取结果。
    /// - Throws: 快照存在但暂不可读或 JSON 损坏时抛出，供 store 保留最后有效值。
    func read(antigravityRoot: URL) throws -> SubscriptionQuotaReadResult {
        guard let fileURL = locateSnapshotFile(in: antigravityRoot) else {
            return .noRecord
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let modificationDate = attributes[.modificationDate] as? Date

        lock.lock()
        if let cachedParse,
           cachedParse.path == fileURL.path,
           cachedParse.size == size,
           cachedParse.modificationDate == modificationDate {
            lock.unlock()
            return cachedParse.result
        }
        lock.unlock()

        let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        let result = try AntigravityQuotaParser.parse(data)

        lock.lock()
        cachedParse = CachedParse(
            path: fileURL.path,
            size: size,
            modificationDate: modificationDate,
            result: result
        )
        lock.unlock()
        logger.debug("Antigravity 额度快照解析完成: \(fileURL.lastPathComponent, privacy: .public)")
        return result
    }

    /// 定位最新修改的桥接快照文件；支持数据根直接命中或 `antigravity-cli/` 子目录命中。
    private func locateSnapshotFile(in rootURL: URL) -> URL? {
        let candidates = [
            rootURL.appendingPathComponent(Self.snapshotFileName, isDirectory: false),
            rootURL
                .appendingPathComponent("antigravity-cli", isDirectory: true)
                .appendingPathComponent(Self.snapshotFileName, isDirectory: false),
        ]

        let fileManager = FileManager.default
        var best: (url: URL, modifiedAt: Date)?
        for candidate in candidates {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue else {
                continue
            }
            let modifiedAt = (try? fileManager.attributesOfItem(atPath: candidate.path)[.modificationDate] as? Date)
                ?? .distantPast
            if best.map({ modifiedAt > $0.modifiedAt }) ?? true {
                best = (candidate, modifiedAt)
            }
        }
        return best?.url
    }
}
