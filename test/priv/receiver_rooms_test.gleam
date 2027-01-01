//// The two closed rooms under the capitals where the ten quests of Drusera are handed in, and
//// the two quests that open their chain. Expected values come from these places.
//// - Quest2 10096 (Exile) and 10097 (Dominion) are level 15 communicator quests (flags 4 and
////   8: they come by the communicator and any receiver that is not Hostile takes them back).
////   Their goals are QuestObjective 19311, 19312, 19314, 19313 and 19315 to 19318: reach the
////   marker (type 22, WorldLocation2 50601 and 50602), talk to Creature2 71580 or 71582
////   (type 3, at 50601 and 50616), use the portal 71609 or 71610 (type 12), and make the way
////   through the Alpha Sanctum (type 5, with no creature in its data).
//// - CommunicatorMessages 7756 and 7757 (flags 0, so the client fires them itself) deliver
////   the quests to a player of level 15 and that side who holds no state of them.
//// - The portals' activate spells (Spell4 82280 and 82281, Spell4Base 57724 and 57725) ask
////   yes or no (ClientSideInteraction 1318 and 1319), and their anim state prerequisites
////   (38455 and 38456) name the last two goals.
//// - The receivers of the hand-in by communicator are Creature2 71301 and 71302.
//// - The receivers in the rooms are Creature2 61412 (Wellspring, Exile) and 61415
////   (Takigurian, Dominion): their `questIdReceive` columns name 8869, 8872, 9084, 9086 and
////   9088, and 8870, 8873, 9085, 9089 and 9090.
//// - Takigurian stands at WorldLocation2 45954 (WorldZone 4367), where two pages of the
////   retail record put the Chancellor; display 34802, outfit 9057 and faction 170 are the
////   client's rows, and the facing of half a circle is a guess. The three doors under Illium
////   stand on the props 11025186787875, 4608505647653 and 10801848488483 of the client's map
////   (faction 219).
//// - The doors and their landings are those of the exit tests (`zone_exit_test`). 61412,
////   62142, 62159 and 62188 are stands of the world database.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn} as quest_turn_in_message
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/map/objective_spawn
import genesis_prime/platform/step/step.{Now}
import genesis_prime/platform/store/store
import genesis_prime/root/content/zone_exit as content_zone_exit
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/copies
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/shown
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import root/unit_take_support
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/facts_support
import support/fixture_tables
import support/portal_support
import support/quest_request_support
import support/quest_support
import support/quest_walker_support
import support/whole_data
import support/zone_exit_support
import tools/owned_test
import unit/life/player_life_support
import unitest

const wellspring = 61_412

const takigurian = 61_415

