//// The exits of the start zones and the capital ships (genesis_prime/shared/player/zone_exit):
//// where each one lands the player, when it waits for its quest, and which rows the load
//// refuses. Expected values come from these places.
//// - Creature2 33528, the entrance of the Ruins of Kel Voreth, is a portal of InstancePortal
////   26, type 0, and has no activate spell: the client offers no press on it.
////   `InstancePortal.instancePortalTypeEnum`: 1 and 3 are the types the client marks.
//// - The four exit objects (Creature2 27196, 32269, 39962, 46980) cast a yes-or-no activate
////   spell (ClientSideInteraction 266, 318, 544, 848, `ClientSideInteraction.interactionType`
////   4).
//// - The landings are the client's WorldLocation2 rows: 12354 is quest 3963's receiver
////   circle (World 51, WorldZone 23) and 23560 quest 6844's (World 51, WorldZone 1569);
////   20092 (World 22, WorldZone 484) and 24957 (World 22, WorldZone 1901) are the server's
////   guesses, the places of the client's "Teleport to ... from Skymap" spells.
//// - QuestObjective 12559 (quest 6844) is an arrival in zone 1558.
//// - Quest 5594 lists QuestObjective 8249, 8365 and 8366 in that order, flags 0, 3 and 3:
////   the last is closed until the two before it are done (`0x140553790`).
//// - Sixteen ships (Creature2 47459 to 67494, `ships.tsv`) cast a yes-or-no activate spell.
////   Twelve hold two, the first behind a prerequisite of the level or above and the second
////   below it (type 1, comparisons 4 and 5) with the base faction (type 250, 166 Dominion
////   and 167 Exile). Four hold one spell, and `Creature2.prerequisiteIdAnimState` 18 (the
////   Dominion's) or 19 (the Exiles') shuts it to the other side (`0x140479560`).
//// - Each ship's landing is the WorldLocation2 row of the migration that adds it. The
////   goals of the nine quests (QuestObjective type 17) name a zone in `data`. Goal 15797
////   (quest 8800) asks for zone 240 and marks the landing, 37803, whose row is in zone
////   1099; World 51's area file names zone 240 two metres from it.
//// - The rows themselves are the ones the migrated database holds.
//// - The six doors of the rooms of Drusera's receivers (Creature2 62142 and 62159 under
////   Thayd; 62186 to 62189 under Illium) each cast one activate spell (Spell4 71917, 71918,
////   71933, 71936, 71937 and 71938; ClientSideInteraction 1091 to 1096) and take the side
////   `Creature2.prerequisiteIdAnimState` 19 (the Exiles') or 18 (the Dominion's) names. Their
////   landings are the WorldLocation2 rows bezgelor 3211739ae pairs with them: the client
////   names none.

import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal
import genesis_prime/data/table/client_side_interaction
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, QuestObjectiveId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/world/start_place
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/player/zone_exit.{NotAnExit, Row, StepsUndone}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/activate
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import shared/quest/prerequisite_support
import support/fixture_tables
import support/planted_table
import support/quest_plan_support
import support/quest_support
import support/zone_exit_support
import tools/owned_test

const northern_wilds = 27_196

const everstar_grove = 32_269

const crimson_isle = 39_962

const levian_bay = 46_980

const dominion = 166

const exile = 167

/// Who stands at a ship: a player of this level and base faction, with no interaction open.
fn player_at(level level: Int, faction faction: Int) -> prerequisite.Subject {
  prerequisite.Subject(
    ..prerequisite_support.holding(held: [], second_unit: None),
    player: Some(prerequisite.Player(..prerequisite_support.player(), level:)),
    factions: Some(prerequisite.Factions(current: faction, base: faction)),
    open_interactions: Some([]),
  )
}

fn no_quests() -> QuestView {
  quest_support.view_of(rows: [])
}

fn landing(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  creature creature: Int,
) -> Result(start_place.Place, zone_exit.Refusal) {
  zone_exit.landing(tables:, quests:, creature_id: Creature2Id(creature))
}

