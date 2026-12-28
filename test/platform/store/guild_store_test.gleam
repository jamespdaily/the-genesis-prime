//// Guilds on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `0x1403e0b60.rule_2`: a guild name is 3 to 25 UTF-16 units, letters and digits with no
////   space first, last or after a space. `0x1403e0b60.rule_4`: a rank name is 1 to 16 units, no
////   space first or last. Rules 14, 15 and 17: the message of the day is 0 to 200 units, a
////   member's note 0 to 32 and the info text 0 to 400, the first and last with line breaks.
////   `data/text_rule` holds the units every rule refuses.
//// - `permission.bits`: the guild type's permission bits are 0x28003ffc, and bit 0 marks a
////   rank that is not valid.
//// - GameFormula row 764: founding costs 100000 copper.
//// - The contract of the guild requests in `genesis_prime/platform/store/store`, and the
////   tables of migration 0106. The ranks 0, 1 and 9 are the server's guess.
//// The day of a bank's use and of the bonus pool is the database's own UTC day, which no test
//// moves: one that counts either would see a second day if UTC midnight passed between its
//// statements.

import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_standard.{
  type GuildStandard, GuildStandard,
}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/text_rule
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/store/store.{ForGuilds, GuildId}
import genesis_prime/platform/store/worker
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
import support/character_support
import support/chat_store_support
import support/database_support
import support/event_wait
import support/guilds_rule_support
import tools/open_wait
import tools/owned_test

/// Another character of the account, logged in and able to pay.
fn another(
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
  guild_store_support.founder(store:, account:, number:)
}

/// Whether the answer says the character `founder` joined, with `member_count` members.
fn joined(
  answer answer: store.Answer,
  founder founder: Founder,
  member_count member_count: Int,
) -> Bool {
  case answer {
    ForGuilds(store.GuildNoted(store.MemberJoined(standing:), _)) ->
      standing.member.character_id == founder.character
      && standing.member.rank_index == 9
      && standing.member_count == member_count
    _ -> False
  }
}

fn members_of(store store: Store, founder founder: Founder) -> Int {
  guild_store_support.count(
    store:,
    query: "select count(*) from guild_member where character_id = "
      <> int.to_string(founder.number),
  )
}

pub fn guild_store_two_joins_at_499_admit_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 3)
  let #(first, second) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let letters = string.to_graphemes("abcdefghijklmnopqrstuvwxyz")
  let names =
    list.flat_map(letters, fn(one) {
      list.map(letters, fn(two) { "Pad " <> one <> two })
    })
  list.each(list.take(names, 498), fn(name) {
    let number =
      character_support.insert(
        pool: store.pool,
        account: first.account,
        name:,
        class_id: 4,
        path: 2,
      )
    guild_store_support.joins(store:, number:, guild:)
  })
  let third = another(store:, account: first.account, name: "Ash Elm")
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let join = fn(founder) {
    guild_store_support.change_of(
      founder:,
      epoch:,
      change: store.Join(guild:, inviter: first.character),
    )
  }

  let answers =
    guild_store_support.both(store:, first: join(second), second: join(third))
  assert list.count(answers, fn(answer) {
      joined(answer:, founder: second, member_count: 500)
      || joined(answer:, founder: third, member_count: 500)
    })
    == 1
  assert list.count(answers, fn(answer) {
      answer
      == ForGuilds(store.GuildChangeRefused(guild_result.CannotInviteGuildFull))
    })
    == 1
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_member",
    )
    == 500
  account_store_support.stop(store)
}

pub fn guild_store_two_guilds_for_one_player_keep_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 3)
  let #(first, second) = guild_store_support.two_founders(store:)
  let oak =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let elm =
    guild_store_support.founded(store:, founder: second, name: "Ash Elm")
  let joiner = another(store:, account: first.account, name: "Bo Fen")
  let founder = another(store:, account: first.account, name: "Cy Gorse")
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let join = fn(who, guild, inviter: Founder) {
    guild_store_support.change_of(
      founder: who,
      epoch:,
      change: store.Join(guild:, inviter: inviter.character),
    )
  }
  let in_one_already =
    ForGuilds(store.GuildChangeRefused(
      guild_result.CharacterCannotJoinMoreGuilds,
    ))

  let joins =
    guild_store_support.both(
      store:,
      first: join(joiner, oak, first),
      second: join(joiner, elm, second),
    )
  assert list.count(joins, joined(answer: _, founder: joiner, member_count: 2))
    == 1
    as "two joins of one player"
  assert list.count(joins, fn(answer) { answer == in_one_already }) == 1
    as "two joins of one player"
  assert members_of(store:, founder: joiner) == 1

  let answers =
    guild_store_support.both(
      store:,
      first: join(founder, oak, first),
      second: guild_store_support.found(
        founder:,
        name: "Red Yew",
        held: guild_store_support.credits,
      ),
    )
  let founded =
    list.any(answers, fn(answer) {
      case answer {
        ForGuilds(store.GuildFounded(..)) -> True
        _ -> False
      }
    })
  let paid = case founded {
    True -> guild_store_support.cost
    False -> 0
  }
  let refusal = case founded {
    True -> in_one_already
    False -> ForGuilds(store.FounderInGuild)
  }
  assert list.contains(answers, refusal) as "a join and a founding"
  assert members_of(store:, founder:) == 1
  assert guild_store_support.held_credits(store:, number: founder.number)
    == guild_store_support.credits - paid
    as "a founding that lost the race debits nothing"
  account_store_support.stop(store)
}