/// A press of one door of a round trip: the door, and what its landing has in its room, each
/// with the metres it stands within.
type Hop {
  Hop(door: Int, room: List(#(Int, Float)))
}

pub fn each_side_can_reach_its_receiver_and_come_back_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let world = collect.places_and_world_database()
  let assert Ok(exits) =
    content_zone_exit.rows(content_support.connect(database: world.database))
    as "the query ran"
  // #(the capital's WorldZone, the way in from the capital and back)
  list.each(
    [
      #(122, [
        Hop(62_142, [#(62_159, 20.0), #(wellspring, 100.0)]),
        Hop(62_159, [#(62_142, 5.0)]),
      ]),
      #(2191, [
        Hop(62_188, [#(62_186, 20.0)]),
        Hop(62_186, [#(62_187, 10.0), #(takigurian, 35.0)]),
        Hop(62_187, [#(62_189, 20.0)]),
        Hop(62_189, [#(62_188, 5.0)]),
      ]),
    ],
    fn(side) {
      let #(capital, hops) = side
      let landings =
        list.map(hops, fn(hop) {
          let assert [exit] =
            list.filter(exits, fn(row) { row.creature_id == hop.door })
            as { "the door leads somewhere: " <> int.to_string(hop.door) }
          let place = marker(tables: world.tables, id: exit.world_location2_id)
          list.each(hop.room, fn(near) {
            let #(creature, metres) = near
            let stand = stand_of(rows: world.stored, creature:)
            assert stand.world_id == start_place.world_id(place)
              && distance_squared(row: stand, place:) <=. metres *. metres
              && float.absolute_value(stand.y -. start_place.y(place)) <=. 6.0
              as {
                int.to_string(creature)
                <> " is in the room of "
                <> int.to_string(hop.door)
                <> "'s landing"
              }
          })
          place
        })
      let assert Ok(last) = list.last(landings) as "the way has doors"
      assert list.contains(
        top_zone.chain(world.tables, start_place.world_zone_id(last)),
        capital,
      )
        as "the last door leads to the capital"
    },
  )
}

pub fn the_dominion_receiver_stands_at_the_clients_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let stand = stand_of(rows: place_stands(), creature: takigurian)
  let place = marker(tables:, id: 45_954)
  assert #(stand.world_id, stand.area_id) == #(22, 4367)
  assert at(
    stand,
    start_place.x(place),
    start_place.y(place),
    start_place.z(place),
  )
    as "at the client's place"
  assert close(stand.rotation_x, 3.1416) as "turned half a circle"
  assert #(stand.display_info_id, stand.outfit_info_id, stand.faction_id)
    == #(34_802, 9057, 170)
}

pub fn the_three_enigma_doors_stand_on_their_props_test() -> Nil {
  use <- owned_test.run(60_000)
  let stands = place_stands()
  // #(the door, x, y, z, its rotation, its prop, its display)
  list.each(
    [
      #(
        62_186,
        -3153.83,
        -1034.367,
        -1781.568,
        3.0014,
        11_025_186_787_875,
        24_059,
      ),
      #(
        62_187,
        -3253.91,
        -1026.505,
        -1791.011,
        -0.1402,
        4_608_505_647_653,
        24_059,
      ),
      #(
        62_189,
        -3156.048,
        -1037.313,
        -1760.541,
        -3.1416,
        10_801_848_488_483,
        29_763,
      ),
    ],
    fn(door) {
      let #(creature, x, y, z, rotation, prop, display) = door
      let stand = stand_of(rows: stands, creature:)
      assert stand.world_id == 22
      assert at(stand, x, y, z) as "on its prop"
      assert close(stand.rotation_x, rotation) as "turned as the prop's door"
      assert #(stand.world_object_id, stand.display_info_id, stand.faction_id)
        == #(prop, display, 219)
    },
  )
}

pub fn the_dominion_receiver_takes_its_five_quests_test() -> Nil {
  use <- owned_test.run(60_000)
  takes_its_quests(
    tables: character_tables.shared(),
    faction: 166,
    receiver: stand_of(rows: place_stands(), creature: takigurian),
    quest_ids: [8870, 8873, 9085, 9089, 9090],
  )
}

pub fn the_exile_receiver_takes_its_five_quests_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let world = collect.places_and_world_database()
  takes_its_quests(
    tables: world.tables,
    faction: 167,
    receiver: stand_of(rows: world.stored, creature: wellspring),
    quest_ids: [8869, 8872, 9084, 9086, 9088],
  )
}

/// The stored stands of the migrations and the place files.
fn place_stands() -> List(Row) {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  content_support.stored_spawns(database:)
}

/// The one stored stand of the creature.
fn stand_of(rows rows: List(Row), creature creature: Int) -> Row {
  let assert [row] = list.filter(rows, fn(row) { row.creature_id == creature })
    as { "one stored stand of " <> int.to_string(creature) }
  row
}

fn close(one: Float, other: Float) -> Bool {
  float.loosely_equals(one, with: other, tolerating: 0.01)
}

fn at(row: Row, x: Float, y: Float, z: Float) -> Bool {
  close(row.x, x) && close(row.y, y) && close(row.z, z)
}

/// Each quest, held Achieved, is turned in beside the receiver, and refused out of its reach.
fn takes_its_quests(
  tables tables: table_store.Tables,
  faction faction: Int,
  receiver receiver: Row,
  quest_ids quest_ids: List(Int),
) -> Nil {
  list.each(quest_ids, fn(quest_id) {
    let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
      as "the tables hold the quest"
    let achieved =
      quest_support.active(
        quest_id:,
        state: 2,
        placeholder: 0,
        tracked: False,
        done_mask: int.bitwise_shift_left(1, list.length(quest.objectives)) - 1,
        progress: list.map(quest.objectives, fn(objective) { objective.count }),
      )
    let #(player, rules) =
      driver.a_player_of_faction(tables:, faction:, level: 50, quests: [
        achieved,
      ])
    // The dialog chooses one of the quest's rewards: the test sends each until one is taken.
    let rewards =
      quest2_reward.all(tables)
      |> list.filter(fn(reward) { reward.quest2_id == quest_id })
      |> list.map(fn(reward) { reward.id })
    let turned_in = fn(metres) {
      list.map(rewards, fn(reward_id) {
        let assert Ok(body) =
          quest_turn_in_message.encode(QuestTurnIn(
            quest_id:,
            reward_id:,
            by_communicator: 0,
          ))
          as "the turn-in fits its fields"
        let #(_, outs) =
          driver.steps(state: player.character, rules:, messages: [
            character_message.Forwarded(
              seq: 1,
              intent: intent_character.QuestTurnedIn(
                turn_in: character_intent_support.turn_in(body:),
              ),
              facts: beside(receiver:, metres:),
            ),
          ])
        outs
      })
    }
    assert rewards != [] as "the quest offers a choice"
    assert list.any(turned_in(2.0), asks_the_store)
      as { "handed in beside the receiver: " <> int.to_string(quest_id) }
    let far = turned_in(40.0)
    assert !list.any(far, asks_the_store) as "refused out of reach"
    assert list.any(list.flat_map(far, driver.warnings), string.contains(
      _,
      "no shown creature that receives it",
    ))
      as "because the receiver is not in reach"
  })
}

fn asks_the_store(outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Ask(request: store.Items(store.TurnInQuest(..)), ..) -> True
      _ -> False
    }
  })
}

/// The facts of a player `metres` along x from the receiver, shown it.
fn beside(receiver receiver: Row, metres metres: Float) -> unit_facts.Facts {
  let assert Ok(there) = spawn.row_place(row: receiver)
    as "the stand is a place of a world"
  let picture =
    quest_walker_support.creature(
      creature_id: receiver.creature_id,
      gap: 1.0,
      alive: True,
      hostile: False,
    )
    |> dict.map_values(fn(_, unit) {
      case unit {
        shown.ShownCreature(..) ->
          shown.ShownCreature(
            ..unit,
            faction_id: receiver.faction_id,
            path: creature_path.Standing(at: there),
          )
        _ -> unit
      }
    })
  shown.facts(
    picture:,
    addresses: dict.new(),
    life: player_life_support.alive(),
    control: facts_support.free(),
    place: start_place.moved(
      place: there,
      x: start_place.x(there) +. metres,
      y: start_place.y(there),
      z: start_place.z(there),
    ),
    own_unit_id: facts_support.own_unit_id,
    now_ms: 0,
  )
}

/// One side of the quest that opens Drusera's chain.
type Opening {
  Opening(
    quest_id: Int,
    faction: Int,
    call_row_id: Int,
    reach_marker: Int,
    talker: Int,
    talk_marker: Int,
    portal: Int,
    portal_spell4_base_id: Int,
  )
}

const openings = [
  Opening(
    quest_id: 10_096,
    faction: 167,
    call_row_id: 7756,
    reach_marker: 50_601,
    talker: 71_580,
    talk_marker: 50_601,
    portal: 71_609,
    portal_spell4_base_id: 57_724,
  ),
  Opening(
    quest_id: 10_097,
    faction: 166,
    call_row_id: 7757,
    reach_marker: 50_602,
    talker: 71_582,
    talk_marker: 50_616,
    portal: 71_610,
    portal_spell4_base_id: 57_725,
  ),
]

pub fn the_alpha_sanctum_quests_can_be_finished_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let world = collect.places_and_world_database()
  let placed = collect.placed_beside(world:, stored: world.stored)
  let assert Ok(rows) =
    content_zone_exit.rows(content_support.connect(database: world.database))
    as "the query ran"
  let assert Ok(exits) = zone_exit.select(rows:, tables: world.tables)
    as "the load takes the migration's rows"
  let tables = zone_exit_support.over(tables: world.tables, exits:)
  let units = list.append(world.stored, objective_spawn.rows_of(placed))
  list.each(openings, finished(_, tables:, units:))
}

