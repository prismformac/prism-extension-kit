import Foundation

/// Host-enforced limits for widget content (`ExtensionWidgetContent.normalized()`).
/// Out-of-bounds values are corrected or trimmed instead of failing the whole card.
public enum ExtensionWidgetLimits {
    public static let maximumItems = 12
    public static let maximumChartPoints = 120
    public static let maximumActions = 20
}

/// Shown when a widget template has nothing to display (empty list, idle timer,
/// nothing playing, signed out, or expected offline error). The card keeps its
/// actions so the user can sign in or retry without changing templates.
public struct ExtensionWidgetEmptyState: Hashable, Codable, Sendable {
    public let title: String
    public let subtitle: String?
    public let symbol: String?

    public init(title: String, subtitle: String? = nil, symbol: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
    }
}

/// Text that may carry a semantic tint (`"green"`, `"red"`, `"orange"`, etc.).
/// Wire form: either a plain string `"$231.40"` or `{"value": "+1.2%", "tint": "green"}`.
public struct ExtensionWidgetText: Hashable, Codable, Sendable, ExpressibleByStringLiteral {
    public let value: String
    public let tint: String?

    public init(_ value: String, tint: String? = nil) {
        self.value = value
        self.tint = tint
    }

    public init(stringLiteral value: String) {
        self.value = value
        self.tint = nil
    }

    private enum CodingKeys: String, CodingKey {
        case value, tint
    }

    public init(from decoder: any Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let plain = try? single.decode(String.self) {
            value = plain
            tint = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        value = try container.decode(String.self, forKey: .value)
        tint = try container.decodeIfPresent(String.self, forKey: .tint)
    }

    public func encode(to encoder: any Encoder) throws {
        if let tint {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(value, forKey: .value)
            try container.encode(tint, forKey: .tint)
        } else {
            var container = encoder.singleValueContainer()
            try container.encode(value)
        }
    }
}

// MARK: - Status

/// Data for the `status` widget template: a single status line with optional
/// supporting text, live `updatedAt` age, semantic dot tint, and corner icon.
public struct ExtensionStatusCard: Hashable, Codable, Sendable {
    public let title: String
    public let subtitle: String?
    public let icon: ExtensionIcon?
    /// Semantic tint for the status indicator dot (e.g. `"green"`, `"orange"`, `"red"`).
    public let tint: String?
    /// When the status was checked (Unix seconds). Prism draws a live relative age
    /// when `subtitle` is absent.
    public let updatedAt: Date?
    /// Whether the status is stale (e.g. cached after a failed refresh).
    public let isStale: Bool
    public let help: String?
    public let actions: [ExtensionAction]

    public init(
        title: String,
        subtitle: String? = nil,
        icon: ExtensionIcon? = nil,
        tint: String? = nil,
        updatedAt: Date? = nil,
        isStale: Bool = false,
        help: String? = nil,
        actions: [ExtensionAction] = []
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.tint = tint
        self.updatedAt = ExtensionWireDate.rounded(updatedAt)
        self.isStale = isStale
        self.help = help
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case title, subtitle, icon, tint, updatedAt, isStale, help, actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        icon = try container.decodeIfPresent(ExtensionIcon.self, forKey: .icon)
        tint = try container.decodeIfPresent(String.self, forKey: .tint)
        updatedAt = try container.decodeDateIfPresent(forKey: .updatedAt)
        isStale = try container.decodeIfPresent(Bool.self, forKey: .isStale) ?? false
        help = try container.decodeIfPresent(String.self, forKey: .help)
        actions = try container.decodeActions(forKey: .actions).readable
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encodeIfPresent(tint, forKey: .tint)
        try container.encodeDateIfPresent(updatedAt, forKey: .updatedAt)
        if isStale { try container.encode(true, forKey: .isStale) }
        try container.encodeIfPresent(help, forKey: .help)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
    }

    public func normalized() -> Self {
        Self(
            title: title, subtitle: subtitle, icon: icon, tint: tint,
            updatedAt: updatedAt, isStale: isStale, help: help,
            actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
        )
    }
}

// MARK: - Gauges

/// Data for the `gauges` widget template: up to 12 values in `0...1` drawn as
/// rings, dials, or horizontal bars, adapting to the user's chosen card width.
public struct ExtensionGaugesCard: Hashable, Codable, Sendable {
    public enum Variant: String, Hashable, Codable, Sendable {
        case ring
        case dial
        case bar
    }

