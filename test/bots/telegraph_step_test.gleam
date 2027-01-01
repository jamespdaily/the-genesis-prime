//// The telegraph rule on the client's rows and on hand-placed shapes: what a 0x7ff warns of,
//// where its shapes stand, and where a bot in one walks.

import bots/telegraph_step.{
  type Strike, type Telegraphs, type Warning, Fight, HitIt, LeftIt, NotRead,
  Strike, Telegraphs, Warning,
}
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/float32
import genesis_prime/data/message/spell_effect_damage.{SpellEffectDamage}
import genesis_prime/data/message/spell_effect_info.{SpellEffectInfo}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_finished.{SpellFinished}
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_initial_position.{
  type SpellInitialPosition, SpellInitialPosition,
}
import genesis_prime/data/message/spell_position.{
  type SpellPosition, SpellPosition,
}
import genesis_prime/data/message/spell_started.{SpellStarted}
import genesis_prime/data/message/spell_target_info.{SpellTargetInfo}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/combat/area.{
  Circle, Cone, InsideShapes, Placement, Rectangle,
}
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import tools/owned_test

import support/fixture_tables
import support/message_support
import unit/cast/cast_support

/// The bot's unit and the creature that casts.
const own = 1

const caster = 2

fn source() -> telegraph_step.Source {
  let tables = fixture_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  fn(spell4_id) { telegraph_step.spec_of(tables:, sources:, spell4_id:) }
}

fn bits(point: #(Float, Float, Float)) -> SpellPosition {
  SpellPosition(
    x: float32.to_bits(point.0),
    y: float32.to_bits(point.1),
    z: float32.to_bits(point.2),
  )
}

/// A 0x7ff of `caster_id`'s cast 7 of the Spell4 on `target`, with these initial positions.
fn started(
  spell4_id spell4_id: Int,
  caster_id caster_id: Int,
  target target: Int,
  places places: List(SpellInitialPosition),
) -> Frame {
  cast_started(cast_id: 7, spell4_id:, parent: 0, caster_id:, target:, places:)
}

/// A 0x7ff of this cast, which the Spell4 `parent` started (0: none did).
fn cast_started(
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  parent parent: Int,
  caster_id caster_id: Int,
  target target: Int,
  places places: List(SpellInitialPosition),
) -> Frame {
  message_support.encoded_frame(
    spell_started.message_id,
    spell_started.encode(SpellStarted(
      cast_id:,
      spell4_id:,
      root_spell4_id: case parent {
        0 -> spell4_id
        _ -> parent
      },
      parent_spell4_id: parent,
      caster_unit_id: caster_id,
      caster_item_level: 0,
      primary_target_unit_id: target,
      position: SpellPosition(x: 0, y: 0, z: 0),
      yaw: 0,
      initial_positions: places,
      telegraph_positions: [],
      own_cast: 0,
      creature_activate: 0,
    )),
  )
}

/// An initial position of the unit at the point, facing -z.
fn standing(
  unit_id: Int,
  point: #(Float, Float, Float),
) -> SpellInitialPosition {
  SpellInitialPosition(
    unit_id:,
    target_flags: 1,
    position: bits(point),
    yaw: float32.to_bits(0.0),
    anchor_unit_id: 0,
  )
}

/// The bot's read at `read_ms` before one at `now_ms` that holds the frames, the bot's unit
/// and a caster that may strike it.
fn told(
  source: telegraph_step.Source,
  frames frames: List(Frame),
  hostile hostile: Bool,
  read_ms read_ms: Int,
  now_ms now_ms: Int,
) -> #(Telegraphs, List(#(Int, telegraph_step.Came))) {
  let #(state, _) =
    telegraph_step.heard(
      telegraphs: telegraph_step.new(source:),
      frames: [],
      own:,
      hostile: fn(_) { hostile },
      now_ms: read_ms,
    )
  telegraph_step.heard(
    telegraphs: state,
    frames:,
    own:,
    hostile: fn(_) { hostile },
    now_ms:,
  )
}

