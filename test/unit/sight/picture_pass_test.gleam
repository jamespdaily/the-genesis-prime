//// The pass over a viewer's picture when a creature or a unit it faces moves
//// (`genesis_prime/unit/sight/shown.with_resolved_ids`), the index of the creatures that face
//// each unit (`genesis_prime/unit/sight/facers`) and the writers that keep the two in step
//// (`genesis_prime/unit/state.with_shown_unit_changed`, and the viewer's news and moves that call
//// it). Expected values come from these places.
//// - The yaw the client shows a creature that faces a unit or a point is the bearing to it
////   (`movement_command.kind_18` and `kind_19`, `shown.pose_of`); it keeps the yaw it held when
////   that unit or point is on its own ground point or the unit is not found.
//// - The pass the index replaces: `old_with_resolved` below is the body of
////   `shown.with_resolved`, which stamped every creature that faces a unit or a point from the
////   picture as it was before each move or news. A move or a news changes the pose of a creature
////   when the creature, the unit it faces or the viewer it faces moves, so the creatures that
////   face the mover are the ones whose stamp can matter; time changes it too, when a creature
////   walks its own path onto the point or unit it faces, which the index does not follow.
//// - The accepted differences from that pass, which the issue's decisions list: after the faced
////   unit is forgotten, the held yaw is the one stamped at the creature's own last event or at
////   the faced unit's last move, not at the last event of any kind; a creature that walks its
////   own path onto its aim (the end of its route, or a corner of it that the aim stands on, for
////   the instant it passes) holds the bearing stamped at its own last news, the start of its
////   walk, where the old pass held the bearing of the leg before it; and a face news stamps the
////   creature again after it takes the face.
//// - Unit ids: the viewer is unit 1, players 9, 10 and 11 and creatures 21 to 27 are the tests'
////   own.

import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/float32
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_create_player.{
  type UnitCreatePlayer, UnitCreatePlayer,
}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_turn.{type Face}
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/facers
import genesis_prime/unit/sight/shown.{
  ShownCreature, ShownObject, ShownPet, ShownPlayer,
}
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/dict
import gleam/function
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import qcheck
import root/unit_take_support
import support/game_connection_support
import support/place_support
import support/shown_creature_support
import tools/owned_test
import unit/life/player_life_support

fn now_at(ms: Int) -> Now {
  Now(..world_entry_support.now(), monotonic_ms: ms)
}

/// A place on the ground at `x` and `z`, in the world the tests' pictures stand in.
fn at(x x: Float, z z: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 5967, x:, y: 0.0, z:)
}

fn facing_yaw(yaw yaw: Float) -> start_place.Facing {
  start_place.Facing(yaw:, pitch: 0.0, roll: 0.0)
}

/// The yaw from the ground point of one place to the ground point of the other.
fn bearing(from from: Place, to to: Place) -> Float {
  area.bearing(
    from: area.point_of(place: from),
    target: area.point_of(place: to),
    yaw: 0.0,
  )
}

/// The unit with the entry put in its picture at `unit_id`, through the writer that keeps the
/// index of the creatures that face each unit.
fn installed(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  entry entry: shown.Shown,
) -> unit_state.State {
  unit_state.with_shown_unit_changed(entered:, unit_id:, change: dict.insert(
    _,
    unit_id,
    entry,
  ))
}

/// The unit 1 of the take tests, ready, standing at the origin.
fn viewer_at_origin() -> unit_state.State {
  let entered = unit_take_support.entered()
  unit_state.State(
    ..entered,
    readiness: readiness.ClientReady,
    movement: movement.placed(
      state: entered.movement,
      place: at(x: 0.0, z: 0.0),
    ),
  )
}