    public struct Item: Hashable, Codable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let subtitle: String?
        /// How full the gauge is (`0...1`). `nil` when there is no reading.
        public let fraction: Double?
        /// Formatted reading (e.g. `"62°C"`, `"58 / 100"`). Defaults to rounded percentage.
        public let value: String?
        /// Drawn inside a ring; dials do not show it.
        public let icon: ExtensionIcon?
        /// Semantic tint name (`"green"`, `"orange"`, `"red"`, etc.).
        public let tint: String?
        /// Semantic urgency tone used when `tint` is omitted.
        public let tone: ExtensionTone?
        /// When the metered window resets (Unix seconds). Prism renders a live
        /// countdown when `subtitle` is absent.
        public let resetsAt: Date?
        /// Out-of-date reading (e.g. kept after a refresh failed): fades the gauge.
        public let isStale: Bool
        public let help: String?
        public let actions: [ExtensionAction]

        public init(
            id: String,
            title: String,
            subtitle: String? = nil,
            fraction: Double? = nil,
            value: String? = nil,
            icon: ExtensionIcon? = nil,
            tint: String? = nil,
            tone: ExtensionTone? = nil,
            resetsAt: Date? = nil,
            isStale: Bool = false,
            help: String? = nil,
            actions: [ExtensionAction] = []
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.fraction = Self.clampFraction(fraction)
            self.value = value
            self.icon = icon
            self.tint = tint
            self.tone = tone
            self.resetsAt = ExtensionWireDate.rounded(resetsAt)
            self.isStale = isStale
            self.help = help
            self.actions = actions
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, subtitle, fraction, value, icon, tint, tone, resetsAt, isStale, help, actions
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            title = try container.decode(String.self, forKey: .title)
            subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
            fraction = Self.clampFraction(try container.decodeIfPresent(Double.self, forKey: .fraction))
            value = try container.decodeIfPresent(String.self, forKey: .value)
            icon = try container.decodeIfPresent(ExtensionIcon.self, forKey: .icon)
            tint = try container.decodeIfPresent(String.self, forKey: .tint)
            tone = try? container.decodeIfPresent(ExtensionTone.self, forKey: .tone)
            resetsAt = try container.decodeDateIfPresent(forKey: .resetsAt)
            isStale = try container.decodeIfPresent(Bool.self, forKey: .isStale) ?? false
            help = try container.decodeIfPresent(String.self, forKey: .help)
            actions = try container.decodeActions(forKey: .actions).readable
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(title, forKey: .title)
            try container.encodeIfPresent(subtitle, forKey: .subtitle)
            try container.encodeIfPresent(fraction, forKey: .fraction)
            try container.encodeIfPresent(value, forKey: .value)
            try container.encodeIfPresent(icon, forKey: .icon)
            try container.encodeIfPresent(tint, forKey: .tint)
            try container.encodeIfPresent(tone, forKey: .tone)
            try container.encodeDateIfPresent(resetsAt, forKey: .resetsAt)
            if isStale { try container.encode(true, forKey: .isStale) }
            try container.encodeIfPresent(help, forKey: .help)
            if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
        }

        func normalized() -> Self {
            Self(
                id: id, title: title, subtitle: subtitle,
                fraction: Self.clampFraction(fraction), value: value,
                icon: icon, tint: tint, tone: tone, resetsAt: resetsAt,
                isStale: isStale, help: help,
                actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
            )
        }

        fileprivate static func clampFraction(_ value: Double?) -> Double? {
            guard let value, value.isFinite else { return nil }
            return min(max(value, 0), 1)
        }
    }

    public let variant: Variant
    public let items: [Item]
    public let emptyState: ExtensionWidgetEmptyState?
    public let actions: [ExtensionAction]

    public init(
        variant: Variant = .ring,
        items: [Item],
        emptyState: ExtensionWidgetEmptyState? = nil,
        actions: [ExtensionAction] = []
    ) {
        self.variant = variant
        self.items = items
        self.emptyState = emptyState
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case variant, items, emptyState, actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        variant = (try? container.decodeIfPresent(Variant.self, forKey: .variant)) ?? .ring
        items = try container.decodeIfPresent([Item].self, forKey: .items) ?? []
        emptyState = try container.decodeIfPresent(ExtensionWidgetEmptyState.self, forKey: .emptyState)
        actions = try container.decodeActions(forKey: .actions).readable
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if variant != .ring { try container.encode(variant, forKey: .variant) }
        try container.encode(items, forKey: .items)
        try container.encodeIfPresent(emptyState, forKey: .emptyState)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
    }

    public func normalized() -> Self {
        var seen = Set<String>()
        var kept = [Item]()
        for item in items where kept.count < ExtensionWidgetLimits.maximumItems && seen.insert(item.id).inserted {
            kept.append(item.normalized())
        }
        return Self(
            variant: variant, items: kept, emptyState: emptyState,
            actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
        )
    }
}

// MARK: - Stats

