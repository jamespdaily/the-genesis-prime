//// Guilds on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `0x1403e0b60.rule_2`: a guild name is 3 to 25 UTF-16 units, letters and digits with no
////   space first, last or after a space. `0x1403e0b60.rule_4`: a rank name is 1 to 16 units, no
////   space first or last. Rules 14, 15 and 17: the message of the day is 0 to 200 units, a
////   member's note 0 to 32 and the info text 0 to 400, the first and last with line breaks.
////   `shared/text_rule` holds the units every rule refuses.
//// - `permission.bits`: the guild type's permission bits are 0x28003ffc, and bit 0 marks a
////   rank that is not valid.
//// - GameFormula row 764: founding costs 100000 copper.
//// - The contract of the guild requests in `genesis_prime/platform/store/store`, and the
////   tables of migration 0106. The ranks 0, 1 and 9 are the server's guess.

import genesis_prime/platform/store/store.{type CharacterId, ForGuilds}
import genesis_prime/platform/store/worker
import genesis_prime/shared/text_rule
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import platform/store/account_store_support.{type Store}
import platform/store/guild_store_support.{type Founder}
import pog
import support/database_support
import support/event_wait
import tools/open_wait
import tools/owned_test

/// A store with an account's two characters, each able to pay.
fn two_founders(store store: Store) -> #(Founder, Founder) {
  let #(account, first, second) =
    account_store_support.two_characters(store:, class_id: 4)
  #(
    guild_store_support.founder(store:, account:, number: first),
    guild_store_support.founder(store:, account:, number: second),
  )
}

fn settle(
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

pub fn guild_store_create_debits_and_founds_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, _) = two_founders(store:)
  let stale = first
  let current =
    guild_store_support.founder(
      store:,
      account: first.account,
      number: first.number,
    )
  assert account_store_support.ask(
      store:,
      request: guild_store_support.found(
        founder: stale,
        name: "Iron Oak",
        held: guild_store_support.credits,
      ),
    )
    == ForGuilds(store.FounderNotHeld)
    as "a login that is no longer current writes nothing"
  assert account_store_support.ask(
      store:,
      request: guild_store_support.found(
        founder: current,
        name: "Iron Oak",
        held: guild_store_support.credits + 1,
      ),
    )
    == ForGuilds(store.FounderNotHeld)
    as "nor does a total the character does not hold"
  assert guild_store_support.count(store:, query: "select count(*) from guild")
    == 0
  assert guild_store_support.held_credits(store:, number: first.number)
    == guild_store_support.credits

  let guild_id =
    guild_store_support.founded(store:, founder: current, name: "Iron Oak")
  assert guild_store_support.held_credits(store:, number: first.number)
    == guild_store_support.credits - guild_store_support.cost
  let #(_, standings) = settle(store:, characters: [current.character])
  let assert [store.CharacterStanding(standing: Some(standing), ..)] = standings
  assert standing.guild_id == guild_id
    && standing.name == "Iron Oak"
    && standing.message_of_the_day == ""
    && standing.info_message == ""
    && standing.ranks == guild_store_support.ranks()
    && standing.member_count == 1
  assert standing.member.character_id == current.character
    && standing.member.rank_index == 0
    && standing.member.name == "Zed Qu"

  assert account_store_support.ask(
      store:,
      request: guild_store_support.found(
        founder: current,
        name: "Ash Elm",
        held: guild_store_support.credits - guild_store_support.cost,
      ),
    )
    == ForGuilds(store.FounderInGuild)
  assert guild_store_support.count(store:, query: "select count(*) from guild")
    == 1
  assert guild_store_support.held_credits(store:, number: first.number)
    == guild_store_support.credits - guild_store_support.cost
    as "a founder in a guild pays nothing"
  account_store_support.stop(store)
}

