//// A character's standings with factions, and the reputation a quest turn-in gives.
////
//// ```
//// Quest2Reward rows of type 2 ──┐
//// Quest2 reputation columns  ───┴▶ rewarded(..) ─▶ one Gain for each faction with a Faction2 row
////                                     │            (the saved standing plus the amount, in 32 bits)
////                                     ├─▶ saved(gains)   the totals the store keeps
////                                     ├─▶ frames(gains)  one 0x1A5 for each gain
////                                     └─▶ gained(standings, gains)  the standings after the save
//// a conversion's amounts ──────▶ gains(..) ─▶ the same Gains (genesis_prime/character/item/conversion)
//// standings ─▶ list_of(..) ─▶ the list of 0x25E
//// ```
////
//// - **A standing** is a 32-bit float for each faction (a Faction2 id), as the client holds it
////   (`0x1403cab70` stores the 0x25E list's float as it is; `0x1403cae70` adds a change to it with
////   no limit). The server keeps no limit either.
//// - **The start standing** of a faction with no held standing is what the client starts it at
////   (`0x1403cae70` takes it from FactionStandingTo `0x140787690`): the threshold
////   (`0x1407a2950`) of the first Faction2Relationship level between the player's base faction and
////   the faction (genesis_prime/shared/unit/faction_level `start_standing`), 32000 for the base
////   faction itself, else 0. A gain adds to the held standing, else to that start. The saved
////   rows of characters that already hold a standing are not re-based.
//// - **The amounts** are the quest's type 2 rows (a Faction2 id in the object, the amount in the
////   object's amount: Dialog.lua 430-439) and each nonzero Quest2 `faction2IdRewardReputation00`
////   and `01`: with no Quest2Difficulty row for the quest, none; else `rewardReputationOverride`
////   when above 0, else XpPerLevel `baseRepRewardPerLevel` at the quest's `conLevel` times
////   `repRewardMultiplier` in 32 bits, truncated, and none when that is not above 0 or the
////   conLevel has no XpPerLevel row (`0x140665c80`).
////   A column is kept only when the client lists it (`0x140665c80`): the player's level toward the
////   faction, from the base faction and the held standings (`level_with`), is not Hostile
////   (`0x140787830`), which is level 3 or higher; the server gives what the client lists, a marked
////   guess. A type 2 row needs only the Faction2 row.
////   The amounts of one faction are added, a marked guess (the client lists a type 2 row and a
////   column as two lines and has no rule to merge them); the type 2 rows come first, then the
////   columns, each faction at its first appearance (the server's order).
//// - **The player's own base faction** gives nothing: `0x1403cae70` drops a change for it.
//// - **A faction with no Faction2 row** gives nothing (`0x1403cada0` skips an id with none) and is
////   reported to the caller to log. **A total of 0** gives no gain (`0x1403cae70` returns at a
////   change of 0).
////
//// Gaps for the coverage measure are stated in `quest_turn_in.gaps()`.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/quest/quest_reward_sum
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/reputation.{Reputation}
import genesis_prime/data/message/reputation_changed.{ReputationChanged}
import genesis_prime/data/message/reputation_list.{type ReputationList}
import genesis_prime/data/table/faction2
import genesis_prime/data/table/id.{Faction2Id, XpPerLevelId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest2_difficulty
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/xp_per_level
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/faction_level
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/result

/// The standings a character holds, by Faction2 id.
pub opaque type Standings {
  Standings(values: Dict(Int, Float))
}

/// One faction's change by a turn-in: the whole-number amount added and the standing after it.
pub type Gain {
  Gain(faction2_id: Int, amount: Int, after: Float)
}

/// What a turn-in gives in reputation: the gains, and the Faction2 ids named that have no row.
pub type Rewarded {
  Rewarded(gains: List(Gain), without_row: List(Int))
}

/// No standing held.
pub fn none() -> Standings {
  Standings(values: dict.new())
}

/// The standings the saved rows give.
pub fn from_held(held held: List(store.HeldReputation)) -> Standings {
  Standings(
    values: dict.from_list(
      list.map(held, fn(row) { #(row.faction2_id, row.value) }),
    ),
  )
}

/// Every standing the character holds, in no order.
pub fn rows(standings standings: Standings) -> List(store.HeldReputation) {
  dict.to_list(standings.values)
  |> list.map(fn(held) {
    store.HeldReputation(faction2_id: held.0, value: held.1)
  })
}

/// The standing the character holds with a faction, only when one was saved or gained: never
/// a start standing (the client's lookup holds only what 0x25E sent).
pub fn held(
  standings standings: Standings,
  faction2_id faction2_id: Int,
) -> Result(Float, Nil) {
  dict.get(standings.values, faction2_id)
}

/// The standing of a player of this base faction toward a faction, as FactionStandingTo
/// gives it (`0x140787690`): the one held, else the start standing.
pub fn standing_to(
  standings standings: Standings,
  levels levels: faction_level.Levels,
  base_faction base_faction: Int,
  faction2_id faction2_id: Int,
) -> Float {
  result.lazy_unwrap(held(standings:, faction2_id:), fn() {
    faction_level.start_standing(levels:, from: base_faction, to: faction2_id)
  })
}

/// The reputation a turn-in gives to a player of this base faction: the quest's type 2 rows among
/// `given`, then its Quest2 columns the client lists, added by faction, each faction's standing
/// after the gain taken from `standings`, else from its start standing. A change for the base
/// faction is dropped.
pub fn rewarded(
  tables tables: table_store.Tables,
  row row: Quest2,
  given given: List(Quest2Reward),
  standings standings: Standings,
  base_faction base_faction: Int,
) -> Rewarded {
  let levels = faction_level.of(tables:)
  let amounts =
    list.append(
      list.filter_map(given, fn(reward) {
        case quest_reward_kind.is_reputation(quest_reward_kind.of_row(reward)) {
          True -> Ok(#(reward.object_id, reward.object_amount))
          False -> Error(Nil)
        }
      }),
      list.filter(column_amounts(tables:, row:), fn(column) {
        faction_level.disposition_of_level(level: faction_level.level_with(
          levels:,
          held: fn(faction) { held(standings:, faction2_id: faction) },
          from: base_faction,
          to: column.0,
        ))
        != faction_level.Hostile
      }),
    )
  gains(tables:, amounts:, standings:, base_faction:)
}

/// What the amounts of reputation, each a Faction2 id and a number of points, give a player of
/// this base faction: the amounts added by faction, each faction's standing after the gain taken
/// from `standings`, else from its start standing. A change for the base faction is dropped.
pub fn gains(
  tables tables: table_store.Tables,
  amounts amounts: List(#(Int, Int)),
  standings standings: Standings,
  base_faction base_faction: Int,
) -> Rewarded {
  let levels = faction_level.of(tables:)
  let #(known, without_row) =
    list.partition(quest_reward_sum.by_object(amounts), fn(sum) {
      result.is_ok(faction2.get(tables:, id: Faction2Id(sum.0)))
    })
  Rewarded(
    gains: list.filter_map(known, fn(sum) {
      case sum.1, sum.0 == base_faction {
        0, _ | _, True -> Error(Nil)
        amount, False ->
          Ok(Gain(
            faction2_id: sum.0,
            amount:,
            after: float32.sum(
              left: standing_to(
                standings:,
                levels:,
                base_faction:,
                faction2_id: sum.0,
              ),
              right: int.to_float(amount),
            ),
          ))
      }
    }),
    without_row: list.map(without_row, fn(sum) { sum.0 }),
  )
}

/// The amounts of the quest's two reputation columns (`0x140665c80`): with no Quest2Difficulty
/// row for the quest, none. Else each nonzero faction gives the override when above 0, and
/// otherwise the computed amount.
fn column_amounts(
  tables tables: table_store.Tables,
  row row: Quest2,
) -> List(#(Int, Int)) {
  case quest2_difficulty.get(tables:, id: quest2.quest2_difficulty_id(row)) {
    Error(Nil) -> []
    Ok(difficulty) ->
      list.filter_map(
        [
          #(
            row.faction2_id_reward_reputation00,
            row.reward_reputation_override00,
          ),
          #(
            row.faction2_id_reward_reputation01,
            row.reward_reputation_override01,
          ),
        ],
        fn(slot) {
          let #(faction2_id, override) = slot
          case faction2_id, override >. 0.0 {
            0, _ -> Error(Nil)
            _, True -> Ok(#(faction2_id, float.truncate(override)))
            _, False ->
              computed_amount(tables:, row:, difficulty:)
              |> result.map(fn(amount) { #(faction2_id, amount) })
          }
        },
      )
  }
}

/// The amount with no override: XpPerLevel `baseRepRewardPerLevel` at the quest's conLevel times
/// the difficulty's multiplier in 32 bits, truncated; an error when it is not above 0 or the
/// conLevel has no XpPerLevel row.
fn computed_amount(
  tables tables: table_store.Tables,
  row row: Quest2,
  difficulty difficulty: quest2_difficulty.Quest2Difficulty,
) -> Result(Int, Nil) {
  use per_level <- result.try(xp_per_level.get(
    tables:,
    id: XpPerLevelId(row.con_level),
  ))
  let product =
    float32.product(
      left: int.to_float(per_level.base_rep_reward_per_level),
      right: difficulty.rep_reward_multiplier,
    )
  case product >. 0.0 {
    True -> Ok(float.truncate(product))
    False -> Error(Nil)
  }
}

/// The standings after the gains.
pub fn gained(
  standings standings: Standings,
  gains gains: List(Gain),
) -> Standings {
  Standings(
    values: list.fold(gains, standings.values, fn(values, gain) {
      dict.insert(values, gain.faction2_id, gain.after)
    }),
  )
}

/// The totals the store saves for the gains.
pub fn saved(gains gains: List(Gain)) -> List(store.HeldReputation) {
  list.map(gains, fn(gain) {
    store.HeldReputation(faction2_id: gain.faction2_id, value: gain.after)
  })
}

/// The 0x1A5 frames that tell the client of the gains (`opcode.0x1a5`): the faction and the
/// amount as a 32-bit float.
pub fn frames(gains gains: List(Gain)) -> List(Frame) {
  list.map(gains, fn(gain) {
    Frame(
      message_id: reputation_changed.message_id,
      body: bit_stream.must(
        ReputationChanged(
          faction_id: gain.faction2_id,
          delta: float32.to_bits(value: int.to_float(gain.amount)),
        ),
        reputation_changed.encode,
      ),
    )
  })
}

/// The list of 0x25E: each saved standing as its faction and its float, by faction id
/// (`0x14008cee0`, `0x1403cab70`).
pub fn list_of(standings standings: Standings) -> ReputationList {
  reputation_list.ReputationList(
    unread_1: 0,
    reputations: dict.to_list(standings.values)
      |> list.sort(fn(left, right) { int.compare(left.0, right.0) })
      |> list.map(fn(standing) {
        Reputation(faction_id: standing.0, value: float32.to_bits(standing.1))
      }),
  )
}
