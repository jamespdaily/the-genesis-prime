//// The activate cast on a running game connection: the map tells the connection which static
//// objects its player sees (`ObjectsSeen`), and the player's 0x97 right-click of one is
//// taken from the bytes to the cast rule. Expected values come from these places:
//// - `opcode.0x262`: the unit's creature id, place and display come from the object's 0x262.
//// - Creature2DisplayInfo 25703 (the Seaspine Mollusk's display) hitRadius 1.0, row 21397
////   hitRadius 2.0, Race 1 hitRadius 1.2: the edge of each unit the range is held to.
//// - Creature2 26462: activateSpellMaxRange 3.0, and its activate spell 1817 behind Prerequisite
////   9358, which a player with no challenge record passes.
//// - `opcode.0x97`: the message is the client's cast id and the unit; the client's cast id 0 is
////   refused by the client's own sender, so the connection ends.
//// - `opcode.0x7fd` and `opcode.0x7fc`: the caster is written a confirmation of a started cast
////   and a refusal of one that is not.
//// - Creature2 22493, Infestation's vent: activate spell 42366, range 5.0, behind Prerequisite
////   7393 (`Prerequisite.7393`): goal 228 open and the vent's bit of it clear
////   (`0x1404a0650`).
//// - Creature2 73605, the Departures Terminal: activateSpellCastTime 0, activate spell 34681,
////   Spell4Base 20651 of castMethod 5.
//// - `opcode.0x805` and `opcode.0x7f4`: the client's answer 1 to its interaction is followed
////   by the server's go and finish.
//// - Creature2 8047: activateSpellCastTime 0, activate spell 5725 (Spell4Base 5020 of castMethod 1;
////   channelInitialDelay 0, channelMaxTime 3000, channelPulseTime 2999), `cast.channel_sequence`:
////   the channel's last go comes before its finish.
//// - Creature2 32852, Varonia Cazalon: activateSpellCastTime 0, activate spell 48373 whose six
////   type 76 rows 122321 to 122326 aim at the caster, each with a delayTime;
////   `Spell4Effects.effectType.76`: the client swaps and restores the visual itself, so the
////   server writes no 0x933.

import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Succeeded,
}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_go
import genesis_prime/data/table/id.{
  Creature2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/link/routing
import genesis_prime/map/message.{ObjectsSeen} as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/static_object.{type Created, StaticObject}
import genesis_prime/shared/public_event/news as public_event_news
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange.{type Request}
import gleam/int
import gleam/list
import gleam/option
import shared/creature/spawn_support
import shared/player/departures_support
import shared/quest/prerequisite_support
import support/connection_rule_support as support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table
import support/quest_support
import support/vendor_support
import tools/owned_test

const mollusk_display = 25_703

const display_of_radius_2 = 21_397

const nearby = 5000

const too_far_for_a_small_radius = 5001

const with_a_big_radius = 5002

const clients_cast_id = 9

/// A send to the player's unit as a test hands it to the connection.
type Delivery =
  step.Event(step.ConnectionEvent(exchange.Message, exchange.Answer))

/// A Seaspine Mollusk (Creature2 26462) as unit `unit_id`, `east` units east of the player,
/// shown with the display row.
fn mollusk(
  unit_id unit_id: Int,
  east east: Float,
  display display: Int,
) -> #(SpawnId, Created) {
  spawn_support.seen(
    object: StaticObject(
      ..spawn_support.holoring(
        number: unit_id,
        place: departures_support.east_of_the_player(east:),
      ),
      creature_id: Creature2Id(26_462),
      display_info_id: display,
    ),
    unit_id:,
  )
}

/// The bytes of the client's 0x97 right-click of `unit_id`, inside the client's 0x038C.
fn right_click_bytes(
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
) -> BitArray {
  let assert Ok(body) =
    cast_activate.encode(CastActivate(client_cast_id:, target_unit_id: unit_id))
    as "the message fits"
  connection_support.world_message(message_id: cast_activate.message_id, body:)
}

/// The connection's player has seen the three mollusks of the tests.
fn seeing_three_mollusks() -> game_connection.State {
  let #(state, _) =
    connection_support.feed(
      connection_support.in_world(),
      connection_support.sent_by_the_map(
        ObjectsSeen(units: [
          mollusk(unit_id: nearby, east: 5.0, display: mollusk_display),
          mollusk(
            unit_id: too_far_for_a_small_radius,
            east: 6.0,
            display: mollusk_display,
          ),
          mollusk(
            unit_id: with_a_big_radius,
            east: 6.0,
            display: display_of_radius_2,
          ),
        ]),
      ),
    )
  state
}

