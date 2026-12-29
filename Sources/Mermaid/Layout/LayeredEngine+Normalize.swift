extension LayeredEngine {
    /// Adjacent-rank connection used by ordering and positioning.
    struct Segment {
        var upper: Int
        var lower: Int
        var weight: Double
    }

    /// Splits every arc into unit-length segments, inserting bend vertices
    /// (and a label vertex in the middle rank of labeled edges). Returns
    /// each input edge's vertex chain in arc direction.
    mutating func normalize(labelSizes: [Int: Size], edgeCount: Int) throws -> (segments: [Segment], chains: [[Int]]) {
        // Long edges add a vertex per rank, so a small source can ask for
        // millions; count them before allocating any.
        var count = vertices.count
        for arc in arcs {
            count += max(0, vertices[arc.to].rank - vertices[arc.from].rank - 1)
            try Limits.check(count, Limits.layoutVertices, "nodes and link bends")
        }
        var segments: [Segment] = []
        var chains = [[Int]](repeating: [], count: edgeCount)
        for arc in arcs {
            let top = vertices[arc.from].rank, bottom = vertices[arc.to].rank
            let cluster = commonCluster(vertices[arc.from].cluster, vertices[arc.to].cluster)
            let labelRank = labelSizes[arc.edge] != nil ? top + (bottom - top) / 2 : nil
            var chain = [arc.from]
            if bottom - top > 1 {
                for rank in (top + 1)..<bottom {
                    let isLabel = rank == labelRank
                    let size = isLabel ? labelSizes[arc.edge]! : .zero
                    var vertex = Vertex(kind: isLabel ? .label(edge: arc.edge) : .dummy(edge: arc.edge),
                                        width: size.width, height: size.height, cluster: cluster)
                    vertex.rank = rank
                    vertices.append(vertex)
                    chain.append(vertices.count - 1)
                }
            }
            chain.append(arc.to)
            // Long edges get heavy inner segments so they stay straight, and
            // the segment entering the lower node outweighs the one leaving
            // the upper node, so edges arrive from directly above their
            // target instead of cutting across its neighbors.
            for (a, b) in zip(chain, chain.dropFirst()) {
                let weight: Double
                switch (isReal(a), isReal(b)) {
                case (false, false): weight = 8
                case (true, true): weight = 1
                case (true, false): weight = 1.5
                case (false, true): weight = 4
                }
                segments.append(Segment(upper: a, lower: b, weight: arc.weight * weight))
            }
            chains[arc.edge] = arc.reversed ? chain.reversed() : chain
        }
        return (segments, chains)
    }

    func isReal(_ v: Int) -> Bool {
        if case .real = vertices[v].kind { return true }
        return false
    }

    /// The chain of clusters from `cluster` up to the root, innermost first.
    func ancestry(_ cluster: Int?) -> [Int] {
        var result: [Int] = []
        var current = cluster
        while let c = current {
            result.append(c)
            current = clusterParent[c]
        }
        return result
    }

    /// Every cluster, with children before their parents.
    func clustersInnermostFirst() -> [Int] {
        let depths = clusterParent.indices.map { ancestry($0).count }
        return clusterParent.indices.sorted { (-depths[$0], $0) < (-depths[$1], $1) }
    }

    /// Detaches any cluster that contains itself, which walks up the parents
    /// would otherwise never leave.
    mutating func breakClusterCycles() {
        for c in clusterParent.indices {
            var current = clusterParent[c], steps = 0
            while let parent = current, parent != c, steps < clusterParent.count {
                current = clusterParent[parent]
                steps += 1
            }
            if current == c { clusterParent[c] = nil }
        }
    }

    /// The innermost cluster containing both clusters, or nil for the root.
    func commonCluster(_ a: Int?, _ b: Int?) -> Int? {
        let chainA = ancestry(a)
        let setB = Set(ancestry(b))
        return chainA.first { setB.contains($0) }
    }

    /// Adds left and right border vertices to every rank each cluster spans,
    /// so that positioning can keep cluster boxes free of outsiders.
    /// Returns each cluster's rank span.
    mutating func addClusterBorders() throws -> [ClosedRange<Int>?] {
        var spans = [ClosedRange<Int>?](repeating: nil, count: clusterParent.count)
        for vertex in vertices {
            for c in ancestry(vertex.cluster) {
                spans[c] = spans[c].map { min($0.lowerBound, vertex.rank)...max($0.upperBound, vertex.rank) }
                    ?? vertex.rank...vertex.rank
            }
        }
        try Limits.check(vertices.count + spans.reduce(0) { $0 + ($1?.count ?? 0) * 2 },
                         Limits.layoutVertices, "nodes and subgraph borders")
        for (c, span) in spans.enumerated() {
            guard let span else { continue }
            for rank in span {
                for left in [true, false] {
                    var vertex = Vertex(kind: .border(cluster: c, left: left), width: 0, height: 0, cluster: c)
                    vertex.rank = rank
                    vertices.append(vertex)
                }
            }
        }
        return spans
    }
}