pub fn guild_store_leave_and_kick_answer_the_removed_member_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, second) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let third = another(store:, account: first.account, name: "Ash Elm")
  guild_store_support.joins(store:, number: second.number, guild:)
  guild_store_support.joins(store:, number: third.number, guild:)
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])

  let assert ForGuilds(store.GuildNoted(
    store.MemberKicked(member:, member_count: 2),
    _,
  )) =
    account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: first,
        epoch:,
        change: store.Kick(guild:, name: "aBE cD"),
      ),
    )
    as "the name is matched whatever its case"
  assert member.character_id == second.character && member.name == "Abe Cd"
  assert members_of(store:, founder: second) == 0
  let assert ForGuilds(store.GuildNoted(
    store.MemberLeft(member:, member_count: 1),
    _,
  )) =
    account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: third,
        epoch:,
        change: store.Leave(guild:),
      ),
    )
    as "a member leaves"
  assert member.character_id == third.character && member.rank_index == 9
  assert members_of(store:, founder: third) == 0

  let _later_login =
    account_store_support.login(
      store:,
      account: first.account,
      character_id: third.character,
    )
  assert account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: third,
        epoch:,
        change: store.Leave(guild:),
      ),
    )
    == ForGuilds(store.GuildChangeRefused(guild_result.UnableToProcess))
    as "a login that is no longer current changes nothing"
  account_store_support.stop(store)
}

pub fn guild_store_disband_removes_ranks_and_members_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, second) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild:)
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let disband =
    guild_store_support.change_of(
      founder: first,
      epoch:,
      change: store.Disband(guild:),
    )

  assert account_store_support.ask(store:, request: disband)
    == ForGuilds(store.GuildChanged(store.Disbanded(mailed: False)))
  list.each(["guild", "guild_rank", "guild_member"], fn(table) {
    assert guild_store_support.count(
        store:,
        query: "select count(*) from " <> table,
      )
      == 0
      as table
  })
  assert account_store_support.ask(store:, request: disband)
    == ForGuilds(store.GuildChangeRefused(guild_result.NotInAGuild))
    as "a guild that is gone has no leader"
  account_store_support.stop(store)
}

pub fn guild_store_create_debits_and_founds_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, _) = guild_store_support.two_founders(store:)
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
  let #(_, standings) =
    guild_store_support.settle(store:, characters: [current.character])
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
  let #(first, second) = guild_store_support.two_founders(store:)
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
  let #(first, _) = guild_store_support.two_founders(store:)
  let guild_id =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let #(raised, _) = guild_store_support.settle(store:, characters: [])
  assert raised == epoch + 1 as "each settle raises the epoch"
  assert account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: first,
        epoch:,
        change: store.Disband(guild: guild_id),
      ),
    )
    == ForGuilds(store.StaleWriter)
    as "a change asked before the settle is refused"
  assert guild_store_support.count(store:, query: "select count(*) from guild")
    == 1
    as "and writes nothing"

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
  let #(first, _) = guild_store_support.two_founders(store:)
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
  let #(first, _) = guild_store_support.two_founders(store:)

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
  let #(first, second) = guild_store_support.two_founders(store:)
  let guild_id =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild: guild_id)
  assert delete(store:, founder: first)
    == store.ForSelect(store.Deleted(store.GuildLeaderRefused))
  assert guild_store_support.count(
      store:,
      query: "select count(*) from character",
    )
    == 2
  assert delete(store:, founder: second)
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

/// A Greek capital sigma that ends a word lowers to the final sigma in the index's collation,
/// and to the other sigma a letter at a time.
const upper_sigma_name = "\u{039F}\u{0394}\u{039F}\u{03A3}"

const lower_sigma_name = "\u{03BF}\u{03B4}\u{03BF}\u{03C2}"

pub fn guild_store_rank_names_only_the_database_finds_alike_are_told_apart_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, _) = guild_store_support.two_founders(store:)
  assert string.lowercase(upper_sigma_name)
    != string.lowercase(lower_sigma_name)
    as "the founding check lets the two through"
  let assert store.Guilds(store.FoundGuild(..) as founding) =
    guild_store_support.found(
      founder: first,
      name: "Iron Oak",
      held: guild_store_support.credits,
    )
  let assert [master, council, member] = guild_store_support.ranks()
  let ranks = [
    store.GuildRank(..master, name: upper_sigma_name),
    store.GuildRank(..council, name: lower_sigma_name),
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
  let #(first, second) = guild_store_support.two_founders(store:)
  let guild_id =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild: guild_id)
  // The write passes the leadership to the second member, as a change of ranks does.
  assert guild_store_support.asked_during_a_write(
      store:,
      writes: [
        "update guild_member set rank_index = 9 where rank_index = 0",
        "update guild_member set rank_index = 0 where character_id = "
          <> int.to_string(second.number),
      ],
      request: store.Select(store.DeleteCharacter(
        second.account,
        second.character,
      )),
    )
    == store.ForSelect(store.Deleted(store.GuildLeaderRefused))
    as "the member that leads by the time the lock is taken is not deleted"
  account_store_support.stop(store)
}

pub fn guild_store_survives_a_store_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(first, second) = guild_store_support.two_founders(store:)
  let guild_id =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  account_store_support.stop(store)

  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(_, standings) =
    guild_store_support.settle(store:, characters: [
      first.character,
      second.character,
    ])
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

/// The answer to the change `change` of `founder` at the writer's `epoch`.
fn changed(
  store store: Store,
  founder founder: Founder,
  epoch epoch: Int,
  change change: store.GuildChange,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: guild_store_support.change_of(founder:, epoch:, change:),
  )
}

