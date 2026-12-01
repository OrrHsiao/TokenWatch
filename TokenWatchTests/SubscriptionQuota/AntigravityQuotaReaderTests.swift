import Foundation
import Testing
@testable import TokenWatch

@Suite("AntigravityQuotaReader")
struct AntigravityQuotaReaderTests {

    @Test("只解析未禁用的 Gemini 桶，忽略 Claude 与 GPT 桶并正确换算剩余百分比与重置时间")
    func parsesOnlyGeminiBucketsAndConvertsRemainingFraction() throws {
        let json = """
        {
          "schemaVersion": 1,
          "recordedAtMs": 1796117224000,
          "account": "dev@example.com",
          "planTier": "Google AI Ultra",
          "quota": {
            "gemini-5h": {
              "remaining_fraction": 0.75,
              "reset_time": "2026-12-01T11:25:45Z",
              "reset_in_seconds": 7120
            },
            "gemini-weekly": {
              "remaining_fraction": 0.9,
              "reset_time": "2026-12-08T06:25:45Z",
              "reset_in_seconds": 593920
            },
            "claude-5h": {
              "remaining_fraction": 0.1,
              "reset_time": "2026-12-01T11:00:00Z"
            },
            "gpt-weekly": {
              "remaining_fraction": 0.05,
              "reset_time": "2026-12-08T00:00:00Z"
            }
          }
        }
        """

        let result = try AntigravityQuotaParser.parse(Data(json.utf8))
        guard case .snapshot(let snapshot) = result else {
            Issue.record("Expected snapshot, got \(result)")
            return
        }

        #expect(snapshot.provider == .antigravity)
        #expect(snapshot.accountID == "dev@example.com")
        #expect(snapshot.recordedAt == Date(timeIntervalSince1970: 1_796_117_224))
        #expect(snapshot.bucketID == "gemini-5h,gemini-weekly")

        let fiveHour = try #require(snapshot.windows[.fiveHour])
        #expect(abs(fiveHour.usedPercent - 25) < 0.0001)
        #expect(abs(fiveHour.remainingPercent - 75) < 0.0001)
        #expect(fiveHour.resetsAt != nil)

        let sevenDay = try #require(snapshot.windows[.sevenDay])
        #expect(abs(sevenDay.usedPercent - 10) < 0.0001)
        #expect(abs(sevenDay.remainingPercent - 90) < 0.0001)
        #expect(sevenDay.resetsAt != nil)
    }

    @Test("仅有非 Gemini 桶或被禁用的 Gemini 桶时返回 noRecord")
    func ignoresNonGeminiAndDisabledBuckets() throws {
        let nonGemini = """
        {
          "recordedAtMs": 1796117224000,
          "quota": {
            "claude-5h": { "remaining_fraction": 0.5 },
            "gemini-5h": { "remaining_fraction": 0.8, "disabled": true }
          }
        }
        """
        #expect(try AntigravityQuotaParser.parse(Data(nonGemini.utf8)) == .noRecord)
    }

    @Test("缺少来源记录时间时返回 noRecord")
    func missingRecordedAtReturnsNoRecord() throws {
        let json = """
        {
          "quota": {
            "gemini-5h": { "remaining_fraction": 0.8 }
          }
        }
        """
        #expect(try AntigravityQuotaParser.parse(Data(json.utf8)) == .noRecord)
    }

    @Test("桶名未标注周期时按 reset_in_seconds 区分 5 小时与一周，并支持重置时间兜底")
    func classifiesWindowByResetDurationAndFallsBackToResetInSeconds() throws {
        let recordedMs: Double = 1_796_117_000_000
        let json = """
        {
          "recordedAtMs": \(Int64(recordedMs)),
          "email": "user@example.com",
          "quota": {
            "gemini-short-term": {
              "remaining_fraction": 0.6,
              "reset_in_seconds": 3600
            },
            "gemini-pro": {
              "remaining_fraction": 0.85,
              "reset_in_seconds": 172800
            }
          }
        }
        """

        let result = try AntigravityQuotaParser.parse(Data(json.utf8))
        guard case .snapshot(let snapshot) = result else {
            Issue.record("Expected snapshot, got \(result)")
            return
        }

        let recordedAt = Date(timeIntervalSince1970: recordedMs / 1_000)
        #expect(snapshot.accountID == "user@example.com")
        #expect(abs((snapshot.windows[.fiveHour]?.remainingPercent ?? -1) - 60) < 0.0001)
        #expect(snapshot.windows[.fiveHour]?.resetsAt == recordedAt.addingTimeInterval(3_600))
        #expect(abs((snapshot.windows[.sevenDay]?.remainingPercent ?? -1) - 85) < 0.0001)
        #expect(snapshot.windows[.sevenDay]?.resetsAt == recordedAt.addingTimeInterval(172_800))
    }

