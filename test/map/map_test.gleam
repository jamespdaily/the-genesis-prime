//// The map's rule (`genesis_prime/map/map`), run as the pure function it
//// is: inputs in, new state and effects out. Expected values come from these
//// places.
//// - The rule's doc comment: a join is answered with the unit of the Join's
////   character at the Join's place, with a unit id from 1, the map's realm and
////   the body of the character's look, and the map's incarnation, and opens a
////   watch on the player's connection; a connection's end removes its player;
////   a second join answers the unit the map keeps and logs an error; a watch
////   that names no player is an error and changes nothing; a leave removes the
////   connection's player with its unit, drops its watch and is answered `Left`,
////   and a leave of a connection that is not in the map is an error and the
////   same answer.
//// - The worn set: a character wears its whole Novice set, so its 0x262 holds an
////   item visual for each armor piece and the weapon after its body's, and none
////   for the shield (`opcode.0x262.worn_visuals`, `Item2.novice_visuals`).
//// - The body: CharacterCustomization row 10 of the planted tables (race 1,
////   sex 0; labels 21 = 2 and 2 = 1) shows display 137 on slot 25
////   (`character_tables`), and the tables hold no row of race 3, so a look of
////   race 3 shows nothing.
//// - The unit's record is `player_unit.create`, whose bytes
////   `player_unit_test` checks against the client's own.
//// - The client: it refuses a 0x262 whose unit id it has already seen
////   (opcode.0x262), so no unit id is given twice in a map's life, whoever
////   leaves.

import exception
import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/data/table/id.{ClassId, RaceId}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message.{Join, Joined, Leave, Left} as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{
  type Event, type QuietServiceStep, type ServiceEvent, Asked, CallerId, Effects,
  LogError, OwnEffect, OwnEvent, Reply, StartServiceTimer, Started, Stop,
  Stopping, Unwatch, Watch, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{type Character, Character}
import genesis_prime/shared/unit/player_unit
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import support/character_tables
import support/connection_rule_support as support
import support/join_support
import support/map_spawn_support as spawns
import support/novice_tables
import support/place_support
import support/unit_support
import tools/owned_test

const incarnation = 31

const realm_id = map_support.realm_id

fn started() -> State {
  map_support.empty(incarnation:)
}

/// The body of that look: display 137 on slot 25.
fn row_10_body() -> List(ItemVisual) {
  [ItemVisual(slot: 25, display_id: 137, item_color_set_id: 0, dye: 0)]
}

/// What the map answers a join of `character` as unit `unit_id`: the record of
/// the unit at the Join's place, in the map's realm, with the `body` of its look,
/// and the loadout of its class and faction, which the answer carries beside the
/// record.
fn answer_of(
  character character: Character,
  unit_id unit_id: Int,
  body body: List(ItemVisual),
  address address: UnitAddress,
) -> map_message.Outgoing {
  let unit =
    unit_support.novice_unit(
      tables: character_tables.shared(),
      character:,
      place: place_support.live_character_place(),
      unit_id:,
      body:,
    )
  Joined(
    unit: player_unit.create(unit:, realm_id:),
    loadout: player_unit.loadout(unit:),
    address:,
    incarnation:,
    clock_origin_ms: 0,
    buildings: [],
  )
}

fn feed(
  state: State,
  event: Event(ServiceEvent(map_message.Message, step.NoAnswer)),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  map.step(state, support.input(event))
}

/// A join of the connection as the map's caller number `caller`, as
/// `character`.
fn join_as(
  state state: State,
  connection connection: Int,
  caller caller: Int,
  character character: Character,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, first) = join_unstarted(state:, connection:, caller:, character:)
  spawns.with_unit_started(state:, first:, take: feed)
}

/// A join as `join_as`, with no outcome of the unit's start.
fn join_unstarted(
  state state: State,
  connection connection: Int,
  caller caller: Int,
  character character: Character,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state,
    OwnEvent(Asked(
      caller: CallerId(caller),
      message: Join(
        joiner: step.ConnectionId(connection),
        character:,
        place: place_support.live_character_place(),
        alive: True,
        hidden: set.new(),
        start: join_support.start(),
        ordinal: 1,
        stamp: step.Now(monotonic_ms: 0, filetime: 0),
        writer: None,
        plugs: [],
      ),
    )),
  )
}

