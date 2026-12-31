//// What the tests of guilds on the real store share: a character that can pay for a guild under
//// its current login, the founding it asks, a second member written straight to the table, the
//// settle, a change asked at its epoch and two requests asked at once.
//// The ranks 0, 1 and 9 are the server's guess; `permission.bits` gives the leader's mask and
//// GameFormula row 764 the cost.

import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type GuildId, type SessionEpoch, ForGuilds,
  GuildId, GuildRank,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import support/character_support
import support/event_wait
import tools/open_wait

pub const master_mask = 0x28003ffc

pub const cost = 100_000

pub const credits = 150_000

pub fn ranks() -> List(store.GuildRank) {
  [
    GuildRank(
      rank_index: 0,
      name: "Guild Master",
      permissions: master_mask,
      bank: guild_change.full_bank,
    ),
    GuildRank(
      rank_index: 1,
      name: "Council",
      permissions: 0x1BC0,
      bank: guild_change.full_bank,
    ),
    GuildRank(
      rank_index: 9,
      name: "Member",
      permissions: 0x800,
      bank: guild_change.no_bank,
    ),
  ]
}

/// A character that can pay for a guild, under its current login.
pub type Founder {
  Founder(
    account: AccountId,
    character: CharacterId,
    number: Int,
    epoch: SessionEpoch,
  )
}

/// Logs the character `number` of the account in and gives it `credits`.
pub fn founder(
  store store: Store,
  account account: AccountId,
  number number: Int,
) -> Founder {
  let character = store.character_id(number)
  let #(epoch, _) =
    account_store_support.login(store:, account:, character_id: character)
  let assert Ok(epoch) = store.session_epoch(epoch)
  let _saved =
    account_store_support.ask(
      store:,
      request: store.Items(store.SetCurrency(
        account_id: account,
        character_id: character,
        session_epoch: epoch,
        currency_type_id: 1,
        held: held_credits(store:, number:),
        after: credits,
      )),
    )
  Founder(account:, character:, number:, epoch:)
}

/// Each row of the query, as its one text column.
pub fn texts(store store: Store, query query: String) -> List(String) {
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query(query)
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(store.pool)
    as { "the rows are read by " <> query }
  rows
}

/// The one number the query gives.
pub fn count(store store: Store, query query: String) -> Int {
  let assert Ok(pog.Returned(rows: [number], ..)) =
    pog.query(query)
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as { "one number is read by " <> query }
  number
}

pub fn held_credits(store store: Store, number number: Int) -> Int {
  count(
    store:,
    query: "select coalesce(sum(amount), 0)::bigint from character_currency where currency_type_id = 1 and character_id = "
      <> int.to_string(number),
  )
}

/// The founding of the guild `name` with `ranks` by a founder that says it holds `held`.
pub fn found(
  founder founder: Founder,
  name name: String,
  held held: Int,
) -> store.Request {
  store.Guilds(store.FoundGuild(
    kind: guild_kind.guild,
    account_id: founder.account,
    character_id: founder.character,
    session_epoch: founder.epoch,
    name:,
    ranks: ranks(),
    currency_type_id: 1,
    held:,
    cost:,
    banner: store.no_banner,
  ))
}

/// The guild the founder founds.
pub fn founded(
  store store: Store,
  founder founder: Founder,
  name name: String,
) -> GuildId {
  founded_with(store:, founder:, name:, banner: store.no_banner)
}

/// The guild the founder founds with this banner.
pub fn founded_with(
  store store: Store,
  founder founder: Founder,
  name name: String,
  banner banner: GuildStandard,
) -> GuildId {
  founded_as(store:, founder:, name:, kind: guild_kind.guild, banner:)
}

/// The circle the founder founds: no cost, no standard (`0x140584490`).
pub fn founded_circle(
  store store: Store,
  founder founder: Founder,
  name name: String,
) -> GuildId {
  founded_as(
    store:,
    founder:,
    name:,
    kind: guild_kind.circle,
    banner: store.no_banner,
  )
}

fn founded_as(
  store store: Store,
  founder founder: Founder,
  name name: String,
  kind kind: guild_kind.Kind,
  banner banner: GuildStandard,
) -> GuildId {
  let assert store.Guilds(store.FoundGuild(..) as founding) =
    found(founder:, name:, held: credits)
  let cost = case kind.holds_things {
    True -> founding.cost
    False -> 0
  }
  let assert ForGuilds(store.GuildFounded(guild_id:)) =
    account_store_support.ask(
      store:,
      request: store.Guilds(store.FoundGuild(..founding, kind:, cost:, banner:)),
    )
    as "it is founded"
  guild_id
}

