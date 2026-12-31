//// The stands of the creatures and objects that quests waited for (the quest-units
//// migration), what a player can do with each, and two of the quests finished on a game
//// connection. Expected values come from these places.
//// - `Quest2`, `QuestObjective`, `TargetGroup` and `Creature2.questIdGiven` and
////   `questIdReceive`: the creatures each quest's goals, giver and receiver name, and how
////   many a checklist counts.
//// - Jabbithole's pages `fuse-2` (captured 2017-09-16), `explosive-charge-area-2`
////   (2017-09-16) and `eldan-datacube-fragment-389` (2017-09-13): the places, x and z cut
////   to whole metres. The page of the charges has nine; (2464, -989) lies outside the
////   objective's circle, and no floor lies under (2329, -1025), so that one stands at
////   (2330, -1023).
//// - `WorldLocation2`: the markers 16850, 17453, 17787, 24611, 24672, 25498, 26012 and
////   26368.
//// - `opcode.0x97` (a use), `opcode.0x361` (quest 15 bits, objective index and progress
////   32), `opcode.0x35c` (quest, state, objective id; state 2 is Achieved, 3 Completed)
////   and `opcode.0x35d` (a turn-in).

import character/quest/quest_turn_in_support
import genesis_prime/character/quest/objective
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2DifficultyId, Creature2Id, Faction2Id, PrerequisiteId,
  WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/message.{ObjectsSeen}
import genesis_prime/map/objective_spawn
import genesis_prime/platform/socket/exchange.{AskStore, FromStore}
import genesis_prime/platform/step/step.{OwnEvent}
import genesis_prime/platform/store/store.{
  type QuestRow, Character, CompletedRow, ForItems, Items, TurnInQuest, TurnedIn,
}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/creature/static_object.{
  type StaticObject, StaticObject,
}
import genesis_prime/shared/quest/objective_event.{
  Killed, SpawnedUnit, TalkedTo, Used,
}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/activate
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/order
import gleam/set
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/game_connection_support as connection_support
import support/message_support
import support/quest_support
import support/quest_walker_support
import support/whole_data
import tools/owned_test
import unitest

const fuses = [
  24_284, 24_389, 24_390, 24_391, 24_392, 24_393, 24_394, 24_395, 24_396, 24_397,
]

const charge = 22_733

const fragment = 25_248

const exile = 167

const dominion = 166

/// The creatures one part of a quest names, its goal, giver or receiver, and how many units
/// of them it needs.
type Need {
  Need(quest: Int, part: String, creatures: List(Int), count: Int)
}

/// The needs that the world database, the migrations and the placement meet. Three parts are
/// not among them: Creature2 18743 gives quest 4930 by a call and stands nowhere, and
/// Creature2 33078 (QuestObjective 12771 of quest 6970) and 24858 (QuestObjective 8502 of
/// quest 5694) stand by the retail stands import, which a test's database lacks.
fn needs_of_the_quests() -> List(Need) {
  [
    Need(5577, "the goal", fuses, 6),
    Need(5577, "the giver and receiver", [24_363], 1),
    Need(5586, "the giver", [24_294, 24_296], 1),
    Need(5586, "the goal", [24_072, 24_073, 24_294, 24_296], 1),
    Need(5586, "the receiver", [24_260], 1),
    Need(5375, "the giver", [22_508], 1),
    Need(5375, "the goal", [charge], 8),
    Need(5375, "the receiver", [22_508, 22_756], 1),
    Need(4930, "the goal", [18_515], 1),
    Need(4930, "the receiver", [17_052, 17_347], 1),
    Need(6969, "the giver and receiver", [32_878], 1),
    Need(6969, "the goal of QuestObjective 12711", [32_987], 1),
    Need(6969, "the goal of QuestObjective 12712", [32_994], 1),
    Need(6969, "the goal of QuestObjective 12715", [33_183], 1),
    Need(6970, "the giver and receiver", [32_878], 1),
    Need(6970, "the goal of QuestObjective 12770", [33_081], 4),
    Need(6970, "the goal of QuestObjective 12794", [33_948], 1),
    Need(6805, "the giver", [30_682], 1),
    Need(6805, "the goal", [31_734], 1),
    Need(6805, "the receiver", [30_542], 1),
    Need(6881, "the giver and receiver", [32_509], 1),
    Need(6881, "the goal of QuestObjective 12611", [32_521], 1),
    Need(6881, "the goal of QuestObjective 12612", [32_526], 1),
    Need(6881, "the goal of QuestObjective 12613", [32_833], 1),
    Need(6881, "the goal of QuestObjective 12614", [32_986], 1),
    Need(5694, "the giver", [24_797], 1),
    Need(5694, "the goal of QuestObjective 8491", [fragment], 6),
    Need(5694, "the goal of QuestObjective 8501", [25_253], 1),
    Need(5694, "the receiver", [24_992], 1),
    Need(6562, "the giver", [7030], 1),
    Need(6562, "the goal", [29_977], 1),
    Need(6562, "the receiver", [28_064], 1),
  ]
}

