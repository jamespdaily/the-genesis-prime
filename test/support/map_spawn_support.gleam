//// What the tests of a map that starts and stops creatures share: the map's
//// inputs as a connection or a timer makes them, at a time of the test's choosing,
//// and the effects of a step by kind. A rule's test drives the clock through the
//// inputs' times, so no test waits.

import genesis_prime/data/message/duel_end_reason
import genesis_prime/data/message/duel_failure
import genesis_prime/data/table/id.{type PrerequisiteId, Spell4Id}
import genesis_prime/data/world/public_event.{type Record}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message.{Join, Leave, Moved, Tells} as map_message
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/recording/writer.{type Writer}
import genesis_prime/platform/step/step.{
  type Event, type QuietServiceStep, type ServiceEvent, Asked, CallerId,
  CancelServiceTimer, ConnectionId, Creature, OwnEffect, OwnEvent, Reply, Send,
  ServiceTimerFired, StartCreature, StartServiceTimer, Started, Told,
}
import genesis_prime/platform/store/store.{type Character, Character}
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/combat/kill_share.{type Hit}
import genesis_prime/shared/creature/creature_kind.{type Kinds, Kind, Kinds}
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/public_event/news
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}
import gleam/string
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/fixture_tables
import support/join_support
import support/place_support
import support/planted_table

/// The time the map starts at on the monotonic clock.
pub const started_at_ms = 5000

pub const ship = MapId(world_id: 3460, instance: 0)

/// Far from every spawn the tests stand: no creature is in sight there.
pub const far = 50_000.0

/// A place `x` units along the world's x axis in Warfare Woods.
pub fn at(x: Float) -> Place {
  standing(x:, y: 0.0)
}

/// A place in Warfare Woods `x` along and `y` up, at z 0.
pub fn standing(x x: Float, y y: Float) -> Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: spawn_support.warfare_woods,
    x:,
    y:,
    z: 0.0,
  )
}

/// The map's step on `event` at `at_ms` of the monotonic clock. Its system clock reads `at_ms`
/// Unix milliseconds, so a test names one number for both.
pub fn feed(
  state state: State,
  at_ms at_ms: Int,
  event event: Event(ServiceEvent(map_message.Message, step.NoAnswer)),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let filetime = support.filetime_of_unix_ms(at_ms)
  let now = step.Now(monotonic_ms: at_ms, filetime:)
  map.step(state, step.Input(now:, event:))
}

/// A map with a spawn at each of these x positions, numbered from 1, started.
pub fn started(
  at xs: List(Float),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  started_with(at: xs, kinds: default_kinds())
}

/// The kinds of the tests' maps: the server's 60 s default for every creature.
pub fn default_kinds() -> Kinds {
  Kinds(
    default: Kind(
      respawn_ms: map_support.respawn_ms,
      attack_spell4_id: Spell4Id(5649),
      alternate_spell4_ids: [],
      attack_interval_ms: 1500,
      guard: option.None,
      specials: [],
    ),
    no_strike: set.new(),
    by_creature: dict.new(),
  )
}

/// The same with the kinds the test chooses.
pub fn started_with(
  at xs: List(Float),
  kinds kinds: Kinds,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let state =
    map_support.standing_with(
      incarnation: 1,
      spawns: list.index_map(xs, fn(x, index) {
        spawn_support.battle_beast(number: index + 1, x:)
      }),
      kinds:,
    )
  feed(state:, at_ms: started_at_ms, event: OwnEvent(Started))
}

/// A map with these spawns, started, on the default kinds.
pub fn started_with_spawns(spawns spawns: List(Spawn)) -> State {
  let state =
    map_support.standing_with(incarnation: 1, spawns:, kinds: default_kinds())
  let #(state, _) = feed(state:, at_ms: started_at_ms, event: OwnEvent(Started))
  state
}

/// A join of connection `connection` at `x`, at time `at_ms`.
pub fn join(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  join_as(state:, at_ms:, connection:, x:, alive: True)
}

/// A join of connection `connection` at `x`, at time `at_ms`, of a player of the faction
/// `faction_id` (the Exile's 167 or the Dominion's 166), with its unit started.
pub fn join_of_faction(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
  faction_id faction_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, first) =
    join_unstarted_of(
      state:,
      at_ms:,
      connection:,
      character: Character(
        ..map_support.character(100 + connection),
        faction_id:,
      ),
      place: at(x),
      alive: True,
      hidden: set.new(),
      writer: None,
    )
  with_unit_started(state:, first:, take: fn(state, event) {
    feed(state:, at_ms:, event:)
  })
}

/// A join of connection `connection` at `x`, at time `at_ms`, of a player that enters
/// alive or, with `alive` False, dead.
pub fn join_as(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
  alive alive: Bool,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  join_hiding(state:, at_ms:, connection:, x:, alive:, hidden: set.new())
}

