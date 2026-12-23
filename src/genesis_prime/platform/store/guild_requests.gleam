//// What the store's worker runs for a `store.GuildsRequest`: the guilds service's reads and
//// writes and a founder's founding, each one unit of work.

import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/store/service_writer
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{type CharacterId, AccountId}
import genesis_prime/platform/store/unit_of_work.{
  type Pool, Refused, Unexpected, Unreachable,
}
import gleam/bool
import gleam/list
import gleam/option
import gleam/result
import pog

/// The unique index on a guild's type and folded name (migration 0106), which a founding
/// refused is a name another guild holds.
pub const guild_name_per_type = "guild_name_per_type"

pub const guild_rank_name = "guild_rank_name"

/// The guilds service's row of the writer epochs.
const service = "guilds"

/// Runs one of the guild requests; `Error(Nil)` when the database is away.
pub fn run(
  pool: Pool,
  request: store.GuildsRequest,
) -> Result(store.GuildsAnswer, Nil) {
  case request {
    store.SettleGuilds(characters:) -> settle_guilds(pool, characters)
    store.ReadGuildRoster(guild_id: store.GuildId(guild_id)) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          unit_of_work.in_transaction(pool, sql.load_guild_roster(_, guild_id))
        }),
      )
      store.GuildRosterRead(list.map(rows, roster_row))
    }
    store.CountGuildMembers(guild_id: store.GuildId(guild_id)) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          unit_of_work.in_transaction(pool, sql.count_guild_members(_, guild_id))
        }),
      )
      case rows {
        [sql.CountGuildMembersRow(member_count:)] ->
          store.GuildMembersCounted(member_count:)
        _ -> panic as "a count gives one row"
      }
    }
    store.FoundGuild(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      name:,
      ranks:,
      currency_type_id:,
      held:,
      cost:,
    ) ->
      found_guild(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        name:,
        ranks:,
        currency_type_id:,
        held:,
        cost:,
      )
    store.ChangeGuild(..) -> Ok(store.StaleWriter)
  }
}

fn roster_row(row: sql.LoadGuildRosterRow) -> store.GuildMemberRow {
  store.GuildMemberRow(
    character_id: store.character_id(row.character_id),
    rank_index: row.rank_index,
    name: row.name,
    gender: row.gender,
    class_id: ClassId(row.class_id),
    path: row.path,
    level: row.level,
    last_saved_ms: row.last_saved_ms,
    note: row.note,
  )
}

/// Raises the guilds service's writer epoch and then reads each character's standing
/// (`service_writer.settle`), so the standings are read after every write that named an older
/// epoch has committed or will change nothing.
fn settle_guilds(
  pool: Pool,
  characters: List(CharacterId),
) -> Result(store.GuildsAnswer, Nil) {
  let ids = list.map(characters, store.character_id_number)
  use answers <- result.map(
    unit_of_work.query(fn() {
      service_writer.settle(pool:, service:, read: standings_of(_, ids))
    }),
  )
  let #(epoch, #(standings, ranks)) = case answers {
    [answer] -> answer
    _ -> panic as "a settle gives one answer"
  }
  store.GuildsSettled(
    epoch:,
    standings: list.map(characters, fn(character_id) {
      let number = store.character_id_number(character_id)
      let standing =
        list.find(standings, fn(row) { row.character_id == number })
        |> result.map(standing(_, ranks))
        |> option.from_result
      store.CharacterStanding(character_id:, standing:)
    }),
  )
}

/// The member records of those of the characters `ids` that are in a guild, and the ranks of
/// their guilds.
fn standings_of(
  connection: pog.Connection,
  ids: List(Int),
) -> Result(
  #(List(sql.LoadGuildStandingsRow), List(sql.LoadGuildRanksRow)),
  pog.QueryError,
) {
  use standings <- result.try(sql.load_guild_standings(connection, ids))
  use ranks <- result.map(sql.load_guild_ranks(
    connection,
    list.map(standings.rows, fn(row) { row.guild_id }) |> list.unique,
  ))
  #(standings.rows, ranks.rows)
}