pub fn an_exit_lands_the_player_at_its_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  // #(the exit, the landing's World, its WorldZone)
  [
    #(northern_wilds, 51, 23),
    #(everstar_grove, 51, 1569),
    #(crimson_isle, 22, 484),
    #(levian_bay, 22, 1901),
  ]
  |> list.each(fn(row) {
    let #(creature, world_id, world_zone_id) = row
    let assert Ok(place) = landing(tables:, quests: no_quests(), creature:)
      as "a player with no quest of the exit's is taken"
    assert #(start_place.world_id(place), start_place.world_zone_id(place))
      == #(world_id, world_zone_id)
      as "the exit's landing row"
  })
  let assert Ok(celestion) =
    landing(tables:, quests: no_quests(), creature: everstar_grove)
    as "Everstar Grove's exit lands"
  assert list.contains(
    top_zone.chain(tables, start_place.world_zone_id(celestion)),
    1558,
  )
    as "the landing lies in the zone objective 12559 asks the player to reach"
  assert landing(tables:, quests: no_quests(), creature: 24_482)
    == Error(NotAnExit)
    as "a creature with no row is no exit"
}

/// The Unstable Ground of Flamedancer Enclave (Creature2 36236) casts Spell4 64956 "Activate -
/// Opening Sinkhole Door", which asks no question.
const unstable_ground = 36_236

pub fn a_press_of_the_unstable_ground_lands_in_exo_lab_xc42_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let assert Ok(place) =
    landing(tables:, quests: no_quests(), creature: unstable_ground)
    as "the floor is an exit"
  // WorldLocation2 29589, the exit marker of WorldZone 4240, in World 1833.
  assert place == quest_plan_support.place_of(29_589)
  assert #(start_place.world_id(place), start_place.world_zone_id(place))
    == #(1833, 4240)
  assert list.contains(
    top_zone.chain(tables, start_place.world_zone_id(place)),
    1978,
  )
    as "the zone goals 13656 and 15226 ask for"
}

pub fn the_unstable_ground_takes_no_press_without_its_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  assert zone_exit.is_exit(tables:, creature_id: Creature2Id(unstable_ground))
    as "the floor is an exit"
  let activations = activate.activations(tables:)
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(unstable_ground))
    as "the fixture holds the floor"
  // Prerequisite 16933: 7375 or 8551, accepted, achieved or completed.
  [
    #("no quest", no_quests(), activate.ClosedLink),
    #("7375 held", held(quest_id: 7375), activate.OpenLink),
    #("8551 held", held(quest_id: 8551), activate.OpenLink),
    #(
      "7375 completed",
      quest_support.view_of(rows: [
        quest_support.completed(quest_id: 7375, at: 1000),
      ]),
      activate.OpenLink,
    ),
  ]
  |> list.each(fn(case_) {
    let #(why, quests, link) = case_
    assert objective_link.of(
        tables:,
        activations:,
        // The quest conditions (type 6) read the log of the player who presses.
        subject: prerequisite.Subject(
          ..player_at(level: 45, faction: exile),
          quests: Some(quests),
        ),
        quests:,
        row:,
        checklist_index: 0,
      )
      == link
      as why
  })
}

/// The log's view of a player who holds the quest with nothing done.
fn held(quest_id quest_id: Int) -> QuestView {
  quest_support.view_of(rows: [quest_support.accepted(quest_id:, progress: [0])])
}

pub fn an_exit_waits_for_the_steps_before_its_own_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let holding = fn(done) { quest_log_view(tables:, done:) }
  // #(why, the log, whether the exit takes the player)
  [
    #("8249 done and 8365 not used", holding([0]), False),
    #("8365 used before 8249 is done", holding([1]), False),
    #("8249 and 8365 done, so 8366 is open", holding([0, 1]), True),
    #("every objective done", holding([0, 1, 2]), True),
    #("the quest is not held", no_quests(), True),
  ]
  |> list.each(fn(row) {
    let #(why, quests, taken) = row
    case landing(tables:, quests:, creature: crimson_isle), taken {
      Ok(_), True -> Nil
      Error(StepsUndone(quest_id: 5594)), False -> Nil
      _, _ -> panic as why
    }
  })
}

fn quest_log_view(
  tables tables: table_store.Tables,
  done done: List(Int),
) -> QuestView {
  quest_log.view(log: quest_support.logged(tables:, quest_id: 5594, done:))
}

