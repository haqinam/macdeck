import Foundation

/// A value shared between queues. Each read and each write is safe on its own;
/// changes that depend on the old value belong on one queue, or in `exchange` or `update`.
@propertyWrapper
final class Guarded<Value> {
    private let lock = NSLock()
    private var value: Value

    init(wrappedValue: Value) { value = wrappedValue }

    var wrappedValue: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set { _ = exchange(newValue) }
    }

    /// Stores a new value and returns the one it replaced, as a single step.
    func exchange(_ new: Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        let old = value
        value = new
        return old
    }

    func update(_ change: (inout Value) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        change(&value)
    }
}
