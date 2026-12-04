import AppKit

/// 状态栏中单个额度窗口：Agent 圆环单元中的一段圆弧（单周期时为整环）；详细模式环外另有百分比与周期两行文本。
struct StatusBarQuotaRing: Equatable {
    let shortLabel: String
    /// 0...1 的剩余比例；nil 表示没有可展示的值，绘制虚线灰环。
    let remainingFraction: Double?
    let valueText: String
    let severity: SubscriptionQuotaSeverity
    /// 详细模式在圆环右侧绘制剩余百分比（上）与周期（下）；简洁模式只绘制圆环，周期叠加在图标中心。
    let showsValue: Bool
}

/// 同一个 Agent 的额度窗口，共用一个圆环单元：
/// 只展示一个周期时为单环；同时展示 5H、7D 时为上下两段的分段环：下段长弧为 5H、上段短弧为 7D。
struct StatusBarQuotaGroup: Equatable {
    let provider: SubscriptionQuotaProvider
    /// 按 5H、7D 顺序排列：分段环依次对应下段长弧、上段短弧，环外文本从左到右排列。
    let rings: [StatusBarQuotaRing]
    /// 旧记录整体弱化。
    let isDimmed: Bool
}

/// 状态栏额度图像的完整输入；Equatable 用于跳过无变化的重绘与重新布局。
struct StatusBarQuotaModel: Equatable {
    let groups: [StatusBarQuotaGroup]
    let ringDiameter: CGFloat

    /// 按固定的 Claude、Codex 与 5H、7D 顺序，依设置页中每个周期的展示配置生成状态栏模型。
    /// - Parameters:
    ///   - presentations: 两个 Agent 的展示模型。
    ///   - configuration: 某个 Agent 某个周期是否展示及简洁 / 详细样式。
    ///   - ringDiameter: 圆环直径。
    /// - Returns: 只包含需展示周期的模型；某个 Agent 的周期全部关闭时整组省略。
    static func make(
        presentations: [SubscriptionQuotaProviderPresentation],
        configuration: (SubscriptionQuotaProvider, SubscriptionQuotaWindowKind) -> StatusBarQuotaWindowConfiguration,
        ringDiameter: CGFloat
    ) -> StatusBarQuotaModel {
        let groups = presentations.compactMap { presentation -> StatusBarQuotaGroup? in
            let rings = SubscriptionQuotaWindowKind.allCases.compactMap { kind -> StatusBarQuotaRing? in
                let windowConfiguration = configuration(presentation.provider, kind)
                guard windowConfiguration.isVisible,
                      let window = presentation.windows.first(where: { $0.kind == kind }) else {
                    return nil
                }
                return StatusBarQuotaRing(
                    shortLabel: window.shortLabel,
                    remainingFraction: window.remainingPercent.map { $0 / 100 },
                    valueText: window.valueText,
                    severity: window.severity,
                    showsValue: windowConfiguration.style.showsValue
                )
            }
            guard !rings.isEmpty else { return nil }
            return StatusBarQuotaGroup(
                provider: presentation.provider,
                rings: rings,
                isDimmed: presentation.isStale
            )
        }
        return StatusBarQuotaModel(groups: groups, ringDiameter: ringDiameter)
    }
}

/// 圆环单元中一个周期占据的圆弧，角度制、数学坐标（0° 为 3 点方向，逆时针为正）。
struct StatusBarQuotaArc: Equatable {
    /// 圆弧可见范围的中点；剩余额度以此为中心向两端对称铺开，额度减少时左右两端同时收缩。
    let centerAngle: CGFloat
    /// 以中点为中心的可见跨度；360 表示整环。
    let sweep: CGFloat

    var isFullCircle: Bool { sweep >= 360 }
}

