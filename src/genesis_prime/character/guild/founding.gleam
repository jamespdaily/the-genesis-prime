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
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/guild_standard_part
import genesis_prime/data/table/id.{GameFormulaId, GuildStandardPartId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/text_rule
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/store/store
import gleam/bool
import gleam/list
import gleam/result
import gleam/string

/// The GameFormula row whose dataint0 is the lowest level that founds a guild.
const level_formula = 1044

/// The GameFormula row whose dataint0 is the credits a guild costs.
const cost_formula = 764

/// The council's and the member's permissions, a guess the server makes: the council's with the
/// rights to name a bank tab and to read the bank's logs (`permission.bits` 13 and 29).
const council_permissions = 0x20003bc0

const member_permissions = 0x800

/// The guild a checked request founds: its name, its ranks and what it costs in credits.
pub type Founding {
  Founding(
    name: String,
    ranks: List(store.GuildRank),
    cost: Int,
    banner: GuildStandard,
  )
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

/// The three ranks a guild starts with, under these names.
pub fn ranks(
  leader leader: String,
  council council: String,
  member member: String,
) -> List(store.GuildRank) {
  [
    store.GuildRank(
      rank_index: guild_change.leader_rank,
      name: leader,
      permissions: guild_change.guild_bits,
      bank: guild_change.full_bank,
    ),
    store.GuildRank(
      rank_index: guild_change.second_rank,
      name: council,
      permissions: council_permissions,
      bank: guild_change.full_bank,
    ),
    store.GuildRank(
      rank_index: guild_change.joining_rank,
      name: member,
      permissions: member_permissions,
      bank: guild_change.no_bank,
    ),
  ]
}

/// What the request founds, or the result it is refused with.
pub fn checked(
  tables tables: table_store.Tables,
  request request: GuildRegister,
  founder founder: Founder,
) -> Result(Founding, GuildResult) {
  let cost = formula(tables, cost_formula)
  use <- bool.guard(
    when: request.guild_type != guild_kind.guild,
    return: Error(guild_result.UnableToProcess),
  )
  use <- bool.guard(
    when: !founder.registrar,
    return: Error(guild_result.VendorOutOfRange),
  )
  use <- bool.guard(
    when: founder.level < formula(tables, level_formula),
    return: Error(guild_result.NotHighEnoughLevel),
  )
  use <- bool.guard(
    when: founder.member,
    return: Error(guild_result.AtMaxGuildCount),
  )
  use <- bool.guard(
    when: founder.credits < cost,
    return: Error(guild_result.NotEnoughCredits),
  )
  use <- bool.guard(
    when: !name_follows_rule_2(request.name),
    return: Error(guild_result.InvalidGuildName),
  )
  let ranks =
    ranks(
      leader: request.master_rank_name,
      council: request.council_rank_name,
      member: request.member_rank_name,
    )
  let names = list.map(ranks, fn(rank) { rank.name })
  use <- bool.guard(
    when: !list.all(names, text_rule.rank_name_fits),
    return: Error(guild_result.InvalidRankName),
  )
  use <- bool.guard(
    when: list.length(list.unique(list.map(names, string.lowercase)))
      != list.length(names),
    return: Error(guild_result.DuplicateRankName),
  )
  use <- bool.guard(
    when: !standard_is_of_the_tables(tables, request),
    return: Error(guild_result.InvalidStandard),
  )
  use <- bool.guard(
    when: request.alternate_cost != 0,
    return: Error(guild_result.UnableToProcess),
  )
  Ok(Founding(name: request.name, ranks:, cost:, banner: store.no_banner))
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