/// Data for the `stats` widget template: up to 12 numerical figures with titles
/// and optional progress rings.
public struct ExtensionStatsCard: Hashable, Codable, Sendable {
    public struct Item: Hashable, Codable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let value: String
        public let subtitle: String?
        /// Optional `0...1` progress drawn as a ring beside the numbers.
        public let fraction: Double?
        public let tint: String?
        /// Optional live countdown anchor shown when `subtitle` is absent.
        public let resetsAt: Date?
        /// Out-of-date value: draws a subtle clock indicator beside the figure.
        public let isStale: Bool
        public let help: String?
        public let actions: [ExtensionAction]

        public init(
            id: String,
            title: String,
            value: String,
            subtitle: String? = nil,
            fraction: Double? = nil,
            tint: String? = nil,
            resetsAt: Date? = nil,
            isStale: Bool = false,
            help: String? = nil,
            actions: [ExtensionAction] = []
        ) {
            self.id = id
            self.title = title
            self.value = value
            self.subtitle = subtitle
            self.fraction = ExtensionGaugesCard.Item.clampFraction(fraction)
            self.tint = tint
            self.resetsAt = ExtensionWireDate.rounded(resetsAt)
            self.isStale = isStale
            self.help = help
            self.actions = actions
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, value, subtitle, fraction, tint, resetsAt, isStale, help, actions
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            title = try container.decode(String.self, forKey: .title)
            value = try container.decode(String.self, forKey: .value)
            subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
            fraction = ExtensionGaugesCard.Item.clampFraction(
                try container.decodeIfPresent(Double.self, forKey: .fraction)
            )
            tint = try container.decodeIfPresent(String.self, forKey: .tint)
            resetsAt = try container.decodeDateIfPresent(forKey: .resetsAt)
            isStale = try container.decodeIfPresent(Bool.self, forKey: .isStale) ?? false
            help = try container.decodeIfPresent(String.self, forKey: .help)
            actions = try container.decodeActions(forKey: .actions).readable
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(title, forKey: .title)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(subtitle, forKey: .subtitle)
            try container.encodeIfPresent(fraction, forKey: .fraction)
            try container.encodeIfPresent(tint, forKey: .tint)
            try container.encodeDateIfPresent(resetsAt, forKey: .resetsAt)
            if isStale { try container.encode(true, forKey: .isStale) }
            try container.encodeIfPresent(help, forKey: .help)
            if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
        }

        func normalized() -> Self {
            Self(
                id: id, title: title, value: value, subtitle: subtitle,
                fraction: ExtensionGaugesCard.Item.clampFraction(fraction),
                tint: tint, resetsAt: resetsAt, isStale: isStale, help: help,
                actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
            )
        }
    }

    public let items: [Item]
    public let emptyState: ExtensionWidgetEmptyState?
    public let actions: [ExtensionAction]

    public init(
        items: [Item],
        emptyState: ExtensionWidgetEmptyState? = nil,
        actions: [ExtensionAction] = []
    ) {
        self.items = items
        self.emptyState = emptyState
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case items, emptyState, actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([Item].self, forKey: .items) ?? []
        emptyState = try container.decodeIfPresent(ExtensionWidgetEmptyState.self, forKey: .emptyState)
        actions = try container.decodeActions(forKey: .actions).readable
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(items, forKey: .items)
        try container.encodeIfPresent(emptyState, forKey: .emptyState)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
    }

    public func normalized() -> Self {
        var seen = Set<String>()
        var kept = [Item]()
        for item in items where kept.count < ExtensionWidgetLimits.maximumItems && seen.insert(item.id).inserted {
            kept.append(item.normalized())
        }
        return Self(
            items: kept, emptyState: emptyState,
            actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
        )
    }
}

// MARK: - List

/// Data for the `list` widget template: up to 12 items laid out as `tiles` or compact `rows`.
public struct ExtensionListCard: Hashable, Codable, Sendable {
    public enum Layout: String, Hashable, Codable, Sendable {
        case tiles
        case rows
    }

    public struct Item: Hashable, Codable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let subtitle: ExtensionWidgetText?
        public let icon: ExtensionIcon?
        public let accessories: [ExtensionListAccessory]
        public let help: String?
        public let actions: [ExtensionAction]

        public init(
            id: String,
            title: String,
            subtitle: ExtensionWidgetText? = nil,
            icon: ExtensionIcon? = nil,
            accessories: [ExtensionListAccessory] = [],
            help: String? = nil,
            actions: [ExtensionAction] = []
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.icon = icon
            self.accessories = accessories
            self.help = help
            self.actions = actions
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, subtitle, icon, accessories, help, actions
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            title = try container.decode(String.self, forKey: .title)
            subtitle = try container.decodeIfPresent(ExtensionWidgetText.self, forKey: .subtitle)
            icon = try container.decodeIfPresent(ExtensionIcon.self, forKey: .icon)
            accessories = try container.decodeIfPresent([ExtensionListAccessory].self, forKey: .accessories) ?? []
            help = try container.decodeIfPresent(String.self, forKey: .help)
            actions = try container.decodeActions(forKey: .actions).readable
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(title, forKey: .title)
            try container.encodeIfPresent(subtitle, forKey: .subtitle)
            try container.encodeIfPresent(icon, forKey: .icon)
            if !accessories.isEmpty { try container.encode(accessories, forKey: .accessories) }
            try container.encodeIfPresent(help, forKey: .help)
            if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
        }