/// The opening quest of one side, from the call to the hand-in, by the rules of the character
/// and of its unit.
fn finished(
  opening: Opening,
  tables tables: table_store.Tables,
  units units: List(Row),
) -> Nil {
  let quest_id = opening.quest_id
  let #(player, rules) =
    driver.a_player_of_faction(
      tables:,
      faction: opening.faction,
      level: 15,
      quests: [],
    )
  let state = called(opening, state: player.character, rules:)

  // The marker, reached.
  let state =
    arrived(state:, rules:, at: marker(tables:, id: opening.reach_marker))
  assert progress(state:, quest_id:) == [1, 0, 0, 0] as "the marker counts"

  // The talk, at the stored stand by its marker.
  let assert [talker] =
    list.filter(units, fn(row) { row.creature_id == opening.talker })
    as "the one to talk to stands once"
  let near = marker(tables:, id: opening.talk_marker)
  assert talker.world_id == start_place.world_id(near)
    && distance_squared(row: talker, place: near) <. 900.0
    as "it stands by the goal's marker"
  let state =
    counted(
      state:,
      rules:,
      facts: facts_support.none(),
      event: objective_event.TalkedTo(
        target: quest_support.unit_of(creature: opening.talker),
        checklist_index: 0,
      ),
    )
  assert progress(state:, quest_id:) == [1, 1, 0, 0] as "the talk counts"

  // The portal the server stands at the marker, pressed and answered yes.
  let assert [portal] =
    list.filter(units, fn(row) { row.creature_id == opening.portal })
    as "the portal stands once"
  let near = marker(tables:, id: opening.reach_marker)
  assert portal.world_id == start_place.world_id(near)
    && distance_squared(row: portal, place: near) <. 900.0
    as "the portal stands by the goals' marker"
  let settings = UnitSettings(..world_entry_support.unit_settings(), tables:)
  let there =
    start_place.moved(place: near, x: portal.x, y: portal.y, z: portal.z)
  let facts = unit_facts.Facts(..facts_support.none(), place: there)
  let beside = fn(state) { beside_portal(opening:, state:, portal:, there:) }
  let #(state, released) =
    pressed_portal(
      opening:,
      state:,
      rules:,
      facts:,
      unit: beside(state),
      settings:,
    )
  assert progress(state:, quest_id:) == [1, 1, 1, 0]
    as "one press counts one goal"
  assert released == [portal_support.portal_unit]
    as "the used portal is taken out of sight"

  // Until the map shows it again there is nothing to press.
  let #(unseeing, _) =
    viewers.map_sent(
      entered: beside(state),
      unit_settings: settings,
      now: Now(monotonic_ms: 0, filetime: 0),
      notice: map_message.ObjectsUnseen(unit_ids: [portal_support.portal_unit]),
    )
  let #(_, outs) =
    portal_support.pressed(
      unit: unseeing,
      client_cast_id: 2,
      unit_settings: settings,
    )
  assert portal_support.confirmed(outs:) == [] && used(outs) == []
    as "a press before the portal is back counts nothing"

  // Back after its release time, it is pressed again.
  let #(state, _) =
    pressed_portal(
      opening:,
      state:,
      rules:,
      facts:,
      unit: beside(state),
      settings:,
    )
  assert progress(state:, quest_id:) == [1, 1, 1, 1]
    as "the second press counts"
  assert quest_log.stored_state(log: state.quests, quest_id:) == 2
    as "the quest is Achieved"

  handed_in(opening, state:, rules:)
}

