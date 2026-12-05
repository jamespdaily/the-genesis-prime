//// A character's standings with factions, and the reputation a quest turn-in gives.
////
//// ```
//// Quest2Reward rows of type 2 ──┐
//// Quest2 reputation columns  ───┴▶ rewarded(..) ─▶ one Gain for each faction with a Faction2 row
////                                     │            (the saved standing plus the amount, in 32 bits)
////                                     ├─▶ saved(gains)   the totals the store keeps
////                                     ├─▶ frames(gains)  one 0x1A5 for each gain
////                                     └─▶ gained(standings, gains)  the standings after the save
//// standings ─▶ list_of(..) ─▶ the list of 0x25E
//// ```
////
//// - **A standing** is a 32-bit float for each faction (a Faction2 id), as the client holds it
////   (`0x1403cab70` stores the 0x25E list's float as it is; `0x1403cae70` adds a change to it with
////   no limit). The server keeps no limit either.
//// - **The start value** of a faction with no saved standing is 0, the server's guess: the
////   client's own start value comes from a call no decode has read (`0x1403cae70`).
//// - **The amounts** are the quest's type 2 rows (a Faction2 id in the object, the amount in the
////   object's amount: Dialog.lua 430-439) and each nonzero Quest2 `faction2IdRewardReputation00`
////   and `01`: with no Quest2Difficulty row for the quest, none; else `rewardReputationOverride`
////   when above 0, else XpPerLevel `baseRepRewardPerLevel` at the quest's `conLevel` times
////   `repRewardMultiplier` in 32 bits, truncated, and none when that is not above 0 or the
////   conLevel has no XpPerLevel row (`0x140665c80`).
////   The amounts of one faction are added; the type 2 rows come first, then the columns, each
////   faction at its first appearance (the server's order).
//// - **A faction with no Faction2 row** gives nothing (`0x1403cada0` skips an id with none) and is
////   reported to the caller to log. **A total of 0** gives no gain (`0x1403cae70` returns at a
////   change of 0).
////
//// Gaps for the coverage measure: the client gives a Quest2 column's reputation only when the
//// player's reputation object accepts the faction (an unread call, `0x140665c80`), and the server
//// gives it for every faction; the client ignores a change for the faction of the player's own
//// unit (`0x1403cae70`) and the server sends it; the standing has no limit.

import genesis_prime/character/quest/quest_reward_kind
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
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/result

/// What a faction with no saved standing stands at: 0, the server's guess.
pub const start_value = 0.0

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

/// The standing with a faction: the saved one, else the start value.
pub fn standing(
  standings standings: Standings,
  faction2_id faction2_id: Int,
) -> Float {
  result.unwrap(dict.get(standings.values, faction2_id), start_value)
}

/// The standing the character holds with a faction, only when one was saved or gained: never
/// the start value (the client's lookup holds only what 0x25E sent).
pub fn held(
  standings standings: Standings,
  faction2_id faction2_id: Int,
) -> Result(Float, Nil) {
  dict.get(standings.values, faction2_id)
}

/// The reputation a turn-in gives: the quest's type 2 rows among `given`, then its Quest2
/// columns, added by faction, each faction's standing after the gain taken from `standings`.
pub fn rewarded(
  tables tables: table_store.Tables,
  row row: Quest2,
  given given: List(Quest2Reward),
  standings standings: Standings,
) -> Rewarded {
  let amounts =
    list.append(
      list.filter_map(given, fn(reward) {
        case quest_reward_kind.is_reputation(quest_reward_kind.of_row(reward)) {
          True -> Ok(#(reward.object_id, reward.object_amount))
          False -> Error(Nil)
        }
      }),
      column_amounts(tables:, row:),
    )
  let #(known, without_row) =
    list.partition(summed(amounts), fn(sum) {
      result.is_ok(faction2.get(tables:, id: Faction2Id(sum.0)))
    })
  Rewarded(
    gains: list.filter_map(known, fn(sum) {
      case sum.1 {
        0 -> Error(Nil)
        amount ->
          Ok(Gain(
            faction2_id: sum.0,
            amount:,
            after: float32.sum(
              left: standing(standings:, faction2_id: sum.0),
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

/// The amounts added by faction, each faction at its first appearance.
fn summed(amounts: List(#(Int, Int))) -> List(#(Int, Int)) {
  let totals =
    list.fold(amounts, dict.new(), fn(totals, amount) {
      dict.upsert(totals, amount.0, fn(found) {
        option.unwrap(found, 0) + amount.1
      })
    })
  list.map(list.unique(list.map(amounts, fn(amount) { amount.0 })), fn(faction) {
    #(faction, result.unwrap(dict.get(totals, faction), 0))
  })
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
