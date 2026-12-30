//// Whether the client's 0x0481 founds a guild or a circle, and what the new one starts with.
////
//// The checks, in order, each with the result the client is answered: the type is a guild's or
//// a circle's; for a guild the registrar's window is held within reach and the level
//// (GameFormula 1044) is reached, while a circle's request names no unit and no standard
//// (`0x140584490.circle`); fewer of the kind held than a character may be in; for a guild the
//// cost (GameFormula 764); the name (text rule 2), the rank names (text rule 4 and no two
//// alike), a guild's standard (`genesis_prime/character/guild/guild_banner`) and no service
//// token payment. A circle has no level and no cost (`GuildLib.circle_cost_and_level`). That a
//// character in a guild is answered AtMaxGuildCount is a guess the server makes. The
//// founder's standard is the new guild's, at no further cost.

import genesis_prime/character/guild/guild_banner
import genesis_prime/data/ascii
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_register.{type GuildRegister}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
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

/// The guild or circle a checked request founds: its name, its ranks and what it costs in
/// credits.
pub type Founding {
  Founding(
    kind: guild_kind.Kind,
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
    /// The guild type of each guild the character is in.
    guild_types: List(Int),
    credits: Int,
  )
}

/// The three ranks one of the kind starts with, under these names. A kind with no bank gives
/// no rank a bank right.
pub fn ranks(
  kind kind: guild_kind.Kind,
  leader leader: String,
  council council: String,
  member member: String,
) -> List(store.GuildRank) {
  let officers = case kind.holds_things {
    True -> guild_change.full_bank
    False -> guild_change.no_bank
  }
  [
    store.GuildRank(
      rank_index: guild_change.leader_rank,
      name: leader,
      permissions: kind.rights,
      bank: officers,
    ),
    store.GuildRank(
      rank_index: guild_change.second_rank,
      name: council,
      permissions: kind.second_rank_rights,
      bank: officers,
    ),
    store.GuildRank(
      rank_index: guild_change.joining_rank,
      name: member,
      permissions: kind.lowest_rank_rights,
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
  use kind <- result.try(
    guild_kind.of(request.guild_type)
    |> result.replace_error(guild_result.UnableToProcess),
  )
  use <- place_of_founding(tables, kind, request, founder)
  use <- bool.guard(
    when: list.count(founder.guild_types, fn(held) { held == kind.guild_type })
      >= kind.memberships,
    return: Error(kind.full_at_founding),
  )
  let cost = case kind.holds_things {
    True -> formula(tables, cost_formula)
    False -> 0
  }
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
      kind:,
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
  use banner <- result.try(case kind.holds_things {
    True -> guild_banner.checked(tables:, standard: request.standard)
    False -> Ok(store.no_banner)
  })
  use <- bool.guard(
    when: request.alternate_cost != 0,
    return: Error(guild_result.UnableToProcess),
  )
  Ok(Founding(kind:, name: request.name, ranks:, cost:, banner:))
}

/// A guild is founded at a registrar and from a level. A circle is founded anywhere, and its
/// request carries no unit and a standard of zeros, which is all the client sends.
fn place_of_founding(
  tables: table_store.Tables,
  kind: guild_kind.Kind,
  request: GuildRegister,
  founder: Founder,
  then: fn() -> Result(Founding, GuildResult),
) -> Result(Founding, GuildResult) {
  case kind.holds_things {
    True -> {
      use <- bool.guard(
        when: !founder.registrar,
        return: Error(guild_result.VendorOutOfRange),
      )
      use <- bool.guard(
        when: founder.level < formula(tables, level_formula),
        return: Error(guild_result.NotHighEnoughLevel),
      )
      then()
    }
    False ->
      case request.unit_id == 0 && request.standard == store.no_banner {
        True -> then()
        False -> Error(guild_result.UnableToProcess)
      }
  }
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