    @Test("同窗口同时存在主 Gemini 桶与 flash 桶时优先展示主 Gemini 桶")
    func prefersPrimaryGeminiBucketOverFlash() throws {
        let json = """
        {
          "recordedAtMs": 1796117224000,
          "quota": {
            "gemini-flash-5h": { "remaining_fraction": 0.2 },
            "gemini-pro-5h": { "remaining_fraction": 0.7 }
          }
        }
        """

        let result = try AntigravityQuotaParser.parse(Data(json.utf8))
        guard case .snapshot(let snapshot) = result else {
            Issue.record("Expected snapshot, got \(result)")
            return
        }
        #expect(abs((snapshot.windows[.fiveHour]?.remainingPercent ?? -1) - 70) < 0.0001)
        #expect(snapshot.bucketID == "gemini-pro-5h")
    }

    @Test("非法 JSON 抛出错误以保留上次快照；单个损坏桶不影响另一合法桶")
    func corruptJSONThrowsWhileCorruptSingleBucketIsSkipped() throws {
        #expect(throws: Error.self) {
            _ = try AntigravityQuotaParser.parse(Data(#"{"recordedAtMs": 123, "quota": {"#.utf8))
        }

        let partial = """
        {
          "recordedAtMs": 1796117224000,
          "quota": {
            "gemini-5h": "corrupt",
            "gemini-weekly": { "remaining_fraction": 0.88 }
          }
        }
        """
        guard case .snapshot(let snapshot) = try AntigravityQuotaParser.parse(Data(partial.utf8)) else {
            Issue.record("Expected snapshot from remaining valid bucket")
            return
        }
        #expect(snapshot.windows[.fiveHour] == nil)
        #expect(abs((snapshot.windows[.sevenDay]?.remainingPercent ?? -1) - 88) < 0.0001)
    }

    @Test("读取器同时支持数据根直出与 antigravity-cli 子目录，无文件时返回 noRecord，变化后更新缓存")
    func readerLocatesSnapshotInRootOrCLISubdirectoryAndCaches() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntigravityQuotaReaderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let reader = AntigravityQuotaReader()
        #expect(try reader.read(antigravityRoot: root) == .noRecord)

        let cliDir = root.appendingPathComponent("antigravity-cli", isDirectory: true)
        try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)
        let nestedSnapshot = cliDir.appendingPathComponent(AntigravityQuotaReader.snapshotFileName)
        let firstJSON = #"{"recordedAtMs": 1796117000000, "quota": {"gemini-5h": {"remaining_fraction": 0.8}}}"#
        try Data(firstJSON.utf8).write(to: nestedSnapshot)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 100)],
            ofItemAtPath: nestedSnapshot.path
        )

        guard case .snapshot(let first) = try reader.read(antigravityRoot: root) else {
            Issue.record("Expected snapshot from antigravity-cli subdirectory")
            return
        }
        #expect(abs((first.windows[.fiveHour]?.remainingPercent ?? -1) - 80) < 0.0001)

        // 根目录存在更新的快照时优先读取根目录。
        let directSnapshot = root.appendingPathComponent(AntigravityQuotaReader.snapshotFileName)
        let secondJSON = #"{"recordedAtMs": 1796118000000, "quota": {"gemini-5h": {"remaining_fraction": 0.45}}}"#
        try Data(secondJSON.utf8).write(to: directSnapshot)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 200)],
            ofItemAtPath: directSnapshot.path
        )

        guard case .snapshot(let second) = try reader.read(antigravityRoot: root) else {
            Issue.record("Expected updated snapshot from root")
            return
        }
        #expect(abs((second.windows[.fiveHour]?.remainingPercent ?? -1) - 45) < 0.0001)
    }
}
