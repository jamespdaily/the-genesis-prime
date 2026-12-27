//// What a path's levels, missions and finished episodes give a character
//// (genesis_prime/character/path_reward), a pure rule over the client's own rows. Expected
//// values come from these places.
//// - `PathReward.pathRewardTypeEnum` (`0x140490ae0`): 0 a PathLevel row, 1 a mission, 2 an
////   episode, named by objectId.
//// - The rows: PathReward 32 (Soldier level 3, item 12886), 122 (Explorer level 3, item
////   12889), 374 and 375 (Soldier level 2, title 18 for Prerequisite 19 and 200 for 18), 398
////   and 399 (Explorer level 2, titles 39 and 212), 12 (mission 230, item 12078), 22 and 29
////   (mission 632, item 7394 for Prerequisite 9 and 7375 for 3), 322 (episode 9, item 15504).
//// - `PathLevel`: a path reaches level 2 at 30 experience and level 3 at 120.
//// - Prerequisite 18 is the Dominion's faction 166, 19 the Exile's 167, 3 class 1, 9 class 7.
//// - PathMission 35, 36 and 158 are the Exile missions of episode 9.

import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/character/path_reward.{type Due, Due, ItemReward}
import genesis_prime/character/quest/quest
import genesis_prime/data/table/id.{Item2Id, PathSettlerSheriffId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/path_reward as path_reward_table
import genesis_prime/data/table/path_settler_sheriff
import genesis_prime/platform/store/store.{
  type HeldPathMission, type PathExperience, HeldPathMission, HeldTitle,
  PathExperience,
}
import genesis_prime/shared/quest/prerequisite
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import support/achievement_support
import support/client_tables
import support/fixture_tables
import tools/owned_test
import unitest

const dominion = 166

const exile = 167

fn experience(soldier soldier: Int, explorer explorer: Int) -> PathExperience {
  PathExperience(soldier:, settler: 0, scientist: 0, explorer:)
}

fn done(missions: List(Int)) -> List(HeldPathMission) {
  list.map(missions, fn(mission) {
    HeldPathMission(
      path_mission_id: mission,
      completed: True,
      objective_word: 1,
      state_word: 0,
    )
  })
}

/// What an Exile whose prerequisites are Prerequisite 19 alone is owed.
fn due(
  experience experience: PathExperience,
  completed completed: List(Int),
  paid paid: List(Int),
  owned owned: List(Int),
) -> Due {
  path_reward.due(
    tables: fixture_tables.shared(),
    experience:,
    rows: done(completed),
    faction: exile,
    paid: set.from_list(paid),
    owned: list.map(owned, fn(title_id) {
      HeldTitle(title_id:, revoked: False, received_unix_seconds: 1)
    }),
    holds: fn(prerequisite) { prerequisite == 19 },
  )
}

fn nothing() -> Due {
  Due(titles: [], items: [])
}

pub fn a_level_mission_or_episode_owes_its_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let none = experience(soldier: 0, explorer: 0)
  list.each(
    [
      #(due(none, [], [], []), nothing(), "a new character is owed nothing"),
      #(
        due(experience(soldier: 120, explorer: 0), [], [], []),
        Due(titles: [18], items: [ItemReward(32, 12_886)]),
        "two levels at once: level 2's title and level 3's item",
      ),
      #(
        due(experience(soldier: 119, explorer: 0), [], [], []),
        Due(titles: [18], items: []),
        "one short of level 3",
      ),
      #(
        due(experience(soldier: 0, explorer: 120), [], [], []),
        Due(titles: [39], items: [ItemReward(122, 12_889)]),
        "another path's level pays its own rows",
      ),
      #(
        due(none, [230], [], []),
        Due(titles: [], items: [ItemReward(12, 12_078)]),
        "a mission row",
      ),
      #(due(none, [35, 36], [], []), nothing(), "an episode not yet done"),
      #(
        due(none, [35, 36, 158], [], []),
        Due(titles: [], items: [ItemReward(322, 15_504)]),
        "an episode's last mission",
      ),
      #(
        due(experience(soldier: 120, explorer: 0), [], [32], [18]),
        nothing(),
        "an item in the ledger and a title owned are not owed",
      ),
    ],
    fn(row) {
      let #(got, expected, because) = row
      assert got == expected as because
    },
  )
}