/// The rank of the member.
fn rank_of(store store: Store, founder founder: Founder) -> Int {
  guild_store_support.count(
    store:,
    query: "select rank_index::bigint from guild_member where character_id = "
      <> int.to_string(founder.number),
  )
}

fn leaders(store store: Store) -> Int {
  guild_store_support.count(
    store:,
    query: "select count(*) from guild_member where rank_index = 0",
  )
}

fn name_of(store store: Store, founder founder: Founder) -> String {
  let assert Ok(pog.Returned(rows: [name], ..)) =
    pog.query(
      "select name from character where character_id = "
      <> int.to_string(founder.number),
    )
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(store.pool)
    as "the character has a name"
  name
}

fn deletion(founder: Founder) -> store.Request {
  store.Select(store.DeleteCharacter(founder.account, founder.character))
}

fn delete(store store: Store, founder founder: Founder) -> store.Answer {
  account_store_support.ask(store:, request: deletion(founder))
}

/// A guild of a leader and two members of rank 9, answered as the leader and one of them.
fn a_guild_of_three(store store: Store) -> #(Founder, Founder) {
  let #(leader, second) = guild_store_support.two_founders(store:)
  let third = another(store:, account: leader.account, name: "Third Member")
  let guild_id =
    guild_store_support.founded(store:, founder: leader, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild: guild_id)
  guild_store_support.joins(store:, number: third.number, guild: guild_id)
  #(leader, second)
}

pub fn guild_store_make_leader_keeps_one_leader_test() -> Nil {
  use <- owned_test.run(60_000)
  let pass = fn(store, leader: Founder, target) {
    let #(epoch, standings) =
      guild_store_support.settle(store:, characters: [leader.character])
    let assert [store.CharacterStanding(standing: Some(standing), ..)] =
      standings
      as "the leader is in the guild"
    guild_store_support.change_of(
      founder: leader,
      epoch:,
      change: store.MakeLeader(
        guild: standing.guild_id,
        name: name_of(store:, founder: target),
        data: 1,
      ),
    )
  }
  let not_ours =
    ForGuilds(store.GuildChangeRefused(guild_result.CharacterNotInYourGuild))

  // The two swap ranks in one transaction.
  let store = account_store_support.start_store(pool_size: 4)
  let #(leader, second) = a_guild_of_three(store:)
  let request = pass(store, leader, second)
  let assert ForGuilds(store.GuildNoted(store.MembersChanged(new, [former]), _)) =
    account_store_support.ask(store:, request:)
    as "the new leader's record and the former's"
  assert #(new.character_id, new.rank_index) == #(second.character, 0)
  assert #(former.character_id, former.rank_index) == #(leader.character, 1)
  assert leaders(store:) == 1
  account_store_support.stop(store)

  // Delete first: the target is gone, so nothing is written.
  let store = account_store_support.start_store(pool_size: 4)
  let #(leader, second) = a_guild_of_three(store:)
  let name = name_of(store:, founder: second)
  let assert [store.CharacterStanding(standing: Some(standing), ..)] =
    guild_store_support.settle(store:, characters: [leader.character]).1
  let assert store.ForSelect(store.Deleted(store.CharacterDeletedFromGuild(..))) =
    delete(store:, founder: second)
    as "the member is deleted"
  let #(epoch, _) =
    guild_store_support.settle(store:, characters: [leader.character])
  assert changed(
      store:,
      founder: leader,
      epoch:,
      change: store.MakeLeader(guild: standing.guild_id, name:, data: 1),
    )
    == not_ours
  assert rank_of(store:, founder: leader) == 0 && leaders(store:) == 1
  account_store_support.stop(store)

  // Transfer first: the delete of the new leader is refused.
  let store = account_store_support.start_store(pool_size: 4)
  let #(leader, second) = a_guild_of_three(store:)
  let request = pass(store, leader, second)
  let assert ForGuilds(store.GuildNoted(..)) =
    account_store_support.ask(store:, request:)
  assert delete(store:, founder: second)
    == store.ForSelect(store.Deleted(store.GuildLeaderRefused))
  assert rank_of(store:, founder: second) == 0 && leaders(store:) == 1
  account_store_support.stop(store)

  // Both at once: whichever takes the guild's lock first, one member leads.
  let store = account_store_support.start_store(pool_size: 4)
  let #(leader, second) = a_guild_of_three(store:)
  let request = pass(store, leader, second)
  let answers =
    guild_store_support.both(store:, first: request, second: deletion(second))
  assert list.contains(answers, not_ours)
    || list.contains(
      answers,
      store.ForSelect(store.Deleted(store.GuildLeaderRefused)),
    )
    as "one of the two is refused"
  assert leaders(store:) == 1
  account_store_support.stop(store)
}