/// The ids of the frames the right-click of `unit_id` writes to its player.
fn written_by_the_click(unit_id unit_id: Int) -> List(Int) {
  let #(_, taken) =
    connection_support.read(
      state: seeing_three_mollusks(),
      bytes: right_click_bytes(client_cast_id: clients_cast_id, unit_id:),
    )
  connection_support.written_ids(taken)
}

const confirmed_start = [0x07FD]

const refused_start = [0x07FC]

pub fn objects_seen_hold_creature_place_and_radius_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 26462's activateSpellMaxRange is 3.0, so the cast starts when the gap between
  // the player's edge and the object's is 3.0 or less. The player's radius is Race 1's 1.2.
  assert written_by_the_click(unit_id: nearby) == confirmed_start
    as "opcode.0x262: the object's creature (26462: Prerequisite 9358 passes, spell 1817) and its place (5.0 east) reach the picture; the gap is 5.0 - 1.2 - 1.0 = 2.8 for display 25703's hitRadius 1.0, within 3.0"
  assert written_by_the_click(unit_id: too_far_for_a_small_radius)
    == refused_start
    as "the same object 6.0 east is 6.0 - 1.2 - 1.0 = 3.8 away: out of the creature's 3.0, refused (TargetRangeMax)"
  assert written_by_the_click(unit_id: with_a_big_radius) == confirmed_start
    as "6.0 east with display 21397's hitRadius 2.0 is 6.0 - 1.2 - 2.0 = 2.8 away: the display's own hit radius reaches the picture"
}

pub fn activate_frame_reaches_the_cast_rule_test() -> Nil {
  use <- owned_test.run(10_000)
  assert routing.route(
      routing.AtWorld,
      routing.InsideWorldMessage,
      cast_activate.message_id,
    )
    == Ok(routing.Activation)
    as "opcode.0x97: a 0x97 inside 0x038C is the activation row in the world"
  let #(_, taken) =
    connection_support.read(
      state: seeing_three_mollusks(),
      bytes: right_click_bytes(client_cast_id: clients_cast_id, unit_id: nearby),
    )
  let confirmations: List(Frame) =
    list.filter(
      connection_support.heard(taken:, cipher: connection_support.keyed()),
      fn(frame) { frame.message_id == spell_cast_confirmed.message_id },
    )
  let assert [confirmed] = confirmations
    as "the bytes of a 0x97 to the running connection give one 0x7fd"
  let assert Ok(confirmed) = spell_cast_confirmed.decode(confirmed.body)
  assert confirmed.client_cast_id == clients_cast_id
    && confirmed.primary_target_unit_id == nearby
    as "opcode.0x97: the confirmation answers the client's cast id and names the unit"
  let #(_, ended) =
    connection_support.read(
      state: seeing_three_mollusks(),
      bytes: right_click_bytes(client_cast_id: 0, unit_id: nearby),
    )
  assert option.is_some(support.asked(ended))
    as "opcode.0x97: the client never sends cast id 0, so the connection ends, and a connection with a player in the world saves its place first (an ask of the store)"
  assert connection_support.written_ids(ended) == []
    as "nothing is written to the client on the way out"
  assert list.length(support.logs_of(step: ended, level: step.LogError)) == 1
    as "the end is logged once as an error with the refusal's own words"
}

/// The Departures Terminal (Creature2 73605) as unit `nearby`, 3.0 east of the player.
fn terminal() -> #(SpawnId, Created) {
  object_to_the_east(creature_id: 73_605, east: 3.0)
}

/// An object of this creature as unit `nearby`, this far east of the player.
fn object_to_the_east(
  creature_id creature_id: Int,
  east east: Float,
) -> #(SpawnId, Created) {
  spawn_support.seen(
    object: StaticObject(
      ..spawn_support.holoring(
        number: nearby,
        place: departures_support.east_of_the_player(east:),
      ),
      creature_id: Creature2Id(creature_id),
      display_info_id: mollusk_display,
    ),
    unit_id: nearby,
  )
}

