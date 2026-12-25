//// The hidden variants of grid recipes: where each one's circle lies, and what a finish near one
//// tells.

import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/shared/spell/craft_spell
import gleam/dict.{type Dict}

/// What a character's hidden circles are read from: its id and the centres stored for it, by
/// TradeskillSchematic2 id.
pub type Places {
  Places(character_id: Int, stored: Dict(Int, GridPoint))
}

/// How near the edge of a hidden circle a marker is hot, and how near it is warm.
pub type HintDistances {
  HintDistances(hot: Float, warm: Float)
}

/// Whether a variant is one a player discovers.
pub fn is_hidden(variant _variant: TradeskillSchematic2) -> Bool {
  False
}

/// The centre of a hidden variant's circle for a character: the stored one, else the drawn one.
pub fn centre(
  places _places: Places,
  variant _variant: TradeskillSchematic2,
) -> GridPoint {
  grid_point.origin
}

/// The two floats that 0x85f and 0x856 carry for a recipe.
pub fn floats(
  places _places: Places,
  schematic schematic: TradeskillSchematic2,
) -> #(Float, Float) {
  #(schematic.vector_x, schematic.vector_y)
}

/// What a finish with its marker at `marker` tells of the circles `circles`, each a centre and a
/// radius.
pub fn hint(
  marker _marker: GridPoint,
  circles _circles: List(#(GridPoint, Float)),
  distances _distances: HintDistances,
) -> craft_spell.Hint {
  craft_spell.NoHint
}
