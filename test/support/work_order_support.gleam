//// What the Work Order tests share: the fixture's quest 2417 made a Work Order quest, the rows
//// its join reads and the client texts they are joined by.
////
//// The fixture holds no type 38 row, no text file and a quest whose slot is empty, so the
//// scenario edits rows and gives the join its texts (`derivation.all_reading`):
//// - Quest 2417 (flags 8, started from Item2 4861) takes QuestObjective 9461, the type 31 slot,
////   and two rewards: Quest2Reward 992001, a TradeSkillXp reward of TradeskillTier 9 (tradeskill
////   12, tier 1), and 992002, the Vouchers (currency 4) of 10.
//// - Its title says "Training" and its text links Location 40832.
//// - Schematics 990001 and 990005 are of tradeskill 12, tier 1 and named "Training"; 990002 is
////   named "Prototype", 990003 is of tradeskill 14 and 990004 of tier 2.
//// - Type 38 rows 991002 (schematic 990001) and 991003 (schematic 990005) link Location 40832
////   and are the join's rows; 991001 links another place, 991005 to 991007 take the schematics
////   of the wrong kind, tradeskill and tier, and 991008 is a type 33 row.

import genesis_prime/character/quest/quest.{type Asker, type Taken}
import genesis_prime/character/quest/work_order
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/quest_retry.{QuestRetry}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/root/table_loader/derivation
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/set.{type Set}
import support/character_intent_support
import support/facts_support
import support/fixture_tables
import support/planted_table.{type Cell, Integer}
import support/quest_request_support
import support/quest_support
import support/vendor_support

/// The Work Order quest of the scenario.
pub const quest_id = 2417

/// The type 38 row the join gives it: the lowest id of the rows that match.
pub const picked_row = 991_002

/// The type 38 row of the other schematic that matches.
pub const other_matching_row = 991_003

/// The Item2 the picked row's schematic outputs, and the count its row asks for.
pub const picked_item = 21_484

pub const picked_count = 6

/// The place the quest's text and the matching rows link.
pub const place = 40_832

/// The slot quests of the client's tables that the join gives no row, in id order: 10245 and
/// 10255 (no Genetic schematic at tier 6), 6292 to 6294 (no kind word in the title), the 14
/// with no TradeSkillXp reward, and 6252, 10081 and 10082 (no table names their row).
pub const refused_quests = [
  6216, 6217, 6218, 6252, 6292, 6293, 6294, 6383, 7236, 7237, 7238, 7270, 7292,
  7293, 7294, 8426, 8427, 9224, 10_081, 10_082, 10_245, 10_255,
]

/// The ids the scenario adds.
pub const rows_not_matching = [991_001, 991_005, 991_006, 991_007, 991_008]

pub const quest_title_text = 63_825

pub const quest_text = 63_981

/// The texts of the scenario by id.
pub fn texts() -> Dict(Int, String) {
  dict.from_list([
    #(quest_title_text, "Work Order: Novice Training Armor"),
    #(quest_text, "Bring it to " <> linked(place:)),
    #(880_001, "Novice Training Hauberk"),
    #(880_002, "Novice Prototype Hauberk"),
    #(880_003, "Novice Training Robe"),
    #(880_004, "Apprentice Training Hauberk"),
    #(880_005, "Novice Training Helm"),
    #(
      881_001,
      "Obtain "
        <> schematic_linked(schematic: 990_001, name: "it")
        <> " for "
        <> linked(place: 99_999),
    ),
    #(
      881_002,
      "Obtain "
        <> schematic_linked(schematic: 990_001, name: "a hauberk")
        <> " for "
        <> linked(place:),
    ),
    #(
      881_003,
      "Obtain "
        <> schematic_linked(schematic: 990_005, name: "a helm")
        <> " for "
        <> linked(place:),
    ),
    #(
      881_005,
      "Obtain "
        <> schematic_linked(schematic: 990_002, name: "a prototype")
        <> " for "
        <> linked(place:),
    ),
    #(
      881_006,
      "Obtain "
        <> schematic_linked(schematic: 990_003, name: "a robe")
        <> " for "
        <> linked(place:),
    ),
    #(
      881_007,
      "Obtain "
        <> schematic_linked(schematic: 990_004, name: "an apprentice hauberk")
        <> " for "
        <> linked(place:),
    ),
    #(
      881_008,
      "Obtain "
        <> schematic_linked(schematic: 990_001, name: "a hauberk")
        <> " for "
        <> linked(place:),
    ),
  ])
}

