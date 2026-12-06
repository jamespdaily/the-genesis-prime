//// The rotation essence a quest turn-in gives: its Quest2Reward rows of type 10.
////
//// ```text
//// RewardRotationEssence rows ─▶ minPlayerLevel <= level ─▶ distinct currencies, ascending ─▶ pool
//// the reset time (Unix seconds) ─▶ day number ─▶ pool[day mod count] ─▶ the day's essence
//// type 10 rows ─▶ their amounts added ─▶ one change of the day's essence
////                 (an empty pool: no change, the rows' ids are left out)
//// ```
////
//// - A type 10 row has `objectId` 0 on every row of the client's table and its amount in
////   `objectAmount` (`Quest2Reward.quest2RewardTypeId`). The client drops the row and shows, for
////   each essence of the rotation it is told, one account currency reward of
////   `trunc(objectAmount x multiplier)` (`0x140667790`); the multiplier is 1.0 without a reward
////   property 38, so the amount is the row's `objectAmount`. RewardRotationEssence holds no
////   amount.
//// - RewardRotationEssence names each essence's AccountCurrencyType (`accountCurrencyTypeId`,
////   ids 15 to 18) and the level it needs (`minPlayerLevel`, 50 on every row). The client lists
////   the essences of the Lua rotation by that level (`0x140639c80`) but its quest path reads no
////   level or difficulty (`0x140638ad0`), and it holds no rule for which essence a quest pays: it
////   lists every essence of the rotation it is told.
//// - Server choices, marked as guesses (the client has no rule for any of them): a quest pays
////   one essence, the day's pick of the pool; the pool is the essences whose `minPlayerLevel` is
////   at most the character's level after the quest's own experience; the day is the reset time
////   the server told the client divided by the seconds of a day (`rotation.of_reset`, the step
////   `good_contract.good_contracts` picks the day's contracts at); and a type 10 change joins a
////   type 7 change of the same currency (`quest_account_currency_reward.joined`).
//// - The change is the amount to add to the account's total, the same as a type 7 reward's
////   (`quest_account_currency_reward`).

import genesis_prime/character/quest/quest_account_currency_reward
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/reward/rotation.{type Rotation}
import genesis_prime/data/gap
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/id.{AccountCurrencyTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/reward_rotation_essence
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/result

/// What a turn-in gives in rotation essence: the account change to add, and the
/// Quest2Reward ids of the type 10 rows that give nothing because no essence is open to the
/// character's level.
pub type Rewarded {
  Rewarded(changes: List(store.AccountCurrencyChange), left_out: List(Int))
}

/// The essences open to a character of `level`, in ascending AccountCurrencyType id; an error
/// when none is.
pub fn pool(
  tables tables: table_store.Tables,
  level level: Int,
) -> Result(Rotation, Nil) {
  reward_rotation_essence.all(tables)
  |> list.filter(fn(row) { row.min_player_level <= level })
  |> list.map(fn(row) { row.account_currency_type_id })
  |> list.unique
  |> list.sort(int.compare)
  |> rotation.from_ids
}

/// The essence the day's reset picks from the pool of `level`; an error when the pool is
/// empty.
pub fn picked(
  tables tables: table_store.Tables,
  level level: Int,
  reset_time reset_time: Int,
) -> Result(Int, Nil) {
  use open <- result.map(pool(tables:, level:))
  rotation.of_reset(rotation: open, reset_time:)
}

/// The account change the type 10 rows among `given` add: their amounts of the picked essence,
/// none when they add up to 0. With no pool the rows are left out.
pub fn rewarded(
  tables tables: table_store.Tables,
  given given: List(Quest2Reward),
  level level: Int,
  reset_time reset_time: Int,
) -> Rewarded {
  let rows =
    list.filter(given, fn(reward) {
      quest_reward_kind.of_row(reward) == quest_reward_kind.RotationEssence
    })
  case rows {
    [] -> Rewarded(changes: [], left_out: [])
    [_, ..] ->
      case picked(tables:, level:, reset_time:) {
        Error(Nil) ->
          Rewarded(
            changes: [],
            left_out: list.map(rows, fn(reward) { reward.id }),
          )
        Ok(currency) ->
          Rewarded(
            changes: quest_account_currency_reward.changes_of(sums: [
              #(
                currency,
                int.sum(list.map(rows, fn(reward) { reward.object_amount })),
              ),
            ]),
            left_out: [],
          )
      }
  }
}

/// The AccountCurrencyType row of each essence the table names: a load that cannot add an
/// essence to an account's totals must not start, as for a type 7 reward's currency.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "RewardRotationEssence",
      column: "accountCurrencyTypeId",
      to_table: "AccountCurrencyType",
      missing: fn(tables) {
        reward_rotation_essence.all(tables)
        |> list.map(fn(row) { row.account_currency_type_id })
        |> list.unique
        |> list.filter(fn(currency_id) {
          result.is_error(account_currency_type.get(
            tables:,
            id: AccountCurrencyTypeId(currency_id),
          ))
        })
      },
    ),
  ]
}

/// What the server does not do that the client does, or that the client's code does not show,
/// for this reward.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest turn-in",
      missing: "which essence a quest of rotation essence pays: the client lists every essence of the rotation it is told and its quest path reads no level or difficulty, so the server picks one essence for each daily reset, from those the character's level allows, as its own guess",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the difficulty bit of an essence (RewardRotationEssence worldDifficultyFlags): the client reads it only to build the rotation list of its Lua, which difficulty each bit means is not read, and no character field holds a world difficulty to compare it to, so the server ignores it",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the client's multiplier on a rotation essence reward (reward property 38 and the RewardRotationModifier rows): the server gives the row's amount, as the client shows it with no multiplier",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "the reward window's rotation essence: the client lists it only from a rotation the server tells it, and the server tells none, so the window shows no rotation essence reward for a quest while the account is still paid the day's pick; the day's pick moves at the reset time the server told the client, which the client has no schedule for",
    ),
    gap.Entry(
      area: "Quest turn-in",
      missing: "no retail capture of which essence a quest pays was checked",
    ),
  ]
}