pub fn guild_store_ranks_and_texts_survive_a_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(leader, second) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: leader, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild:)
  let #(epoch, _) =
    guild_store_support.settle(store:, characters: [leader.character])
  let name = name_of(store:, founder: second)
  let by = fn(founder, change) { changed(store:, founder:, epoch:, change:) }
  let ranks_of = fn(answer) {
    let assert ForGuilds(store.GuildChanged(store.RanksChanged(ranks:))) =
      answer
      as "the guild's ranks after the change"
    list.map(ranks, fn(rank) { #(rank.rank_index, rank.name, rank.permissions) })
  }
  let moved = fn(answer) {
    let assert ForGuilds(store.GuildNoted(store.MembersChanged(member, []), _)) =
      answer
      as "the moved member's record"
    #(member.character_id, member.rank_index, member.note)
  }
  let _added =
    ranks_of(by(leader, store.AddRank(guild:, rank_index: 2, name: "Scout")))
  let _temporary =
    ranks_of(by(leader, store.AddRank(guild:, rank_index: 3, name: "Temp")))
  let _removed = ranks_of(by(leader, store.RemoveRank(guild:, rank_index: 3)))
  let _modified =
    ranks_of(by(leader, store.ModifyRank(guild:, rank_index: 2, word: 0x901)))
  let ranks =
    ranks_of(by(
      leader,
      store.RenameRank(guild:, rank_index: 9, name: "Recruit"),
    ))
  assert ranks
    == [
      #(0, "Guild Master", guild_store_support.master_mask),
      #(1, "Council", 0x1bc0),
      #(2, "Scout", 0x900),
      #(9, "Recruit", 0x800),
    ]
  // Two names the founding check lets through and the database's index finds alike.
  let _named =
    ranks_of(by(
      leader,
      store.RenameRank(guild:, rank_index: 1, name: upper_sigma_name),
    ))
  assert by(
      leader,
      store.AddRank(guild:, rank_index: 4, name: lower_sigma_name),
    )
    == ForGuilds(store.GuildChangeRefused(guild_result.DuplicateRankName))
  assert by(
      leader,
      store.RenameRank(guild:, rank_index: 2, name: lower_sigma_name),
    )
    == ForGuilds(store.GuildChangeRefused(guild_result.DuplicateRankName))
  assert moved(by(leader, store.Promote(guild:, name:)))
    == #(second.character, 2, "")
  assert moved(by(leader, store.Demote(guild:, name:)))
    == #(second.character, 9, "")
  assert moved(by(leader, store.Promote(guild:, name:)))
    == #(second.character, 2, "")
  let assert ForGuilds(store.GuildChanged(store.MembersChanged(noted, []))) =
    by(second, store.SetNote(guild:, note: "Tank"))
    as "a note writes no news line"
  assert #(noted.character_id, noted.rank_index, noted.note)
    == #(second.character, 2, "Tank")
  let assert ForGuilds(store.GuildNoted(store.MessageWritten("Raid\nat 8"), _)) =
    by(leader, store.SetMessageOfTheDay(guild:, text: "Raid\nat 8"))
  assert by(leader, store.SetInfo(guild:, text: "Be kind."))
    == ForGuilds(store.GuildChanged(store.InfoWritten("Be kind.")))
  list.each(
    [store.TabRights(8), store.MoneyLimit(1000), store.RepairLimit(50)],
    fn(value) {
      let _ranks =
        ranks_of(by(leader, store.SetRankBank(guild:, rank_index: 2, value:)))
    },
  )
  let _deposited =
    by(leader, move(store:, founder: leader, guild:, amount: -500))
  let _withdrawn = by(second, move(store:, founder: second, guild:, amount: 40))
  account_store_support.stop(store)

  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(_, standings) =
    guild_store_support.settle(store:, characters: [
      leader.character,
      second.character,
    ])
  let assert [
    store.CharacterStanding(standing: Some(first), ..),
    store.CharacterStanding(standing: Some(other), ..),
  ] = standings
    as "both are members still"
  assert first.message_of_the_day == "Raid\nat 8"
  assert first.info_message == "Be kind."
  assert list.map(first.ranks, fn(rank) { #(rank.rank_index, rank.name) })
    == [
      #(0, "Guild Master"),
      #(1, upper_sigma_name),
      #(2, "Scout"),
      #(9, "Recruit"),
    ]
  assert #(first.member.rank_index, other.member.rank_index, other.member.note)
    == #(0, 2, "Tank")
  assert list.map(first.ranks, fn(rank) { #(rank.rank_index, rank.bank) })
    == [
      #(0, guild_change.full_bank),
      #(1, guild_change.full_bank),
      #(2, store.RankBank(tab_rights: 8, money_limit: 1000, repair_limit: 50)),
      #(9, guild_change.no_bank),
    ]
  assert #(first.bank_money, other.bank_money) == #(460, 460)
  assert first.bank_use == store.no_bank_use
  assert other.bank_use == store.BankUse(..store.no_bank_use, money_taken: 40)
  account_store_support.stop(store)
}

// ---- the bank ----

const most = 0x7FFFFFFFFFFFFFFF

/// The move of `amount` that `founder` asks, as the client writes it: below 0 puts money in,
/// above 0 takes it out. It says the purse holds what it does.
fn move(
  store store: Store,
  founder founder: Founder,
  guild guild: store.GuildId,
  amount amount: Int,
) -> store.GuildChange {
  store.MoveMoney(
    guild:,
    amount:,
    held: guild_store_support.held_credits(store:, number: founder.number),
    cap: most,
  )
}

/// A guild of a leader, at rank 0, and a member at rank 9, on a store of `pool_size`
/// connections, with each one's credits after the founding: 50,000 and 150,000.
fn a_bank(
  pool_size pool_size: Int,
) -> #(Store, Founder, Founder, store.GuildId, Int) {
  let store = account_store_support.start_store(pool_size:)
  let #(leader, member) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: leader, name: "Iron Oak")
  guild_store_support.joins(store:, number: member.number, guild:)
  let #(epoch, _) =
    guild_store_support.settle(store:, characters: [leader.character])
  #(store, leader, member, guild, epoch)
}

/// The lowest rank takes `limit` a day.
fn limit_members(
  store store: Store,
  leader leader: Founder,
  guild guild: store.GuildId,
  epoch epoch: Int,
  limit limit: Int,
) -> Nil {
  let assert ForGuilds(store.GuildChanged(store.RanksChanged(..))) =
    changed(
      store:,
      founder: leader,
      epoch:,
      change: store.SetRankBank(
        guild:,
        rank_index: 9,
        value: store.MoneyLimit(limit),
      ),
    )
    as "the limit is set"
  Nil
}

/// The answer to a move, at the writer's `epoch`.
fn moves(
  store store: Store,
  founder founder: Founder,
  guild guild: store.GuildId,
  epoch epoch: Int,
  amount amount: Int,
) -> store.Answer {
  let change = move(store:, founder:, guild:, amount:)
  changed(store:, founder:, epoch:, change:)
}

fn moved(purse: Int, bank_money: Int, taken: Int) -> store.Answer {
  ForGuilds(
    store.GuildChanged(store.MoneyMoved(
      purse:,
      bank_money:,
      own_use: store.BankUse(..store.no_bank_use, money_taken: taken),
    )),
  )
}

/// Every row a move writes: the banks, the purses, the day's use and the logs.
fn bank_tables(store store: Store) -> List(List(String)) {
  list.map(
    [
      "select concat_ws(' ', guild_id, bank_money) from guild order by 1",
      "select concat_ws(' ', character_id, amount) from character_currency where currency_type_id = 1 order by character_id",
      "select concat_ws(' ', character_id, day = (now() at time zone 'utc')::date, money_taken, repair_spent) from guild_bank_use order by character_id",
      "select concat_ws(' ', log, kind, character_id, item2_id, amount) from guild_bank_log order by entry_id",
    ],
    guild_store_support.texts(store, _),
  )
}

fn purse(founder: Founder, amount: Int) -> String {
  int.to_string(founder.number) <> " " <> int.to_string(amount)
}

/// The credits of the purses and of every bank.
fn all_money(store store: Store) -> Int {
  guild_store_support.count(
    store:,
    query: "select (coalesce((select sum(amount) from character_currency where currency_type_id = 1), 0) + coalesce((select sum(bank_money) from guild), 0))::bigint",
  )
}

pub fn guild_store_money_moves_purse_bank_use_and_log_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, leader, member, guild, epoch) = a_bank(pool_size: 2)
  limit_members(store:, leader:, guild:, epoch:, limit: 1000)
  assert moves(store:, founder: member, guild:, epoch:, amount: -700)
    == moved(149_300, 700, 0)
  assert moves(store:, founder: member, guild:, epoch:, amount: 200)
    == moved(149_500, 500, 200)
  let GuildId(number) = guild
  let expected = [
    [int.to_string(number) <> " 500"],
    [purse(leader, 50_000), purse(member, 149_500)],
    [int.to_string(member.number) <> " t 200 0"],
    [
      "10 0 " <> int.to_string(member.number) <> " 0 700",
      "10 1 " <> int.to_string(member.number) <> " 0 200",
    ],
  ]
  assert bank_tables(store:) == expected
  list.each([-100, 100], fn(amount) {
    let stale = store.MoveMoney(guild:, amount:, held: 1000, cap: most)
    assert changed(store:, founder: member, epoch:, change: stale)
      == ForGuilds(store.GuildPurseNotHeld)
      as "a purse that is not what the connection holds"
    assert bank_tables(store:) == expected
  })
  account_store_support.stop(store)
}

pub fn guild_store_two_withdrawals_of_the_last_money_pass_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, leader, member, guild, epoch) = a_bank(pool_size: 4)
  limit_members(store:, leader:, guild:, epoch:, limit: most)
  let assert ForGuilds(store.GuildChanged(..)) =
    moves(store:, founder: leader, guild:, epoch:, amount: -100)
  let total = all_money(store:)
  let take = fn(founder) {
    guild_store_support.change_of(
      founder:,
      epoch:,
      change: move(store:, founder:, guild:, amount: 100),
    )
  }
  let answers =
    guild_store_support.both(store:, first: take(leader), second: take(member))
  assert list.count(answers, fn(answer) {
      case answer {
        ForGuilds(store.GuildChanged(store.MoneyMoved(bank_money: 0, ..))) ->
          True
        _ -> False
      }
    })
    == 1
    as "one takes the money"
  assert list.contains(
    answers,
    ForGuilds(store.GuildChangeRefused(guild_result.InsufficientMoneyInGuild)),
  )
    as "the other finds none"
  assert all_money(store:) == total
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_bank_log where kind = 1",
    )
    == 1
  account_store_support.stop(store)
}

