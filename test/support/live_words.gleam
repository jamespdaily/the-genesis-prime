//// The most live data a body's process holds at once, in words, for a test that
//// compares how much two computations hold. The number is what is live after each
//// collection, as the VM's trace of the collections gives it, and not the size of the
//// heap's blocks (which `max_heap_size` counts): a block grows in steps of 20%, so its
//// size follows when a collection happens to fall. Every collection of the process is a
//// full one, so no garbage is counted.

/// The body's result and the most words its process held live after a collection. The
/// body makes its own data: a value passed in is copied onto the process's heap and
/// counted, as is a one-time build that runs inside it. A body that crashes crashes the
/// caller with its reason.
@external(erlang, "live_words_ffi", "most")
pub fn most(body body: fn() -> a) -> #(a, Int)

/// Collects the calling process now and gives `value` back, so the words live while a body
/// holds `value` are measured. Without it `most` sees them only when a collection of the
/// process's own happens to fall there, and a body's last data can go unseen.
@external(erlang, "live_words_ffi", "held")
pub fn held(value value: a) -> a
