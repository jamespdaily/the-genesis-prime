//// The work of a call in reductions, the runtime's own count, which does not move with the
//// machine's load.

/// Runs the work in a new process and gives its result with the reductions it took.
@external(erlang, "reductions_ffi", "spent")
pub fn spent(work work: fn() -> a) -> #(a, Int)
