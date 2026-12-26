/// Things that each own something and free it themselves when they're dropped, by what they're for. A dictionary
/// can't hold what can't be copied; this can. Taking one out hands it over, and what's left behind when this is dropped
/// is dropped with it.
public struct Owned<Key: Hashable, Value: ~Copyable>: ~Copyable {
    /// Where each one is among the values.
    private var places: [Key: Int] = [:]
    private var values = UniqueArray<Value?>()
    /// The places nothing is in, to put the next in.
    private var free: [Int] = []

    public init() {}

    public var isEmpty: Bool { places.isEmpty }
    public var count: Int { places.count }
    public var keys: Dictionary<Key, Int>.Keys { places.keys }

    public func contains(_ key: Key) -> Bool { places[key] != nil }

    /// Takes one in. What was there for the same key is dropped once the new one is in.
    public mutating func insert(_ value: consuming Value, for key: Key) {
        if let place = places[key] {
            values[place] = consume value
        } else if let place = free.popLast() {
            values[place] = consume value
            places[key] = place
        } else {
            places[key] = values.count
            values.append(consume value)
        }
    }

    /// Hands one over; none when there's none.
    public mutating func remove(_ key: Key) -> Value? {
        guard let place = places.removeValue(forKey: key) else { return nil }
        free.append(place)
        return values[place].take()
    }

    /// Drops all but those whose keys are to be kept.
    public mutating func keep(where isKept: (Key) -> Bool) {
        for (key, place) in places where !isKept(key) {
            values[place] = nil
            places[key] = nil
            free.append(place)
        }
    }

    /// Lends one to be read; none when there's none.
    public func read<Result, Failure: Error>(
        _ key: Key, _ body: (borrowing Value) throws(Failure) -> Result
    ) throws(Failure) -> Result? {
        guard let place = places[key] else { return nil }
        switch values[place] {
        case .some(let value): return try body(value)
        case .none: return nil
        }
    }
}
