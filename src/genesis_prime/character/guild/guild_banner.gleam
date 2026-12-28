//// Whether a guild's banner, which the client calls its standard, is one the client offers, and
//// what a new one costs. A pure rule, held by the founding
//// (`genesis_prime/character/guild/founding`) and the change of a banner
//// (`genesis_prime/character/guild/guild`).
////
//// - A part is 0, for none, or a GuildStandardPart row of the type of its place: 3 for the
////   background icon, 4 for the foreground icon and 5 for the scan lines, the lists the
////   client's designer window reads (`holomark.part_display`).
//// - A colour is 0 or a DyeColorRamp row. The designer window has no colour choice and sends 0
////   in every channel (`holomark.banner_messages`).
//// - A new standard costs GameFormula 945's dataint0 of influence (`holomark.change`).

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/message/guild_standard_part.{type GuildStandardPart}
import genesis_prime/data/table/dye_color_ramp
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/guild_standard_part as part_table
import genesis_prime/data/table/id.{
  DyeColorRampId, GameFormulaId, GuildStandardPartId,
}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import gleam/bool
import gleam/list
import gleam/result

/// The GuildStandardPart types of the three places.
const background_type = 3

const foreground_type = 4

const scan_lines_type = 5

/// The GameFormula row whose dataint0 is the influence a new standard costs.
const change_formula = 945

/// The banner, or the result it is refused with.
pub fn checked(
  tables tables: table_store.Tables,
  standard standard: GuildStandard,
) -> Result(GuildStandard, GuildResult) {
  let places = [
    #(standard.background_icon, background_type),
    #(standard.foreground_icon, foreground_type),
    #(standard.scan_lines, scan_lines_type),
  ]
  use <- bool.guard(
    when: list.all(places, fn(place) {
      part_fits(tables:, part: place.0, place: place.1)
    }),
    return: Ok(standard),
  )
  Error(guild_result.InvalidStandard)
}

/// Whether the part is one of the place's type, and its three colours are colours.
fn part_fits(
  tables tables: table_store.Tables,
  part part: GuildStandardPart,
  place place: Int,
) -> Bool {
  let of_its_place =
    part.part_id == 0
    || part_table.get(tables:, id: GuildStandardPartId(part.part_id))
    |> result.map(fn(row) { row.guild_standard_part_type_enum == place })
    == Ok(True)
  of_its_place
  && list.all([part.color_1, part.color_2, part.color_3], fn(colour) {
    colour == 0
    || result.is_ok(dye_color_ramp.get(tables:, id: DyeColorRampId(colour)))
  })
}

/// The influence a new standard costs.
pub fn change_cost(tables tables: table_store.Tables) -> Int {
  case game_formula.get(tables:, id: GameFormulaId(change_formula)) {
    Ok(row) -> row.dataint0
    Error(Nil) ->
      panic as "the standard's requirements fail the load without its GameFormula row"
  }
}

/// What the tables must hold at load: the cost of a new standard.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's guild standard",
      id: change_formula,
    ),
  ]
}
