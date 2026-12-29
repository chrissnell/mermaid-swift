/// Ceilings that keep untrusted source from exhausting time, memory or the
/// stack. They sit far above what a readable diagram needs, and a diagram's
/// own configuration cannot raise them.
enum Limits {
    /// UTF-8 bytes of source; mermaid.js' default `maxTextSize` is the same.
    static let sourceLength = 50_000
    /// Blocks, groups or configuration values inside one another.
    static let nesting = 50
    static let links = 2_000
    static let clusters = 250
    /// Nodes plus the bends and borders the layered layout adds for them.
    static let layoutVertices = 30_000
    /// Days a gantt chart may test against `excludes`.
    static let excludedDayChecks = 100_000
    /// The longest side of a finished scene, in points.
    static let sceneSide = 1_000_000.0

    static func check(_ count: Int, _ limit: Int, _ what: String, at location: SourceLocation? = nil) throws {
        guard count <= limit else {
            throw MermaidError(.limitExceeded, "Diagram has too many \(what) (the limit is \(limit))", at: location)
        }
    }

    /// Call before opening a block with `depth` blocks already open.
    static func checkNesting(_ depth: Int, at location: SourceLocation? = nil) throws {
        guard depth < nesting else {
            throw MermaidError(.limitExceeded, "Nesting is too deep (the limit is \(nesting))", at: location)
        }
    }
}

extension Int {
    /// The nearest integer within ±10^15, or 0 for NaN. `Int(_: Double)`
    /// traps on values a diagram can easily contain, such as `1e308`; this
    /// range also leaves room for arithmetic on the result.
    init(saturating value: Double) {
        self = value.isNaN ? 0 : Int(Swift.min(Swift.max(value, -1e15), 1e15))
    }
}