/// The quest that makes the Departures Terminal offered. Its Prerequisite 41793 (the objective 1
/// of quest 10528 open, or quest 10528 in state 2 or 3) is the anim prerequisite column, so the
/// client offers the terminal only to a player whose objective 1 of quest 10528 is open: the
/// quest here is Accepted with objective 0 done.
fn the_terminals_quest() -> QuestRow {
  quest_support.active(
    10_528,
    state: 1,
    placeholder: 0,
    tracked: False,
    done_mask: 1,
    progress: [1, 0, 0, 0, 0],
  )
}

fn terminal_clicked_and_answered(
  entered entered: game_connection.State,
) -> #(ConnectionStep(Request), ConnectionStep(Request)) {
  clicked_and_answered(
    entered:,
    object: terminal(),
    spell4_base_id_plus_one: 20_652,
  )
}

/// Creature2 50989 as unit `nearby`, 1.0 east of the player: a quest object of quests 8025
/// and 8848 whose activate spell 51348 (castMethod 5) holds a Fluff row (Spell4Effects
/// 121560, 6,500 ms) on the used unit beside its Activate row 120899.
fn fluff_object() -> #(SpawnId, Created) {
  object_to_the_east(creature_id: 50_989, east: 1.0)
}

/// The player in the world sees the object, right-clicks it, and the client answers the
/// interaction 1: the step of the right-click and the step of the answer.
fn clicked_and_answered(
  entered entered: game_connection.State,
  object object: #(SpawnId, Created),
  spell4_base_id_plus_one spell4_base_id_plus_one: Int,
) -> #(ConnectionStep(Request), ConnectionStep(Request)) {
  let #(seeing, _) =
    connection_support.feed(
      entered,
      connection_support.sent_by_the_map(ObjectsSeen(units: [object])),
    )
  let #(clicked, started) =
    connection_support.read(
      state: seeing,
      bytes: right_click_bytes(client_cast_id: clients_cast_id, unit_id: nearby),
    )
  assert connection_support.written_ids(started) == confirmed_start
    as "opcode.0x7fd.csi: the right-click of the object writes the start, and no go: the cast waits for the client's answer"
  let assert [confirmed] =
    list.filter(
      connection_support.heard(
        taken: started,
        cipher: connection_support.keyed(),
      ),
      fn(frame) { frame.message_id == spell_cast_confirmed.message_id },
    )
  let assert Ok(confirmed) = spell_cast_confirmed.decode(confirmed.body)
  let assert Ok(body) =
    client_side_interaction_result.encode(ClientSideInteractionResult(
      cast_id: confirmed.server_cast_id,
      result: interaction_result.Succeeded,
      spell4_base_id_plus_one:,
    ))
    as "the answer fits the message"
  let #(_, answered) =
    connection_support.read(
      state: clicked,
      bytes: connection_support.world_message(
        message_id: client_side_interaction_result.message_id,
        body:,
      ),
    )
  #(started, answered)
}

pub fn an_interaction_answer_reaches_the_cast_rule_test() -> Nil {
  use <- owned_test.run(10_000)
  assert routing.route(
      routing.AtWorld,
      routing.InsideWorldMessage,
      client_side_interaction_result.message_id,
    )
    == Ok(routing.Cast)
    as "opcode.0x805: a 0x805 inside 0x038C is a cast row in the world"
  let #(_, answered) =
    terminal_clicked_and_answered(
      entered: connection_support.in_world_as_exile_holding(quests: [
        the_terminals_quest(),
      ]),
    )
  assert connection_support.written_ids(answered)
    == [0x07F4, 0x07FE, 0x0361, 0x0361, 0x035C]
    as "opcode.0x805, opcode.0x7f4: the answer 1 sends the go and the finish to the player, and the terminal's travel and choice objectives count (QuestObjective.type.23): two progress frames and the quest's state"

  let #(_, answered) =
    clicked_and_answered(
      entered: connection_support.in_world_as_exile_holding(quests: [
        quest_support.accepted(quest_id: 8025, progress: [0, 0, 0]),
      ]),
      object: fluff_object(),
      spell4_base_id_plus_one: 34_039,
    )
  let written = connection_support.written_ids(answered)
  assert list.take(written, 1) == [0x07F4] && !list.contains(written, 0x07FE)
    as "opcode.0x805: the go of an object with a Fluff row comes with the answer, and the cast stays unfinished while the row's 6,500 ms run"
  let assert [#(used, rows)] =
    connection_support.listed_by_unit(steps: [answered])
  assert #(used, list.sort(rows, by: int.compare))
    == #(nearby, [120_899, 121_560])
    as "opcode.0x7f4: the go lists the used unit with its Activate row and its Fluff row (Spell4Effects.effectType.17)"
}

pub fn a_rapid_tap_success_before_the_cast_time_goes_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // The terminal's activateSpellCastTime is 0; a client row with castMethod 5 and a
  // cast time is Creature2 27768 (the Bramble Trap), which the fixture does not hold.
  use tables <- fixture_tables.changed(table: "Creature2", id: 73_605, with: [
    #("activateSpellCastTime", planted_table.Integer(2000)),
  ])
  let #(entered, _) =
    connection_support.entered_with_quests_on(tables:, quests: [
      the_terminals_quest(),
    ])
  let #(started, answered) = terminal_clicked_and_answered(entered:)
  assert list.length(support.timers_started(started)) == 1
    as "Creature2 73605 with activateSpellCastTime 2000: the go waits on the cast time's timer"
  assert connection_support.written_ids(answered)
    == [0x07F4, 0x07FE, 0x0361, 0x0361, 0x035C]
    as "opcode.0x805, opcode.0x7f4: the answer 1 at once, with the cast time not run, sends the go and the finish, and the objectives count"
}

