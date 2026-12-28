//// A player's bot between the player's unit, the map and a viewer: the map and the
//// connections as the pure rules they are (`shared/unit/player_scene_support`). The client
//// keeps a pet when its owner is removed, so the map keeps the ids of each owner's bots and
//// sends their removal itself (`0x1403d9590`).

import genesis_prime/data/message/unit_create_pet
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{OwnEvent, Told, WatchId}
import genesis_prime/shared/combat/cooldown
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/summon
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import map/map_support
import shared/creature/legal_order_support
import shared/creature/spawn_support
import shared/unit/player_scene_support as scene
import support/character_tables
import support/game_connection_support as connection_support
import support/order_explorer
import tools/owned_test

const engineer = 2

const medic = 4

const level = 50

const artillery = 27_002

const esper = 3

const geist = 21_743

const diminisher = 27_021

/// The unit id of the player of this connection.
fn unit_of(world: scene.Scene, connection: Int) -> Int {
  let assert Ok(unit) = dict.get(world.units, connection) as "the player's unit"
  unit.unit_id
}

fn bot(world: scene.Scene, count: Int) -> Int {
  unit_id_range.bot_unit_id(owner: unit_of(world, 1), count:)
}

/// The Engineer of connection 1 alone on the map.
fn engineer_alone() -> scene.Scene {
  alone(engineer)
}

/// The player of connection 1, of this class, alone on the map.
fn alone(class_id: Int) -> scene.Scene {
  scene.new(tables: character_tables.shared())
  |> scene.enter(connection: 1, class_id:, level:, place: scene.at(0.0))
  |> scene.settle
}

fn watcher_enters(world: scene.Scene, at x: Float) -> scene.Scene {
  scene.enter(
    scene: world,
    connection: 2,
    class_id: medic,
    level: 1,
    place: scene.at(x),
  )
}

/// The Engineer and a viewer beside it, in sight of each other.
fn watched() -> scene.Scene {
  engineer_alone() |> watcher_enters(at: 0.0) |> scene.settle
}

/// The Engineer's press of its bot button of `base`, not yet delivered.
fn presses(world: scene.Scene, base base: Int, id id: Int) -> scene.Scene {
  presses_as(world, class_id: engineer, base:, id:)
}

/// The press of the button of `base` by the player of connection 1, of this class.
fn presses_as(
  world: scene.Scene,
  class_id class_id: Int,
  base base: Int,
  id id: Int,
) -> scene.Scene {
  let bag_index =
    connection_support.bag_index_of(
      tables: world.tables,
      class_id:,
      level:,
      ability: base,
    )
  scene.client_presses(
    scene: world,
    connection: 1,
    bag_index:,
    client_cast_id: id,
    target: 0,
  )
}

/// The press delivered, with every timer of the next two seconds.
fn summons(world: scene.Scene, base base: Int, id id: Int) -> scene.Scene {
  presses(world, base:, id:)
  |> scene.settle
  |> scene.fire_timers(within_ms: 2000)
  |> scene.settle
}

/// The scene with the Engineer's cooldowns over: every delivery of a scene reads the same
/// monotonic time, so a bot button's cooldown of 1 s never ends in one.
fn cooled(world: scene.Scene) -> scene.Scene {
  let assert Ok(unit) = dict.get(world.units, 1) as "the Engineer's unit"
  let cast = cast_state.State(..unit.cast, cooldowns: cooldown.new())
  scene.Scene(
    ..world,
    units: dict.insert(world.units, 1, unit_state.State(..unit, cast:)),
  )
}

/// What a connection was written that names the unit, as opcodes.
fn written(world: scene.Scene, connection: Int, unit_id: Int) -> List(String) {
  scene.written_for(scene: world, connection:, unit_id:)
  |> list.map(fn(name) { string.slice(name, 0, 5) })
}