/// The unit after the owner of `unit_id` sent the viewer `news`, taken at monotonic time `now_ms`.
fn peer(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now_ms now_ms: Int,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> unit_state.State {
  viewers.viewer_takes(
    entered:,
    unit_settings:,
    now: now_at(now_ms),
    news: PeerNews(unit_id:, news:),
  ).0
}

/// A player's move of `unit_id` to `place` in the sight of `generation`, applied by the viewer at
/// monotonic time `now_ms`.
fn player_at(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now_ms now_ms: Int,
  unit_id unit_id: Int,
  place place: Place,
  generation generation: Generation,
) -> unit_state.State {
  viewers.move_sent(
    entered:,
    unit_settings:,
    now: now_at(now_ms),
    move: game_connection_support.moving(
      unit_id:,
      generation:,
      server_time_ms: 0,
      commands: [
        relayed_movement.Position(UnitPositionCommand(
          x: float32.to_bits(start_place.x(place)),
          y: float32.to_bits(start_place.y(place)),
          z: float32.to_bits(start_place.z(place)),
          blends: 0,
        )),
      ],
    ),
  ).0
}

/// The player `unit_id` told to the viewer and moved to `place`, as the viewer's flows do it.
fn player_in_sight(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  unit_id unit_id: Int,
  place place: Place,
) -> unit_state.State {
  player_at(
    unit_settings:,
    entered: player_appeared(
      entered:,
      unit_settings:,
      unit_id:,
      generation: generation.first(),
    ),
    now_ms: 0,
    unit_id:,
    place:,
    generation: generation.first(),
  )
}

fn player_appeared(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  unit_id unit_id: Int,
  generation generation: Generation,
) -> unit_state.State {
  peer(
    entered:,
    unit_settings:,
    now_ms: 0,
    unit_id:,
    news: player_appearing(
      like: game_connection_support.another_unit(),
      unit_id:,
      generation:,
    ),
  )
}

/// A player's 0x262 as the owner tells it, made from the 0x262 `unit` of another player (which
/// costs 46 ms to build, so a property builds it once), with no position command yet: the viewer
/// shows it with no place until a move of it comes.
fn player_appearing(
  like unit: UnitCreatePlayer,
  unit_id unit_id: Int,
  generation generation: Generation,
) -> unit_news.News {
  unit_news.Appeared(
    unit: UnitCreatePlayer(
      ..unit,
      unit_id:,
      tail: UnitCreateTail(..unit.tail, movement_commands: []),
    ),
    generation:,
    ride: None,
    place: player_life_support.place(),
  )
}

/// A creature's 0x262 as its process tells it: a Beast standing at `place`, facing no unit.
fn creature_appearing(
  unit_id unit_id: Int,
  place place: Place,
) -> unit_news.News {
  let appeared =
    game_connection_support.beast_news(
      unit_id:,
      yaw: 0.0,
      casts: [],
      as_spawn: function.identity,
    )
  let assert unit_news.CreatureAppeared(
    unit:,
    unit_type:,
    spawn_id:,
    life:,
    hit_radius:,
    attackable:,
    hostile_to:,
    area_pickable:,
    ..,
  ) = appeared.news
  unit_news.CreatureAppeared(
    unit:,
    unit_type:,
    spawn_id:,
    life:,
    place:,
    hit_radius:,
    attackable:,
    hostile_to:,
    area_pickable:,
  )
}

/// The viewer's own move to `place`, taken by its movement at monotonic time `now_ms`.
fn viewer_moves_to(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now_ms now_ms: Int,
  place place: Place,
) -> unit_state.State {
  movement_step.take(
    entered:,
    unit_settings:,
    now: now_at(now_ms),
    movement: intent_unit.PlayerMoved(
      moves: PlayerMovement(client_clock: 1000, commands: [
        game_client.position_command(
          x: start_place.x(place),
          y: start_place.y(place),
          z: start_place.z(place),
        ),
      ]),
    ),
  ).0
}

/// The yaw the client shows the creature at monotonic time 0.
fn yaw_of(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> Result(Float, Nil) {
  shown.pose_of(
    picture: entered.shown,
    unit_id:,
    now_ms: 0,
    viewer: unit_state.viewer(entered:),
  )
  |> result.map(fn(pose) { pose.yaw })
}

fn sorted_facing(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> List(Int) {
  list.sort(facers.facing(facers: entered.facers, unit_id:), by: int.compare)
}

/// The body of `shown.with_resolved`, the pass the index replaces: every creature that faces a
/// unit or a point holds the yaw its client shows, read from the picture as it is given.
fn old_with_resolved(
  picture picture: shown.Picture,
  now_ms now_ms: Int,
  viewer viewer: shown.Viewer,
) -> shown.Picture {
  dict.map_values(picture, fn(unit_id, unit) {
    case unit {
      ShownCreature(face: Some(creature_turn.Unit(..)), ..) as creature
      | ShownCreature(face: Some(creature_turn.Point(..)), ..) as creature ->
        case shown.pose_of(picture:, unit_id:, now_ms:, viewer:) {
          Ok(pose) -> ShownCreature(..creature, faced_yaw: Some(pose.yaw))
          Error(Nil) -> unit
        }
      ShownCreature(..) | ShownPlayer(..) | ShownObject(..) | ShownPet(..) ->
        unit
    }
  })
}

// ---- The picture of the state tests: who faces whom ----

/// The units the state tests' scene holds and the creatures' unit numbers.
const scene_creatures = [21, 22, 23, 24, 25, 26]

/// The viewer at the origin with, each holding the unresolved yaw:
/// - 21 at (10, 0), facing the viewer;
/// - 22 at (-10, 0), facing player 10;
/// - 23 at (0, 10), facing the point (5, 5);
/// - 24 at (0, -10) and 25 at (10, 10), both facing player 9;
/// - 26 at (-10, 10), facing one way (2.5);
/// and the players 9 at (20, 0), 10 at (0, -20) and 11 at (20, 20), whom no creature but those
/// face.
fn scene(unit_settings unit_settings: UnitSettings) -> unit_state.State {
  let creatures = [
    #(21, at(x: 10.0, z: 0.0), creature_turn.Unit(unit_id: 1)),
    #(22, at(x: -10.0, z: 0.0), creature_turn.Unit(unit_id: 10)),
    #(23, at(x: 0.0, z: 10.0), creature_turn.Point(place: at(x: 5.0, z: 5.0))),
    #(24, at(x: 0.0, z: -10.0), creature_turn.Unit(unit_id: 9)),
    #(25, at(x: 10.0, z: 10.0), creature_turn.Unit(unit_id: 9)),
    #(
      26,
      at(x: -10.0, z: 10.0),
      creature_turn.Fixed(facing: facing_yaw(yaw: 2.5)),
    ),
  ]
  // The players come first: the move that places one resolves the creatures that face it.
  let with_players =
    viewer_at_origin()
    |> player_in_sight(unit_settings:, unit_id: 9, place: at(x: 20.0, z: 0.0))
    |> player_in_sight(unit_settings:, unit_id: 10, place: at(x: 0.0, z: -20.0))
    |> player_in_sight(unit_settings:, unit_id: 11, place: at(x: 20.0, z: 20.0))
  list.fold(creatures, with_players, fn(entered, creature) {
    let #(unit_id, place, face) = creature
    installed(
      entered:,
      unit_id:,
      entry: shown_creature_support.a_creature(
        at: place,
        face: Some(face),
        faced_yaw: Some(shown_creature_support.unresolved),
      ),
    )
  })
}

/// What each of the creatures holds as its held yaw after an event of the scene, but those the
/// event resolved, which hold the yaw the old pass gave them from the scene before it, and
/// the rows' names so a failure says which creature and which row.
fn assert_resolved_only(
  name name: String,
  before before: unit_state.State,
  after after: unit_state.State,
  resolved resolved: List(Int),
  creatures creatures: List(Int),
) -> Nil {
  let old =
    old_with_resolved(
      picture: before.shown,
      now_ms: 0,
      viewer: unit_state.viewer(entered: before),
    )
  list.each(creatures, fn(unit_id) {
    let expected = case list.contains(resolved, unit_id) {
      True -> shown_creature_support.held_yaw(picture: old, unit_id:)
      False -> Some(shown_creature_support.unresolved)
    }
    assert shown_creature_support.held_yaw(picture: after.shown, unit_id:)
      == expected
      as {
        name
        <> ": creature "
        <> int.to_string(unit_id)
        <> case list.contains(resolved, unit_id) {
          True -> " takes the yaw of the old pass"
          False -> " keeps the yaw it held"
        }
      }
    case list.contains(resolved, unit_id) {
      True -> {
        assert expected != Some(shown_creature_support.unresolved)
          as {
            name
            <> ": creature "
            <> int.to_string(unit_id)
            <> " is stamped with a bearing"
          }
        Nil
      }
      False -> Nil
    }
  })
}

pub fn a_move_resolves_the_creatures_that_face_the_mover_only_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_settings = unit_take_support.the_unit_settings()
  let before = scene(unit_settings:)
  assert unit_state.viewer(entered: before).unit_id == 1
    as "the scene's viewer is unit 1"
  let viewer_moved =
    viewer_moves_to(
      unit_settings:,
      now_ms: 0,
      entered: before,
      place: at(x: 5.0, z: 5.0),
    )
  assert start_place.x(movement.place(viewer_moved.movement)) == 5.0
    as "the viewer's move was taken"
  let rows = [
    #("the viewer moves, faced by one creature", viewer_moved, [21]),
    #(
      "player 9 moves, faced by two creatures",
      player_at(
        unit_settings:,
        now_ms: 0,
        entered: before,
        unit_id: 9,
        place: at(x: 30.0, z: 0.0),
        generation: generation.first(),
      ),
      [24, 25],
    ),
    #(
      "player 10 moves, faced by one creature",
      player_at(
        unit_settings:,
        now_ms: 0,
        entered: before,
        unit_id: 10,
        place: at(x: 0.0, z: -30.0),
        generation: generation.first(),
      ),
      [22],
    ),
    #(
      "player 11 moves, faced by none",
      player_at(
        unit_settings:,
        now_ms: 0,
        entered: before,
        unit_id: 11,
        place: at(x: 25.0, z: 25.0),
        generation: generation.first(),
      ),
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, after, resolved) = row
    assert_resolved_only(
      name:,
      before:,
      after:,
      resolved:,
      creatures: scene_creatures,
    )
  })
  // A mover that no creature faces has nothing to resolve: the state comes back as it was. (Gleam's
  // `==` compares by structure, so a copy of the state passes too; this row pins the result, and
  // `with_facers_resolved` returns the state it was given.)
  list.each([11, 99], fn(unit_id) {
    assert unit_state.with_facers_resolved(entered: before, unit_id:, now_ms: 0)
      == before
      as "a move of a unit that no creature faces leaves the state equal to what it was"
  })
}

