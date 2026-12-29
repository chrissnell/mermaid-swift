extension LayeredEngine {
    /// Orders vertices within ranks to reduce crossings while keeping each
    /// cluster contiguous. Returns the vertices of each rank in order.
    mutating func orderVertices(segments: [Segment], iterations: Int = 24) -> [[Int]] {
        let rankCount = (vertices.map(\.rank).max() ?? -1) + 1
        var up = [[(Int, Double)]](repeating: [], count: vertices.count)
        var down = [[(Int, Double)]](repeating: [], count: vertices.count)
        for s in segments {
            up[s.lower].append((s.upper, s.weight))
            down[s.upper].append((s.lower, s.weight))
        }
        var layers = [[Int]](repeating: [], count: rankCount)
        for v in initialOrder(down: down) { layers[vertices[v].rank].append(v) }
        setOrders(layers)
        var sorter = ClusterSorter(self, layers: layers)
        var keys = [Double](repeating: 0, count: vertices.count)
        func resort(_ r: Int) {
            layers[r] = sorter.sorted(layers[r], rank: r, keys: keys, engine: self)
            setOrders(layers[r])
            sorter.update(rank: r, layer: layers[r], engine: self)
        }
        for r in layers.indices {
            for v in layers[r] { keys[v] = Double(vertices[v].order) }
            resort(r)
        }

        var best = layers
        var bestCrossings = crossings(layers, down: down)
        for iteration in 0..<iterations where bestCrossings > 0 {
            let downward = iteration % 2 == 0
            let ranks = downward ? Array(layers.indices.dropFirst()) : Array(layers.indices.dropLast().reversed())
            for r in ranks {
                for v in layers[r] {
                    let neighbors = downward ? up[v] : down[v]
                    let total = neighbors.reduce(0) { $0 + $1.1 }
                    keys[v] = total > 0
                        ? neighbors.reduce(0) { $0 + Double(vertices[$1.0].order) * $1.1 } / total
                        : Double(vertices[v].order)
                }
                resort(r)
            }
            let count = crossings(layers, down: down)
            if count < bestCrossings {
                bestCrossings = count
                best = layers
            }
        }
        layers = best
        setOrders(layers)
        transpose(&layers, up: up, down: down)
        for r in layers.indices { sorter.update(rank: r, layer: layers[r], engine: self) }
        if !clusterParent.isEmpty {
            // Give each long edge one key for all its ranks, so its order
            // relative to cluster blocks agrees in every rank.
            var chainKeys: [Int: (sum: Double, count: Double)] = [:]
            for v in vertices.indices {
                guard let edge = chainEdge(v) else { continue }
                let size = Double(max(1, layers[vertices[v].rank].count))
                chainKeys[edge, default: (0, 0)].sum += Double(vertices[v].order) / size
                chainKeys[edge, default: (0, 0)].count += 1
            }
            for r in layers.indices {
                // Every key uses the same normalized 0...1000 scale as the chain
                // and cluster keys; mixing raw positions with normalized keys
                // pushed long edges to one end of each rank and made them
                // zig-zag from side to side.
                let size = Double(max(1, layers[r].count))
                for v in layers[r] {
                    keys[v] = Double(vertices[v].order) / size * 1000
                    if let edge = chainEdge(v), let k = chainKeys[edge] { keys[v] = k.sum / k.count * 1000 }
                }
                layers[r] = sorter.sorted(layers[r], rank: r, keys: keys, engine: self)
            }
            setOrders(layers)
        }
        return layers
    }

    /// Swaps neighbors within the same cluster block whenever that reduces
    /// their crossings with both adjacent ranks, repeating until stable.
    private mutating func transpose(_ layers: inout [[Int]], up: [[(Int, Double)]], down: [[(Int, Double)]]) {
        func crossings(_ u: Int, _ v: Int) -> Double {
            var total = 0.0
            for neighbors in [up, down] {
                for (a, wa) in neighbors[u] {
                    for (b, wb) in neighbors[v] where vertices[a].order > vertices[b].order {
                        total += wa * wb
                    }
                }
            }
            return total
        }
        var improved = true
        var passes = 0
        while improved, passes < 8 {
            improved = false
            passes += 1
            for r in layers.indices where layers[r].count > 1 {
                for i in 0..<(layers[r].count - 1) {
                    let u = layers[r][i], v = layers[r][i + 1]
                    if case .border = vertices[u].kind { continue }
                    if case .border = vertices[v].kind { continue }
                    guard vertices[u].cluster == vertices[v].cluster else { continue }
                    if crossings(v, u) < crossings(u, v) {
                        layers[r].swapAt(i, i + 1)
                        vertices[u].order = i + 1
                        vertices[v].order = i
                        improved = true
                    }
                }
            }
        }
    }

    private func chainEdge(_ v: Int) -> Int? {
        switch vertices[v].kind {
        case .dummy(let edge), .label(let edge): return edge
        default: return nil
        }
    }

    /// Depth-first visit order from sources, which gives sweeps a good start.
    private func initialOrder(down: [[(Int, Double)]]) -> [Int] {
        var visited = [Bool](repeating: false, count: vertices.count)
        var result: [Int] = []
        let roots = vertices.indices.sorted { (vertices[$0].rank, $0) < (vertices[$1].rank, $1) }
        for root in roots where !visited[root] {
            var stack = [root]
            while let v = stack.popLast() {
                guard !visited[v] else { continue }
                visited[v] = true
                result.append(v)
                stack += down[v].map(\.0).reversed().filter { !visited[$0] }
            }
        }
        return result
    }

    private mutating func setOrders(_ layers: [[Int]]) {
        for layer in layers { setOrders(layer) }
    }

    private mutating func setOrders(_ layer: [Int]) {
        for (i, v) in layer.enumerated() { vertices[v].order = i }
    }

    /// The weighted number of segment pairs that cross. Each layer is one
    /// sweep over its segments with a Fenwick tree of the weights that end at
    /// each position below, rather than a comparison of every pair.
    private func crossings(_ layers: [[Int]], down: [[(Int, Double)]]) -> Double {
        var total = 0.0
        for (r, layer) in layers.enumerated() where r + 1 < layers.count {
            var tree = [Double](repeating: 0, count: layers[r + 1].count + 1)
            var inserted = 0.0
            for v in layer {
                for (w, weight) in down[v] {
                    var upTo = 0.0, i = vertices[w].order + 1
                    while i > 0 { upTo += tree[i]; i &= i - 1 }
                    total += weight * (inserted - upTo)
                }
                for (w, weight) in down[v] {
                    var i = vertices[w].order + 1
                    while i < tree.count { tree[i] += weight; i += i & -i }
                    inserted += weight
                }
            }
        }
        return total
    }
}