/// Creature2 50431, a Mysterious Portal: no activate spell, InstancePortal 80.
const drusera_portal = 50_431

pub fn a_portal_with_no_activate_spell_is_an_exit_test() -> Nil {
  use <- owned_test.run(60_000)
  let row = Row(drusera_portal, 38_927, None)
  assert zone_exit.select(rows: [row], tables: fixture_tables.shared())
    |> is_taken
    as "InstancePortal 80 is of type 1: the client marks the press"
  // No portal of the fixture with no spell is of type 3, so 80 is made one.
  fixture_tables.changed(
    table: "InstancePortal",
    id: 80,
    with: [#("instancePortalTypeEnum", planted_table.Integer(3))],
    body: fn(tables) {
      assert zone_exit.select(rows: [row], tables:) |> is_taken
        as "type 3 marks the press too"
    },
  )
}

pub fn a_wrong_exit_row_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let good = Row(northern_wilds, 12_354, Some(5201))
  assert zone_exit.select(rows: [good], tables:) |> is_taken
    as "the row each case below changes is one the load takes"
  assert zone_exit.select(rows: [Row(everstar_grove, 23_560, None)], tables:)
    |> is_taken
    as "an exit whose yes counts no objective names none"
  assert zone_exit.select(rows: [Row(unstable_ground, 29_589, None)], tables:)
    |> is_taken
    as "an exit whose activate spell asks no question"
  // #(why, the row, what the refusal says)
  [
    #(
      "no Creature2 row",
      Row(..good, creature_id: 4_000_000, objective_id: None),
      "no activate spell",
    ),
    #(
      "Creature2 36265 has no activate spell",
      Row(..good, creature_id: 36_265, objective_id: None),
      "no activate spell",
    ),
    #(
      "Creature2 33528 has no activate spell and a portal of type 0",
      Row(..good, creature_id: 33_528, objective_id: None),
      "no activate spell",
    ),
    #(
      "a landing the client has no row for",
      Row(..good, world_location2_id: 4_000_000),
      "no WorldLocation2 row",
    ),
    #(
      "an objective no quest lists",
      Row(..good, objective_id: Some(4_000_000)),
      "no Quest2 row lists",
    ),
    #(
      "objective 8366's pane lists 39962, not this creature",
      Row(..good, objective_id: Some(8366)),
      "reward pane does not list",
    ),
  ]
  |> list.each(fn(case_) {
    let #(why, row, saying) = case_
    let assert Error([refused]) = zone_exit.select(rows: [row, good], tables:)
      as { why <> ": one refusal" }
    assert refused.table == "zone_exit"
    assert refused.row == refusal.RowId(row.creature_id)
      as { why <> ": the refusal names the row" }
    assert string.contains(refused.rule, saying)
      as { why <> ": the rule says " <> saying <> "; it said " <> refused.rule }
  })
  // The floor's spell made to ask for ClientSideInteraction 233, which is of type 5.
  use tables <- fixture_tables.changes_deriving(
    edits: [
      #("Spell4Base", 42_984, [
        #("clientSideInteractionId", planted_table.Integer(233)),
      ]),
    ],
    derivations: [],
  )
  assert zone_exit.select(rows: [Row(unstable_ground, 29_589, None)], tables:)
    |> result.is_error
    as "an exit whose activate spell asks for another interaction is refused"
}

fn is_taken(selected: Result(zone_exit.Exits, List(refusal.Refusal))) -> Bool {
  result.is_ok(selected)
}

