//// What the store's worker runs for a `store.GuildsRequest`: the guilds service's reads and
//// writes and a founder's founding, each one unit of work. A change of a guild is judged here,
//// and a write of it that matches no row rolls the whole of it back; an item move's rows are
//// written by `guild_bank_requests`.

import genesis_prime/data/kind/currency_kind
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/guilds/guild_bank_change
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guild_influence
import genesis_prime/platform/store/guild_bank_requests
import genesis_prime/platform/store/service_writer
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{type CharacterId, AccountId}
import genesis_prime/platform/store/unit_of_work.{
  type Pool, type RolledBack, Failed, Refused, Unexpected, Unreachable,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import pog

/// The unique index on a guild's type and folded name (migration 0106), which a founding
/// refused is a name another guild holds.
pub const guild_name_per_type = "guild_name_per_type"

pub const guild_rank_name = "guild_rank_name"

/// The keys that let one slot hold one item (migrations 0019 and 0157): an item move that
/// meets one found its slot taken.
const one_in_a_bag_slot = "character_item_one_per_slot"

const one_in_a_bank_slot = "guild_bank_item_one_in_a_slot"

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
      store.GuildMembersCounted(member_count: member_count(rows))
    }
    store.FoundGuild(
      kind:,
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      name:,
      ranks:,
      currency_type_id:,
      held:,
      cost:,
      banner:,
    ) ->
      found_guild(
        pool:,
        kind:,
        account_id:,
        character_id:,
        session_epoch:,
        name:,
        ranks:,
        currency_type_id:,
        held:,
        cost:,
        banner:,
      )
    store.ReadGuildBankLog(guild_id: store.GuildId(guild_id), log:) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          unit_of_work.in_transaction(pool, sql.load_guild_bank_log(
            _,
            guild_id,
            log,
          ))
        }),
      )
      store.GuildBankLogRead(list.map(rows, log_entry))
    }
    store.ReadGuildNews(guild_id: store.GuildId(guild_id)) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          unit_of_work.in_transaction(pool, sql.load_guild_news(_, guild_id))
        }),
      )
      store.GuildNewsRead(list.map(rows, news_line))
    }
    store.ReadGuildBankTab(guild_id: store.GuildId(guild_id), tab:) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          unit_of_work.in_transaction(
            pool,
            sql.load_guild_bank_items(_, guild_id, [tab], []),
          )
        }),
      )
      store.GuildBankTabRead(list.map(rows, guild_bank_requests.item_of))
    }
    store.AddGuildInfluence(epoch:, experience:, taxed:, limits:) ->
      fenced(
        pool:,
        epoch:,
        work: fn(connection) {
          add_influence(connection, experience, taxed, limits)
          |> result.map_error(Failed)
        },
        refused: fn(_) { option.None },
      )
    store.ChangeGuild(
      epoch:,
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      change:,
    ) -> {
      let login =
        Login(
          actor: store.character_id_number(character_id),
          account_id:,
          session_epoch: store.session_epoch_number(session_epoch),
        )
      change_guild(pool:, epoch:, login:, change:)
    }
  }
}

