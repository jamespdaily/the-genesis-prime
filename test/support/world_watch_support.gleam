//// What the whole-world creature tests share: a world of beasts on a driven clock, the
//// joins of players standing in sight of them, the connections' messages read in order,
//// and what a caster's connection tells a creature, which it tells the map.

import genesis_prime/data/message/unit_create_creature.{type UnitCreateCreature}
import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/map/registry.{type MapProcess} as world_map_registry
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/service/service
import genesis_prime/platform/service/shell
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{type Character}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit.{Blow, Offence, Rolls, Worked}
import genesis_prime/shared/combat/strike_tell.{Key, Strike}
import genesis_prime/shared/creature/creature_path.{type Path}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/unit_news.{
  type PeerNews, CreatureAppeared, CreatureMoved, PeerNews,
}
import genesis_prime/shared/unit/unit_properties.{Change}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/creature/creature
import genesis_prime/unit/creature/creature_registry
import genesis_prime/unit/exchange.{SentByMap, SentByPeer}
import gleam/dict
import gleam/erlang/process.{type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import map/map_support
import root/ask_support
import shared/creature/spawn_support
import support/already_there
import support/driven_time
import support/event_wait
import support/join_support
import support/place_support
import support/world_support.{type Message, type World, ForUnit, Marker}
import tools/open_wait
import unit/cast/cast_support

pub const ship = MapId(world_id: 3460, instance: 0)

pub fn started(world: World) -> MapProcess {
  let assert Ok(found) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        world.maps,
        ship,
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "Maps started the map or found it running"
  found
}

/// The process of the creature that is unit `unit_id` in the run under `life`,
/// once it runs. A creature joins its address before its first step, inside the
/// map's step that starts it, so it is found once the clock's participants are
/// quiet; a creature the map never starts ends the wait at once, naming its address
/// (`driven_time.wait_for`).
pub fn creature_pid(
  time time: driven_time.Time,
  world world: World,
  run run: MapProcess,
  unit_id unit_id: Int,
  life life: Int,
) -> Pid {
  let find = fn() {
    creature_registry.find(
      world.creatures,
      map: ship,
      incarnation: run.incarnation,
      unit_id:,
      life:,
    )
  }
  driven_time.wait_for(
    time:,
    what: "the creature of unit "
      <> int.to_string(unit_id)
      <> " and life "
      <> int.to_string(life)
      <> " in the run "
      <> int.to_string(run.incarnation)
      <> " of the map "
      <> int.to_string(ship.world_id)
      <> "/"
      <> int.to_string(ship.instance)
      <> " to be started and join its address",
    condition: fn() { find() != Error(Nil) },
  )
  let assert Ok(pid) = find() as "the creature is found by its address"
  pid
}

/// Waits until the registry finds no creature at the address of `life`: the registry
/// drops a creature's address on its own monitor, in no order with the map's messages, so
/// a creature that has ended may be found for a moment (`group_registry`).
pub fn address_dropped(
  world world: World,
  run run: MapProcess,
  unit_id unit_id: Int,
  life life: Int,
) -> Nil {
  event_wait.until(
    "the registry noticed the end of the creature of life "
      <> int.to_string(life)
      <> " by itself, so it finds no creature at that life's address",
    fn() {
      creature_registry.find(
        world.creatures,
        map: ship,
        incarnation: run.incarnation,
        unit_id:,
        life:,
      )
      == Error(Nil)
    },
  )
}

/// The source of the modifier `modifier_starts` tells: cast 1, effect 1921.
pub fn modifier_source() -> unit_properties.Source {
  cast_support.source_of(cast_id: 1, effect_id: 1921)
}

/// A caster's property modifier on a creature, told by the player of the unit `by`: property
/// 100, mode 3, flat 0.5.
pub fn modifier_starts(by by: UnitAddress) -> creature.Message {
  creature.ModifierStarts(
    by:,
    source: modifier_source(),
    modifier: Change(
      property: UnitProperty2Id(100),
      mode: 3,
      multiplier: 1.0,
      flat: 0.5,
      per_level: 0.0,
    ),
  )
}

/// A forced move that throws a creature 10 units away from `sight_place` in 375 ms.
pub fn throw() -> forced_move.Throw {
  forced_move.Throw(
    move: forced_move.Move(
      way: forced_move.Away,
      mover: forced_move.Flight,
      min_distance: 10.0,
      max_distance: 10.0,
      flight_ms: 375,
      gravity: 0.0,
      flags: 1,
      height: 2.0,
    ),
    draws: forced_move.Draws(distance: 0.0, angle: 0.0),
    reference: forced_move.Reference(place: sight_place(), radius: 0.5),
  )
}

/// The path of a creature's 0x638 the connection was sent.
pub fn moved(message: Message) -> Result(Path, Nil) {
  case message {
    ForUnit(sent: SentByPeer(PeerNews(news: CreatureMoved(path:), ..)), ..) ->
      Ok(path)
    ForUnit(..) | Marker -> Error(Nil)
  }
}

/// The join of the connection as a player standing in sight of the creatures, an
/// ask answered with the player's own unit.
pub fn join(run run: MapProcess, connection connection: Int) -> Int {
  join_at(
    run:,
    connection:,
    character: map_support.character(number: 100 + connection),
    place: sight_place(),
  )
}

/// The connection leaves the map: an ask the map answers once its player is out.
pub fn left(run run: MapProcess, connection connection: Int) -> Nil {
  let #(_, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(
        run.subject,
        map_message.Leave(unit: address_of(run:, connection:)),
        reply,
      )
    })
  assert answer == map_message.Left as "the map answered the leave"
  Nil
}

