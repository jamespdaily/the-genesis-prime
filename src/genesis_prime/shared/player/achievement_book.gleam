//// The list of a character's achievement entries that a play sends the client (0x00AE).
////
//// The client sets each listed entry by id and only for an id that has an Achievement row
//// (SetAchievementEntry 0x140643f00, `opcode.0xae`), so a stored row whose id the table does
//// not hold is not sent. It does not read the entries' order; the server sends them in
//// ascending id order, which keeps the list the same from one login to the next.

import genesis_prime/data/gap
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/achievement_list.{
  type AchievementList, AchievementList,
}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/id.{AchievementId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldAchievement}
import gleam/int
import gleam/list
import gleam/result

/// The list a play sends for the entries the store holds: the ones the Achievement table
/// has a row for, in ascending id order.
pub fn list(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> AchievementList {
  let known =
    list.filter(held, fn(entry) {
      achievement.get(tables:, id: AchievementId(entry.achievement_id))
      |> result.is_ok
    })
  AchievementList(
    entries: list.sort(known, fn(a, b) {
      int.compare(a.achievement_id, b.achievement_id)
    })
    |> list.map(fn(entry) {
      AchievementEntry(
        achievement_id: entry.achievement_id,
        word_a: entry.word_a,
        word_b: entry.word_b,
        completed_filetime: entry.completed_filetime,
      )
    }),
  )
}

/// What the achievement list does not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Achievements",
      missing: "achievement progress: no rule earns or saves an entry, so every player's 0xAE list holds no entry",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "the 296 guild achievements (Achievement rows whose flags have the 4 bit set): no entry is held for them, since the client adds their points to the guild's and not the player's, and the server holds no guild's list",
    ),
  ]
}
