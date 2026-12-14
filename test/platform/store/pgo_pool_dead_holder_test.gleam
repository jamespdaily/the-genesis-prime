//// The holders of dead connections in pgo's pool (`vendor/pgo/src/pgo_pool.erl`): a holder
//// whose connection process has ended is never handed to a worker, because Postgres closed
//// its socket and every query on it answers `closed`. The pool is its real callbacks on a
//// stand-in process (`platform/store/pgo_pool_host`); the same rule on a real database is
//// `pool_outage_store_test`.

import gleam/list
import platform/store/pgo_pool_host
import tools/owned_test

pub fn a_dead_holder_is_dropped_at_checkout_and_at_checkin_test() -> Nil {
  use <- owned_test.run(60_000)
  // At checkout: the oldest holder's connection has ended, the next one's is running.
  let pool = pgo_pool_host.start()
  let dead = pgo_pool_host.add_holder(pool, 1)
  let live = pgo_pool_host.add_holder(pool, 2)
  pgo_pool_host.end_owner(dead)
  assert pgo_pool_host.queued(pool) == [dead, live]
    as "both holders are queued, the dead one first"
  let checkout = pgo_pool_host.checkout(pool)
  assert pgo_pool_host.label_of(checkout) == 2
    as "the worker got the live holder, not the dead one queued before it"
  assert !pgo_pool_host.exists(dead) as "the dead holder is deleted"
  assert pgo_pool_host.queued(pool) == []
    as "the dead holder is not queued any more"
  // At checkin: the worker's holder has lost its connection while it held it.
  pgo_pool_host.end_owner(live)
  pgo_pool_host.checkin(pool, checkout)
  assert !list.contains(pgo_pool_host.queued(pool), live)
    as "a holder checked in with its connection dead is not queued"
  assert !pgo_pool_host.exists(live) as "the dead holder is dropped at checkin"
}

pub fn a_late_deadline_for_a_dropped_holder_leaves_the_pool_running_test() -> Nil {
  use <- owned_test.run(60_000)
  // A worker's query runs to its deadline on a connection that ended; the checkin drops the
  // holder, and the deadline timer's message reaches the pool after its table is gone.
  let pool = pgo_pool_host.start()
  let holder = pgo_pool_host.add_holder(pool, 1)
  let checkout = pgo_pool_host.checkout(pool)
  pgo_pool_host.end_owner(holder)
  pgo_pool_host.checkin(pool, checkout)
  assert !pgo_pool_host.exists(holder) as "the holder is dropped at checkin"
  pgo_pool_host.send_deadline(pool, holder)
  assert pgo_pool_host.answers(pool)
    as "the pool is still running after the deadline of a holder that is gone"
  let live = pgo_pool_host.add_holder(pool, 2)
  assert pgo_pool_host.queued(pool) == [live] as "the pool still queues holders"
  assert pgo_pool_host.label_of(pgo_pool_host.checkout(pool)) == 2
    as "the pool still hands out holders"
}
