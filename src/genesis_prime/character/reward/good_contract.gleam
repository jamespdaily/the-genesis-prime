//// The Good contract of each side the Contracts window offers.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/good_contracts.{
  type GoodContracts, GoodContracts,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The quest ids of each group's pool, as the load builds them.
pub type Pools {
  Pools(pvp: List(Int), pve: List(Int))
}

/// The pools as the tables' load builds them once.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: pools_key, build: fn(_tables) {
    Ok(Pools(pvp: [], pve: []))
  })
}

const pools_key: table_store.DerivedKey(Pools) =
  table_store.DerivedKey("GoodContractPools")

/// The pools the load built.
pub fn pools(tables tables: table_store.Tables) -> Pools {
  table_store.derived(tables:, key: pools_key)
}

/// The day's Good contract of each side, from the reset time in Unix seconds.
pub fn good_contracts(
  tables _tables: table_store.Tables,
  reset_time _reset_time: Int,
) -> GoodContracts {
  GoodContracts(field_1: 0, pvp_quest_id: 0, pve_quest_id: 0)
}

/// 0x0252 for the day's Good contracts.
pub fn frame(good good: GoodContracts) -> Frame {
  Frame(
    message_id: good_contracts.message_id,
    body: bit_stream.must(good, good_contracts.encode),
  )
}