/// Another character of the account, logged in and able to pay.
pub fn another(
  store store: Store,
  account account: store.AccountId,
  name name: String,
) -> Founder {
  let number =
    character_support.insert(
      pool: store.pool,
      account:,
      name:,
      class_id: 4,
      path: 2,
    )
  founder(store:, account:, number:)
}

/// The character `number` joins the guild at rank 9, as a member of its type.
pub fn joins(
  store store: Store,
  number number: Int,
  guild guild: GuildId,
) -> Nil {
  let GuildId(guild) = guild
  let assert Ok(_) =
    pog.query(
      "insert into guild_member (character_id, guild_type, guild_id, rank_index) select "
      <> int.to_string(number)
      <> ", guild_type, guild_id, 9 from guild where guild_id = "
      <> int.to_string(guild),
    )
    |> pog.execute(store.pool)
    as "the member joins"
  Nil
}

/// A store with an account's two characters, each able to pay.
pub fn two_founders(store store: Store) -> #(Founder, Founder) {
  let #(account, first, second) =
    account_store_support.two_characters(store:, class_id: 4)
  #(
    founder(store:, account:, number: first),
    founder(store:, account:, number: second),
  )
}

/// How many guilds and circles the character is a member of.
pub fn members_of(store store: Store, founder founder: Founder) -> Int {
  count(
    store:,
    query: "select count(*) from guild_member where character_id = "
      <> int.to_string(founder.number),
  )
}

/// The deletion of the character at character select.
pub fn deletion(founder: Founder) -> store.Request {
  store.Select(store.DeleteCharacter(founder.account, founder.character))
}

pub fn delete(store store: Store, founder founder: Founder) -> store.Answer {
  account_store_support.ask(store:, request: deletion(founder))
}

/// Raises the guilds service's writer epoch, and gives it with the standings of `characters`.
pub fn settle(
  store store: Store,
  characters characters: List(CharacterId),
) -> #(Int, List(store.CharacterStanding)) {
  let assert ForGuilds(store.GuildsSettled(epoch:, standings:)) =
    account_store_support.ask(
      store:,
      request: store.Guilds(store.SettleGuilds(characters:)),
    )
    as "the settle is answered"
  #(epoch, standings)
}

/// The change `change` that `founder` asks of the store at the writer's `epoch`.
pub fn change_of(
  founder founder: Founder,
  epoch epoch: Int,
  change change: store.GuildChange,
) -> store.Request {
  store.Guilds(store.ChangeGuild(
    epoch:,
    account_id: founder.account,
    character_id: founder.character,
    session_epoch: founder.epoch,
    change:,
  ))
}

/// What the store answers to the two requests asked at once, in no order.
pub fn both(
  store store: Store,
  first first: store.Request,
  second second: store.Request,
) -> List(store.Answer) {
  let answers = process.new_subject()
  list.each([first, second], fn(request) {
    let assert Ok(_) =
      worker.ask(
        store.name,
        request,
        account_store_support.ask_deadline(),
        fn(answer) { process.send(answers, answer) },
      )
      as "the store started a worker"
  })
  list.map([first, second], fn(_) {
    open_wait.selected(
      selector: process.new_selector() |> process.select(answers),
      what: "an answer of the store",
    )
  })
}

/// What the store answers to `request`, asked while another transaction holds the guild's row:
/// that one makes `writes` and commits only once the request waits for the row.
pub fn asked_during_a_write(
  store store: Store,
  writes writes: List(String),
  request request: store.Request,
) -> store.Answer {
  let held = process.new_subject()
  let _writer =
    process.spawn(fn() {
      let release = process.new_subject()
      let assert Ok(_) =
        pog.transaction(store.pool, fn(connection) {
          let run = fn(statement) {
            let assert Ok(_) = pog.query(statement) |> pog.execute(connection)
              as statement
            Nil
          }
          run("select 1 from guild for update")
          process.send(held, release)
          open_wait.selected(
            selector: process.new_selector() |> process.select(release),
            what: "the test to let the write go on",
          )
          list.each(writes, run)
          Ok(Nil)
        })
    })
  let release =
    open_wait.selected(
      selector: process.new_selector() |> process.select(held),
      what: "the writer to hold the guild's row",
    )
  let answers = process.new_subject()
  let assert Ok(_) =
    worker.ask(
      store.name,
      request,
      account_store_support.ends_in(within_ms: 30_000),
      fn(answer) { process.send(answers, answer) },
    )
    as "the store started a worker"
  event_wait.until("the request to wait for the guild's row", fn() {
    count(
      store:,
      query: "select count(*) from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock' and pid <> pg_backend_pid()",
    )
    > 0
  })
  process.send(release, Nil)
  open_wait.selected(
    selector: process.new_selector() |> process.select(answers),
    what: "the request's answer",
  )
}
