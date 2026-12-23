//// Whether the client's 0x0481 founds a guild, and what the new guild starts with.
////
//// The checks, in order, each with the result the client is answered: the type is a guild's,
//// the registrar's window is held within reach, the level (GameFormula 1044), no guild yet,
//// the cost (GameFormula 764), the guild's name (text rule 2), the rank names (text rule 4 and
//// no two alike), the standard's parts (GuildStandardPart) and no service token payment. That a
//// character in a guild is answered AtMaxGuildCount is a guess the server makes.
////
//// A standard that passes is dropped: a guild has none yet.

import genesis_prime/data/ascii
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_register.{type GuildRegister}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/guild_standard_part
import genesis_prime/data/table/id.{GameFormulaId, GuildStandardPartId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/text_rule
import gleam/bool
import gleam/list
import gleam/result
import gleam/string

/// The GameFormula row whose dataint0 is the lowest level that founds a guild.
const level_formula = 1044

/// The GameFormula row whose dataint0 is the credits a guild costs.
const cost_formula = 764

/// The leader's permissions: every bit of a guild's permissions (`permission.bits`).
const leader_permissions = 0x28003ffc

/// The council's and the member's permissions, a guess the server makes.
const council_permissions = 0x1bc0

const member_permissions = 0x800

/// The guild a checked request founds: its name, its ranks and what it costs in credits.
pub type Founding {
  Founding(name: String, ranks: List(store.GuildRank), cost: Int)
}

/// What the check reads of the character who asks.
pub type Founder {
  Founder(
    /// The request's unit is the registrar whose window is held, within reach.
    registrar: Bool,
    level: Int,
    /// The character is in a guild.
    member: Bool,
    credits: Int,
  )
}

/// What the request founds, or the result it is refused with.
pub fn checked(
  tables tables: table_store.Tables,
  request request: GuildRegister,
  founder founder: Founder,
) -> Result(Founding, GuildResult) {
  let cost = formula(tables, cost_formula)
  use Nil <- result.try(refused(
    request.guild_type != guild_kind.guild,
    guild_result.UnableToProcess,
  ))
  use Nil <- result.try(refused(
    !founder.registrar,
    guild_result.VendorOutOfRange,
  ))
  use Nil <- result.try(refused(
    founder.level < formula(tables, level_formula),
    guild_result.NotHighEnoughLevel,
  ))
  use Nil <- result.try(refused(founder.member, guild_result.AtMaxGuildCount))
  use Nil <- result.try(refused(
    founder.credits < cost,
    guild_result.NotEnoughCredits,
  ))
  use Nil <- result.try(refused(
    !name_follows_rule_2(request.name),
    guild_result.InvalidGuildName,
  ))
  let ranks = [
    store.GuildRank(
      rank_index: 0,
      name: request.master_rank_name,
      permissions: leader_permissions,
    ),
    store.GuildRank(
      rank_index: 1,
      name: request.council_rank_name,
      permissions: council_permissions,
    ),
    store.GuildRank(
      rank_index: 9,
      name: request.member_rank_name,
      permissions: member_permissions,
    ),
  ]
  let names = list.map(ranks, fn(rank) { rank.name })
  use Nil <- result.try(refused(
    !list.all(names, rank_name_follows_rule_4),
    guild_result.InvalidRankName,
  ))
  use Nil <- result.try(refused(
    list.length(list.unique(list.map(names, string.lowercase)))
      != list.length(names),
    guild_result.DuplicateRankName,
  ))
  use Nil <- result.try(refused(
    !standard_is_of_the_tables(tables, request),
    guild_result.InvalidStandard,
  ))
  use Nil <- result.try(refused(
    request.alternate_cost != 0,
    guild_result.UnableToProcess,
  ))
  Ok(Founding(name: request.name, ranks:, cost:))
}

fn refused(when: Bool, with: GuildResult) -> Result(Nil, GuildResult) {
  use <- bool.guard(when:, return: Error(with))
  Ok(Nil)
}

/// 3 to 25 letters of the client's text rules and digits, with single spaces between words.
/// The table's check holds the same rule.
fn name_follows_rule_2(name: String) -> Bool {
  text_rule.fits(text: name, least: 3, most: 25, line_breaks_allowed: False)
  && list.all(string.split(name, " "), fn(word) {
    word != ""
    && list.all(string.to_graphemes(word), fn(character) {
      ascii.is_digit(character) || ascii.is_text_rule_letter(character)
    })
  })
}

/// 1 to 16 units the client lets through, with no space first or last.
fn rank_name_follows_rule_4(name: String) -> Bool {
  text_rule.fits(text: name, least: 1, most: 16, line_breaks_allowed: False)
  && !string.starts_with(name, " ")
  && !string.ends_with(name, " ")
}

/// Whether each part the standard names, 0 for none, is a row of GuildStandardPart.
fn standard_is_of_the_tables(
  tables: table_store.Tables,
  request: GuildRegister,
) -> Bool {
  let standard = request.standard
  list.all(
    [standard.background_icon, standard.foreground_icon, standard.scan_lines],
    fn(part) {
      part.part_id == 0
      || result.is_ok(guild_standard_part.get(
        tables:,
        id: GuildStandardPartId(part.part_id),
      ))
    },
  )
}

fn formula(tables: table_store.Tables, id: Int) -> Int {
  case game_formula.get(tables:, id: GameFormulaId(id)) {
    Ok(row) -> row.dataint0
    Error(Nil) ->
      panic as "founding's requirements fail the load without its GameFormula rows"
  }
}

/// What the tables must hold at load: the level and the cost of a guild.
pub fn requirements() -> List(table_store.Requirement) {
  list.map([level_formula, cost_formula], fn(id) {
    formula_requirement.row_present(
      from_table: "the server's guild founding",
      id:,
    )
  })
}