/// The creature ids of the units the content load starts of these rows, one for each unit.
fn started(tables: table_store.Tables, rows: List(Row)) -> List(Int) {
  let selection =
    spawn_support.selection_of(
      tables:,
      rows:,
      kinds: spawn_support.kinds(),
      sets: creature_set.none(),
    )
  dict.values(selection.worlds)
  |> list.flat_map(fn(world) {
    list.append(
      list.map(dict.values(world.by_id), fn(unit) { unit.creature_id.value }),
      list.map(dict.values(world.objects), fn(object) {
        object.creature_id.value
      }),
    )
  })
}

pub fn each_quest_of_the_missing_units_has_every_unit_it_names_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let tables = client_tables.with_content_tables()
  let stored = collect.stored_by_the_world_database()
  let needs = needs_of_the_quests()
  let named = set.from_list(list.flat_map(needs, fn(need) { need.creatures }))
  // The stored rows the load starts, and every row the server's placement stands.
  let placed =
    objective_spawn.rows_of(collect.placed_over(tables:, stored:))
    |> list.map(fn(row) { row.creature_id })
  let units =
    started(
      tables,
      list.filter(stored, fn(row) { set.contains(named, row.creature_id) }),
    )
    |> list.append(placed)
  let short =
    list.filter(needs, fn(need) {
      list.count(units, list.contains(need.creatures, _)) < need.count
    })
  assert short == []
    as "every goal, giver and receiver of the quests has the units it needs"
}

/// The stored stands of a database the migrations alone made.
fn migration_stands() -> List(Row) {
  content_support.stored_spawns(
    database: database_support.new_database(on: database_support.shared()),
  )
}

fn stands_of(rows: List(Row), creature: Int) -> List(Row) {
  list.filter(rows, fn(row) { row.creature_id == creature })
}

/// The x and z of each row cut to whole metres, as the pages print them, in order.
fn places(rows: List(Row)) -> List(#(Int, Int)) {
  list.map(rows, fn(row) { #(float.truncate(row.x), float.truncate(row.z)) })
  |> list.sort(by_place)
}

fn by_place(first: #(Int, Int), second: #(Int, Int)) {
  int.compare(first.0, second.0)
  |> order.break_tie(int.compare(first.1, second.1))
}

fn marker(id: Int) -> world_location2.WorldLocation2 {
  let assert Ok(row) =
    world_location2.get(
      tables: character_tables.shared(),
      id: WorldLocation2Id(id),
    )
    as "the client's rows hold the marker"
  row
}

/// Whether the row stands in the marker's world, within its radius of its middle over the
/// ground.
fn inside(row: Row, circle: world_location2.WorldLocation2) -> Bool {
  let east = row.x -. circle.position0
  let south = row.z -. circle.position2
  row.world_id == circle.world_id
  && east *. east +. south *. south <=. circle.radius *. circle.radius
}

pub fn the_charges_and_fragments_stand_at_the_retail_places_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = migration_stands()
  let circle = marker(16_850)
  assert places(stands_of(rows, charge))
    == list.sort(
      [
        #(2400, -978),
        #(2358, -1023),
        #(2306, -966),
        #(2378, -905),
        #(2330, -1023),
        #(2379, -971),
        #(2334, -955),
        #(2405, -926),
      ],
      by_place,
    )
    as "a charge at each of the page's places inside the circle"
  assert list.all(stands_of(rows, charge), inside(_, circle))
    as "each charge stands inside WorldLocation2 16850, radius 90"
  assert places(stands_of(rows, fragment))
    == list.sort(
      [
        #(-4991, -1761),
        #(-4931, -1746),
        #(-5006, -1788),
        #(-4943, -1714),
        #(-4971, -1716),
        #(-4974, -1796),
        #(-4972, -1745),
        #(-4999, -1815),
        #(-5019, -1707),
        #(-4945, -1794),
        #(-5030, -1751),
        #(-5033, -1806),
      ],
      by_place,
    )
    as "a fragment at each of the page's twelve places"
  // Which Fuse stands at which of the page's places is bezgelor's.
  assert list.map(fuses, fn(fuse) { places(stands_of(rows, fuse)) })
    == list.map(
      [
        #(3925, -234),
        #(3813, -394),
        #(3629, -330),
        #(3806, -228),
        #(3938, -283),
        #(3692, -389),
        #(3611, -297),
        #(3673, -253),
        #(3889, -174),
        #(3791, -328),
      ],
      fn(place) { [place] },
    )
    as "one of each of the ten Fuses at a place of the page"
}

pub fn a_unit_with_a_client_marker_stands_at_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = migration_stands()
  use #(creature, location) <- list.each([
    #(24_294, 17_787),
    #(29_977, 24_611),
    #(32_986, 26_012),
    #(33_948, 26_368),
    #(18_515, 17_453),
    #(31_734, 24_672),
    #(33_183, 25_498),
  ])
  let assert [stand] = stands_of(rows, creature) as "the creature stands once"
  assert inside(stand, marker(location))
    as {
      "Creature2 "
      <> int.to_string(creature)
      <> " stands at WorldLocation2 "
      <> int.to_string(location)
    }
}

