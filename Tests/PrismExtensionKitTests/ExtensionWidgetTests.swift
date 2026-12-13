import Foundation
import PrismExtensionKit
import PrismExtensionTesting
import Testing

private struct DashboardExtension: PrismExtension {
    func widget(_ widget: String, context: PrismContext) async throws -> ExtensionWidgetContent {
        switch widget {
        case "status":
            let label = context.preferences.string("label", default: "Operational")
            return .status(ExtensionStatusCard(
                title: label,
                subtitle: context.preferences.string("env", default: "prod"),
                tint: "green",
                actions: [
                    ExtensionAction(id: "open", title: "Open", kind: .open(url: URL(string: "https://example.com")!)),
                ]
            ))
        case "list":
            return .list(ExtensionListCard(
                layout: .rows,
                items: [
                    ExtensionListCard.Item(
                        id: "pr-1", title: "Add widget API", subtitle: "prism",
                        actions: [ExtensionAction(id: "approve", title: "Approve")]
                    ),
                ]
            ))
        default:
            throw PrismExtensionError("Unknown widget \(widget).")
        }
    }

    func performWidgetAction(
        action: String, item: String?, widget: String, context: PrismContext
    ) async throws -> ExtensionActionResult {
        let env = context.preferences.string("env", default: "prod")
        await context.setState(.string("\(widget):\(item ?? "-"):\(action):\(env)"), for: "lastAction")
        return .reload(message: "Done")
    }
}

@Suite("Widget API protocol and runtime")
struct ExtensionWidgetTests {
    private func decode<Value: Decodable>(_ type: Value.Type, _ json: String) throws -> Value {
        try ExtensionWire.decode(type, from: Data(json.utf8))
    }