pub fn guild_store_two_creates_of_one_name_keep_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 3)
  let #(first, second) = two_founders(store:)
  let answers = process.new_subject()
  list.each([#(first, "Iron Oak"), #(second, "IRON OAK")], fn(row) {
    let #(founder, name) = row
    let assert Ok(_) =
      worker.ask(
        store.name,
        guild_store_support.found(
          founder:,
          name:,
          held: guild_store_support.credits,
        ),
        account_store_support.ask_deadline(),
        fn(answer) { process.send(answers, answer) },
      )
      as "the store started a worker"
  })
  let answered = fn() {
    open_wait.selected(
      selector: process.new_selector() |> process.select(answers),
      what: "a founding's answer",
    )
  }
  let both = [answered(), answered()]
  assert list.count(both, fn(answer) {
      answer == ForGuilds(store.GuildNameHeld)
    })
    == 1
    as "one is refused the name, whatever its case"
  assert guild_store_support.count(store:, query: "select count(*) from guild")
    == 1
  assert guild_store_support.held_credits(store:, number: first.number)
    + guild_store_support.held_credits(store:, number: second.number)
    == guild_store_support.credits
    + guild_store_support.credits
    - guild_store_support.cost
    as "only the founder of the one guild paid"
  account_store_support.stop(store)
}

pub fn guild_store_settle_fences_a_write_with_the_old_epoch_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let #(first, _) = two_founders(store:)
  let _guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let #(epoch, _) = settle(store:, characters: [])
  let #(raised, _) = settle(store:, characters: [])
  assert raised == epoch + 1 as "each settle raises the epoch"

  // A write that holds the writer's row, as one the service asked before the settle does.
  let held = process.new_subject()
  let written = process.new_subject()
  let _writer =
    process.spawn(fn() {
      let release = process.new_subject()
      let assert Ok(_) =
        pog.transaction(store.pool, fn(connection) {
          let assert Ok(_) =
            pog.query("select epoch from service_writer for share")
            |> pog.execute(connection)
          process.send(held, release)
          open_wait.selected(
            selector: process.new_selector() |> process.select(release),
            what: "the test to let the write go on",
          )
          pog.query("update guild set message_of_the_day = 'written'")
          |> pog.execute(connection)
        })
      process.send(written, Nil)
    })
  let release =
    open_wait.selected(
      selector: process.new_selector() |> process.select(held),
      what: "the writer to hold the row",
    )
  let answers = process.new_subject()
  let assert Ok(_) =
    worker.ask(
      store.name,
      store.Guilds(store.SettleGuilds(characters: [first.character])),
      account_store_support.ends_in(within_ms: 30_000),
      fn(answer) { process.send(answers, answer) },
    )
    as "the store started a worker"
  event_wait.until("the settle to wait for the writer's row", fn() {
    guild_store_support.count(
      store:,
      query: "select count(*) from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock' and pid <> pg_backend_pid()",
    )
    > 0
  })
  process.send(release, Nil)
  open_wait.selected(
    selector: process.new_selector() |> process.select(written),
    what: "the write to commit",
  )
  let assert ForGuilds(store.GuildsSettled(standings:, ..)) =
    open_wait.selected(
      selector: process.new_selector() |> process.select(answers),
      what: "the settle's answer",
    )
  let assert [store.CharacterStanding(standing: Some(standing), ..)] = standings
  assert standing.message_of_the_day == "written"
    as "the settle reads what the write it waited for committed"
  account_store_support.stop(store)
}

/// Whether the database takes the statement.
fn takes(store store: Store, statement statement: String) -> Bool {
  pog.query(statement) |> pog.execute(store.pool) |> result.is_ok
}

pub fn guild_store_no_commit_leaves_a_guild_without_a_leader_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, _) = two_founders(store:)
  let _guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  assert !takes(
    store:,
    statement: "delete from guild_member where rank_index = 0",
  )
    as "the leader cannot be removed"
  assert !takes(
    store:,
    statement: "update guild_member set rank_index = 9 where rank_index = 0",
  )
    as "nor moved off its rank"
  assert !takes(
    store:,
    statement: "insert into guild (guild_type, name) values (1, 'Ash Elm')",
  )
    as "a guild with no founder does not commit"
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_member",
    )
    == 1
  assert takes(store:, statement: "delete from guild")
    as "a disband takes the leader with the guild"
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_member",
    )
    == 0
  account_store_support.stop(store)
}