/// A join of connection `connection` at `x`, at time `at_ms`, of a player for whom
/// these visibility prerequisites fail, with its unit started: the step is the join's own (the
/// removal of an earlier unit of the connection, `StartUnit`), then the step that takes the
/// unit's start (`UnitStarted`), as one list of effects with the `StartUnit` shown as the
/// `Watch` on the unit it opens. The state is the map after both.
pub fn join_hiding(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
  alive alive: Bool,
  hidden hidden: Set(PrerequisiteId),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  join_hiding_at(state:, at_ms:, connection:, place: at(x), alive:, hidden:)
}

/// As `join_hiding`, at a place of any height and depth in the test map's world instead of at `x`.
pub fn join_hiding_at(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  place place: Place,
  alive alive: Bool,
  hidden hidden: Set(PrerequisiteId),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, first) =
    join_unstarted_at(
      state:,
      at_ms:,
      connection:,
      place:,
      alive:,
      hidden:,
      writer: None,
    )
  with_unit_started(state:, first:, take: fn(state, event) {
    feed(state:, at_ms:, event:)
  })
}

/// One input at `at_ms`, then, when the step started a unit, the step that takes the unit's
/// start (`with_unit_started`).
pub fn step_with_start(
  state state: State,
  at_ms at_ms: Int,
  event event: Event(ServiceEvent(map_message.Message, step.NoAnswer)),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, first) = feed(state:, at_ms:, event:)
  with_unit_started(state:, first:, take: fn(state, event) {
    feed(state:, at_ms:, event:)
  })
}

/// The join's step `first` followed by the step that takes the unit's start, as one list of
/// effects with the `StartUnit` shown as the `Watch` on the unit it opens; `take` feeds the map an
/// event. A step that starts no unit is as it was.
pub fn with_unit_started(
  state state: State,
  first first: QuietServiceStep(map_message.Outgoing),
  take take: fn(State, Event(ServiceEvent(map_message.Message, step.NoAnswer))) ->
    #(State, QuietServiceStep(map_message.Outgoing)),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  case started_unit(first) {
    Error(Nil) -> #(state, first)
    Ok(#(watch, _)) -> {
      let #(state, second) = take(state, OwnEvent(step.UnitStarted(watch:)))
      #(
        state,
        step.Effects(list.append(
          list.map(support.effects_of(first), fn(effect) {
            case effect {
              OwnEffect(step.StartUnit(watch:, address:, ..)) ->
                step.Watch(watch:, target: step.Unit(address))
              other -> other
            }
          }),
          support.effects_of(second),
        )),
      )
    }
  }
}

/// A join of connection `connection` at `x`, at time `at_ms`: its own step only, which ends
/// in the unit's `StartUnit`, and no outcome.
pub fn join_unstarted(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
  alive alive: Bool,
  hidden hidden: Set(PrerequisiteId),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  join_unstarted_recorded(
    state:,
    at_ms:,
    connection:,
    x:,
    alive:,
    hidden:,
    writer: None,
  )
}

/// As `join_unstarted`, the join carrying the writer of its connection's recording when `writer`
/// is given.
pub fn join_unstarted_recorded(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
  alive alive: Bool,
  hidden hidden: Set(PrerequisiteId),
  writer writer: Option(Writer),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  join_unstarted_at(
    state:,
    at_ms:,
    connection:,
    place: at(x),
    alive:,
    hidden:,
    writer:,
  )
}

/// As `join_unstarted_recorded`, at a place of any height and depth in the test map's world instead of at `x`.
pub fn join_unstarted_at(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  place place: Place,
  alive alive: Bool,
  hidden hidden: Set(PrerequisiteId),
  writer writer: Option(Writer),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  join_unstarted_of(
    state:,
    at_ms:,
    connection:,
    character: map_support.character(100 + connection),
    place:,
    alive:,
    hidden:,
    writer:,
  )
}

/// A join of connection `connection` of this character at `place`, at time `at_ms`: its own
/// step only, which ends in the unit's `StartUnit`, and no outcome.
pub fn join_unstarted_of(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  character character: Character,
  place place: Place,
  alive alive: Bool,
  hidden hidden: Set(PrerequisiteId),
  writer writer: Option(Writer),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(Asked(
      caller: CallerId(connection),
      message: Join(
        joiner: ConnectionId(connection),
        character:,
        place:,
        alive:,
        hidden:,
        start: join_support.start(),
        ordinal: 1,
        stamp: step.Now(monotonic_ms: 0, filetime: 0),
        writer:,
        plugs: [],
      ),
    )),
  )
}

