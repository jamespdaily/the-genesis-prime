//// The list of a character's achievement entries that a play sends the client (0x00AE), and the
//// update a completion sends of the entries it changed (0x00AF).
////
//// The client sets each listed entry by id and only for an id that has an Achievement row
//// (SetAchievementEntry 0x140643f00, `opcode.0xae`), so a stored row whose id the table does
//// not hold is not sent. A row whose flags have bit 4 is a guild's achievement, whose points the
//// client adds to the guild's and not the player's (`Achievement.flags.4`), so it is not sent
//// either. The client does not read the entries' order; the server sends them in ascending id
//// order, which keeps the list the same from one login to the next.

import genesis_prime/data/gap
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/achievement_list.{
  type AchievementList, AchievementList,
}
import genesis_prime/data/message/achievement_update.{AchievementUpdate}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/table/achievement
import genesis_prime/data/table/id.{AchievementId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldAchievement}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// The list a play sends for the entries the store holds: the ones the Achievement table
/// has a row for that is not a guild's, in ascending id order.
pub fn list(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> AchievementList {
  let known =
    list.filter(held, fn(entry) {
      achievement.get(tables:, id: AchievementId(entry.achievement_id))
      |> result.map(fn(row) { int.bitwise_and(row.flags, guild_flag) == 0 })
      |> result.unwrap(False)
    })
  AchievementList(
    entries: list.sort(known, fn(a, b) {
      int.compare(a.achievement_id, b.achievement_id)
    })
    |> list.map(entry_of),
  )
}

/// The entries the client holds after the play's list, by Achievement id: the ones `list` sends.
pub fn view(
  tables _tables: table_store.Tables,
  held _held: List(HeldAchievement),
) -> Dict(Int, AchievementEntry) {
  dict.new()
}

/// The frames that tell the client the entries a completion changed (0x00AF, `opcode.0xaf`):
/// one frame holding each change with its whole new words and the remove bit 0, in the order
/// given, or none when nothing changed. The client raises AchievementGranted for a time that is
/// not 0 and adds the points again, so only an entry that changed is sent.
pub fn update_frames(changes changes: List(HeldAchievement)) -> List(Frame) {
  case changes {
    [] -> []
    _ -> [
      Frame(
        message_id: achievement_update.message_id,
        body: bit_stream.must(
          AchievementUpdate(remove: 0, entries: list.map(changes, entry_of)),
          achievement_update.encode,
        ),
      ),
    ]
  }
}

/// The entry of the message that carries a held achievement's whole words.
fn entry_of(entry: HeldAchievement) -> AchievementEntry {
  AchievementEntry(
    achievement_id: entry.achievement_id,
    word_a: entry.word_a,
    word_b: entry.word_b,
    completed_filetime: entry.completed_filetime,
  )
}

/// The Achievement flags bit of a guild's achievement (`Achievement.flags.4`).
const guild_flag = 4

/// What the achievement list does not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Achievements",
      missing: "achievement progress of every type but 6 (a checklist of quests): no rule earns or saves an entry, so a completed quest ticks only the type 6 rows that name it and every other row of a player's 0xAE list stays as the store holds it",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 6 progress of the quests a character completed before the earn rule: they are not backfilled, so a quest completed earlier ticks no slot",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 6 progress of the development command `!quest N done`: it saves the quest without the store's turn-in, so it ticks no slot (a quest the server completes ticks through the normal turn-in)",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "the prerequisite a type 6 slot names in its AchievementChecklist row: the rule holds the slot back until it holds, but no client reader of the column is found, so whether the client does the same is open",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "the 296 guild achievements (Achievement rows whose flags have the 4 bit set): the earn rule refuses them and the list leaves them out, since the client adds their points to the guild's and not the player's, and the server holds no guild's list",
    ),
  ]
}
