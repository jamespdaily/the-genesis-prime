//// A stand-in for the process of pgo's pool, so a test can queue holders of connections and
//// check them out and in without a database: the process runs the pool's own callbacks
//// (`pgo_pool:handle_info`) on its messages, and a checkout and a checkin are
//// `pgo_pool:checkout` and `pgo_pool:checkin`, which pgo's `query` calls. Each holder carries
//// a label, the state a checkout gives back, so a test tells holders apart. The pool ends
//// when the process that started it ends. The Erlang side is `pgo_pool_host_ffi`; no Gleam
//// package covers pgo's pool, which is Erlang code vendored in `vendor/pgo`.

/// A pool process and its queue.
pub type Pool

/// A holder of a connection, which pgo keeps in an ETS table.
pub type Holder

/// A holder checked out of the pool, as the worker that asked has it.
pub type Checkout

@external(erlang, "pgo_pool_host_ffi", "start")
pub fn start() -> Pool

/// Queues a holder made by a running connection process, holding `label`, after those
/// queued before it. Returns once the pool has it.
@external(erlang, "pgo_pool_host_ffi", "add_holder")
pub fn add_holder(pool: Pool, label: Int) -> Holder

/// The holders in the pool's queue, in the order they are handed out.
@external(erlang, "pgo_pool_host_ffi", "queued")
pub fn queued(pool: Pool) -> List(Holder)

/// Whether the holder's table still exists.
@external(erlang, "pgo_pool_host_ffi", "exists")
pub fn exists(holder: Holder) -> Bool

/// Checks a holder out as `pgo_pool:checkout` does, waiting for one if the queue has none.
@external(erlang, "pgo_pool_host_ffi", "checkout")
pub fn checkout(pool: Pool) -> Checkout

/// The label of the holder that was checked out.
@external(erlang, "pgo_pool_host_ffi", "state_of")
pub fn label_of(checkout: Checkout) -> Int

/// Gives the holder back to the pool as `pgo_pool:checkin` does, and returns once the pool
/// has read it.
@external(erlang, "pgo_pool_host_ffi", "checkin")
pub fn checkin(pool: Pool, checkout: Checkout) -> Nil

/// Ends the process of the connection that made the holder and returns once it is down.
@external(erlang, "pgo_pool_host_ffi", "end_owner")
pub fn end_owner(holder: Holder) -> Nil

/// Sends the pool the message a checkout's deadline timer sends when it runs out, for this
/// holder, as `pgo_pool:checkout` starts the timer.
@external(erlang, "pgo_pool_host_ffi", "send_deadline")
pub fn send_deadline(pool: Pool, holder: Holder) -> Nil

/// Whether the pool process has read everything sent to it and is still running.
@external(erlang, "pgo_pool_host_ffi", "answers")
pub fn answers(pool: Pool) -> Bool
