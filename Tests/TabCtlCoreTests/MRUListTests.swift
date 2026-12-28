import Testing
@testable import TabCtlCore

private struct Item: Identifiable, Equatable {
    let id: Int
    var label = ""
}

// Mutating calls are bound to a local before `#expect`: the macro captures its
// operands immutably, so a mutating call written inside it does not compile.
@Suite struct MRUListTests {
    private func makeList(_ ids: Int...) -> MRUList<Item> {
        var list = MRUList<Item>()
        for id in ids { list.append(Item(id: id)) }
        return list
    }

    private func ids(_ list: MRUList<Item>) -> [Int] {
        list.elements.map(\.id)
    }

    @Test func appendKeepsInsertionOrder() {
        let list = makeList(1, 2, 3)
        #expect(ids(list) == [1, 2, 3])
        #expect(list.count == 3)
    }

    @Test func appendRejectsDuplicateIDs() {
        var list = makeList(1, 2, 3)
        let inserted = list.append(Item(id: 2, label: "dup"))
        #expect(inserted == false)
        #expect(ids(list) == [1, 2, 3])
        #expect(list.elements[1].label == "")
    }

    @Test func promoteMovesEntryToFront() {
        var list = makeList(1, 2, 3)
        let found = list.promote(3)
        #expect(found)
        #expect(ids(list) == [3, 1, 2])
    }

    @Test func promoteOfFrontEntryIsANoOp() {
        var list = makeList(1, 2, 3)
        let found = list.promote(1)
        #expect(found)
        #expect(ids(list) == [1, 2, 3])
    }

    @Test func promoteOfUnknownIDFails() {
        var list = makeList(1, 2, 3)
        let found = list.promote(9)
        #expect(found == false)
        #expect(ids(list) == [1, 2, 3])
    }

    @Test func alternatingPromotesToggleTheFirstTwoEntries() {
        // Two quick switches in a row must land back on the original window.
        var list = makeList(1, 2, 3)
        list.promote(2)
        #expect(ids(list) == [2, 1, 3])
        list.promote(1)
        #expect(ids(list) == [1, 2, 3])
    }

    @Test func removeReturnsTheEntry() {
        var list = makeList(1, 2, 3)
        let removed = list.remove(2)
        #expect(removed == Item(id: 2))
        #expect(ids(list) == [1, 3])
        let removedAgain = list.remove(2)
        #expect(removedAgain == nil)
    }

    @Test func removeAllWhereDropsMatchingEntries() {
        var list = makeList(1, 2, 3, 4)
        list.removeAll { $0.id.isMultiple(of: 2) }
        #expect(ids(list) == [1, 3])
    }

    @Test func updateMutatesInPlace() {
        var list = makeList(1, 2, 3)
        let updated = list.update(2) { $0.label = "renamed" }
        #expect(updated)
        #expect(ids(list) == [1, 2, 3])
        #expect(list.elements[1].label == "renamed")
    }

    @Test func updateAllMutatesOnlyMatchingEntries() {
        var list = makeList(1, 2, 3, 4)
        list.updateAll(where: { $0.id > 2 }) { $0.label = "late" }
        #expect(ids(list) == [1, 2, 3, 4])
        #expect(list.elements.map(\.label) == ["", "", "late", "late"])
    }

    @Test func updateOfUnknownIDFails() {
        var list = makeList(1, 2, 3)
        let updated = list.update(9) { $0.label = "x" }
        #expect(updated == false)
        #expect(list.elements.allSatisfy { $0.label == "" })
    }
}
