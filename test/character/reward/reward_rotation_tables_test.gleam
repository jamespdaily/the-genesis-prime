//// The client's own tables behind the rotation the server tells (`genesis_prime/character/reward/reward_rotation`).
//// Expected values come from the tables of the client's files.
//// - `Quest2Reward.quest2RewardTypeId.10.rotation`: a type 10 reward lists the essence of the
////   kind 2 entries of its zone's content, and the zone's content is the `WorldZone`
////   `rewardRotationContentId` of the quest's `Quest2.worldZoneId`.
//// - `RewardRotationContent`: the contents 41 to 44 are `contentTypeEnum` 2, the type the
////   client asks for the quest reward window.
//// - `RewardRotationEssence`: five rows for each of the currencies 15 to 18, all at level 50.
//// These tests read the client's table files and are skipped where they are not installed.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/quest/rotation_essence_reward
import genesis_prime/character/reward/reward_rotation
import genesis_prime/data/table/id.{Quest2Id, WorldZoneId}
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/reward_rotation_content
import genesis_prime/data/table/reward_rotation_essence
import genesis_prime/data/table/world_zone
import gleam/int
import gleam/list
import gleam/set
import support/client_tables
import tools/owned_test
import unitest

pub fn the_real_tables_serve_every_type_10_quest_through_a_type_2_content_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let type_2 =
    reward_rotation_content.all(tables)
    |> list.filter(fn(row) { row.content_type_enum == 2 })
    |> list.map(fn(row) { row.id })
  assert type_2 == [41, 42, 43, 44]
    as "the type 2 contents of the client's table are 41 to 44"
  let type_10 =
    quest2_reward.all(tables)
    |> list.filter(fn(row) {
      quest_reward_kind.of_row(row) == quest_reward_kind.RotationEssence
    })
  assert list.length(type_10) == 86 as "86 quest rewards are of type 10"
  list.each(type_10, fn(reward) {
    let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(reward.quest2_id))
      as "a type 10 reward belongs to a quest of the table"
    let assert Ok(zone) =
      world_zone.get(tables:, id: WorldZoneId(quest.world_zone_id))
      as "the quest's zone is a row of the table"
    assert list.contains(type_2, zone.reward_rotation_content_id)
      as {
        "quest "
        <> int.to_string(quest.id)
        <> " is read through content "
        <> int.to_string(zone.reward_rotation_content_id)
        <> ", which the type 2 answer does not list"
      }
  })
  let currencies =
    reward_rotation_essence.all(tables)
    |> list.map(fn(row) { row.account_currency_type_id })
    |> set.from_list
  assert set.to_list(currencies) |> list.sort(int.compare) == [15, 16, 17, 18]
    as "the essence rows hold the four currencies 15 to 18"
  // One day of each currency of the clock: each pick has a row the entries name.
  [4, 5, 6, 7]
  |> list.each(fn(clock_day) {
    let told_reset = clock_day * 86_400 + 36_000
    let entries =
      reward_rotation.entries(
        tables:,
        level: 50,
        told_reset:,
        ms_left: 86_400_000,
        content_type: 2,
      )
    assert list.length(entries) == 4
      as "each day of the clock gives the four entries of the type 2 contents"
    let assert Ok(currency) =
      rotation_essence_reward.picked(tables:, level: 50, reset_time: told_reset)
    let assert [first, ..] = entries
    let assert Ok(row) =
      reward_rotation_essence.get(
        tables:,
        id: id.RewardRotationEssenceId(first.row_id),
      )
      as "an entry names a RewardRotationEssence row"
    assert row.account_currency_type_id == currency
      as "the entry's row is of the day's currency"
  })
}
