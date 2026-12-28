//// The player's take (0x014F) and vacuum (0x01AD) of the loot the holder holds
//// (genesis_prime/character/loot_holder): which drops the client's own checks would let it
//// take. The rule is pure: the holder, the player and the tables in, the loot ids to take
//// out. The sequence and the store's ask are genesis_prime/character/loot_step's.
////
//// ```text
//// a take (0x014F: owner, loot id, one-item bit) ─▶ clicked(...) ─▶ Ok(drop) | Error(Refusal)
//// a vacuum (0x01AD)                              ─▶ vacuumed(...) ─▶ loot ids, in loot id order
//// ```
////
//// - **What a click must meet** (every sender of 0x014F: `LootUnit` `0x14039cff0`, `CollectUnit`
////   `0x14039d0f0` and the walk-over in `UpdateUnit` `0x140459330`): the player may act, which
////   `CanPlayerCollect` (`0x1403ad600`) judges (it refuses a dead player; the crowd-control
////   states and a ride on a taxi it also refuses are not judged, as the server holds neither: the
////   loot drops' gaps in genesis_prime/shared/creature/creature_drop), no loot of the unit is
////   pending, and `IsUnitLootableInRange` (`0x1403a6440`) holds: 5.0 between the player's edge
////   and the pickup unit's, for every loot type, cash too. The holder must hold the loot id.
//// - **The server cannot judge those 5.0.** The client throws the pickup 4 to 8 units or more
////   from the corpse, to a spot it draws at random and tells nobody (`0x14045f080`), and
////   measures from there. So a click is held to the vacuum's reach, counted from the corpse: a
////   player there could take the same drop by a vacuum.
//// - **What a vacuum must meet** is `CanTakeLoot` (`0x1403a64f0`), whose result sets the client's
////   can-vacuum flag: the drop's can-loot flag set and its explosion flag clear; cash (loot type
////   2) is then taken at any distance, other loot within GameFormula 326's `datafloat0`, 30.0,
////   read from the table and counted between the same edges. The vacuum's senders (`0x140398400`
////   and `0x14077ebf0`) test only that the player is alive and the can-vacuum flag is set; it takes every drop that meets the
////   checks, in loot id order.
//// - **The owner word** of a take is the corpse's unit id the loot manager holds for the pickup
////   unit (`0x14039cff0` writes the entry's owner field), so a take that names another owner
////   is not the player's.
//// - **The one-item bit** is the loot window's take of one item; no client path of ours sends
////   it set, and a take with it set is refused (listed there too).

import genesis_prime/character/interaction
import genesis_prime/character/loot_holder.{type Drop, type Holder}
import genesis_prime/data/message/take_loot.{type TakeLoot}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/unit/interaction_player
import gleam/bool
import gleam/int
import gleam/list
import gleam/result

/// The GameFormula row whose `datafloat0` is the range of a vacuum: `CanTakeLoot`
/// (`0x1403a64f0`) reads the row 0x146 through `0x14039d230`.
const range_formula = 326

/// Why a take is not made.
pub type Refusal {
  /// The player is dead: `CanPlayerCollect` (`0x1403ad600`) refuses a click, and a vacuum's
  /// senders send none.
  Dead
  /// The holder holds no drop of the loot id: another player's, one already taken or one whose
  /// corpse's time ran out.
  NotHeld
  /// The drop lies at another corpse than the take names.
  OtherOwner
  /// The take has the one-item bit set.
  OneItem
  /// The drop's can-loot flag is clear or its explosion flag is set: `CanTakeLoot`
  /// (`0x1403a64f0`) refuses such a loot for a vacuum. A click's own check reads the loot's
  /// amount (`0x1403a6440`), which every held drop has above 0, so the server applies these
  /// two flags to a click too (a guess: no client click path was found that tests them).
  NotLootable
  /// A click on an item beyond the vacuum's range of its corpse (`within_reach`).
  OutOfReach
}