fn standing(
  row: sql.LoadGuildStandingsRow,
  ranks: List(sql.LoadGuildRanksRow),
) -> store.GuildStanding {
  let ranks =
    list.filter_map(ranks, fn(rank) {
      case rank.guild_id == row.guild_id {
        True ->
          Ok(store.GuildRank(
            rank_index: rank.rank_index,
            name: rank.name,
            permissions: rank.permissions,
          ))
        False -> Error(Nil)
      }
    })
  store.GuildStanding(
    guild_id: store.GuildId(row.guild_id),
    name: row.guild_name,
    message_of_the_day: row.message_of_the_day,
    info_message: row.info_message,
    created_ms: row.created_ms,
    ranks:,
    member_count: row.member_count,
    member: store.GuildMemberRow(
      character_id: store.character_id(row.character_id),
      rank_index: row.rank_index,
      name: row.name,
      gender: row.gender,
      class_id: ClassId(row.class_id),
      path: row.path,
      level: row.level,
      last_saved_ms: row.last_saved_ms,
      note: row.note,
    ),
  )
}

/// Why a founding changed nothing.
type Unfounded {
  FounderIsAMember
  FounderMoved
  FoundingFailed(error: pog.QueryError)
}

fn failed(result: Result(a, pog.QueryError)) -> Result(a, Unfounded) {
  result.map_error(result, FoundingFailed)
}

/// Founds a guild in one transaction: the founder's row lock, then that it is in no guild, the
/// debit (set_currency.sql, which changes nothing for another login or another total), the
/// guild, its ranks and the founder as its member of rank 0.
fn found_guild(
  pool pool: Pool,
  account_id account_id: Int,
  character_id character_id: CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  name name: String,
  ranks ranks: List(store.GuildRank),
  currency_type_id currency_type_id: Int,
  held held: Int,
  cost cost: Int,
) -> Result(store.GuildsAnswer, Nil) {
  let character_id = store.character_id_number(character_id)
  let founding = fn(connection) {
    use _ <- result.try(
      failed(sql.lock_character_for_save(connection, character_id, account_id)),
    )
    use member <- result.try(
      failed(sql.find_guild_of_founder(connection, character_id)),
    )
    use <- bool.guard(member.rows != [], Error(FounderIsAMember))
    use paid <- result.try(
      failed(sql.set_currency(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        currency_type_id,
        held,
        held - cost,
      )),
    )
    use <- bool.guard(paid.rows == [], Error(FounderMoved))
    use made <- result.try(failed(sql.insert_guild(connection, name)))
    let guild_id = case made.rows {
      [sql.InsertGuildRow(guild_id:)] -> guild_id
      _ -> panic as "an insert gives the row it made"
    }
    use _ <- result.try(
      failed(sql.insert_guild_ranks(
        connection,
        guild_id,
        list.map(ranks, fn(rank) { rank.rank_index }),
        list.map(ranks, fn(rank) { rank.name }),
        list.map(ranks, fn(rank) { rank.permissions }),
      )),
    )
    use _ <- result.map(
      failed(sql.insert_guild_member(connection, guild_id, character_id, 0)),
    )
    store.GuildFounded(guild_id: store.GuildId(guild_id))
  }
  let attempted =
    unit_of_work.attempt(fn() {
      case unit_of_work.in_unit(pool, founding) {
        Ok(founded) -> Ok(unit_of_work.one(founded))
        Error(pog.TransactionRolledBack(FounderIsAMember)) ->
          Ok(unit_of_work.one(store.FounderInGuild))
        Error(pog.TransactionRolledBack(FounderMoved)) ->
          Ok(unit_of_work.one(store.FounderNotHeld))
        Error(pog.TransactionRolledBack(FoundingFailed(error:)))
        | Error(pog.TransactionQueryError(error)) -> Error(error)
      }
    })
  case attempted {
    Ok([answer]) -> Ok(answer)
    Ok(_) -> panic as "a founding gives one answer"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) if constraint == guild_name_per_type ->
      Ok(store.GuildNameHeld)
    Error(Refused(constraint:, ..)) if constraint == guild_rank_name ->
      Ok(store.RankNamesAlike)
    Error(Refused(constraint:, ..)) -> Ok(store.GuildRefused(constraint:))
    Error(Unexpected(error:)) -> unit_of_work.exit_with(error)
  }
}