/// What a player does with a unit for its quest.
type Act {
  Use
  Talk
  Fight
  Take
}

fn client_creature(creature: Int) -> creature2.Creature2 {
  let assert Ok(row) =
    creature2.get(tables: character_tables.shared(), id: Creature2Id(creature))
    as "the client's rows hold the creature"
  row
}

/// Whether an objective of the quest counts the event.
fn counted(quest: Int, event: objective_event.Event) -> Bool {
  let tables = character_tables.shared()
  let assert Ok(found) = quest_row.quest_of(tables:, id: quest)
    as "the client's rows hold the quest"
  list.index_map(found.objectives, fn(goal, index) {
    objective.counts(
      tables:,
      event:,
      quest_id: quest,
      index:,
      objective: goal,
      scripts: objective.no_rows(),
    )
  })
  |> list.contains(True)
}

pub fn each_added_unit_can_be_used_or_fought_by_its_quests_side_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = migration_stands()
  let levels = faction_level.build(tables: character_tables.shared())
  use #(creature, quest, side, act) <- list.each([
    #(24_284, 5577, exile, Use),
    #(24_284, 5577, dominion, Use),
    #(charge, 5375, dominion, Use),
    #(fragment, 5694, dominion, Use),
    #(18_515, 4930, exile, Use),
    #(29_977, 6562, dominion, Use),
    #(31_734, 6805, exile, Use),
    #(33_948, 6970, exile, Use),
    #(33_183, 6969, exile, Talk),
    #(32_986, 6881, dominion, Fight),
    #(24_294, 5586, exile, Take),
    #(24_294, 5586, dominion, Take),
  ])
  let assert [stand, ..] = stands_of(rows, creature) as "the creature stands"
  let row = client_creature(creature)
  let unit =
    target_group.Unit(
      creature_id: Creature2Id(creature),
      faction_id: Faction2Id(stand.faction_id),
      unit_race_id: creature2.unit_race_id(row),
      set_id: 0,
    )
  let clicked = activate.offers_click(row:) || objective_link.has_link(row:)
  let usable = case act {
    Use ->
      clicked
      && counted(
        quest,
        Used(
          target: unit,
          checklist_index: 0,
          unit: SpawnedUnit(unit_id: 1, spawn_id: SpawnId(1)),
          by_item: False,
        ),
      )
    Talk -> counted(quest, TalkedTo(target: unit, checklist_index: 0))
    Fight ->
      counted(
        quest,
        Killed(
          target: unit,
          checklist_index: 0,
          difficulty: Creature2DifficultyId(row.creature2_difficulty_id),
          hostile: True,
        ),
      )
    Take -> clicked && list.contains(creature_quest.given_quest_ids(row), quest)
  }
  assert usable
    as {
      "Creature2 "
      <> int.to_string(creature)
      <> " serves quest "
      <> int.to_string(quest)
    }
  assert faction_level.attackable_by(
      levels:,
      player: side,
      unit: stand.faction_id,
    )
    == { act == Fight }
    as {
      "Faction2 "
      <> int.to_string(side)
      <> " can attack Creature2 "
      <> int.to_string(creature)
      <> " only to fight it"
    }
}