pub fn a_creature_news_resolves_that_creature_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_settings = unit_take_support.the_unit_settings()
  let before = scene(unit_settings:)
  let walks = fn(from: Place, to: Place) {
    creature_path.Timed(first: #(0, from), rest: [#(1000, to)], turned_to: None)
  }
  let rows = [
    #(
      "a creature that faces a unit is placed",
      24,
      unit_news.CreaturePlaced(place: at(x: 0.0, z: -15.0), at_ms: 0),
      at(x: 0.0, z: -15.0),
      [24],
    ),
    #(
      "a creature that faces a unit moves",
      25,
      unit_news.CreatureMoved(path: walks(
        at(x: 10.0, z: 10.0),
        at(x: 10.0, z: 20.0),
      )),
      at(x: 10.0, z: 10.0),
      [25],
    ),
    #(
      "a creature that faces a point is placed",
      23,
      unit_news.CreaturePlaced(place: at(x: 0.0, z: 15.0), at_ms: 0),
      at(x: 0.0, z: 15.0),
      [23],
    ),
    #(
      "a creature that faces no unit moves",
      26,
      unit_news.CreatureMoved(path: walks(
        at(x: -10.0, z: 10.0),
        at(x: -10.0, z: 20.0),
      )),
      at(x: -10.0, z: 10.0),
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, unit_id, news, place, resolved) = row
    let after =
      peer(unit_settings:, now_ms: 0, entered: before, unit_id:, news:)
    assert shown.place_of(picture: after.shown, unit_id:, now_ms: 0)
      == Ok(place)
      as { name <> ": the path is the news's" }
    assert_resolved_only(
      name:,
      before:,
      after:,
      resolved:,
      creatures: scene_creatures,
    )
  })
}

pub fn a_face_news_updates_the_index_and_resolves_the_creature_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_settings = unit_take_support.the_unit_settings()
  let before = scene(unit_settings:)
  let player_9 = at(x: 20.0, z: 0.0)
  let player_10 = at(x: 0.0, z: -20.0)
  // #(name, the creature, the face it takes, who faces 9 after, who faces 10 after, the yaw the
  // creature holds after)
  let rows = [
    #(
      "a creature that faced one way turns to a unit",
      26,
      creature_turn.Unit(unit_id: 9),
      [24, 25, 26],
      [22],
      Some(bearing(from: at(x: -10.0, z: 10.0), to: player_9)),
    ),
    #(
      "a creature that faced a unit turns to a point",
      24,
      creature_turn.Point(place: at(x: 5.0, z: 5.0)),
      [25],
      [22],
      Some(bearing(from: at(x: 0.0, z: -10.0), to: at(x: 5.0, z: 5.0))),
    ),
    #(
      "a creature that faced a unit turns to a fixed way",
      24,
      creature_turn.Fixed(facing: facing_yaw(yaw: 2.5)),
      [25],
      [22],
      Some(2.5),
    ),
    #(
      "a creature that faced a unit turns to its spawn's way",
      24,
      creature_turn.Home(facing: facing_yaw(yaw: 1.0)),
      [25],
      [22],
      Some(1.0),
    ),
    #(
      "a creature that faced a unit turns to another unit",
      24,
      creature_turn.Unit(unit_id: 10),
      [25],
      [22, 24],
      Some(bearing(from: at(x: 0.0, z: -10.0), to: player_10)),
    ),
    #(
      "a creature that faced a unit is told the same face",
      24,
      creature_turn.Unit(unit_id: 9),
      [24, 25],
      [22],
      Some(bearing(from: at(x: 0.0, z: -10.0), to: player_9)),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, unit_id, face, facing_9, facing_10, yaw) = row
    let after =
      peer(
        unit_settings:,
        now_ms: 0,
        entered: before,
        unit_id:,
        news: unit_news.CreatureFaces(face:, at_ms: 0),
      )
    assert shown.face_of(picture: after.shown, unit_id:) == Some(face)
      as { name <> ": the face" }
    assert shown_creature_support.held_yaw(picture: after.shown, unit_id:)
      == yaw
      as { name <> ": the creature's held yaw" }
    assert sorted_facing(entered: after, unit_id: 9) == facing_9
      as { name <> ": who faces unit 9" }
    assert sorted_facing(entered: after, unit_id: 10) == facing_10
      as { name <> ": who faces unit 10" }
    assert sorted_facing(entered: after, unit_id: 1) == [21]
      as { name <> ": who faces the viewer" }
    assert_resolved_only(
      name:,
      before:,
      after:,
      resolved: [unit_id],
      creatures: list.filter(scene_creatures, fn(creature) {
        creature != unit_id
      }),
    )
  })
}

pub fn a_path_that_turns_the_creature_removes_it_from_the_index_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_settings = unit_take_support.the_unit_settings()
  let before = scene(unit_settings:)
  let turning = fn(place: Place) {
    unit_news.CreatureMoved(path: creature_path.Timed(
      first: #(0, place),
      rest: [],
      turned_to: Some(facing_yaw(yaw: 0.5)),
    ))
  }
  let unit_facer =
    peer(
      unit_settings:,
      now_ms: 0,
      entered: before,
      unit_id: 24,
      news: turning(at(x: 0.0, z: -10.0)),
    )
  assert shown.face_of(picture: unit_facer.shown, unit_id: 24) == None
    as "a creature turned by its path faces no unit"
  assert shown_creature_support.held_yaw(picture: unit_facer.shown, unit_id: 24)
    == None
    as "and holds no yaw"
  assert sorted_facing(entered: unit_facer, unit_id: 9) == [25]
    as "and leaves the creatures that face unit 9 but itself"
  assert sorted_facing(entered: unit_facer, unit_id: 10) == [22]
    as "and the creatures that face another unit"
  let point_facer =
    peer(
      unit_settings:,
      now_ms: 0,
      entered: before,
      unit_id: 23,
      news: turning(at(x: 0.0, z: 10.0)),
    )
  assert shown.face_of(picture: point_facer.shown, unit_id: 23) == None
    as "a creature that faced a point turned by its path faces nothing"
  assert shown_creature_support.held_yaw(
      picture: point_facer.shown,
      unit_id: 23,
    )
    == None
    as "and holds no yaw"
  assert sorted_facing(entered: point_facer, unit_id: 9) == [24, 25]
    as "and the creatures that face unit 9 stay"
  // The same path that does not turn the creature leaves it facing the unit.
  let straight =
    peer(
      unit_settings:,
      now_ms: 0,
      entered: before,
      unit_id: 24,
      news: unit_news.CreatureMoved(path: creature_path.Timed(
        first: #(0, at(x: 0.0, z: -10.0)),
        rest: [],
        turned_to: None,
      )),
    )
  assert shown.face_of(picture: straight.shown, unit_id: 24)
    == Some(creature_turn.Unit(unit_id: 9))
    as "a path that does not turn the creature leaves its face"
  assert sorted_facing(entered: straight, unit_id: 9) == [24, 25]
    as "and the creature in the index"
}