/// 状态栏额度布局参数。
enum StatusBarQuotaLayout {
    static let defaultRingDiameter: CGFloat = 22
    static let minimumRingDiameter: CGFloat = 20
    static let ringLineWidth: CGFloat = 1.75
    /// 图标与圆弧之间保留约 2pt 间隙（22pt 圆环内图标约 14pt）；单环与分段环一致。
    static let iconDiameterRatio: CGFloat = 0.64
    /// Antigravity 图标在 `iconDiameterRatio` 基础上的额外缩放。
    /// 其 "A" 字形两脚伸到画布左下、右下角，最远点距中心约为边长的 0.67，
    /// 而 Claude、Codex 大致为圆形，约 0.51–0.55；按同一尺寸绘制时脚尖会压到圆环内沿。
    /// 缩到 0.8 后最远点约 0.54 边长，与 Claude 相当，和圆弧之间留出相近的间隙。
    static let antigravityIconScale: CGFloat = 0.8
    /// 同时展示两个周期时，同一圆环拆成上下两段，5H : 7D 约 2 : 1：
    /// 下段长弧为 5H，以 6 点为中心约占 220°；上段短弧为 7D，以 12 点为中心占其余约 110°；
    /// 两段之间在约 10 点、2 点方向各留约 15° 可见缺口。
    /// 5H 在一次会话内变化快、最常先触顶，用长弧可以看清细小变化；7D 一周才重置、变化慢，短弧已足够。
    /// 长弧放在上方的样式经评审观感不佳，因此长弧放在下方、短弧在上方。
    /// 缺口原为 30°（弦长约 5pt），整圈 1/6 留空显得松散；15° 在 22pt 圆环上弦长约 2.6pt，
    /// 约为线宽的 1.5 倍、Retina 下约 5px，两段仍清晰分开。
    static let splitFiveHourArcSweep: CGFloat = 220
    static let splitGapSweep: CGFloat = 15
    /// 简洁模式叠加在图标中心的周期字号，尽量小以少遮挡 Agent 图标；
    /// Retina 下 5pt 镂空笔画约 2px 仍可辨认，4.5pt 起笔画只剩 1px、开始糊成一片。
    static let periodFontSize: CGFloat = 5
    /// 周期字形外沿描边宽度（pt）；随字号收细，避免描边填满字形内部。
    static let periodOutlineWidth: CGFloat = 0.5
    /// 详细模式环外两行文本，字号与行高沿用今日 token 标题（数字 9pt 粗体 / 单位 7pt）。
    static let valueFontSize: CGFloat = 9
    static let valueLineHeight: CGFloat = 10
    static let valuePeriodFontSize: CGFloat = 7
    static let valuePeriodLineHeight: CGFloat = 8
    /// 数字左侧字形留白约 0.25pt，可见间隔约 4.25pt，与仪表盘图标到今日 token 文本一致。
    static let ringToValueSpacing: CGFloat = 4
    /// 同一 Agent 相邻两段环外文本（5H、7D）之间的间距。
    static let windowSpacing: CGFloat = 6
    /// 环外文本宽度向上取整并含字形右侧留白，可见间隔约比该值多 0.75pt；
    /// 取 6.5 使分组间可见间隔与今日 token 文本到首个圆环一致（约 7.25pt）。
    static let providerSpacing: CGFloat = 6.5
    /// 组合模式中今日 token 文本与第一个额度圆环之间的间距。
    static let todayTokensToQuotaSpacing: CGFloat = 6
    /// 组合模式中仪表盘可见外圈到今日 token 文本的间距；加上文本左侧字形留白，
    /// 可见间隔约 4.25pt，与圆环到百分比一致。
    static let todayTokensSymbolToTitleSpacing: CGFloat = 3.25
    static let dimmedAlpha: CGFloat = 0.55
    /// 已用额度轨道相对 labelColor 的透明度：0.22 在浅色状态栏上几乎看不见已用部分；
    /// 0.4 在透出壁纸的实际状态栏上仍难以分辨，提高到 0.6 使已用段清楚可见，
    /// 同时仍明显弱于以 labelColor 原色绘制的剩余额度圆弧。
    static let usedTrackAlpha: CGFloat = 0.6
    /// 无数据虚线灰环的透明度与线段 / 间隔。
    static let unknownTrackAlpha: CGFloat = 0.45
    static let unknownTrackDash: [CGFloat] = [2, 2]