pub fn guild_store_kick_and_withdrawal_hold_in_both_orders_test() -> Nil {
  use <- owned_test.run(60_000)
  let setup = fn(pool_size) {
    let #(store, leader, member, guild, epoch) = a_bank(pool_size:)
    limit_members(store:, leader:, guild:, epoch:, limit: most)
    let assert ForGuilds(store.GuildChanged(..)) =
      moves(store:, founder: leader, guild:, epoch:, amount: -300)
    let name = name_of(store:, founder: member)
    #(store, leader, member, guild, epoch, store.Kick(guild:, name:))
  }
  let kicked = fn(answer) {
    case answer {
      ForGuilds(store.GuildNoted(store.MemberKicked(..), _)) -> True
      _ -> False
    }
  }
  let gone = ForGuilds(store.GuildChangeRefused(guild_result.NotInAGuild))

  // The withdrawal first: both stand.
  let #(store, leader, member, guild, epoch, kick) = setup(2)
  assert moves(store:, founder: member, guild:, epoch:, amount: 100)
    == moved(150_100, 200, 100)
  assert kicked(changed(store:, founder: leader, epoch:, change: kick))
  assert guild_store_support.held_credits(store:, number: member.number)
    == 150_100
  account_store_support.stop(store)

  // The kick first: the withdrawal is refused and changes nothing.
  let #(store, leader, member, guild, epoch, kick) = setup(2)
  assert kicked(changed(store:, founder: leader, epoch:, change: kick))
  let before = bank_tables(store:)
  assert moves(store:, founder: member, guild:, epoch:, amount: 100) == gone
  assert bank_tables(store:) == before
  account_store_support.stop(store)

  // Both at once: the money is where the answer says it is.
  let #(store, leader, member, guild, epoch, kick) = setup(4)
  let total = all_money(store:)
  let take =
    guild_store_support.change_of(
      founder: member,
      epoch:,
      change: move(store:, founder: member, guild:, amount: 100),
    )
  let answers =
    guild_store_support.both(
      store:,
      first: guild_store_support.change_of(
        founder: leader,
        epoch:,
        change: kick,
      ),
      second: take,
    )
  assert list.any(answers, kicked)
  let took = !list.contains(answers, gone)
  assert guild_store_support.held_credits(store:, number: member.number)
    == case took {
      True -> 150_100
      False -> 150_000
    }
  assert all_money(store:) == total
  account_store_support.stop(store)
}

