//// The day's rotation essence the client lists in a quest's reward window (message 0x07CA).
////
//// ```text
//// the client asks (0x07CC) ─▶ content type 2 and a pool open to the level ─▶ one entry for each content row of type 2
//// an entry: the told reset as its id, the content, the days to the next reset, kind 2,
////           the lowest RewardRotationEssence row of the day's currency
//// ```
////
//// - The client turns a type 10 reward into one account currency entry for each kind 2 entry
////   of its zone's content that has not expired (`0x140638ad0`, `opcode.0x7ca`), so the
////   rotation holds only the essence the grant pays: the day's pick of
////   `rotation_essence_reward.picked`, which the window and the grant read alike.
//// - The client reads the `accountCurrencyTypeId` of the row an entry names
////   (`opcode.0x7ca.row_id`), so the lowest row of the picked currency serves.
//// - Every RewardRotationContent row of `contentTypeEnum` 2 gets an entry, because the zones
////   of the quests of type 10 name contents 41 to 44 and the client's own request is for the
////   type, not a content.
//// - Server choices, marked as guesses (no retail 0x07CA was recorded): the entry id is the
////   Unix second of the reset the server told the client, shared by the entries, so a new day
////   brings a new id (`opcode.0x7ca.entry_id`); the days are the time left to the next reset.
//// - Other content types and a level with no essence pool get no frame.

import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/quest/rotation_essence_reward
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/reward_rotation
import genesis_prime/data/message/reward_rotation_entry.{
  type RewardRotationEntry, RewardRotationEntry,
}
import genesis_prime/data/table/id.{AccountCurrencyTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/reward_rotation_content
import genesis_prime/data/table/reward_rotation_essence
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/int
import gleam/list
import gleam/result

/// The `contentTypeEnum` the quest reward window asks for.
pub const quest_reward_content_type = 2

/// What a RewardRotationContent row's `contentTypeEnum` names, for the one type the server lists.
type ContentKind {
  QuestRewardContent
  OtherContent(number: Int)
}

fn content_kind(number: Int) -> ContentKind {
  case number {
    2 -> QuestRewardContent
    other -> OtherContent(number: other)
  }
}

/// The list kind of an entry that names a RewardRotationEssence row.
const essence_kind = 2

/// The milliseconds of a day, the unit of the entries' days.
const day_ms = 86_400_000.0

/// The key of the content rows of type 2.
const contents_key: table_store.DerivedKey(List(Int)) =
  table_store.DerivedKey("RotationContents")

/// The ids of the RewardRotationContent rows of `contentTypeEnum` 2, in id order. A load
/// without one fails, naming the table: no entry could be listed.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: contents_key, build: fn(tables) {
    case
      reward_rotation_content.all(tables)
      |> list.filter(fn(row) {
        content_kind(row.content_type_enum) == QuestRewardContent
      })
      |> list.map(fn(row) { row.id })
    {
      [] ->
        Error(
          "the table RewardRotationContent holds no row of contentTypeEnum "
          <> int.to_string(quest_reward_content_type)
          <> ", the type the quest reward window asks for",
        )
      ids -> Ok(ids)
    }
  })
}

/// The entries the client is told for a request of `content_type` by a character of `level`:
/// one for each content of type 2 while the pool of the level holds an essence, the reset the
/// server told the client is not 0 (`told_reset`, Unix seconds) and time is left to the next
/// reset (`ms_left`); none otherwise.
pub fn entries(
  tables tables: table_store.Tables,
  level level: Int,
  told_reset told_reset: Int,
  ms_left ms_left: Int,
  content_type content_type: Int,
) -> List(RewardRotationEntry) {
  case
    content_type == quest_reward_content_type && told_reset > 0 && ms_left > 0
  {
    False -> []
    True ->
      case row_of_the_day(tables:, level:, told_reset:) {
        Error(Nil) -> []
        Ok(row_id) -> {
          let days =
            float32.to_bits(value: float32.quotient(
              left: int.to_float(ms_left),
              right: day_ms,
            ))
          table_store.derived(tables:, key: contents_key)
          |> list.map(fn(content_id) {
            RewardRotationEntry(
              entry_id: told_reset,
              content_id:,
              days:,
              kind: essence_kind,
              row_id:,
            )
          })
        }
      }
  }
}