/// Creature2 11070, a Trapped Survivor: activate spell 1817 behind its quest's link,
/// activateSpellMaxRange 5.0. Creature2DisplayGroupEntry 24099 puts it on
/// Creature2DisplayInfo 24086, whose hitRadius is 1.4.
const survivor = 11_070

const survivors_display = 24_086

const survivors_radius = 1.4

/// The connection of a player whose quest 3480 is accepted with nothing counted: the link
/// of Creature2 11070 (Prerequisite 2672) is open.
fn holding_quest_3480() -> game_connection.State {
  connection_support.entered_with_quests(quests: [
    quest_support.accepted(quest_id: 3480, progress: [0, 0]),
  ]).0
}

/// The 0x262 news of a Trapped Survivor as unit `unit_id`, standing `gap` from the
/// player's edge straight ahead of the player and hostile to the factions `hostile_to`.
fn survivor_appears(
  unit_id unit_id: Int,
  gap gap: Float,
  hostile_to hostile_to: creature_combat.Hostile,
) -> step.Event(step.ConnectionEvent(exchange.Message, exchange.Answer)) {
  connection_support.creature_appears(
    unit_id:,
    creature_id: survivor,
    display_info_id: survivors_display,
    outfit_info_id: 0,
    hit_radius: survivors_radius,
    place: vendor_support.ahead_of_the_player(
      hit_radius: survivors_radius,
      gap:,
    ),
    hostile_to:,
  )
}

fn unhostile() -> creature_combat.Hostile {
  creature_combat.Hostile(exile: False, dominion: False)
}