    /// 圆环直径跟随系统状态栏高度，在 20–22pt 候选范围内取值，并为上下留出 1pt。
    static func ringDiameter(forStatusBarThickness thickness: CGFloat) -> CGFloat {
        min(defaultRingDiameter, max(minimumRingDiameter, thickness - 2))
    }

    static var valueFont: NSFont {
        .monospacedDigitSystemFont(ofSize: valueFontSize, weight: .bold)
    }

    static var valuePeriodFont: NSFont {
        .systemFont(ofSize: valuePeriodFontSize)
    }

    static var periodFont: NSFont {
        .systemFont(ofSize: periodFontSize, weight: .bold)
    }

    /// 按 Agent 返回圈内图标相对 `iconDiameterRatio` 的缩放，使不同外形的图标与圆弧保留相近间隙。
    /// - Parameter provider: 订阅额度来源工具。
    /// - Returns: 1 表示按标准尺寸绘制。
    static func iconScale(for provider: SubscriptionQuotaProvider) -> CGFloat {
        switch provider {
        case .claude, .codex:
            return 1
        case .antigravity:
            return antigravityIconScale
        }
    }

    /// 圆环单元中各周期对应的圆弧。
    /// - Parameter ringCount: 需展示的周期数（按 5H、7D 顺序）。
    /// - Returns: 单个周期为以 12 点为中心的整环；两个周期时按 5H、7D 顺序依次为
    ///   以 6 点为中心的下段长弧、以 12 点为中心的上段短弧。
    ///   剩余额度均从圆弧中点向两端对称铺开，额度减少时左右两端同时收缩：
    ///   整环的缺口从 6 点方向出现并向两侧扩大，上段、下段各自从靠近缺口的两端往中点收回。
    static func arcs(forRingCount ringCount: Int) -> [StatusBarQuotaArc] {
        guard ringCount > 1 else { return [StatusBarQuotaArc(centerAngle: 90, sweep: 360)] }
        return [
            StatusBarQuotaArc(centerAngle: -90, sweep: splitFiveHourArcSweep),
            StatusBarQuotaArc(centerAngle: 90, sweep: 360 - splitFiveHourArcSweep - 2 * splitGapSweep),
        ]
    }

    /// 详细模式环外文本：剩余百分比在上、周期在下，与今日 token 的“数字 / 单位”排布一致。
    /// 周期移出圆环，避免压住圈内 Agent 图标。
    static func valueText(for ring: StatusBarQuotaRing) -> NSAttributedString {
        func paragraph(lineHeight: CGFloat) -> NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
            return style
        }
        let text = NSMutableAttributedString(
            string: ring.valueText,
            attributes: [
                .font: valueFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph(lineHeight: valueLineHeight),
            ]
        )
        text.append(NSAttributedString(
            string: "\n\(ring.shortLabel)",
            attributes: [
                .font: valuePeriodFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph(lineHeight: valuePeriodLineHeight),
            ]
        ))
        return text
    }

    /// 环外文本按实际宽度占位，不为 `100%` 预留空白，使各段间隔保持一致、整体更窄。
    /// 数字为等宽字体，宽度只在字符数变化（如 `100%`→`99%`、`10%`→`9%`）时改变，不会持续抖动。
    static func valueSize(for ring: StatusBarQuotaRing) -> NSSize {
        let bounds = valueText(for: ring).boundingRect(
            with: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin]
        )
        return NSSize(width: ceil(bounds.width), height: ceil(bounds.height))
    }

    /// 单个 Agent 占用的宽度：一个圆环单元，详细模式的周期依次在右侧追加环外文本。
    static func groupWidth(for group: StatusBarQuotaGroup, diameter: CGFloat) -> CGFloat {
        group.rings.filter(\.showsValue).enumerated().reduce(diameter) { width, item in
            width + (item.offset == 0 ? ringToValueSpacing : windowSpacing) + valueSize(for: item.element).width
        }
    }

    /// 图像尺寸由分组、窗口、简洁 / 详细样式、圆环直径与百分比字符数决定。
    static func imageSize(for model: StatusBarQuotaModel) -> NSSize {
        let groupsWidth = model.groups.reduce(0) { $0 + groupWidth(for: $1, diameter: model.ringDiameter) }
        let spacing = CGFloat(max(0, model.groups.count - 1)) * providerSpacing
        return NSSize(width: ceil(groupsWidth + spacing), height: model.ringDiameter)
    }
}