pub fn each_ship_lands_in_the_zone_its_quest_asks_for_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  // #(the ship, its WorldLocation2, the landing's World and WorldZone, and the goals it
  // serves as #(quest, objective slot, the zone the goal asks for)); ship 67490's goal is
  // checked below, by its marker
  [
    #(67_491, 53_011, 2997, 1969, [#(9294, 0, 1949), #(9521, 0, 1949)]),
    #(67_480, 53_009, 2997, 1968, [#(9295, 0, 1968), #(9522, 0, 1949)]),
    #(47_606, 36_729, 22, 2193, [#(8971, 0, 2191)]),
    #(51_202, 40_705, 1061, 430, [#(8971, 1, 1890)]),
    #(47_605, 36_732, 51, 2548, [#(8972, 0, 122)]),
    #(51_207, 40_707, 1061, 430, [#(8972, 1, 377)]),
    #(47_505, 21_660, 22, 1404, [#(8852, 0, 1405)]),
    #(47_459, 21_659, 22, 1403, [#(8843, 0, 1405)]),
    #(67_490, 37_803, 51, 1099, []),
    #(51_204, 36_729, 22, 2193, []),
    #(51_208, 36_732, 51, 2548, []),
    #(67_494, 32_543, 51, 1151, []),
    #(67_487, 36_742, 1421, 2086, []),
    #(67_492, 36_743, 1421, 2087, []),
    #(67_488, 44_999, 1061, 2526, []),
    #(67_493, 44_957, 1061, 2083, []),
  ]
  |> list.each(fn(row) {
    let #(ship, location_id, world_id, world_zone_id, goals) = row
    let assert Ok(place) = landing(tables:, quests: no_quests(), creature: ship)
      as "the ship is an exit"
    assert place == quest_plan_support.place_of(location_id:)
      as "the ship lands at its row"
    assert #(start_place.world_id(place), start_place.world_zone_id(place))
      == #(world_id, world_zone_id)
    let chain = top_zone.chain(tables, world_zone_id)
    list.each(goals, fn(goal) {
      let #(quest_id, slot, zone) = goal
      let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
        as "the fixture holds the quest"
      let assert [objective, ..] = list.drop(quest.objectives, slot)
        as "the quest has the slot"
      assert objective.data == zone as "the goal asks for this zone"
      assert list.contains(chain, zone)
        as "the landing lies in the zone the goal asks for"
    })
  })
  let assert Ok(goal) =
    quest_objective.get(tables:, id: QuestObjectiveId(15_797))
    as "the fixture holds the goal"
  assert #(goal.data, goal.world_locations_id_indicator00) == #(240, 37_803)
    as "quest 8800's goal asks for Thermock Hold and marks the ship's landing"
}

pub fn each_ship_asks_yes_or_no_at_both_levels_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let activations = activate.activations(tables:)
  // #(the ship, the side it is for, the level its gates name, the spell at that level,
  // the spell below it); a ship with one spell names it twice
  [
    #(67_491, dominion, 49, 76_117, 76_118),
    #(67_480, exile, 49, 76_115, 76_116),
    #(47_606, dominion, 38, 45_021, 45_021),
    #(51_202, dominion, 38, 76_141, 76_142),
    #(47_605, exile, 38, 45_022, 45_022),
    #(51_207, exile, 38, 76_139, 76_140),
    #(47_505, dominion, 35, 76_137, 76_138),
    #(47_459, exile, 35, 76_135, 76_136),
    #(67_490, exile, 22, 76_131, 76_132),
    #(51_204, dominion, 38, 49_972, 49_972),
    #(51_208, exile, 38, 45_022, 45_022),
    #(67_494, dominion, 22, 76_133, 76_134),
    #(67_487, exile, 29, 76_119, 76_120),
    #(67_492, dominion, 29, 76_121, 76_122),
    #(67_488, exile, 46, 76_123, 76_124),
    #(67_493, dominion, 46, 76_125, 76_126),
  ]
  |> list.each(fn(row) {
    let #(ship, faction, level, at_level, below) = row
    assert zone_exit.is_exit(tables:, creature_id: Creature2Id(ship))
      as "the ship is an exit"
    let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(ship))
      as "the fixture holds the ship"
    list.each([#(level, at_level), #(level - 1, below)], fn(case_) {
      let #(level, spell4_id) = case_
      assert activate.pick(
          creature: activate.creature_of(row: creature),
          default_spell: activations.default_spell,
          check: activate.checker(
            activations:,
            subject: player_at(level:, faction:),
          ),
        )
        == activate.Picked(spell4_id:)
        as "the ship casts the spell of the player's level"
      assert interaction_type(tables:, spell4_id:) == 4
        as "the spell asks yes or no"
    })
  })
}