/// The connection after this news of the unit.
fn told(
  state state: game_connection.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> game_connection.State {
  told_writing(state:, unit_id:, news:).0
}

/// The connection after this news of the unit, and the ids of the frames it wrote.
fn told_writing(
  state state: game_connection.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> #(game_connection.State, List(Int)) {
  let #(state, taken) =
    connection_support.feed(
      state:,
      event: connection_support.news_sent_by_a_peer(unit_id:, news:),
    )
  #(state, connection_support.written_ids(taken))
}

/// The step of the player's right-click of the unit at the monotonic time `ms`.
fn pressed(
  state state: game_connection.State,
  unit_id unit_id: Int,
  at ms: Int,
) -> step.ConnectionStep(exchange.Request) {
  connection_support.at(
    state:,
    ms:,
    event: step.OwnEvent(
      step.Read(right_click_bytes(client_cast_id: clients_cast_id, unit_id:)),
    ),
  ).1
}

pub fn an_activate_cast_judges_a_creature_where_its_path_puts_it_now_test() -> Nil {
  use <- owned_test.run(10_000)
  let standing =
    connection_support.feed(
      state: holding_quest_3480(),
      event: survivor_appears(
        unit_id: nearby,
        gap: 3.0,
        hostile_to: unhostile(),
      ),
    ).0
  assert connection_support.written_ids(pressed(
      state: standing,
      unit_id: nearby,
      at: 0,
    ))
    == confirmed_start
    as "opcode.0x262: the creature stands 3.0 from the player's edge, within Creature2 11070's activateSpellMaxRange 5.0, so the cast starts"
  let far =
    vendor_support.ahead_of_the_player(hit_radius: survivors_radius, gap: 8.0)
  let #(moved, placed) =
    told_writing(
      state: standing,
      unit_id: nearby,
      news: unit_news.CreaturePlaced(place: far, at_ms: 0),
    )
  assert placed == [0x0638]
    as "opcode.0x638: the news that puts the creature at 8.0 is written to the client, which moves its unit there"
  assert connection_support.refusal_results(taken: pressed(
      state: moved,
      unit_id: nearby,
      at: 0,
    ))
    == [cast_result.TargetRangeMax]
    as "0x1403b2240 judges range against the client's unit, which the server's 0x638 moved to 8.0 from the edge: 105"
  let #(running, run_written) =
    told_writing(
      state: moved,
      unit_id: nearby,
      news: unit_news.CreatureMoved(path: creature_path.Running(
        from: far,
        via: [],
        to: vendor_support.ahead_of_the_player(
          hit_radius: survivors_radius,
          gap: 1.0,
        ),
        started_ms: 0,
        speed: 1.0,
      )),
    )
  assert run_written == [0x0638]
    as "opcode.0x638: the path the creature runs is written to the client, which moves its unit along it"
  assert connection_support.refusal_results(taken: pressed(
      state: running,
      unit_id: nearby,
      at: 2000,
    ))
    == [cast_result.TargetRangeMax]
    as "2.0 s into a run of 1.0 a second from 8.0 the creature is 6.0 away: still out of range"
  assert connection_support.written_ids(pressed(
      state: running,
      unit_id: nearby,
      at: 4000,
    ))
    == confirmed_start
    as "4.0 s into the run it is 4.0 away: the picture's path puts it within the 5.0, and the cast starts"
}

pub fn the_picture_gives_an_activate_cast_the_creatures_life_combat_and_disposition_test() -> Nil {
  use <- owned_test.run(10_000)
  let dead = 41
  let fighting = 42
  let enemy = 43
  let state =
    list.fold(
      [
        #(dead, unhostile()),
        #(fighting, unhostile()),
        #(enemy, creature_combat.Hostile(exile: False, dominion: True)),
      ],
      holding_quest_3480(),
      fn(state, creature) {
        connection_support.feed(
          state:,
          event: survivor_appears(
            unit_id: creature.0,
            gap: 1.0,
            hostile_to: creature.1,
          ),
        ).0
      },
    )
  let state = told(state:, unit_id: dead, news: unit_news.Died)
  assert connection_support.refusal_results(taken: pressed(
      state:,
      unit_id: dead,
      at: 0,
    ))
    == [cast_result.TargetCannotBeDead]
    as "Spell4 1817's target row refuses a dead target: Died news reaches the cast rule as 106"
  let state =
    told(
      state:,
      unit_id: fighting,
      news: unit_news.CombatState(in_combat: True),
    )
  assert connection_support.refusal_results(taken: pressed(
      state:,
      unit_id: fighting,
      at: 0,
    ))
    == [cast_result.TargetIsNotUseable]
    as "0x14047a060: a unit in combat offers no click: the CombatState news reaches the cast rule as 100"
  let state =
    told(
      state:,
      unit_id: fighting,
      news: unit_news.CombatState(in_combat: False),
    )
  assert connection_support.written_ids(pressed(
      state:,
      unit_id: fighting,
      at: 0,
    ))
    == confirmed_start
    as "the combat ended with the next CombatState: the unit is usable again"
  assert connection_support.refusal_results(taken: pressed(
      state:,
      unit_id: enemy,
      at: 0,
    ))
    == [cast_result.TargetIsNotUseable]
    as "0x14047a060 withholds the click of a unit Hostile to the player's faction (the tests' player is a Dominion one): 100"
}

/// A Scanning Crystal (Creature2 8047) as unit `nearby`, 1.0 east of the player.
fn crystal() -> #(SpawnId, Created) {
  spawn_support.seen(
    object: StaticObject(
      ..spawn_support.holoring(
        number: nearby,
        place: departures_support.east_of_the_player(east: 1.0),
      ),
      creature_id: Creature2Id(8047),
      display_info_id: mollusk_display,
    ),
    unit_id: nearby,
  )
}