/// A join of the connection as the map's caller number `caller`, as character
/// 100 more than the connection.
fn join(
  state state: State,
  connection connection: Int,
  caller caller: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  join_as(
    state:,
    connection:,
    caller:,
    character: map_support.character(100 + connection),
  )
}

/// The effects that are not sends to a connection: a join of two players at
/// one place also sends each a `Seen` of the other.
fn without_sends(
  effects: List(step.Effect(step.ServiceEffect(map_message.Outgoing))),
) -> List(step.Effect(step.ServiceEffect(map_message.Outgoing))) {
  list.filter(effects, fn(effect) {
    case effect {
      OwnEffect(step.Send(..)) -> False
      OwnEffect(Reply(..))
      | OwnEffect(step.StartCreature(..))
      | OwnEffect(step.StartUnit(..))
      | OwnEffect(step.StartServiceTimer(..))
      | OwnEffect(step.CancelServiceTimer(..))
      | step.Watch(..)
      | step.Unwatch(..)
      | step.Log(..)
      | Stop -> True
    }
  })
}

/// The unit id a join was answered with.
fn unit_of(taken: QuietServiceStep(map_message.Outgoing), caller: Int) -> Int {
  let assert [#(CallerId(number), Joined(unit:, incarnation: given, ..))] =
    support.replies(taken)
    as "one reply answers the join"
  assert number == caller as "the reply is for the caller that joined"
  assert given == incarnation
    as "every Joined carries the map's incarnation, so the joiner watches the run that holds its player"
  unit.unit_id
}

pub fn the_first_join_is_unit_1_answered_with_its_address_and_the_maps_incarnation_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, taken) = join(state: started(), connection: 7, caller: 1)
  let first_address = map_support.address_for(incarnation:, number: 1, rank: 7)
  assert support.effects_of(taken)
    == [
      Watch(WatchId(1), step.Unit(first_address)),
      OwnEffect(Reply(
        CallerId(1),
        answer_of(
          character: map_support.character(107),
          unit_id: 1,
          body: row_10_body(),
          address: first_address,
        ),
      )),
    ]
    as "the unit is watched, then the join is answered with the unit of the Join's character at the Join's place, in the map's realm, with the body of its look: unit ids start at 1"
}

pub fn started_starts_the_sweep_timer_and_stopping_stops_the_rule_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, taken) = feed(started(), OwnEvent(Started))
  assert taken
    == Effects([
      OwnEffect(StartServiceTimer(
        timer: map.sweep_timer,
        after_ms: map_support.sweep_ms,
      )),
    ])
    as "a map starts empty, with only its sweep timer"
  let #(_, taken) = feed(state, Stopping(deadline_ms: 9000))
  assert taken == Effects([Stop]) as "Stopping stops the rule at once"
}

pub fn each_join_gets_the_next_unit_id_and_its_own_watch_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) = join(state: started(), connection: 7, caller: 1)
  let #(_, second) = join(state:, connection: 8, caller: 2)
  assert unit_of(first, 1) == 1
  assert unit_of(second, 2) == 2
  let second_address = map_support.address_for(incarnation:, number: 2, rank: 8)
  assert without_sends(support.effects_of(second))
    == [
      Watch(WatchId(2), step.Unit(second_address)),
      OwnEffect(Reply(
        CallerId(2),
        answer_of(
          character: map_support.character(108),
          unit_id: 2,
          body: row_10_body(),
          address: second_address,
        ),
      )),
    ]
    as "the watch ids go up too, so a watch is never taken for an older one; the two players stand at one place, so the join also sends their `Seen`s, which the seeing tests below check"
}