/// The watch and the address of the unit the step asks to start, and none when it starts no
/// unit.
pub fn started_unit(
  taken: QuietServiceStep(map_message.Outgoing),
) -> Result(#(step.WatchId, UnitAddress), Nil) {
  list.find_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.StartUnit(watch:, address:, ..)) -> Ok(#(watch, address))
      _ -> Error(Nil)
    }
  })
}

/// The connection's tell that the visibility prerequisites failing for its player
/// are now these, at time `at_ms`.
pub fn visibility_changed(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  hidden hidden: Set(PrerequisiteId),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.VisibilityChanged(
          unit: map_support.unit(state:, connection:),
          hidden:,
        )),
      ),
    ),
  )
}

/// A move of connection `connection` to `x`, at time `at_ms`.
pub fn move(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: Tells(Moved(
          unit: map_support.unit(state:, connection:),
          place: at(x),
          seq: at_ms,
        )),
      ),
    ),
  )
}

/// A leave of connection `connection`, at time `at_ms`.
pub fn leave(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(Asked(
      CallerId(99),
      Leave(unit: map_support.unit(state:, connection:)),
    )),
  )
}

/// The sweep timer's firing, at time `at_ms`.
pub fn sweep(
  state state: State,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(ServiceTimerFired(timer: map.sweep_timer)),
  )
}

/// A connection's tell that a player's use released the unit `unit_id`, at time
/// `at_ms`.
pub fn released(
  state state: State,
  at_ms at_ms: Int,
  unit_id unit_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(
          map_message.FromCharacter(map_message.Released(unit_id:)),
        ),
      ),
    ),
  )
}

/// The player of connection `connection` calls the creature `creature_id` for `lasts_ms`, as a
/// guild perk's summon does, at time `at_ms`.
pub fn call_creature(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  creature_id creature_id: id.Creature2Id,
  lasts_ms lasts_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(
          map_message.FromCharacter(map_message.CallCreature(
            unit: map_support.unit(state:, connection:),
            creature_id:,
            lasts_ms:,
          )),
        ),
      ),
    ),
  )
}

/// The player of connection `connection` asks to sit in the chair that is the unit `chair_unit_id`,
/// at time `at_ms`.
pub fn claim_chair(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  chair_unit_id chair_unit_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(
          map_message.FromCharacter(map_message.ClaimChair(
            unit: map_support.unit(state:, connection:),
            chair_unit_id:,
          )),
        ),
      ),
    ),
  )
}

/// The player of connection `connection` leaves the chair that is the unit `chair_unit_id`, at
/// time `at_ms`.
pub fn release_chair(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  chair_unit_id chair_unit_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(
          map_message.FromCharacter(map_message.ReleaseChair(
            unit: map_support.unit(state:, connection:),
            chair_unit_id:,
          )),
        ),
      ),
    ),
  )
}

/// Whether the map holds no state for the spawn.
pub fn dormant(state state: State, spawn spawn: Int) -> Bool {
  map.spawn_state(state:, spawn: SpawnId(spawn)) == Error(Nil)
}

/// The unit id and life of the creature of the spawn, in any state that runs one.
pub fn creature_of(state state: State, spawn spawn: Int) -> #(Int, Int) {
  case map.spawn_state(state:, spawn: SpawnId(spawn)) {
    Ok(map.Live(unit_id:, life:, ..))
    | Ok(map.Retiring(unit_id:, life:))
    | Ok(map.Respawning(unit_id:, life:))
    | Ok(map.Releasing(unit_id:, life:, ..)) -> #(unit_id, life)
    Ok(map.WaitingForRestart) | Ok(map.Failed) | Error(Nil) ->
      panic as "the spawn holds no creature"
  }
}

/// The relation the map holds between the creature of a spawn and a connection, while the
/// spawn is live or releasing.
pub fn relation_of(
  state state: State,
  spawn spawn: Int,
  connection connection: Int,
) -> Option(map.Relation) {
  case map.spawn_state(state:, spawn: SpawnId(spawn)) {
    Ok(map.Live(relations:, ..)) | Ok(map.Releasing(relations:, ..)) ->
      dict.get(relations, map_support.unit(state:, connection:))
      |> option.from_result
    Ok(map.Retiring(..))
    | Ok(map.Respawning(..))
    | Ok(map.WaitingForRestart)
    | Ok(map.Failed)
    | Error(Nil) -> None
  }
}

/// The generation of the relation the map holds.
pub fn generation_of(
  state state: State,
  spawn spawn: Int,
  connection connection: Int,
) -> Generation {
  let assert Some(map.Relation(generation:, ..)) =
    relation_of(state:, spawn:, connection:)
    as "the map holds the relation"
  generation
}