/// The lowest RewardRotationEssence row of the currency the day's reset picks at `level`.
fn row_of_the_day(
  tables tables: table_store.Tables,
  level level: Int,
  told_reset told_reset: Int,
) -> Result(Int, Nil) {
  use currency <- result.try(rotation_essence_reward.picked(
    tables:,
    level:,
    reset_time: told_reset,
  ))
  reward_rotation_essence.all(tables)
  |> list.filter(fn(row) {
    reward_rotation_essence.account_currency_type_id(row)
    == AccountCurrencyTypeId(currency)
  })
  |> list.map(fn(row) { row.id })
  |> list.sort(int.compare)
  |> list.first
}

/// The frames that carry `entries`: one 0x07CA, or none when there are no entries.
pub fn frames(
  tables tables: table_store.Tables,
  level level: Int,
  told_reset told_reset: Int,
  ms_left ms_left: Int,
  content_type content_type: Int,
) -> List(Frame) {
  case entries(tables:, level:, told_reset:, ms_left:, content_type:) {
    [] -> []
    found -> [
      Frame(
        message_id: reward_rotation.message_id,
        body: bit_stream.must(
          reward_rotation.RewardRotation(entries: found),
          reward_rotation.encode,
        ),
      ),
    ]
  }
}

/// The frames for a request of `content_type` by a character of `level` at `at_ms` (Unix
/// milliseconds): `frames` with the reset the quest log was told and the time left to the end of
/// that told period, so a frame built after the period ended has none left and sends nothing (the
/// reset timer's frame tells the new day), not the time left to the clock's next reset.
pub fn frames_at(
  tables tables: table_store.Tables,
  numbers numbers: GameNumbers,
  quests quests: QuestLog,
  level level: Int,
  at_ms at_ms: Int,
  content_type content_type: Int,
) -> List(Frame) {
  let told_reset = quest_log.told_reset(log: quests)
  let period_end_ms =
    told_reset * 1000 + quest_log.until_next(numbers:, at_ms: told_reset * 1000)
  frames(
    tables:,
    level:,
    told_reset:,
    ms_left: period_end_ms - at_ms,
    content_type:,
  )
}

/// The frames a rise from `from_level` to `to_level` sends: the quest reward window's rotation
/// when the rise first opens the essence pool (the grant pays at once, so the client is told),
/// and none for a rise that finds the pool already open or still empty.
pub fn rise_frames(
  tables tables: table_store.Tables,
  numbers numbers: GameNumbers,
  quests quests: QuestLog,
  from_level from_level: Int,
  to_level to_level: Int,
  at_ms at_ms: Int,
) -> List(Frame) {
  case rotation_essence_reward.pool(tables:, level: from_level) {
    Ok(_) -> []
    Error(Nil) ->
      frames_at(
        tables:,
        numbers:,
        quests:,
        level: to_level,
        at_ms:,
        content_type: quest_reward_content_type,
      )
  }
}

/// What the server does not do that the client does, or that the client's code does not show,
/// for the rotation.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Reward rotation",
      missing: "the per-quest list of the client (messages 0x7c8, 0x7cb, 0x7c9, 0x7c7): the server sends none, and the client then lists every essence of the rotation it is told for a quest, which is the one the grant pays",
    ),
    gap.Entry(
      area: "Reward rotation",
      missing: "entries of list kind 1 (items): the server tells essence only, so the reward window lists no item of the rotation",
    ),
    gap.Entry(
      area: "Reward rotation",
      missing: "entries of list kind 3 (a multiplier on the essence rewards of one content): the server sends none, so every essence line the client shows is at its multiplier of 1.0, the amount the grant pays",
    ),
    gap.Entry(
      area: "Reward rotation",
      missing: "an answer to a request of content type 0, 1 or 3 to 6, or of type 2 below the level that opens the essence pool: the server sends no frame, so the MatchMaker window lists no rotation",
    ),
    gap.Entry(
      area: "Reward rotation",
      missing: "the level the pool is read at: the frame reads the character's level when it is sent, the grant reads it after the quest's own experience, so a quest that raises the level to 50 pays the day's essence for a window that listed none until the level message",
    ),
    gap.Entry(
      area: "Reward rotation",
      missing: "no retail 0x07CA recording was checked: the entry id, the days and the day's pick are the server's own choices",
    ),
  ]
}