fn warning(state: Telegraphs) -> Warning {
  let assert [#(_, warning)] = dict.to_list(state.warnings)
    as string.inspect(state.warnings)
  warning
}

fn strike_at(warning: Warning, at_ms: Int) -> Strike {
  let assert Ok(strike) =
    list.find(warning.strikes, fn(strike) { strike.at_ms == at_ms })
    as string.inspect(warning.strikes)
  strike
}

pub fn a_warning_holds_each_strikes_time_and_shape_test() -> Nil {
  use <- owned_test.run(5000)
  let source = source()
  let circle = fn(radius) {
    InsideShapes([Placement(Circle(radius), 0.0, 0.0, 0.0)])
  }
  let rows = [
    // Double Punch: the gos the client draws its one cone at, of the four of its cast.
    #(
      52_658,
      [1833, 2100],
      InsideShapes([Placement(Cone(2.0, 6.0, 80.0), 0.0, 0.0, 0.0)]),
    ),
    // Plasma Barrage: a pulse each 250 ms.
    #(
      47_284,
      [250, 500, 750, 1000, 1250, 1500, 1750, 2000, 2250, 2500],
      InsideShapes([Placement(Rectangle(3.0, 20.0), 0.0, 0.0, 0.0)]),
    ),
    // Maelstrom: nine phases of one circle.
    #(51_993, [0, 1000, 2000, 3000, 3500, 4000, 4500, 5000, 5250], circle(10.0)),
  ]
  list.each(rows, fn(row) {
    let #(spell4_id, times, shapes) = row
    let #(state, _) =
      told(
        source,
        frames: [
          started(spell4_id:, caster_id: caster, target: own, places: [
            standing(caster, #(0.0, 0.0, 0.0)),
          ]),
        ],
        hostile: True,
        read_ms: 1000,
        now_ms: 1250,
      )
    let strikes = warning(state).strikes
    assert list.map(strikes, fn(strike) { strike.at_ms })
      == list.map(times, int.add(1000, _))
      as int.to_string(spell4_id)
    assert list.all(strikes, fn(strike) { strike.inside == shapes })
      as int.to_string(spell4_id)
  })
}

/// Places the warning with the bot at `bot` and the caster at `at`.
fn placed_at(
  state: Telegraphs,
  bot: #(Float, Float, Float),
  at: #(Float, Float, Float),
) -> Telegraphs {
  telegraph_step.placed(telegraphs: state, own:, at: bot, place_of: fn(unit) {
    case unit == caster {
      True -> Ok(at)
      False -> Error(Nil)
    }
  })
}