pub fn a_reward_follows_its_prerequisite_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let owed = fn(faction, class) {
    let asker = case faction {
      167 -> achievement_support.exile(level: 10)
      _ -> achievement_support.dominion(level: 10)
    }
    let asker =
      quest.Asker(
        ..asker,
        player: prerequisite.Player(..asker.player, class_id: class),
      )
    path_reward.due(
      tables:,
      experience: experience(soldier: 30, explorer: 0),
      rows: done([632]),
      faction:,
      paid: set.new(),
      owned: [],
      holds: fn(prerequisite_id) {
        quest.prerequisite_holds(tables:, prerequisite_id:, asker:) == Ok(Nil)
      },
    )
  }
  list.each(
    [
      #(
        owed(exile, 1),
        Due(titles: [18], items: [ItemReward(29, 7375)]),
        "an Exile Warrior: rows 19 and 3",
      ),
      #(
        owed(dominion, 7),
        Due(titles: [200], items: [ItemReward(22, 7394)]),
        "a Dominion Spellslinger: rows 18 and 9",
      ),
      #(owed(dominion, 2), Due(titles: [200], items: []), "neither class"),
    ],
    fn(row) {
      let #(got, expected, because) = row
      assert got == expected as because
    },
  )
}

pub fn a_titled_bounty_owes_its_title_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(sheriff) =
    path_settler_sheriff.get(tables:, id: PathSettlerSheriffId(9))
    as "the bounty of mission 2120"
  assert sheriff.character_title_id_reward == 119
  let none = experience(soldier: 0, explorer: 0)
  assert due(none, [2120], [], []) == Due(titles: [119], items: [])
    as "a completed bounty owes its sheriff row's title"
  assert due(none, [], [], []) == nothing() as "and not before"
  assert due(none, [2120], [], [119]) == nothing() as "and once"
}

pub fn every_reward_row_is_paid_or_named_a_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = path_reward_table.all(tables)
  assert list.length(rows) == 302 as "PathReward's rows"
  let count = fn(wanted: fn(path_reward.Payment) -> Bool) {
    list.count(rows, fn(row) { wanted(path_reward.payment(tables:, row:)) })
  }
  assert count(fn(payment) {
      case payment {
        path_reward.Pays(..) -> True
        _ -> False
      }
    })
    == 238
    as "rows that give an item or a title"
  assert count(fn(payment) { payment == path_reward.SpellOnly }) == 25
    as "rows that give a spell alone"
  assert count(fn(payment) { payment == path_reward.NamesNoRow }) == 25
    as "rows whose level, mission or episode the client's tables lack"
  assert count(fn(payment) { payment == path_reward.Empty }) == 9
    as "rows that give nothing"
  assert count(fn(payment) { payment == path_reward.ScanBotOnly }) == 4
    as "rows that give a scanbot profile alone"
  assert count(fn(payment) { payment == path_reward.QuestOnly }) == 1
    as "rows that give a quest alone"
}

pub fn every_reward_item_fits_an_empty_bag_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = path_reward_table.all(tables)
  let items =
    rows
    |> list.filter_map(fn(row) {
      case row.item2_id {
        0 -> Error(Nil)
        item -> Ok(item)
      }
    })
    |> list.unique
  assert list.length(items) == 194 as "the items PathReward names"
  let paid =
    rows
    |> list.filter_map(fn(row) {
      case path_reward.payment(tables:, row:) {
        path_reward.Pays(item: Ok(item), ..) -> Ok(item)
        _ -> Error(Nil)
      }
    })
    |> list.unique
  assert list.length(paid) == 177
    as "the items of the rows that are paid: the other 17 are named only by rows whose level, mission or episode the client's tables lack"
  let assert Ok(size) = inventory.size(items: [], tables:)
    as "a character with no bag has its satchel"
  list.each(items, fn(item) {
    assert result.is_ok(item2.get(tables:, id: Item2Id(item)))
      as { "an Item2 row: " <> int.to_string(item) }
    assert result.is_ok(item_placement.place(
      tables:,
      items: [],
      size:,
      item2_id: Item2Id(item),
      amount: 1,
      item_flags: 0,
      unix_ms: 0,
    ))
      as { "it places: " <> int.to_string(item) }
  })
}