/// Whether the visibility prerequisite of the creature's row hides it from a character of
/// this level that holds these quest rows.
fn hidden_from(creature: Int, level: Int, quests: List(QuestRow)) -> Bool {
  let tables = character_tables.shared()
  let gate =
    PrerequisiteId(client_creature(creature).prerequisite_id_visibility)
  let assert Ok(loaded) =
    prerequisite.load(id: gate, lookups: prerequisite.lookups_of(tables:))
    as "the client's rows hold the prerequisite"
  visibility.hidden_at_entry(
    prerequisites: [loaded],
    tables:,
    character: Character(..connection_support.world_character(), level:),
    place: connection_support.entry_place(),
    quests: quest_support.view_of(rows: quests),
    health: None,
    open_sets: [],
  )
  |> set.contains(gate)
}

pub fn a_unit_is_hidden_from_a_player_without_its_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  // Prerequisite 8525 (a Fuse), 7922 (the Stinger Transport: objective 8156 of quest 4930,
  // open once 6949 is done) and 26265 (the Gelidar Pearls: level 22).
  let rows = migration_stands()
  assert list.all([24_284, 18_515, 24_294], fn(creature) {
    stands_of(rows, creature) != []
  })
    as "the three units stand"
  assert hidden_from(24_284, 22, []) as "a Fuse without quest 5577"
  assert !hidden_from(24_284, 22, [quest_support.untouched(quest_id: 5577)])
    as "a Fuse with quest 5577"
  assert hidden_from(18_515, 22, [])
    as "the Stinger Transport without quest 4930"
  assert !hidden_from(18_515, 22, [
    quest_support.active(
      quest_id: 4930,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask: 0b1,
      progress: [1, 0],
    ),
  ])
    as "the Stinger Transport with quest 4930 at its second goal"
  assert hidden_from(24_294, 21, []) as "the pearls below level 22"
  assert !hidden_from(24_294, 22, []) as "the pearls at level 22"
}

/// The connection of a character of `faction` whose log holds the quest, accepted, which
/// sees the started static objects of these creatures where the player stands, as units 100
/// and up in order of spawn: the connection, and each unit's id and checklist index.
fn seeing_the_stands(
  quest quest: Int,
  faction faction: Int,
  creatures creatures: List(Int),
) -> #(game_connection.State, List(#(Int, Int))) {
  let tables = character_tables.content_tables()
  let rows =
    list.filter(migration_stands(), fn(row) {
      list.contains(creatures, row.creature_id)
    })
  let selection =
    spawn_support.selection_of(
      tables:,
      rows:,
      kinds: spawn_support.kinds(),
      sets: creature_set.none(),
    )
  let objects: List(StaticObject) =
    dict.values(selection.worlds)
    |> list.flat_map(fn(world) { dict.values(world.objects) })
    |> list.sort(fn(first, second) {
      let SpawnId(first_number) = first.id
      let SpawnId(second_number) = second.id
      int.compare(first_number, second_number)
    })
  let seen =
    list.index_map(objects, fn(object, index) {
      #(
        StaticObject(..object, place: connection_support.entry_place()),
        100 + index,
      )
    })
  let #(state, _) =
    connection_support.entered_as_with_quests_on(
      tables: connection_support.settings().tables,
      character: Character(
        ..connection_support.world_character(),
        level: 25,
        faction_id: faction,
      ),
      quests: [quest_support.accepted(quest_id: quest, progress: [0])],
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: connection_support.sent_by_the_map(
        ObjectsSeen(
          units: list.map(seen, fn(one) {
            spawn_support.seen(object: one.0, unit_id: one.1)
          }),
        ),
      ),
    )
  #(state, list.map(seen, fn(one) { #(one.1, { one.0 }.checklist_index) }))
}

/// The use (0x97) of each of these units in turn, each run to the go of its cast: the
/// connection after and the 0x361 and 0x35c frames written.
fn used(
  state: game_connection.State,
  units: List(Int),
  from from: Int,
) -> #(game_connection.State, List(#(Int, BitArray))) {
  list.index_fold(units, #(state, []), fn(run, unit_id, nth) {
    let #(state, frames) = run
    let ms = { from + nth } * 10_000
    let assert Ok(body) =
      cast_activate.encode(CastActivate(
        client_cast_id: from + nth,
        target_unit_id: unit_id,
      ))
      as "the message fits"
    let #(state, pressed) =
      connection_support.at(
        state:,
        ms:,
        event: OwnEvent(
          step.Read(connection_support.world_message(
            message_id: cast_activate.message_id,
            body:,
          )),
        ),
      )
    let #(state, steps) =
      connection_support.casts_run(
        state:,
        pending: connection_support.cast_timers(steps: [pressed], ms:),
        until_ms: ms + 9000,
        steps: [pressed],
      )
    let more =
      list.flat_map(steps, fn(taken) { connection_support.written(taken:) })
      |> list.map(fn(frame) { #(frame.message_id, frame.body) })
      |> list.filter(fn(frame) { frame.0 == 0x0361 || frame.0 == 0x035C })
    #(state, list.append(frames, more))
  })
}