pub fn an_appearance_that_replaces_a_facing_creature_leaves_the_index_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_settings = unit_take_support.the_unit_settings()
  // No flow of the viewer replaces an entry (an appearance is written only for a unit not shown),
  // so the writer that keeps the index is run on its own with the replacement.
  let before = scene(unit_settings:)
  let faceless =
    shown_creature_support.a_creature(
      at: at(x: 0.0, z: -10.0),
      face: None,
      faced_yaw: None,
    )
  let turned =
    shown_creature_support.a_creature(
      at: at(x: 0.0, z: -10.0),
      face: Some(creature_turn.Unit(unit_id: 10)),
      faced_yaw: None,
    )
  let one_replaced = installed(entered: before, unit_id: 24, entry: faceless)
  assert sorted_facing(entered: one_replaced, unit_id: 9) == [25]
    as "a creature replaced by one that faces no unit leaves unit 9's creatures"
  let both_replaced =
    installed(entered: one_replaced, unit_id: 25, entry: faceless)
  assert sorted_facing(entered: both_replaced, unit_id: 9) == []
    as "the last creature of a unit that left leaves it with none"
  assert sorted_facing(entered: both_replaced, unit_id: 10) == [22]
    as "and the creatures of another unit stay"
  let moved_on = installed(entered: before, unit_id: 24, entry: turned)
  assert sorted_facing(entered: moved_on, unit_id: 9) == [25]
    as "a creature replaced by one that faces another unit leaves the first"
  assert sorted_facing(entered: moved_on, unit_id: 10) == [22, 24]
    as "and joins the second"
  let added =
    installed(
      entered: before,
      unit_id: 27,
      entry: shown_creature_support.a_creature(
        at: at(x: 10.0, z: -10.0),
        face: Some(creature_turn.Unit(unit_id: 9)),
        faced_yaw: None,
      ),
    )
  assert sorted_facing(entered: added, unit_id: 9) == [24, 25, 27]
    as "a creature entered with a face joins the unit it faces"
  let deleted =
    unit_state.with_shown_unit_changed(
      entered: before,
      unit_id: 24,
      change: dict.delete(_, 24),
    )
  assert sorted_facing(entered: deleted, unit_id: 9) == [25]
    as "a creature taken out of the picture leaves the index"
}

pub fn a_removed_creature_leaves_the_index_and_a_removed_faced_unit_keeps_its_key_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_settings = unit_take_support.the_unit_settings()
  let before = scene(unit_settings:)
  let without_creature =
    peer(
      unit_settings:,
      now_ms: 0,
      entered: before,
      unit_id: 24,
      news: unit_news.Removed,
    )
  assert dict.has_key(without_creature.shown, 24) == False
    as "the removal took the creature out of the picture"
  assert sorted_facing(entered: without_creature, unit_id: 9) == [25]
    as "a removed creature leaves the creatures that face unit 9"
  // A unit that was faced goes: the creatures keep facing it, and hold the yaw they held.
  let without_player =
    peer(
      unit_settings:,
      now_ms: 0,
      entered: before,
      unit_id: 9,
      news: unit_news.Removed,
    )
  assert dict.has_key(without_player.shown, 9) == False
    as "the removal took the player out of the picture"
  assert sorted_facing(entered: without_player, unit_id: 9) == [24, 25]
    as "a removed unit keeps its creatures: they face it still"
  assert shown.face_of(picture: without_player.shown, unit_id: 24)
    == Some(creature_turn.Unit(unit_id: 9))
    as "and the creature's face is the unit's"
  assert yaw_of(entered: without_player, unit_id: 24)
    == Ok(shown_creature_support.unresolved)
    as "a creature whose faced unit is not found shows the yaw it held"
  // The unit comes back in a later sight and moves: the creatures that face it are resolved
  // again and turn to where it is.
  let sight = generation.after(generation: generation.first())
  let back =
    player_at(
      unit_settings:,
      now_ms: 0,
      entered: player_appeared(
        unit_settings:,
        entered: without_player,
        unit_id: 9,
        generation: sight,
      ),
      unit_id: 9,
      place: at(x: 25.0, z: 5.0),
      generation: sight,
    )
  assert sorted_facing(entered: back, unit_id: 9) == [24, 25]
    as "the unit's return leaves its creatures in the index"
  assert yaw_of(entered: back, unit_id: 24)
    == Ok(bearing(from: at(x: 0.0, z: -10.0), to: at(x: 25.0, z: 5.0)))
    as "and they face it again where it moved to"
}

pub fn a_dead_mover_and_a_dead_creature_are_resolved_like_live_ones_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_settings = unit_take_support.the_unit_settings()
  let dead_player =
    unit_state.with_shown_unit_changed(
      entered: scene(unit_settings:),
      unit_id: 9,
      change: shown.with_alive(_, 9, False),
    )
  assert_resolved_only(
    name: "a dead player moves",
    before: dead_player,
    after: player_at(
      unit_settings:,
      now_ms: 0,
      entered: dead_player,
      unit_id: 9,
      place: at(x: 30.0, z: 0.0),
      generation: generation.first(),
    ),
    resolved: [24, 25],
    creatures: scene_creatures,
  )
  let with_dead_creature =
    unit_state.with_shown_unit_changed(
      entered: installed(
        entered: scene(unit_settings:),
        unit_id: 27,
        entry: shown_creature_support.a_creature(
          at: at(x: 10.0, z: -10.0),
          face: Some(creature_turn.Unit(unit_id: 1)),
          faced_yaw: Some(shown_creature_support.unresolved),
        ),
      ),
      unit_id: 27,
      change: shown.with_alive(_, 27, False),
    )
  let with_27 = [27, ..scene_creatures]
  assert_resolved_only(
    name: "the viewer moves, faced by a living and a dead creature",
    before: with_dead_creature,
    after: viewer_moves_to(
      unit_settings:,
      now_ms: 0,
      entered: with_dead_creature,
      place: at(x: 5.0, z: 5.0),
    ),
    resolved: [21, 27],
    creatures: with_27,
  )
  assert_resolved_only(
    name: "a dead creature is placed",
    before: with_dead_creature,
    after: peer(
      unit_settings:,
      now_ms: 0,
      entered: with_dead_creature,
      unit_id: 27,
      news: unit_news.CreaturePlaced(place: at(x: 10.0, z: -15.0), at_ms: 0),
    ),
    resolved: [27],
    creatures: with_27,
  )
}

// ---- The model: the viewer's events run on the old pass and on the new one ----

/// Where a creature goes.
type Way {
  Stands(at: Place)
  Walks(from: Place, to: Place)
  /// A walk of two legs, which a creature that goes round something walks.
  Routes(from: Place, via: Place, to: Place)
  Turns(at: Place)
}