/// The creatures a step starts, each with the watch it is to be under, in the
/// order named.
pub fn starts(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(step.WatchId, step.CreatureStart)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(StartCreature(watch:, creature:)) -> Ok(#(watch, creature))
      OwnEffect(step.StartUnit(..))
      | OwnEffect(Reply(..))
      | OwnEffect(Send(..))
      | OwnEffect(StartServiceTimer(..))
      | OwnEffect(CancelServiceTimer(..))
      | step.Watch(..)
      | step.Unwatch(..)
      | step.Log(..)
      | step.Stop -> Error(Nil)
    }
  })
}

/// The first viewers a creature is started for, each by its unit address, in the order
/// the map named them.
pub fn first_viewers(start start: step.CreatureStart) -> List(UnitAddress) {
  list.map(start.viewers, fn(viewer) { viewer.0 })
}

/// The timers a step starts, each with its id's number and its delay.
pub fn timers(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, Int)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(StartServiceTimer(timer: step.TimerId(number), after_ms:)) ->
        Ok(#(number, after_ms))
      OwnEffect(Reply(..))
      | OwnEffect(Send(..))
      | OwnEffect(StartCreature(..))
      | OwnEffect(step.StartUnit(..))
      | OwnEffect(CancelServiceTimer(..))
      | step.Watch(..)
      | step.Unwatch(..)
      | step.Log(..)
      | step.Stop -> Error(Nil)
    }
  })
}

/// A creature of life `life` tells the map at `at_ms` that it was killed (`KillShared`), with
/// the credit, which names its unit, and the players that hit it.
pub fn share_kill(
  state state: State,
  at_ms at_ms: Int,
  life life: Int,
  credit credit: Credit,
  hits hits: List(Hit),
  fights fights: Bool,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.KillShared(
          life:,
          credit:,
          hits:,
          fights:,
        )),
      ),
    ),
  )
}

/// The kill credits the step sends, each with the unit it goes to, in order.
pub fn credits_sent(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(step.Address, Credit)) {
  list.filter_map(sends(taken), fn(sent) {
    case sent {
      #(
        to,
        map_message.Relayed(delivered: map_message.Tell(payload: map_message.KillCredit(
          credit:,
        ))),
      ) -> Ok(#(to, credit))
      _ -> Error(Nil)
    }
  })
}

/// What the step sends, to whom, in order.
pub fn sends(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(step.Address, map_message.Outgoing)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(Send(to:, message:)) -> Ok(#(to, message))
      OwnEffect(StartCreature(..))
      | OwnEffect(step.StartUnit(..))
      | OwnEffect(Reply(..))
      | OwnEffect(StartServiceTimer(..))
      | OwnEffect(CancelServiceTimer(..))
      | step.Watch(..)
      | step.Unwatch(..)
      | step.Log(..)
      | step.Stop -> Error(Nil)
    }
  })
}

