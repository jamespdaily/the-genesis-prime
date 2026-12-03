//// The Good contract of each side (`genesis_prime/character/reward/good_contract`).
//// Expected values come from these places.
//// - The committed rows of PeriodicQuestGroup: groups 49 (contract type 1, PvP) and 52 (contract
////   type 2, PvE) are the only ones of quality 1, which the client names Good; a Quest2 row
////   belongs to a group by its `periodicQuestGroupId`.
//// - The client accepts a Good contract only when its id equals the 0x252 word of its type
////   (0x14048a2b0); which Quest2 row it is each day is the server's guess (Jim 2026-12-03): one
////   per side per day, in id order, wrapping after the last.

import genesis_prime/character/reward/good_contract
import genesis_prime/data/message/good_contracts.{GoodContracts}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import gleam/int
import gleam/list
import support/fixture_tables
import tools/owned_test

/// The seconds of a day.
const day = 86_400

/// A reset time on the server's clock, in Unix seconds, from a day count and an offset in the day.
fn reset(day_count day_count: Int, offset offset: Int) -> Int {
  day_count * day + offset
}

/// The Quest2 ids of a group in id order, read from the committed rows.
fn pool_of(tables tables: table_store.Tables, group group: Int) -> List(Int) {
  quest2.all(tables)
  |> list.filter(fn(row) { row.periodic_quest_group_id == group })
  |> list.map(fn(row) { row.id })
  |> list.sort(int.compare)
}

/// Where a pick sits in its pool.
fn position(pool pool: List(Int), pick pick: Int) -> Int {
  let assert Ok(found) =
    list.index_map(pool, fn(id, index) { #(id, index) })
    |> list.find(fn(pair) { pair.0 == pick })
    as "the pick is a row of its group's pool"
  found.1
}

pub fn the_good_contract_is_one_per_day_from_the_group_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let pvp_pool = pool_of(tables:, group: 49)
  let pve_pool = pool_of(tables:, group: 52)
  assert list.length(pvp_pool) > 1 && list.length(pve_pool) > 1
    as "each group holds several Quest2 rows, so a day's pick can differ from the next"
  let first = reset(day_count: 20_000, offset: 10_800)
  let GoodContracts(field_1: none_word, pvp_quest_id: pvp, pve_quest_id: pve) =
    good_contract.good_contracts(tables:, reset_time: first)
  assert none_word == 0
    as "word 0 is the None slot: the client never reads it, the server sends 0"
  assert list.contains(pvp_pool, pvp)
    as "the PvP pick is a Quest2 row of group 49"
  assert list.contains(pve_pool, pve)
    as "the PvE pick is a Quest2 row of group 52"
  assert good_contract.good_contracts(tables:, reset_time: first)
    == GoodContracts(field_1: 0, pvp_quest_id: pvp, pve_quest_id: pve)
    as "the same reset time gives the same pick"
  // The next days: each side takes the next row of its pool, and wraps after the last.
  let days_to_walk =
    list.index_map(
      list.repeat(0, int.max(list.length(pvp_pool), list.length(pve_pool)) + 1),
      fn(_, index) { index + 1 },
    )
  list.each(days_to_walk, fn(days) {
    let GoodContracts(pvp_quest_id: later_pvp, pve_quest_id: later_pve, ..) =
      good_contract.good_contracts(
        tables:,
        reset_time: reset(day_count: 20_000 + days, offset: 10_800),
      )
    assert later_pvp
      == pick_after(
        pool: pvp_pool,
        from: position(pool: pvp_pool, pick: pvp),
        days:,
      )
      as "each day's reset gives the next PvP row of the pool, wrapping after the last"
    assert later_pve
      == pick_after(
        pool: pve_pool,
        from: position(pool: pve_pool, pick: pve),
        days:,
      )
      as "each day's reset gives the next PvE row of the pool, wrapping after the last"
  })
}

/// The row `days` after the one at `from`, wrapping, read by walking the list one row a day.
fn pick_after(pool pool: List(Int), from from: Int, days days: Int) -> Int {
  let walked =
    list.fold(list.repeat(Nil, days), from, fn(at, _) {
      case at + 1 >= list.length(pool) {
        True -> 0
        False -> at + 1
      }
    })
  let assert Ok(pick) = list.drop(pool, walked) |> list.first
  pick
}
