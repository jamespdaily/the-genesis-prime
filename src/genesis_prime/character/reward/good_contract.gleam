//// The Good contract of each side the Contracts window offers.
////
//// ```
//// load: PeriodicQuestGroup 49 and 52 + Quest2 ─▶ Pools (each side's Quest2 ids, in id order)
//// the reset time (Unix seconds) ─▶ day number ─▶ pool[day mod count] ─▶ 0x0252
//// ```
////
//// - Quality 1 is Good (`PeriodicQuestGroup.contractQualityEnum`): groups 49 (contract type 1,
////   PvP) and 52 (contract type 2, PvE) are the only ones of it; a Quest2 row belongs to a
////   group by its `periodicQuestGroupId`.
//// - The client accepts a Good contract only when its id equals the 0x252 word of its type
////   (`0x14048a2b0`), so the server picks it. Which row is the day's is the server's guess: one
////   for each side for each day of the reset time, in id order, wrapping after the last.
//// - The first word of 0x252 is the slot of contract type None, which nothing reads: sent as 0.

import genesis_prime/character/reward/rotation.{type Rotation}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/good_contracts.{
  type GoodContracts, GoodContracts,
}
import genesis_prime/data/table/id.{PeriodicQuestGroupId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/bool
import gleam/int
import gleam/list
import gleam/result

/// The PeriodicQuestGroup of the PvP Good contracts: contract type 1, quality 1.
const pvp_group = 49

/// The PeriodicQuestGroup of the PvE Good contracts: contract type 2, quality 1.
const pve_group = 52

/// The quest ids of each group's pool, as the load builds them.
pub type Pools {
  Pools(pvp: Rotation, pve: Rotation)
}

/// The pools as the tables' load builds them once. A group that is missing or is not of
/// the contract type and quality named, or that holds no Quest2 row, fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: pools_key, build: fn(tables) {
    {
      use pvp <- result.try(pool_of(tables:, group: pvp_group, side: PvpSide))
      use pve <- result.map(pool_of(tables:, group: pve_group, side: PveSide))
      Pools(pvp:, pve:)
    }
    |> result.map_error(unproven_text)
  })
}

const pools_key: table_store.DerivedKey(Pools) =
  table_store.DerivedKey("GoodContractPools")

/// What `PeriodicQuestGroup.contractTypeEnum` names, for the two sides that have a Good
/// contract: the one place the server reads that number.
type Side {
  PvpSide
  PveSide
  OtherSide(number: Int)
}

fn side_of(number: Int) -> Side {
  case number {
    1 -> PvpSide
    2 -> PveSide
    other -> OtherSide(number: other)
  }
}

fn side_number(side: Side) -> Int {
  case side {
    PvpSide -> 1
    PveSide -> 2
    OtherSide(number:) -> number
  }
}

/// What `PeriodicQuestGroup.contractQualityEnum` names: Good is 1.
type Quality {
  Good
  OtherQuality(number: Int)
}

fn quality_of(number: Int) -> Quality {
  case number {
    1 -> Good
    other -> OtherQuality(number: other)
  }
}

/// Why a group cannot give a day's contract.
type Unproven {
  GroupMissing(group: Int)
  GroupNotGood(group: Int, contract_type: Int, quality: Int, wanted: Int)
  GroupHoldsNoQuest(group: Int)
}

fn unproven_text(unproven: Unproven) -> String {
  case unproven {
    GroupMissing(group:) ->
      group_name(group)
      <> " is missing: the Contracts window needs a Good contract"
    GroupNotGood(group:, contract_type:, quality:, wanted:) ->
      group_name(group)
      <> " is contract type "
      <> int.to_string(contract_type)
      <> " quality "
      <> int.to_string(quality)
      <> ", the Good contracts of type "
      <> int.to_string(wanted)
      <> " are quality 1"
    GroupHoldsNoQuest(group:) ->
      group_name(group)
      <> " holds no Quest2 row, so there is no Good contract to send"
  }
}

fn group_name(group: Int) -> String {
  "PeriodicQuestGroup " <> int.to_string(group)
}

/// The Quest2 ids of a Good group in id order, or why the group cannot give a day's contract.
fn pool_of(
  tables tables: table_store.Tables,
  group group: Int,
  side side: Side,
) -> Result(Rotation, Unproven) {
  use row <- result.try(
    periodic_quest_group.get(tables:, id: PeriodicQuestGroupId(group))
    |> result.replace_error(GroupMissing(group:)),
  )
  use <- bool.guard(
    side_of(row.contract_type_enum) != side
      || quality_of(row.contract_quality_enum) != Good,
    Error(GroupNotGood(
      group:,
      contract_type: row.contract_type_enum,
      quality: row.contract_quality_enum,
      wanted: side_number(side),
    )),
  )
  quest2.all(tables)
  |> list.filter(fn(quest) { quest.periodic_quest_group_id == group })
  |> list.map(fn(quest) { quest.id })
  |> list.sort(int.compare)
  |> rotation.from_ids
  |> result.replace_error(GroupHoldsNoQuest(group:))
}

/// The pools the load built.
pub fn pools(tables tables: table_store.Tables) -> Pools {
  table_store.derived(tables:, key: pools_key)
}

/// The day's Good contract of each side, from the reset time in Unix seconds: the row of
/// each pool at the day number modulo the pool's count.
pub fn good_contracts(
  tables tables: table_store.Tables,
  reset_time reset_time: Int,
) -> GoodContracts {
  let Pools(pvp:, pve:) = pools(tables:)
  GoodContracts(
    field_1: 0,
    pvp_quest_id: rotation.of_reset(rotation: pvp, reset_time:),
    pve_quest_id: rotation.of_reset(rotation: pve, reset_time:),
  )
}

/// The day's Good contract of a contract type: 1 is PvP, 2 is PvE, any other has none (0).
pub fn of_type(
  good good: GoodContracts,
  contract_type contract_type: Int,
) -> Int {
  case contract_type {
    1 -> good.pvp_quest_id
    2 -> good.pve_quest_id
    _ -> 0
  }
}

/// 0x0252 for the day's Good contracts.
pub fn frame(good good: GoodContracts) -> Frame {
  Frame(
    message_id: good_contracts.message_id,
    body: bit_stream.must(good, good_contracts.encode),
  )
}
