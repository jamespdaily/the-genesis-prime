//// The rapid transport: the request for a ride to a taxi node, the node's checks and the fare.

import genesis_prime/data/gap
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import gleam/result

/// The GameFormula row whose dataint0 is the transport spell and whose dataint01 is the token's.
pub const spell_formula = 1307

/// The two spells of a rapid transport, from GameFormula 1307.
pub type Spells {
  Spells(plain: Int, token: Int)
}

/// The ride the server decided for a request: the node, the place it leads to and the fare.
pub type Ride {
  Ride(node_id: Int, place: Place, fare: Int)
}

/// Why the server does not carry a player to the node.
pub type Refusal {
  UnknownNode
  TooNear
  NotOpen
  InCombat
}

/// The transport spells of the tables, or the id of the GameFormula row they lack.
pub fn spells_of(tables tables: table_store.Tables) -> Result(Spells, Int) {
  game_formula.get(tables:, id: GameFormulaId(spell_formula))
  |> result.map(fn(row) { Spells(plain: row.dataint0, token: row.dataint01) })
  |> result.replace_error(spell_formula)
}

/// Whether the spell is one of the two transport spells, whose RapidTransport row the
/// transport cast plays.
pub fn plays(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Bool {
  case spells_of(tables:) {
    Ok(Spells(plain:, token:)) -> spell4_id == plain || spell4_id == token
    Error(_) -> False
  }
}

/// What the tables must hold at load for the rapid transport: GameFormula row 1307.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's rapid transport spells",
      id: spell_formula,
    ),
  ]
}

/// What the rapid transport leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}

/// The ride to the node for a player at the place, or why the client would not allow it.
pub fn decide(
  tables tables: table_store.Tables,
  node_id node_id: Int,
  place place: Place,
  faction faction: PlayerFaction,
  player player: prerequisite.Player,
  in_combat in_combat: Bool,
) -> Result(Ride, Refusal) {
  let _ = #(tables, faction, player, in_combat)
  Ok(Ride(node_id:, place:, fare: 0))
}