/// Sorts layers by key, grouping each cluster's vertices into one contiguous
/// block (recursively), pinning cluster borders to the block ends, and
/// ordering sibling clusters by a key shared across ranks: the cluster's mean
/// normalized position over every rank it spans.
///
/// Each rank's share of those means is kept, so moving one layer costs that
/// layer's size and not the whole graph's.
private struct ClusterSorter {
    private struct Share { var cluster: Int; var sum: Double; var count: Double }

    /// Clusters with children before parents.
    private let innermostFirst: [Int]
    private var shares: [[Share]]
    private var sums: [Double]
    private var counts: [Double]
    // Scratch space, zeroed after each use.
    private var layerSums: [Double]
    private var layerCounts: [Double]

    init(_ engine: LayeredEngine, layers: [[Int]]) {
        innermostFirst = engine.clustersInnermostFirst()
        shares = Array(repeating: [], count: layers.count)
        sums = Array(repeating: 0, count: engine.clusterParent.count)
        counts = sums
        layerSums = sums
        layerCounts = sums
        for r in layers.indices { update(rank: r, layer: layers[r], engine: engine) }
    }

    /// Records the current order of one layer.
    mutating func update(rank: Int, layer: [Int], engine: LayeredEngine) {
        guard !sums.isEmpty else { return }
        for share in shares[rank] {
            sums[share.cluster] -= share.sum
            counts[share.cluster] -= share.count
        }
        shares[rank].removeAll(keepingCapacity: true)
        let size = Double(max(1, layer.count))
        for v in layer {
            guard let c = engine.vertices[v].cluster else { continue }
            layerSums[c] += Double(engine.vertices[v].order) / size * 1000
            layerCounts[c] += 1
        }
        for c in innermostFirst where layerCounts[c] > 0 {
            if let parent = engine.clusterParent[c] {
                layerSums[parent] += layerSums[c]
                layerCounts[parent] += layerCounts[c]
            }
            shares[rank].append(Share(cluster: c, sum: layerSums[c], count: layerCounts[c]))
            sums[c] += layerSums[c]
            counts[c] += layerCounts[c]
            layerSums[c] = 0
            layerCounts[c] = 0
        }
    }

    /// Rounded, so the running sums' floating-point error cannot separate
    /// clusters whose means are equal.
    private func key(_ cluster: Int) -> Double {
        counts[cluster] > 0 ? (sums[cluster] / counts[cluster] * 1e6).rounded() / 1e6 : 0
    }

    func sorted(_ layer: [Int], rank: Int, keys: [Double], engine: LayeredEngine) -> [Int] {
        guard !sums.isEmpty else {
            return layer.sorted { (keys[$0], engine.vertices[$0].order) < (keys[$1], engine.vertices[$1].order) }
        }
        /// A vertex, or a child cluster's whole block. Ties go to clusters,
        /// then to declaration order, so the result never depends on hashing.
        struct Entry: Comparable {
            var key: Double, order: Int, index: Int, isCluster: Bool
            static func < (a: Entry, b: Entry) -> Bool { (a.key, a.order, a.index) < (b.key, b.order, b.index) }
        }
        var root: [Entry] = []
        var members: [Int: (left: [Int], entries: [Entry], right: [Int])] = [:]
        for v in layer {
            let vertex = engine.vertices[v]
            guard let c = vertex.cluster else {
                root.append(Entry(key: keys[v], order: vertex.order, index: v, isCluster: false))
                continue
            }
            if case .border(_, let isLeft) = vertex.kind {
                if isLeft { members[c, default: ([], [], [])].left.append(v) } else { members[c, default: ([], [], [])].right.append(v) }
            } else {
                members[c, default: ([], [], [])].entries.append(Entry(key: keys[v], order: vertex.order, index: v, isCluster: false))
            }
        }
        for c in innermostFirst where members[c] != nil {
            let entry = Entry(key: key(c), order: -1, index: c, isCluster: true)
            if let parent = engine.clusterParent[c] {
                members[parent, default: ([], [], [])].entries.append(entry)
            } else {
                root.append(entry)
            }
        }
        var result: [Int] = []
        result.reserveCapacity(layer.count)
        func emit(_ entries: [Entry]) {
            for entry in entries.sorted() {
                guard entry.isCluster else { result.append(entry.index); continue }
                guard let block = members[entry.index] else { continue }
                result += block.left
                emit(block.entries)
                result += block.right
            }
        }
        emit(root)
        return result
    }
}
