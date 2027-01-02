//// How the quest bot moves, and where it and the units stand.

import bots/game_client
import bots/route_bot/bot_state.{type Bot, type Halt, type Point, Bot, Stopped}
import bots/route_bot/hearing
import bots/route_bot/stops.{HeldTooLong}
import genesis_prime/data/kind/spline_kind
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/float32
import genesis_prime/data/message/half_float
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/table/id.{Spell4Id, Spline2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spline2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/spell_plan.{type Limits}
import genesis_prime/shared/unit/sight
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The distance from a unit at which the bot stands to use it, talk to it or turn in
/// to it: well inside the activate range, which is measured edge to edge less both
/// hit radii.
const use_distance = 1.0

/// The bot after it moves to where a unit at `at` is within reach of use, and reads all
/// the connection wrote in answer.
pub fn approach_unit(bot bot: Bot, at at: Point) -> Result(Bot, Halt) {
  approach(bot:, at:)
}

/// Moves to the position once no state holds the bot where it stands (`released`), and reads all
/// the connection wrote in answer.
pub fn move(bot: Bot, to to: Point) -> Result(Bot, Halt) {
  use bot <- result.map(released(bot, from: immobile, waited_ms: 0))
  stride(bot, to:)
}

/// `move` with no wait, for a caller that has found the bot free to move. Any place may be a
/// teleporter's pad, so a 0x636 in the answer is answered: the server drops the bot's moves
/// until it is.
pub fn stride(bot: Bot, to to: Point) -> Bot {
  game_client.move_to(
    game: bot.game,
    clock: bot.clock,
    x: to.0,
    y: to.1,
    z: to.2,
  )
  let bot = back_in_the_leg(Bot(..bot, at: to, clock: bot.clock + 100))
  hearing.settle_answering_controls(bot)
}

/// The distance, between the bot's place and the unit's, at which the bot presses a
/// tool's button: close (`use_distance`) for a spell with no minimum range, else the far end
/// of its range less `far_end_margin`, away from a unit that would see the player and fight
/// (a spell may refuse a target in combat). The server measures the edge-to-edge gap
/// (`activate.range_of`) and the unit's radius is not known to the bot; the test beside
/// `UseTool` holds every shipped row to it.
pub fn tool_distance(limits limits: Limits) -> Float {
  case limits.min >. 0.0 {
    True -> limits.max -. far_end_margin
    False -> use_distance
  }
}

/// How far inside a tool spell's maximum range the bot stands.
const far_end_margin = 1.0

/// Moves to where a unit at `at` is within reach of use.
pub fn approach(bot bot: Bot, at at: Point) -> Result(Bot, Halt) {
  move(bot, to: #(at.0 +. use_distance, at.1, at.2))
}

/// `move` to a marker, whose answer holds the objective's progress when the move counts.
pub fn visit(bot bot: Bot, place place: Point) -> Result(Bot, Halt) {
  move(bot, to: place)
}

/// How long the bot waits for the server to end a state that holds it, a guess.
const hold_limit_ms = 30_000

/// The step of that wait.
const hold_step_ms = 250

/// The bot once no state keeps it from what it is to do, `from` naming the one that does: a
/// state that holds it where it stands (`immobile`), under which the client drops its own
/// movement input (`UnitHasCCStateFlag02`, `0x14045e630`) and the server the move; or one its
/// spell's conditions refuse (`refusing`), under which the client sends no cast
/// (`CheckSpellCCConditions`, `0x1403b2c40`). The bot lets time pass until the server ends the
/// state (0x880). A dead bot does not wait, and one still held after `hold_limit_ms` is stopped.
pub fn released(
  bot: Bot,
  from from: fn(Bot) -> Option(CrowdControlState),
  waited_ms waited_ms: Int,
) -> Result(Bot, Halt) {
  case bot_state.is_dead(bot:), from(bot) {
    False, Some(state) if waited_ms >= hold_limit_ms ->
      Error(Stopped(bot:, stop: HeldTooLong(state:, waited_ms:)))
    False, Some(_) -> {
      bot.env.advance(hold_step_ms)
      released(
        hearing.settle_answering_controls(bot),
        from:,
        waited_ms: waited_ms + hold_step_ms,
      )
    }
    True, _ | False, None -> Ok(bot)
  }
}

/// The state on the bot's unit that refuses it a cast of the spell: the lowest one held that
/// its caster conditions mask (`Spell4.spell4CCConditionsIdCaster`); none for a spell or a
/// conditions row the tables lack.
pub fn refusing(
  spell4_id spell4_id: Int,
) -> fn(Bot) -> Option(CrowdControlState) {
  fn(bot: Bot) {
    let tables = bot.env.sources.tables
    {
      use spell <- result.try(spell4.get(tables:, id: Spell4Id(spell4_id)))
      use mask <- result.try(crowd_control.mask_of(
        tables:,
        id: spell.spell4_cc_conditions_id_caster,
      ))
      crowd_control.first_masked(mask:, held: dict.values(bot.foes.held))
    }
    |> option.from_result
  }
}

/// The state the server put on the bot's unit that keeps it where it stands, none for a
/// unit that may move.
pub fn immobile(bot bot: Bot) -> Option(CrowdControlState) {
  list.find(dict.values(bot.foes.held), fn(state) {
    case state {
      crowd_control_state.Stun
      | crowd_control_state.Sleep
      | crowd_control_state.Root
      | crowd_control_state.Hold
      | crowd_control_state.Knockdown -> True
      _ -> False
    }
  })
  |> option.from_result
}

/// The bot that moved on from a zone it visited for a goal, its leg's zone reported again:
/// the server settles a zone goal by the last report, so a later goal of the visited zone
/// would be done at its accept.
fn back_in_the_leg(bot: Bot) -> Bot {
  case bot.visiting_from {
    None -> bot
    Some(zone) -> {
      game_client.report_zone(game: bot.game, old: bot.zone, new: zone)
      Bot(..bot, zone:, visiting_from: None)
    }
  }
}

/// The client's 0xF2: the terrain of the zone is loaded.
pub fn load_terrain(bot: Bot, zone zone: Int) -> Nil {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: zone))
    as "0x00F2 encodes"
  game_client.send_world(
    game: bot.game,
    message_id: terrain_loaded.message_id,
    body:,
  )
}