pub fn a_unit_id_is_never_given_twice_across_leaves_and_rejoins_test() -> Nil {
  use <- owned_test.run(10_000)
  // Two connections join and leave in turn, ten rounds, each rejoining as the
  // same connection it was before: every join of the run is a new unit id.
  let #(_, ids) =
    int.range(from: 0, to: 10, with: #(started(), []), run: fn(held, round) {
      let #(state, ids) = held
      let #(state, joined) = join(state:, connection: 1, caller: 4 * round + 1)
      let #(state, joined_too) =
        join(state:, connection: 2, caller: 4 * round + 2)
      let first_watch = 2 * round + 1
      let #(state, _) =
        feed(state, WatchEnded(WatchId(first_watch), step.Crashed))
      let #(state, _) =
        feed(state, WatchEnded(WatchId(first_watch + 1), step.Crashed))
      #(state, [
        unit_of(joined_too, 4 * round + 2),
        unit_of(joined, 4 * round + 1),
        ..ids
      ])
    })
  assert list.reverse(ids)
    == int.range(from: 1, to: 21, with: [], run: fn(numbers, number) {
      list.append(numbers, [number])
    })
    as "opcode.0x262: the client refuses a unit id it has seen, so a connection that leaves and joins again is a new unit, and the ids are 1 to 20 with none repeated"
}

pub fn a_map_started_at_the_last_unit_id_crashes_naming_the_limit_on_the_next_join_test() -> Nil {
  use <- owned_test.run(5000)
  // `take_unit_id`: ids below 2^20 are given, so the last id is 1_048_575. A map that has
  // given all before it gives that one, and the join after it crashes the map, which ends
  // its run and its players' connections.
  let last = 1_048_575
  let #(state, last_join) =
    join(
      state: map.with_next_unit_id(state: started(), next_unit_id: last),
      connection: 1,
      caller: 1,
    )
  assert unit_of(last_join, 1) == last
    as "the map gives the last id below the limit"
  let #(full, _) = leave(state:, connection: 1, caller: 2)
  let crashed =
    exception.rescue(fn() { join(state: full, connection: 1, caller: 3) })
  let assert Error(exception.Errored(panic_term)) = crashed
    as "`take_unit_id`: ids below 2^20 are given, so the join after the last one crashes the map, which ends its run and its players' connections"
  assert decode.run(
      panic_term,
      decode.field(
        atom.to_dynamic(atom.create("message")),
        decode.string,
        fn(message) { decode.success(message) },
      ),
    )
    == Ok("a map has given every unit id below 2^20")
    as "the crash names the limit, not a bare match failure"
  Nil
}

pub fn a_players_connection_ending_removes_the_player_so_its_next_join_is_a_new_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) = join(state: started(), connection: 7, caller: 1)
  let #(state, ended) = feed(state, WatchEnded(WatchId(1), step.Crashed))
  assert ended == Effects([])
    as "the unit's end removes the player, as a connection's end did; nothing is sent to the unit that ended and no other player saw it"
  let #(_, again) = join(state:, connection: 7, caller: 2)
  assert unit_of(first, 1) == 1
  assert unit_of(again, 2) == 2
    as "the connection that left is no longer in the map: its join is a new player, not the old unit"
  assert support.logs_of(step: again, level: LogError) == []
    as "no error: it is not a second join of a connection in the map"
}

pub fn a_character_whose_look_the_tables_lack_is_answered_with_fewer_visuals_test() -> Nil {
  use <- owned_test.run(5000)
  let unknown = Character(..map_support.character(107), race_id: RaceId(3))
  let #(_, taken) =
    join_as(state: started(), connection: 7, caller: 1, character: unknown)
  assert support.replies(taken)
    == [
      #(
        CallerId(1),
        answer_of(
          character: unknown,
          unit_id: 1,
          body: [],
          address: map_support.address_for(incarnation:, number: 1, rank: 7),
        ),
      ),
    ]
    as "the tables hold no CharacterCustomization row of race 3, so the body is empty, the Novice set is still worn and the join is still answered with the unit, as for any character"
  assert support.logs_of(step: taken, level: LogError) == []
  assert list.length(support.watches(taken)) == 1
    as "the player is in the map, and its connection watched"
}