        func normalized() -> Self {
            Self(
                id: id, title: title, subtitle: subtitle, icon: icon,
                accessories: accessories, help: help,
                actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
            )
        }
    }

    public let layout: Layout
    public let items: [Item]
    public let emptyState: ExtensionWidgetEmptyState?
    public let actions: [ExtensionAction]

    public init(
        layout: Layout = .tiles,
        items: [Item],
        emptyState: ExtensionWidgetEmptyState? = nil,
        actions: [ExtensionAction] = []
    ) {
        self.layout = layout
        self.items = items
        self.emptyState = emptyState
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case layout, items, emptyState, actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        layout = (try? container.decodeIfPresent(Layout.self, forKey: .layout)) ?? .tiles
        items = try container.decodeIfPresent([Item].self, forKey: .items) ?? []
        emptyState = try container.decodeIfPresent(ExtensionWidgetEmptyState.self, forKey: .emptyState)
        actions = try container.decodeActions(forKey: .actions).readable
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if layout != .tiles { try container.encode(layout, forKey: .layout) }
        try container.encode(items, forKey: .items)
        try container.encodeIfPresent(emptyState, forKey: .emptyState)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
    }

    public func normalized() -> Self {
        var seen = Set<String>()
        var kept = [Item]()
        for item in items where kept.count < ExtensionWidgetLimits.maximumItems && seen.insert(item.id).inserted {
            kept.append(item.normalized())
        }
        return Self(
            layout: layout, items: kept, emptyState: emptyState,
            actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
        )
    }
}

// MARK: - Charts

/// Data for the `charts` widget template: up to 12 small sparkline charts.
public struct ExtensionChartsCard: Hashable, Codable, Sendable {
    /// One chart reading: either an untimed number/gap (`42`, `null`), or a
    /// timed reading `{"time": 1760000000, "value": 42}` (Unix seconds).
    public struct Point: Hashable, Codable, Sendable {
        public let time: Date?
        /// `nil` breaks the line until the next reading (a gap).
        public let value: Double?

        public init(value: Double?) {
            self.time = nil
            self.value = value
        }

        public init(time: Date, value: Double?) {
            self.time = ExtensionWireDate.rounded(time)
            self.value = value
        }

        private enum CodingKeys: String, CodingKey {
            case time, value
        }

        public init(from decoder: any Decoder) throws {
            if let single = try? decoder.singleValueContainer() {
                if single.decodeNil() {
                    time = nil
                    value = nil
                    return
                }
                if let number = try? single.decode(Double.self) {
                    time = nil
                    value = number
                    return
                }
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            time = try container.decodeDateIfPresent(forKey: .time)
            value = try container.decodeIfPresent(Double.self, forKey: .value)
        }

        public func encode(to encoder: any Encoder) throws {
            if let time {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encodeDateIfPresent(time, forKey: .time)
                if let value {
                    try container.encode(value, forKey: .value)
                } else {
                    try container.encodeNil(forKey: .value)
                }
            } else {
                var container = encoder.singleValueContainer()
                if let value {
                    try container.encode(value)
                } else {
                    try container.encodeNil()
                }
            }
        }
    }

    public struct Item: Hashable, Codable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let points: [Point]
        public let accessories: [ExtensionListAccessory]
        public let tint: String?
        public let min: Double?
        public let max: Double?
        public let referenceLine: Double?
        public let start: Date?
        public let end: Date?
        public let help: String?
        public let actions: [ExtensionAction]