/// What the step sends to creatures, by the creature's unit id, its life and what it says
/// (`Watched by 1`), in the order sent.
pub fn creatures_told(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, Int, String)) {
  list.filter_map(sends(taken), fn(sent) {
    case sent.0 {
      Creature(unit_id:, life:, ..) -> Ok(#(unit_id, life, said(sent.1)))
      _ -> Error(Nil)
    }
  })
}

/// What the step sends to creatures, by the creature's unit id and what it says
/// (`Watched by 1`), in the order sent.
pub fn creature_sends(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  list.map(creatures_told(taken), fn(sent) { #(sent.0, sent.2) })
}

/// What the step tells creatures of the rings, by the creature's unit id and what
/// it says (`Approached by 1`, `Withdrew by 1`), in the order sent.
pub fn ring_sends(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  creature_sends(taken)
  |> list.filter(fn(sent) {
    case sent.1 {
      "Approached by " <> _ | "Withdrew by " <> _ -> True
      _ -> False
    }
  })
}

/// What the step tells creatures of the rings and of a death, by the creature's unit id
/// and what it says (`Approached by 1`, `PlayerDied by 1`), in the order sent.
pub fn ring_and_death_sends(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  creature_sends(taken)
  |> list.filter(fn(sent) {
    case sent.1 {
      "Approached by " <> _ | "Withdrew by " <> _ | "PlayerDied by " <> _ ->
        True
      _ -> False
    }
  })
}

/// What the step tells creatures of a death, by the creature's unit id and what it
/// says (`PlayerDied by 1`), in the order sent.
pub fn death_sends(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  creature_sends(taken)
  |> list.filter(fn(sent) {
    case sent.1 {
      "PlayerDied by " <> _ -> True
      _ -> False
    }
  })
}

/// What the step sends to players' connections, by the connection's number and
/// what it says, in connection order.
pub fn player_sends(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  support.sends(taken)
  |> list.map(fn(sent) { #(sent.0, said(sent.1)) })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// A duel's news that names its two units, as `said` words it.
pub fn duel_pair(news: String, first: Int, second: Int) -> String {
  "Duel "
  <> news
  <> " "
  <> int.to_string(first)
  <> " of "
  <> int.to_string(second)
}

pub fn said(message: map_message.Outgoing) -> String {
  case message {
    map_message.Noticed(notice: map_message.SeenBy(by:, ..)) ->
      "Watched by " <> int.to_string(unit_address.rank(address: by))
    map_message.Noticed(notice: map_message.Gone(unit_id:)) ->
      "Gone " <> int.to_string(unit_id)
    map_message.Noticed(notice: map_message.ObjectsSeen(units:)) ->
      "Objects seen "
      <> string.join(
        list.map(units, fn(unit) {
          int.to_string(static_object.unit_id(created: unit.1))
        }),
        " ",
      )
    map_message.Noticed(notice: map_message.ObjectsUnseen(unit_ids:)) ->
      "Objects unseen " <> string.join(list.map(unit_ids, int.to_string), " ")
    map_message.Noticed(notice: map_message.PlugsStood(buildings:)) ->
      "Plugs stood "
      <> string.join(
        list.map(buildings, fn(building) {
          int.to_string(building.unit_id)
          <> " of world "
          <> int.to_string(building.world_id)
        }),
        " ",
      )
    map_message.Noticed(notice: map_message.UnseenBy(by:, ..)) ->
      "Unwatched by " <> int.to_string(unit_address.rank(address: by))
    map_message.Noticed(notice: map_message.ForCharacter(answer:)) ->
      case answer {
        map_answer.ChairClaimed(chair_unit_id:) ->
          "Chair claimed " <> int.to_string(chair_unit_id)
        map_answer.ChairRefused(chair_unit_id:) ->
          "Chair refused " <> int.to_string(chair_unit_id)
        map_answer.PropStood(decor_id:, unit_id:) ->
          "Prop "
          <> int.to_string(decor_id)
          <> " stood "
          <> int.to_string(unit_id)
        map_answer.PlotChanged(change:) ->
          "Plot changed placed "
          <> string.join(list.map(change.placed, int.to_string), ",")
          <> " gone "
          <> string.join(list.map(change.gone, int.to_string), ",")
          <> case change.house {
            map_answer.HouseNow(..) -> " house"
            map_answer.SameHouse -> ""
          }
      }
    map_message.Noticed(notice: map_message.Duel(news:)) ->
      case news {
        map_message.DuelFailed(reason:) ->
          "Duel failed " <> int.to_string(duel_failure.to_value(reason))
        map_message.DuelChallenged(challenger_unit_id:, opponent_unit_id:) ->
          duel_pair("challenge", challenger_unit_id, opponent_unit_id)
        map_message.DuelCountsDown(challenger_unit_id:, opponent_unit_id:) ->
          duel_pair("countdown", challenger_unit_id, opponent_unit_id)
        map_message.DuelStarted(challenger_unit_id:, opponent_unit_id:) ->
          duel_pair("start", challenger_unit_id, opponent_unit_id)
        map_message.DuelEnded(winner_unit_id:, loser_unit_id:, reason:) ->
          "Duel ended "
          <> int.to_string(winner_unit_id)
          <> " over "
          <> int.to_string(loser_unit_id)
          <> " reason "
          <> int.to_string(duel_end_reason.to_value(reason))
        map_message.DuelLeftArea -> "Duel left the area"
        map_message.DuelWarningCancelled -> "Duel warning cancelled"
      }
    map_message.Noticed(notice: map_message.SoldierEvent(news:)) ->
      "Soldier " <> string.inspect(news)
    map_message.Noticed(notice: map_message.DoorStands(unit_id:, stand:)) ->
      "Door "
      <> int.to_string(unit_id)
      <> " "
      <> int.to_string(static_object.stand_state(stand))
    map_message.Noticed(notice: map_message.ChairInUse(chair_unit_id:, in_use:)) ->
      "Chair "
      <> int.to_string(chair_unit_id)
      <> case in_use {
        True -> " in use"
        False -> " free"
      }
    map_message.Noticed(notice: map_message.PublicEvent(news:)) ->
      case news {
        news.Left(event_id:, ..) ->
          "Event left " <> int.to_string(event_id.value)
        news.Joined(snapshot:) ->
          "Event joined " <> int.to_string(snapshot.event_id.value)
        news.ObjectiveChanged(objective:) ->
          "Event objective "
          <> int.to_string(objective.id.value)
          <> " count "
          <> int.to_string(objective.count)
        news.Ended(end:) -> "Event ended " <> int.to_string(end.event_id.value)
        news.PointsChanged(event_id:, points:) ->
          "Event "
          <> int.to_string(event_id.value)
          <> " points "
          <> int.to_string(points)
        news.Marked(unit_id:, event_id:, ..) ->
          "Unit "
          <> int.to_string(unit_id)
          <> " marked for event "
          <> int.to_string(event_id.value)
      }
    map_message.Seen(by:, ..) ->
      "Seen by " <> int.to_string(unit_address.rank(address: by))
    map_message.Unseen(by:, ..) ->
      "Unseen by " <> int.to_string(unit_address.rank(address: by))
    map_message.Noticed(notice: map_message.UnitUnseen(unit_id:, ..)) ->
      "Creature unseen " <> int.to_string(unit_id)
    map_message.Noticed(notice: map_message.PlayerUnseen(unit_id:, ..)) ->
      "Player unseen " <> int.to_string(unit_id)
    map_message.Relayed(..) -> "Relayed"
    map_message.Left -> "Left"
    map_message.Retire -> "Retire"
    map_message.Walk(..) -> "Walk"
    map_message.Approached(member: step.RingMember(by:, ..)) ->
      "Approached by " <> int.to_string(unit_address.rank(address: by))
    map_message.Withdrew(by:) ->
      "Withdrew by " <> int.to_string(unit_address.rank(address: by))
    map_message.PlayerDied(by:) ->
      "PlayerDied by " <> int.to_string(unit_address.rank(address: by))
    map_message.CasterGone(by:) ->
      "CasterGone by " <> int.to_string(unit_address.rank(address: by))
    map_message.ToldCreature(by:, payload:) ->
      "Told "
      <> inbound_name(payload)
      <> " by "
      <> int.to_string(unit_address.rank(address: by))
    map_message.Joined(..)
    | map_message.NotJoined(..)
    | map_message.Summoned(..)
    | map_message.NotSummoned(..)
    | map_message.StartsUnit(..)
    | map_message.Looked(..)
    | map_message.UnitFailedToStart(..)
    | map_message.CopyUse(..)
    | map_message.CopyReset(..) -> "an answer"
  }
}

/// A move of connection `connection` to `place`, which holds a facing, at time
/// `at_ms`.
pub fn move_to(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  place place: Place,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: Tells(Moved(
          unit: map_support.unit(state:, connection:),
          place:,
          seq: at_ms,
        )),
      ),
    ),
  )
}

/// The first 0xF2 of connection `connection`'s client, at time `at_ms`.
pub fn ready(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.Ready(
          unit: map_support.unit(state:, connection:),
          seq: 0,
        )),
      ),
    ),
  )
}