pub fn guild_store_disband_mails_the_banks_money_to_the_leader_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, leader, member, guild, epoch) = a_bank(pool_size: 2)
  let assert ForGuilds(store.GuildChanged(..)) =
    moves(store:, founder: member, guild:, epoch:, amount: -700)
  let mails =
    "select concat_ws(' ', recipient_id, kind, gift_credits, cod_credits, subject = '', sender_id is null, returnable, deliver_at <= now()) from character_mail order by mail_id"
  let money = fn() {
    all_money(store:)
    + guild_store_support.count(
      store:,
      query: "select coalesce(sum(gift_credits), 0)::bigint from character_mail",
    )
  }
  let total = money()
  assert changed(store:, founder: leader, epoch:, change: store.Disband(guild:))
    == ForGuilds(store.GuildChanged(store.Disbanded(mailed: True)))
  let sent = [int.to_string(leader.number) <> " 13 700 0 t t f t"]
  assert guild_store_support.texts(store:, query: mails) == sent
  assert money() == total
  assert guild_store_support.count(store:, query: "select count(*) from guild")
    == 0

  // A guild whose bank holds nothing sends nothing.
  let third = another(store:, account: leader.account, name: "Third Member")
  let empty =
    guild_store_support.founded(store:, founder: third, name: "Ash Elm")
  let total = money()
  assert changed(
      store:,
      founder: third,
      epoch:,
      change: store.Disband(guild: empty),
    )
    == ForGuilds(store.GuildChanged(store.Disbanded(mailed: False)))
  assert guild_store_support.texts(store:, query: mails) == sent
  assert money() == total
  account_store_support.stop(store)
}

fn log_of(
  store store: Store,
  guild guild: store.GuildId,
) -> List(store.BankLogEntry) {
  let assert ForGuilds(store.GuildBankLogRead(entries:)) =
    account_store_support.ask(
      store:,
      request: store.Guilds(store.ReadGuildBankLog(guild_id: guild, log: 10)),
    )
    as "the log is read"
  entries
}

pub fn guild_store_log_keeps_the_newest_200_lines_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, leader, member, guild, epoch) = a_bank(pool_size: 2)
  let GuildId(number) = guild
  let lines = fn(log: Int, count: Int) {
    let assert Ok(_) =
      pog.query(
        "insert into guild_bank_log (guild_id, log, kind, character_id, amount) select "
        <> int.to_string(number)
        <> ", "
        <> int.to_string(log)
        <> ", 0, "
        <> int.to_string(leader.number)
        <> ", line from generate_series(1, "
        <> int.to_string(count)
        <> ") line",
      )
      |> pog.execute(store.pool)
      as "the lines are written"
  }
  let _tab = lines(0, 1)
  let _money = lines(10, 200)
  let assert ForGuilds(store.GuildChanged(..)) =
    moves(store:, founder: member, guild:, epoch:, amount: -5000)
  assert guild_store_support.texts(
      store:,
      query: "select concat_ws(' ', log, count(*), min(amount), max(amount)) from guild_bank_log group by log order by log",
    )
    == ["0 1 1 1", "10 200 2 5000"]
    as "201 lines keep the newest 200, and the tab's log is untouched"
  let entries = log_of(store:, guild:)
  assert list.length(entries) == 200
  let assert [newest, next, ..] = entries
  assert #(newest.kind, newest.character_id, newest.amount)
    == #(store.PutIn, member.character, 5000)
    as "the newest first"
  assert #(next.character_id, next.amount) == #(leader.character, 200)
  assert newest.entry_id > next.entry_id && newest.at_ms > 1_700_000_000_000

  let assert store.ForSelect(store.Deleted(store.CharacterDeletedFromGuild(..))) =
    delete(store:, founder: member)
    as "the member is deleted"
  let entries = log_of(store:, guild:)
  assert list.length(entries) == 199
  assert list.all(entries, fn(entry) { entry.character_id == leader.character })
    as "a deleted character's line is not read"
  account_store_support.stop(store)
}