        public init(
            id: String,
            title: String,
            points: [Point],
            accessories: [ExtensionListAccessory] = [],
            tint: String? = nil,
            min: Double? = nil,
            max: Double? = nil,
            referenceLine: Double? = nil,
            start: Date? = nil,
            end: Date? = nil,
            help: String? = nil,
            actions: [ExtensionAction] = []
        ) {
            self.id = id
            self.title = title
            self.points = points
            self.accessories = accessories
            self.tint = tint
            self.min = min
            self.max = max
            self.referenceLine = referenceLine
            self.start = ExtensionWireDate.rounded(start)
            self.end = ExtensionWireDate.rounded(end)
            self.help = help
            self.actions = actions
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, points, accessories, tint, min, max, referenceLine, start, end, help, actions
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            title = try container.decode(String.self, forKey: .title)
            points = try container.decodeIfPresent([Point].self, forKey: .points) ?? []
            accessories = try container.decodeIfPresent([ExtensionListAccessory].self, forKey: .accessories) ?? []
            tint = try container.decodeIfPresent(String.self, forKey: .tint)
            min = try container.decodeIfPresent(Double.self, forKey: .min)
            max = try container.decodeIfPresent(Double.self, forKey: .max)
            referenceLine = try container.decodeIfPresent(Double.self, forKey: .referenceLine)
            start = try container.decodeDateIfPresent(forKey: .start)
            end = try container.decodeDateIfPresent(forKey: .end)
            help = try container.decodeIfPresent(String.self, forKey: .help)
            actions = try container.decodeActions(forKey: .actions).readable
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(title, forKey: .title)
            try container.encode(points, forKey: .points)
            if !accessories.isEmpty { try container.encode(accessories, forKey: .accessories) }
            try container.encodeIfPresent(tint, forKey: .tint)
            try container.encodeIfPresent(min, forKey: .min)
            try container.encodeIfPresent(max, forKey: .max)
            try container.encodeIfPresent(referenceLine, forKey: .referenceLine)
            try container.encodeDateIfPresent(start, forKey: .start)
            try container.encodeDateIfPresent(end, forKey: .end)
            try container.encodeIfPresent(help, forKey: .help)
            if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
        }

        func normalized() -> Self {
            // Drop NaN/Infinity values (preserving nil gaps).
            let validPoints = points.filter { point in
                guard let value = point.value else { return true }
                return value.isFinite
            }

            // Validate min/max.
            var resolvedMin = min.flatMap { $0.isFinite ? $0 : nil }
            var resolvedMax = max.flatMap { $0.isFinite ? $0 : nil }
            if let lo = resolvedMin, let hi = resolvedMax, lo >= hi {
                resolvedMin = nil
                resolvedMax = nil
            }

            // Validate referenceLine against explicit bounds.
            var resolvedReference = referenceLine.flatMap { $0.isFinite ? $0 : nil }
            if let ref = resolvedReference {
                if let lo = resolvedMin, ref < lo { resolvedReference = nil }
                if let hi = resolvedMax, ref > hi { resolvedReference = nil }
            }

            let isTimed = !validPoints.isEmpty && validPoints.allSatisfy { $0.time != nil }
            var resolvedStart: Date? = isTimed ? start : nil
            var resolvedEnd: Date? = isTimed ? end : nil
            if let s = resolvedStart, let e = resolvedEnd, s >= e {
                resolvedStart = nil
                resolvedEnd = nil
            }

            let finalPoints: [Point]
            if isTimed {
                var sorted = validPoints.sorted { ($0.time ?? .distantPast) < ($1.time ?? .distantPast) }
                if let s = resolvedStart { sorted = sorted.filter { ($0.time ?? .distantPast) >= s } }
                if let e = resolvedEnd { sorted = sorted.filter { ($0.time ?? .distantFuture) <= e } }
                finalPoints = Self.downsampleTimed(sorted, limit: ExtensionWidgetLimits.maximumChartPoints)
            } else {
                let untimed = validPoints.map { Point(value: $0.value) }
                if untimed.count > ExtensionWidgetLimits.maximumChartPoints {
                    finalPoints = Array(untimed.suffix(ExtensionWidgetLimits.maximumChartPoints))
                } else {
                    finalPoints = untimed
                }
            }

            return Self(
                id: id, title: title, points: finalPoints, accessories: accessories,
                tint: tint, min: resolvedMin, max: resolvedMax, referenceLine: resolvedReference,
                start: resolvedStart, end: resolvedEnd, help: help,
                actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
            )
        }

        /// Thins timed series past `limit` into time buckets keeping each
        /// bucket's min and max readings and its first gap marker, in
        /// chronological order, so a line still breaks where data is missing.
        private static func downsampleTimed(_ points: [Point], limit: Int) -> [Point] {
            guard points.count > limit, limit >= 2,
                  let firstTime = points.first?.time,
                  let lastTime = points.last?.time else { return points }
            let span = lastTime.timeIntervalSince(firstTime)
            // Far-apart timestamps can overflow to infinity: keep the latest
            // points rather than bucketing by a span that has no size.
            guard span.isFinite, span > 0 else { return Array(points.suffix(limit)) }

            // Each bucket emits at most 3 points: min, max, and one gap.
            let bucketCount = Swift.max(1, limit / 3)
            var buckets = Array(repeating: [Point](), count: bucketCount)
            for point in points {
                guard let t = point.time else { continue }
                let progress = t.timeIntervalSince(firstTime) / span
                // `Int` traps on NaN or a value past its range: clamp first.
                let scaled = progress.isFinite ? Swift.min(Swift.max(progress, 0), 1) * Double(bucketCount) : 0
                let index = Swift.min(bucketCount - 1, Int(scaled))
                buckets[index].append(point)
            }
            var result = [Point]()
            result.reserveCapacity(limit)
            for bucket in buckets where !bucket.isEmpty {
                let numeric = bucket.compactMap { p in p.value.map { (p, $0) } }
                if numeric.isEmpty {
                    if let gap = bucket.first { result.append(gap) }
                    continue
                }
                let minEntry = numeric.min { $0.1 < $1.1 }!
                let maxEntry = numeric.max { $0.1 < $1.1 }!
                let gap = bucket.first { $0.value == nil }
                var chosen: [Point] = [minEntry.0]
                if maxEntry.0 != minEntry.0 { chosen.append(maxEntry.0) }
                if let gap { chosen.append(gap) }
                chosen.sort { ($0.time ?? .distantPast) < ($1.time ?? .distantPast) }
                result.append(contentsOf: chosen)
            }
            return Array(result.prefix(limit))
        }
    }