/// The connection's tell that its player entered stealth (`stealthed` True) or left
/// it, at time `at_ms`.
pub fn stealth(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  stealthed stealthed: Bool,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.StealthChanged(
          unit: map_support.unit(state:, connection:),
          stealthed:,
        )),
      ),
    ),
  )
}

/// The connection's tell that its player died (`alive` False) or woke where its body
/// lies, at time `at_ms`.
pub fn life(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  alive alive: Bool,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.LifeChanged(
          unit: map_support.unit(state:, connection:),
          alive:,
        )),
      ),
    ),
  )
}

/// A development summon of Creature2 `creature_id` by connection `connection`'s
/// player, asked by caller `caller`, at time `at_ms`, with no level.
pub fn summon(
  state state: State,
  at_ms at_ms: Int,
  caller caller: Int,
  connection connection: Int,
  creature_id creature_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  summon_at_level(
    state:,
    at_ms:,
    caller:,
    connection:,
    creature_id:,
    level: None,
  )
}

/// A development summon as `summon` is, at `level` when there is one.
pub fn summon_at_level(
  state state: State,
  at_ms at_ms: Int,
  caller caller: Int,
  connection connection: Int,
  creature_id creature_id: Int,
  level level: Option(Int),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(Asked(
      caller: CallerId(caller),
      message: map_message.Summon(
        unit: map_support.unit(state:, connection:),
        creature_id: id.Creature2Id(creature_id),
        level:,
      ),
    )),
  )
}

/// The firing of the timer the map starts for the run-only spawn `spawn`: the
/// shell gives it after the summon's start is carried out, and a failure of the
/// start before it.
pub fn start_settled(
  state state: State,
  at_ms at_ms: Int,
  spawn spawn: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(ServiceTimerFired(timer: step.TimerId(spawn))),
  )
}

/// The end of the creature watched under `watch`, at time `at_ms`: its corpse
/// timer's stop, a crash or any other end ends the watch the same way.
pub fn creature_ended(
  state state: State,
  at_ms at_ms: Int,
  watch watch: step.WatchId,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(state:, at_ms:, event: step.WatchEnded(watch:, end: step.Crashed))
}

