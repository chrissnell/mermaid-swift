import Foundation
import Testing
@testable import Mermaid

/// Small sources that once hung, crashed, or exhausted memory.
@Suite("Untrusted input")
struct HardeningTests {
    private func expectLimit(_ source: String, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        do {
            _ = try Mermaid.render(source)
            Issue.record("Expected a limit error", sourceLocation: sourceLocation)
        } catch let error as MermaidError {
            #expect(error.kind == .limitExceeded, "\(error)", sourceLocation: sourceLocation)
        } catch {
            Issue.record(error, sourceLocation: sourceLocation)
        }
    }

    private func nested(_ header: String, open: (Int) -> String, body: String, close: String, depth: Int) -> String {
        ([header] + (0..<depth).map(open) + [body] + Array(repeating: close, count: depth)).joined(separator: "\n")
    }

    @Test func longSourceIsRejected() {
        expectLimit("flowchart TB\na[" + String(repeating: "x", count: 50_000) + "]")
    }

    @Test func deepNestingIsRejectedAndModestNestingIsNot() throws {
        let cases: [(String, (Int) -> String, String, String)] = [
            ("flowchart TB", { "subgraph s\($0)" }, "a --> b", "end"),
            ("erDiagram", { "subgraph s\($0)" }, "A ||--o{ B : x", "end"),
            ("stateDiagram-v2", { "state s\($0) {" }, "a --> b", "}"),
            ("classDiagram", { "namespace n\($0) {" }, "class A", "}"),
            ("sequenceDiagram", { _ in "loop x" }, "A->>B: x", "end"),
            ("block", { "block:b\($0)" }, "a", "end"),
            ("C4Context", { "Boundary(b\($0), \"B\") {" }, "System(a, \"A\")", "}"),
        ]
        for (header, open, body, close) in cases {
            expectLimit(nested(header, open: open, body: body, close: close, depth: 60))
            _ = try Mermaid.render(nested(header, open: open, body: body, close: close, depth: 20))
        }
        expectLimit("classDiagram\nnamespace " + Array(repeating: "a", count: 60).joined(separator: ".") + " {\nclass A\n}")
        expectLimit("architecture-beta\n" + (0..<60).map { "group g\($0)(cloud)[G]" + ($0 > 0 ? " in g\($0 - 1)" : "") }.joined(separator: "\n"))
        expectLimit("%%{init: " + String(repeating: "[", count: 40_000) + "}%%\nflowchart TB\na --> b")
    }

    @Test func linkExplosionsAreRejected() {
        let group = { (name: String) in (0..<200).map { "\(name)\($0)" }.joined(separator: " & ") }
        expectLimit("flowchart TB\n\(group("a")) --> \(group("b"))")
    }

    @Test func longLinksCannotAllocateMillionsOfBends() {
        let chain = (0..<900).map { "n\($0) --> n\($0 + 1)" }
        let long = (0..<900).map { "n0 --> n900\nx\($0) --> n900\nn0 --> x\($0)" }
        expectLimit((["flowchart TB"] + chain + long.prefix(300)).joined(separator: "\n"))
    }

    @Test func linkToAnEnclosingSubgraphIsNotACycle() throws {
        _ = try Mermaid.render("flowchart TB\nsubgraph A\nsubgraph B\nA --> x\nend\nend")
    }

    @Test func repeatedSubgraphIDsStaySeparate() throws {
        _ = try Mermaid.render("flowchart TB\nsubgraph S\nsubgraph S\na --> b\nend\nend")
        _ = try Mermaid.render("erDiagram\nsubgraph S\nsubgraph S\nA ||--o{ B : x\nend\nend")
    }

    @Test func layoutIgnoresClusterCycles() throws {
        var graph = LayeredGraph()
        graph.nodes = [.init(id: "n", size: Size(10, 10), cluster: "a")]
        graph.clusters = [.init(id: "a", parent: "b", direction: .leftToRight), .init(id: "b", parent: "a"),
                          .init(id: "c", parent: "c")]
        #expect(try LayeredLayout.compute(graph).nodes["n"] != nil)
    }

    @Test func extremeNumbersDoNotTrap() throws {
        let sources = [
            "block\ncolumns 3\na b:2 c:9223372036854775807 d",
            "C4Context\nSystem(a, \"A\")\nUpdateLayoutConfig($c4ShapeInRow=\"99999999999999999999\")",
            "flowchart TB\na --> b\nstyle a stroke-width:infpx",
        ]
        for source in sources { _ = try Mermaid.render(source).svg }
        expectLimit("flowchart TB\na --> b\nstyle a font-size:1e9px")
        expectLimit("---\nconfig:\n  packet:\n    bitsPerRow: 1e308\n---\npacket\n0-8: \"x\"")
        #expect(Int(saturating: .nan) == 0)
        #expect(Int(saturating: .infinity) == 1_000_000_000_000_000)
    }

    @Test func excludedDaysAreBounded() {
        let tasks = (0..<100).map { "T\($0) :t\($0), 1990-01-01, 9000d" }.joined(separator: "\n")
        expectLimit("gantt\ndateFormat YYYY-MM-DD\nexcludes weekends\n" + tasks)
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    @Test func bitmapsShrinkToTheirPixelBudget() throws {
        let scene = Scene(size: Size(4_000, 40_000), items: [])
        let image = try #require(scene.cgImage(scale: 2, maxPixels: 1_000_000))
        #expect(image.width * image.height < 1_010_000)
        let small = try #require(Scene(size: Size(100, 50), items: []).cgImage(scale: 2))
        #expect(small.width == 200 && small.height == 100)
    }
    #endif
}

@Suite("Stable layout order")
struct StableOrderTests {
    /// Cluster blocks with equal keys were once ordered by hash seed, which
    /// differs between dictionaries even within one process.
    @Test func equalClustersKeepDeclarationOrder() throws {
        var graph = LayeredGraph()
        graph.clusters = (0..<12).map { .init(id: "c\($0)") }
        graph.nodes = (0..<12).map { .init(id: "n\($0)", size: Size(20, 20), cluster: "c\($0)") }
        let first = try LayeredLayout.compute(graph)
        for _ in 0..<10 {
            let again = try LayeredLayout.compute(graph)
            #expect(again.nodes == first.nodes && again.clusters == first.clusters)
        }
        let xs = (0..<12).map { first.nodes["n\($0)"]!.midX }
        #expect(xs == xs.sorted())
    }
}