fn path_of(way way: Way, now_ms now_ms: Int) -> creature_path.Path {
  case way {
    Stands(at:) -> creature_path.Standing(at:)
    Walks(from:, to:) ->
      creature_path.Timed(
        first: #(now_ms, from),
        rest: [#(now_ms + 1000, to)],
        turned_to: None,
      )
    Routes(from:, via:, to:) ->
      creature_path.Timed(
        first: #(now_ms, from),
        rest: [#(now_ms + 1000, via), #(now_ms + 2000, to)],
        turned_to: None,
      )
    Turns(at:) ->
      creature_path.Timed(
        first: #(now_ms, at),
        rest: [],
        turned_to: Some(facing_yaw(yaw: 0.5)),
      )
  }
}

/// What the viewer's unit takes in the model, in the order the model gives them.
type Event {
  Faces(creature: Int, face: Face)
  Moves(creature: Int, way: Way)
  PlayerMoves(player: Int, to: Place)
  ViewerMoves(to: Place)
  Forgets(unit: Int)
  Appears(unit: Int)
  Waits(ms: Int)
}

/// The picture, the index and the viewer's place, with the monotonic clock, the rules the viewer
/// takes its news by (12 ms to build) and the 0x262 the players that appear are made from (46 ms
/// to build): the two are built once for a run of events.
type World {
  World(
    state: unit_state.State,
    now_ms: Int,
    unit_settings: UnitSettings,
    player: UnitCreatePlayer,
  )
}

/// The home of each creature the model has appear.
fn home_of(unit_id unit_id: Int) -> Place {
  case unit_id {
    21 -> at(x: 10.0, z: 0.0)
    22 -> at(x: -10.0, z: 0.0)
    23 -> at(x: 0.0, z: 10.0)
    _ -> at(x: 0.0, z: -10.0)
  }
}

/// The viewer at the origin, the creatures 21 to 24 at their homes facing nothing and the players
/// 9 at (20, 0) and 10 at (0, -20), each told to the viewer as its owner tells it.
fn model_scene(unit_settings unit_settings: UnitSettings) -> World {
  let state =
    list.fold([21, 22, 23, 24], viewer_at_origin(), fn(entered, unit_id) {
      peer(
        entered:,
        unit_settings:,
        now_ms: 0,
        unit_id:,
        news: creature_appearing(unit_id:, place: home_of(unit_id:)),
      )
    })
    |> player_in_sight(unit_settings:, unit_id: 9, place: at(x: 20.0, z: 0.0))
    |> player_in_sight(unit_settings:, unit_id: 10, place: at(x: 0.0, z: -20.0))
  World(
    state:,
    now_ms: 0,
    unit_settings:,
    player: game_connection_support.another_unit(),
  )
}

/// The world after the viewer takes the event through the entry points its own flows use:
/// `viewers.viewer_takes` for the news of a peer (a creature's face, path and place, an
/// appearance, a removal), `viewers.move_sent` for a player's move and `movement_step.take` for
/// its own. They drop what names a unit the picture does not hold, as the old pass's step does.
fn real_step(world world: World, event event: Event) -> World {
  let World(state:, now_ms:, unit_settings:, player:) = world
  let told = fn(unit_id: Int, news: unit_news.News) {
    World(
      ..world,
      state: peer(entered: state, unit_settings:, now_ms:, unit_id:, news:),
    )
  }
  case event {
    Faces(creature:, face:) ->
      told(creature, unit_news.CreatureFaces(face:, at_ms: now_ms))
    Moves(creature:, way: Stands(at:)) ->
      told(creature, unit_news.CreaturePlaced(place: at, at_ms: now_ms))
    Moves(creature:, way:) ->
      told(creature, unit_news.CreatureMoved(path: path_of(way:, now_ms:)))
    PlayerMoves(player:, to:) ->
      World(
        ..world,
        state: player_at(
          unit_settings:,
          entered: state,
          now_ms:,
          unit_id: player,
          place: to,
          generation: generation.first(),
        ),
      )
    ViewerMoves(to:) ->
      World(
        ..world,
        state: viewer_moves_to(
          entered: state,
          unit_settings:,
          now_ms:,
          place: to,
        ),
      )
    Forgets(unit:) -> told(unit, unit_news.Removed)
    Appears(unit:) ->
      told(unit, case unit {
        9 | 10 ->
          player_appearing(
            like: player,
            unit_id: unit,
            generation: generation.first(),
          )
        _ -> creature_appearing(unit_id: unit, place: home_of(unit_id: unit))
      })
    Waits(ms:) -> World(..world, now_ms: now_ms + ms)
  }
}

/// The world after the viewer takes the event as it did before the index: the pass over the
/// whole picture first, from the picture as it was, then the change. An appearance, a removal
/// and the passing of time are taken as the real step takes them.
fn old_step(world world: World, event event: Event) -> World {
  let World(state:, now_ms:, ..) = world
  let stamped =
    unit_state.State(
      ..state,
      shown: old_with_resolved(
        picture: state.shown,
        now_ms:,
        viewer: unit_state.viewer(entered: state),
      ),
    )
  case event {
    Faces(creature:, face:) ->
      case shown.place_of(picture: state.shown, unit_id: creature, now_ms:) {
        Error(Nil) -> world
        Ok(_) ->
          World(
            ..world,
            state: unit_state.with_shown_unit_changed(
              entered: stamped,
              unit_id: creature,
              change: shown.with_face(_, creature, face),
            ),
          )
      }
    Moves(creature:, way:) ->
      case dict.has_key(state.shown, creature) {
        False -> world
        True ->
          World(
            ..world,
            state: unit_state.with_shown_unit_changed(
              entered: stamped,
              unit_id: creature,
              change: shown.with_path(_, creature, path_of(way:, now_ms:)),
            ),
          )
      }
    PlayerMoves(player:, to:) ->
      case dict.has_key(state.shown, player) {
        False -> world
        True ->
          World(
            ..world,
            state: unit_state.with_shown_unit_changed(
              entered: stamped,
              unit_id: player,
              change: shown.with_player_at(_, player, to),
            ),
          )
      }
    ViewerMoves(to:) ->
      World(
        ..world,
        state: unit_state.State(
          ..stamped,
          movement: movement.placed(state: stamped.movement, place: to),
        ),
      )
    Forgets(..) | Appears(..) | Waits(..) -> real_step(world:, event:)
  }
}

/// What wrong code would leave of the picture, from the picture before an event and the one the
/// real code left after it: the plants of the property's test are these.
type Spoil =
  fn(shown.Picture, shown.Picture) -> shown.Picture

/// The real code, nothing spoiled.
fn unspoiled(_before: shown.Picture, after: shown.Picture) -> shown.Picture {
  after
}

/// The units the model compares.
const compared = [21, 22, 23, 24]

/// A place no unit of the model is ever near.
fn far_away() -> Place {
  at(x: 1_000_000.0, z: 1_000_000.0)
}

/// Whether the creature's pose reads its held yaw, which a probe of 99 shows; with `standing`
/// the creature is first put on that place, so a creature that is held only by standing on its
/// aim is not held there.
fn reads_held_yaw(
  world world: World,
  unit_id unit_id: Int,
  standing standing: Option(Place),
) -> Bool {
  case dict.get(world.state.shown, unit_id) {
    Ok(ShownCreature(..) as creature) ->
      case
        shown.pose_of(
          picture: dict.insert(
            world.state.shown,
            unit_id,
            ShownCreature(
              ..creature,
              faced_yaw: Some(99.0),
              path: case standing {
                Some(at) -> creature_path.Standing(at:)
                None -> creature.path
              },
            ),
          ),
          unit_id:,
          now_ms: world.now_ms,
          viewer: unit_state.viewer(entered: world.state),
        )
      {
        Ok(pose) -> pose.yaw == 99.0
        Error(Nil) -> False
      }
    Ok(ShownPlayer(..)) | Ok(ShownObject(..)) | Ok(ShownPet(..)) | Error(Nil) ->
      False
  }
}

fn view_of(
  world world: World,
  unit_id unit_id: Int,
) -> #(Result(area.Pose, Nil), Option(Face)) {
  #(
    shown.pose_of(
      picture: world.state.shown,
      unit_id:,
      now_ms: world.now_ms,
      viewer: unit_state.viewer(entered: world.state),
    ),
    shown.face_of(picture: world.state.shown, unit_id:),
  )
}

