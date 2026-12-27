/// Something done to the world outside Blink: shown, played, loaded, written. A plain value that only says what. It
/// holds no power to do it, and nothing about where it's done.
public protocol Outside {
    /// What stands behind it where it's done. Blink never knows which.
    associatedtype Performer: ~Copyable
}

/// The power to do something outside. Only a scope makes one, around what stands behind it, and it can't be kept,
/// returned or sent out of that scope: what's asked through it is asked there, and nowhere after.
public struct Token<Effect: Outside>: ~Copyable, ~Escapable {
    public let effect: Effect
    /// What stands behind it, for whoever says what the effect can be asked to do.
    public var performer: Effect.Performer

    @_lifetime(immortal)
    init(_ effect: Effect, _ performer: consuming Effect.Performer) {
        self.effect = effect
        self.performer = performer
    }

    consuming func end() -> Effect.Performer { performer }
}

/// A scope for something done outside: nothing in it can wait. What stands behind it is the token's alone for as long,
/// and back where it was after, however it went.
public func withEffect<Effect: Outside, Result, Failure: Error>(
    _ effect: Effect, by performer: inout Effect.Performer,
    _ body: (inout Token<Effect>) throws(Failure) -> Result
) throws(Failure) -> Result {
    var token = Token(effect, performer)
    do throws(Failure) {
        let result = try body(&token)
        performer = token.end()
        return result
    } catch {
        performer = token.end()
        throw error
    }
}

/// A scope for something outside that takes time: what's in it can wait. It stays where its caller is, and what
/// stands behind it is the token's alone for as long, so it's the caller's own to give, not something others reach
/// meanwhile.
nonisolated(nonsending) public func withEffect<Effect: Outside, Result, Failure: Error>(
    _ effect: Effect, by performer: inout Effect.Performer,
    _ body: nonisolated(nonsending) (inout Token<Effect>) async throws(Failure) -> Result
) async throws(Failure) -> Result {
    var token = Token(effect, performer)
    do throws(Failure) {
        let result = try await body(&token)
        performer = token.end()
        return result
    } catch {
        performer = token.end()
        throw error
    }
}

/// Showing pictures, one after another: done at once. A stage stands behind it, on whatever output it has.
public struct Showing<O: Output & ~Copyable>: Outside {
    public typealias Performer = Stage<O>
    public init() {}
}

extension Token {
    /// Shows a picture: what it no longer has is dropped, and the rest drawn.
    public mutating func show<O: Output & ~Copyable>(_ picture: Picture) throws(O.Failure) where Effect == Showing<O> {
        try performer.draw(picture)
    }

    /// Shows the next picture of several in a row: nothing's drawn when it's the last one again and the output still
    /// shows that.
    public mutating func show<O: Output & ~Copyable>(next picture: Picture) throws(O.Failure)
    where Effect == Showing<O> {
        try performer.draw(next: picture)
    }

    /// Lends the output the stage draws on, for what's its own to do or to say: what it's handed before a picture,
    /// what it's drawn after one.
    public mutating func output<O: Output & ~Copyable, Result, Failure: Error>(
        _ body: (inout O) throws(Failure) -> Result
    ) throws(Failure) -> Result where Effect == Showing<O> {
        try body(&performer.output)
    }
}
