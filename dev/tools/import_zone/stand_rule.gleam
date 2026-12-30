//// Which stands of bezgelor's files a zone's place file holds, and each one's place,
//// creature and source.

import gleam/dict.{type Dict}
import gleam/option.{type Option}
import tools/import_place/facts.{type Creature, type Facts}
import tools/import_place/grade
import tools/import_place/place_file.{type Point}
import tools/import_zone/zone_file.{type Row}

/// What the zone asks of one Creature2 row. `hidden_by` is its
/// `prerequisiteIdVisibility`, 0 for none.
pub type Known {
  Known(creature: Creature, min_level: Int, max_level: Int, hidden_by: Int)
}

/// What a record's page says of one side: the player faction, and whether the creature
/// is friendly to it.
pub type Mark {
  Mark(faction: Int, friendly: Bool)
}

/// A circle of a quest, in the zone's world.
pub type Circle {
  Circle(at: Point, radius: Float)
}

/// A quest objective that asks for creatures: its circles in the zone's world and, for
/// a checklist, how many different units it counts.
pub type Step {
  Step(
    objective_id: Int,
    creatures: List(Int),
    circles: List(Circle),
    count: Option(Int),
  )
}

/// Everything the rule asks. `facts` gives the client's floors and locations and the
/// sightings of a plain name (`grade.key`); its event's parts are empty.
pub type Zone {
  Zone(
    facts: Facts,
    /// The creatures of the files and every row of their names.
    creatures: Dict(Int, Known),
    /// The Creature2 ids of each plain name.
    namesakes: Dict(String, List(Int)),
    marks: fn(String) -> List(Mark),
    /// The level range a plain name's pages give.
    levels: fn(String) -> Option(#(Int, Int)),
    /// Whether a player of the faction (the first) can attack a unit of the faction.
    attackable: fn(Int, Int) -> Bool,
    steps: List(Step),
    /// Each creature that gives, receives or is talked to in a quest, with its own
    /// circles in the zone's world.
    people: Dict(Int, List(Point)),
  )
}

pub type Reason {
  NoCreatureRow
  AnyLevel
  UnderFloors(nearest: Option(Float))
  PersonStandsElsewhere
  SameName(kept: Int)
  CircleKeeps(objective_id: Int)
}

pub type LeftOut {
  LeftOut(row: Row, reason: Reason)
}

/// What the rule changed, for the report.
pub type Changed {
  Swapped(stand: String, from: Int, to: Int)
  NoneFits(creature: Int)
  SeveralFit(creature: Int, fits: List(Int))
  BothStand(first: Int, second: Int)
  StepKeepsCircles(objective_id: Int, creatures: List(Int))
}

pub type Ruled {
  Ruled(
    placed: List(grade.Placed),
    left_out: List(LeftOut),
    changed: List(Changed),
    /// Each creature's level where its pages give one.
    levels: List(#(Int, Int)),
  )
}

/// The stands the files give that the zone takes, the ones it leaves out and why.
pub fn rule(rows _rows: List(Row), zone _zone: Zone) -> Ruled {
  Ruled(placed: [], left_out: [], changed: [], levels: [])
}

/// The report's lines: how many rows of each source and reason, and every step, person
/// and namesake the rule changed.
pub fn report(ruled _ruled: Ruled) -> List(String) {
  []
}