/// The start of a creature the shell could not carry out, as it gives the rule
/// that, at time `at_ms`.
pub fn creature_not_started(
  state state: State,
  at_ms at_ms: Int,
  watch watch: step.WatchId,
  reason reason: String,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(step.CreatureNotStarted(watch:, reason:)),
  )
}

/// A creature's tell that it lay dead or despawned until its corpse timer and stops now,
/// at time `at_ms`.
pub fn expired(
  state state: State,
  at_ms at_ms: Int,
  unit_id unit_id: Int,
  life life: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(message: map_message.Tells(map_message.Expired(unit_id:, life:))),
    ),
  )
}

/// The connections of the players a creature's start carries in its ring, in the order
/// carried.
pub fn ring_of(start start: step.CreatureStart) -> List(Int) {
  list.map(start.ring, fn(member) { unit_address.rank(address: member.by) })
}

/// What the step tells creatures, by the life of the creature told and what it says
/// (`Approached by 1`), in the order sent.
pub fn lives_told(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  list.map(creatures_told(taken), fn(sent) { #(sent.1, sent.2) })
}

/// How many relays to players the step sends.
pub fn relays_sent(taken: QuietServiceStep(map_message.Outgoing)) -> Int {
  list.count(player_sends(taken), fn(sent) { sent.1 == "Relayed" })
}

/// The name of a player's tell to a creature, as `said` writes it (`Told Strike by 1`).
pub fn inbound_name(payload: map_message.Inbound) -> String {
  case payload {
    map_message.Strike(..) -> "Strike"
    map_message.TargetMoved(..) -> "TargetMoved"
    map_message.StrikeAnswered(..) -> "StrikeAnswered"
    map_message.ModifierStarts(..) -> "ModifierStarts"
    map_message.ModifierEnds(..) -> "ModifierEnds"
    map_message.Thrown(..) -> "Thrown"
    map_message.Despawn(..) -> "Despawn"
    map_message.UnitStates(..) -> "UnitStates"
    map_message.CastViewSet(..) -> "CastViewSet"
    map_message.CastViewEnds(..) -> "CastViewEnds"
    map_message.ControlsEnd(..) -> "ControlsEnd"
  }
}

/// The tell of the player of the unit `from` to the creature `unit_id` of `life`, taken at
/// time `at_ms`.
pub fn tell_creature(
  state state: State,
  at_ms at_ms: Int,
  from from: UnitAddress,
  unit_id unit_id: Int,
  life life: Int,
  payload payload: map_message.Inbound,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.TellCreature(
          from:,
          unit_id:,
          life:,
          payload:,
        )),
      ),
    ),
  )
}

/// The unit id the step's one `Joined` answer gives the player.
pub fn joined_unit_id(taken: QuietServiceStep(map_message.Outgoing)) -> Int {
  let assert [unit_id] =
    list.filter_map(support.replies(taken), fn(reply) {
      case reply.1 {
        map_message.Joined(unit:, ..) -> Ok(unit.unit_id)
        map_message.NotJoined(..)
        | map_message.Summoned(..)
        | map_message.NotSummoned(..)
        | map_message.Left
        | map_message.StartsUnit(..)
        | map_message.UnitFailedToStart(..)
        | map_message.Noticed(..)
        | map_message.Seen(..)
        | map_message.Unseen(..)
        | map_message.Relayed(..)
        | map_message.Retire
        | map_message.Walk(..)
        | map_message.Approached(..)
        | map_message.Withdrew(..)
        | map_message.PlayerDied(..)
        | map_message.CasterGone(..)
        | map_message.Looked(..)
        | map_message.ToldCreature(..)
        | map_message.CopyUse(..)
        | map_message.CopyReset(..) -> Error(Nil)
      }
    })
    as "a join is answered with one Joined"
  unit_id
}

/// The address the step's `Joined` answer names, when it answers one.
pub fn joined_address(
  taken: QuietServiceStep(map_message.Outgoing),
) -> Result(UnitAddress, Nil) {
  list.find_map(support.replies(taken), fn(reply) {
    case reply.1 {
      map_message.Joined(address:, ..) -> Ok(address)
      _ -> Error(Nil)
    }
  })
}

/// The watch the step opens on the joiner's unit (its `StartUnit`'s).
pub fn watch_of(
  taken: QuietServiceStep(map_message.Outgoing),
) -> Result(step.WatchId, Nil) {
  list.find_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.StartUnit(watch:, ..)) | step.Watch(watch:, ..) ->
        Ok(watch)
      _ -> Error(Nil)
    }
  })
}

