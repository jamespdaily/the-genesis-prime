//// The most live data a body's process holds at its marks (`held`), in words, for a test that
//// compares how much two computations hold. The number is what is live after a full collection
//// at each mark, as the VM's trace of the collections gives it, and not the size of the heap's
//// blocks (which `max_heap_size` counts): a block grows in steps of 20%. Only the marks count.
//// A collection the process makes of its own accord falls at another place in each run, so a
//// reading that took them differed between runs of the same code.

/// The body's result and the most words its process held live at a mark, 0 for a body with
/// none. The body makes its own data: a value passed in is copied onto the process's heap and
/// counted, as is a one-time build that runs inside it. A body that crashes crashes the
/// caller with its reason.
@external(erlang, "live_words_ffi", "most")
pub fn most(body body: fn() -> a) -> #(a, Int)

/// A mark of a body that `most` runs: collects its process while `value` is live, counts what
/// it holds then, and gives `value` back.
@external(erlang, "live_words_ffi", "held")
pub fn held(value value: a) -> a
