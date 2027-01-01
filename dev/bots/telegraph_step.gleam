//// The telegraphs a fight bot is warned of and the step out of them. The rule is pure: the
//// client's rows, the 0x7ff and the places the bot holds go in, the state and what came of
//// each strike go out, and the server's own areas answer whether a place is struck.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/combat/area
import genesis_prime/shared/spell/spell_plan
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}

/// A place as the bot holds it: x, y, z.
pub type Point =
  #(Float, Float, Float)

/// How one warned strike ended for the bot, or why a spell gave no warning.
pub type Came {
  /// The bot had time to leave its shape and it did not strike the bot.
  LeftIt
  /// The bot had time to leave its shape and it struck the bot.
  HitIt
  /// The bot was in its shape with no time to leave.
  NoTimeFor
  /// The tables' readers refuse the spell, so it gave no warning.
  NotRead
}

/// What the tables say of a spell's telegraph: each go that strikes, its time after the start
/// of the cast and its shapes, how the shapes are anchored and the area's row.
pub type Spec {
  Spec(
    strikes: List(#(Int, area.Inside)),
    anchor: area.Anchor,
    row: area.Row,
  )
}

/// What the tables say of the Spell4: none for a spell with nothing drawn, `Error(Nil)` for
/// one the readers refuse.
pub type Source =
  fn(Int) -> Result(Option(Spec), Nil)

/// One strike of a warning, by the time it falls at (`Env.now`, the earliest it can).
pub type Strike {
  Strike(
    at_ms: Int,
    inside: area.Inside,
    /// Whether the bot was in its shape, and then whether it had time to leave it.
    threatened: Option(Bool),
    hit: Bool,
  )
}

/// One cast that strikes an area.
pub type Warning {
  Warning(
    spell4_id: Int,
    caster_unit_id: Int,
    target_unit_id: Int,
    anchor: area.Anchor,
    row: area.Row,
    /// Where the shapes are centred, none until the bot places it.
    pose: Option(area.Pose),
    strikes: List(Strike),
    /// When the bot read the 0x7ff.
    read_ms: Int,
    /// Whether the bot judged it while it fought.
    judged: Bool,
    ended: Bool,
  )
}

/// The fight the bot steps in: the unit it strikes, the distances it strikes it from, the
/// units not yet fighting and their ring, and the place it may not go far from.
pub type Fight {
  Fight(
    target: Point,
    reach_metres: #(Float, Float),
    idle: List(Point),
    ring_metres: Float,
    held_near: Option(#(Point, Float)),
  )
}

pub type Telegraphs {
  Telegraphs(
    source: Source,
    warnings: Dict(Int, Warning),
    /// When the bot last read.
    read_ms: Int,
    fight: Option(Fight),
  )
}

pub fn new(source source: Source) -> Telegraphs {
  Telegraphs(source:, warnings: dict.new(), read_ms: 0, fight: None)
}

pub fn spec_of(
  tables _tables: table_store.Tables,
  sources _sources: spell_plan.Sources,
  spell4_id _spell4_id: Int,
) -> Result(Option(Spec), Nil) {
  Ok(None)
}

/// The warnings after the frames of one read, and what came of the strikes that are over.
/// `hostile` says which casters may strike the bot.
pub fn heard(
  telegraphs telegraphs: Telegraphs,
  frames _frames: List(Frame),
  own _own: Int,
  hostile _hostile: fn(Int) -> Bool,
  now_ms _now_ms: Int,
) -> #(Telegraphs, List(#(Int, Came))) {
  #(telegraphs, [])
}

/// The warnings with their shapes where the units stand now.
pub fn placed(
  telegraphs telegraphs: Telegraphs,
  own _own: Int,
  at _at: Point,
  place_of _place_of: fn(Int) -> Result(Point, Nil),
) -> Telegraphs {
  telegraphs
}

/// Whether the shapes of the strike hold the place.
pub fn covered(
  warning _warning: Warning,
  strike _strike: Strike,
  at _at: Point,
) -> Bool {
  False
}

/// The warnings with each strike the bot stands in judged.
pub fn judged(
  telegraphs telegraphs: Telegraphs,
  at _at: Point,
  now_ms _now_ms: Int,
  held _held: Bool,
) -> Telegraphs {
  telegraphs
}

/// Where the bot walks to, none to stay.
pub fn step(
  telegraphs _telegraphs: Telegraphs,
  at _at: Point,
  now_ms _now_ms: Int,
  held _held: Bool,
) -> Option(Point) {
  None
}

/// Whether a press that lands after `lands_ms` may start.
pub fn may_press(
  telegraphs _telegraphs: Telegraphs,
  at _at: Point,
  now_ms _now_ms: Int,
  lands_ms _lands_ms: Int,
  held _held: Bool,
) -> Bool {
  True
}