pub fn guild_store_rejoin_keeps_the_days_use_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, leader, member, guild, epoch) = a_bank(pool_size: 2)
  limit_members(store:, leader:, guild:, epoch:, limit: 100)
  let assert ForGuilds(store.GuildChanged(..)) =
    moves(store:, founder: leader, guild:, epoch:, amount: -300)
  assert moves(store:, founder: member, guild:, epoch:, amount: 100)
    == moved(150_100, 200, 100)
  let assert ForGuilds(store.GuildNoted(store.MemberKicked(..), _)) =
    changed(
      store:,
      founder: leader,
      epoch:,
      change: store.Kick(guild:, name: name_of(store:, founder: member)),
    )
  guild_store_support.joins(store:, number: member.number, guild:)
  assert moves(store:, founder: member, guild:, epoch:, amount: 1)
    == ForGuilds(store.GuildChangeRefused(
      guild_result.ExceededMoneyWithdrawLimitToday,
    ))
  let assert [store.CharacterStanding(standing: Some(standing), ..)] =
    guild_store_support.settle(store:, characters: [member.character]).1
  assert standing.bank_use
    == store.BankUse(..store.no_bank_use, money_taken: 100)
  account_store_support.stop(store)
}

// ---- the guild's banner ----

/// A banner of the parts `background`, `foreground` and `scan` (GuildStandardPart types 3, 4
/// and 5), each with the colours 2, 3 and 4.
fn banner_of_parts(
  background background: Int,
  foreground foreground: Int,
  scan scan: Int,
) -> GuildStandard {
  let part = fn(part_id) {
    GuildStandardPart(part_id:, color_1: 2, color_2: 3, color_3: 4)
  }
  GuildStandard(
    background_icon: part(background),
    foreground_icon: part(foreground),
    scan_lines: part(scan),
  )
}

/// The founding of "Iron Oak" with this banner.
fn founded_with(
  store store: Store,
  founder founder: Founder,
  banner banner: GuildStandard,
) -> store.GuildId {
  let assert store.Guilds(store.FoundGuild(..) as founding) =
    guild_store_support.found(
      founder:,
      name: "Iron Oak",
      held: guild_store_support.credits,
    )
  let assert ForGuilds(store.GuildFounded(guild_id:)) =
    account_store_support.ask(
      store:,
      request: store.Guilds(store.FoundGuild(..founding, banner:)),
    )
    as "the guild is founded"
  guild_id
}

/// The writer's epoch, and the banner and influence of the founder's standing.
fn banner_held(
  store store: Store,
  founder founder: Founder,
) -> #(Int, GuildStandard, Int) {
  let assert #(epoch, [store.CharacterStanding(standing: Some(standing), ..)]) =
    guild_store_support.settle(store:, characters: [founder.character])
  #(epoch, standing.banner, standing.influence)
}

pub fn guild_store_founding_keeps_the_designed_banner_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(leader, _) = guild_store_support.two_founders(store:)
  let banner = banner_of_parts(background: 4, foreground: 5, scan: 6)
  founded_with(store:, founder: leader, banner:)
  let #(_, held, _) = banner_held(store:, founder: leader)
  assert held == banner as "the standing has the banner the founder designed"
  account_store_support.stop(store)

  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(_, held, _) = banner_held(store:, founder: leader)
  assert held == banner as "after a restart"
  account_store_support.stop(store)
}

pub fn guild_store_banner_change_pays_and_writes_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 4)
  let #(leader, member) = guild_store_support.two_founders(store:)
  let first = banner_of_parts(background: 4, foreground: 5, scan: 6)
  let guild = founded_with(store:, founder: leader, banner: first)
  guild_store_support.joins(store:, number: member.number, guild:)
  chat_store_support.run(store:, sql: "update guild set influence = 250")
  chat_store_support.run(
    store:,
    sql: "update guild_rank set permissions = permissions | 1024 where rank_index = 9",
  )
  let #(epoch, _, _) = banner_held(store:, founder: leader)
  let change = fn(founder, banner) {
    guild_store_support.change_of(
      founder:,
      epoch:,
      change: store.SetBanner(guild:, banner:, cost: 100),
    )
  }

  // Two members change it at once: both pay, and the later one stands.
  let second = banner_of_parts(background: 4, foreground: 100, scan: 6)
  let third = banner_of_parts(background: 4, foreground: 5, scan: 167)
  let answers =
    guild_store_support.both(
      store:,
      first: change(leader, second),
      second: change(member, third),
    )
  let written = fn(banner, influence) {
    ForGuilds(
      store.GuildChanged(store.BannerWritten(banner:, influence:, bonus_used: 0)),
    )
  }
  assert list.contains(answers, written(second, 150))
    || list.contains(answers, written(second, 50))
    as "one change is written"
  assert list.contains(answers, written(third, 150))
    || list.contains(answers, written(third, 50))
    as "and the other"
  let #(_, held, influence) = banner_held(store:, founder: leader)
  assert influence == 50 as "both paid"
  assert held == second || held == third as "one of the two stands"

  // Too little influence at the commit: 82, and the banner stays.
  let #(epoch, _, _) = banner_held(store:, founder: leader)
  assert account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: leader,
        epoch:,
        change: store.SetBanner(guild:, banner: first, cost: 100),
      ),
    )
    == ForGuilds(store.GuildChangeRefused(guild_result.InsufficientInfluence))
    as "50 is too little"
  account_store_support.stop(store)

  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(_, after, influence) = banner_held(store:, founder: leader)
  assert #(after, influence) == #(held, 50) as "after a restart"
  account_store_support.stop(store)
}