/// The call of the communicator and the accept: the client fires the row itself once its
/// conditions hold, mentions the quest and accepts it.
fn called(
  opening: Opening,
  state state: character.State,
  rules rules: Rules,
) -> character.State {
  let quest_id = opening.quest_id
  let assert [row] =
    list.filter(
      communicator.delivering_rows(tables: rules.tables, quest_id:),
      fn(row) { row.id == opening.call_row_id },
    )
    as "the call's row delivers the quest"
  assert row.flags == 0 as "the client fires it, so the server sends none"
  assert #(row.min_level, row.faction_id) == #(15, opening.faction)
    as "it rings at level 15 for its side"
  assert communicator.quest_state_holds(
    view: quest_log.view(log: state.quests),
    quest_id: row.quest00,
    wanted: row.state00,
    tables: rules.tables,
  )
    as "and for a player who holds no state of the quest"
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: character_intent_support.quest_mention_of(quest_id),
        facts: facts_support.none(),
      ),
    ])
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      quest_request_support.accepting(quest_id:, facts: facts_support.none()),
    ])
  assert quest_log.stored_state(log: state.quests, quest_id:) == 1
    as "the quest is accepted from the call"
  state
}

/// The hand-in by the communicator, which the store is asked to save.
fn handed_in(
  opening: Opening,
  state state: character.State,
  rules rules: Rules,
) -> Nil {
  let quest_id = opening.quest_id
  let assert Ok(body) =
    quest_turn_in_message.encode(QuestTurnIn(
      quest_id:,
      reward_id: 0,
      by_communicator: 1,
    ))
    as "the turn-in fits its fields"
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Forwarded(
        seq: 9,
        intent: intent_character.QuestTurnedIn(
          turn_in: character_intent_support.turn_in(body:),
        ),
        facts: facts_support.none(),
      ),
    ])
  assert driver.warnings(outs) == [] as "the hand-in is not declined"
  let #(after, _) =
    driver.steps(state: after, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(
            answer: store.TurnedIn(credits: 0, made: [], account_currencies: []),
          ),
        ),
      ),
    ])
  assert quest_log.stored_state(log: after.quests, quest_id:) == 3
    as "the quest is Completed"
}