pub fn a_shape_stands_where_its_row_says_test() -> Nil {
  use <- owned_test.run(5000)
  let source = source()
  let bot = #(0.0, 0.0, -10.0)
  let cast = fn(spell4_id, places) {
    told(
      source,
      frames: [started(spell4_id:, caster_id: caster, target: own, places:)],
      hostile: True,
      read_ms: 1000,
      now_ms: 1250,
    ).0
  }
  let holds = fn(state, at_ms, point, name) {
    let held = warning(state)
    assert telegraph_step.covered(
      warning: held,
      strike: strike_at(held, at_ms),
      at: point,
    )
      as name
  }
  let misses = fn(state, at_ms, point, name) {
    let held = warning(state)
    assert !telegraph_step.covered(
      warning: held,
      strike: strike_at(held, at_ms),
      at: point,
    )
      as name
  }

  // No flag 0x1000 or 0x4000: on the caster, wherever it stands now, facing its target.
  let on_caster = cast(47_284, []) |> placed_at(bot, #(0.0, 0.0, 0.0))
  holds(on_caster, 1250, bot, "on the caster: ahead of it")
  misses(on_caster, 1250, #(0.0, 0.0, 10.0), "on the caster: behind it")
  let moved = placed_at(on_caster, bot, #(8.0, 0.0, 0.0))
  holds(moved, 1250, #(8.0, 0.0, -10.0), "on the caster: it moves with it")
  misses(moved, 1250, bot, "on the caster: it left the old place")

  // Flag 0x1000: at the caster's initial position, not where the caster stands now.
  let at_initial =
    cast(52_658, [standing(caster, #(100.0, 0.0, 100.0))])
    |> placed_at(bot, #(0.0, 0.0, 0.0))
  holds(
    at_initial,
    2833,
    #(100.0, 0.0, 96.0),
    "0x1000: ahead of the initial place",
  )
  misses(at_initial, 2833, #(0.0, 0.0, -4.0), "0x1000: not ahead of the caster")

  // Flag 0x4000: at the row's own offset from the initial place (Blind Rampage's circle 5 m
  // ahead at its 1500 ms go).
  let at_telegraph =
    cast(57_665, [standing(caster, #(0.0, 0.0, 0.0))])
    |> placed_at(bot, #(0.0, 0.0, 0.0))
  holds(
    at_telegraph,
    2500,
    #(0.0, 0.0, -11.0),
    "0x4000: round the offset place",
  )
  misses(at_telegraph, 2500, #(0.0, 0.0, 8.0), "0x4000: not round the caster")
}

pub fn a_spell_that_cannot_be_left_gives_no_warning_test() -> Nil {
  use <- owned_test.run(5000)
  let source = source()
  let refused: telegraph_step.Source = fn(_) { Error(Nil) }
  let rows = [
    #("follows the bot", source, 39_866, caster, True, [], 0),
    #("no drawn row", source, 74_369, caster, True, [], 0),
    #("an auto-attack", source, 5649, caster, True, [], 0),
    #("the bot's own cast", source, 52_658, own, True, [], 0),
    #("a friendly caster", source, 52_658, caster, False, [], 0),
    #("refused by the readers", refused, 52_658, caster, True, [NotRead], 0),
    #("a hostile cast of a drawn spell", source, 52_658, caster, True, [], 1),
  ]
  list.each(rows, fn(row) {
    let #(name, source, spell4_id, caster_id, hostile, came, warnings) = row
    let #(state, told_came) =
      told(
        source,
        frames: [
          started(spell4_id:, caster_id:, target: own, places: [
            standing(caster_id, #(0.0, 0.0, 0.0)),
          ]),
        ],
        hostile:,
        read_ms: 1000,
        now_ms: 1250,
      )
    assert dict.size(state.warnings) == warnings as name
    assert list.map(told_came, fn(one) { one.1 }) == came as name
  })
}

/// The 0x7f4 of the cast with one blow on the bot.
fn blow_of(cast_id: Int) -> Frame {
  message_support.encoded_frame(
    spell_go.message_id,
    spell_go.encode(SpellGo(
      cast_id:,
      ignore_cooldown: 0,
      destination: SpellPosition(x: 0, y: 0, z: 0),
      targets: [
        SpellTargetInfo(
          unit_id: own,
          index: 0,
          flags: 0,
          instance_count: 1,
          combat_result: combat_result.Hit,
          effects: [
            SpellEffectInfo(
              spell4_effects_id: 1,
              instance_id: 1,
              delay_ms: 0,
              lifetime_ms: 0,
              result: spell_effect_result.Damage(
                SpellEffectDamage(description: cast_support.landed_damage(
                  amount: 10,
                  killed: 0,
                  combat_result: combat_result.Hit,
                  damage_type: damage_type.Tech,
                )),
              ),
            ),
          ],
        ),
      ],
      initial_positions: [],
      telegraph_positions: [],
      missiles: [],
      phase: 0,
    )),
  )
}

pub fn a_childs_blow_is_the_strike_its_parent_warned_of_test() -> Nil {
  use <- owned_test.run(5000)
  // Missile Barrage (46152) draws its circles and starts 58390 at 1100 ms, as it finishes; the
  // child strikes as it starts, in the same circles, and does the damage.
  let source = source()
  let finished =
    message_support.encoded_frame(
      spell_finished.message_id,
      spell_finished.encode(SpellFinished(cast_id: 7)),
    )
  let child = fn(parent) {
    cast_started(
      cast_id: 8,
      spell4_id: 58_390,
      parent:,
      caster_id: caster,
      target: own,
      places: [],
    )
  }
  let rows = [
    #("its child's blow", [child(46_152), finished, blow_of(8)], HitIt),
    #("a child that misses", [child(46_152), finished], LeftIt),
    #("another cast's blow", [child(0), finished, blow_of(8)], LeftIt),
  ]
  list.each(rows, fn(row) {
    let #(name, frames, came) = row
    let #(state, _) =
      told(
        source,
        frames: [
          started(spell4_id: 46_152, caster_id: caster, target: own, places: [
            standing(own, #(0.0, 0.0, 0.0)),
          ]),
        ],
        hostile: True,
        read_ms: 1000,
        now_ms: 1050,
      )
    let state =
      telegraph_step.judged(
        telegraphs: Telegraphs(..state, fight: Some(fight())),
        at: #(0.0, 0.0, 0.0),
        now_ms: 1050,
        held: False,
      )
    let read = fn(state, frames, now_ms) {
      telegraph_step.heard(
        telegraphs: state,
        frames:,
        own:,
        hostile: fn(_) { True },
        now_ms:,
      )
    }
    let #(state, _) = read(state, frames, 2150)
    let #(state, over) = read(state, [], 2300)
    let #(state, late) = read(state, [], 4000)
    assert list.unique(list.append(over, late)) == [#(46_152, came)] as name
    assert dict.is_empty(state.warnings) && dict.is_empty(state.children)
      as name
  })
}

/// A warning of one shape at each time, fixed at the pose (facing -z at `centre`).
fn shaped(
  id: Int,
  centre: #(Float, Float),
  shape: area.Shape,
  times: List(Int),
) -> #(Int, Warning) {
  #(
    id,
    Warning(
      spell4_id: id,
      caster_unit_id: caster,
      target_unit_id: own,
      anchor: area.FixedAtCaster,
      row: area.Row(0.0, 100.0, 360.0, 10, area.Nearest),
      pose: Some(area.Pose(at: area.Point(x: centre.0, z: centre.1), yaw: 0.0)),
      strikes: list.map(times, fn(at_ms) {
        Strike(
          at_ms:,
          inside: InsideShapes([Placement(shape, 0.0, 0.0, 0.0)]),
          threatened: None,
          hit: False,
        )
      }),
      read_ms: 0,
      judged: False,
      ended: False,
    ),
  )
}

/// A fight with no reach to keep to and no creature about.
fn fight() -> telegraph_step.Fight {
  Fight(
    target: #(0.0, 0.0, 0.0),
    reach_metres: #(0.0, 100.0),
    idle: [],
    ring_metres: 5.0,
    held_near: None,
  )
}

fn state_of(
  warnings: List(#(Int, Warning)),
  fight: telegraph_step.Fight,
) -> Telegraphs {
  Telegraphs(
    source: fn(_) { Ok(None) },
    warnings: dict.from_list(warnings),
    children: dict.new(),
    read_ms: 0,
    fight: Some(fight),
  )
}

/// Whether any strike of the warnings holds the place.
fn struck(warnings: List(#(Int, Warning)), at: #(Float, Float, Float)) -> Bool {
  list.any(warnings, fn(entry) {
    list.any(entry.1.strikes, fn(strike) {
      telegraph_step.covered(warning: entry.1, strike:, at:)
    })
  })
}

fn apart(left: #(Float, Float, Float), right: #(Float, Float, Float)) -> Float {
  let assert Ok(metres) =
    float.square_root(
      { right.0 -. left.0 }
      *. { right.0 -. left.0 }
      +. { right.2 -. left.2 }
      *. { right.2 -. left.2 },
    )
  metres
}

pub fn the_bot_steps_to_the_nearest_place_outside_every_shape_test() -> Nil {
  use <- owned_test.run(5000)
  let at = #(0.0, 0.0, 0.0)
  let step = fn(state) {
    telegraph_step.step(telegraphs: state, at:, now_ms: 1000, held: False)
  }
  let walk = fn(name, warnings, fight) {
    let assert Some(to) = step(state_of(warnings, fight)) as name
    assert !struck(warnings, to) as { name <> ": outside every shape" }
    to
  }

  // A circle of 3.5 m on the bot: 5.2 m to leave with its radius and the margin.
  let circle = [shaped(1, #(0.0, 0.0), Circle(3.5), [3000])]
  let to = walk("one circle", circle, fight())
  assert float.loosely_equals(apart(at, to), 6.0, 0.001)
    as "one circle: the nearest step"

  // A cone of 90 degrees and 10 m from 5 m behind the bot: out by its side.
  let cone = [shaped(1, #(0.0, 5.0), Cone(0.0, 10.0, 90.0), [3000])]
  let to = walk("a cone", cone, fight())
  assert apart(at, to) <=. 6.0 as "a cone: out by the side"

  let two = [
    shaped(1, #(0.0, 0.0), Circle(3.0), [3000]),
    shaped(2, #(6.0, 0.0), Circle(3.0), [3000]),
  ]
  let _two_shapes = walk("two shapes", two, fight())

  // A creature not fighting stands 8 m along x: its ring is kept out of.
  let idle = telegraph_step.Fight(..fight(), idle: [#(8.0, 0.0, 0.0)])
  let to = walk("beside an idle creature", circle, idle)
  assert apart(to, #(8.0, 0.0, 0.0)) >. 5.0 as "beside an idle creature"

  // The killer's reach of 8 m from a target 10 m along x.
  let reaching =
    telegraph_step.Fight(..fight(), target: #(10.0, 0.0, 0.0), reach_metres: #(
      0.0,
      8.0,
    ))
  let to = walk("inside the killer's reach", circle, reaching)
  assert apart(to, #(10.0, 0.0, 0.0)) <=. 8.0 as "inside the killer's reach"

  // A holdout's starter 39 m along x: no place past 40 m of it.
  let held =
    telegraph_step.Fight(..fight(), held_near: Some(#(#(39.0, 0.0, 0.0), 40.0)))
  let to = walk("a holdout", circle, held)
  assert apart(to, #(39.0, 0.0, 0.0)) <=. 40.0 as "a holdout's 40 m"

  // From anywhere in the circle, the place given is outside it.
  list.each([-3, -2, -1, 0, 1, 2, 3], fn(x) {
    list.each([-3, -1, 0, 2], fn(z) {
      let from = #(int.to_float(x), 0.0, int.to_float(z))
      let assert Some(to) =
        telegraph_step.step(
          telegraphs: state_of(circle, fight()),
          at: from,
          now_ms: 1000,
          held: False,
        )
        as string.inspect(from)
      assert !struck(circle, to) as string.inspect(from)
    })
  })
}

pub fn the_bot_stays_when_no_step_helps_test() -> Nil {
  use <- owned_test.run(5000)
  let circle = fn(at_ms) {
    state_of([shaped(1, #(0.0, 0.0), Circle(3.5), [at_ms])], fight())
  }
  let rows = [
    #("outside already", circle(3000), #(20.0, 0.0, 0.0), False, False),
    #("no time", circle(1100), #(0.0, 0.0, 0.0), False, False),
    #("stunned", circle(3000), #(0.0, 0.0, 0.0), True, False),
    #("the strike has passed", circle(900), #(0.0, 0.0, 0.0), False, False),
    #("time to leave", circle(3000), #(0.0, 0.0, 0.0), False, True),
  ]
  list.each(rows, fn(row) {
    let #(name, state, at, held, walks) = row
    let to = telegraph_step.step(telegraphs: state, at:, now_ms: 1000, held:)
    assert option.is_some(to) == walks as name
  })
}

pub fn no_press_starts_that_lands_after_the_last_moment_to_leave_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    told(
      source(),
      frames: [
        started(spell4_id: 52_658, caster_id: caster, target: own, places: [
          standing(caster, #(0.0, 0.0, 0.0)),
        ]),
      ],
      hostile: True,
      read_ms: 0,
      now_ms: 250,
    )
  // Double Punch strikes 1833 ms after the read before the 0x7ff.
  let inside = #(0.0, 0.0, -4.0)
  let rows = [
    #("it lands with time to leave", inside, 500, True),
    #("it lands after the last moment to leave", inside, 1700, False),
    #("outside the shape", #(20.0, 0.0, 0.0), 1700, True),
  ]
  list.each(rows, fn(row) {
    let #(name, at, lands_ms, may) = row
    assert telegraph_step.may_press(
        telegraphs: state,
        at:,
        now_ms: 500,
        lands_ms:,
        held: False,
      )
      == may
      as name
  })
}