pub fn a_character_whose_class_and_faction_have_no_novice_set_is_refused_and_takes_no_unit_id_test() -> Nil {
  use <- owned_test.run(5000)
  let setless = Character(..map_support.character(107), class_id: ClassId(99))
  let #(state, taken) =
    join_as(state: started(), connection: 7, caller: 1, character: setless)
  assert support.replies(taken)
    == [
      #(
        CallerId(1),
        map_message.NotJoined(reason: map_message.NoLoadout(
          class_id: 99,
          faction_id: 166,
        )),
      ),
    ]
    as "no Novice set holds class 99, so the join is refused: the map does not crash on one character's data, which would end every player's connection"
  assert list.length(support.logs_of(step: taken, level: LogError)) == 1
    as "the refusal is an error line"
  assert support.watches(taken) == []
    as "the refused player is not in the map, so no watch is opened on its connection"
  let #(_, second) = join(state:, connection: 8, caller: 2)
  assert unit_of(second, 2) == 1
    as "the refused join took no unit id, so the next player is unit 1"
}

pub fn a_watch_that_names_no_player_is_an_error_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) = join(state: started(), connection: 7, caller: 1)
  let #(state, taken) = feed(state, WatchEnded(WatchId(9), step.Crashed))
  let assert [line] = support.logs_of(step: taken, level: LogError)
    as "a watch the rule never opened is a bug"
  assert line.about
    == step.About(..step.no_one, map: Some(MapId(world_id: 3460, instance: 0)))
    as "the line is about the map only: no connection or character is known"
  let #(_, second) = join(state:, connection: 8, caller: 2)
  assert unit_of(first, 1) == 1 && unit_of(second, 2) == 2
    as "the stray watch end changed nothing: the next join is the next unit id"
}

// ---- a player leaves ----

/// A leave of the connection as the map's caller number `caller`.
fn leave(
  state state: State,
  connection connection: Int,
  caller caller: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state,
    OwnEvent(Asked(
      caller: CallerId(caller),
      message: Leave(unit: map_support.unit(state:, connection:)),
    )),
  )
}

pub fn a_leave_removes_the_player_and_its_unit_drops_its_watch_and_is_answered_left_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) = join(state: started(), connection: 7, caller: 1)
  let #(state, other) = join(state:, connection: 8, caller: 2)
  let first_address = map_support.address_for(incarnation:, number: 1, rank: 7)
  let second_address = map_support.address_for(incarnation:, number: 2, rank: 8)
  let #(state, left) = leave(state:, connection: 7, caller: 3)
  assert support.effects_of(left)
    == [
      OwnEffect(step.Send(step.Unit(first_address), map_message.Left)),
      Unwatch(WatchId(1)),
      OwnEffect(step.Send(
        step.Unit(second_address),
        map_message.Noticed(notice: map_message.PlayerUnseen(
          unit_id: unit_of(first, 1),
          generation: generation.first(),
        )),
      )),
      OwnEffect(step.Send(
        step.Unit(second_address),
        map_message.Noticed(notice: map_message.UnseenBy(
          by: map_support.address_for(incarnation:, number: 1, rank: 7),
          generation: generation.after(generation: generation.first()),
        )),
      )),
      OwnEffect(Reply(CallerId(3), Left)),
    ]
    as "the unit's group is emptied and its watch, which the join opened as watch 1, is dropped: the connection goes on after its camp, so the map must not hold it as a player; the other player, who saw it, is told its unit is unseen (its 0x355) and its viewer 7 is gone; then the leave is answered"
  assert support.logs(left) == []
  let #(_, again) = join(state:, connection: 7, caller: 4)
  assert unit_of(first, 1) == 1 && unit_of(other, 2) == 2
  assert unit_of(again, 4) == 3
    as "opcode.0x262: a later play is a new unit with a unit id never given before, the client refuses one it has seen"
  assert support.logs_of(step: again, level: LogError) == []
    as "the connection was not in the map any more, so its join is no second join"
  assert support.watches(again)
    == [
      #(
        WatchId(3),
        step.Unit(map_support.address_for(incarnation:, number: 3, rank: 7)),
      ),
    ]
    as "and its new unit is watched, under a new watch id"
}

