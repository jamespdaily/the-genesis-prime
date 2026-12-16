//// The tradeskill rewards of a quest turn-in: its Quest2Reward rows of type 4 and 5.
////
//// ```text
//// given rows ─▶ type 4 or 5 ─┬─ a choice row ─▶ left_out (ChosenRow)
////                            ├─ type 4 ─▶ the held active entry of the tier's tradeskill grows
////                            └─ type 5 ─▶ tradeskill_book.learn, no drop ─┬─ taken ─▶ the entry is written
////                                                                         └─ refused ─▶ left_out (NotLearned)
//// ```
////
//// - A type 4 row's object is a TradeskillTier id and its `objectAmount` a percent of that
////   tier's `questXp` (`Quest2Reward.quest2RewardTypeId`). The client's amount rule
////   (`0x1405be210`) gives 0 for an id with no tier row, the tier's `questXp` for an amount of
////   100, and otherwise `trunc(f32(f32(f32(amount) * f32(0.01)) * f32(questXp)))`, each
////   step rounded to a 32-bit float (`genesis_prime/data/message/float32`). Jim decided on
////   2026-12-05 that the server follows it.
//// - The experience is added to the held active entry of the tier's tradeskill as the client
////   keeps it, with no cap: a marked guess, since no client code or table limits it (the store
////   keeps the column in 0 to 4294967295 and refuses a turn-in past it). The turn-in is refused
////   before this module is asked when the character holds no active entry of the tradeskill
////   (`0x140557000`), so a type 4 row with no active entry gives nothing here.
//// - A type 5 row's object is a Tradeskill id (`0x140665c80`). What the grant does beyond
////   showing the name is a marked guess: the server learns it as a trainer's window does,
////   naming no tradeskill to drop (`tradeskill_book.learn`), so a character that holds the
////   most tradeskills, a tradeskill no trainer teaches and a missing row are `NotLearned`
////   and the turn-in goes on without the tradeskill.
//// - The rows of one tradeskill add into one whole entry, the entries in the order of their
////   first change; an entry that no row changes is not written.
//// - A choice row (flags bit 0) of either type is left out: the client never refuses it and
////   nothing says what choosing it gives.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{TradeskillId, TradeskillTierId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/store/store
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}

/// What a turn-in gives in tradeskills: the entries it changes, whole, and the rows it leaves out.
pub type Rewarded {
  Rewarded(changes: List(store.HeldTradeskill), left_out: List(Left))
}

/// A tradeskill reward row the server leaves out.
pub type Left {
  /// A row the player chooses (flags bit 0).
  ChosenRow
  /// A type 5 row whose tradeskill the book does not learn.
  NotLearned(tradeskill_id: Int, refusal: tradeskill_book.Refusal)
}

/// The book as the rows so far leave it, the ids of the tradeskills they changed in the order
/// of their first change, and the rows left out.
type Working {
  Working(
    book: List(store.HeldTradeskill),
    changed: List(Int),
    left_out: List(Left),
  )
}

/// The tradeskill entries the rows among `given` change, for a character whose book is `book`.
pub fn rewarded(
  tables tables: table_store.Tables,
  given given: List(Quest2Reward),
  book book: List(store.HeldTradeskill),
) -> Rewarded {
  let done =
    list.fold(
      given,
      Working(book:, changed: [], left_out: []),
      fn(working, reward) {
        case quest_reward_kind.of_row(reward) {
          quest_reward_kind.TradeskillExperience
          | quest_reward_kind.TradeskillGrant ->
            case quest_reward_kind.is_choice(reward) {
              True ->
                Working(..working, left_out: [ChosenRow, ..working.left_out])
              False -> row_taken(tables:, reward:, working:)
            }
          quest_reward_kind.Item(_)
          | quest_reward_kind.Reputation
          | quest_reward_kind.Money(_)
          | quest_reward_kind.AccountCurrency
          | quest_reward_kind.RotationEssence
          | quest_reward_kind.Unread(_) -> working
        }
      },
    )
  Rewarded(
    changes: list.filter_map(list.reverse(done.changed), fn(tradeskill_id) {
      list.find(done.book, fn(entry) { entry.tradeskill_id == tradeskill_id })
    }),
    left_out: list.reverse(done.left_out),
  )
}

/// A fixed row of type 4 or 5 taken against the book the rows before it left.
fn row_taken(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
  working working: Working,
) -> Working {
  case quest_reward_kind.of_row(reward) {
    quest_reward_kind.TradeskillGrant ->
      case
        tradeskill_book.learn(
          book: working.book,
          tables:,
          tradeskill_id: TradeskillId(reward.object_id),
          replaced: None,
        )
      {
        tradeskill_book.Learned(book:, changes:) ->
          changed(
            Working(..working, book:),
            list.map(changes, fn(entry) { entry.tradeskill_id }),
          )
        tradeskill_book.AlreadyActive -> working
        tradeskill_book.Refused(reason:) ->
          Working(..working, left_out: [
            NotLearned(tradeskill_id: reward.object_id, refusal: reason),
            ..working.left_out
          ])
      }
    quest_reward_kind.TradeskillExperience ->
      experience_added(tables:, reward:, working:)
    quest_reward_kind.Item(_)
    | quest_reward_kind.Reputation
    | quest_reward_kind.Money(_)
    | quest_reward_kind.AccountCurrency
    | quest_reward_kind.RotationEssence
    | quest_reward_kind.Unread(_) -> working
  }
}

/// The experience of a type 4 row added to the active entry of the tier's tradeskill, if the
/// book holds one and the row gives any.
fn experience_added(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
  working working: Working,
) -> Working {
  let gained = quest_experience(tables:, reward:)
  case tradeskill_book.needed_by(tables:, reward:), gained {
    Ok(tradeskill_id), gained if gained > 0 ->
      case
        list.find(working.book, fn(entry) {
          entry.tradeskill_id == tradeskill_id && entry.active
        })
      {
        Ok(entry) ->
          changed(
            Working(
              ..working,
              book: tradeskill_book.applied(book: working.book, changes: [
                store.HeldTradeskill(
                  ..entry,
                  experience: entry.experience + gained,
                ),
              ]),
            ),
            [tradeskill_id],
          )
        Error(Nil) -> working
      }
    _, _ -> working
  }
}

/// The working state with the tradeskills `ids` marked changed, each at its first change.
fn changed(working working: Working, ids ids: List(Int)) -> Working {
  Working(
    ..working,
    changed: list.fold(ids, working.changed, fn(changed, id) {
      case list.contains(changed, id) {
        True -> changed
        False -> [id, ..changed]
      }
    }),
  )
}

/// The experience a type 4 row gives (`0x1405be210`).
pub fn quest_experience(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
) -> Int {
  case tradeskill_tier.get(tables:, id: TradeskillTierId(reward.object_id)) {
    Error(Nil) -> 0
    Ok(tier) ->
      case reward.object_amount {
        100 -> tier.quest_xp
        amount ->
          float32.product(
            left: float32.product(
              left: float32.rounded(value: int.to_float(amount)),
              right: float32.rounded(value: 0.01),
            ),
            right: float32.rounded(value: int.to_float(tier.quest_xp)),
          )
          |> float.truncate
      }
  }
}
