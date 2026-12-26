//// Every decor's active prop on the client's own tables: its class, the unit a served one
//// stands as, the rule that takes its use and what is left unserved. Expected values come from
//// these places.
//// - HousingDecorInfo: 3,738 rows name a Creature2 as creature2IdActiveProp and 60 hold -1.
//// - Creature2: a class by activationFlags (mannequin, door, chair), uiFlags 0x80
////   (path-locked), CreationTypeEnum 12 (mailbox), the activate spells (1817 is Instant
////   Activate) and the faction (a target dummy's is one a player may attack).
//// - `opcode.0x262.creature`, `opcode.0x262.type_data`: what a unit of each creation type
////   is created from.
//// - `opcode.0x4e6`: the client's report, whose rule reads nothing of the unit.

import character/world_entry_support
import genesis_prime/character/mail/mail
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/seat
import genesis_prime/data/message/chair_sit_request.{ChairSitRequest}
import genesis_prime/data/message/client_route
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/housing_decor_info.{type HousingDecorInfo}
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, GameFormulaId, RaceId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{type StaticObject}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/interaction_player.{Player}
import genesis_prime/shared/unit/player_faction
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/combat/rating_support
import shared/creature/spawn_support
import support/client_tables
import support/facts_support
import tools/owned_test
import unitest

/// The served rows: the looks-only 3,437 less the 5 target dummies, the 126 Instant Activate,
/// the 51 chairs, the 7 mailboxes and the 24 with no click.
const served_rows = 3640

fn propped(tables: table_store.Tables) -> List(HousingDecorInfo) {
  list.filter(housing_decor_info.all(tables), fn(row) {
    row.creature2_id_active_prop > 0
  })
}

fn class_counts(tables: table_store.Tables) -> List(#(decor_prop.Class, Int)) {
  list.fold(propped(tables), dict.new(), fn(counts, row) {
    case decor_prop.class_of(tables:, row:) {
      Ok(class) ->
        dict.upsert(counts, class, fn(count) { option.unwrap(count, 0) + 1 })
      Error(Nil) -> counts
    }
  })
  |> dict.to_list
}