/// Whether the creature faces player 9 or 10 while that player is not placed in the picture
/// (forgotten, or shown and not yet moved), the first listed difference from the old pass (the
/// issue's decisions): it holds the yaw stamped at its own last event or the player's last move,
/// not at the last event of any kind. A creature that faces another unit that is not found (unit
/// 99, a creature) is not in this case by its face alone.
fn faced_player_missing(world world: World, unit_id unit_id: Int) -> Bool {
  case shown.face_of(picture: world.state.shown, unit_id:) {
    Some(creature_turn.Unit(unit_id: 9))
    | Some(creature_turn.Unit(unit_id: 10)) ->
      reads_held_yaw(world:, unit_id:, standing: Some(far_away()))
    _ -> False
  }
}

/// Whether the creature's own route has put it on the point it aims at (a `Point`, or a unit that
/// stands there), the second listed difference: it holds the bearing stamped at its own last
/// news, the start of its walk; the old pass held the bearing of the leg before it. The route's
/// end is on the aim, and so is a corner of the route that the aim stands on, for the instant the
/// creature passes it. It reads the held yaw only because it stands on its aim.
fn walked_onto_its_aim(world world: World, unit_id unit_id: Int) -> Bool {
  case dict.get(world.state.shown, unit_id) {
    Ok(ShownCreature(path: creature_path.Timed(rest: [_, ..], ..), ..)) ->
      reads_held_yaw(world:, unit_id:, standing: None)
      && !reads_held_yaw(world:, unit_id:, standing: Some(far_away()))
    Ok(_) | Error(Nil) -> False
  }
}

/// The creatures after an event whose held yaw may differ from the old pass's by the two listed
/// differences: those in either case now, and those that were and still read a held yaw, which
/// they keep until an aim that is found gives them a live bearing (a creature that faces another
/// unit that is not found, or is placed again on the point it stands on, keeps what it held).
fn excused_after(world world: World, excused excused: Set(Int)) -> Set(Int) {
  list.filter(compared, fn(unit_id) {
    faced_player_missing(world:, unit_id:)
    || walked_onto_its_aim(world:, unit_id:)
    || {
      set.contains(excused, unit_id)
      && reads_held_yaw(world:, unit_id:, standing: None)
    }
  })
  |> set.from_list
}

/// The first compared creature the two worlds show differently: by every pose when `strict`, and
/// in the other case by the poses of all but the `excused` creatures, and by the faces of all.
fn differing_creature(
  old old: World,
  new new: World,
  excused excused: Set(Int),
  strict strict: Bool,
) -> Option(Int) {
  list.find(compared, fn(unit_id) {
    case !strict && set.contains(excused, unit_id) {
      True ->
        shown.face_of(picture: old.state.shown, unit_id:)
        != shown.face_of(picture: new.state.shown, unit_id:)
      False -> view_of(world: old, unit_id:) != view_of(world: new, unit_id:)
    }
  })
  |> option.from_result
}

/// The events a frozen clock keeps: no time passes and no player that is faced is forgotten, the
/// two things after which the held yaw may differ as the decisions say.
fn kept_when_strict(event event: Event) -> Bool {
  case event {
    Waits(..) | Forgets(unit: 9) | Forgets(unit: 10) -> False
    Faces(..)
    | Moves(..)
    | PlayerMoves(..)
    | ViewerMoves(..)
    | Forgets(..)
    | Appears(..) -> True
  }
}

/// The first difference between the old pass and the real code over `events` from `scene`, the
/// real code's picture spoiled by `spoil`, as a line naming the event (counted from 1 over the
/// events the strictness keeps), the creature and what each shows of it; `None` when they give
/// the same view after every event.
fn first_difference(
  scene scene: World,
  spoil spoil: Spoil,
  events events: List(Event),
  strict strict: Bool,
) -> Option(String) {
  let events = case strict {
    True -> list.filter(events, kept_when_strict)
    False -> events
  }
  let start = scene
  let #(_, _, _, difference) =
    list.index_fold(
      events,
      #(start, start, set.new(), None),
      fn(worlds, event, at) {
        let #(old, new, excused, difference) = worlds
        let old = old_step(world: old, event:)
        let real = real_step(world: new, event:)
        let new =
          World(
            ..real,
            state: unit_state.State(
              ..real.state,
              shown: spoil(new.state.shown, real.state.shown),
            ),
          )
        let excused = case strict {
          True -> excused
          False -> excused_after(world: new, excused:)
        }
        #(old, new, excused, case difference {
          Some(_) -> difference
          None ->
            differing_creature(old:, new:, excused:, strict:)
            |> option.map(fn(unit_id) {
              "event "
              <> int.to_string(at + 1)
              <> " "
              <> string.inspect(event)
              <> ", creature "
              <> int.to_string(unit_id)
              <> ": old "
              <> string.inspect(view_of(world: old, unit_id:))
              <> ", new "
              <> string.inspect(view_of(world: new, unit_id:))
            })
        })
      },
    )
  difference
}

/// Whether the old pass and the real code, spoiled by `spoil`, give the same view after every
/// event of `events`.
fn holds(
  scene scene: World,
  spoil spoil: Spoil,
  events events: List(Event),
  strict strict: Bool,
) -> Bool {
  first_difference(scene:, spoil:, events:, strict:) == None
}

fn face_of_draw(draw draw: Int, place place: Place) -> Face {
  case draw {
    0 -> creature_turn.Unit(unit_id: 1)
    1 -> creature_turn.Unit(unit_id: 9)
    2 -> creature_turn.Unit(unit_id: 10)
    3 -> creature_turn.Unit(unit_id: 22)
    4 -> creature_turn.Unit(unit_id: 99)
    5 -> creature_turn.Point(place:)
    6 -> creature_turn.Fixed(facing: facing_yaw(yaw: 2.5))
    _ -> creature_turn.Home(facing: facing_yaw(yaw: 1.0))
  }
}

/// The unit a draw names for a forget or an appearance: the four creatures and the two players.
fn unit_of_draw(draw draw: Int) -> Int {
  case draw {
    0 -> 21
    1 -> 22
    2 -> 23
    3 -> 24
    4 -> 9
    _ -> 10
  }
}

fn event_of(drawn drawn: #(Int, Int, Int, Int, Int)) -> Event {
  let #(kind, who, x, z, face) = drawn
  let creature = 21 + who % 4
  let place =
    at(x: int.to_float({ x - 1 } * 10), z: int.to_float({ z - 1 } * 10))
  case kind {
    0 -> Faces(creature:, face: face_of_draw(draw: face, place:))
    1 -> Moves(creature:, way: Stands(at: place))
    2 -> Moves(creature:, way: Walks(from: place, to: at(x: 0.0, z: 0.0)))
    3 -> Moves(creature:, way: Turns(at: place))
    4 -> PlayerMoves(player: 9 + who % 2, to: place)
    5 -> ViewerMoves(to: place)
    6 -> Forgets(unit: unit_of_draw(draw: who))
    7 -> Appears(unit: unit_of_draw(draw: who))
    8 -> Waits(ms: 100 * { who + 1 })
    _ ->
      Moves(
        creature:,
        way: Routes(
          from: place,
          via: at(
            x: int.to_float({ face - 3 } * 10),
            z: int.to_float({ x - 1 } * 10),
          ),
          to: at(x: 0.0, z: 0.0),
        ),
      )
  }
}