pub fn using_a_channel_creature_sends_both_gos_before_the_finish_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 8047 casts Spell4 5725, a channel of 3000 ms whose go count the client keeps for an
  // activate cast (`0x14053d1f0.activate_channel`): the gos are at 0 and 2999 ms, and the
  // cast finishes at channelMaxTime, 3000 ms (`cast.channel_sequence`). The clock is the
  // test's: the press is at 1000 ms.
  // The crystal's anim-state link is Prerequisite 1276 (a type 6 condition on quest 2570 in
  // state 1), so the client offers it to a player who holds quest 2570 accepted.
  let #(seeing, _) =
    connection_support.feed(
      connection_support.in_world_as_exile_holding(quests: [
        quest_support.accepted(quest_id: 2570, progress: [0]),
      ]),
      connection_support.sent_by_the_map(ObjectsSeen(units: [crystal()])),
    )
  let #(pressed, started) =
    connection_support.at(
      state: seeing,
      ms: 1000,
      event: step.OwnEvent(
        step.Read(right_click_bytes(
          client_cast_id: clients_cast_id,
          unit_id: nearby,
        )),
      ),
    )
  assert connection_support.written_ids(started) == [0x07FD, 0x07F4]
    as "the confirmation, then the first go at 0 ms"
  let pending = connection_support.cast_timers(steps: [started], ms: 1000)
  let #(waiting, pending, early) =
    connection_support.casts_left(
      state: pressed,
      pending:,
      until_ms: 3998,
      steps: [],
    )
  assert early == []
    as "nothing is written before the second go: no go and no 0x7fe"
  let #(went, pending, second) =
    connection_support.casts_left(
      state: waiting,
      pending:,
      until_ms: 3999,
      steps: [],
    )
  assert list.map(second, connection_support.written_ids) == [[0x07F4]]
    as "the second go at 2999 ms after the accept, alone"
  let #(_, pending, last) =
    connection_support.casts_left(
      state: went,
      pending:,
      until_ms: 4000,
      steps: [],
    )
  assert list.map(last, connection_support.written_ids) == [[0x07FE]]
    as "the finish at 3000 ms after the accept"
  assert pending == [] as "nothing is left to fire"
}

pub fn a_cast_go_firing_while_the_place_is_saving_is_taken_once_the_save_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  // The channel of the test above: the second go and the finish are the cast's two timers,
  // due at 3999 and 4000 ms by the test's clock. The periodic save timer (60,000 ms) fires
  // between the press and them, so the connection waits on the store when they fire: the
  // player is still in the world, so the cast goes on once the save is answered.
  let #(seeing, _) =
    connection_support.feed(
      connection_support.in_world_as_exile_holding(quests: [
        quest_support.accepted(quest_id: 2570, progress: [0]),
      ]),
      connection_support.sent_by_the_map(ObjectsSeen(units: [crystal()])),
    )
  let #(pressed, started) =
    connection_support.at(
      state: seeing,
      ms: 1000,
      event: step.OwnEvent(
        step.Read(right_click_bytes(
          client_cast_id: clients_cast_id,
          unit_id: nearby,
        )),
      ),
    )
  let pending = connection_support.cast_timers(steps: [started], ms: 1000)
  assert list.length(pending) == 2
    as "the second go and the finish are the cast's timers"
  let #(saving, saves) =
    connection_support.at(
      state: pressed,
      ms: 2000,
      event: step.OwnEvent(step.TimerFired(connection_state.save_timer)),
    )
  let assert option.Some(_) = support.asked(saves)
    as "the save timer asks the store to save the place"
  // The cast's two timers fire while the save is out: the shell takes neither, and they are
  // taken after its answer, in the order they fired.
  let #(_, answered) =
    connection_support.taken_after(
      answered: connection_support.answer(
        state: saving,
        taken: saves,
        outcome: connection_support.place_saved(),
      ),
      arrived: list.map(pending, fn(due) {
        fn(state) {
          connection_support.at(
            state:,
            ms: due.0,
            event: step.OwnEvent(step.TimerFired(due.1)),
          )
        }
      }),
    )
  assert !support.stops(answered)
    && support.logs_of(step: answered, level: step.LogError) == []
    as "the cast's timers that fired while the place saved end nothing"
  assert connection_support.written_ids(answered) == [0x07F4, 0x07FE]
    as "once the save is answered the second go and the finish are written, as at 2999 and 3000 ms"
}