fn interaction_type(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Int {
  let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as "the fixture holds the spell"
  let assert Ok(base) =
    spell4_base.get(tables:, id: spell4.spell4_base_id_base_spell(spell))
    as "the fixture holds the spell's base"
  let assert Ok(interaction) =
    client_side_interaction.get(
      tables:,
      id: spell4_base.client_side_interaction_id(base),
    )
    as "the fixture holds the interaction"
  interaction.interaction_type
}

pub fn a_ship_of_the_other_side_takes_no_press_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let activations = activate.activations(tables:)
  let link = fn(ship, faction) {
    let assert Ok(row) = creature2.get(tables:, id: Creature2Id(ship))
      as "the fixture holds the ship"
    objective_link.of(
      tables:,
      activations:,
      subject: player_at(level: 50, faction:),
      quests: no_quests(),
      row:,
      checklist_index: 0,
    )
  }
  // #(the ship, the side it serves, the other side)
  [#(47_606, dominion, exile), #(47_605, exile, dominion)]
  |> list.each(fn(row) {
    let #(ship, own, other) = row
    assert zone_exit.is_exit(tables:, creature_id: Creature2Id(ship))
      as "the ship is an exit"
    assert link(ship, own) == activate.OpenLink as "its own side may press it"
    assert link(ship, other) == activate.ClosedLink
      as "the press of the other side is refused"
  })
}

/// A door of the rooms of Drusera's receivers: its creature, its activate spell, the landing's
/// WorldLocation2, World and WorldZone, and the side it is for.
type Door {
  Door(
    creature: Int,
    spell4_id: Int,
    location_id: Int,
    world_id: Int,
    world_zone_id: Int,
    faction: Int,
  )
}

const room_doors = [
  Door(62_142, 71_917, 46_297, 51, 4368, exile),
  Door(62_159, 71_918, 46_290, 51, 4235, exile),
  Door(62_188, 71_933, 45_956, 22, 3030, dominion),
  Door(62_186, 71_937, 46_291, 22, 4367, dominion),
  Door(62_187, 71_938, 46_040, 22, 4366, dominion),
  Door(62_189, 71_936, 45_976, 22, 2193, dominion),
]

pub fn each_room_door_lands_at_its_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  list.each(room_doors, fn(door) {
    let assert Ok(place) =
      landing(tables:, quests: no_quests(), creature: door.creature)
      as "the door is an exit"
    assert place == quest_plan_support.place_of(location_id: door.location_id)
      as "the door lands at its row"
    assert #(start_place.world_id(place), start_place.world_zone_id(place))
      == #(door.world_id, door.world_zone_id)
  })
}

pub fn each_room_door_asks_yes_or_no_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let interactions =
    list.map(room_doors, fn(door) {
      let assert Ok(creature) =
        creature2.get(tables:, id: Creature2Id(door.creature))
        as "the fixture holds the door"
      let spells =
        list.map(activate.creature_of(row: creature).columns, fn(column) {
          column.spell4_id
        })
        |> list.filter(fn(spell4_id) { spell4_id != 0 })
      assert spells == [door.spell4_id] as "the door casts one activate spell"
      assert interaction_type(tables:, spell4_id: door.spell4_id) == 4
        as "the spell asks yes or no"
      let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(door.spell4_id))
        as "the fixture holds the spell"
      let assert Ok(base) =
        spell4_base.get(tables:, id: spell4.spell4_base_id_base_spell(spell))
        as "the fixture holds the spell's base"
      spell4_base.client_side_interaction_id(base).value
    })
  assert list.sort(interactions, int.compare)
    == [1091, 1092, 1093, 1094, 1095, 1096]
}

pub fn a_room_door_of_the_other_side_takes_no_press_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let activations = activate.activations(tables:)
  list.each(room_doors, fn(door) {
    let assert Ok(row) = creature2.get(tables:, id: Creature2Id(door.creature))
      as "the fixture holds the door"
    let link = fn(faction) {
      objective_link.of(
        tables:,
        activations:,
        subject: player_at(level: 15, faction:),
        quests: no_quests(),
        row:,
        checklist_index: 0,
      )
    }
    let other = case door.faction == exile {
      True -> dominion
      False -> exile
    }
    assert zone_exit.is_exit(tables:, creature_id: Creature2Id(door.creature))
      as "the door is an exit"
    assert link(door.faction) == activate.OpenLink
      as "its own side may press it"
    assert link(other) == activate.ClosedLink
      as "the press of the other side is refused"
  })
}