    @Test("all seven general widget templates round-trip with lenient text and chart point decoding")
    func templatesRoundTrip() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        let status = try decode(ExtensionWidgetContent.self, #"""
        {"template":"status","title":"All systems operational","tint":"green","updatedAt":1760000000,"isStale":true,
         "actions":[{"id":"open","title":"Status Page","kind":"open","url":"https://example.com"},
                    {"id":"cfg","title":"Settings","kind":"openSettings"},
                    {"id":"cmd","title":"Open List","kind":"command","commandID":"issues"}]}
        """#)
        guard case let .status(statusCard) = status else {
            Issue.record("Expected status")
            return
        }
        #expect(statusCard.title == "All systems operational" && statusCard.isStale)
        #expect(statusCard.updatedAt == now)
        #expect(statusCard.actions.count == 3)
        #expect(statusCard.actions[1].kind == .openSettings)
        #expect(statusCard.actions[2].kind == .command(id: "issues"))
        #expect(try ExtensionWire.roundTrip(status) == status)

        let gauges = try decode(ExtensionWidgetContent.self, #"""
        {"template":"gauges","variant":"dial","items":[
          {"id":"cpu","title":"CPU","fraction":0.34,"value":"34%","resetsAt":1760003600,"isStale":true,"help":"15m ago"}]}
        """#)
        guard case let .gauges(gaugesCard) = gauges else {
            Issue.record("Expected gauges")
            return
        }
        #expect(gaugesCard.variant == .dial && gaugesCard.items[0].isStale && gaugesCard.items[0].resetsAt != nil)
        #expect(try ExtensionWire.roundTrip(gauges) == gauges)

        let stats = try decode(ExtensionWidgetContent.self, #"""
        {"template":"stats","items":[{"id":"steps","title":"Steps","value":"8,214","fraction":0.82,"isStale":true}]}
        """#)
        #expect(try ExtensionWire.roundTrip(stats) == stats)

        let list = try decode(ExtensionWidgetContent.self, #"""
        {"template":"list","layout":"rows","items":[
          {"id":"a","title":"Fix bug","subtitle":"repo","accessories":[{"text":"#12","style":"tag"}]},
          {"id":"b","title":"AAPL","subtitle":{"value":"+1.2%","tint":"green"}}],
         "emptyState":{"title":"No items","subtitle":"All clear"}}
        """#)
        guard case let .list(listCard) = list else {
            Issue.record("Expected list")
            return
        }
        #expect(listCard.layout == .rows)
        #expect(listCard.items[0].subtitle == ExtensionWidgetText("repo"))
        #expect(listCard.items[1].subtitle == ExtensionWidgetText("+1.2%", tint: "green"))
        #expect(try ExtensionWire.roundTrip(list) == list)

        let charts = try decode(ExtensionWidgetContent.self, #"""
        {"template":"charts","items":[
          {"id":"untimed","title":"CPU","points":[10,20,null,30],"min":0,"max":100,"referenceLine":80},
          {"id":"timed","title":"Latency","points":[{"time":1760000000,"value":180},{"time":1760000060,"value":null},{"time":1760000120,"value":240}]}]}
        """#)
        guard case let .charts(chartsCard) = charts else {
            Issue.record("Expected charts")
            return
        }
        #expect(chartsCard.items[0].points.map(\.value) == [10, 20, nil, 30])
        #expect(chartsCard.items[1].points[0].time == now && chartsCard.items[1].points[1].value == nil)
        #expect(try ExtensionWire.roundTrip(charts) == charts)

        let timer = try decode(ExtensionWidgetContent.self, #"""
        {"template":"timer","title":"Focus","endsAt":1760001500,"duration":1500,"pausedAt":1760000600,"tint":"red"}
        """#)
        #expect(try ExtensionWire.roundTrip(timer) == timer)

        let media = try decode(ExtensionWidgetContent.self, #"""
        {"template":"media",
         "media":{"title":"Song","artist":"Band","artworkURL":"https://example.com/art.png","duration":240,"position":45,"observedAt":1760000000,"isPlaying":true},
         "togglePlaybackAction":{"id":"play","title":"Play / Pause","kind":"perform"}}
        """#)
        guard case let .media(mediaCard) = media else {
            Issue.record("Expected media")
            return
        }
        #expect(mediaCard.media?.currentPosition(at: now.addingTimeInterval(15)) == 60)
        #expect(mediaCard.media?.currentPosition(at: now.addingTimeInterval(500)) == 240)
        #expect(try ExtensionWire.roundTrip(media) == media)
    }

    @Test("normalization enforces item limits, clamps fractions, filters non-finite points, and downsamples charts")
    func normalizationLimits() {
        let manyGauges = (0..<20).map { idx in
            ExtensionGaugesCard.Item(
                id: idx == 1 ? "0" : "\(idx)",
                title: "G\(idx)",
                fraction: idx == 0 ? 1.5 : (idx == 2 ? .nan : -0.4)
            )
        }
        guard case let .gauges(normGauges) = ExtensionWidgetContent.gauges(ExtensionGaugesCard(items: manyGauges)).normalized() else {
            Issue.record("Expected gauges")
            return
        }
        #expect(normGauges.items.count == ExtensionWidgetLimits.maximumItems)
        #expect(normGauges.items[0].fraction == 1)
        #expect(normGauges.items[1].id == "2" && normGauges.items[1].fraction == nil)
        #expect(normGauges.items[2].fraction == 0)

        // Untimed chart past 120 points keeps last 120, drops NaN/Inf, strips invalid bounds & reference line.
        let untimedPoints = (0..<150).map { ExtensionChartsCard.Point(value: Double($0)) }
            + [ExtensionChartsCard.Point(value: .nan), ExtensionChartsCard.Point(value: .infinity), ExtensionChartsCard.Point(value: nil)]
        let untimedItem = ExtensionChartsCard.Item(
            id: "u", title: "U", points: untimedPoints,
            min: 100, max: 50, referenceLine: .infinity,
            start: Date(timeIntervalSince1970: 100), end: Date(timeIntervalSince1970: 200)
        )
        // Timed chart past 120 points downsamples keeping extrema within limit.
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        let timedPoints = (0..<300).map { idx in
            let v: Double? = idx == 150 ? 999.0 : (idx == 151 ? -50.0 : Double(idx % 10))
            return ExtensionChartsCard.Point(time: base.addingTimeInterval(Double(idx * 60)), value: v)
        }
        let timedItem = ExtensionChartsCard.Item(
            id: "t", title: "T", points: timedPoints,
            min: 0, max: 100, referenceLine: 150
        )
        guard case let .charts(normCharts) = ExtensionWidgetContent.charts(
            ExtensionChartsCard(items: [untimedItem, timedItem])
        ).normalized() else {
            Issue.record("Expected charts")
            return
        }
        #expect(normCharts.items[0].points.count == ExtensionWidgetLimits.maximumChartPoints)
        #expect(normCharts.items[0].points.last?.value == nil)
        #expect(normCharts.items[0].min == nil && normCharts.items[0].max == nil)
        #expect(normCharts.items[0].start == nil && normCharts.items[0].end == nil)
        #expect(normCharts.items[0].referenceLine == nil)

        #expect(normCharts.items[1].points.count <= ExtensionWidgetLimits.maximumChartPoints)
        let timedValues = normCharts.items[1].points.compactMap(\.value)
        #expect(timedValues.contains(999.0) && timedValues.contains(-50.0))
        #expect(normCharts.items[1].referenceLine == nil)

        // A gap survives downsampling even where its bucket also holds a
        // distinct min and max, so the line still breaks over missing data.
        var gappedPoints: [ExtensionChartsCard.Point] = []
        for idx in 0..<300 {
            let time = base.addingTimeInterval(Double(idx * 60))
            let value: Double? = idx == 2 ? nil : Double(idx % 7)
            gappedPoints.append(ExtensionChartsCard.Point(time: time, value: value))
        }
        let gappedItem = ExtensionChartsCard.Item(id: "g", title: "G", points: gappedPoints)
        guard case let .charts(gappedCharts) = ExtensionWidgetContent.charts(
            ExtensionChartsCard(items: [gappedItem])
        ).normalized() else {
            Issue.record("Expected charts")
            return
        }
        let gapped = gappedCharts.items[0].points
        #expect(gapped.count <= ExtensionWidgetLimits.maximumChartPoints)
        #expect(gapped.contains { $0.value == nil })

        // Timestamps so far apart their span overflows never trap the host.
        var extremePoints: [ExtensionChartsCard.Point] = []
        for idx in 0..<200 {
            let seconds: Double = idx == 0 ? -1e308 : (idx == 199 ? 1e308 : Double(idx))
            extremePoints.append(ExtensionChartsCard.Point(time: Date(timeIntervalSince1970: seconds), value: Double(idx)))
        }
        let extremeItem = ExtensionChartsCard.Item(id: "x", title: "X", points: extremePoints)
        guard case let .charts(extremeCharts) = ExtensionWidgetContent.charts(
            ExtensionChartsCard(items: [extremeItem])
        ).normalized() else {
            Issue.record("Expected charts")
            return
        }
        #expect(extremeCharts.items[0].points.count <= ExtensionWidgetLimits.maximumChartPoints)
    }

    @Test("media playback actions never reuse an ID a card action holds")
    func mediaPlaybackActionIDs() {
        let open = ExtensionAction(id: "play", title: "Open", kind: .open(url: URL(string: "https://example.com")!))
        let toggle = ExtensionAction(id: "play", title: "Play/Pause", kind: .perform)
        let next = ExtensionAction(id: "next", title: "Next", kind: .perform)
        let previous = ExtensionAction(id: "next", title: "Previous", kind: .perform)
        let card = ExtensionMediaCard(
            togglePlaybackAction: toggle, nextAction: next, previousAction: previous, actions: [open]
        ).normalized()
        #expect(card.actions.map(\.id) == ["play"])
        #expect(card.togglePlaybackAction == nil)
        #expect(card.nextAction?.title == "Next")
        #expect(card.previousAction == nil)
    }

    @Test("manifest validates widget intervals, spans, required preferences, and widget localization keys")
    func manifestValidation() throws {
        #expect(ExtensionWidgetInterval.parseSeconds("10s") == 10)
        #expect(ExtensionWidgetInterval.parseSeconds("5m") == 300)
        #expect(ExtensionWidgetInterval.parseSeconds("2h") == 7_200)
        #expect(ExtensionWidgetInterval.parseSeconds("1d") == 86_400)
        #expect(ExtensionWidgetInterval.parseSeconds("9s") == nil)
        #expect(ExtensionWidgetInterval.parseSeconds("0m") == nil)
        #expect(ExtensionWidgetInterval.parseSeconds("5x") == nil)
        #expect(ExtensionWidgetInterval.parseSeconds("7d") == 604_800)
        #expect(ExtensionWidgetInterval.parseSeconds("8d") == nil)
        #expect(ExtensionWidgetInterval.parseSeconds("9000000000000000000d") == nil)

        let valid = ExtensionManifest(
            id: "octocat.dash", name: "Dash", version: "1.0.0", author: "octocat",
            icon: ExtensionIcon(symbol: "gauge", tint: "blue"),
            preferences: [ExtensionPreference(id: "token", type: .secret, title: "API Token", required: true)],
            widgets: [
                ExtensionWidget(
                    id: "status", title: "Status", template: .status,
                    interval: "5m",
                    preferences: [ExtensionPreference(id: "env", type: .text, title: "Environment", defaultValue: .string("prod"))],
                    defaultSpan: 3
                ),
            ],
            localizations: [
                "zh-Hans": ExtensionManifestLocalization(widgets: [
                    "status": .init(title: "状态", preferences: ["env": .init(title: "环境")]),
                ]),
            ]
        )
        try valid.validate()
        #expect(valid.unknownLocalizationReferences().isEmpty)
        let zh = valid.displayText(for: "zh-Hans")
        #expect(zh.title(of: valid.widgets[0].preferences[0], in: valid.widgets[0]) == "环境")

        let badInterval = ExtensionManifest(
            id: "octocat.dash", name: "Dash", version: "1.0.0", author: "octocat",
            icon: ExtensionIcon(symbol: "gauge", tint: "blue"),
            widgets: [ExtensionWidget(id: "w", title: "W", template: .status, interval: "5s")]
        )
        #expect(throws: ExtensionManifestError.invalidWidgetInterval(widget: "w", value: "5s")) {
            try badInterval.validate()
        }

        let badSpan = ExtensionManifest(
            id: "octocat.dash", name: "Dash", version: "1.0.0", author: "octocat",
            icon: ExtensionIcon(symbol: "gauge", tint: "blue"),
            widgets: [ExtensionWidget(id: "w", title: "W", template: .media, defaultSpan: 1)]
        )
        #expect(throws: ExtensionManifestError.invalidWidgetSpan(widget: "w", span: 1)) {
            try badSpan.validate()
        }
    }

    @Test("runtime and test host pass widget-scoped preferences and dispatch widget.action")
    func runtimeWidgetPreferencesAndActions() async throws {
        let host = try await PrismTestHost(
            DashboardExtension(),
            preferences: ["env": .string("prod"), "label": .string("Healthy")]
        )
        let loaded = try await host.widget("status", preferences: ["env": .string("staging"), "label": .string("Degraded")])
        guard case let .status(card) = loaded else {
            Issue.record("Expected status card")
            return
        }
        #expect(card.title == "Degraded" && card.subtitle == "staging")

        let result = try await host.performWidgetAction(
            "approve", item: "pr-1", in: "list", preferences: ["env": .string("staging")]
        )
        #expect(result == .reload(message: "Done"))
        #expect(await host.state["lastAction"] == .string("list:pr-1:approve:staging"))
    }
}