/// Varonia Cazalon (Creature2 32852) as unit `nearby`, 1.0 east of the player.
fn varonia_cazalon() -> #(SpawnId, Created) {
  spawn_support.seen(
    object: StaticObject(
      ..spawn_support.holoring(
        number: nearby,
        place: departures_support.east_of_the_player(east: 1.0),
      ),
      creature_id: Creature2Id(32_852),
      display_info_id: mollusk_display,
    ),
    unit_id: nearby,
  )
}

pub fn activating_varonia_cazalon_writes_48373s_go_with_its_delayed_item_visual_swaps_on_the_player_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 32852 (`table_rows -- Creature2 32852`): activate spell 48373, activateSpellCastTime
  // 0, anim state quest 7007 objective index 1, which is QuestObjective 16063 (`table_rows --
  // Quest2 7007`, flags 3: flag 2 makes it reachable once every earlier objective is done);
  // the link is open while quest 7007 is Accepted and that objective is open, so the player
  // holds the quest with objective 16062 (index 0, count 1) done. Spell4Effects 122321 to 122326 are the
  // spell's six type 76 rows, aimed at the caster (targetFlags 1), delayTime 4000, 6000, 2000,
  // 1000, 3000 and 5000 in id order (`table_rows -- Spell4Effects spellId=48373`).
  // The Hazmat Suit Locker (47024, spell 45726, flags 2, delayTime 0) is behind Prerequisite
  // 19116, a type 118 condition the server cannot open (no public events), and the one other
  // creature with a type 76 spell and a link the player can open, 72437, has a spell with a
  // type 112 row the plan refuses; neither can be activated yet.
  let rows = [
    quest_support.active(
      7007,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask: 1,
      progress: [1, 0],
    ),
  ]
  let #(in_the_world, _) = connection_support.entered_with_quests(quests: rows)
  let watched = connection_support.watched_by(state: in_the_world, viewers: [2])
  let #(seeing, _) =
    connection_support.feed(
      state: watched,
      event: connection_support.sent_by_the_map(
        ObjectsSeen(units: [varonia_cazalon()]),
      ),
    )
  let #(_, started) =
    connection_support.at(
      state: seeing,
      ms: 1000,
      event: step.OwnEvent(
        step.Read(right_click_bytes(
          client_cast_id: clients_cast_id,
          unit_id: nearby,
        )),
      ),
    )
  let frames = connection_support.written(taken: started)
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.take(ids, 2) == [0x07FD, 0x07F4]
    as "the press with no cast time confirms the start and writes the go"
  assert !list.contains(ids, 0x07FE) && !list.contains(ids, 0x0933)
    as "no finish, since the cast's six nodes last for their rows, and no 0x933, since the client swaps and restores the visual itself (Spell4Effects.effectType.76)"
  let gos =
    connection_support.decoded(frames, spell_go.message_id, spell_go.decode)
  let swaps = [122_321, 122_322, 122_323, 122_324, 122_325, 122_326]
  let listed =
    list.flat_map(gos, fn(go) {
      list.flat_map(go.targets, fn(target) {
        list.filter_map(target.effects, fn(effect) {
          case list.contains(swaps, effect.spell4_effects_id) {
            True ->
              Ok(#(
                target.unit_id,
                effect.spell4_effects_id,
                effect.delay_ms,
                effect.lifetime_ms,
              ))
            False -> Error(Nil)
          }
        })
      })
    })
  let own = connection_support.own_unit_id
  assert listed
    == [
      #(own, 122_321, 4000, 0),
      #(own, 122_322, 6000, 0),
      #(own, 122_323, 2000, 0),
      #(own, 122_324, 1000, 0),
      #(own, 122_325, 3000, 0),
      #(own, 122_326, 5000, 0),
    ]
    as "the go lists each type 76 row on the player's unit, the caster, with its own delayTime and the lifetime 0 that leaves the swap to the client (opcode.0x7f4.effect_time); the client applies none of them from this go (0x1405d6880.delayed_apply)"
  let told = connection_support.news_broadcast(started)
  let assert [go, ..] = gos
  assert list.contains(told, unit_news.CastWent(go:))
    as "the map is told the same go to relay to a viewer (each row is delayed, so it shows nothing yet: the client applies a delayed effect only when its delay ends)"
}