fn events() -> qcheck.Generator(List(Event)) {
  qcheck.list_from(
    qcheck.map(
      qcheck.tuple5(
        qcheck.bounded_int(from: 0, to: 9),
        qcheck.bounded_int(from: 0, to: 5),
        qcheck.bounded_int(from: 0, to: 2),
        qcheck.bounded_int(from: 0, to: 2),
        qcheck.bounded_int(from: 0, to: 7),
      ),
      fn(drawn) { event_of(drawn:) },
    ),
  )
}

pub fn the_held_case_differs_from_the_old_pass_only_as_listed_test() -> Nil {
  use <- owned_test.run(20_000)
  let scene = model_scene(unit_settings: unit_take_support.the_unit_settings())
  let home = at(x: 10.0, z: 0.0)
  let faced_at = at(x: 20.0, z: 0.0)
  let moved_to = at(x: 0.0, z: 10.0)
  let faced_then = at(x: 0.0, z: -20.0)
  let elsewhere = at(x: -10.0, z: -10.0)
  // The creature walks home (10, 0) to (10, 10) to the point (0, 10), and an unrelated event
  // comes while it is on the second leg, 500 ms along it, at (5, 10).
  let corner = at(x: 10.0, z: 10.0)
  let on_second_leg = at(x: 5.0, z: 10.0)
  // The route that is told from (0, 0) to the corner (10, 10), the creature standing at home (10,
  // 0) when it is told, and 500 ms along its first leg, at (5, 5).
  let route_start = at(x: 0.0, z: 0.0)
  let on_first_leg = at(x: 5.0, z: 5.0)
  // The same walk to player 9's place (20, 0), over the corner (10, 10): 500 ms along the second
  // leg it is at (15, 5).
  let on_second_leg_to_player = at(x: 15.0, z: 5.0)
  let yaw_in = fn(events: List(Event), step: fn(World, Event) -> World) {
    let world =
      list.fold(events, scene, fn(world, event) { step(world, event) })
    view_of(world:, unit_id: 21).0 |> result.map(fn(pose) { pose.yaw })
  }
  let new = fn(world, event) { real_step(world:, event:) }
  let old = fn(world, event) { old_step(world:, event:) }
  // #(name, the events, the yaw of creature 21 after them with the new pass, with the old pass)
  let rows = [
    #(
      "a creature moved, then an unrelated event, then the faced unit is forgotten",
      [
        Faces(creature: 21, face: creature_turn.Unit(unit_id: 9)),
        Moves(creature: 21, way: Stands(at: moved_to)),
        Moves(creature: 22, way: Stands(at: elsewhere)),
        Forgets(unit: 9),
      ],
      Ok(bearing(from: home, to: faced_at)),
      Ok(bearing(from: moved_to, to: faced_at)),
    ),
    #(
      "the faced unit moved, then an unrelated event, then it is forgotten",
      [
        Faces(creature: 21, face: creature_turn.Unit(unit_id: 9)),
        PlayerMoves(player: 9, to: faced_then),
        Moves(creature: 22, way: Stands(at: elsewhere)),
        Forgets(unit: 9),
      ],
      Ok(bearing(from: home, to: faced_at)),
      Ok(bearing(from: home, to: faced_then)),
    ),
    #(
      "a creature moved, then the faced unit is forgotten at once",
      [
        Faces(creature: 21, face: creature_turn.Unit(unit_id: 9)),
        Moves(creature: 21, way: Stands(at: moved_to)),
        Forgets(unit: 9),
      ],
      Ok(bearing(from: home, to: faced_at)),
      Ok(bearing(from: home, to: faced_at)),
    ),
    #(
      "the face is told and the faced unit is forgotten at once",
      [
        Faces(creature: 21, face: creature_turn.Unit(unit_id: 9)),
        Forgets(unit: 9),
      ],
      Ok(bearing(from: home, to: faced_at)),
      Ok(start_place.facing(home).yaw),
    ),
    // The second difference: the creature's own walk ends on its aim. The new pass stamps it at
    // its own news, where the walk begins; the old pass stamped it at the unrelated event on the
    // second leg.
    #(
      "a creature walks a route onto the point it faces, with an unrelated event on the way",
      [
        Faces(creature: 21, face: creature_turn.Point(place: moved_to)),
        Moves(creature: 21, way: Routes(from: home, via: corner, to: moved_to)),
        Waits(ms: 1500),
        Moves(creature: 22, way: Stands(at: elsewhere)),
        Waits(ms: 600),
      ],
      Ok(bearing(from: home, to: moved_to)),
      Ok(bearing(from: on_second_leg, to: moved_to)),
    ),
    #(
      "a creature walks a route onto the unit it faces, which stands still",
      [
        Faces(creature: 21, face: creature_turn.Unit(unit_id: 9)),
        Moves(creature: 21, way: Routes(from: home, via: corner, to: faced_at)),
        Waits(ms: 1500),
        Moves(creature: 22, way: Stands(at: elsewhere)),
        Waits(ms: 600),
      ],
      Ok(bearing(from: home, to: faced_at)),
      Ok(bearing(from: on_second_leg_to_player, to: faced_at)),
    ),
    // The same difference where the route only passes over the aim: the viewer stands on the
    // corner of the creature's route, and the clock reads the instant the creature is on it.
    #(
      "a creature on a route whose corner is the place of the viewer it faces, at that corner",
      [
        ViewerMoves(to: corner),
        Faces(creature: 21, face: creature_turn.Unit(unit_id: 1)),
        Moves(
          creature: 21,
          way: Routes(from: route_start, via: corner, to: moved_to),
        ),
        Waits(ms: 500),
        Moves(creature: 22, way: Stands(at: elsewhere)),
        Waits(ms: 500),
      ],
      Ok(bearing(from: home, to: corner)),
      Ok(bearing(from: on_first_leg, to: corner)),
    ),
    // No difference: the creature is not on its aim yet, so both read the live bearing.
    #(
      "a creature on the second leg of its route to the point it faces",
      [
        Faces(creature: 21, face: creature_turn.Point(place: moved_to)),
        Moves(creature: 21, way: Routes(from: home, via: corner, to: moved_to)),
        Waits(ms: 1500),
        Moves(creature: 22, way: Stands(at: elsewhere)),
      ],
      Ok(bearing(from: on_second_leg, to: moved_to)),
      Ok(bearing(from: on_second_leg, to: moved_to)),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, row_events, expected_new, expected_old) = row
    assert yaw_in(row_events, new) == expected_new
      as { name <> ": the new pass holds the yaw of the creature's last event" }
    assert yaw_in(row_events, old) == expected_old
      as { name <> ": the old pass held the yaw of the last event of any kind" }
  })
}