/// The served rows with their class.
fn served(
  tables: table_store.Tables,
) -> List(#(HousingDecorInfo, decor_prop.Class)) {
  list.filter_map(propped(tables), fn(row) {
    case decor_prop.class_of(tables:, row:) {
      Ok(class) ->
        case decor_prop.served(class:) {
          True -> Ok(#(row, class))
          False -> Error(Nil)
        }
      Error(Nil) -> Error(Nil)
    }
  })
}

fn creature(tables: table_store.Tables, row: HousingDecorInfo) -> Creature2 {
  let assert Ok(creature) =
    creature2.get(tables:, id: Creature2Id(row.creature2_id_active_prop))
    as "a prop's creature is a row"
  creature
}

/// `spawn_support.summon_checks` over every row of the client's content tables, not the
/// committed ones, since a prop's creature can name any.
fn checks() -> spawn.SummonChecks {
  spawn.summon_checks(
    kills: set.new(),
    tables: client_tables.with_content_tables(),
    formulas: rating_support.formulas(),
    kinds: spawn_support.kinds(),
    factions: creature_faction.none(),
    vendor_creatures: set.new(),
  )
}

fn object_of(
  checks: spawn.SummonChecks,
  creature_id: Creature2Id,
) -> Result(StaticObject, spawn.SpawnError) {
  spawn.prop_object(
    checks:,
    id: SpawnId(-1),
    creature_id:,
    place: world_entry_support.skyplot_place(),
  )
}

pub fn every_decor_with_an_active_prop_names_a_creature_or_none_test() {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = housing_decor_info.all(tables)
  assert list.length(propped(tables)) == 3738
  assert list.count(rows, fn(row) { row.creature2_id_active_prop < 0 }) == 60
  list.each(rows, fn(row) {
    let named = row.creature2_id_active_prop > 0
    assert result.is_ok(decor_prop.class_of(tables:, row:)) == named
      as int.to_string(row.id)
    case named {
      True -> {
        assert creature(tables, row).id == row.creature2_id_active_prop
          as int.to_string(row.id)
      }
      False -> Nil
    }
  })
}

pub fn every_served_prop_row_makes_its_unit_test() {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = served(tables)
  assert list.length(rows) == served_rows
  let checks = checks()
  list.each(rows, fn(entry) {
    let row = entry.0
    let creature = creature(tables, row)
    let assert Ok(object) = object_of(checks, Creature2Id(creature.id))
      as { "decor " <> int.to_string(row.id) <> " makes its unit" }
    let assert Some(health) = object.health
      as { "decor " <> int.to_string(row.id) <> " has health" }
    assert health.value > 0 && health.max > 0 as int.to_string(row.id)
    assert option.is_some(object.level) as int.to_string(row.id)
    assert object.display_info_id > 0 as int.to_string(row.id)
    assert object.faction_id == creature.faction_id as int.to_string(row.id)
    assert static_object.type_number(object.unit_type)
      == unit_type_number(creature.creation_type_enum)
      as int.to_string(row.id)
  })
}

/// The 0x262 unit type of a Creature2 creationTypeEnum among the served rows.
fn unit_type_number(creation_type: Int) -> Int {
  case creation_type {
    0 -> 0
    10 -> 10
    11 -> 11
    12 -> 12
    13 -> 13
    other -> other
  }
}

pub fn every_served_chair_mailbox_and_device_prop_is_accepted_by_its_own_rule_test() {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let checks = checks()
  let of_class = fn(wanted) {
    list.filter(served(tables), fn(entry) { entry.1 == wanted })
    |> list.map(fn(entry) { creature(tables, entry.0) })
  }
  let chairs = of_class(decor_prop.Chair)
  let mailboxes = of_class(decor_prop.Mailbox)
  let devices = of_class(decor_prop.InstantActivate)
  assert list.length(chairs) == 51
  assert list.length(mailboxes) == 7
  assert list.length(devices) == 126
  // The player stands where the prop does.
  let clicks = fn(creature: Creature2) {
    let assert Ok(object) = object_of(checks, Creature2Id(creature.id))
    let picture =
      dict.from_list([
        #(
          40,
          shown.ShownObject(
            spawn_id: object.id,
            creature_id: object.creature_id,
            faction_id: object.faction_id,
            checklist_index: 0,
            place: object.place,
            hit_radius: 0.5,
            hostile_to: faction_level.hostile_to_players(
              levels: faction_level.of(tables:),
              faction_id: object.faction_id,
            ),
          ),
        ),
      ])
    let player =
      Player(
        race_id: RaceId(1),
        faction: player_faction.Dominion,
        place: object.place,
        level: 3,
      )
    #(facts_support.at(picture:, now_ms: 0), player)
  }
  list.each(chairs, fn(creature) {
    let #(facts, player) = clicks(creature)
    assert seat.take_sit(
        request: ChairSitRequest(chair_unit_id: 40, always_zero: 0),
        seated: None,
        claiming: None,
        player:,
        facts:,
        tables:,
      )
      == Ok(seat.Seat(unit_id: facts_support.own_unit_id, chair_unit_id: 40))
      as string.inspect(creature.id)
  })
  list.each(mailboxes, fn(creature) {
    let #(facts, player) = clicks(creature)
    assert mail.mailboxes_in_reach(facts:, player:, tables:) == [40]
      as string.inspect(creature.id)
  })
  let assert Ok(formula) = game_formula.get(tables:, id: GameFormulaId(414))
  list.each(devices, fn(creature) {
    assert activate.offers_click(row: creature) as string.inspect(creature.id)
    assert activate.pick(
        creature: activate.creature_of(row: creature),
        default_spell: formula.dataint0,
        check: fn(_) { prerequisite.Passes },
      )
      == activate.Picked(spell4_id: 1817)
      as string.inspect(creature.id)
  })
}

pub fn the_decor_gaps_name_every_class_that_is_not_served_test() {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  use <- unitest.tag("gaps")
  let tables = client_tables.shared()
  let counts = dict.from_list(class_counts(tables))
  let count = fn(class) { result.unwrap(dict.get(counts, class), 0) }
  assert [
      count(decor_prop.LooksOnly),
      count(decor_prop.InstantActivate),
      count(decor_prop.Chair),
      count(decor_prop.Mailbox),
      count(decor_prop.NoClickOffered),
      count(decor_prop.HouseDoor),
      count(decor_prop.PathLocked),
      count(decor_prop.OtherActivateSpell),
      count(decor_prop.Mannequin),
      count(decor_prop.TargetDummy),
    ]
    == [3432, 126, 51, 7, 24, 51, 35, 5, 2, 5]
  assert int.sum(dict.values(counts)) == 3738
  let visibility =
    list.count(served(tables), fn(entry) {
      creature(tables, entry.0).prerequisite_id_visibility != 0
    })
  let gaps = list.map(decor.gaps(), fn(entry) { entry.missing })
  [
    #("house door", count(decor_prop.HouseDoor)),
    #("locked to a path", count(decor_prop.PathLocked)),
    #("another activate spell", count(decor_prop.OtherActivateSpell)),
    #("mannequin", count(decor_prop.Mannequin)),
    #("target dummy", count(decor_prop.TargetDummy)),
    #("visibility prerequisite", visibility),
  ]
  |> list.each(fn(row) {
    let #(words, number) = row
    assert list.any(gaps, fn(gap) {
      string.contains(gap, words) && string.contains(gap, int.to_string(number))
    })
      as words
  })
}

pub fn a_prop_report_reads_no_world_facts_test() {
  use <- owned_test.run(5000)
  let assert Ok(route) =
    list.find(client_route.after_unit, fn(route) { route.message_id == 0x04E6 })
    as "the report is routed to the character"
  assert route.reads == []
}