/// Moves to `from`, turns to `facing` and reads the answers: the server's answer to the move
/// and the facing is read before the clock moves, for a frame still in flight at an advance
/// makes what the read holds depend on timing.
pub fn stand(
  bot bot: Bot,
  from from: Point,
  facing facing: Point,
) -> Result(Bot, Halt) {
  use bot <- result.map(move(bot, to: from))
  face(bot:, from:, target: facing)
  hearing.settle(Bot(..bot, clock: bot.clock + 100))
}

/// The map's time now.
pub fn map_now(bot bot: Bot) -> Int {
  bot.env.now() + bot.map_ahead_ms
}

/// Where the unit is now, along the path it runs; `seen_at` for one whose motion the bot
/// does not hold.
pub fn place_now(
  bot bot: Bot,
  unit_id unit_id: Int,
  seen_at seen_at: Point,
) -> Point {
  case motion_of(bot:, unit_id:) {
    Ok(motion) -> game_client.place_of(motion:, now_ms: map_now(bot:))
    Error(Nil) -> seen_at
  }
}

/// How the unit moves, by every frame the bot read, or none for a unit it does not hold.
pub fn motion_of(
  bot bot: Bot,
  unit_id unit_id: Int,
) -> Result(game_client.Motion, Nil) {
  dict.get(motions_heard(bot:, unit_id:), unit_id)
}

/// The motion of the unit alone by every frame the bot read: empty for one it does not hold.
fn motions_heard(bot bot: Bot, unit_id unit_id: Int) -> game_client.Motions {
  let kept = case dict.get(bot.kept.moves, unit_id) {
    Ok(#(created, newest)) -> [created, ..list.reverse(newest)]
    Error(Nil) -> []
  }
  game_client.motions_of(
    motions: dict.new(),
    frames: list.append(kept, bot_state.frames_of(bot)),
    unit_id:,
    route_of: route_of(bot.env.sources.tables, _),
  )
}

/// The route a kind 5 command names, from the client's spline rows, walked in the mode, at
/// the speed and with the offset the command carries.
fn route_of(
  tables: table_store.Tables,
  walk: MovementKind5,
) -> Result(creature_route.Route, Nil) {
  use spline <- result.try(spline2.get(tables:, id: Spline2Id(walk.spline_id)))
  use speed <- result.try(float32.bits(walk.speed) |> result.try(float32.value))
  use x <- result.try(half_float.client_value(bits: walk.offset_x))
  use y <- result.try(half_float.client_value(bits: walk.offset_y))
  use z <- result.try(half_float.client_value(bits: walk.offset_z))
  creature_route.build(
    curve: spline_kind.kind_of(spline.spline_type),
    nodes: creature_route_book.node_rows(tables:, of: fn(spline_id) {
      spline_id == walk.spline_id
    })
      |> creature_route_book.ordered_nodes,
    mode_number: walk.mode,
    speed:,
    offset: #(x, y, z),
  )
  |> result.replace_error(Nil)
}

/// Turns the bot toward where the unit is at each press, after the frames read so far: a
/// creature that has seen the player comes to it, so a press that strikes in front of the
/// caster must face the creature's place at that press.
pub fn facing_the_unit(
  bot bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
) -> fn(List(Frame)) -> Nil {
  let held = motions_heard(bot:, unit_id:)
  fn(seen) {
    let motions =
      game_client.motions_of(
        motions: held,
        frames: seen,
        unit_id:,
        route_of: route_of(bot.env.sources.tables, _),
      )
    case dict.get(motions, unit_id) {
      Ok(motion) ->
        face(
          bot:,
          from:,
          target: game_client.place_of(motion:, now_ms: map_now(bot:)),
        )
      Error(Nil) -> Nil
    }
  }
}

/// Turns the bot, standing at `from`, toward `target`.
pub fn face(bot bot: Bot, from from: Point, target target: Point) -> Nil {
  game_client.face(
    game: bot.game,
    yaw: game_client.yaw_toward(from: #(from.0, from.2), target: #(
      target.0,
      target.2,
    )),
    clock: bot.clock,
  )
}

/// The squared distance between two points, as the server's sight measures it
/// (`sight.squared_distance`), which takes places: the distance reads only the
/// positions, so the world and the zone of the places made here do not matter.
pub fn squared_distance(left: Point, right: Point) -> Float {
  sight.squared_distance(first: place_at(left), second: place_at(right))
}

/// A place at the point, for the sight's distance.
fn place_at(point: Point) -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 1,
      world_zone_id: 0,
      x: point.0,
      y: point.1,
      z: point.2,
      facing: start_place.unturned,
    )
    as "world 1 is not world 0, which has no place"
  place
}

/// How far above a unit the bot starts its pass through it, further than a move passes one.
const drop_height = 10.0

/// The two places a bot moves to, one after the other, to pass through the unit at `at`:
/// above it, where no other unit of its kind is crossed on the way, and down into it.
pub fn through(at at: Point) -> #(Point, Point) {
  #(#(at.0, at.1 +. drop_height, at.2), at)
}