/// What the database's `text_fits` says of the text.
fn database_fits(
  store store: Store,
  text text: String,
  fewest fewest: Int,
  most most: Int,
  breaks breaks: Bool,
) -> Bool {
  let assert Ok(pog.Returned(rows: [fits], ..)) =
    pog.query("select \"character\".text_fits($1, $2, $3, $4)")
    |> pog.parameter(pog.text(text))
    |> pog.parameter(pog.int(fewest))
    |> pog.parameter(pog.int(most))
    |> pog.parameter(pog.bool(breaks))
    |> pog.returning(decode.at([0], decode.bool))
    |> pog.execute(store.pool)
    as "the database answers"
  fits
}

fn of_codepoint(number: Int) -> String {
  let assert Ok(codepoint) = string.utf_codepoint(number)
    as "a codepoint of the test"
  string.from_utf_codepoints([codepoint])
}

pub fn guild_store_checks_refuse_what_the_client_refuses_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, _) = two_founders(store:)

  // The text check agrees with `text_rule.fits` for each unit and length it refuses. A text of
  // the database cannot hold the unit 0.
  let units = [
    0x01, 0x09, 0x0a, 0x0d, 0x1e, 0x1f, 0x20, 0x7e, 0x7f, 0x80, 0x9f, 0xa0, 0xa1,
    0xad, 0xd0a, 0x2028, 0x2029, 0xfdcf, 0xfdd0, 0xfdef, 0xfdf0, 0xfeff, 0xfffd,
    0xfffe, 0xffff, 0x1F600,
  ]
  let texts =
    list.append(list.map(units, fn(unit) { "a" <> of_codepoint(unit) <> "b" }), [
      "",
      string.repeat("a", 32),
      string.repeat("a", 33),
      string.repeat(of_codepoint(0x1F600), 16),
      string.repeat(of_codepoint(0x1F600), 17),
      string.repeat("a", 200),
      string.repeat("a", 201),
      string.repeat("a", 400),
      string.repeat("a", 401),
    ])
  // The bounds of rules 14, 15, 17 and 4.
  let rules = [
    #(0, 200, True),
    #(0, 32, False),
    #(0, 400, True),
    #(1, 16, False),
  ]
  list.each(rules, fn(rule) {
    let #(fewest, most, breaks) = rule
    list.each(texts, fn(text) {
      assert database_fits(store:, text:, fewest:, most:, breaks:)
        == text_rule.fits(
          text:,
          least: fewest,
          most:,
          line_breaks_allowed: breaks,
        )
        as { "the rule and the table agree on " <> string.inspect(text) }
    })
  })

  let refused = fn(name) {
    account_store_support.ask(
      store:,
      request: guild_store_support.found(
        founder: first,
        name:,
        held: guild_store_support.credits,
      ),
    )
    == ForGuilds(store.GuildRefused(constraint: "guild_name_follows_rule_2"))
  }
  list.each(
    ["ab", string.repeat("a", 26), "Iron  Oak", " Iron", "Iron ", "Iron-Oak"],
    fn(name) {
      assert refused(name) as { "rule 2 refuses " <> name }
    },
  )
  assert guild_store_support.held_credits(store:, number: first.number)
    == guild_store_support.credits

  let _guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak 2")
  let rank = fn(column, value) {
    takes(
      store:,
      statement: "update guild_rank set "
        <> column
        <> " = "
        <> value
        <> " where rank_index = 9",
    )
  }
  list.each(
    [
      "''",
      "'" <> string.repeat("a", 17) <> "'",
      "' Member'",
      "'Member '",
      "'Council'",
      "'COUNCIL'",
    ],
    fn(name) {
      assert !rank("name", name) as { "rank name " <> name }
    },
  )
  assert rank("name", "'" <> string.repeat("a", 16) <> "'")
  // Bit 0 and a bit the guild type does not use.
  list.each(["1", "1073741824", "671105021"], fn(bits) {
    assert !rank("permissions", bits) as { "permission bits " <> bits }
  })
  assert rank("permissions", "671105020")

  list.each(
    [
      #("guild", "message_of_the_day", 200),
      #("guild", "info_message", 400),
      #("guild_member", "note", 32),
    ],
    fn(row) {
      let #(table, column, most) = row
      let set = fn(length) {
        takes(
          store:,
          statement: "update "
            <> table
            <> " set "
            <> column
            <> " = '"
            <> string.repeat("a", length)
            <> "'",
        )
      }
      assert set(most) && !set(most + 1) as column
    },
  )
  account_store_support.stop(store)
}