pub fn a_leave_from_a_connection_not_in_the_map_logs_an_error_changes_nothing_and_is_answered_left_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) = join(state: started(), connection: 7, caller: 1)
  let #(state, left) = leave(state:, connection: 9, caller: 2)
  let assert [line] = support.logs_of(step: left, level: LogError)
    as "the connection's rule leaves once, so a leave of one that is not here is a bug"
  assert line.about
    == step.About(
      ..step.no_one,
      unit: Some(map_support.unit(state:, connection: 9)),
      map: Some(MapId(world_id: 3460, instance: 0)),
    )
    as "the line is about the unit and the map"
  assert support.replies(left) == [#(CallerId(2), Left)]
    as "the answer lets the connection go on"
  assert support.watches(left) == []
    && list.length(support.effects_of(left)) == 2
    as "no watch is dropped: the error and the answer are all the step holds"
  let #(_, rejoin) = join(state:, connection: 8, caller: 5)
  assert unit_of(first, 1) == 1 && unit_of(rejoin, 5) == 2
    as "the stray leave spent no unit id"
}

pub fn a_joined_unit_carries_the_body_of_its_look_and_no_worn_item_for_every_set_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(novice_tables.sets(), fn(set) {
    let character =
      Character(
        ..map_support.character(107),
        class_id: ClassId(set.class_id),
        faction_id: set.faction_id,
      )
    let #(_, taken) =
      join_as(state: started(), connection: 7, caller: 1, character:)
    let assert [#(_, Joined(unit:, ..))] = support.replies(taken)
      as "one reply answers the join"
    assert unit.tail.item_visuals != []
      && list.all(unit.tail.item_visuals, fn(visual) { visual.slot >= 24 })
      as {
        "the map's unit of CharacterCreation row "
        <> int.to_string(set.creation_id)
        <> " holds the body of its look (slots 24 to 39) and no worn item: the held items are the only source of gear, put in by the connection's entry (genesis_prime/shared/item/gear)"
      }
  })
}

/// What the map's panic says when `event` reaches it.
fn crash_of(
  event event: Event(ServiceEvent(map_message.Message, step.NoAnswer)),
) -> String {
  let assert Error(exception.Errored(panic_term)) =
    exception.rescue(fn() { feed(started(), event) })
    as "an input of the wrong kind crashes the map"
  let assert Ok(message) =
    decode.run(
      panic_term,
      decode.field(
        atom.to_dynamic(atom.create("message")),
        decode.string,
        fn(message) { decode.success(message) },
      ),
    )
    as "the crash names what the map takes"
  message
}

pub fn a_tell_sent_as_an_ask_and_an_ask_sent_as_a_tell_panic_test() -> Nil {
  use <- owned_test.run(10_000)
  let address = map_support.address_for(incarnation:, number: 1, rank: 7)
  let tell = map_message.Tells(map_message.Ready(unit: address, seq: 0))
  let join =
    Join(
      joiner: step.ConnectionId(7),
      character: map_support.character(107),
      place: place_support.live_character_place(),
      alive: True,
      hidden: set.new(),
      start: join_support.start(),
      ordinal: 1,
      stamp: step.Now(monotonic_ms: 0, filetime: 0),
      writer: None,
      plugs: [],
    )
  let rows = [
    #("Asked(Tells)", OwnEvent(Asked(caller: CallerId(1), message: tell))),
    #("Told(Join)", OwnEvent(step.Told(message: join))),
    #("Told(Leave)", OwnEvent(step.Told(message: Leave(unit: address)))),
    #(
      "Told(Summon)",
      OwnEvent(
        step.Told(message: map_message.Summon(
          unit: address,
          creature_id: id.Creature2Id(1),
          level: None, lasts_ms: None)),
      ),
    ),
    #("Told(Look)", OwnEvent(step.Told(message: map_message.Look))),
    #(
      "Told(InUse)",
      OwnEvent(step.Told(message: map_message.InUse(saved_at_unix_ms: None))),
    ),
    #(
      "Told(ResetCopy)",
      OwnEvent(
        step.Told(message: map_message.ResetCopy(
          unless_made_since_unix_ms: None,
        )),
      ),
    ),
  ]
  list.each(rows, fn(row) {
    assert crash_of(event: row.1)
      == "a map is asked Join, Leave, Summon, Look, InUse and ResetCopy and told Tells only"
      as {
        row.0
        <> ": the map's panic arms refuse an ask sent as a tell and a tell sent as an ask"
      }
  })
}