    public let items: [Item]
    public let emptyState: ExtensionWidgetEmptyState?
    public let actions: [ExtensionAction]

    public init(
        items: [Item],
        emptyState: ExtensionWidgetEmptyState? = nil,
        actions: [ExtensionAction] = []
    ) {
        self.items = items
        self.emptyState = emptyState
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case items, emptyState, actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([Item].self, forKey: .items) ?? []
        emptyState = try container.decodeIfPresent(ExtensionWidgetEmptyState.self, forKey: .emptyState)
        actions = try container.decodeActions(forKey: .actions).readable
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(items, forKey: .items)
        try container.encodeIfPresent(emptyState, forKey: .emptyState)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
    }

    public func normalized() -> Self {
        var seen = Set<String>()
        var kept = [Item]()
        for item in items where kept.count < ExtensionWidgetLimits.maximumItems && seen.insert(item.id).inserted {
            kept.append(item.normalized())
        }
        return Self(
            items: kept, emptyState: emptyState,
            actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
        )
    }
}

// MARK: - Timer

/// Data for the `timer` widget template: a countdown to `endsAt` or a stopwatch
/// counting up from `startedAt`, ticked every second natively by Prism.
public struct ExtensionTimerCard: Hashable, Codable, Sendable {
    public let title: String
    public let subtitle: String?
    /// Countdown target (Unix seconds). Takes precedence over `startedAt`.
    public let endsAt: Date?
    /// Stopwatch start (Unix seconds). Used when `endsAt` is nil.
    public let startedAt: Date?
    /// Full countdown length in seconds; draws a progress bar when positive.
    public let duration: Double?
    /// Instant the timer was paused (Unix seconds); freezes displayed time.
    public let pausedAt: Date?
    public let tint: String?
    public let emptyState: ExtensionWidgetEmptyState?
    public let actions: [ExtensionAction]

    public init(
        title: String,
        subtitle: String? = nil,
        endsAt: Date? = nil,
        startedAt: Date? = nil,
        duration: Double? = nil,
        pausedAt: Date? = nil,
        tint: String? = nil,
        emptyState: ExtensionWidgetEmptyState? = nil,
        actions: [ExtensionAction] = []
    ) {
        self.title = title
        self.subtitle = subtitle
        self.endsAt = ExtensionWireDate.rounded(endsAt)
        self.startedAt = ExtensionWireDate.rounded(startedAt)
        self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.pausedAt = ExtensionWireDate.rounded(pausedAt)
        self.tint = tint
        self.emptyState = emptyState
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case title, subtitle, endsAt, startedAt, duration, pausedAt, tint, emptyState, actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        endsAt = try container.decodeDateIfPresent(forKey: .endsAt)
        startedAt = try container.decodeDateIfPresent(forKey: .startedAt)
        let rawDuration = try container.decodeIfPresent(Double.self, forKey: .duration)
        duration = rawDuration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        pausedAt = try container.decodeDateIfPresent(forKey: .pausedAt)
        tint = try container.decodeIfPresent(String.self, forKey: .tint)
        emptyState = try container.decodeIfPresent(ExtensionWidgetEmptyState.self, forKey: .emptyState)
        actions = try container.decodeActions(forKey: .actions).readable
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
        try container.encodeDateIfPresent(endsAt, forKey: .endsAt)
        try container.encodeDateIfPresent(startedAt, forKey: .startedAt)
        try container.encodeIfPresent(duration, forKey: .duration)
        try container.encodeDateIfPresent(pausedAt, forKey: .pausedAt)
        try container.encodeIfPresent(tint, forKey: .tint)
        try container.encodeIfPresent(emptyState, forKey: .emptyState)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
    }

    public func normalized() -> Self {
        Self(
            title: title, subtitle: subtitle, endsAt: endsAt, startedAt: startedAt,
            duration: duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
            pausedAt: pausedAt, tint: tint, emptyState: emptyState,
            actions: ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
        )
    }
}

// MARK: - Media

