//// What the tests of the retail drop and vendor records share: lines of Jabbithole's
//// `npcs.jsonl` as the file writes them (one page to a line, its Drops tab one table to each
//// game version and each row's "Drop chance" a text with the share, the drops and the kills,
//// and its Sells tab or the older "Sells items" one), and the planted places, creatures and spawns the join reads.

import genesis_prime/data/kind/creation_type
import genesis_prime/data/table/creature2_difficulty
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import gleam/string
import support/character_tables
import support/content_support
import tools/retail_creature_drops
import tools/retail_creature_vendor
import tools/retail_zone_match

/// One row of a Drops table: the item, the text of its "Drop chance" and the drops and
/// kills that cell carries as fields.
pub type Drop {
  Drop(item: Int, text: String, drops: Int, kills: Int)
}

/// One table of a Drops tab: the version it is labelled with (none: no label) and its rows.
pub type Table {
  Table(version: Option(String), rows: List(Drop))
}

/// What a Sells row's "Cost" cell holds: copper, a text such as another currency's, or an
/// item given in barter.
pub type Cost {
  Coin(copper: Int)
  Written(text: String)
  Barter(item: Int)
}

/// One row of a Sells tab.
pub type Sold {
  Sold(item: Int, cost: Cost)
}

/// A page of the file. `drops` is `None` for a page with no Drops tab; `abilities` is
/// `True` for a page with an Abilities tab holding one spell; a page with no `sells` row has
/// no Sells tab, and one with no `sells_items` row none of the older "Sells items" tab, whose
/// cost column is "Price".
pub type Page {
  Page(
    zone: Int,
    name: String,
    url: String,
    captured: String,
    variant: Option(String),
    rank: Option(String),
    eliteness: Option(String),
    drops: Option(List(Table)),
    abilities: Bool,
    sells: List(Sold),
    sells_items: List(Sold),
  )
}

/// A plain page of zone 15 with no tab, to change with record update.
pub fn page(name name: String) -> Page {
  Page(
    zone: 15,
    name:,
    url: "http://www.jabbithole.com/npcs/"
      <> string.lowercase(string.replace(name, " ", "-"))
      <> "-15",
    captured: "20170902095552",
    variant: None,
    rank: Some("Challenger"),
    eliteness: Some("Solo"),
    drops: None,
    abilities: False,
    sells: [],
    sells_items: [],
  )
}

/// A row whose text shows its share to two decimals; the kills the tests use here
/// (10, 20, 50, 100) make the share exact, so no rounding rule is in play.
pub fn drop(item item: Int, drops drops: Int, kills kills: Int) -> Drop {
  let hundredths = drops * 10_000 / kills
  let whole = int.to_string(hundredths / 100)
  let fraction = int.to_string(hundredths % 100) |> string.pad_start(2, "0")
  Drop(
    item:,
    text: whole
      <> "."
      <> fraction
      <> "% ("
      <> int.to_string(drops)
      <> "/"
      <> int.to_string(kills)
      <> ")",
    drops:,
    kills:,
  )
}

/// A table with a version label.
pub fn table(version version: String, rows rows: List(Drop)) -> Table {
  Table(version: Some(version), rows:)
}

fn row_json(drop: Drop) -> Json {
  json.object([
    #(
      "Name",
      json.object([
        #("name", json.string("an item")),
        #("section", json.string("items")),
        #("id", json.int(drop.item)),
      ]),
    ),
    #("Family", json.string("Miscellaneous")),
    #(
      "Drop chance",
      json.object([
        #("text", json.string(drop.text)),
        #("percent", json.float(0.0)),
        #("drops", json.int(drop.drops)),
        #("kills", json.int(drop.kills)),
      ]),
    ),
  ])
}

fn table_json(table: Table) -> Json {
  json.object(
    list.flatten([
      [
        #("columns", json.array(["Name", "Drop chance"], json.string)),
        #("rows", json.array(table.rows, row_json)),
      ],
      case table.version {
        Some(version) -> [#("version", json.string(version))]
        None -> []
      },
    ]),
  )
}

fn sold_json(sold: Sold, cost_column cost_column: String) -> Json {
  json.object([
    #(
      "Name",
      json.object([
        #("name", json.string("an item")),
        #("section", json.string("items")),
        #("id", json.int(sold.item)),
      ]),
    ),
    #("Family", json.string("Miscellaneous")),
    #(cost_column, case sold.cost {
      Coin(copper:) ->
        json.object([
          #("text", json.string("1c")),
          #("copper", json.int(copper)),
        ])
      Written(text:) -> json.string(text)
      Barter(item:) ->
        json.object([
          #("name", json.string("a fragment")),
          #("section", json.string("items")),
          #("id", json.int(item)),
        ])
    }),
  ])
}

/// One spawn row of a fighting unit type in world 1.
pub fn spawn(
  creature_id creature_id: Int,
  area area: Int,
) -> retail_creature_drops.Spawned {
  retail_creature_drops.Spawned(
    entity_type: 0,
    creature_id:,
    world_id: 1,
    area_id: area,
    spawns: 1,
  )
}

