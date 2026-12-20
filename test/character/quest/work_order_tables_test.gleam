//// The Work Order join over the client's real tables and texts
//// (`genesis_prime/character/quest/work_order`). Expected values come from these places.
//// - `QuestObjective.type.31` is the only objective of 260 quests; the client has no picker.
//// - `QuestObjective.type.38.place_link`: a quest's row is a type 38 row of a schematic of the
////   tradeskill and tier of its TradeSkillXp reward's TradeskillTier whose name has the title's
////   kind word, and whose text links the place the quest's text links. The counts come from
////   the join run over `en-US.bin` and the tables: 238 quests take a row and 22 have none
////   (10245 and 10255 have no Genetic schematic at tier 6, 6292 to 6294 have no kind word in
////   the title's words, 14 have no TradeSkillXp reward, and 6252, 10081 and 10082 name no row
////   in any table). Rows 11440, 19949, 20134, 20152 and 20484 are left out of every set: their
////   text links another schematic than the one their data counts.
//// - The rows of quests 10148, 10289, 10326 and 10225 are the sets the join gives the client's
////   own tables, worked by hand from the rows' text links.

import genesis_prime/character/quest/work_order
import genesis_prime/data/client_folder
import genesis_prime/data/language_file
import genesis_prime/data/table/id.{
  QuestObjectiveId, TradeskillSchematic2Id, TradeskillTierId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import support/client_tables
import support/work_order_support as scenario
import tools/owned_test
import unitest

const kind_words = [
  "Training", "Prototype", "Capstone", "Complex", "Datascape", "Genetic",
]

/// The quests that have a type 31 objective, in id order.
fn slot_quests(tables tables: table_store.Tables) -> List(Int) {
  quest2.all(tables)
  |> list.filter(fn(quest) {
    quest_row.objective_ids(quest:)
    |> list.any(fn(objective_id) {
      case quest_objective.get(tables:, id: QuestObjectiveId(objective_id)) {
        Ok(row) -> row.type_ == 31
        Error(Nil) -> False
      }
    })
  })
  |> list.map(fn(quest) { quest.id })
}

fn text_of(
  file file: language_file.LanguageFile,
  text_id text_id: Int,
) -> String {
  let assert Ok(Some(text)) = language_file.text(file:, text_id:)
    as { "the client's text " <> int.to_string(text_id) <> " exists" }
  text
}

fn texts() -> language_file.LanguageFile {
  let assert Ok(file) =
    language_file.read_file(file: client_folder.language_path())
    as "en-US.bin is in the client's files folder"
  file
}

/// The schematic the row's text links (`<text Link="Schematic:N">`).
fn linked_schematic(
  file file: language_file.LanguageFile,
  row row: quest_objective.QuestObjective,
) -> Int {
  let text = text_of(file:, text_id: row.localized_text_id_full)
  let assert [_, after] = string.split(text, "Link=\"Schematic:")
    as { "row " <> int.to_string(row.id) <> "'s text links one schematic" }
  let assert Ok(schematic_id) =
    string.split(after, "\"")
    |> list.first
    |> result.try(int.parse)
  schematic_id
}

pub fn quests_10302_and_10332_pick_a_row_whose_text_links_the_schematic_its_data_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let file = texts()
  list.each([10_302, 10_332], fn(quest_id) {
    let assert Ok(row_id) = work_order.row(tables:, quest_id:)
    let assert Ok(row) =
      quest_objective.get(tables:, id: QuestObjectiveId(row_id))
    assert linked_schematic(file:, row:) == row.data
      as {
        "quest "
        <> int.to_string(quest_id)
        <> " picks row "
        <> int.to_string(row_id)
        <> ", whose text names another schematic than the one its data counts"
      }
  })
}

pub fn every_picked_row_links_the_schematic_its_data_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let file = texts()
  let unlinked =
    list.filter(slot_quests(tables:), fn(quest_id) {
      case work_order.row(tables:, quest_id:) {
        Error(Nil) -> False
        Ok(row_id) -> {
          let assert Ok(row) =
            quest_objective.get(tables:, id: QuestObjectiveId(row_id))
          linked_schematic(file:, row:) != row.data
        }
      }
    })
  assert unlinked == []
    as "the quests whose picked row names a schematic its data does not count"
}

