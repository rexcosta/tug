import Testing

extension Trait where Self == ParallelizationTrait {
    /// For suites that write many files or run git: one test of each at a time. Otherwise all of them start at once, and on a busy Mac each one
    /// then waits longer for the disk than it may.
    static var oneAtATime: Self { .serialized }
}