/// Data for the `media` widget template: Now Playing artwork, track info,
/// host-advancing playback progress, and playback actions.
public struct ExtensionMediaCard: Hashable, Codable, Sendable {
    public struct Track: Hashable, Codable, Sendable {
        public let title: String
        public let artist: String?
        public let artwork: ExtensionIcon?
        /// Remote or local artwork URL (`http`, `https`, or `file`).
        public let artworkURL: URL?
        public let appIcon: ExtensionIcon?
        /// Length in seconds; omit for live streams or unknown duration.
        public let duration: Double?
        /// Playback position in seconds at `observedAt`.
        public let position: Double
        /// When `position` was sampled (Unix seconds).
        public let observedAt: Date
        public let isPlaying: Bool

        public init(
            title: String,
            artist: String? = nil,
            artwork: ExtensionIcon? = nil,
            artworkURL: URL? = nil,
            appIcon: ExtensionIcon? = nil,
            duration: Double? = nil,
            position: Double = 0,
            observedAt: Date = Date(),
            isPlaying: Bool = false
        ) {
            self.title = title
            self.artist = artist
            self.artwork = artwork
            self.artworkURL = Self.allowedArtworkURL(artworkURL)
            self.appIcon = appIcon
            self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            self.position = position.isFinite ? max(position, 0) : 0
            self.observedAt = ExtensionWireDate.rounded(observedAt) ?? Date()
            self.isPlaying = isPlaying
        }

        private enum CodingKeys: String, CodingKey {
            case title, artist, artwork, artworkURL, appIcon, duration, position, observedAt, isPlaying
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            title = try container.decode(String.self, forKey: .title)
            artist = try container.decodeIfPresent(String.self, forKey: .artist)
            artwork = try container.decodeIfPresent(ExtensionIcon.self, forKey: .artwork)
            let urlString = try? container.decodeIfPresent(String.self, forKey: .artworkURL)
            artworkURL = urlString.flatMap(URL.init(string:)).flatMap(Self.allowedArtworkURL)
            appIcon = try container.decodeIfPresent(ExtensionIcon.self, forKey: .appIcon)
            let rawDuration = try container.decodeIfPresent(Double.self, forKey: .duration)
            duration = rawDuration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            let rawPosition = try container.decodeIfPresent(Double.self, forKey: .position) ?? 0
            position = rawPosition.isFinite ? max(rawPosition, 0) : 0
            observedAt = try container.decodeDateIfPresent(forKey: .observedAt) ?? Date()
            isPlaying = try container.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(title, forKey: .title)
            try container.encodeIfPresent(artist, forKey: .artist)
            try container.encodeIfPresent(artwork, forKey: .artwork)
            try container.encodeIfPresent(artworkURL?.absoluteString, forKey: .artworkURL)
            try container.encodeIfPresent(appIcon, forKey: .appIcon)
            try container.encodeIfPresent(duration, forKey: .duration)
            try container.encode(position, forKey: .position)
            try container.encodeDateIfPresent(observedAt, forKey: .observedAt)
            try container.encode(isPlaying, forKey: .isPlaying)
        }

        /// Estimated playback position at `now`, advancing only while `isPlaying`.
        public func currentPosition(at now: Date) -> Double {
            let elapsed = isPlaying ? max(0, now.timeIntervalSince(observedAt)) : 0
            let raw = position + elapsed
            if let duration { return min(raw, duration) }
            return raw
        }

        private static func allowedArtworkURL(_ url: URL?) -> URL? {
            guard let url, let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" || scheme == "file" else { return nil }
            return url
        }
    }

    public let media: Track?
    public let togglePlaybackAction: ExtensionAction?
    public let nextAction: ExtensionAction?
    public let previousAction: ExtensionAction?
    public let emptyState: ExtensionWidgetEmptyState?
    public let actions: [ExtensionAction]

    public init(
        media: Track? = nil,
        togglePlaybackAction: ExtensionAction? = nil,
        nextAction: ExtensionAction? = nil,
        previousAction: ExtensionAction? = nil,
        emptyState: ExtensionWidgetEmptyState? = nil,
        actions: [ExtensionAction] = []
    ) {
        self.media = media
        self.togglePlaybackAction = togglePlaybackAction
        self.nextAction = nextAction
        self.previousAction = previousAction
        self.emptyState = emptyState
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case media, togglePlaybackAction, nextAction, previousAction, emptyState, actions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        media = try container.decodeIfPresent(Track.self, forKey: .media)
        togglePlaybackAction = try? container.decodeIfPresent(ExtensionAction.self, forKey: .togglePlaybackAction)
        nextAction = try? container.decodeIfPresent(ExtensionAction.self, forKey: .nextAction)
        previousAction = try? container.decodeIfPresent(ExtensionAction.self, forKey: .previousAction)
        emptyState = try container.decodeIfPresent(ExtensionWidgetEmptyState.self, forKey: .emptyState)
        actions = try container.decodeActions(forKey: .actions).readable
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(media, forKey: .media)
        try container.encodeIfPresent(togglePlaybackAction, forKey: .togglePlaybackAction)
        try container.encodeIfPresent(nextAction, forKey: .nextAction)
        try container.encodeIfPresent(previousAction, forKey: .previousAction)
        try container.encodeIfPresent(emptyState, forKey: .emptyState)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
    }