pub fn every_slot_quest_picks_a_row_or_is_in_the_refused_list_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let slots = slot_quests(tables:)
  assert list.length(slots) == 260
    as "260 quests have a type 31 objective (QuestObjective, 260 quests of Quest2)"
  let picked =
    list.filter(slots, fn(quest_id) {
      work_order.row(tables:, quest_id:) != Error(Nil)
    })
  assert list.length(picked) == 238 as "238 quests take a row"
  assert work_order.refused(tables:) == scenario.refused_quests
    as "the 22 other quests are the refused list, in id order"
  assert list.sort(list.append(picked, scenario.refused_quests), int.compare)
    == slots
    as "each slot quest is picked or refused, none both"
}

pub fn quest_10148_picks_one_of_rows_19393_to_19398_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(row) = work_order.row(tables:, quest_id: 10_148)
  assert list.contains([19_393, 19_394, 19_395, 19_396, 19_397, 19_398], row)
    as "the quest and these rows link Touchdown Site Bravo"
  assert row == 19_393 as "the pick is the lowest id of the six"
}

pub fn quests_with_5_7_and_12_rows_pick_a_row_of_their_set_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let cases = [
    #(10_289, [20_130, 20_131, 20_132, 20_133, 20_135]),
    #(10_326, [19_938, 19_939, 19_940, 19_941, 19_942, 19_943]),
    #(10_225, [
      20_590, 20_591, 20_592, 20_593, 20_594, 20_595, 20_710, 20_711, 20_712,
      20_713, 20_714, 20_715,
    ]),
  ]
  list.each(cases, fn(entry) {
    let #(quest_id, rows) = entry
    let assert Ok(row) = work_order.row(tables:, quest_id:)
    assert list.contains(rows, row) as { "quest " <> int.to_string(quest_id) }
    assert Ok(row) == list.first(rows) as "the pick is the lowest id of the set"
  })
}

pub fn the_picked_row_matches_the_tier_tradeskill_and_the_kind_word_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let file = texts()
  let rewards = quest2_reward.all(tables)
  let checked =
    list.count(slot_quests(tables:), fn(quest_id) {
      case work_order.row(tables:, quest_id:) {
        Error(Nil) -> False
        Ok(row_id) -> {
          let name = "quest " <> int.to_string(quest_id)
          let assert Ok(row) =
            quest_objective.get(tables:, id: QuestObjectiveId(row_id))
            as { name <> " picks a QuestObjective row" }
          assert row.type_ == 38 as { name <> ": the row is a type 38 row" }
          let assert Ok(schematic) =
            tradeskill_schematic2.get(
              tables:,
              id: TradeskillSchematic2Id(row.data),
            )
            as { name <> ": the row's data is a schematic" }
          let assert [reward] =
            list.filter(rewards, fn(reward) {
              reward.quest2_id == quest_id && reward.quest2_reward_type_id == 4
            })
            as { name <> " has one TradeSkillXp reward" }
          let assert Ok(tier) =
            tradeskill_tier.get(tables:, id: TradeskillTierId(reward.object_id))
            as { name <> ": the reward names a TradeskillTier row" }
          assert schematic.trade_skill_id == tier.trade_skill_id
            as { name <> ": the schematic is of the reward's tradeskill" }
          assert schematic.tier == tier.tier
            as { name <> ": the schematic is of the reward's tier" }
          let assert Ok(quest) = quest2.get(tables:, id: id.Quest2Id(quest_id))
          let title = text_of(file:, text_id: quest.localized_text_id_title)
          let schematic_name =
            text_of(file:, text_id: schematic.localized_text_id_name)
          assert list.any(kind_words, fn(word) {
            string.contains(title, word)
            && string.contains(schematic_name, word)
          })
            as {
              name <> ": the title and the schematic's name share a kind word"
            }
          True
        }
      }
    })
  assert checked == 238 as "each of the 238 picked rows was checked"
}