/// Where `join` stands the player.
pub fn sight_place() -> Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: spawn_support.warfare_woods,
    x: 100.0,
    y: 0.0,
    z: 0.0,
  )
}

/// The join of the connection as a player standing at `place`.
pub fn join_at(
  run run: MapProcess,
  connection connection: Int,
  character character: Character,
  place place: Place,
) -> Int {
  let #(_, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(
        run.subject,
        map_message.Join(
          joiner: ConnectionId(connection),
          character:,
          place:,
          alive: True,
          hidden: set.new(),
          start: join_support.start(),
          ordinal: 1,
          stamp: step.Now(monotonic_ms: 0, filetime: 0),
          writer: None,
        ),
        reply,
      )
    })
  let assert map_message.Joined(unit:, ..) = answer
    as "the map answered the join"
  unit.unit_id
}

/// The player of `connection` moves to (`x`, `z`), the `seq`th move, a tell the map takes in
/// the order it takes its other inputs.
pub fn moved_to(
  run run: MapProcess,
  connection connection: Int,
  x x: Float,
  z z: Float,
  seq seq: Int,
) -> Nil {
  let _sent =
    service.tell_subject(
      run.subject,
      map_message.Tells(map_message.Moved(
        unit: address_of(run:, connection:),
        place: place_support.at(
          world_id: 3460,
          world_zone_id: spawn_support.warfare_woods,
          x:,
          y: 0.0,
          z:,
        ),
        seq:,
      )),
    )
  Nil
}

/// The next message the connection was sent that `wanted` takes, in the order
/// they came. The wait has no limit of its own: a message that never comes keeps
/// the test waiting past its deadline, which warns and names `what`.
pub fn next(
  received received: Subject(Message),
  what what: String,
  wanted wanted: fn(Message) -> Result(a, Nil),
) -> a {
  open_wait.named("this to arrive: " <> what, fn() { taken(received:, wanted:) })
}

pub fn taken(
  received received: Subject(Message),
  wanted wanted: fn(Message) -> Result(a, Nil),
) -> a {
  case wanted(process.receive_forever(received)) {
    Ok(found) -> found
    Error(Nil) -> taken(received:, wanted:)
  }
}

/// A creature's 0x262 as the connection was sent it, with the unit id it names.
pub fn appearance(message: Message) -> Result(UnitCreateCreature, Nil) {
  case appeared_news(message) {
    Ok(PeerNews(news: CreatureAppeared(unit:, ..), ..)) -> Ok(unit)
    Ok(PeerNews(..)) | Error(Nil) -> Error(Nil)
  }
}

/// The peer news of a creature's appearance, whole as the connection was sent it, so a test
/// can hand the same news to a real connection.
pub fn appeared_news(message: Message) -> Result(PeerNews, Nil) {
  case message {
    ForUnit(
      sent: SentByPeer(PeerNews(news: CreatureAppeared(..), ..) as news),
      ..,
    ) -> Ok(news)
    ForUnit(..) | Marker -> Error(Nil)
  }
}

/// What a connection is shown of a unit, in the order the connection was sent it: the
/// unit removed (0x355), or created (0x262) with the life it names.
pub type Shown {
  Removed
  Created(unit: UnitCreateCreature, life: Int)
}

