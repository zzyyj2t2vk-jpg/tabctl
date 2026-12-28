/// An ordered set of elements, most recently used first.
///
/// Operations are O(n). The list holds one entry per open window, so n stays in
/// the tens and a linear scan is cheaper than maintaining a side index.
public struct MRUList<Element: Identifiable> {
    public private(set) var elements: [Element] = []

    public init() {}

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }

    public func index(of id: Element.ID) -> Int? {
        elements.firstIndex { $0.id == id }
    }

    public func contains(_ id: Element.ID) -> Bool {
        index(of: id) != nil
    }

    /// Adds `element` as the least recently used entry.
    /// Returns `false` and leaves the list untouched if its id is already present.
    @discardableResult
    public mutating func append(_ element: Element) -> Bool {
        guard !contains(element.id) else { return false }
        elements.append(element)
        return true
    }

    /// Moves the entry with `id` to the front. Returns `false` if it is unknown.
    @discardableResult
    public mutating func promote(_ id: Element.ID) -> Bool {
        guard let index = index(of: id) else { return false }
        if index != 0 {
            elements.insert(elements.remove(at: index), at: 0)
        }
        return true
    }

    @discardableResult
    public mutating func remove(_ id: Element.ID) -> Element? {
        guard let index = index(of: id) else { return nil }
        return elements.remove(at: index)
    }

    public mutating func removeAll(where shouldRemove: (Element) -> Bool) {
        elements.removeAll(where: shouldRemove)
    }

    /// Mutates the entry with `id` in place, keeping its position.
    /// Returns `false` if it is unknown.
    @discardableResult
    public mutating func update(_ id: Element.ID, _ body: (inout Element) -> Void) -> Bool {
        guard let index = index(of: id) else { return false }
        body(&elements[index])
        return true
    }

    /// Mutates every entry that satisfies `matches` in place, keeping the order.
    public mutating func updateAll(where matches: (Element) -> Bool, _ body: (inout Element) -> Void) {
        for index in elements.indices where matches(elements[index]) {
            body(&elements[index])
        }
    }
}

extension MRUList: Sendable where Element: Sendable {}