/// Infestation's PublicEvent and the goal its vents are the checklist of.
const infestation = 95

const vents_goal = 228

/// The vent's checklist index, which its 0x262 carries.
const vents_bit = 2

/// Infestation's vent (Creature2 22493) as unit `nearby`, 3.0 east of the player.
fn vent() -> #(SpawnId, Created) {
  spawn_support.seen(
    object: StaticObject(
      ..spawn_support.holoring(
        number: nearby,
        place: departures_support.east_of_the_player(east: 3.0),
      ),
      creature_id: Creature2Id(22_493),
      display_info_id: mollusk_display,
      checklist_index: vents_bit,
    ),
    unit_id: nearby,
  )
}

/// The goal 228 as the map tells it: open or not, with this count word.
fn vents(
  status status: PublicEventObjectiveStatus,
  count count: Int,
) -> public_event_news.ObjectiveNews {
  prerequisite_support.goal(id: vents_goal, status:, count:)
}

/// The connection after the map's news, or after its sight of the vent, as `place` delivers a
/// send of the map to the player's unit of the time.
fn map_told(
  state state: game_connection.State,
  notice notice: map_message.Notice,
  place place: fn(Delivery) -> Delivery,
) -> game_connection.State {
  connection_support.feed(
    state,
    place(connection_support.sent_by_the_map(notice)),
  ).0
}

/// The ids of the frames a right-click of the vent writes, and the state it leaves.
fn vent_pressed(
  state state: game_connection.State,
  client_cast_id client_cast_id: Int,
) -> #(game_connection.State, List(Int)) {
  let #(state, taken) =
    connection_support.read(
      state:,
      bytes: right_click_bytes(client_cast_id:, unit_id: nearby),
    )
  #(state, connection_support.written_ids(taken))
}

pub fn a_press_on_an_events_object_goes_ahead_while_its_goal_is_open_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = fn(event) { event }
  let news = fn(state, news, place) {
    map_told(state:, notice: map_message.PublicEvent(news:), place:)
  }
  let join = fn(count) {
    prerequisite_support.joined(event_id: infestation, objectives: [
      vents(status: Active, count:),
    ])
  }
  let state =
    map_told(
      state: connection_support.in_world(),
      notice: ObjectsSeen(units: [vent()]),
      place: first,
    )
  let #(state, written) = vent_pressed(state:, client_cast_id: 1)
  assert written == refused_start
    as "before the event's news the goal is inactive: the press is declined"
  let state = news(state, join(0), first)
  let #(state, written) = vent_pressed(state:, client_cast_id: 2)
  assert written == confirmed_start
    as "goal 228 is open and the vent's bit is clear: the cast starts"
  let state =
    news(
      state,
      public_event_news.ObjectiveChanged(vents(
        status: Active,
        count: int.bitwise_shift_left(1, vents_bit),
      )),
      first,
    )
  let #(state, written) = vent_pressed(state:, client_cast_id: 3)
  assert written == refused_start
    as "the goal counts the vent's bit: the press is declined"
  let state = news(state, join(0), first)
  let state =
    news(
      state,
      public_event_news.Ended(public_event_news.End(
        event_id: PublicEventId(infestation),
        won: True,
        elapsed_ms: 5000,
        objectives: [#(PublicEventObjectiveId(vents_goal), Succeeded)],
        standing: option.None,
      )),
      first,
    )
  let #(state, written) = vent_pressed(state:, client_cast_id: 4)
  assert written == refused_start
    as "after the event's end the goal is inactive: the press is declined"
  // A new unit, after a camp and the entry again, is told of no goal the old one held.
  let state = news(state, join(0), first)
  let #(state, _) =
    connection_support.entered_again_from(
      in_character_select: connection_support.camp_from(state),
      character: connection_support.world_character(),
    )
  let second = connection_support.in_second_unit
  let state =
    map_told(state:, notice: ObjectsSeen(units: [vent()]), place: second)
  let #(state, written) = vent_pressed(state:, client_cast_id: 5)
  assert written == refused_start
    as "the unit of the next stay holds no goal until it is told Joined"
  let state = news(state, join(0), second)
  let #(_, written) = vent_pressed(state:, client_cast_id: 6)
  assert written == confirmed_start
    as "told Joined, the new unit takes the press"
}