/// The page as one line of the file.
pub fn line(page: Page) -> String {
  let ability =
    json.object([
      #("columns", json.array(["Name", "Tier"], json.string)),
      #(
        "rows",
        json.array([Nil], fn(_) {
          json.object([
            #("Name", json.object([#("id", json.int(33_251))])),
            #("Tier", json.string("1")),
          ])
        }),
      ),
    ])
  let info =
    list.flatten([
      case page.rank {
        Some(rank) -> [#("Rank", json.string(rank))]
        None -> []
      },
      case page.eliteness {
        Some(eliteness) -> [#("Eliteness", json.string(eliteness))]
        None -> []
      },
    ])
  let tabs =
    list.flatten([
      case page.drops {
        Some(tables) -> [#("Drops", json.array(tables, table_json))]
        None -> []
      },
      case page.abilities {
        True -> [#("Abilities", json.array([ability], fn(table) { table }))]
        False -> []
      },
      case page.sells {
        [] -> []
        rows -> [
          #(
            "Sells",
            json.array([rows], fn(rows) {
              json.object([
                #("columns", json.array(["Name", "Cost"], json.string)),
                #("rows", json.array(rows, sold_json(_, cost_column: "Cost"))),
                #("version", json.string("launch")),
              ])
            }),
          ),
        ]
      },
      case page.sells_items {
        [] -> []
        rows -> [
          #(
            "Sells items",
            json.array([rows], fn(rows) {
              json.object([
                #("columns", json.array(["Name", "Price"], json.string)),
                #("rows", json.array(rows, sold_json(_, cost_column: "Price"))),
              ])
            }),
          ),
        ]
      },
    ])
  json.object([
    #("section", json.string("npcs")),
    #("zone", json.int(page.zone)),
    #("variant", json.nullable(page.variant, json.string)),
    #("name", json.string(page.name)),
    #("captured", json.string(page.captured)),
    #("url", json.string(page.url)),
    #("info", json.object(info)),
    #("tabs", json.object(tabs)),
  ])
  |> json.to_string
}

/// The pages as the text of a file, one line each.
pub fn file(pages pages: List(Page)) -> String {
  string.join(list.map(pages, line), "\n") <> "\n"
}

// ---------------------------------------------------------------- the planted places

/// The planted places: MapZone 15 is WorldZone 10 in world 1, MapZone 16 is WorldZone 20
/// in world 1 and MapZone 17 is WorldZone 30 in world 2. MapZones 18 and 19 have no WorldZone:
/// both are in world 1, and 19 is the one MapZone of world 3. Area 100 is inside WorldZone 10, area 200 inside 20, area 300 inside 30.
pub fn geography() -> retail_zone_match.Geography {
  retail_zone_match.geography(
    zone_worlds: [#(15, 1), #(16, 1), #(17, 2), #(18, 1), #(19, 1), #(19, 3)],
    zone_world_zone: [#(15, 10), #(16, 20), #(17, 30), #(18, 0), #(19, 0)],
    parents: [#(100, 10), #(10, 0), #(200, 20), #(20, 0), #(300, 30), #(30, 0)],
  )
}

/// The Item2 ids the planted lists may name.
pub fn item2_ids() -> set.Set(Int) {
  set.from_list([5001, 5002, 5003])
}

/// The rows of the client's Creature2Difficulty table, as the rule reads them.
pub fn difficulties() -> List(retail_creature_drops.Difficulty) {
  creature2_difficulty.all(character_tables.shared())
  |> list.map(fn(row) {
    retail_creature_drops.Difficulty(
      id: row.id,
      rank_value: row.rank_value,
      group_value: row.group_value,
    )
  })
}

/// What the rule reads of the client, for the creatures given as an id and a name, all of
/// Creature2Difficulty 1; `pages` is what the import's own read replaces.
pub fn context(
  creatures creatures: List(#(Int, String)),
) -> retail_creature_drops.Inputs {
  retail_creature_drops.Inputs(
    pages: [],
    creatures: list.map(creatures, fn(creature) {
      retail_creature_drops.Creature(
        id: creature.0,
        name: creature.1,
        difficulty_id: 1,
      )
    }),
    difficulties: difficulties(),
    geography: geography(),
    item2_ids: item2_ids(),
  )
}

/// A creature of the vendor import's rule with no window of its own, to change with record
/// update.
pub fn vendor_creature(
  id id: Int,
  name name: String,
  mark mark: retail_creature_vendor.Mark,
) -> retail_creature_vendor.Creature {
  retail_creature_vendor.Creature(
    id:,
    name:,
    mark:,
    activation_flags: 0,
    creation_type: creation_type.NonPlayer,
  )
}

/// A page with a Drops tab of one Drop 5 table of item 5001 at `drops` of 10 kills, zone 15.
pub fn listed_page(
  name name: String,
  url url: String,
  drops drops: Int,
) -> Page {
  Page(
    ..page(name:),
    url:,
    drops: Some([table(version: "Drop 5", rows: [drop(5001, drops, 10)])]),
  )
}

/// Plants spawn rows, each a creature, an entity type and an area in world 1, as copies of
/// a row the database holds, so every other column is one the table accepts.
pub fn plant_spawns(
  database database: String,
  spawns spawns: List(#(Int, Int, Int)),
) -> Nil {
  list.each(spawns, fn(spawn) {
    content_support.change(
      database:,
      sql: "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) select 'server_choice', "
        <> int.to_string(spawn.1)
        <> ", "
        <> int.to_string(spawn.0)
        <> ", 1, "
        <> int.to_string(spawn.2)
        <> ", x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id from spawn limit 1",
    )
  })
}
