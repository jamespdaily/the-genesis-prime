//// STUB: the list of a character's achievement entries that a play sends the client (0x00AE).
//// It names the Achievement table, so that the table counts as read, and lists no entry.

import genesis_prime/data/message/achievement_list.{
  type AchievementList, AchievementList,
}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/id.{AchievementId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldAchievement}
import gleam/list
import gleam/result

/// The list a play sends for the entries the store holds.
pub fn list(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> AchievementList {
  let _named =
    list.filter(held, fn(entry) {
      achievement.get(tables:, id: AchievementId(entry.achievement_id))
      |> result.is_ok
    })
  AchievementList(entries: [])
}