    /// Playback actions run from a shortcut, so they cannot be submenus,
    /// and each keeps an ID no card action (or submenu entry) already uses:
    /// a repeated one is dropped, keeping the card's.
    public func normalized() -> Self {
        let kept = ExtensionAction.normalizedList(actions, limit: ExtensionWidgetLimits.maximumActions)
        var used = Set(kept.flatMap { [$0.id] + $0.actions.map(\.id) })
        func playback(_ action: ExtensionAction?) -> ExtensionAction? {
            guard let action, !action.isSubmenu, used.insert(action.id).inserted else { return nil }
            return action
        }
        return Self(
            media: media,
            togglePlaybackAction: playback(togglePlaybackAction),
            nextAction: playback(nextAction),
            previousAction: playback(previousAction),
            emptyState: emptyState,
            actions: kept
        )
    }
}

// MARK: - Unified Content Envelope

/// `widget.load` result, one case per template. Wire form: the template's
/// fields plus `"template": "<name>"`.
public enum ExtensionWidgetContent: Hashable, Codable, Sendable {
    case toggleCard(ExtensionToggleCard)
    /// Legacy quota templates (`quotaRings`, `quotaNumbers`, `quotaBars`, `quotaRing`, `quotaNumber`).
    case quota(ExtensionWidgetTemplate, ExtensionQuotaCard)
    case status(ExtensionStatusCard)
    case gauges(ExtensionGaugesCard)
    case stats(ExtensionStatsCard)
    case list(ExtensionListCard)
    case charts(ExtensionChartsCard)
    case timer(ExtensionTimerCard)
    case media(ExtensionMediaCard)

    public var template: ExtensionWidgetTemplate {
        switch self {
        case .toggleCard: .toggleCard
        case let .quota(template, _): template
        case .status: .status
        case .gauges: .gauges
        case .stats: .stats
        case .list: .list
        case .charts: .charts
        case .timer: .timer
        case .media: .media
        }
    }

    private enum CodingKeys: String, CodingKey {
        case template
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let template = try container.decode(ExtensionWidgetTemplate.self, forKey: .template)
        switch template {
        case .toggleCard:
            self = .toggleCard(try ExtensionToggleCard(from: decoder))
        case .quotaRings, .quotaNumbers, .quotaBars, .quotaRing, .quotaNumber:
            self = .quota(template, try ExtensionQuotaCard(from: decoder))
        case .status:
            self = .status(try ExtensionStatusCard(from: decoder))
        case .gauges:
            self = .gauges(try ExtensionGaugesCard(from: decoder))
        case .stats:
            self = .stats(try ExtensionStatsCard(from: decoder))
        case .list:
            self = .list(try ExtensionListCard(from: decoder))
        case .charts:
            self = .charts(try ExtensionChartsCard(from: decoder))
        case .timer:
            self = .timer(try ExtensionTimerCard(from: decoder))
        case .media:
            self = .media(try ExtensionMediaCard(from: decoder))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(template, forKey: .template)
        switch self {
        case let .toggleCard(card): try card.encode(to: encoder)
        case let .quota(_, card): try card.encode(to: encoder)
        case let .status(card): try card.encode(to: encoder)
        case let .gauges(card): try card.encode(to: encoder)
        case let .stats(card): try card.encode(to: encoder)
        case let .list(card): try card.encode(to: encoder)
        case let .charts(card): try card.encode(to: encoder)
        case let .timer(card): try card.encode(to: encoder)
        case let .media(card): try card.encode(to: encoder)
        }
    }

    /// Enforces item caps, deduplicates IDs, clamps fractions, filters non-finite
    /// readings, and thins oversized charts so bad data never breaks a card.
    public func normalized() -> Self {
        switch self {
        case .toggleCard, .quota: self
        case let .status(card): .status(card.normalized())
        case let .gauges(card): .gauges(card.normalized())
        case let .stats(card): .stats(card.normalized())
        case let .list(card): .list(card.normalized())
        case let .charts(card): .charts(card.normalized())
        case let .timer(card): .timer(card.normalized())
        case let .media(card): .media(card.normalized())
        }
    }

    /// Card-level actions declared on this widget content.
    public var cardActions: [ExtensionAction] {
        switch self {
        case .toggleCard, .quota: []
        case let .status(card): card.actions
        case let .gauges(card): card.actions
        case let .stats(card): card.actions
        case let .list(card): card.actions
        case let .charts(card): card.actions
        case let .timer(card): card.actions
        case let .media(card): card.actions
        }
    }
}
