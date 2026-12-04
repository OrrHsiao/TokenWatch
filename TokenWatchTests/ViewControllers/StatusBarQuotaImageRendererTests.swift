import AppKit
import Testing
@testable import TokenWatch

@MainActor
@Suite("StatusBarQuotaImageRenderer")
struct StatusBarQuotaImageRendererTests {
    private let now = Date(timeIntervalSince1970: 1_793_170_000)

    @Test("状态栏模型按 Claude、Codex 固定顺序与设置中的窗口生成")
    func modelFollowsProviderOrderAndWindowOption() {
        let presentations = makePresentations(claudeUsed: (32, 14), codexUsed: (12, 2))

        let both = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: Self.allDetailed,
            ringDiameter: 22
        )
        #expect(both.groups.map(\.provider) == [.claude, .codex])
        #expect(both.groups[0].rings.map(\.shortLabel) == ["5H", "7D"])
        #expect(both.groups[0].rings.map(\.valueText) == ["68%", "86%"])
        #expect(both.groups[0].rings[0].remainingFraction == 0.68)
        #expect(both.groups.allSatisfy { $0.rings.allSatisfy(\.showsValue) })

        let weekOnly = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: { _, kind in .init(isVisible: kind == .sevenDay, style: .detailed) },
            ringDiameter: 22
        )
        #expect(weekOnly.groups.map { $0.rings.map(\.shortLabel) } == [["7D"], ["7D"]])
    }

    @Test("Claude 与 Codex 按各自配置展示周期；周期全部关闭的 Agent 整组省略")
    func modelFollowsPerProviderConfiguration() {
        let presentations = makePresentations(claudeUsed: (32, 14), codexUsed: (12, 2))

        let model = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: { provider, kind in
                switch (provider, kind) {
                case (.claude, .fiveHour):
                    return .init(isVisible: true, style: .compact)
                case (.claude, .sevenDay):
                    return .init(isVisible: true, style: .detailed)
                case (.codex, _), (.antigravity, _):
                    return .init(isVisible: false, style: .detailed)
                }
            },
            ringDiameter: 22
        )

        #expect(model.groups.map(\.provider) == [.claude])
        #expect(model.groups[0].rings.map(\.shortLabel) == ["5H", "7D"])
        #expect(model.groups[0].rings.map(\.showsValue) == [false, true])

        let empty = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: { _, _ in .init(isVisible: false, style: .detailed) },
            ringDiameter: 22
        )
        #expect(empty.groups.isEmpty)
        #expect(StatusBarQuotaLayout.imageSize(for: empty).width == 0)
    }

    @Test("简洁模式只绘制圆环，不占用百分比宽度，图像更窄")
    func compactStyleOmitsValueSlot() {
        let presentations = makePresentations(claudeUsed: (32, 14), codexUsed: (12, 2))
        let detailed = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: Self.allDetailed,
            ringDiameter: 22
        )
        let compact = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: { _, _ in .init(isVisible: true, style: .compact) },
            ringDiameter: 22
        )

        // 每个 Agent：圆环到首段文本间距 + 两段文本之间的窗口间距 + 两段文本宽度。
        let valueWidths = detailed.groups.flatMap(\.rings).reduce(0) {
            $0 + StatusBarQuotaLayout.valueSize(for: $1).width
        } + CGFloat(detailed.groups.count) * (StatusBarQuotaLayout.ringToValueSpacing + StatusBarQuotaLayout.windowSpacing)
        let detailedWidth = StatusBarQuotaLayout.imageSize(for: detailed).width
        let compactWidth = StatusBarQuotaLayout.imageSize(for: compact).width
        #expect(abs(detailedWidth - compactWidth - valueWidths) <= 1)
        // 每个 Agent 一个分段环 + 1 个分组间距。
        #expect(compactWidth == ceil(2 * 22 + StatusBarQuotaLayout.providerSpacing))
        #expect(StatusBarQuotaImageRenderer.makeImage(for: compact).size.width == compactWidth)
    }

    @Test("详细模式周期移到百分比下方，圈内只保留 Agent 图标；简洁模式周期仍叠加在图标中心")
    func detailedStyleMovesPeriodBelowValue() throws {
        let presentations = makePresentations(claudeUsed: (32, 14), codexUsed: (12, 2))
        let detailed = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: { provider, kind in
                .init(isVisible: provider == .claude && kind == .fiveHour, style: .detailed)
            },
            ringDiameter: 22
        )
        let compact = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: { provider, kind in
                .init(isVisible: provider == .claude && kind == .fiveHour, style: .compact)
            },
            ringDiameter: 22
        )

        let ring = try #require(detailed.groups.first?.rings.first)
        #expect(StatusBarQuotaLayout.valueText(for: ring).string == "68%\n5H")

        // 简洁模式的周期从图标中镂空，圈内不透明像素应少于详细模式。
        let ringRect = NSRect(x: 0, y: 0, width: 22, height: 22)
        let detailedPixels = try opaquePixelCount(in: StatusBarQuotaImageRenderer.makeImage(for: detailed), rect: ringRect)
        let compactPixels = try opaquePixelCount(in: StatusBarQuotaImageRenderer.makeImage(for: compact), rect: ringRect)
        #expect(detailedPixels > compactPixels)
    }

    @Test("同一 Agent 同时展示 5H、7D 时为分段环：下段长弧 5H、上段短弧 7D，环外文本仍按周期左右排列")
    func bothWindowsShareSplitRing() throws {
        let presentations = makePresentations(claudeUsed: (70, 40), codexUsed: (12, 2))
        func claudeGroup(style: StatusBarQuotaWindowStyle) throws -> StatusBarQuotaGroup {
            let model = StatusBarQuotaModel.make(
                presentations: presentations,
                configuration: { provider, _ in .init(isVisible: provider == .claude, style: style) },
                ringDiameter: 22
            )
            return try #require(model.groups.first)
        }

        // 详细模式每个周期仍是“百分比 / 周期”两行，两段从左到右排在圆环右侧。
        let detailed = try claudeGroup(style: .detailed)
        #expect(detailed.rings.map { StatusBarQuotaLayout.valueText(for: $0).string } == ["30%\n5H", "60%\n7D"])
        #expect(StatusBarQuotaLayout.groupWidth(for: detailed, diameter: 22) == 22
            + StatusBarQuotaLayout.ringToValueSpacing
            + StatusBarQuotaLayout.valueSize(for: detailed.rings[0]).width
            + StatusBarQuotaLayout.windowSpacing
            + StatusBarQuotaLayout.valueSize(for: detailed.rings[1]).width)

        let compact = try claudeGroup(style: .compact)
        #expect(StatusBarQuotaLayout.groupWidth(for: compact, diameter: 22) == 22)

        // 按 5H、7D 顺序：下段 5H 以 6 点为中心约 220°，上段 7D 以 12 点为中心约 110°，两侧各留约 15° 缺口；单个周期为以 12 点为中心的整环。
        #expect(StatusBarQuotaLayout.arcs(forRingCount: 2) == [
            StatusBarQuotaArc(centerAngle: -90, sweep: 220),
            StatusBarQuotaArc(centerAngle: 90, sweep: 110),
        ])
        #expect(StatusBarQuotaLayout.arcs(forRingCount: 1) == [StatusBarQuotaArc(centerAngle: 90, sweep: 360)])

        // 沿圆环中心线取样（角度为数学坐标，0° 为 3 点方向）：5H 剩余 30%，7D 剩余 60%。
        let rep = try rasterize(
            StatusBarQuotaImageRenderer.makeImage(for: StatusBarQuotaModel(groups: [compact], ringDiameter: 22)),
            scale: 2
        )
        func alpha(at angle: CGFloat) -> CGFloat { ringAlpha(in: rep, diameter: 22, angle: angle) }
        // 浅色外观下 labelColor 约为 0.85 透明度的黑：剩余额度圆弧约 0.85（低额度强调色为 1），已用轨道约 0.85 × 0.6 ≈ 0.51。
        func isTrackOnly(_ angle: CGFloat) -> Bool { (0.3..<0.7).contains(alpha(at: angle)) }
        // 约 2 点、10 点方向两处缺口（20°–35°、145°–160°）中点完全留空。
        #expect(alpha(at: 27.5) < 0.05)
        #expect(alpha(at: 152.5) < 0.05)
        // 上段 7D 剩余额度以 12 点为中心，已用额度从左右两端对称收回。
        #expect(alpha(at: 90) > 0.75)
        #expect(isTrackOnly(45))
        #expect(isTrackOnly(135))
        // 下段 5H 剩余额度以 6 点为中心，已用额度从左右两端对称收回。
        #expect(alpha(at: -90) > 0.75)
        #expect(isTrackOnly(-30))
        #expect(isTrackOnly(-150))
    }

    @Test("单个周期整环以 12 点为中心向两侧对称填充，缺口从 6 点方向出现")
    func singleRingDepletesSymmetrically() throws {
        let model = StatusBarQuotaModel.make(
            presentations: makePresentations(claudeUsed: (60, 14), codexUsed: (12, 2)),
            configuration: { provider, kind in
                .init(isVisible: provider == .claude && kind == .fiveHour, style: .detailed)
            },
            ringDiameter: 22
        )
        #expect(model.groups.first?.rings.first?.remainingFraction == 0.4)

        let rep = try rasterize(StatusBarQuotaImageRenderer.makeImage(for: model), scale: 2)
        func alpha(at angle: CGFloat) -> CGFloat { ringAlpha(in: rep, diameter: 22, angle: angle) }
        // 浅色外观下 labelColor 约为 0.85 透明度的黑：剩余额度圆弧约 0.85（低额度强调色为 1），已用轨道约 0.85 × 0.6 ≈ 0.51。
        func isTrackOnly(_ angle: CGFloat) -> Bool { (0.3..<0.7).contains(alpha(at: angle)) }
        // 剩余 40% 约为以 12 点为中心的 144°：左右对称位置同为剩余额度圆弧或同为已用轨道。
        #expect(alpha(at: 90) > 0.75)
        #expect(alpha(at: 40) > 0.75)
        #expect(alpha(at: 140) > 0.75)
        #expect(isTrackOnly(0))
        #expect(isTrackOnly(180))
        #expect(isTrackOnly(-90))
    }

    @Test("无数据保留周期标签并使用虚线灰环与 —；旧记录整体弱化")
    func unknownAndStaleRings() {
        let presentations = [
            SubscriptionQuotaPresenter.make(
                provider: .claude,
                state: SubscriptionQuotaProviderState(result: .notAuthorized, lastReadFailed: false),
                now: now,
                language: .zhHans
            ),
            SubscriptionQuotaPresenter.make(
                provider: .codex,
                state: SubscriptionQuotaProviderState(
                    result: .snapshot(snapshot(provider: .codex, used: (90, 50), recordedSecondsAgo: 3 * 3_600)),
                    lastReadFailed: false
                ),
                now: now,
                language: .zhHans
            ),
        ]
        let model = StatusBarQuotaModel.make(
            presentations: presentations,
            configuration: Self.allDetailed,
            ringDiameter: 22
        )

        #expect(model.groups[0].rings.map(\.shortLabel) == ["5H", "7D"])
        #expect(model.groups[0].rings.allSatisfy { $0.remainingFraction == nil && $0.valueText == "—" })
        #expect(!model.groups[0].isDimmed)
        #expect(model.groups[1].isDimmed)
        // 旧记录不再用强调色提示低额度。
        #expect(model.groups[1].rings[0].severity == .normal)
    }

    @Test("百分比按实际宽度占位：同位数数值变化宽度不变，只有字符数变化才改变宽度")
    func imageWidthFollowsValueCharacterCount() {
        let twoDigits = StatusBarQuotaModel.make(
            presentations: makePresentations(claudeUsed: (32, 14), codexUsed: (12, 2)),
            configuration: Self.allDetailed,
            ringDiameter: 22
        )
        let otherTwoDigits = StatusBarQuotaModel.make(
            presentations: makePresentations(claudeUsed: (45, 20), codexUsed: (30, 10)),
            configuration: Self.allDetailed,
            ringDiameter: 22
        )
        let full = StatusBarQuotaModel.make(
            presentations: makePresentations(claudeUsed: (0, 0), codexUsed: (0, 0)),
            configuration: Self.allDetailed,
            ringDiameter: 22
        )
        let low = StatusBarQuotaModel.make(
            presentations: makePresentations(claudeUsed: (99.5, 91), codexUsed: (100, 45)),
            configuration: Self.allDetailed,
            ringDiameter: 22
        )

        #expect(low.groups[0].rings.map(\.valueText) == ["<1%", "9%"])
        #expect(low.groups[1].rings.map(\.valueText) == ["0%", "55%"])
        // 数字为等宽字体，同位数变化不引起状态栏宽度变化。
        #expect(StatusBarQuotaLayout.imageSize(for: twoDigits) == StatusBarQuotaLayout.imageSize(for: otherTwoDigits))
        // 不再为 100% 预留空白：两位数比满额窄，一位数更窄。
        #expect(StatusBarQuotaLayout.imageSize(for: twoDigits).width < StatusBarQuotaLayout.imageSize(for: full).width)
        #expect(StatusBarQuotaLayout.imageSize(for: low).width < StatusBarQuotaLayout.imageSize(for: twoDigits).width)

        let size = StatusBarQuotaLayout.imageSize(for: full)
        #expect(size.height == 22)
        #expect(size.width > 140 && size.width < 190)

        let image = StatusBarQuotaImageRenderer.makeImage(for: low)
        #expect(image.size == StatusBarQuotaLayout.imageSize(for: low))
        #expect(!image.isTemplate)
    }

    @Test("组合图像依次绘制原有仪表盘图标、今日 token 文本与额度圆环")
    func combinedImagePutsTodayTokensBeforeQuota() throws {
        let model = StatusBarQuotaModel.make(
            presentations: makePresentations(claudeUsed: (32, 14), codexUsed: (12, 2)),
            configuration: Self.allDetailed,
            ringDiameter: 22
        )
        let symbol = try #require(NSImage(
            systemSymbolName: "gauge.with.dots.needle.33percent",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(.init(pointSize: StatusBarIconLayout.pointSize, weight: .regular)))
        let title = NSAttributedString(
            string: "1.2M\nTokens",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 9)]
        )
        let titleWidth = ceil(title.boundingRect(
            with: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin]
        ).width)

        let image = StatusBarQuotaImageRenderer.makeImage(
            for: model,
            leadingSymbol: symbol,
            leadingTitle: title
        )
        let quotaSize = StatusBarQuotaLayout.imageSize(for: model)

        // 仪表盘可见外圈按圆环直径占位，图像高度不超过圆环，避免状态栏整体缩放。
        #expect(image.size.width == ceil(
            model.ringDiameter
                + StatusBarQuotaLayout.todayTokensSymbolToTitleSpacing
                + titleWidth
                + StatusBarQuotaLayout.todayTokensToQuotaSpacing
                + quotaSize.width
        ))
        #expect(image.size.height == quotaSize.height)
        #expect(!image.isTemplate)
    }

    @Test("组合模式仪表盘可见范围最长边与额度圆环直径一致，且不超出圆环")
    func combinedImageGaugeMatchesRingDiameter() throws {
        for diameter in [StatusBarQuotaLayout.minimumRingDiameter, StatusBarQuotaLayout.defaultRingDiameter] {
            let model = StatusBarQuotaModel.make(
                presentations: makePresentations(claudeUsed: (32, 14), codexUsed: (12, 2)),
                configuration: Self.allDetailed,
                ringDiameter: diameter
            )
            let symbol = try #require(NSImage(
                systemSymbolName: "gauge.with.dots.needle.33percent",
                accessibilityDescription: nil
            )?.withSymbolConfiguration(.init(pointSize: StatusBarIconLayout.pointSize, weight: .regular)))
            let image = StatusBarQuotaImageRenderer.makeImage(
                for: model,
                leadingSymbol: symbol,
                leadingTitle: NSAttributedString(string: "1.2M\nTokens", attributes: [.font: NSFont.boldSystemFont(ofSize: 9)])
            )

            let ink = try inkBounds(in: image, columns: 0..<Int(diameter + 2))
            // 仪表盘字形宽高比随系统版本不同（macOS 27 为正圆，macOS 26 宽大于高约 10%），
            // 只要求最长边与圆环等大、另一边不超出圆环；允许 1pt 抗锯齿与字形取整误差。
            #expect(abs(max(ink.width, ink.height) - diameter) <= 1)
            #expect(ink.width <= diameter + 1)
            #expect(ink.height <= diameter + 1)
        }
    }

    @Test("圆环内图标与圆弧之间保留约 2pt 间隙")
    func agentIconKeepsGapFromRing() {
        let diameter = StatusBarQuotaLayout.defaultRingDiameter
        let ringInnerRadius = diameter / 2 - StatusBarQuotaLayout.ringLineWidth
        let iconRadius = diameter * StatusBarQuotaLayout.iconDiameterRatio / 2
        #expect(ringInnerRadius - iconRadius >= 2)
    }

    @Test("各 Agent 图标实际绘制的最远点与圆环内沿之间留空（Antigravity 单独缩小）")
    func everyAgentIconKeepsVisibleGapFromRing() throws {
        for diameter in [StatusBarQuotaLayout.minimumRingDiameter, StatusBarQuotaLayout.defaultRingDiameter] {
            for provider in SubscriptionQuotaProvider.allCases {
                let ring = StatusBarQuotaRing(
                    shortLabel: "5H",
                    remainingFraction: 1,
                    valueText: "100%",
                    severity: .normal,
                    showsValue: true
                )
                let model = StatusBarQuotaModel(
                    groups: [StatusBarQuotaGroup(provider: provider, rings: [ring], isDimmed: false)],
                    ringDiameter: diameter
                )
                let scale: CGFloat = 4
                let rep = try rasterize(StatusBarQuotaImageRenderer.makeImage(for: model), scale: scale)
                // 圆环内沿往内 0.4–1pt 的环带内不应有任何图标像素。
                let ringInnerRadius = diameter / 2 - StatusBarQuotaLayout.ringLineWidth
                let band = (ringInnerRadius - 1)...(ringInnerRadius - 0.4)
                let center = NSPoint(x: diameter / 2, y: rep.size.height / 2)
                var intrudingPixels = 0
                for x in 0..<Int(diameter * scale) {
                    for y in 0..<rep.pixelsHigh {
                        let point = NSPoint(x: (CGFloat(x) + 0.5) / scale, y: rep.size.height - (CGFloat(y) + 0.5) / scale)
                        let distance = hypot(point.x - center.x, point.y - center.y)
                        if band.contains(distance), (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                            intrudingPixels += 1
                        }
                    }
                }
                #expect(intrudingPixels == 0, "\(provider) @ \(diameter)pt")
            }
        }
    }

    @Test("圆环直径在 20–22pt 候选范围内跟随状态栏高度")
    func ringDiameterFollowsStatusBarThickness() {
        #expect(StatusBarQuotaLayout.ringDiameter(forStatusBarThickness: 24) == 22)
        #expect(StatusBarQuotaLayout.ringDiameter(forStatusBarThickness: 22) == 20)
        #expect(StatusBarQuotaLayout.ringDiameter(forStatusBarThickness: 37) == 22)
        #expect(StatusBarQuotaLayout.ringDiameter(forStatusBarThickness: 16) == 20)
    }

    @Test("Agent 图标资源可用，图像实际绘制出内容")
    func rendersAgentIcons() throws {
        #expect(NSImage(named: StatusBarQuotaImageRenderer.claudeIconName) != nil)
        #expect(NSImage(named: StatusBarQuotaImageRenderer.codexIconName) != nil)

        let model = StatusBarQuotaModel.make(
            presentations: makePresentations(claudeUsed: (32, 14), codexUsed: (85, 95)),
            configuration: { _, kind in .init(isVisible: kind == .fiveHour, style: .detailed) },
            ringDiameter: 22
        )
        let image = StatusBarQuotaImageRenderer.makeImage(for: model)

        // 第一个圆环内圈应绘制出图标，而不只有圆弧。
        let iconPixels = try opaquePixelCount(in: image, rect: NSRect(x: 6, y: 6, width: 10, height: 10))
        #expect(iconPixels > 50)
    }

    // MARK: - Helpers

    /// 以浅色外观按指定倍率渲染图像。
    private func rasterize(_ image: NSImage, scale: CGFloat) throws -> NSBitmapImageRep {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(image.size.width * scale),
            pixelsHigh: Int(image.size.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            image.draw(in: NSRect(origin: .zero, size: image.size))
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// 圆环中心线上指定角度（数学坐标，0° 为 3 点方向）处像素的透明度；圆心位于图像左侧首个圆环单元中心。
    private func ringAlpha(in rep: NSBitmapImageRep, diameter: CGFloat, angle: CGFloat) -> CGFloat {
        let scale = CGFloat(rep.pixelsWide) / rep.size.width
        let radius = (diameter - StatusBarQuotaLayout.ringLineWidth) / 2
        let radians = angle * .pi / 180
        let x = diameter / 2 + radius * cos(radians)
        let y = rep.size.height / 2 + radius * sin(radians)
        // 位图行号自上而下。
        return rep.colorAt(x: Int(x * scale), y: Int((rep.size.height - y) * scale))?.alphaComponent ?? 0
    }

    /// 指定列范围（点坐标）内可见像素的外接尺寸（点）。
    private func inkBounds(in image: NSImage, columns: Range<Int>) throws -> NSSize {
        let scale: CGFloat = 4
        let rep = try rasterize(image, scale: scale)
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
        for x in Int(CGFloat(columns.lowerBound) * scale)..<Int(CGFloat(columns.upperBound) * scale) {
            for y in 0..<rep.pixelsHigh where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.15 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return .zero }
        return NSSize(width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
    }

    /// 以 2x 浅色外观渲染图像，统计指定区域（点坐标）内不透明像素数。
    private func opaquePixelCount(in image: NSImage, rect: NSRect) throws -> Int {
        let rep = try rasterize(image, scale: 2)
        var count = 0
        for x in Int(rect.minX * 2)..<Int(rect.maxX * 2) {
            for y in Int(rect.minY * 2)..<Int(rect.maxY * 2) where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                count += 1
            }
        }
        return count
    }

    private static let allDetailed: (SubscriptionQuotaProvider, SubscriptionQuotaWindowKind)
        -> StatusBarQuotaWindowConfiguration = { _, _ in .defaultConfiguration }

    private func makePresentations(
        claudeUsed: (Double, Double),
        codexUsed: (Double, Double)
    ) -> [SubscriptionQuotaProviderPresentation] {
        [
            SubscriptionQuotaPresenter.make(
                provider: .claude,
                state: SubscriptionQuotaProviderState(
                    result: .snapshot(snapshot(provider: .claude, used: claudeUsed)),
                    lastReadFailed: false
                ),
                now: now,
                language: .zhHans
            ),
            SubscriptionQuotaPresenter.make(
                provider: .codex,
                state: SubscriptionQuotaProviderState(
                    result: .snapshot(snapshot(provider: .codex, used: codexUsed)),
                    lastReadFailed: false
                ),
                now: now,
                language: .zhHans
            ),
        ]
    }

    private func snapshot(
        provider: SubscriptionQuotaProvider,
        used: (Double, Double),
        recordedSecondsAgo: TimeInterval = 60
    ) -> SubscriptionQuotaSnapshot {
        var windows: [SubscriptionQuotaWindowKind: SubscriptionQuotaWindow] = [:]
        windows[.fiveHour] = SubscriptionQuotaWindow(usedPercent: used.0, resetsAt: now.addingTimeInterval(3_600))
        windows[.sevenDay] = SubscriptionQuotaWindow(usedPercent: used.1, resetsAt: now.addingTimeInterval(86_400))
        return SubscriptionQuotaSnapshot(
            provider: provider,
            accountID: nil,
            bucketID: nil,
            recordedAt: now.addingTimeInterval(-recordedSecondsAgo),
            windows: windows
        )
    }
}
