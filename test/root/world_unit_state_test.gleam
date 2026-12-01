//// A unit state a player's cast holds on a creature, through the real processes: the map, the
//// creature under its supervisor, two or three players' connections, and the cast rule's go and
//// press, on a clock the test drives. Expected values come from these places.
//// - Spell4Effects row 64365 (Spell4 32683 "Stun/Immune - 8 seconds"): a UnitStateSet row of
////   state 6, targetFlags 2, durationTime 8500, delay 0, phaseFlags 1
////   (`table_rows -- Spell4Effects 64365`). It is planted on the spell tree the plan tests
////   build on, as the despawn rows are; no client row starts that spell on a unit a go struck.
//// - What state 6 does is the reading table in `genesis_prime/shared/spell/unit_state` (a guess from
////   spell names): a hostile press at a creature that shows it is refused with 306, a beneficial
////   one is not, a strike with blows is answered `Immune`, and the end is the go's time plus the
////   row's delay and duration, kept by the creature.
//// - Spell4 64944 (Spell4Base 42972: cast group TargetGroup 8755; Spell4TargetMechanics 3: flags
////   16, bit 0 clear) is the hostile aimed press, a button of quest 9373's objective, and the
////   same spell with the mechanics' flags 9 (bit 0 set) the beneficial one
////   (`unit_state.cast_refusal`'s rule on `Spell4TargetMechanics.flags`, a guess). The
////   tables each connection holds clear its target cast prerequisite (28001, a type the server
////   does not read) and give the cast group the Battle Beast, as the objective-cast tests plant them.
//// - `opcode.0x7fc` (a refused press), `opcode.0x7f4` (the go), `opcode.0x247.immunity` (combat
////   log type 18) and `opcode.0x937` (health) are what the players are sent.
//// Each press is made by a real connection (`game_connection`): it is handed the creature's
//// 0x262 and the unit-state news the creature sent, as the map and the creature sent them, and
//// its own picture of the creature, through the viewers and `casting.usable`, judges the press.
//// Every wait is for an event, and the clock moves only when the test advances it.

import support/already_there
import support/driven_time
import support/fixture_tables
import support/game_connection_support as connection_support

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/data/table/loader/store as store_tables
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/map/registry.{type MapProcess}
import genesis_prime/platform/step/step.{OwnEvent}
import genesis_prime/platform/store/store.{Character}
import genesis_prime/shared/combat/strike_tell.{Landed}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/unit_state
import genesis_prime/shared/unit/unit_news.{type PeerNews, PeerNews}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange.{SentByPeer}
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{Some}
import support/place_support
import support/planted_table.{Integer}
import support/quest_support
import support/spell_tables
import support/world_support.{type Message, ForUnit, Marker}
import support/world_watch_support.{type Watched}
import tools/owned_test

/// The aimed shortcut spell the presses name, a button of quest 9373, and the quest.
const aimed_spell = 64_944

const aimed_quest = 9373

/// Spell4TargetMechanics row 3 of the spell, and the flags of the beneficial reading.
const aimed_mechanics = 3

const hostile_flags = 16

/// The cast group of the spell, which the tables give the Battle Beast.
const aimed_cast_group = 8755

const battle_beast = 73_464

/// The gap from the player's edge to the beast's, the spell's range being 3 to 30.
const gap = 10.0

/// The cast id the client gives its presses.
const clients_cast_id = 7

// ---- the go that holds the state ----

/// The UnitStateSet row of Spell4Effects 64365, planted under its own id: state 6 for 8500 ms
/// from the go, no delay, in phase 1, aimed at the target.
fn state_6_row() -> spell_plan.UnitState {
  let assert Ok(planned) =
    spell_tables.planned_strike(
      rows: spell_tables.rows_with_effect(
        effect: spell_tables.effect_row_with(
          id: 64_365,
          effect_type: 15,
          target_flags: 2,
          columns: [
            #("dataBits00", Integer(6)),
            #("durationTime", Integer(8500)),
            #("delayTime", Integer(0)),
            #("phaseFlags", Integer(1)),
          ],
        ),
      ),
    )
  let assert [row] =
    spell_plan.payloads(spell: planned, as_kind: spell_plan.as_unit_state)
    as "the plan reads the planted row as one unit state"
  assert row.row == unit_state.Row(state: 6, delay_ms: 0, duration_ms: 8500)
    && row.effect_id == Spell4EffectsId(64_365)
    as "with the row's own state, delay and duration"
  row
}