// ---- influence and the bank's tabs ----

/// The answer to the batch of `experience` for each guild at the writer's `epoch`.
fn added(
  store store: Store,
  epoch epoch: Int,
  experience experience: List(#(store.GuildId, Int)),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: store.Guilds(store.AddGuildInfluence(
      epoch:,
      experience:,
      taxed: [],
      limits: guilds_rule_support.influence,
    )),
  )
}

fn held_influence(store store: Store) -> List(String) {
  guild_store_support.texts(
    store:,
    query: "select concat_ws(' ', guild_id, influence) from guild",
  )
}

fn tab_rows(store store: Store) -> List(String) {
  guild_store_support.texts(
    store:,
    query: "select concat_ws(' ', guild_id, tab, name) from guild_bank_tab order by 1",
  )
}

pub fn guild_store_two_buyers_of_one_tab_pay_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, leader, member, guild, epoch) = a_bank(pool_size: 4)
  let GuildId(number) = guild
  chat_store_support.run(store:, sql: "update guild set influence = 100000")
  chat_store_support.run(
    store:,
    sql: "update guild_rank set permissions = permissions | 16 where rank_index = 9",
  )
  let buy = fn(founder, tab, cost) {
    guild_store_support.change_of(
      founder:,
      epoch:,
      change: store.BuyTab(guild:, tab:, cost:),
    )
  }
  let answers =
    guild_store_support.both(
      store:,
      first: buy(leader, 0, 100_000),
      second: buy(member, 0, 100_000),
    )
  assert list.any(answers, fn(answer) {
    case answer {
      ForGuilds(store.GuildNoted(done, _)) ->
        done == store.TabBought(tab: 0, influence: 0, bonus_used: 0)
      _ -> False
    }
  })
    as "one buys the tab"
  assert list.contains(
    answers,
    ForGuilds(store.GuildChangeRefused(guild_result.PerkIsAlreadyUnlocked)),
  )
    as "the other finds it bought"
  assert account_store_support.ask(store:, request: buy(member, 1, 250_000))
    == ForGuilds(store.GuildChangeRefused(guild_result.InsufficientInfluence))
    as "the next tab has too little left"
  assert held_influence(store:) == [int.to_string(number) <> " 0"]
  assert tab_rows(store:) == [int.to_string(number) <> " 0 "]
  account_store_support.stop(store)
}

pub fn guild_store_influence_tabs_and_names_survive_a_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(leader, _) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: leader, name: "Iron Oak")
  let #(epoch, _) =
    guild_store_support.settle(store:, characters: [leader.character])
  assert added(store:, epoch:, experience: [#(guild, 3_000_000)])
    == ForGuilds(
      store.GuildInfluenceAdded(
        [
          store.GuildInfluence(
            guild_id: guild,
            influence: 500_000,
            bonus_used: 200_000,
          ),
        ],
        [],
      ),
    )
    as "a tenth of the experience and the whole pool"
  let assert ForGuilds(store.GuildNoted(
    store.TabBought(tab: 0, influence: 400_000, bonus_used: 200_000),
    _,
  )) =
    changed(
      store:,
      founder: leader,
      epoch:,
      change: store.BuyTab(guild:, tab: 0, cost: 100_000),
    )
  assert changed(
      store:,
      founder: leader,
      epoch:,
      change: store.NameTab(guild:, tab: 0, name: "Herbs"),
    )
    == ForGuilds(store.GuildChanged(store.TabNamed(["Herbs"])))
  account_store_support.stop(store)

  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let assert #(_, [store.CharacterStanding(standing: Some(standing), ..)]) =
    guild_store_support.settle(store:, characters: [leader.character])
  assert #(standing.influence, standing.bonus_used, standing.bank_tabs)
    == #(400_000, 200_000, ["Herbs"])
  account_store_support.stop(store)
}

pub fn guild_store_a_new_day_opens_a_full_bonus_pool_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, second) = guild_store_support.two_founders(store:)
  let one =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let two =
    guild_store_support.founded(store:, founder: second, name: "Iron Elm")
  let #(epoch, _) =
    guild_store_support.settle(store:, characters: [first.character])
  let held = fn(guild, influence, bonus_used) {
    store.GuildInfluence(guild_id: guild, influence:, bonus_used:)
  }
  let batch = fn(experience, guilds) {
    assert added(store:, epoch:, experience:)
      == ForGuilds(store.GuildInfluenceAdded(guilds, []))
  }
  batch([#(one, 2_000_000)], [held(one, 400_000, 200_000)])
  batch([#(one, 1000)], [held(one, 400_100, 200_000)])
  chat_store_support.run(
    store:,
    sql: "update guild set bonus_day = bonus_day - 1",
  )

  let assert #(epoch_read, [store.CharacterStanding(standing: Some(seen), ..)]) =
    guild_store_support.settle(store:, characters: [first.character])
  assert #(seen.influence, seen.bonus_used) == #(400_100, 0)
    as "a standing read on a new day has the whole pool"

  let gone = GuildId(999_999)
  assert added(store:, epoch: epoch_read, experience: [
      #(two, 2000),
      #(gone, 1000),
      #(one, 1000),
    ])
    == ForGuilds(
      store.GuildInfluenceAdded(
        [held(one, 400_300, 100), held(two, 400, 200)],
        [],
      ),
    )
    as "a batch opens a full pool, and a guild that is gone has no entry"
  account_store_support.stop(store)
}