/// The seven spawns of `with_a_spawn_in_each_state`: the map, the watches of the two
/// players' connections, and the unit id and life of the creatures of spawns 1 to 4,
/// which run.
pub type SpawnStates {
  SpawnStates(
    state: State,
    first_watch: step.WatchId,
    second_watch: step.WatchId,
    units: List(#(Int, Int)),
  )
}

/// A map of seven spawns, three near the players and four far from them, with players 1
/// and 2 standing among the near ones: spawn 1 is live, 2 respawning (its creature
/// expired), 3 releasing (a use released it), 4 retiring (no one has seen it for the idle
/// stop), 5 waiting to restart (its creature crashed), 6 failed (its creature did not
/// start) and 7 dormant (its creature retired and ended with no one to see it).
pub fn with_a_spawn_in_each_state() -> SpawnStates {
  let near = [0.0, 20.0, 40.0]
  let far_spawns = list.map([0.0, 20.0, 40.0, 60.0], fn(x) { far +. x })
  let state =
    started_with_spawns(
      spawns: list.index_map(list.append(near, far_spawns), fn(x, index) {
        spawn_support.battle_beast(number: index + 1, x:)
      }),
    )
  let #(state, joined) = join(state:, at_ms: 6000, connection: 1, x: far)
  let assert [#(first_watch, _)] = support.watches(joined)
    as "the join opens a watch on the connection"
  let life_of = fn(state, spawn) { creature_of(state:, spawn:).1 }
  let #(state, _) =
    creature_ended(state:, at_ms: 6100, watch: step.WatchId(life_of(state, 5)))
  let #(state, _) =
    creature_not_started(
      state:,
      at_ms: 6200,
      watch: step.WatchId(life_of(state, 6)),
      reason: "planted",
    )
  let #(state, _) = move(state:, at_ms: 6300, connection: 1, x: 0.0)
  let #(state, joined) = join(state:, at_ms: 6400, connection: 2, x: 0.0)
  let assert [#(second_watch, _)] = support.watches(joined)
    as "the join opens a watch on the connection"
  let #(unit_2, life_2) = creature_of(state:, spawn: 2)
  let #(state, _) = expired(state:, at_ms: 6500, unit_id: unit_2, life: life_2)
  let #(unit_3, _) = creature_of(state:, spawn: 3)
  let #(state, _) = released(state:, at_ms: 6600, unit_id: unit_3)
  let #(state, _) = sweep(state:, at_ms: 80_000)
  let #(state, _) =
    creature_ended(
      state:,
      at_ms: 80_100,
      watch: step.WatchId(life_of(state, 7)),
    )
  let states =
    list.map([1, 2, 3, 4, 5, 6, 7], fn(spawn) {
      map.spawn_state(state:, spawn: SpawnId(spawn))
    })
  let assert [
    Ok(map.Live(..)),
    Ok(map.Respawning(..)),
    Ok(map.Releasing(..)),
    Ok(map.Retiring(..)),
    Ok(map.WaitingForRestart),
    Ok(map.Failed),
    Error(Nil),
  ] = states
    as "the seven spawns are live, respawning, releasing, retiring, waiting to restart, failed and dormant"
  SpawnStates(
    state:,
    first_watch:,
    second_watch:,
    units: list.map([1, 2, 3, 4], fn(spawn) { creature_of(state:, spawn:) }),
  )
}

/// Runs the body on a started map of World 3460 that runs the event of this record and
/// stores these spawns.
pub fn on_event(
  record record: Record,
  stored stored: List(Spawn),
  body body: fn(State) -> a,
) -> a {
  use tables <- fixture_tables.changes(edits: [
    #("PublicEvent", record.event_id.value, [
      #("worldId", planted_table.Integer(3460)),
    ]),
  ])
  let state =
    map_support.on_tables(
      tables:,
      spawns: stored,
      kinds: default_kinds(),
      events: [record],
    )
  let #(state, _) = feed(state:, at_ms: started_at_ms, event: OwnEvent(Started))
  body(state)
}

/// A creature's tell that it was killed with no player's hit, at time `at_ms`.
pub fn slain(
  state state: State,
  at_ms at_ms: Int,
  unit_id unit_id: Int,
  life life: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.Slain(
          unit_id:,
          life:,
          shared: False,
        )),
      ),
    ),
  )
}

/// The connection joins at `x` and its client is ready, both at `at_ms`, and the step the
/// ready took.
pub fn arrive(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, _) = join(state:, at_ms:, connection:, x:)
  ready(state:, at_ms:, connection:)
}

/// The creature of the spawn tells its map it was killed.
pub fn slay(
  state state: State,
  at_ms at_ms: Int,
  spawn spawn: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, life) = creature_of(state:, spawn:)
  slain(state:, at_ms:, unit_id:, life:)
}
