import Testing
@testable import FluxPaceCore

@Suite("TimelineLayoutEngine Tests")
struct TimelineLayoutEngineTests {
    @Test("Non-overlapping back-to-back items share single full-width column")
    func nonOverlappingItems() {
        let inputs = [
            TimelineLayoutInput(id: "a", startY: 0, endY: 60),
            TimelineLayoutInput(id: "b", startY: 60, endY: 120),
            TimelineLayoutInput(id: "c", startY: 130, endY: 190)
        ]

        let placements = TimelineLayoutEngine.assignColumns(inputs)
        #expect(placements.count == 3)
        for placement in placements {
            #expect(placement.column == 0)
            #expect(placement.columnCount == 1)
        }
    }

    @Test("Two overlapping items split into two columns")
    func twoOverlappingItems() {
        let inputs = [
            TimelineLayoutInput(id: "first", startY: 100, endY: 220),
            TimelineLayoutInput(id: "second", startY: 140, endY: 200)
        ]

        let placements = Dictionary(uniqueKeysWithValues: TimelineLayoutEngine.assignColumns(inputs).map { ($0.id, $0) })
        let first = placements["first"]
        let second = placements["second"]
        #expect(first?.columnCount == 2)
        #expect(second?.columnCount == 2)
        #expect(Set([first?.column ?? -1, second?.column ?? -1]) == Set([0, 1]))
    }

    @Test("Partial three-way overlap reuses freed column while simultaneous three-way uses three columns")
    func partialAndSimultaneousThreeWayOverlaps() {
        // Case A: A(0..100), B(50..180), C(110..200) -> C reuses col 0 after A ends => max 2 cols
        let partialInputs = [
            TimelineLayoutInput(id: "A", startY: 0, endY: 100),
            TimelineLayoutInput(id: "B", startY: 50, endY: 180),
            TimelineLayoutInput(id: "C", startY: 110, endY: 200)
        ]
        let partialMap = Dictionary(uniqueKeysWithValues: TimelineLayoutEngine.assignColumns(partialInputs).map { ($0.id, $0) })
        #expect(partialMap["A"]?.columnCount == 2)
        #expect(partialMap["B"]?.columnCount == 2)
        #expect(partialMap["C"]?.columnCount == 2)
        #expect(partialMap["A"]?.column == 0)
        #expect(partialMap["B"]?.column == 1)
        #expect(partialMap["C"]?.column == 0)

        // Case B: 3 simultaneous items -> columnCount == 3 with distinct columns {0, 1, 2}
        let simultaneousInputs = [
            TimelineLayoutInput(id: "X", startY: 20, endY: 120),
            TimelineLayoutInput(id: "Y", startY: 40, endY: 140),
            TimelineLayoutInput(id: "Z", startY: 60, endY: 110)
        ]
        let simPlacements = TimelineLayoutEngine.assignColumns(simultaneousInputs)
        #expect(simPlacements.count == 3)
        #expect(simPlacements.allSatisfy { $0.columnCount == 3 })
        #expect(Set(simPlacements.map(\.column)) == Set([0, 1, 2]))
    }

    @Test("Independent overlap clusters compute column counts separately")
    func separateClustersIndependentCounts() {
        let inputs = [
            TimelineLayoutInput(id: "c1-a", startY: 0, endY: 80),
            TimelineLayoutInput(id: "c1-b", startY: 20, endY: 100),
            TimelineLayoutInput(id: "c2-single", startY: 200, endY: 260)
        ]

        let map = Dictionary(uniqueKeysWithValues: TimelineLayoutEngine.assignColumns(inputs).map { ($0.id, $0) })
        #expect(map["c1-a"]?.columnCount == 2)
        #expect(map["c1-b"]?.columnCount == 2)
        #expect(map["c2-single"]?.column == 0)
        #expect(map["c2-single"]?.columnCount == 1)
    }
}