/// A place link as the client's texts carry it.
pub fn linked(place place: Int) -> String {
  "<text Link=\"Location:" <> int.to_string(place) <> "\">the Hold</text>"
}

/// A schematic link as the client's row texts carry it.
pub fn schematic_linked(schematic schematic: Int, name name: String) -> String {
  "<text Link=\"Schematic:"
  <> int.to_string(schematic)
  <> "\">"
  <> name
  <> "</text>"
}

/// The client's texts as the map holds them: the texts of the ids asked for.
pub fn reading(from map: Dict(Int, String)) -> work_order.Texts {
  fn(ids) { Ok(dict.take(map, ids)) }
}

fn rows_added(
  rows rows: fixture_tables.Rows,
  table table: String,
  copy_of copy_of: Int,
  id id: Int,
  with changes: List(#(String, Cell)),
) -> fixture_tables.Rows {
  case fixture_tables.add(rows:, table:, copy_of:, id:, with: changes) {
    Ok(added) -> added
    Error(refusal) -> panic as fixture_tables.describe(refusal)
  }
}

fn rows_changed(
  rows rows: fixture_tables.Rows,
  table table: String,
  id id: Int,
  with changes: List(#(String, Cell)),
) -> fixture_tables.Rows {
  case fixture_tables.change(rows:, table:, id:, with: changes) {
    Ok(changed) -> changed
    Error(refusal) -> panic as fixture_tables.describe(refusal)
  }
}

fn schematic(
  rows rows: fixture_tables.Rows,
  id id: Int,
  name name: Int,
  tradeskill tradeskill: Int,
  tier tier: Int,
  output output: Int,
) -> fixture_tables.Rows {
  rows_added(rows:, table: "TradeskillSchematic2", copy_of: 374, id:, with: [
    #("localizedTextIdName", Integer(name)),
    #("tradeSkillId", Integer(tradeskill)),
    #("tier", Integer(tier)),
    #("item2IdOutput", Integer(output)),
  ])
}

fn objective_row(
  rows rows: fixture_tables.Rows,
  id id: Int,
  type_number type_number: Int,
  schematic schematic: Int,
  text text: Int,
) -> fixture_tables.Rows {
  rows_added(rows:, table: "QuestObjective", copy_of: 13_485, id:, with: [
    #("type", Integer(type_number)),
    #("data", Integer(schematic)),
    #("count", Integer(picked_count)),
    #("localizedTextIdFull", Integer(text)),
  ])
}

/// The fixture's rows with the scenario's rows added and edited.
pub fn rows() -> fixture_tables.Rows {
  let rows =
    rows_changed(
      rows: fixture_tables.rows(),
      table: "Quest2",
      id: quest_id,
      with: [#("objective0", Integer(quest_support.placeholder_objective))],
    )
  let rows =
    rows_added(rows:, table: "Quest2Reward", copy_of: 4138, id: 992_001, with: [
      #("quest2Id", Integer(quest_id)),
      #("quest2RewardTypeId", Integer(4)),
      #("objectId", Integer(9)),
      #("objectAmount", Integer(100)),
    ])
  let rows =
    rows_added(rows:, table: "Quest2Reward", copy_of: 4544, id: 992_002, with: [
      #("quest2Id", Integer(quest_id)),
      #("quest2RewardTypeId", Integer(3)),
      #("objectId", Integer(4)),
      #("objectAmount", Integer(10)),
    ])
  let rows =
    schematic(
      rows:,
      id: 990_001,
      name: 880_001,
      tradeskill: 12,
      tier: 1,
      output: picked_item,
    )
  let rows =
    schematic(
      rows:,
      id: 990_002,
      name: 880_002,
      tradeskill: 12,
      tier: 1,
      output: picked_item,
    )
  let rows =
    schematic(
      rows:,
      id: 990_003,
      name: 880_003,
      tradeskill: 14,
      tier: 1,
      output: picked_item,
    )
  let rows =
    schematic(
      rows:,
      id: 990_004,
      name: 880_004,
      tradeskill: 12,
      tier: 2,
      output: picked_item,
    )
  let rows =
    schematic(
      rows:,
      id: 990_005,
      name: 880_005,
      tradeskill: 12,
      tier: 1,
      output: 14_700,
    )
  // The row of the second matching schematic is added first, so the pick is not the row the
  // table lists first.
  let rows =
    objective_row(
      rows:,
      id: other_matching_row,
      type_number: 38,
      schematic: 990_005,
      text: 881_003,
    )
  let rows =
    objective_row(
      rows:,
      id: picked_row,
      type_number: 38,
      schematic: 990_001,
      text: 881_002,
    )
  let rows =
    objective_row(
      rows:,
      id: 991_001,
      type_number: 38,
      schematic: 990_001,
      text: 881_001,
    )
  let rows =
    objective_row(
      rows:,
      id: 991_005,
      type_number: 38,
      schematic: 990_002,
      text: 881_005,
    )
  let rows =
    objective_row(
      rows:,
      id: 991_006,
      type_number: 38,
      schematic: 990_003,
      text: 881_006,
    )
  let rows =
    objective_row(
      rows:,
      id: 991_007,
      type_number: 38,
      schematic: 990_004,
      text: 881_007,
    )
  objective_row(
    rows:,
    id: 991_008,
    type_number: 33,
    schematic: 990_001,
    text: 881_008,
  )
}

/// Runs the body on the scenario's tables, with these edits applied to its rows (a table, a
/// row id and the cells to replace), joined by these texts.
pub fn on_scenario(
  texts texts: Dict(Int, String),
  edits edits: List(#(String, Int, List(#(String, Cell)))),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let rows =
    list.fold(edits, rows(), fn(rows, edit) {
      rows_changed(rows:, table: edit.0, id: edit.1, with: edit.2)
    })
  fixture_tables.on_rows_deriving(
    rows:,
    reaching: [],
    derivations: derivation.all_reading(texts: reading(from: texts)),
    body:,
  )
}

/// The same with no edit and the scenario's own texts.
pub fn on_tables(body body: fn(table_store.Tables) -> a) -> a {
  on_scenario(texts: texts(), edits: [], body:)
}

/// The item Item2 4861 in the bag, which starts quest 2417.
pub fn starting_item() -> HeldItem {
  vendor_support.in_bag(guid: 4861, item2_id: 4861, index: 0, count: 1)
}

/// The player holding the quest start item and a log of these rows.
pub fn asker(log log: List(store.QuestRow)) -> Asker {
  quest_support.with_items(quest_request_support.asker(log:), items: [
    starting_item(),
  ])
}

/// The accept of the scenario's quest from the item, with these log keys already met.
pub fn accepted(
  tables tables: table_store.Tables,
  asker asker: Asker,
  logged logged: Set(String),
) -> Taken {
  quest.take(
    asked: character_intent_support.quest(
      message_id: quest_accept.message_id,
      body: quest_request_support.accept_body(
        location: 1,
        bag_index: 0,
        quest_id:,
      ),
    ),
    asker:,
    standing: quest_request_support.standing(),
    facts: facts_support.none(),
    tables:,
    now_ms: 0,
    logged:,
  )
}

/// The retry of the scenario's quest by a player who holds it Botched.
pub fn retried(tables tables: table_store.Tables, asker asker: Asker) -> Taken {
  let assert Ok(body) = quest_retry.encode(QuestRetry(quest_id:))
    as "the request fits its fields"
  quest.take(
    asked: character_intent_support.quest(
      message_id: quest_retry.message_id,
      body:,
    ),
    asker:,
    standing: quest_request_support.standing(),
    facts: facts_support.none(),
    tables:,
    now_ms: 0,
    logged: set.new(),
  )
}