pub fn new_pass_matches_old_with_resolved_with_a_frozen_clock_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = model_scene(unit_settings: unit_take_support.the_unit_settings())
  let difference = fn(events, strict) {
    first_difference(scene:, spoil: unspoiled, events:, strict:)
  }
  qcheck.given(events(), fn(drawn) {
    assert difference(drawn, True) == None
      as "with no time passing and no faced player forgotten, every pose equals the old pass's"
    assert difference(drawn, False) == None
      as "with time passing, every pose equals the old pass's but those of a creature whose faced player was forgotten or that walked its own route onto its aim"
  })
}

/// The index the faces of the picture make, from an empty one.
fn index_of(picture picture: shown.Picture) -> facers.Facers {
  dict.fold(picture, facers.new(), fn(index, unit_id, _) {
    case shown.face_of(picture:, unit_id:) {
      Some(face) ->
        facers.changed(
          facers: index,
          creature_id: unit_id,
          was: None,
          now: Some(face),
        )
      None -> index
    }
  })
}

/// The creatures of the picture whose face is the unit, by a scan of the picture.
fn scanned_facing(
  picture picture: shown.Picture,
  unit_id unit_id: Int,
) -> List(Int) {
  dict.keys(picture)
  |> list.filter(fn(creature) {
    shown.face_of(picture:, unit_id: creature)
    == Some(creature_turn.Unit(unit_id:))
  })
  |> list.sort(by: int.compare)
}

/// The first way the index of `entered` is not the one its picture's faces make, as a line; `None`
/// when it is the one and gives, for each unit a scan of the picture names, the creatures the scan
/// finds.
fn index_fault(entered entered: unit_state.State) -> Option(String) {
  let made = index_of(picture: entered.shown)
  case entered.facers == made {
    False ->
      Some(
        "the index is "
        <> string.inspect(entered.facers)
        <> ", the picture's faces make "
        <> string.inspect(made),
      )
    True ->
      list.find_map([1, 9, 10, 21, 22, 23, 24, 99], fn(unit_id) {
        let given = sorted_facing(entered:, unit_id:)
        let scanned = scanned_facing(picture: entered.shown, unit_id:)
        case given == scanned {
          True -> Error(Nil)
          False ->
            Ok(
              "the index gives "
              <> string.inspect(given)
              <> " for unit "
              <> int.to_string(unit_id)
              <> ", a scan of the picture finds "
              <> string.inspect(scanned),
            )
        }
      })
      |> option.from_result
  }
}

/// The first event after which the index of the real code is not the picture's, as a line naming
/// it (counted from 1) and the fault; `None` when it is after every event.
fn first_index_fault(
  scene scene: World,
  events events: List(Event),
) -> Option(String) {
  let #(_, fault) =
    list.index_fold(events, #(scene, None), fn(taken, event, at) {
      let next = real_step(world: taken.0, event:)
      #(next, case taken.1 {
        Some(_) -> taken.1
        None ->
          index_fault(entered: next.state)
          |> option.map(fn(fault) {
            "event "
            <> int.to_string(at + 1)
            <> " "
            <> string.inspect(event)
            <> ": "
            <> fault
          })
      })
    })
  fault
}

pub fn the_index_equals_the_picture_after_every_step_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = model_scene(unit_settings: unit_take_support.the_unit_settings())
  assert index_fault(entered: scene.state) == None
    as "the scene's index is the one its picture's faces make"
  qcheck.given(events(), fn(drawn) {
    assert first_index_fault(scene:, events: drawn) == None
      as "the index is the one the picture's faces make, and gives each unit's creatures as a scan of the picture does"
  })
}

/// A spoil that leaves the creatures whose face `skipped` names with the yaw they held before the
/// event, as a pass that left them out would.
fn leaving_unstamped(when skipped: fn(Face) -> Bool) -> Spoil {
  fn(before: shown.Picture, after: shown.Picture) {
    dict.map_values(after, fn(unit_id, unit) {
      case unit, dict.get(before, unit_id) {
        ShownCreature(face: Some(face), ..) as creature,
          Ok(ShownCreature(faced_yaw: held, ..))
        ->
          case skipped(face) {
            True -> ShownCreature(..creature, faced_yaw: held)
            False -> unit
          }
        _, _ -> unit
      }
    })
  }
}

/// The creatures that face the viewer, which is unit 1 in these tests.
fn facing_the_viewer(face face: Face) -> Bool {
  face == creature_turn.Unit(unit_id: 1)
}

fn facing_a_point(face face: Face) -> Bool {
  case face {
    creature_turn.Point(..) -> True
    creature_turn.Unit(..)
    | creature_turn.Fixed(..)
    | creature_turn.Home(..)
    | creature_turn.Spinning(..) -> False
  }
}

pub fn the_property_rejects_planted_wrong_passes_test() -> Nil {
  use <- owned_test.run(20_000)
  let scene = model_scene(unit_settings: unit_take_support.the_unit_settings())
  // A creature that faces the viewer, and the viewer moves onto the creature's own point: the
  // creature then shows the yaw it was stamped with.
  let viewer_walks_onto_it = [
    Faces(creature: 21, face: creature_turn.Unit(unit_id: 1)),
    ViewerMoves(to: at(x: 10.0, z: 0.0)),
  ]
  // A creature that faces a point, and the creature is placed on it.
  let creature_walks_onto_it = [
    Faces(creature: 21, face: creature_turn.Point(place: at(x: 0.0, z: 10.0))),
    Moves(creature: 21, way: Stands(at: at(x: 0.0, z: 10.0))),
  ]
  assert holds(
    scene:,
    spoil: unspoiled,
    events: viewer_walks_onto_it,
    strict: True,
  )
    as "the pass holds when the viewer walks onto a creature that faces it"
  assert holds(
    scene:,
    spoil: unspoiled,
    events: creature_walks_onto_it,
    strict: True,
  )
    as "the pass holds when a creature walks onto the point it faces"
  assert !holds(
    scene:,
    spoil: leaving_unstamped(when: facing_the_viewer),
    events: viewer_walks_onto_it,
    strict: True,
  )
    as "a pass that leaves out the creatures that face the viewer is rejected"
  assert !holds(
    scene:,
    spoil: leaving_unstamped(when: facing_a_point),
    events: creature_walks_onto_it,
    strict: True,
  )
    as "a pass that leaves out the creatures that face a point is rejected"
  // The same plants with time passing: the two listed differences excuse only a faced player that
  // is not placed and a creature that walked its own route onto its aim, not these.
  let later = fn(events: List(Event)) {
    case events {
      [first, ..rest] -> [first, Waits(ms: 500), ..rest]
      [] -> []
    }
  }
  assert holds(
    scene:,
    spoil: unspoiled,
    events: later(viewer_walks_onto_it),
    strict: False,
  )
    as "the pass holds when, a while after, the viewer walks onto a creature that faces it"
  assert holds(
    scene:,
    spoil: unspoiled,
    events: later(creature_walks_onto_it),
    strict: False,
  )
    as "the pass holds when, a while after, a creature walks onto the point it faces"
  assert !holds(
    scene:,
    spoil: leaving_unstamped(when: facing_the_viewer),
    events: later(viewer_walks_onto_it),
    strict: False,
  )
    as "with time passing, a pass that leaves out the creatures that face the viewer is rejected"
  assert !holds(
    scene:,
    spoil: leaving_unstamped(when: facing_a_point),
    events: later(creature_walks_onto_it),
    strict: False,
  )
    as "with time passing, a pass that leaves out the creatures that face a point is rejected"
}