/// The 0x361 of a checklist after each of these indexes is counted in turn, the bits held
/// growing, then the quest Achieved.
fn counted_to_achieved(
  quest: Int,
  indexes: List(Int),
) -> List(#(Int, BitArray)) {
  let #(_, frames) =
    list.map_fold(indexes, 0, fn(mask, index) {
      let mask = int.bitwise_or(mask, int.bitwise_shift_left(1, index))
      #(
        mask,
        message_support.quest_progress_frame(quest:, index: 0, progress: mask),
      )
    })
  list.append(frames, [message_support.quest_state_frame(quest:, state: 2)])
}

/// The turn-in of the Achieved quest at the creature shown: the store is asked to save it
/// Completed, and the client is told state 3.
fn handed_in(
  state: game_connection.State,
  quest quest: Int,
  receiver receiver: Int,
) -> Nil {
  let #(state, _) =
    connection_support.feed(
      state:,
      event: quest_walker_support.creature_appears(creature_id: receiver),
    )
  let #(state, taken) =
    connection_support.read(
      state:,
      bytes: quest_turn_in_support.turn_in_of(quest_id: quest),
    )
  let assert AskStore(Items(TurnInQuest(quests:, ..))) =
    connection_support.ask_request(taken)
    as "the turn-in is the store's ask"
  assert list.any(quests, fn(row) {
    case row {
      CompletedRow(quest_id:, ..) -> quest_id == quest
      _ -> False
    }
  })
    as "the quest is saved Completed"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          ForItems(TurnedIn(credits: 0, made: [], account_currencies: [])),
        ),
      ),
    )
  assert list.any(connection_support.written(answered), fn(frame) {
    #(frame.message_id, frame.body)
    == message_support.quest_state_frame(quest:, state: 3)
  })
    as "opcode.0x35c: the quest in state 3"
}

pub fn redmoons_ruin_is_finished_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  // QuestObjective 8222 counts 6 of the ten Fuses of TargetGroup 2578. Creature2 24363,
  // Young Migisi, receives quest 5577.
  let #(state, units) =
    seeing_the_stands(quest: 5577, faction: exile, creatures: fuses)
  assert list.length(units) == 10 as "the ten Fuses start"
  let #(lit, seventh) = list.split(list.take(units, 7), 6)
  let #(state, frames) =
    used(state, list.map(lit, fn(unit) { unit.0 }), from: 1)
  assert frames == counted_to_achieved(5577, list.map(lit, fn(unit) { unit.1 }))
    as "opcode.0x361 for each of six Fuses, then 0x35c 2"
  let #(state, after) =
    used(state, list.map(seventh, fn(unit) { unit.0 }), from: 7)
  assert after == [] as "a seventh Fuse changes nothing"
  handed_in(state, quest: 5577, receiver: 24_363)
}

pub fn a_demonstration_of_will_is_finished_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  // QuestObjective 7894 counts 8 of Creature2 22733. Creature2 22508, Agent Lex, receives
  // quest 5375.
  let #(state, units) =
    seeing_the_stands(quest: 5375, faction: dominion, creatures: [charge])
  let assert [first, ..rest] = units as "the charges start"
  assert list.length(rest) == 7 as "eight charges"
  let #(state, once) = used(state, [first.0], from: 1)
  assert once
    == [
      message_support.quest_progress_frame(
        quest: 5375,
        index: 0,
        progress: int.bitwise_shift_left(1, first.1),
      ),
    ]
    as "the first charge counts"
  let #(state, again) = used(state, [first.0], from: 2)
  assert again == [] as "a second use of the charge does not count"
  let #(state, frames) =
    used(state, list.map(rest, fn(unit) { unit.0 }), from: 3)
  let assert [_, ..expected] =
    counted_to_achieved(5375, list.map(units, fn(unit) { unit.1 }))
  assert frames == expected
    as "opcode.0x361 for each other charge, then 0x35c 2"
  handed_in(state, quest: 5375, receiver: 22_508)
}