/// The words of a refusal for a log line.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    Dead -> "the player is dead"
    NotHeld -> "the holder holds no such loot"
    OtherOwner -> "the loot lies at another corpse"
    OneItem -> "the one-item bit is set"
    NotLootable -> "the loot is not lootable"
    OutOfReach -> "the loot's corpse is beyond the vacuum's range"
  }
}

/// Whether the client's own checks would have refused to send the take, as when the loot is
/// gone or the player is dead, which a take in flight meets; the refusals that are not this
/// are a client the server does not know.
pub fn expected(refusal refusal: Refusal) -> Bool {
  case refusal {
    Dead | NotHeld -> True
    OtherOwner | OneItem | NotLootable | OutOfReach -> False
  }
}

const range_key: table_store.DerivedKey(Float) =
  table_store.DerivedKey("VacuumRange")

/// The range of a vacuum as a value the tables' load builds once, whose missing GameFormula row
/// fails the load (genesis_prime/root/table_loader/derivation).
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: range_key, build: fn(tables) {
    game_formula.get(tables:, id: GameFormulaId(range_formula))
    |> result.map(fn(row) { row.datafloat0 })
    |> result.replace_error(
      "no GameFormula row 326, the range of a vacuum of held loot",
    )
  })
}

/// The range of a vacuum, between the player's edge and the pickup unit's.
pub fn vacuum_range(tables tables: table_store.Tables) -> Float {
  table_store.derived(tables:, key: range_key)
}

/// The drop a click's take names, when the client's checks hold: the player alive, the holder's
/// drop of the loot id at the corpse the take names, the bit clear, the drop lootable and within
/// reach.
pub fn clicked(
  holder holder: Holder,
  take take: TakeLoot,
  dead dead: Bool,
  player player: interaction_player.Player,
  tables tables: table_store.Tables,
) -> Result(Drop, Refusal) {
  use <- must(that: !dead, or: Dead)
  case loot_holder.find(holder:, loot_id: take.loot_id) {
    Error(Nil) -> Error(NotHeld)
    Ok(drop) -> {
      use <- must(
        that: drop.corpse.unit_id == take.owner_unit_id,
        or: OtherOwner,
      )
      use <- must(that: take.one_item == 0, or: OneItem)
      use <- must(that: lootable(drop:), or: NotLootable)
      use <- must(that: within_reach(drop:, player:, tables:), or: OutOfReach)
      Ok(drop)
    }
  }
}

/// The loot ids a vacuum takes, in loot id order: each lootable drop within reach. None for a
/// dead player.
pub fn vacuumed(
  holder holder: Holder,
  dead dead: Bool,
  player player: interaction_player.Player,
  tables tables: table_store.Tables,
) -> List(Int) {
  case dead {
    True -> []
    False ->
      holder.drops
      |> list.filter(fn(drop) {
        lootable(drop:) && within_reach(drop:, player:, tables:)
      })
      |> list.map(fn(drop) { drop.loot_id })
      |> list.sort(by: int.compare)
  }
}

/// The refusal `otherwise` unless the check holds.
fn must(
  that that: Bool,
  or otherwise: Refusal,
  then then: fn() -> Result(Drop, Refusal),
) -> Result(Drop, Refusal) {
  use <- bool.guard(when: !that, return: Error(otherwise))
  then()
}

/// Whether the drop's can-loot flag is set and its explosion flag clear (`0x1403a64f0`).
fn lootable(drop drop: Drop) -> Bool {
  drop.can_loot && !drop.explosion
}

/// Whether the player can take the drop from where they stand (`0x1403a64f0`): cash at any
/// distance, an item within the vacuum's range of its corpse, counted between the two edges with
/// a pickup unit's radius 0.0 (a guess: the client's pickup unit has no radius row read).
fn within_reach(
  drop drop: Drop,
  player player: interaction_player.Player,
  tables tables: table_store.Tables,
) -> Bool {
  case drop.loot_type {
    loot_holder.CashLoot(..) -> True
    loot_holder.ItemLoot(..) ->
      interaction.within(
        player:,
        tables:,
        place: drop.corpse.place,
        unit_radius: 0.0,
        range: vacuum_range(tables:),
      )
  }
}
