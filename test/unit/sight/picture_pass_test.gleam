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
////   own path onto its aim holds the bearing stamped at its own last news, the start of its
////   walk, where the old pass held the bearing of the leg before it; and a face news stamps the
////   creature again after it takes the face.
//// - Unit ids: the viewer is unit 1, players 9, 10 and 11 and creatures 21 to 27 are the tests'
////   own.

import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/float32
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_turn.{type Face}
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/facers
import genesis_prime/unit/sight/player_state.{PlayerState}
import genesis_prime/unit/sight/shown.{ShownCreature, ShownObject, ShownPlayer}
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import gleam/dict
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
import support/player_state_support
import tools/owned_test

/// A yaw no bearing is (a bearing is within one half turn), which a creature's `faced_yaw` holds
/// until a pass stamps it: a creature that still holds it was not resolved.
const stale = 9.0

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

/// A living creature standing at `at`, as its 0x262 news gives it, with the face and the held
/// yaw stated.
fn a_creature(
  at at: Place,
  face face: Option(Face),
  faced_yaw faced_yaw: Option(Float),
) -> shown.Shown {
  ShownCreature(
    spawn_id: SpawnId(1),
    creature_id: Creature2Id(73_464),
    faction_id: 0,
    checklist_index: 0,
    path: creature_path.Standing(at:),
    life: 4,
    alive: True,
    hit_radius: 3.0,
    attackable: Attackable(exile: True, dominion: True),
    hostile_to: Hostile(exile: False, dominion: False),
    area_pickable: True,
    in_combat: False,
    held: [],
    unit_states: [],
    face:,
    faced_yaw:,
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

/// The unit after the owner of `unit_id` sent the viewer `news`, taken at monotonic time 0.
fn peer(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> unit_state.State {
  viewers.viewer_takes(
    entered:,
    rules: unit_take_support.the_rules(),
    now: now_at(0),
    news: PeerNews(unit_id:, news:),
  ).0
}

/// A player's move of `unit_id` to `place` in the sight of `generation`, applied by the viewer.
fn player_at(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  place place: Place,
  generation generation: Generation,
) -> unit_state.State {
  viewers.move_sent(
    entered:,
    now: now_at(0),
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
  unit_id unit_id: Int,
  place place: Place,
) -> unit_state.State {
  player_at(
    entered: player_appeared(entered:, unit_id:, generation: generation.first()),
    unit_id:,
    place:,
    generation: generation.first(),
  )
}

fn player_appeared(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  generation generation: Generation,
) -> unit_state.State {
  peer(
    entered:,
    unit_id:,
    news: unit_news.Appeared(
      unit: UnitCreatePlayer(..game_connection_support.another_unit(), unit_id:),
      generation:,
    ),
  )
}

/// The viewer's own move to `place`, taken by its movement.
fn viewer_moves_to(
  entered entered: unit_state.State,
  place place: Place,
) -> unit_state.State {
  movement_step.take(
    entered:,
    rules: unit_take_support.the_rules(),
    now: now_at(0),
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

fn faced_yaw_of(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> Option(Float) {
  case dict.get(entered.shown, unit_id) {
    Ok(ShownCreature(faced_yaw:, ..)) -> faced_yaw
    Ok(ShownPlayer(..)) | Ok(ShownObject(..)) | Error(Nil) -> None
  }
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
      ShownCreature(..) | ShownPlayer(..) | ShownObject(..) -> unit
    }
  })
}

// ---- The picture of the state tests: who faces whom ----

/// The units the state tests' scene holds and the creatures' unit numbers.
const scene_creatures = [21, 22, 23, 24, 25, 26]

/// The viewer at the origin with, each holding the stale yaw:
/// - 21 at (10, 0), facing the viewer;
/// - 22 at (-10, 0), facing player 10;
/// - 23 at (0, 10), facing the point (5, 5);
/// - 24 at (0, -10) and 25 at (10, 10), both facing player 9;
/// - 26 at (-10, 10), facing one way (2.5);
/// and the players 9 at (20, 0), 10 at (0, -20) and 11 at (20, 20), whom no creature but those
/// face.
fn scene() -> unit_state.State {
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
    |> player_in_sight(unit_id: 9, place: at(x: 20.0, z: 0.0))
    |> player_in_sight(unit_id: 10, place: at(x: 0.0, z: -20.0))
    |> player_in_sight(unit_id: 11, place: at(x: 20.0, z: 20.0))
  list.fold(creatures, with_players, fn(entered, creature) {
    let #(unit_id, place, face) = creature
    installed(
      entered:,
      unit_id:,
      entry: a_creature(at: place, face: Some(face), faced_yaw: Some(stale)),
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
      True ->
        faced_yaw_of(entered: unit_state.State(..before, shown: old), unit_id:)
      False -> Some(stale)
    }
    assert faced_yaw_of(entered: after, unit_id:) == expected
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
        assert expected != Some(stale)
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
  let before = scene()
  assert unit_state.viewer(entered: before).unit_id == 1
    as "the scene's viewer is unit 1"
  let viewer_moved = viewer_moves_to(entered: before, place: at(x: 5.0, z: 5.0))
  assert start_place.x(movement.place(viewer_moved.movement)) == 5.0
    as "the viewer's move was taken"
  let rows = [
    #("the viewer moves, faced by one creature", viewer_moved, [21]),
    #(
      "player 9 moves, faced by two creatures",
      player_at(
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
  let before = scene()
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
    let after = peer(entered: before, unit_id:, news:)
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
  let before = scene()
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
        entered: before,
        unit_id:,
        news: unit_news.CreatureFaces(face:, at_ms: 0),
      )
    assert shown.face_of(picture: after.shown, unit_id:) == Some(face)
      as { name <> ": the face" }
    assert faced_yaw_of(entered: after, unit_id:) == yaw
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
  let before = scene()
  let turning = fn(place: Place) {
    unit_news.CreatureMoved(path: creature_path.Timed(
      first: #(0, place),
      rest: [],
      turned_to: Some(facing_yaw(yaw: 0.5)),
    ))
  }
  let unit_facer =
    peer(entered: before, unit_id: 24, news: turning(at(x: 0.0, z: -10.0)))
  assert shown.face_of(picture: unit_facer.shown, unit_id: 24) == None
    as "a creature turned by its path faces no unit"
  assert faced_yaw_of(entered: unit_facer, unit_id: 24) == None
    as "and holds no yaw"
  assert sorted_facing(entered: unit_facer, unit_id: 9) == [25]
    as "and leaves the creatures that face unit 9 but itself"
  assert sorted_facing(entered: unit_facer, unit_id: 10) == [22]
    as "and the creatures that face another unit"
  let point_facer =
    peer(entered: before, unit_id: 23, news: turning(at(x: 0.0, z: 10.0)))
  assert shown.face_of(picture: point_facer.shown, unit_id: 23) == None
    as "a creature that faced a point turned by its path faces nothing"
  assert faced_yaw_of(entered: point_facer, unit_id: 23) == None
    as "and holds no yaw"
  assert sorted_facing(entered: point_facer, unit_id: 9) == [24, 25]
    as "and the creatures that face unit 9 stay"
  // The same path that does not turn the creature leaves it facing the unit.
  let straight =
    peer(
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
  // No flow of the viewer replaces an entry (an appearance is written only for a unit not shown),
  // so the writer that keeps the index is run on its own with the replacement.
  let before = scene()
  let faceless =
    a_creature(at: at(x: 0.0, z: -10.0), face: None, faced_yaw: None)
  let turned =
    a_creature(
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
      entry: a_creature(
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
  let before = scene()
  let without_creature =
    peer(entered: before, unit_id: 24, news: unit_news.Removed)
  assert dict.has_key(without_creature.shown, 24) == False
    as "the removal took the creature out of the picture"
  assert sorted_facing(entered: without_creature, unit_id: 9) == [25]
    as "a removed creature leaves the creatures that face unit 9"
  // A unit that was faced goes: the creatures keep facing it, and hold the yaw they held.
  let without_player =
    peer(entered: before, unit_id: 9, news: unit_news.Removed)
  assert dict.has_key(without_player.shown, 9) == False
    as "the removal took the player out of the picture"
  assert sorted_facing(entered: without_player, unit_id: 9) == [24, 25]
    as "a removed unit keeps its creatures: they face it still"
  assert shown.face_of(picture: without_player.shown, unit_id: 24)
    == Some(creature_turn.Unit(unit_id: 9))
    as "and the creature's face is the unit's"
  assert yaw_of(entered: without_player, unit_id: 24) == Ok(stale)
    as "a creature whose faced unit is not found shows the yaw it held"
  // The unit comes back in a later sight and moves: the creatures that face it are resolved
  // again and turn to where it is.
  let sight = generation.after(generation: generation.first())
  let back =
    player_at(
      entered: player_appeared(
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
  let dead_player =
    unit_state.with_shown_unit_changed(
      entered: scene(),
      unit_id: 9,
      change: shown.with_alive(_, 9, False),
    )
  assert_resolved_only(
    name: "a dead player moves",
    before: dead_player,
    after: player_at(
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
        entered: scene(),
        unit_id: 27,
        entry: a_creature(
          at: at(x: 10.0, z: -10.0),
          face: Some(creature_turn.Unit(unit_id: 1)),
          faced_yaw: Some(stale),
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

/// The picture, the index and the viewer's place, with the monotonic clock.
type World {
  World(state: unit_state.State, now_ms: Int)
}

/// A pass that resolves the creatures `unit_ids` of the picture.
type Pass =
  fn(shown.Picture, List(Int), Int, shown.Viewer) -> shown.Picture

type Engine {
  /// The whole-picture pass that `with_resolved` was: it stamps before each event, once.
  Old
  /// A pass that resolves the creatures the index names, before the event and, for a face news,
  /// again after it.
  New(pass: Pass)
}

fn real_pass(
  picture: shown.Picture,
  unit_ids: List(Int),
  now_ms: Int,
  viewer: shown.Viewer,
) -> shown.Picture {
  shown.with_resolved_ids(picture:, unit_ids:, now_ms:, viewer:)
}

/// The home of each unit the model has appear.
fn home_of(unit_id unit_id: Int) -> Place {
  case unit_id {
    21 -> at(x: 10.0, z: 0.0)
    22 -> at(x: -10.0, z: 0.0)
    23 -> at(x: 0.0, z: 10.0)
    _ -> at(x: 0.0, z: -10.0)
  }
}

/// A unit as it appears: a creature facing nothing, or a player with no position command yet.
fn appearance_of(unit_id unit_id: Int) -> shown.Shown {
  case unit_id {
    9 | 10 ->
      ShownPlayer(
        state: PlayerState(..player_state_support.a_player(), place: None),
      )
    _ -> a_creature(at: home_of(unit_id:), face: None, faced_yaw: None)
  }
}

/// The viewer at the origin, the creatures 21 to 24 facing nothing and the players 9 at (20, 0)
/// and 10 at (0, -20).
fn model_scene() -> unit_state.State {
  let with_creatures =
    list.fold([21, 22, 23, 24], viewer_at_origin(), fn(entered, unit_id) {
      installed(entered:, unit_id:, entry: appearance_of(unit_id:))
    })
  let at_place = fn(place: Place) {
    ShownPlayer(
      state: PlayerState(..player_state_support.a_player(), place: Some(place)),
    )
  }
  with_creatures
  |> installed(unit_id: 9, entry: at_place(at(x: 20.0, z: 0.0)))
  |> installed(unit_id: 10, entry: at_place(at(x: 0.0, z: -20.0)))
}

/// The state with the picture resolved by the engine's pass, `unit_ids` being those the engine
/// resolves when it is the new one.
fn resolved(
  world world: World,
  engine engine: Engine,
  unit_ids unit_ids: List(Int),
) -> unit_state.State {
  let World(state:, now_ms:) = world
  let viewer = unit_state.viewer(entered: state)
  unit_state.State(..state, shown: case engine {
    Old -> old_with_resolved(picture: state.shown, now_ms:, viewer:)
    New(pass:) -> pass(state.shown, unit_ids, now_ms, viewer)
  })
}

/// The creatures the engine resolves for a move of `mover`: the new one those that face it.
fn facing_for(
  world world: World,
  engine engine: Engine,
  mover mover: Int,
) -> List(Int) {
  case engine {
    Old -> []
    New(..) -> facers.facing(facers: world.state.facers, unit_id: mover)
  }
}

/// The world after the viewer takes the event, as `viewers` and `movement_step` take it: the
/// resolving pass first, from the picture as it was, then the change.
fn step(
  world world: World,
  engine engine: Engine,
  event event: Event,
) -> World {
  let World(state:, now_ms:) = world
  case event {
    Faces(creature:, face:) ->
      case shown.place_of(picture: state.shown, unit_id: creature, now_ms:) {
        Error(Nil) -> world
        Ok(_) -> {
          let faced =
            unit_state.with_shown_unit_changed(
              entered: resolved(world:, engine:, unit_ids: [creature]),
              unit_id: creature,
              change: shown.with_face(_, creature, face),
            )
          World(..world, state: case engine {
            Old -> faced
            New(..) ->
              resolved(world: World(..world, state: faced), engine:, unit_ids: [
                creature,
              ])
          })
        }
      }
    Moves(creature:, way:) ->
      case dict.has_key(state.shown, creature) {
        False -> world
        True ->
          World(
            ..world,
            state: unit_state.with_shown_unit_changed(
              entered: resolved(world:, engine:, unit_ids: [creature]),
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
              entered: resolved(
                world:,
                engine:,
                unit_ids: facing_for(world:, engine:, mover: player),
              ),
              unit_id: player,
              change: shown.with_player_at(_, player, to),
            ),
          )
      }
    ViewerMoves(to:) -> {
      let moved =
        resolved(
          world:,
          engine:,
          unit_ids: facing_for(world:, engine:, mover: state.unit_id),
        )
      World(
        ..world,
        state: unit_state.State(
          ..moved,
          movement: movement.placed(state: moved.movement, place: to),
        ),
      )
    }
    Forgets(unit:) ->
      World(
        ..world,
        state: unit_state.with_shown_unit_changed(
          entered: state,
          unit_id: unit,
          change: dict.delete(_, unit),
        ),
      )
    Appears(unit:) ->
      case dict.has_key(state.shown, unit) {
        True -> world
        False ->
          World(
            ..world,
            state: installed(
              entered: state,
              unit_id: unit,
              entry: appearance_of(unit_id: unit),
            ),
          )
      }
    Waits(ms:) -> World(..world, now_ms: now_ms + ms)
  }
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
    Ok(ShownPlayer(..)) | Ok(ShownObject(..)) | Error(Nil) -> False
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

/// Whether the creature walked its own route onto the point it aims at (a `Point`, or a unit that
/// stands there), the second listed difference: it holds the bearing stamped at its own last
/// news, the start of its walk; the old pass held the bearing of the leg before it. It reads the
/// held yaw only because it stands on its aim.
fn arrived_on_its_aim(world world: World, unit_id unit_id: Int) -> Bool {
  case dict.get(world.state.shown, unit_id) {
    Ok(ShownCreature(path: creature_path.Timed(rest: [_, ..], ..) as path, ..)) ->
      world.now_ms >= creature_path.arrives_ms(path:, now_ms: world.now_ms)
      && reads_held_yaw(world:, unit_id:, standing: None)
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
    || arrived_on_its_aim(world:, unit_id:)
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

/// The first difference between the old pass and `pass` over `events` from `scene`, as a line
/// naming the event (counted from 1 over the events the strictness keeps), the creature and what
/// each pass shows of it; `None` when they give the same view after every event.
fn first_difference(
  scene scene: unit_state.State,
  pass pass: Pass,
  events events: List(Event),
  strict strict: Bool,
) -> Option(String) {
  let events = case strict {
    True -> list.filter(events, kept_when_strict)
    False -> events
  }
  let start = World(state: scene, now_ms: 0)
  let #(_, _, _, difference) =
    list.index_fold(
      events,
      #(start, start, set.new(), None),
      fn(worlds, event, at) {
        let #(old, new, excused, difference) = worlds
        let old = step(world: old, engine: Old, event:)
        let new = step(world: new, engine: New(pass:), event:)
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

/// Whether the old pass and `pass` give the same view after every event of `events`.
fn holds(
  scene scene: unit_state.State,
  pass pass: Pass,
  events events: List(Event),
  strict strict: Bool,
) -> Bool {
  first_difference(scene:, pass:, events:, strict:) == None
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
  let scene = model_scene()
  let home = at(x: 10.0, z: 0.0)
  let faced_at = at(x: 20.0, z: 0.0)
  let moved_to = at(x: 0.0, z: 10.0)
  let faced_then = at(x: 0.0, z: -20.0)
  let elsewhere = at(x: -10.0, z: -10.0)
  // The creature walks home (10, 0) to (10, 10) to the point (0, 10), and an unrelated event
  // comes while it is on the second leg, 500 ms along it, at (5, 10).
  let corner = at(x: 10.0, z: 10.0)
  let on_second_leg = at(x: 5.0, z: 10.0)
  // The same walk to player 9's place (20, 0), over the corner (10, 10): 500 ms along the second
  // leg it is at (15, 5).
  let on_second_leg_to_player = at(x: 15.0, z: 5.0)
  let yaw_in = fn(events: List(Event), engine: Engine) {
    let world =
      list.fold(events, World(state: scene, now_ms: 0), fn(world, event) {
        step(world:, engine:, event:)
      })
    view_of(world:, unit_id: 21).0 |> result.map(fn(pose) { pose.yaw })
  }
  let new = New(pass: real_pass)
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
    assert yaw_in(row_events, Old) == expected_old
      as { name <> ": the old pass held the yaw of the last event of any kind" }
  })
}

pub fn new_pass_matches_old_with_resolved_with_a_frozen_clock_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = model_scene()
  let difference = fn(events, strict) {
    first_difference(scene:, pass: real_pass, events:, strict:)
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

pub fn the_index_equals_the_picture_after_every_step_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = model_scene()
  qcheck.given(events(), fn(drawn) {
    list.fold(drawn, World(state: scene, now_ms: 0), fn(world, event) {
      let next = step(world:, engine: New(pass: real_pass), event:)
      assert next.state.facers == index_of(picture: next.state.shown)
        as "the index is the one the picture's faces make"
      list.each([1, 9, 10, 21, 22, 23, 24, 99], fn(unit_id) {
        assert sorted_facing(entered: next.state, unit_id:)
          == scanned_facing(picture: next.state.shown, unit_id:)
          as "the creatures the index gives for a unit are those that face it"
      })
      next
    })
    Nil
  })
}

/// A pass that leaves out the creatures that face the viewer.
fn skipping_those_facing_the_viewer(pass pass: Pass) -> Pass {
  fn(
    picture: shown.Picture,
    unit_ids: List(Int),
    now_ms: Int,
    viewer: shown.Viewer,
  ) {
    pass(
      picture,
      list.filter(unit_ids, fn(unit_id) {
        shown.face_of(picture:, unit_id:)
        != Some(creature_turn.Unit(unit_id: viewer.unit_id))
      }),
      now_ms,
      viewer,
    )
  }
}

/// A pass that leaves out the creatures that face a point.
fn skipping_those_facing_a_point(pass pass: Pass) -> Pass {
  fn(
    picture: shown.Picture,
    unit_ids: List(Int),
    now_ms: Int,
    viewer: shown.Viewer,
  ) {
    pass(
      picture,
      list.filter(unit_ids, fn(unit_id) {
        case shown.face_of(picture:, unit_id:) {
          Some(creature_turn.Point(..)) -> False
          Some(creature_turn.Unit(..))
          | Some(creature_turn.Fixed(..))
          | Some(creature_turn.Home(..))
          | None -> True
        }
      }),
      now_ms,
      viewer,
    )
  }
}

pub fn the_property_rejects_planted_wrong_passes_test() -> Nil {
  use <- owned_test.run(20_000)
  let scene = model_scene()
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
    pass: real_pass,
    events: viewer_walks_onto_it,
    strict: True,
  )
    as "the pass holds when the viewer walks onto a creature that faces it"
  assert holds(
    scene:,
    pass: real_pass,
    events: creature_walks_onto_it,
    strict: True,
  )
    as "the pass holds when a creature walks onto the point it faces"
  assert !holds(
    scene:,
    pass: skipping_those_facing_the_viewer(real_pass),
    events: viewer_walks_onto_it,
    strict: True,
  )
    as "a pass that leaves out the creatures that face the viewer is rejected"
  assert !holds(
    scene:,
    pass: skipping_those_facing_a_point(real_pass),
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
    pass: real_pass,
    events: later(viewer_walks_onto_it),
    strict: False,
  )
    as "the pass holds when, a while after, the viewer walks onto a creature that faces it"
  assert holds(
    scene:,
    pass: real_pass,
    events: later(creature_walks_onto_it),
    strict: False,
  )
    as "the pass holds when, a while after, a creature walks onto the point it faces"
  assert !holds(
    scene:,
    pass: skipping_those_facing_the_viewer(real_pass),
    events: later(viewer_walks_onto_it),
    strict: False,
  )
    as "with time passing, a pass that leaves out the creatures that face the viewer is rejected"
  assert !holds(
    scene:,
    pass: skipping_those_facing_a_point(real_pass),
    events: later(creature_walks_onto_it),
    strict: False,
  )
    as "with time passing, a pass that leaves out the creatures that face a point is rejected"
}
