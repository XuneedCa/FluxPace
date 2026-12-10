import Foundation

/// Input rectangle along the vertical time axis for overlap-free column assignment.
public struct TimelineLayoutInput: Hashable, Sendable {
    public let id: String
    public let startY: Double
    public let endY: Double

    public init(id: String, startY: Double, endY: Double) {
        self.id = id
        self.startY = startY
        self.endY = max(startY, endY)
    }
}

/// Output placement containing assigned column index and total simultaneous columns in its cluster.
public struct TimelineLayoutPlacement: Hashable, Sendable {
    public let id: String
    public let startY: Double
    public let endY: Double
    public let column: Int
    public let columnCount: Int

    public init(id: String, startY: Double, endY: Double, column: Int, columnCount: Int) {
        self.id = id
        self.startY = startY
        self.endY = endY
        self.column = column
        self.columnCount = max(1, columnCount)
    }
}

/// Pure, deterministic column-packing layout engine so overlapping timeline items render side-by-side.
public enum TimelineLayoutEngine {
    private static let epsilon: Double = 0.001

    public static func assignColumns(_ items: [TimelineLayoutInput]) -> [TimelineLayoutPlacement] {
        guard !items.isEmpty else { return [] }

        let sorted = items.sorted { lhs, rhs in
            if abs(lhs.startY - rhs.startY) > epsilon {
                return lhs.startY < rhs.startY
            }
            let lhsSpan = lhs.endY - lhs.startY
            let rhsSpan = rhs.endY - rhs.startY
            if abs(lhsSpan - rhsSpan) > epsilon {
                return lhsSpan > rhsSpan
            }
            return lhs.id < rhs.id
        }

        // Partition sorted intervals into connected overlap clusters.
        var clusters: [[TimelineLayoutInput]] = []
        var currentCluster: [TimelineLayoutInput] = []
        var clusterMaxEndY: Double = -.infinity

        for item in sorted {
            if currentCluster.isEmpty || item.startY < clusterMaxEndY - epsilon {
                currentCluster.append(item)
                clusterMaxEndY = max(clusterMaxEndY, item.endY)
            } else {
                clusters.append(currentCluster)
                currentCluster = [item]
                clusterMaxEndY = item.endY
            }
        }
        if !currentCluster.isEmpty {
            clusters.append(currentCluster)
        }

        var placements: [TimelineLayoutPlacement] = []
        placements.reserveCapacity(sorted.count)

        for cluster in clusters {
            var columnEndYs: [Double] = []
            var assigned: [(TimelineLayoutInput, Int)] = []
            assigned.reserveCapacity(cluster.count)

            for item in cluster {
                if let reusableCol = columnEndYs.firstIndex(where: { $0 <= item.startY + epsilon }) {
                    columnEndYs[reusableCol] = item.endY
                    assigned.append((item, reusableCol))
                } else {
                    let newCol = columnEndYs.count
                    columnEndYs.append(item.endY)
                    assigned.append((item, newCol))
                }
            }

            let totalColumns = max(1, columnEndYs.count)
            for (item, col) in assigned {
                placements.append(
                    TimelineLayoutPlacement(
                        id: item.id,
                        startY: item.startY,
                        endY: item.endY,
                        column: col,
                        columnCount: totalColumns
                    )
                )
            }
        }

        return placements
    }
}