/// The picture of a unit a message gives the connection, when it gives one.
pub fn shown(message: Message) -> Result(Shown, Nil) {
  case appeared_news(message) {
    Ok(PeerNews(news: CreatureAppeared(unit:, life:, ..), ..)) ->
      Ok(Created(unit:, life:))
    Ok(PeerNews(..)) | Error(Nil) ->
      case is_removal(message) {
        True -> Ok(Removed)
        False -> Error(Nil)
      }
  }
}

/// Short times for a world whose creatures stop: a creature no player has seen
/// for 100 ms stops at the next sweep, every 20 ms.
pub const idle_stop_ms = 100

pub const sweep_ms = 20

/// A world of one Battle Beast at x 0 whose maps and creatures take their time from
/// `time`, so a timer fires only when the test advances it.
pub fn one_beast_timed(
  time time: driven_time.Time,
  respawn_ms respawn_ms: Int,
  idle_stop_ms idle_stop_ms: Int,
) -> World {
  world_support.start(
    time:,
    spawns: [spawn_support.battle_beast(number: 1, x: 0.0)],
    respawn_ms:,
    idle_stop_ms:,
    sweep_ms:,
  )
}

/// A world with no spawn on the driven clock, whose Maps runs a map once the test has found it.
pub fn driven_world() -> World {
  world_support.start(
    time: driven_time.new(),
    spawns: [],
    respawn_ms: 1000,
    idle_stop_ms:,
    sweep_ms:,
  )
}

/// The connection is told the creature it saw is out of its sight (0x355). The map
/// sends it in the step that took the player's move, so the map has by then taken
/// the move and read the clock for it.
pub fn left_sight(
  received received: Subject(Message),
  what what: String,
) -> Nil {
  next(received:, what:, wanted: fn(message) {
    case is_removal(message) {
      True -> Ok(Nil)
      False -> Error(Nil)
    }
  })
}

/// The key of a strike the creature told the connection's player to take, when the message
/// is that.
pub fn strike_told(message: Message) -> Result(strike_tell.Key, Nil) {
  case message {
    ForUnit(
      sent: exchange.SentByFoe(strike_tell.Attacks(tell: Strike(key:, ..))),
      ..,
    ) -> Ok(key)
    ForUnit(..) | Marker -> Error(Nil)
  }
}

/// The outcome of the creature's answer to strike `cast_id`, when the message is
/// that answer.
pub fn answer_to(
  message message: Message,
  cast_id cast_id: Int,
) -> Result(strike_tell.Outcome, Nil) {
  case message {
    ForUnit(sent: exchange.SentByTarget(answered:), ..)
      if answered.key.cast_id == cast_id
    -> Ok(answered.outcome)
    ForUnit(..) | Marker -> Error(Nil)
  }
}

/// The strike of connection 1 on the Beast `unit_id` with one blow of `damage` of
/// `damage_type` (1 Physical, 2 Tech, 3 Magic) and no luck, told to the map as a caster's
/// connection tells it.
pub fn strike_with(
  run run: MapProcess,
  unit_id unit_id: Int,
  life life: Int,
  damage_type damage_type: Int,
  damage damage: Int,
  cast_id cast_id: Int,
) -> Nil {
  let assert creature.Strike(tell:) =
    strike_message(
      from: address_of(run:, connection: 1),
      unit_id:,
      damage_type:,
      damage:,
      cast_id:,
      occasion: strike_tell.AtGo(phase: 0),
    )
    as "the strike message holds a strike"
  told_creature(run:, unit_id:, life:, payload: map_message.Strike(tell:))
}

/// The strike of the player of the unit `from` on the Beast `unit_id` for `occasion`, with one
/// blow of `damage` of `damage_type` and no luck.
pub fn strike_message(
  from from: UnitAddress,
  unit_id unit_id: Int,
  damage_type damage_type: Int,
  damage damage: Int,
  cast_id cast_id: Int,
  occasion occasion: strike_tell.Occasion,
) -> creature.Message {
  strike_message_of(
    from:,
    unit_id:,
    damage_type:,
    amount: Worked(damage),
    cast_id:,
    occasion:,
  )
}