/// Whether the connection is created the owner before the unit `bot_id`.
fn owner_first(world: scene.Scene, connection: Int, bot_id: Int) -> Bool {
  let names =
    legal_order_support.names(frames: scene.frames_of(world, connection))
  let creates =
    list.filter(names, fn(name) { string.starts_with(name, "0x262(") })
  let wanted = [
    "0x262(" <> int.to_string(unit_of(world, 1)) <> ")",
    "0x262(" <> int.to_string(bot_id) <> ")",
  ]
  list.filter(creates, list.contains(wanted, _)) == wanted
}

/// The pet creates a connection was written.
fn pets(
  world: scene.Scene,
  connection: Int,
) -> List(unit_create_pet.UnitCreatePet) {
  list.filter_map(scene.frames_of(world, connection), fn(frame) {
    case frame.message_id {
      0x262 ->
        case unit_create_pet.decode(frame.body) {
          Ok(pet) -> Ok(pet)
          Error(_) -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The owners the pet creates of a connection name.
fn pet_owners(world: scene.Scene, connection: Int) -> List(Int) {
  list.map(pets(world, connection), fn(pet) { pet.owner_unit_id })
}

/// The scene with the Engineer at the level `new_level`.
fn at_level(world: scene.Scene, new_level: Int) -> scene.Scene {
  let assert Ok(unit) = dict.get(world.units, 1) as "the Engineer's unit"
  let tail =
    unit_fields.with_stat(
      tail: unit.unit.tail,
      stat: unit_fields.integer_stat(
        stat_id: unit_fields.level_stat,
        value: new_level,
      ),
    )
  let changed =
    unit_state.State(..unit, unit: UnitCreatePlayer(..unit.unit, tail:))
  scene.Scene(..world, units: dict.insert(world.units, 1, changed))
}

pub fn a_viewer_gets_the_bot_after_its_owner_and_its_removal_at_its_end_test() -> Nil {
  use <- owned_test.run(60_000)
  let world = summons(watched(), base: artillery, id: 1)
  let first = bot(world, 0)
  assert written(world, 2, first) == ["0x262"]
  assert owner_first(world, 2, first)
  assert pet_owners(world, 2) == [unit_of(world, 1)]
  // The same bot again ends the first (a guess, after bezgelor).
  let again =
    world
    |> cooled
    |> summons(base: artillery, id: 2)
  assert written(again, 2, first) == ["0x262", "0x355"]
  assert written(again, 2, bot(again, 1)) == ["0x262"]
  assert scene.check(scene: again, connection: 2) == Ok(Nil)
}

pub fn a_later_viewer_and_one_awaiting_a_snapshot_each_get_owner_then_bot_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let later =
    summons(engineer_alone(), base: artillery, id: 1)
    |> watcher_enters(at: 0.0)
    |> scene.settle
  let first = bot(later, 0)
  assert written(later, 2, first) == ["0x262"]
  assert owner_first(later, 2, first)
  // The viewer joins and the owner's snapshot of it is still to be taken while the press
  // runs: every order of the two.
  let awaiting =
    engineer_alone() |> watcher_enters(at: 0.0) |> presses(artillery, 1)
  let ends = scene.states_by_receiver(scene: awaiting)
  assert ends != []
  list.each(ends, fn(done) {
    let first = bot(done, 0)
    assert written(done, 2, first) == ["0x262"]
      as "the bot once, whatever the order"
    assert owner_first(done, 2, first)
    assert scene.check(scene: done, connection: 2) == Ok(Nil)
  })
}

pub fn a_viewer_that_arrives_after_a_level_gets_the_bot_its_owner_got_test() -> Nil {
  use <- owned_test.run(60_000)
  let world =
    summons(engineer_alone(), base: artillery, id: 1)
    |> at_level(30)
    |> watcher_enters(at: 0.0)
    |> scene.settle
  let assert [owned] = pets(world, 1) as "the owner is created its bot once"
  let assert [seen] = pets(world, 2) as "and so is the viewer"
  assert unit_fields.stat(tail: seen.tail, stat_id: unit_fields.level_stat)
    == Ok(level)
    as "the owner's level at the summon"
  assert seen.tail.stats == owned.tail.stats as "the same health"
  assert seen.tail.properties == owned.tail.properties
    as "and the same most health"
}

pub fn a_viewer_who_leaves_the_owners_sight_loses_the_bot_test() -> Nil {
  use <- owned_test.run(60_000)
  let world = summons(watched(), base: artillery, id: 1)
  let first = bot(world, 0)
  assert written(world, 2, first) == ["0x262"]
  let gone =
    world
    |> scene.tells_the_map_it_moved(
      connection: 2,
      place: scene.at(10_000.0),
      seq: 1,
    )
    |> scene.settle
  assert written(gone, 2, first) == ["0x262", "0x355"]
  assert list.last(written(gone, 2, unit_of(gone, 1))) == Ok("0x355")
    as "the owner left the viewer's sight too"
  assert scene.check(scene: gone, connection: 2) == Ok(Nil)
}

pub fn a_viewer_that_arrives_mid_run_sees_the_bot_on_its_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let world = summons(engineer_alone(), base: artillery, id: 1)
  let ran =
    scene.client_sends(
      scene: world,
      connection: 1,
      bytes: connection_support.a_move(30.0),
      name: "0x637 of the Engineer",
    )
    |> scene.settle
    |> watcher_enters(at: 30.0)
    |> scene.settle
  let first = bot(ran, 0)
  assert written(ran, 2, first) == ["0x262", "0x638"]
    as "the bot as it stands on its path, then the rest of the path"
}

pub fn a_viewer_that_arrives_while_a_geist_is_out_gets_it_after_its_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let later =
    alone(esper)
    |> presses_as(class_id: esper, base: geist, id: 1)
    |> scene.settle
    |> scene.fire_timers(within_ms: 2000)
    |> scene.settle
    |> watcher_enters(at: 0.0)
    |> scene.settle
  let first = bot(later, 0)
  assert written(later, 2, first) == ["0x262"]
  assert owner_first(later, 2, first)
  assert pet_owners(later, 2) == [unit_of(later, 1)]
  assert scene.check(scene: later, connection: 2) == Ok(Nil)
}

/// The map's mail of the owned news the connection 1 sends about `unit_id`.
fn told_owned(world: scene.Scene, unit_id: Int) -> scene.Scene {
  let owner = map_support.unit(state: world.map, connection: 1)
  let news =
    PeerNews(
      unit_id:,
      news: unit_news.PetAppeared(pet: unit_news.Pet(
        owner_unit_id: unit_of(world, 1),
        creature_id: Creature2Id(42_683),
        health: 100,
        level:,
        display_info_id: 1,
        faction_id: 167,
        place: scene.at(0.0),
      )),
    )
  scene.deliver(
    scene: world,
    mail: order_explorer.Mail(
      to: scene.MapProcess,
      from: scene.FromConnection(1),
      input: scene.ToMap(
        OwnEvent(
          Told(
            message: map_message.Tells(map_message.OwnedNews(from: owner, news:)),
          ),
        ),
      ),
      name: "owned news of 1",
    ),
  )
  |> scene.settle
}

pub fn the_map_drops_owned_news_whose_id_is_not_the_players_test() -> Nil {
  use <- owned_test.run(60_000)
  let world = watched()
  list.each(
    [
      unit_id_range.bot_unit_id(owner: unit_of(world, 2), count: 0),
      unit_id_range.ghost_unit_id(unit_of(world, 1)),
      1000,
    ],
    fn(unit_id) {
      assert written(told_owned(world, unit_id), 2, unit_id) == []
        as { "not the owner's bot: " <> int.to_string(unit_id) }
    },
  )
  let own = bot(world, 5)
  assert written(told_owned(world, own), 2, own) == ["0x262"]
}

pub fn after_a_map_crash_the_new_unit_has_no_summon_and_a_press_works_test() -> Nil {
  use <- owned_test.run(60_000)
  let world = summons(engineer_alone(), base: artillery, id: 1)
  assert written(world, 1, bot(world, 0)) != []
  // The map's run is gone with every unit of it: the connection camps out and joins the
  // new run, whose map holds no bot.
  let fresh = scene.new(tables: world.tables).map
  let rejoined =
    scene.Scene(..world, map: fresh)
    |> scene.enter(
      connection: 1,
      class_id: engineer,
      level:,
      place: scene.at(0.0),
    )
    |> scene.settle
  let before = list.length(pet_owners(rejoined, 1))
  let pressed = summons(rejoined, base: artillery, id: 2)
  assert list.length(pet_owners(pressed, 1)) == before + 1
  let assert Ok(unit) = dict.get(pressed.units, 1)
  assert list.length(summon.summons(cast_state.summons(unit.cast))) == 1
    as "the new unit holds the one summon it made"
}

/// The connection 1's player struck dead by the Beast 7.
fn killed(world: scene.Scene) -> scene.Scene {
  let owner = map_support.unit(state: world.map, connection: 1)
  let told = fn(world, fight) {
    scene.connection_is_told(
      scene: world,
      connection: 1,
      event: connection_support.for_unit(
        address: owner,
        sent: exchange.SentByFoe(fight:),
      ),
      name: "the Beast's tell",
    )
    |> scene.settle
  }
  let offence = spawn_support.beast_attack().offence
  world
  |> told(strike_tell.Threatened(unit_id: 7, life: 3))
  |> told(
    strike_tell.Attacks(tell: strike_tell.Strike(
      key: strike_tell.Key(
        cast_id: 2_147_500_001,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id: unit_of(world, 1),
      ),
      from: connection_support.fighter(),
      striker: spawn_support.beast_striker(),
      offence: spawn_support.dealing(offence:, damage: 100_000),
      controls: [],
      gates: [],
      stack: None,
    )),
  )
}

fn map_told(world: scene.Scene, event: scene.Input) -> scene.Scene {
  scene.deliver(
    scene: world,
    mail: order_explorer.Mail(
      to: scene.MapProcess,
      from: scene.FromConnection(1),
      input: event,
      name: "the owner's end",
    ),
  )
  |> scene.settle
}

/// The Engineer's press of Dismiss on its command bar (0x73 of bar 1, slot 2), delivered.
fn dismissed(world: scene.Scene) -> scene.Scene {
  scene.client_sends(
    scene: world,
    connection: 1,
    bytes: connection_support.keyed_world_message(message_id: 0x73, body: <<
      1:32-little,
      2:32-little,
    >>),
    name: "dismiss all",
  )
  |> scene.settle
}

pub fn viewers_get_one_removal_for_each_bot_however_its_owner_goes_test() -> Nil {
  use <- owned_test.run(60_000)
  let world =
    watched()
    |> summons(base: artillery, id: 1)
    |> scene.fire_timers(within_ms: 3000)
    |> scene.settle
    |> summons(base: diminisher, id: 2)
  let bots = [bot(world, 0), bot(world, 1)]
  list.each(bots, fn(one) {
    assert written(world, 2, one) == ["0x262"]
  })
  list.each(
    [
      #("death", killed(world)),
      #("dismissed", dismissed(world)),
      #(
        "leave to another map",
        scene.enter(
          scene: world,
          connection: 1,
          class_id: engineer,
          level:,
          place: scene.at(10_000.0),
        )
          |> scene.settle,
      ),
      #(
        "disconnect",
        map_told(
          world,
          scene.ToMap(step.WatchEnded(watch: WatchId(1), end: step.Stopped)),
        ),
      ),
      #(
        "crash of the owner's process",
        map_told(
          world,
          scene.ToMap(step.WatchEnded(watch: WatchId(1), end: step.Crashed)),
        ),
      ),
    ],
    fn(row) {
      let #(name, gone) = row
      list.each(bots, fn(one) {
        assert written(gone, 2, one) == ["0x262", "0x355"] as name
      })
    },
  )
}