fn member_count(rows: List(sql.CountGuildMembersRow)) -> Int {
  case rows {
    [sql.CountGuildMembersRow(member_count:)] -> member_count
    _ -> panic as "a count gives one row"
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

fn log_entry(row: sql.LoadGuildBankLogRow) -> store.BankLogEntry {
  store.BankLogEntry(
    entry_id: row.entry_id,
    kind: store.bank_move(row.kind),
    character_id: store.character_id(row.character_id),
    amount: row.amount,
    at_ms: row.at_ms,
    item2_id: row.item2_id,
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
  let #(epoch, read) = case answers {
    [answer] -> answer
    _ -> panic as "a settle gives one answer"
  }
  let of_character = grouped(read.rows, fn(row) { row.character_id })
  store.GuildsSettled(
    epoch:,
    standings: list.map(characters, fn(character_id) {
      let guilds =
        dict.get(of_character, store.character_id_number(character_id))
        |> result.unwrap([])
        |> list.map(standing(_, read))
      store.CharacterStanding(character_id:, guilds:)
    }),
  )
}

/// The member records of the characters `ids`, each guild and circle of one a row, with the
/// ranks and the perks of those guilds, each by its guild's id.
type Standings {
  Standings(
    rows: List(sql.LoadGuildStandingsRow),
    ranks: Dict(Int, List(sql.LoadGuildRanksRow)),
    perks: Dict(Int, List(sql.LoadGuildPerksRow)),
  )
}

/// The rows of each key, in their order.
fn grouped(rows: List(row), key: fn(row) -> Int) -> Dict(Int, List(row)) {
  list.group(rows, key)
  |> dict.map_values(fn(_, group) { list.reverse(group) })
}

fn standings_of(
  connection: pog.Connection,
  ids: List(Int),
) -> Result(Standings, pog.QueryError) {
  use standings <- result.try(sql.load_guild_standings(connection, ids))
  let guilds = list.map(standings.rows, fn(row) { row.guild_id }) |> list.unique
  use ranks <- result.try(sql.load_guild_ranks(connection, guilds))
  use perks <- result.map(sql.load_guild_perks(connection, guilds))
  Standings(
    rows: standings.rows,
    ranks: grouped(ranks.rows, fn(rank) { rank.guild_id }),
    perks: grouped(perks.rows, fn(perk) { perk.guild_id }),
  )
}

/// The kind of a stored guild's type, which the tables' checks keep to the server's.
fn kind_of(guild_type: Int) -> guild_kind.Kind {
  case guild_kind.of(guild_type:) {
    Ok(kind) -> kind
    Error(Nil) ->
      panic as "the table holds the guild types of the server's kinds"
  }
}

fn standing(
  row: sql.LoadGuildStandingsRow,
  read: Standings,
) -> store.GuildStanding {
  store.GuildStanding(
    guild_id: store.GuildId(row.guild_id),
    kind: kind_of(row.guild_type),
    name: row.guild_name,
    message_of_the_day: row.message_of_the_day,
    info_message: row.info_message,
    created_ms: row.created_ms,
    ranks: dict.get(read.ranks, row.guild_id)
      |> result.unwrap([])
      |> list.map(rank_of),
    member_count: row.member_count,
    bank_money: row.bank_money,
    bank_use: store.BankUse(
      money_taken: row.money_taken,
      repair_spent: row.repair_spent,
      items_taken: row.items_taken,
    ),
    influence: row.influence,
    bonus_used: row.bonus_used,
    bank_tabs: row.bank_tabs,
    flags: row.flags,
    perks: dict.get(read.perks, row.guild_id)
      |> result.unwrap([])
      |> list.map(perk_held),
    banner: store.banner_of(row.banner),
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

fn rank_of(row: sql.LoadGuildRanksRow) -> store.GuildRank {
  store.GuildRank(
    rank_index: row.rank_index,
    name: row.name,
    permissions: row.permissions,
    bank: store.RankBank(
      tab_rights: row.bank_tab_rights,
      money_limit: row.bank_money_limit,
      repair_limit: row.bank_repair_limit,
    ),
  )
}

fn perk_held(row: sql.LoadGuildPerksRow) -> store.GuildPerkHeld {
  store.GuildPerkHeld(
    perk_id: row.perk_id,
    active_until_ms: case row.active_until_ms {
      0 -> option.None
      until -> option.Some(until)
    },
  )
}

fn news_line(row: sql.LoadGuildNewsRow) -> store.GuildNewsLine {
  store.GuildNewsLine(
    entry_id: row.entry_id,
    event: store.news_event(
      kind: row.kind,
      character_id: row.character_id,
      value_1: row.value_1,
      value_2: row.value_2,
    ),
    at_ms: row.at_ms,
  )
}

/// Adds the lines to the guild's news, in their order.
fn noted(
  connection: pog.Connection,
  guild_id: Int,
  events: List(store.GuildNewsEvent),
) -> Result(List(store.GuildNewsLine), pog.QueryError) {
  list.try_map(events, fn(event) {
    let #(kind, character_id, value_1, value_2) = store.news_fields(event)
    use added <- result.map(sql.add_guild_news(
      connection,
      guild_id,
      kind,
      character_id,
      value_1,
      value_2,
    ))
    case added.rows {
      [row] ->
        store.GuildNewsLine(entry_id: row.entry_id, event:, at_ms: row.at_ms)
      _ -> panic as "an added line of news is returned"
    }
  })
}

/// Writes the ranks of the guild `guild_id`.
pub fn insert_ranks(
  connection: pog.Connection,
  guild_id: Int,
  ranks: List(store.GuildRank),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  sql.insert_guild_ranks(
    connection,
    guild_id,
    list.map(ranks, fn(rank) { rank.rank_index }),
    list.map(ranks, fn(rank) { rank.name }),
    list.map(ranks, fn(rank) { rank.permissions }),
    list.map(ranks, fn(rank) { rank.bank.tab_rights }),
    list.map(ranks, fn(rank) { rank.bank.money_limit }),
    list.map(ranks, fn(rank) { rank.bank.repair_limit }),
  )
}

/// Writes one change of a guild, fenced by the service's writer epoch (`fenced`). It locks the
/// actor's character row and then the guild's, reads the facts in statements of their own,
/// which see what an earlier holder of either lock committed, and writes what
/// `guild_change.decide` allows.
fn change_guild(
  pool pool: Pool,
  epoch epoch: Int,
  login login: Login,
  change change: store.GuildChange,
) -> Result(store.GuildsAnswer, Nil) {
  let work = fn(connection) {
    use held <- result.try(held(connection, login) |> result.map_error(Failed))
    case held {
      False -> Ok(store.GuildChangeRefused(guild_result.UnableToProcess))
      True -> changed(connection, login, change)
    }
  }
  fenced(pool:, epoch:, work:, refused: fn(constraint) {
    let refused = fn(result) { option.Some(store.GuildChangeRefused(result)) }
    case constraint {
      // The database folds a name's case by its own rules, which may hold two names alike
      // that the rule did not.
      _ if constraint == guild_rank_name ->
        refused(guild_result.DuplicateRankName)
      _ if constraint == one_in_a_bag_slot ->
        refused(guild_result.CannotWithdrawBankItem)
      _ if constraint == one_in_a_bank_slot ->
        refused(guild_result.CannotDepositBankItem)
      _ -> option.None
    }
  })
}

/// `work` under the guilds service's writer epoch (`service_writer.fenced_transaction`):
/// `StaleWriter` for an epoch a later settle has raised, `GuildStackNotHeld` when a write of
/// it matched no row and all of it rolled back. `refused` is the answer to a write one of the
/// database's constraints refused, `None` for a constraint `work` cannot meet.
fn fenced(
  pool pool: Pool,
  epoch epoch: Int,
  work work: fn(pog.Connection) -> Result(store.GuildsAnswer, RolledBack),
  refused refused: fn(String) -> option.Option(store.GuildsAnswer),
) -> Result(store.GuildsAnswer, Nil) {
  let attempted =
    unit_of_work.attempt_transaction(fn() {
      service_writer.fenced_transaction(pool:, service:, epoch:, work:)
    })
  case attempted {
    Ok([service_writer.Stale]) -> Ok(store.StaleWriter)
    Ok([service_writer.Ran(answer)]) -> Ok(answer)
    Ok([]) -> Ok(store.GuildStackNotHeld)
    Ok(_) -> panic as "a fenced write gives one answer"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, error:)) ->
      case refused(constraint) {
        option.Some(answer) -> Ok(answer)
        option.None -> unit_of_work.exit_with(error)
      }
    Error(Unexpected(error:)) -> unit_of_work.exit_with(error)
  }
}

/// Adds to each guild the influence its experience earns, in one transaction: the rows are
/// locked in the order of their ids, so two batches never wait for each other. A guild that is
/// gone, or whose influence does not change, has no entry in the answer. The answer also holds
/// the money in the bank of each guild of `taxed`, which the loot's own transaction changed.
fn add_influence(
  connection: pog.Connection,
  experience: List(#(store.GuildId, Int)),
  taxed: List(store.GuildId),
  limits: guild_influence.Limits,
) -> Result(store.GuildsAnswer, pog.QueryError) {
  let ids =
    list.map(experience, fn(sum) { sum.0 })
    |> list.append(taxed)
    |> list.unique
    |> list.map(fn(guild) {
      let store.GuildId(guild_id) = guild
      guild_id
    })
  let sums = dict.from_list(experience)
  use locked <- result.try(sql.lock_guilds(connection, ids))
  use perks <- result.try(sql.load_guild_perks(connection, ids))
  let active = fn(guild_id) {
    list.filter_map(perks.rows, fn(row) {
      case row.guild_id == guild_id && row.active_until_ms != 0 {
        True -> Ok(row.perk_id)
        False -> Error(Nil)
      }
    })
  }
  let changed =
    list.filter_map(locked.rows, fn(row) {
      let guild_id = store.GuildId(row.guild_id)
      use sum <- result.try(dict.get(sums, guild_id))
      let held =
        guild_influence.Held(
          influence: row.influence,
          bonus_used: row.bonus_used,
        )
      let after =
        guild_influence.gained(
          held:,
          experience: sum,
          limits:,
          perks: active(row.guild_id),
        )
      case after == held {
        True -> Error(Nil)
        False ->
          Ok(store.GuildInfluence(
            guild_id:,
            influence: after.influence,
            bonus_used: after.bonus_used,
          ))
      }
    })
  let banks =
    list.filter_map(locked.rows, fn(row) {
      let guild_id = store.GuildId(row.guild_id)
      case list.contains(taxed, guild_id) {
        True -> Ok(#(guild_id, row.bank_money))
        False -> Error(Nil)
      }
    })
  let answer = store.GuildInfluenceAdded(changed, banks)
  use <- bool.guard(changed == [], Ok(answer))
  use _ <- result.map(sql.set_guild_influence(
    connection,
    list.map(changed, fn(one) {
      let store.GuildId(guild_id) = one.guild_id
      guild_id
    }),
    list.map(changed, fn(one) { one.influence }),
    list.map(changed, fn(one) { one.bonus_used }),
  ))
  answer
}

/// The character that asks a change, under the login that holds it.
type Login {
  Login(actor: Int, account_id: Int, session_epoch: Int)
}

/// Locks the character's row while its login is the current one, and says whether it is.
fn held(
  connection: pog.Connection,
  login: Login,
) -> Result(Bool, pog.QueryError) {
  use held <- result.map(sql.lock_character_of_login(
    connection,
    login.actor,
    login.account_id,
    login.session_epoch,
  ))
  held.rows != []
}

fn changed(
  connection: pog.Connection,
  login: Login,
  change: store.GuildChange,
) -> Result(store.GuildsAnswer, RolledBack) {
  let actor = login.actor
  let store.GuildId(guild_id) = change.guild
  use facts <- result.try(
    facts(connection, login, change) |> result.map_error(Failed),
  )
  case guild_change.decide(facts:, change:) {
    Error(refusal) -> Ok(store.GuildChangeRefused(refusal))
    Ok(guild_change.MoveMoney(guild: _, held:, after:, delta:)) ->
      money_moved(
        connection,
        login:,
        guild_id:,
        held:,
        after:,
        delta:,
        own_use: guild_change.used_today(facts.bank),
      )
      |> result.map_error(Failed)
    Ok(write) -> {
      use done <- result.try(written(connection, actor, write))
      let events =
        guild_change.news(facts:, write:, actor: store.character_id(actor))
      use lines <- result.map(
        noted(connection, guild_id, events) |> result.map_error(Failed),
      )
      case lines {
        [] -> store.GuildChanged(done)
        lines -> store.GuildNoted(done:, lines:)
      }
    }
  }
}

/// Locks the guild's row and reads what a change of it is judged on.
fn facts(
  connection: pog.Connection,
  login: Login,
  change: store.GuildChange,
) -> Result(guild_change.Facts, pog.QueryError) {
  let actor = login.actor
  let store.GuildId(guild_id) = change.guild
  use locked <- result.try(sql.lock_guild(connection, guild_id))
  // A guild that is gone holds nothing and has no kind.
  let #(kind, money, influence) = case locked.rows {
    [row] -> #(
      option.Some(kind_of(row.guild_type)),
      row.bank_money,
      row.influence,
    )
    _ -> #(option.None, 0, 0)
  }
  use own <- result.try(membership(connection, actor, guild_id))
  use counted <- result.try(sql.count_guild_members(connection, guild_id))
  use ranks <- result.try(sql.load_guild_ranks(connection, [guild_id]))
  use held <- result.try(sql.load_guild_held_ranks(connection, guild_id))
  // The other character the change turns on, and for a join how many of the kind the asker
  // is in.
  use #(other, memberships) <- result.try(case change {
    store.Join(inviter:, ..) -> {
      use inviter <- result.try(membership(
        connection,
        store.character_id_number(inviter),
        guild_id,
      ))
      use counted <- result.map(case kind {
        option.Some(kind) -> memberships(connection, actor, kind)
        option.None -> Ok(0)
      })
      #(inviter, counted)
    }
    store.Kick(name:, ..)
    | store.Promote(name:, ..)
    | store.Demote(name:, ..)
    | store.MakeLeader(name:, ..) ->
      member_named(connection, guild_id, name)
      |> result.map(fn(other) { #(other, 0) })
    store.Leave(..)
    | store.Disband(..)
    | store.AddRank(..)
    | store.RemoveRank(..)
    | store.ModifyRank(..)
    | store.RenameRank(..)
    | store.SetMessageOfTheDay(..)
    | store.SetInfo(..)
    | store.SetNote(..)
    | store.MoveMoney(..)
    | store.SetRankBank(..)
    | store.BuyTab(..)
    | store.NameTab(..)
    | store.MoveItem(..)
    | store.PayRepair(..)
    | store.SetFlags(..)
    | store.BuyPerk(..)
    | store.ActivatePerk(..)
    | store.SetBanner(..) -> Ok(#(option.None, 0))
  })
  use bank <- result.map(case change {
    store.MoveMoney(..) | store.PayRepair(..) ->
      counted_bank(connection, guild_id, actor, money, influence)
    store.Join(..)
    | store.Leave(..)
    | store.Kick(..)
    | store.AddRank(..)
    | store.RemoveRank(..)
    | store.ModifyRank(..)
    | store.RenameRank(..)
    | store.Promote(..)
    | store.Demote(..)
    | store.MakeLeader(..)
    | store.SetMessageOfTheDay(..)
    | store.SetInfo(..)
    | store.SetNote(..)
    | store.SetRankBank(..)
    | store.SetFlags(..)
    | store.SetBanner(..) -> Ok(untabbed(money, influence))
    store.BuyPerk(..) | store.ActivatePerk(..) -> {
      use rows <- result.map(sql.load_guild_perks(connection, [guild_id]))
      guild_change.BankFacts(
        ..untabbed(money, influence),
        perks: list.map(rows.rows, perk_held),
      )
    }
    store.BuyTab(..) | store.NameTab(..) -> {
      use tabs <- result.map(tabs_bought(connection, guild_id))
      guild_change.BankFacts(..untabbed(money, influence), tabs:)
    }
    store.Disband(..) -> {
      use items <- result.map(
        guild_bank_requests.load_items(
          connection,
          guild_id,
          tabs: [0, 1, 2, 3, 4],
          slots: [],
        ),
      )
      guild_change.BankFacts(..untabbed(money, influence), items:)
    }
    store.MoveItem(move:, ..) -> {
      use tabs <- result.try(tabs_bought(connection, guild_id))
      use items <- result.try(guild_bank_requests.load_items(
        connection,
        guild_id,
        tabs: guild_bank_change.tabs_of(move),
        slots: list.map(guild_bank_change.places_of(move), fn(place) {
          place.slot
        }),
      ))
      use counted <- result.map(counted_bank(
        connection,
        guild_id,
        actor,
        money,
        influence,
      ))
      guild_change.BankFacts(..counted, tabs:, items:)
    }
  })
  guild_change.Facts(
    kind:,
    memberships:,
    actor: own,
    member_count: member_count(counted.rows),
    other:,
    ranks: list.map(ranks.rows, rank_of),
    held_ranks: list.map(held.rows, fn(row) { row.rank_index }),
    bank:,
  )
}

/// The tabs the guild has bought.
fn tabs_bought(
  connection: pog.Connection,
  guild_id: Int,
) -> Result(List(Int), pog.QueryError) {
  use rows <- result.map(sql.load_guild_tabs(connection, guild_id))
  list.map(rows.rows, fn(row) { row.tab })
}

/// What a change that turns on the asker's count of the day (UTC) reads of the bank: the day
/// of the transaction and the count, which may be of another day.
fn counted_bank(
  connection: pog.Connection,
  guild_id: Int,
  actor: Int,
  money: Int,
  influence: Int,
) -> Result(guild_change.BankFacts, pog.QueryError) {
  use rows <- result.map(sql.load_guild_bank_use(connection, guild_id, actor))
  case rows.rows {
    [row] ->
      guild_change.BankFacts(
        ..untabbed(money, influence),
        used: option.Some(#(
          row.day,
          store.BankUse(
            money_taken: row.money_taken,
            repair_spent: row.repair_spent,
            items_taken: row.items_taken,
          ),
        )),
        today: row.today,
      )
    _ -> panic as "the read of a day's use gives one row"
  }
}

/// What a change that turns on no day's use and no tab reads of the bank.
fn untabbed(money: Int, influence: Int) -> guild_change.BankFacts {
  guild_change.BankFacts(
    money:,
    used: option.None,
    today: 0,
    influence:,
    tabs: [],
    items: [],
    perks: [],
  )
}

/// The money's move: the purse first, which changes only while it holds what the connection
/// says, so a purse that does not leaves every row as it was; then the bank, the day's count of
/// a withdrawal and the line of the log.
fn money_moved(
  connection: pog.Connection,
  login login: Login,
  guild_id guild_id: Int,
  held held: Int,
  after after: Int,
  delta delta: Int,
  own_use own_use: store.BankUse,
) -> Result(store.GuildsAnswer, pog.QueryError) {
  use paid <- result.try(sql.set_currency(
    connection,
    login.actor,
    login.account_id,
    login.session_epoch,
    currency_kind.credits_type,
    held,
    after,
  ))
  use <- bool.guard(paid.rows == [], Ok(store.GuildPurseNotHeld))
  use bank_money <- result.try(move_money(connection, guild_id, delta))
  use own_use <- result.try(case delta < 0 {
    False -> Ok(own_use)
    True -> counted_use(connection, guild_id, login.actor, 0 - delta, 0)
  })
  let kind = case delta < 0 {
    True -> store.TakenOut
    False -> store.PutIn
  }
  use _ <- result.map(logged(
    connection,
    guild_id,
    store.guild_money_log,
    kind,
    login.actor,
    int.absolute_value(delta),
  ))
  store.GuildChanged(store.MoneyMoved(purse: after, bank_money:, own_use:))
}

/// Moves the money in the bank of a guild whose row the transaction holds by `delta`, and gives
/// what is left.
pub fn move_money(
  connection: pog.Connection,
  guild_id: Int,
  delta: Int,
) -> Result(Int, pog.QueryError) {
  use moved <- result.map(sql.move_guild_money(connection, guild_id, delta))
  case moved.rows {
    [row] -> row.bank_money
    _ -> panic as "a locked guild's money moves"
  }
}

/// Adds the credits taken and those spent on repairs to the asker's count of the day, and gives
/// the count.
fn counted_use(
  connection: pog.Connection,
  guild_id: Int,
  actor: Int,
  taken: Int,
  repaired: Int,
) -> Result(store.BankUse, pog.QueryError) {
  use counted <- result.map(sql.add_guild_bank_use(
    connection,
    guild_id,
    actor,
    taken,
    store.no_bank_use.items_taken,
    repaired,
  ))
  case counted.rows {
    [row] -> guild_bank_requests.use_of(row)
    _ -> panic as "an upsert gives the row it wrote"
  }
}

/// A line of the bank's log `log` of money.
fn logged(
  connection: pog.Connection,
  guild_id: Int,
  log: Int,
  kind: store.BankMove,
  actor: Int,
  amount: Int,
) -> Result(pog.Returned(sql.AddGuildBankLogRow), pog.QueryError) {
  sql.add_guild_bank_log(
    connection,
    guild_id,
    log,
    store.bank_move_number(kind),
    actor,
    amount,
    0,
  )
}

/// What of `sum` looted credits goes to the bank of the guild `guild_id` from the character
/// `looter`, whose row the transaction holds: nothing with the tax off, the looter no member,
/// the guild gone or a bank that cannot hold the part. It takes the guild's row lock, so the
/// flag and the money stay as read until the transaction ends.
pub fn tax_due(
  connection: pog.Connection,
  looter: Int,
  guild_id: Int,
  sum: Int,
) -> Result(Int, pog.QueryError) {
  let #(_, part) = guild_change.taxed(sum:)
  use <- bool.guard(part == 0, Ok(0))
  use locked <- result.try(sql.lock_guild(connection, guild_id))
  use own <- result.map(membership(connection, looter, guild_id))
  case locked.rows, own {
    [row], option.Some(_) -> {
      let due =
        guild_change.taxes(flags: row.flags)
        && row.bank_money + part <= guild_change.no_limit
      case due {
        True -> part
        False -> 0
      }
    }
    _, _ -> 0
  }
}

/// How many guilds of the kind the character is in.
fn memberships(
  connection: pog.Connection,
  character: Int,
  kind: guild_kind.Kind,
) -> Result(Int, pog.QueryError) {
  use counted <- result.map(sql.count_guilds_of_character(
    connection,
    character,
    kind.guild_type,
  ))
  case counted.rows {
    [row] -> row.memberships
    _ -> panic as "a count gives one row"
  }
}

/// The character's place in the guild, if it is a member of it.
fn membership(
  connection: pog.Connection,
  character: Int,
  guild_id: Int,
) -> Result(option.Option(guild_change.Membership), pog.QueryError) {
  use found <- result.map(sql.load_guild_membership(
    connection,
    character,
    guild_id,
  ))
  list.first(found.rows)
  |> result.map(fn(row) {
    guild_change.Membership(
      guild: store.GuildId(row.guild_id),
      character: store.character_id(character),
      rank_index: row.rank_index,
      permissions: row.permissions,
    )
  })
  |> option.from_result
}

fn member_named(
  connection: pog.Connection,
  guild_id: Int,
  name: String,
) -> Result(option.Option(guild_change.Membership), pog.QueryError) {
  use found <- result.map(sql.find_guild_member_by_name(
    connection,
    guild_id,
    name,
  ))
  list.first(found.rows)
  |> result.map(fn(row) {
    guild_change.Membership(
      guild: store.GuildId(guild_id),
      character: store.character_id(row.character_id),
      rank_index: row.rank_index,
      permissions: row.permissions,
    )
  })
  |> option.from_result
}

/// The statements of `write`, a failed one of which rolls its transaction back.
fn statements(
  write: fn() -> Result(value, pog.QueryError),
) -> Result(value, RolledBack) {
  write() |> result.map_error(Failed)
}

/// Writes what an allowed change writes, but for the money's move (`money_moved`).
fn written(
  connection: pog.Connection,
  actor: Int,
  write: guild_change.Write,
) -> Result(store.GuildChangeDone, RolledBack) {
  case write {
    guild_change.MoveItem(guild: store.GuildId(guild_id), write:) ->
      guild_bank_requests.written(connection, actor, guild_id, write)
    guild_change.Insert(guild: store.GuildId(guild_id), rank_index:) -> {
      use <- statements
      use _ <- result.try(sql.insert_guild_member(
        connection,
        guild_id,
        actor,
        rank_index,
      ))
      result.map(standing_of(connection, actor, guild_id), store.MemberJoined)
    }
    guild_change.Remove(guild: store.GuildId(guild_id), member:, kicked:) -> {
      use <- statements
      let member = store.character_id_number(member)
      use before <- result.try(standing_of(connection, member, guild_id))
      use _ <- result.map(sql.delete_guild_member(connection, guild_id, member))
      let member_count = before.member_count - 1
      case kicked {
        True -> store.MemberKicked(before.member, member_count:)
        False -> store.MemberLeft(before.member, member_count:)
      }
    }
    guild_change.Delete(guild: store.GuildId(guild_id), money:, items:) -> {
      use <- statements
      use _ <- result.try(guild_bank_requests.mail_the_bank(
        connection,
        guild_id,
        actor,
        money,
        items,
      ))
      use _ <- result.map(sql.delete_guild(connection, guild_id))
      store.Disbanded(mailed: money > 0 || items != [])
    }
    guild_change.MoveMoney(..) ->
      panic as "the money's move is written by money_moved"
    guild_change.UnlockPerk(guild: store.GuildId(guild_id), perk:, cost:) -> {
      use <- statements
      use spent <- result.try(spent_influence(connection, guild_id, cost))
      use _ <- result.map(sql.unlock_guild_perk(connection, guild_id, perk))
      let #(influence, bonus_used) = spent
      store.PerkUnlocked(perk:, influence:, bonus_used:)
    }
    guild_change.ActivatePerk(
      guild: store.GuildId(guild_id),
      perk:,
      cost:,
      lasts_ms:,
    ) -> {
      use <- statements
      use spent <- result.try(spent_influence(connection, guild_id, cost))
      use active <- result.map(sql.activate_guild_perk(
        connection,
        guild_id,
        perk,
        lasts_ms,
      ))
      let #(influence, bonus_used) = spent
      case active.rows {
        [row] ->
          store.PerkActivated(
            perk:,
            active_until_ms: row.active_until_ms,
            influence:,
            bonus_used:,
          )
        _ -> panic as "a perk the guild was read to have is activated"
      }
    }
    guild_change.PayRepair(guild: store.GuildId(guild_id), worn:, cost:) -> {
      use repaired <- result.try(
        statements(fn() {
          sql.repair_guild_paid_items(
            connection,
            actor,
            list.map(worn, fn(item) { item.item_guid }),
            list.map(worn, fn(item) { item.lost }),
          )
        }),
      )
      // An item not as named undoes the whole repair.
      use <- bool.guard(
        list.length(repaired.rows) != list.length(worn),
        Error(unit_of_work.Unchanged),
      )
      use <- statements
      use bank_money <- result.try(move_money(connection, guild_id, 0 - cost))
      use own_use <- result.try(counted_use(
        connection,
        guild_id,
        actor,
        0,
        cost,
      ))
      use _ <- result.map(logged(
        connection,
        guild_id,
        store.guild_repair_log,
        store.TakenOut,
        actor,
        cost,
      ))
      store.RepairPaid(bank_money:, own_use:)
    }
    guild_change.SetGuildFlags(guild: store.GuildId(guild_id), flags:) -> {
      use <- statements
      use _ <- result.map(sql.set_guild_flags(connection, guild_id, flags))
      store.FlagsWritten(flags:)
    }
    guild_change.WriteBanner(guild: store.GuildId(guild_id), banner:, cost:) -> {
      use <- statements
      use spent <- result.try(spent_influence(connection, guild_id, cost))
      use _ <- result.map(sql.set_guild_banner(
        connection,
        guild_id,
        store.banner_numbers(banner),
      ))
      let #(influence, bonus_used) = spent
      store.BannerWritten(banner:, influence:, bonus_used:)
    }
    guild_change.InsertTab(guild: store.GuildId(guild_id), tab:, cost:) -> {
      use <- statements
      use spent <- result.try(spent_influence(connection, guild_id, cost))
      use _ <- result.map(sql.insert_guild_tab(connection, guild_id, tab))
      let #(influence, bonus_used) = spent
      store.TabBought(tab:, influence:, bonus_used:)
    }
    guild_change.SetTabName(guild: store.GuildId(guild_id), tab:, name:) -> {
      use <- statements
      use _ <- result.try(sql.set_guild_tab_name(
        connection,
        guild_id,
        tab,
        name,
      ))
      use rows <- result.map(sql.load_guild_tabs(connection, guild_id))
      store.TabNamed(list.map(rows.rows, fn(row) { row.name }))
    }
    guild_change.SetRankBank(guild: store.GuildId(guild_id), rank:) -> {
      use <- statements
      use _ <- result.try(sql.set_guild_rank_bank(
        connection,
        guild_id,
        rank.rank_index,
        rank.bank.tab_rights,
        rank.bank.money_limit,
        rank.bank.repair_limit,
      ))
      ranks_changed(connection, guild_id)
    }
    guild_change.InsertRank(guild: store.GuildId(guild_id), rank:) -> {
      use <- statements
      use _ <- result.try(insert_ranks(connection, guild_id, [rank]))
      ranks_changed(connection, guild_id)
    }
    guild_change.SetRank(guild: store.GuildId(guild_id), rank:) -> {
      use <- statements
      use _ <- result.try(sql.update_guild_rank(
        connection,
        guild_id,
        rank.rank_index,
        rank.name,
        rank.permissions,
      ))
      ranks_changed(connection, guild_id)
    }
    guild_change.DeleteRank(guild: store.GuildId(guild_id), rank_index:) -> {
      use <- statements
      use _ <- result.try(sql.delete_guild_rank(
        connection,
        guild_id,
        rank_index,
      ))
      ranks_changed(connection, guild_id)
    }
    guild_change.MoveMember(
      guild: store.GuildId(guild_id),
      member:,
      rank_index:,
    ) -> {
      use <- statements
      let member = store.character_id_number(member)
      use _ <- result.try(sql.set_guild_member_rank(
        connection,
        guild_id,
        member,
        rank_index,
      ))
      members_changed(connection, guild_id, named: member, others: [])
    }
    guild_change.PassLead(guild: store.GuildId(guild_id), member:, former:) -> {
      use <- statements
      let member = store.character_id_number(member)
      let former = store.character_id_number(former)
      // The former leader steps down first, since the guild holds one rank 0 at a time. The
      // guild's check for a leader runs at the commit, so a member who is gone undoes both.
      use _ <- result.try(sql.set_guild_member_rank(
        connection,
        guild_id,
        former,
        guild_change.second_rank,
      ))
      use _ <- result.try(sql.set_guild_member_rank(
        connection,
        guild_id,
        member,
        guild_change.leader_rank,
      ))
      members_changed(connection, guild_id, named: member, others: [former])
    }
    guild_change.SetMessage(guild: store.GuildId(guild_id), text:) -> {
      use <- statements
      use _ <- result.map(sql.update_guild_message_of_the_day(
        connection,
        guild_id,
        text,
      ))
      store.MessageWritten(text:)
    }
    guild_change.SetInfoText(guild: store.GuildId(guild_id), text:) -> {
      use <- statements
      use _ <- result.map(sql.update_guild_info_message(
        connection,
        guild_id,
        text,
      ))
      store.InfoWritten(text:)
    }
    guild_change.SetMemberNote(guild: store.GuildId(guild_id), member:, note:) -> {
      use <- statements
      let member = store.character_id_number(member)
      use _ <- result.try(sql.update_guild_member_note(
        connection,
        guild_id,
        member,
        note,
      ))
      members_changed(connection, guild_id, named: member, others: [])
    }
  }
}

/// Takes `cost` of the locked guild's influence, and gives what it holds of influence and has
/// had of today's bonus.
fn spent_influence(
  connection: pog.Connection,
  guild_id: Int,
  cost: Int,
) -> Result(#(Int, Int), pog.QueryError) {
  use spent <- result.map(sql.spend_guild_influence(connection, guild_id, cost))
  case spent.rows {
    [row] -> #(row.influence, row.bonus_used)
    _ -> panic as "a locked guild spends its influence"
  }
}

/// The guild's ranks as the change left them.
fn ranks_changed(
  connection: pog.Connection,
  guild_id: Int,
) -> Result(store.GuildChangeDone, pog.QueryError) {
  use ranks <- result.map(sql.load_guild_ranks(connection, [guild_id]))
  store.RanksChanged(list.map(ranks.rows, rank_of))
}

/// The records of the guild's members as the change left them.
fn members_changed(
  connection: pog.Connection,
  guild_id: Int,
  named named: Int,
  others others: List(Int),
) -> Result(store.GuildChangeDone, pog.QueryError) {
  let record = fn(character) {
    result.map(standing_of(connection, character, guild_id), fn(standing) {
      standing.member
    })
  }
  use named <- result.try(record(named))
  use others <- result.map(list.try_map(others, record))
  store.MembersChanged(named:, others:)
}

/// The standing in the guild of a character that is its member.
fn standing_of(
  connection: pog.Connection,
  character: Int,
  guild_id: Int,
) -> Result(store.GuildStanding, pog.QueryError) {
  use read <- result.map(standings_of(connection, [character]))
  case list.find(read.rows, fn(row) { row.guild_id == guild_id }) {
    Ok(row) -> standing(row, read)
    Error(Nil) -> panic as "a member has a standing"
  }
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

/// Founds a guild or a circle in one transaction: the founder's row lock, then that it is in
/// fewer of the kind than it may be, the debit of a guild's price (set_currency.sql, which
/// changes nothing for another login or another total), the guild, its ranks and the founder
/// as its member of rank 0. A circle has no price, so its founding touches no purse and takes
/// the lock under the founder's login.
fn found_guild(
  pool pool: Pool,
  kind kind: guild_kind.Kind,
  account_id account_id: Int,
  character_id character_id: CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  name name: String,
  ranks ranks: List(store.GuildRank),
  currency_type_id currency_type_id: Int,
  held held_credits: Int,
  cost cost: Int,
  banner banner: GuildStandard,
) -> Result(store.GuildsAnswer, Nil) {
  let character_id = store.character_id_number(character_id)
  let session_epoch = store.session_epoch_number(session_epoch)
  let founding = fn(connection) {
    use _ <- result.try(case kind.holds_things {
      True ->
        failed(sql.lock_character_for_save(connection, character_id, account_id))
        |> result.replace(Nil)
      False -> {
        let login = Login(actor: character_id, account_id:, session_epoch:)
        use current <- result.try(failed(held(connection, login)))
        case current {
          True -> Ok(Nil)
          False -> Error(FounderMoved)
        }
      }
    })
    use counted <- result.try(
      failed(memberships(connection, character_id, kind)),
    )
    use <- bool.guard(counted >= kind.memberships, Error(FounderIsAMember))
    use _ <- result.try(case kind.holds_things {
      True -> {
        use paid <- result.try(
          failed(sql.set_currency(
            connection,
            character_id,
            account_id,
            session_epoch,
            currency_type_id,
            held_credits,
            held_credits - cost,
          )),
        )
        case paid.rows {
          [] -> Error(FounderMoved)
          _ -> Ok(Nil)
        }
      }
      False -> Ok(Nil)
    })
    use made <- result.try(
      failed(sql.insert_guild(
        connection,
        kind.guild_type,
        name,
        store.banner_numbers(banner),
      )),
    )
    let guild_id = case made.rows {
      [sql.InsertGuildRow(guild_id:)] -> guild_id
      _ -> panic as "an insert gives the row it made"
    }
    use _ <- result.try(failed(insert_ranks(connection, guild_id, ranks)))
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
