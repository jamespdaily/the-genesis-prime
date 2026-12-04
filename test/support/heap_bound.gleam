//// A body run in a process whose heap may not pass a number of words, for a test
//// of how much a computation holds at once. The bound is the VM's own
//// `max_heap_size`, which counts the old heap, the new heap and the heap during a
//// collection, so it holds on any machine, with no clock and no sampling. Every collection
//// of the process is a full one, so the bound is on what the body holds.

/// The body's result if it ends within `words` words of heap, `Error(Nil)` if the
/// VM kills its process for passing them. The body makes its own data: a value
/// passed in is copied onto the process's heap and counted.
@external(erlang, "heap_bound_ffi", "within")
pub fn within(words words: Int, body body: fn() -> a) -> Result(a, Nil)