/// The effects of the go of a spell with this unit state row, pressed at `struck_at_ms` and
/// answered at `went_at_ms` with each creature of `units` (unit id and life) the round hit.
fn state_go(
  row row: spell_plan.UnitState,
  units units: List(#(Int, Int)),
  struck_at_ms struck_at_ms: Int,
  went_at_ms went_at_ms: Int,
) -> List(cast_state.Effect) {
  world_watch_support.effects_of_a_go_on_creatures(
    kind: spell_plan.UnitStateEffect(row),
    units:,
    struck_at_ms:,
    went_at_ms:,
  )
}

/// What the caster's connection does with the go's effects, as the connection and the
/// server carry them out: each creature the go holds states on is told `UnitStates`
/// by its address, to the map. Returns the units told.
fn carried_out(
  run run: MapProcess,
  effects effects: List(cast_state.Effect),
) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.CreatureHoldsUnitStates(unit_id:, life:, went_at_ms:, rows:) -> {
        world_watch_support.told_creature(
          run:,
          unit_id:,
          life:,
          payload: map_message.UnitStates(rows:, went_at_ms:),
        )
        Ok(unit_id)
      }
      _ -> Error(Nil)
    }
  })
}

/// The go of the state-6 spell on the watched beast, whose round opened at the clock's time
/// and whose go comes 250 ms later, so a hold that ran from the round's opening would end
/// early. Returns the units the connection told.
fn state_go_on(watched watched: Watched) -> List(Int) {
  let #(struck_at_ms, went_at_ms) =
    world_watch_support.times_of_a_go_after_250_ms(watched:)
  let told =
    carried_out(
      run: watched.run,
      effects: state_go(
        row: state_6_row(),
        units: [#(watched.beast.unit_id, 2)],
        struck_at_ms:,
        went_at_ms:,
      ),
    )
  // The tell is taken before the clock moves, so the timer it starts is due at the go's
  // time plus the row's duration.
  driven_time.settled(watched.pid)
  told
}

// ---- what the connections are sent ----

/// The unit-state news about the unit a connection was sent, as the state and number held, or
/// `Ended`.
type StateNews {
  Held(state: Int, number: Int)
  Ended(number: Int)
}

fn state_news(unit_id unit_id: Int) -> fn(Message) -> Result(StateNews, Nil) {
  fn(message) {
    case message {
      ForUnit(
        sent: SentByPeer(PeerNews(
          unit_id: from,
          news: unit_news.UnitStateHeld(state:, number:),
        )),
        ..,
      )
        if from == unit_id
      -> Ok(Held(state:, number:))
      ForUnit(
        sent: SentByPeer(PeerNews(
          unit_id: from,
          news: unit_news.UnitStateEnded(number:),
        )),
        ..,
      )
        if from == unit_id
      -> Ok(Ended(number:))
      ForUnit(..) | Marker -> Error(Nil)
    }
  }
}

/// The next unit-state news of the unit that the connection was sent.
fn next_state_news(
  received received: Subject(Message),
  unit_id unit_id: Int,
  what what: String,
) -> StateNews {
  world_watch_support.next(received:, what:, wanted: state_news(unit_id:))
}

/// The unit-state news of the unit the connection has already been sent and not taken. A
/// creature sends in the order it acts, and a send is immediate, so news it sent before a
/// message the test has taken from the same creature is here already.
fn state_news_waiting(
  received received: Subject(Message),
  unit_id unit_id: Int,
) -> List(StateNews) {
  case
    already_there.look(
      received,
      because: "a creature sends in the order it acts, so news sent before a message the test took from the same creature is there",
    )
  {
    Ok(message) ->
      case state_news(unit_id:)(message) {
        Ok(news) -> [news, ..state_news_waiting(received:, unit_id:)]
        Error(Nil) -> state_news_waiting(received:, unit_id:)
      }
    Error(Nil) -> []
  }
}

// ---- the press ----

/// Runs the body on the tables a connection of these presses holds: the aimed spell's target
/// cast prerequisite cleared, its cast group holding the Battle Beast, and the target
/// mechanics' flags `flags` (16, hostile, or `beneficial_flags`).
fn press_tables(
  flags flags: Int,
  body body: fn(store_tables.Tables) -> a,
) -> a {
  let rows =
    fixture_tables.rows()
    |> edited(table: "Spell4", id: aimed_spell, with: [
      #("prerequisiteIdTargetCast", Integer(0)),
    ])
    |> edited(table: "TargetGroup", id: aimed_cast_group, with: [
      #("type", Integer(1)),
      #("data0", Integer(battle_beast)),
      #("data1", Integer(0)),
      #("data2", Integer(0)),
    ])
    |> edited(table: "Spell4TargetMechanics", id: aimed_mechanics, with: [
      #("flags", Integer(flags)),
    ])
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

fn edited(
  rows rows: fixture_tables.Rows,
  table table: String,
  id id: Int,
  with changes: List(#(String, planted_table.Cell)),
) -> fixture_tables.Rows {
  let assert Ok(changed) =
    fixture_tables.change(rows:, table:, id:, with: changes)
    as "the row and its columns are the client table's"
  changed
}

/// A real connection of a player standing `gap` from the creature that appeared as `appeared`,
/// holding quest 9373's button, which was sent that appearance and then `news` of the
/// creature's unit states, in order.
fn connection_of(
  tables tables: store_tables.Tables,
  appeared appeared: PeerNews,
  news news: List(StateNews),
) -> game_connection.State {
  let assert PeerNews(
    unit_id:,
    news: unit_news.CreatureAppeared(hit_radius:, place:, ..),
  ) = appeared
    as "the news is a creature's appearance"
  let character =
    Character(
      ..connection_support.world_character(),
      place: Some(start_place.moved(
        place:,
        x: start_place.x(place),
        y: start_place.y(place),
        z: start_place.z(place)
          +. gap
          +. place_support.player_hit_radius
          +. hit_radius,
      )),
    )
  let #(entered, _) =
    connection_support.entered_as_with_quests_on(tables:, character:, quests: [
      quest_support.accepted(quest_id: aimed_quest, progress: [0, 0]),
    ])
  list.fold(
    [appeared, ..list.map(news, state_peer_news(unit_id:, news: _))],
    entered,
    fn(state, told) {
      connection_support.feed(
        state:,
        event: connection_support.sent_by_a_peer(told),
      ).0
    },
  )
}

/// The unit-state news as the creature sent it.
fn state_peer_news(unit_id unit_id: Int, news news: StateNews) -> PeerNews {
  PeerNews(unit_id:, news: case news {
    Held(state:, number:) -> unit_news.UnitStateHeld(state:, number:)
    Ended(number:) -> unit_news.UnitStateEnded(number:)
  })
}

/// The press of the aimed spell at the creature that appeared as `appeared`, by a real
/// connection that was sent that appearance and `news` of its unit states, at the driven
/// clock's time: the results of the 0x7fc refusals and the ids of the frames written.
fn pressed(
  watched watched: Watched,
  tables tables: store_tables.Tables,
  appeared appeared: PeerNews,
  news news: List(StateNews),
) -> #(List(Int), List(Int)) {
  let state = connection_of(tables:, appeared:, news:)
  let assert Ok(body) =
    cast_objective_ability.encode(CastObjectiveAbility(
      client_cast_id: clients_cast_id,
      spell4_id: aimed_spell,
      target_unit_id: appeared.unit_id,
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the message fits"
  let #(_, taken) =
    connection_support.at(
      state:,
      ms: world_watch_support.clock_ms(time: watched.time),
      event: OwnEvent(
        step.Read(connection_support.world_message(
          message_id: cast_objective_ability.message_id,
          body:,
        )),
      ),
    )
  #(
    list.map(connection_support.refusal_results(taken:), cast_result.to_value),
    connection_support.written_ids(taken),
  )
}

/// What a press that goes writes: the 0x7fd that starts the cast.
const goes = #([], [0x07FD])

// ---- rows 61 to 67: through the real processes ----

pub fn a_unit_state_outlives_the_casters_leaving_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- press_tables(flags: hostile_flags)
  // The creature owns the end (the Design artifact of issue 795, option A): the caster's
  // connection is not needed after the tell.
  let watched = world_watch_support.watched_by_two(respawn_ms: 60_000)
  let unit_id = watched.beast.unit_id
  let _told = state_go_on(watched:)
  let held =
    next_state_news(
      received: watched.viewer,
      unit_id:,
      what: "the second viewer's news of the state",
    )
  world_watch_support.left(run: watched.run, connection: 1)
  driven_time.advance(time: watched.time, ms: 8499)
  assert state_news_waiting(received: watched.viewer, unit_id:) == []
    as "nothing ended before the row's end"
  driven_time.advance(time: watched.time, ms: 1)
  let ended =
    next_state_news(
      received: watched.viewer,
      unit_id:,
      what: "the second viewer's news of the end",
    )
  assert ended == Ended(number: 1)
  assert pressed(watched:, tables:, appeared: watched.appeared, news: [
      held,
      ended,
    ])
    == goes
    as "the second viewer's press then goes"
  world_support.stop(world: watched.world)
}

pub fn a_creature_that_crashes_holding_a_state_returns_without_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- press_tables(flags: hostile_flags)
  // The map's crash row for a creature (`map.creature_ended`): the players are sent `Gone`
  // and the spawn returns as a new unit after the respawn time, whatever the creature held.
  let respawn_ms = 1000
  let watched = world_watch_support.watched_by_two(respawn_ms:)
  let unit_id = watched.beast.unit_id
  let _told = state_go_on(watched:)
  let _held = next_state_news(received: watched.caster, unit_id:, what: "held")
  process.kill(watched.pid)
  let gone =
    world_watch_support.next(
      received: watched.caster,
      what: "Gone for the creature that held a state",
      wanted: world_watch_support.gone_unit,
    )
  assert gone == unit_id
  // `Gone` is sent before the restart timer starts: the advance's barrier waits for
  // the map to finish that step.
  driven_time.advance(time: watched.time, ms: respawn_ms)
  let returned =
    world_watch_support.next(
      received: watched.caster,
      what: "the returned creature's 0x262",
      wanted: world_watch_support.appeared_news,
    )
  assert returned.unit_id != unit_id as "the spawn returns as a new unit"
  let again =
    world_watch_support.creature_pid(
      time: watched.time,
      world: watched.world,
      run: watched.run,
      unit_id: returned.unit_id,
      life: 4,
    )
  driven_time.settled(again)
  assert state_news_waiting(received: watched.caster, unit_id: returned.unit_id)
    == []
    as "the new unit holds no state"
  assert pressed(watched:, tables:, appeared: returned, news: []) == goes
    as "a hostile press at it goes"
  world_watch_support.strike_with(
    run: watched.run,
    unit_id: returned.unit_id,
    life: 4,
    damage_type: 3,
    damage: 10,
    cast_id: 5,
  )
  let assert Landed(..) =
    world_watch_support.next(
      received: watched.caster,
      what: "the answer to strike 5",
      wanted: fn(message) {
        world_watch_support.answer_to(message:, cast_id: 5)
      },
    )
    as "and a strike lands on it"
  world_support.stop(world: watched.world)
}