/// The strike of the player of the unit `from` on the Beast `unit_id` for `occasion`, with one
/// blow of `amount` of `damage_type` and no luck.
pub fn strike_message_of(
  from from: UnitAddress,
  unit_id unit_id: Int,
  damage_type damage_type: Int,
  amount amount: hit.Amount,
  cast_id cast_id: Int,
  occasion occasion: strike_tell.Occasion,
) -> creature.Message {
  creature.Strike(
    tell: Strike(
      key: Key(cast_id:, occasion:, unit_id:),
      from: step.Unit(from),
      offence: Offence(
        blows: [
          Blow(
            spell4_effects_id: 1,
            damage_type:,
            damage: amount,
            delay_ms: 0,
            threat_multiplier: 1.0,
          ),
        ],
        crit_chance: 0.0,
        crit_severity: 1.5,
        strikethrough: 0.0,
      ),
      striker: strike_tell.PlayerStriker(
        unit_id: 1,
        place: place_support.at(
          world_id: 3460,
          world_zone_id: 5967,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
        seq: 1,
        hit_radius: place_support.player_hit_radius,
        dead: False,
        rolls: Rolls(crit: 0.5, deflect: 0.5, glance: 0.5),
      ),
      controls: [],
      gates: [],
    ),
  )
}

/// The driven clock's reading.
pub fn clock_ms(time time: driven_time.Time) -> Int {
  let shell.ServiceTime(clock:, ..) = driven_time.service_time(time)
  let step.Now(monotonic_ms:, ..) = clock(wire_recording.Woken)
  monotonic_ms
}

/// What a connection was sent up to the answer to strike `cast_id`: the creatures'
/// 0x262s, how many removals (0x355) came, and the outcome. The creature sends the news
/// and the answer in its own order, so a removal it sent earlier is counted here.
pub fn heard_up_to_answer(
  received received: Subject(Message),
  cast_id cast_id: Int,
) -> #(List(UnitCreateCreature), Int, strike_tell.Outcome) {
  open_wait.named("the answer to strike " <> int.to_string(cast_id), fn() {
    tally(received:, cast_id:, appeared: [], removals: 0)
  })
}

pub fn tally(
  received received: Subject(Message),
  cast_id cast_id: Int,
  appeared appeared: List(UnitCreateCreature),
  removals removals: Int,
) -> #(List(UnitCreateCreature), Int, strike_tell.Outcome) {
  let message = process.receive_forever(received)
  case answer_to(message:, cast_id:), appearance(message), is_removal(message) {
    Ok(outcome), _, _ -> #(list.reverse(appeared), removals, outcome)
    Error(Nil), Ok(unit), _ ->
      tally(received:, cast_id:, appeared: [unit, ..appeared], removals:)
    Error(Nil), Error(Nil), True ->
      tally(received:, cast_id:, appeared:, removals: removals + 1)
    Error(Nil), Error(Nil), False ->
      tally(received:, cast_id:, appeared:, removals:)
  }
}

/// Whether the message is a creature's removal from the connection's sight (0x355): the
/// removal news a creature broadcasts for its own removal, or the map's notice that the
/// player no longer sees the unit.
pub fn is_removal(message: Message) -> Bool {
  case message {
    ForUnit(sent: SentByPeer(PeerNews(news: unit_news.Removed, ..)), ..) -> True
    ForUnit(sent: SentByMap(map_message.UnitUnseen(..)), ..) -> True
    ForUnit(..) | Marker -> False
  }
}

/// The removals (0x355) a connection has already been sent and not taken. A creature
/// sends in the order it acts and a send is immediate, so a removal it sent before a
/// message the test has taken from the same creature is here already.
pub fn removals_waiting(received received: Subject(Message)) -> Int {
  case
    already_there.look(
      received,
      because: "a creature sends in the order it acts, so a removal sent before a message the test took from the same creature is there",
    )
  {
    Ok(message) ->
      case is_removal(message) {
        True -> 1 + removals_waiting(received:)
        False -> removals_waiting(received:)
      }
    Error(Nil) -> 0
  }
}

/// The unit the map says is gone, when the message is that.
pub fn gone_unit(message: Message) -> Result(Int, Nil) {
  case message {
    ForUnit(sent: SentByMap(map_message.Gone(unit_id:)), ..) -> Ok(unit_id)
    ForUnit(..) | Marker -> Error(Nil)
  }
}

