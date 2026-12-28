//// The facts of one place out of the client's tables, read with the server's own
//// readers, and what only the command can read: names, floors, props and sightings.

import genesis_prime/data/table/loader/store as table_store
import gleam/option.{type Option}
import gleam/set.{type Set}
import tools/import_place/facts.{type Facts, type Sighting}
import tools/import_place/place_file.{type Event, type Place, type Point}

/// What the client's tables do not say.
pub type Reads {
  Reads(
    /// The English text of a localized text id.
    text: fn(Int) -> String,
    floors: fn(Float, Float) -> List(Float),
    prop_at: fn(Int, Point) -> Option(String),
    sightings: fn(String) -> List(Sighting),
    /// The creatures of the `creature_kind` rows, which the spell check reads.
    kind_creature_ids: Set(Int),
  )
}

pub fn facts(
  tables _tables: table_store.Tables,
  place _place: Place,
  event _event: Event,
  reads _reads: Reads,
) -> Facts {
  todo
}