/// 将额度模型绘制为单张状态栏图像。
///
/// 继续交给原生 `NSStatusBarButton` 以 image-only 方式绘制，不添加自定义子视图，
/// 避免进入状态栏场景的持续布局失效。颜色在绘制时按按钮当前外观解析，
/// 因此图标、正常圆弧与数字始终使用系统单色，只有低额度圆弧使用强调色。
enum StatusBarQuotaImageRenderer {
    static let claudeIconName = "AgentClaude"
    static let codexIconName = "AgentCodex"
    static let antigravityIconName = "AgentAntigravity"

    /// 返回指定订阅额度来源对应的单色模板图标资源名。
    /// - Parameter provider: 订阅额度来源工具。
    /// - Returns: Asset Catalog 中的 imageset 名称。
    static func iconName(for provider: SubscriptionQuotaProvider) -> String {
        switch provider {
        case .claude:
            return claudeIconName
        case .codex:
            return codexIconName
        case .antigravity:
            return antigravityIconName
        }
    }

    /// 生成状态栏额度图像。
    /// - Parameter model: 分组、窗口与圆环直径。
    /// - Returns: 非 template 图像；尺寸由窗口、样式与百分比字符数决定，绘制时才解析外观颜色。
    static func makeImage(for model: StatusBarQuotaModel) -> NSImage {
        let size = StatusBarQuotaLayout.imageSize(for: model)
        let icons = agentIcons()

        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(model: model, icons: icons, height: size.height, in: context)
            return true
        }
        image.isTemplate = false
        return image
    }

    /// 生成“今日 Tokens + 额度”组合图像：原有仪表盘图标与今日 token 文本在前，额度圆环在后。
    ///
    /// NSStatusBarButton 只能把 image 放在 title 一侧，无法让圆环排在原生标题之后，
    /// 因此组合模式把三部分绘制进同一张图；文本沿用原有标题的字体、字号与双行排布。
    /// 仪表盘可见外圈按圆环直径绘制，使两者一样大；图像高度不超过圆环，避免状态栏整体缩放。
    /// - Parameters:
    ///   - model: 额度圆环模型。
    ///   - leadingSymbol: 原有今日 token 档位图标（template）。
    ///   - leadingTitle: 今日 token 双行文本，不含状态栏 cell 专用的 baseline 偏移。
    /// - Returns: 非 template 图像；图标与文本按绘制时外观着色。
    static func makeImage(
        for model: StatusBarQuotaModel,
        leadingSymbol: NSImage,
        leadingTitle: NSAttributedString
    ) -> NSImage {
        let quotaSize = StatusBarQuotaLayout.imageSize(for: model)
        // 可见外圈占据 ringDiameter 见方。SF Symbol 画布四周的透明边与字形在画布中的位置随系统版本变化
        // （macOS 27 为 21pt 画布居中 18pt 字形，macOS 26 字形不居中），按固定比例与画布居中会让仪表盘
        // 偏移并被图像上下边裁掉，因此按字形实际可见范围缩放并居中；超出图像的部分只是透明边。
        let symbolSide = model.ringDiameter
        let glyphBounds = visibleBounds(of: leadingSymbol) ?? NSRect(origin: .zero, size: leadingSymbol.size)
        let symbolScale = symbolSide / max(glyphBounds.width, glyphBounds.height)
        let symbolDrawSize = NSSize(
            width: leadingSymbol.size.width * symbolScale,
            height: leadingSymbol.size.height * symbolScale
        )
        let titleBounds = leadingTitle.boundingRect(
            with: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin]
        )
        let titleSize = NSSize(width: ceil(titleBounds.width), height: ceil(titleBounds.height))
        let height = max(quotaSize.height, symbolSide, titleSize.height)
        let titleOriginX = symbolSide + StatusBarQuotaLayout.todayTokensSymbolToTitleSpacing
        let quotaOriginX = titleOriginX + titleSize.width + StatusBarQuotaLayout.todayTokensToQuotaSpacing
        let size = NSSize(width: ceil(quotaOriginX + quotaSize.width), height: height)
        let icons = agentIcons()

        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let symbolRect = NSRect(
                x: (symbolSide - glyphBounds.width * symbolScale) / 2 - glyphBounds.minX * symbolScale,
                y: (height - glyphBounds.height * symbolScale) / 2 - glyphBounds.minY * symbolScale,
                width: symbolDrawSize.width,
                height: symbolDrawSize.height
            )
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            leadingSymbol.draw(in: symbolRect)
            context.setBlendMode(.sourceIn)
            context.setFillColor(NSColor.labelColor.cgColor)
            context.fill(symbolRect)
            context.endTransparencyLayer()

            leadingTitle.draw(
                with: NSRect(
                    x: titleOriginX,
                    y: (height - titleSize.height) / 2,
                    width: titleSize.width,
                    height: titleSize.height
                ),
                options: [.usesLineFragmentOrigin]
            )

            context.saveGState()
            context.translateBy(x: quotaOriginX, y: 0)
            draw(model: model, icons: icons, height: height, in: context)
            context.restoreGState()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// 按透明度统计图像中可见像素的范围。
    /// - Parameter image: 待测图像（template 亦可，只看透明度）。
    /// - Returns: 点坐标、原点在左下的可见范围；图像为空或无法创建位图时返回 nil。
    private static func visibleBounds(of image: NSImage) -> NSRect? {
        let scale: CGFloat = 4
        let pixelsWide = Int(ceil(image.size.width * scale))
        let pixelsHigh = Int(ceil(image.size.height * scale))
        guard pixelsWide > 0, pixelsHigh > 0,
              let rep = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: pixelsWide,
                  pixelsHigh: pixelsHigh,
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bytesPerRow: pixelsWide * 4,
                  bitsPerPixel: 32
              ) else {
            return nil
        }
        rep.size = image.size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: image.size))
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.bitmapData else { return nil }
        // 透明度低于约 15% 的抗锯齿边缘不计入可见范围。
        let alphaThreshold: UInt8 = 38
        var minX = Int.max, maxX = -1, minRow = Int.max, maxRow = -1
        for row in 0..<pixelsHigh {
            for column in 0..<pixelsWide where data[row * rep.bytesPerRow + column * 4 + 3] > alphaThreshold {
                minX = min(minX, column)
                maxX = max(maxX, column)
                minRow = min(minRow, row)
                maxRow = max(maxRow, row)
            }
        }
        guard maxX >= 0 else { return nil }
        // 位图行号自上而下，转换为原点在左下的点坐标。
        return NSRect(
            x: CGFloat(minX) / scale,
            y: image.size.height - CGFloat(maxRow + 1) / scale,
            width: CGFloat(maxX - minX + 1) / scale,
            height: CGFloat(maxRow - minRow + 1) / scale
        )
    }

    private static func agentIcons() -> [SubscriptionQuotaProvider: NSImage] {
        Dictionary(
            uniqueKeysWithValues: SubscriptionQuotaProvider.allCases.compactMap { provider in
                NSImage(named: iconName(for: provider)).map { (provider, $0) }
            }
        )
    }

    private static func draw(
        model: StatusBarQuotaModel,
        icons: [SubscriptionQuotaProvider: NSImage],
        height: CGFloat,
        in context: CGContext
    ) {
        let diameter = model.ringDiameter
        var x: CGFloat = 0
        for (groupIndex, group) in model.groups.enumerated() {
            if groupIndex > 0 {
                x += StatusBarQuotaLayout.providerSpacing
            }
            context.saveGState()
            if group.isDimmed {
                context.setAlpha(StatusBarQuotaLayout.dimmedAlpha)
            }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            let ringRect = NSRect(x: x, y: (height - diameter) / 2, width: diameter, height: diameter)
            drawRings(
                group.rings,
                icon: icons[group.provider],
                iconScale: StatusBarQuotaLayout.iconScale(for: group.provider),
                in: ringRect,
                context: context
            )
            x += diameter
            for (valueIndex, ring) in group.rings.filter(\.showsValue).enumerated() {
                x += valueIndex == 0 ? StatusBarQuotaLayout.ringToValueSpacing : StatusBarQuotaLayout.windowSpacing
                let valueSize = StatusBarQuotaLayout.valueSize(for: ring)
                StatusBarQuotaLayout.valueText(for: ring).draw(
                    with: NSRect(
                        x: x,
                        y: (height - valueSize.height) / 2,
                        width: valueSize.width,
                        height: valueSize.height
                    ),
                    options: [.usesLineFragmentOrigin]
                )
                x += valueSize.width
            }
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }

    /// 绘制一个 Agent 的圆环单元：单个周期为整环；两个周期为同一圆环上的上下两段，
    /// `rings[0]`（5H）为下段长弧、`rings[1]`（7D）为上段短弧，图标居中。
    /// `iconScale` 为该 Agent 图标相对标准尺寸的缩放，见 `StatusBarQuotaLayout.iconScale(for:)`。
    private static func drawRings(
        _ rings: [StatusBarQuotaRing],
        icon: NSImage?,
        iconScale: CGFloat,
        in rect: NSRect,
        context: CGContext
    ) {
        let isSplit = rings.count > 1
        let labelColor = NSColor.labelColor
        for (ring, arc) in zip(rings, StatusBarQuotaLayout.arcs(forRingCount: rings.count)) {
            drawRing(ring, arc: arc, in: rect, lineWidth: StatusBarQuotaLayout.ringLineWidth)
        }

        let iconSide = rect.width * StatusBarQuotaLayout.iconDiameterRatio * iconScale
        let iconRect = NSRect(
            x: rect.midX - iconSide / 2,
            y: rect.midY - iconSide / 2,
            width: iconSide,
            height: iconSide
        )
        // 图标与周期在独立透明层内合成，镂空只作用于图标本身，不会擦掉状态栏选中背景。
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        if let icon {
            icon.draw(in: iconRect)
            context.setBlendMode(.sourceIn)
            context.setFillColor(labelColor.cgColor)
            context.fill(iconRect)
            context.setBlendMode(.normal)
        }
        // 详细模式的周期已在环外第二行；简洁模式没有环外文本，单环时周期仍叠加在图标中心。
        // 分段环的两个周期无法同时叠加，改由上下两段区分周期。
        if !isSplit, let ring = rings.first, !ring.showsValue {
            drawPeriodLabel(ring.shortLabel, centeredIn: iconRect, color: labelColor, context: context)
        }
        context.endTransparencyLayer()
    }

    /// 在圆环指定圆弧上绘制一个周期：已用额度轨道（无数据时为虚线灰色）与剩余额度圆弧，
    /// 剩余额度以圆弧中点为中心向两端对称铺开，已用部分平均分布在左右两端。
    private static func drawRing(
        _ ring: StatusBarQuotaRing,
        arc: StatusBarQuotaArc,
        in rect: NSRect,
        lineWidth: CGFloat
    ) {
        let labelColor = NSColor.labelColor
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let radius = (rect.width - lineWidth) / 2
        // 分段圆弧使用圆头，圆头会沿圆周多出半个线宽；路径两端各收回对应角度，
        // 使可见端点落在设计角度上，缺口大小不随线宽变化。
        let capInset = arc.isFullCircle ? 0 : (lineWidth / 2) / radius * 180 / .pi

        /// 以 `centerAngle` 为中点、两侧各占 `sweep / 2` 的圆弧路径。
        func arcPath(sweep: CGFloat) -> NSBezierPath {
            let path = NSBezierPath()
            path.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: arc.centerAngle + sweep / 2,
                endAngle: arc.centerAngle - sweep / 2,
                clockwise: true
            )
            path.lineWidth = lineWidth
            return path
        }

        let isUnknown = ring.remainingFraction == nil
        // 圆头会把 2pt 虚线段连成实线，虚线轨道保持平头并铺满可见范围；实线轨道与填充圆弧共用圆头端点。
        let track: NSBezierPath
        if arc.isFullCircle {
            track = NSBezierPath(ovalIn: rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2))
        } else if isUnknown {
            track = arcPath(sweep: arc.sweep)
        } else {
            track = arcPath(sweep: arc.sweep - 2 * capInset)
            track.lineCapStyle = .round
        }
        track.lineWidth = lineWidth
        if isUnknown {
            let dash = StatusBarQuotaLayout.unknownTrackDash
            track.setLineDash(dash, count: dash.count, phase: 0)
            labelColor.withAlphaComponent(StatusBarQuotaLayout.unknownTrackAlpha).setStroke()
        } else {
            labelColor.withAlphaComponent(StatusBarQuotaLayout.usedTrackAlpha).setStroke()
        }
        track.stroke()

        guard let fraction = ring.remainingFraction, fraction > 0 else { return }
        let clampedFraction = min(fraction, 1)
        let fill = arcPath(sweep: (arc.sweep - 2 * capInset) * clampedFraction)
        // 整环满额时首尾在 6 点处相接，圆头会在接缝处叠出凸起，改用平头。
        fill.lineCapStyle = arc.isFullCircle && clampedFraction >= 1 ? .butt : .round
        arcColor(for: ring.severity).setStroke()
        fill.stroke()
    }

    /// 周期与图标共享同一中心：先描一圈细外沿，再把字面从图标中镂空，
    /// 字面因此呈现相对图标的反色，且不需要独立底色块。
    private static func drawPeriodLabel(
        _ label: String,
        centeredIn rect: NSRect,
        color: NSColor,
        context: CGContext
    ) {
        let font = StatusBarQuotaLayout.periodFont
        let text = label as NSString
        let textSize = text.size(withAttributes: [.font: font])
        let origin = NSPoint(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2
        )
        // NSAttributedString 描边宽度以字号百分比表示，正值表示只描边不填充。
        let outlineStrokePercent = StatusBarQuotaLayout.periodOutlineWidth * 2 / font.pointSize * 100
        text.draw(at: origin, withAttributes: [
            .font: font,
            .strokeColor: color,
            .strokeWidth: outlineStrokePercent,
        ])
        context.setBlendMode(.destinationOut)
        text.draw(at: origin, withAttributes: [
            .font: font,
            .foregroundColor: NSColor.black,
        ])
        context.setBlendMode(.normal)
    }

    private static func arcColor(for severity: SubscriptionQuotaSeverity) -> NSColor {
        switch severity {
        case .normal:
            return .labelColor
        case .warning:
            return .systemOrange
        case .danger:
            return .systemRed
        }
    }
}