/// A timed world of one Battle Beast with the players' connections 1 and 2 standing in
/// sight of it: the beast's 0x262 each was sent (the news itself in `appeared`), the beast's
/// process, and the connections' received messages.
pub type Watched {
  Watched(
    world: World,
    run: MapProcess,
    time: driven_time.Time,
    caster: Subject(Message),
    viewer: Subject(Message),
    beast: UnitCreateCreature,
    appeared: PeerNews,
    pid: Pid,
  )
}

pub fn watched_by_two(respawn_ms respawn_ms: Int) -> Watched {
  let time = driven_time.new()
  let world = one_beast_timed(time:, respawn_ms:, idle_stop_ms:)
  let run = started(world)
  let caster = world_support.connection(world:, id: 1)
  let viewer = world_support.connection(world:, id: 2)
  let _caster_unit = join(run:, connection: 1)
  let _viewer_unit = join(run:, connection: 2)
  let appeared =
    next(received: caster, what: "the beast's 0x262", wanted: appeared_news)
  let assert PeerNews(news: CreatureAppeared(unit: beast, ..), ..) = appeared
    as "the news is a creature's appearance"
  let _shown =
    next(received: viewer, what: "the beast's 0x262", wanted: appearance)
  let pid = creature_pid(time:, world:, run:, unit_id: beast.unit_id, life: 2)
  Watched(world:, run:, time:, caster:, viewer:, beast:, appeared:, pid:)
}

/// Tells the map, as connection 1 does in the stay of its first join, that the creature of
/// the unit and life is told `payload`, which the map passes on to the creature.
pub fn told_creature(
  run run: MapProcess,
  unit_id unit_id: Int,
  life life: Int,
  payload payload: map_message.Inbound,
) -> Nil {
  told_creature_by(run:, connection: 1, unit_id:, life:, payload:)
}

/// The address the map of `run` issued the connection's player, when the connections joined it
/// in the order of their numbers, the nth to join being connection n: the player's name in what
/// a connection tells a creature and a creature tells a player.
pub fn address_of(
  run run: MapProcess,
  connection connection: Int,
) -> UnitAddress {
  map_support.address_for(
    incarnation: run.incarnation,
    number: connection,
    rank: connection,
  )
}

/// Tells the map, as connection `connection` does in the stay of its first join, that the
/// creature of the unit and life is told `payload`.
pub fn told_creature_by(
  run run: MapProcess,
  connection connection: Int,
  unit_id unit_id: Int,
  life life: Int,
  payload payload: map_message.Inbound,
) -> Nil {
  let _sent =
    service.tell_subject(
      run.subject,
      map_message.Tells(map_message.TellCreature(
        from: address_of(run:, connection:),
        unit_id:,
        life:,
        payload:,
      )),
    )
  Nil
}

/// The effects of a press of the planted spell whose go (at `went_at_ms`) strikes these
/// creatures, each a unit id and its life, struck at `struck_at_ms`, and then asks for
/// `kind` on each struck unit: the press's effects followed by the go's.
pub fn effects_of_a_go_on_creatures(
  kind kind: spell_plan.Kind,
  units units: List(#(Int, Int)),
  struck_at_ms struck_at_ms: Int,
  went_at_ms went_at_ms: Int,
) -> List(cast_state.Effect) {
  let assert [#(first, _), ..] = units
  let #(state, pressed) =
    cast_support.pressed_raw_in(
      plans: cast_support.plans_starting_on_each_struck(
        started: cast_support.with_effects(
          spell: cast_support.child(spell4_id: 30_600, base: 21_614),
          kinds: [kind],
        ),
      ),
      state: cast_state.new(),
      caster: cast_support.caster(),
      bag_index: 11,
      target: first,
      at: struck_at_ms,
    )
  let struck =
    list.map(units, fn(unit) {
      cast_support.creature_hit(unit_id: unit.0, life: unit.1)
    })
  let #(_, answered) =
    cast_support.answered_each(
      caster: cast_support.caster(),
      state:,
      effects: pressed,
      at: went_at_ms,
      struck_of: fn(_) { struck },
      rolls: [],
      poses: dict.new(),
    )
  list.append(pressed, answered)
}

/// The clock's time before and 250 ms after it is driven on: a go's strike and the go.
pub fn times_of_a_go_after_250_ms(watched watched: Watched) -> #(Int, Int) {
  let struck_at_ms = clock_ms(time: watched.time)
  driven_time.advance(time: watched.time, ms: 250)
  let went_at_ms = clock_ms(time: watched.time)
  assert went_at_ms == struck_at_ms + 250
  #(struck_at_ms, went_at_ms)
}