pub fn guild_store_delete_refuses_the_leader_and_removes_a_member_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, second) = two_founders(store:)
  let guild_id =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild: guild_id)
  let delete = fn(founder: Founder) {
    account_store_support.ask(
      store:,
      request: store.Select(store.DeleteCharacter(
        founder.account,
        founder.character,
      )),
    )
  }
  assert delete(first)
    == store.ForSelect(store.Deleted(store.GuildLeaderRefused))
  assert guild_store_support.count(
      store:,
      query: "select count(*) from character",
    )
    == 2
  assert delete(second)
    == store.ForSelect(
      store.Deleted(store.CharacterDeletedFromGuild(guild_id:)),
    )
  assert account_store_support.ask(
      store:,
      request: store.Guilds(store.CountGuildMembers(guild_id)),
    )
    == store.ForGuilds(store.GuildMembersCounted(member_count: 1))
  account_store_support.stop(store)
}

pub fn guild_store_rank_names_only_the_database_finds_alike_are_told_apart_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, _) = two_founders(store:)
  // A Greek capital sigma that ends a word lowers to the final sigma in the index's collation,
  // and to the other sigma a letter at a time.
  let upper = "\u{039F}\u{0394}\u{039F}\u{03A3}"
  let lower = "\u{03BF}\u{03B4}\u{03BF}\u{03C2}"
  assert string.lowercase(upper) != string.lowercase(lower)
    as "the founding check lets the two through"
  let assert store.Guilds(store.FoundGuild(..) as founding) =
    guild_store_support.found(
      founder: first,
      name: "Iron Oak",
      held: guild_store_support.credits,
    )
  let assert [master, council, member] = guild_store_support.ranks()
  let ranks = [
    store.GuildRank(..master, name: upper),
    store.GuildRank(..council, name: lower),
    member,
  ]
  assert account_store_support.ask(
      store:,
      request: store.Guilds(store.FoundGuild(..founding, ranks:)),
    )
    == ForGuilds(store.RankNamesAlike)
  assert guild_store_support.held_credits(store:, number: first.number)
    == guild_store_support.credits
    as "nothing was taken"
  account_store_support.stop(store)
}

pub fn guild_store_delete_reads_the_rank_under_the_guilds_lock_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let #(first, second) = two_founders(store:)
  let guild_id =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild: guild_id)
  // A write that holds the guild's row and passes the leadership to the second member, as a
  // change of ranks does.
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
          run("update guild_member set rank_index = 9 where rank_index = 0")
          run(
            "update guild_member set rank_index = 0 where character_id = "
            <> int.to_string(second.number),
          )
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
      store.Select(store.DeleteCharacter(second.account, second.character)),
      account_store_support.ends_in(within_ms: 30_000),
      fn(answer) { process.send(answers, answer) },
    )
    as "the store started a worker"
  event_wait.until("the delete to wait for the guild's row", fn() {
    guild_store_support.count(
      store:,
      query: "select count(*) from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock' and pid <> pg_backend_pid()",
    )
    > 0
  })
  process.send(release, Nil)
  assert open_wait.selected(
      selector: process.new_selector() |> process.select(answers),
      what: "the delete's answer",
    )
    == store.ForSelect(store.Deleted(store.GuildLeaderRefused))
    as "the member that leads by the time the lock is taken is not deleted"
  account_store_support.stop(store)
}

pub fn guild_store_survives_a_store_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(first, second) = two_founders(store:)
  let guild_id =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  account_store_support.stop(store)

  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(_, standings) =
    settle(store:, characters: [first.character, second.character])
  let assert [
    store.CharacterStanding(standing: Some(standing), ..),
    store.CharacterStanding(standing: None, ..),
  ] = standings
    as "a standing for each character asked, in order"
  assert standing.guild_id == guild_id
    && standing.ranks == guild_store_support.ranks()
  let assert ForGuilds(store.GuildRosterRead(members: [member])) =
    account_store_support.ask(
      store:,
      request: store.Guilds(store.ReadGuildRoster(guild_id)),
    )
  assert member == standing.member
  account_store_support.stop(store)
}