fn marker(tables tables: table_store.Tables, id id: Int) -> Place {
  let assert Ok(row) = world_location2.get(tables:, id: WorldLocation2Id(id))
    as "the client holds the marker"
  let assert Ok(place) = start_place.of_row(row:)
    as "the marker is a place of a world"
  place
}

fn distance_squared(row row: Row, place place: Place) -> Float {
  let east = row.x -. start_place.x(place)
  let south = row.z -. start_place.z(place)
  east *. east +. south *. south
}

fn progress(state state: character.State, quest_id quest_id: Int) -> List(Int) {
  quest_support.progress_of(log: state.quests, quest_id:)
}

/// The state after the unit told the character the player's place.
fn arrived(
  state state: character.State,
  rules rules: Rules,
  at at: Place,
) -> character.State {
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Event(
        from: state.unit,
        facts: unit_facts.Facts(..facts_support.none(), place: at),
        event: character_message.Moved,
      ),
    ])
  state
}

/// The state after the unit told the character to count `event`.
fn counted(
  state state: character.State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  event event: objective_event.Event,
) -> character.State {
  let #(state, _) = count_of(state:, rules:, facts:, event:)
  state
}

fn count_of(
  state state: character.State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  event event: objective_event.Event,
) -> #(character.State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Event(
      from: state.unit,
      facts:,
      event: character_message.Counted(event:),
    ),
  ])
}

/// A ready player of the side at the portal, shown it, with the character's quests.
fn beside_portal(
  opening opening: Opening,
  state state: character.State,
  portal portal: Row,
  there there: Place,
) -> unit_state.State {
  let #(_, entered) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: world_entry_support.character(
        class: 1,
        faction: opening.faction,
        level: 15,
      ),
    )
  let unit =
    unit_state.State(
      ..entered,
      entered_at: there,
      movement: movement.entered(place: there),
      readiness: readiness.ClientReady,
      copies: copies.Copies(
        ..entered.copies,
        quests: copy.Quests(
          view: quest_log.view(log: state.quests),
          held_buttons: set.new(),
        ),
      ),
    )
  portal_support.seeing_as(
    unit:,
    unit_id: portal_support.portal_unit,
    spawn: collect.number_of(portal),
    creature_id: opening.portal,
    place: there,
  )
}

/// The press of the portal, its question answered yes, and what the unit tells counted by the
/// character: the state after, and the units the character takes out of sight.
fn pressed_portal(
  opening opening: Opening,
  state state: character.State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  unit unit: unit_state.State,
  settings settings: UnitSettings,
) -> #(character.State, List(Int)) {
  let #(asking, outs) =
    portal_support.pressed(unit:, client_cast_id: 1, unit_settings: settings)
  let assert [cast_id] = portal_support.confirmed(outs:)
    as "the press of the portal asks its question"
  let #(_, outs) =
    unit_take_support.take_under(
      state: asking,
      monotonic_ms: 0,
      unit_settings: settings,
      input: unit_input.Intended(
        intent: intent_unit.Casting(
          cast: intent_unit.Answered(answer: ClientSideInteractionResult(
            cast_id:,
            result: interaction_result.Succeeded,
            spell4_base_id_plus_one: opening.portal_spell4_base_id + 1,
          )),
        ),
      ),
    )
  let assert [event] = used(outs) as "the yes tells the use once"
  let #(state, outs) = count_of(state:, rules:, facts:, event:)
  let released =
    list.filter_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.TellMap(told: map_message.Released(unit_id:), ..)) ->
          Ok(unit_id)
        _ -> Error(Nil)
      }
    })
  #(state, released)
}

/// The uses the unit tells its character among `outs`.
fn used(outs: List(unit_out.Out)) -> List(objective_event.Event) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.ToCharacter(character_message.Event(
        event: character_message.Counted(objective_event.Used(..) as event),
        ..,
      )) -> Ok(event)
      _ -> Error(Nil)
    }
  })
}
