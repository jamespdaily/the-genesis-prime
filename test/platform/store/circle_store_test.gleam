//// Circles on the real store, guild type 2 beside the guild's 1: what a player may be in,
//// what a deletion and a looted tax read.

import genesis_prime/data/message/guild_result
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/store/store.{type GuildId, ForGuilds, GuildId}
import gleam/int
import gleam/list
import platform/store/account_store_support.{type Store}
import platform/store/guild_store_support.{type Founder}
import pog
import support/character_support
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

fn run(store store: Store, statement statement: String) -> Nil {
  let assert Ok(_) = pog.query(statement) |> pog.execute(store.pool)
    as statement
  Nil
}

/// The character's time of joining the guild, in seconds after a moment.
fn joined_at(
  store store: Store,
  founder founder: Founder,
  guild guild: GuildId,
  second second: Int,
) -> Nil {
  let GuildId(guild) = guild
  run(
    store:,
    statement: "update guild_member set joined_at = to_timestamp("
      <> int.to_string(second)
      <> ") where character_id = "
      <> int.to_string(founder.number)
      <> " and guild_id = "
      <> int.to_string(guild),
  )
}

/// The guilds of the character as a settle reads them.
fn listed(store store: Store, founder founder: Founder) -> List(GuildId) {
  let assert #(_, [store.CharacterStanding(guilds:, ..)]) =
    guild_store_support.settle(store:, characters: [founder.character])
  list.map(guilds, fn(guild) { guild.guild_id })
}

fn deletion(store store: Store, founder founder: Founder) -> store.Answer {
  account_store_support.ask(
    store:,
    request: store.Select(store.DeleteCharacter(
      founder.account,
      founder.character,
    )),
  )
}

pub fn circle_store_two_joins_with_four_circles_admit_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 3)
  let #(first, second) = guild_store_support.two_founders(store:)
  let circle = fn(founder, name) {
    guild_store_support.founded_circle(store:, founder:, name:)
  }
  let one = circle(first, "One Ring")
  let two = circle(first, "Two Ring")
  let three = circle(first, "Three Ring")
  let four = circle(first, "Four Ring")
  let five = circle(first, "Five Ring")
  let six = circle(second, "Six Ring")
  let joiner = another(store:, account: first.account, name: "Bo Fen")
  list.each([one, two, three, four], fn(guild) {
    guild_store_support.joins(store:, number: joiner.number, guild:)
  })
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let join = fn(guild, inviter: Founder) {
    guild_store_support.change_of(
      founder: joiner,
      epoch:,
      change: store.Join(guild:, inviter: inviter.character),
    )
  }

  let answers =
    guild_store_support.both(
      store:,
      first: join(five, first),
      second: join(six, second),
    )
  assert list.count(answers, fn(answer) {
      answer
      == ForGuilds(store.GuildChangeRefused(guild_result.AtMaxCircleCount))
    })
    == 1
    as "one of two joins with four circles"
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_member where character_id = "
        <> int.to_string(joiner.number),
    )
    == 5

  // In the order of joining, and of the ids for one time.
  let joined = listed(store:, founder: joiner)
  let assert [_, _, _, _, fifth] = joined
  list.each(
    [#(four, 100), #(two, 200), #(three, 200), #(fifth, 300), #(one, 400)],
    fn(row) { joined_at(store:, founder: joiner, guild: row.0, second: row.1) },
  )
  assert listed(store:, founder: joiner) == [four, two, three, fifth, one]
  account_store_support.stop(store)
}

pub fn circle_store_delete_counts_what_it_leads_and_leaves_the_rest_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, second) = guild_store_support.two_founders(store:)
  let oak =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let ring =
    guild_store_support.founded_circle(store:, founder: first, name: "One Ring")
  let other =
    guild_store_support.founded_circle(store:, founder: first, name: "Two Ring")
  let member = another(store:, account: first.account, name: "Bo Fen")
  list.each([oak, ring, other], fn(guild) {
    guild_store_support.joins(store:, number: member.number, guild:)
  })
  guild_store_support.joins(store:, number: second.number, guild: ring)
  // The first leads the guild and both circles; it gives the second circle away.
  guild_store_support.joins(store:, number: second.number, guild: other)
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let assert ForGuilds(store.GuildNoted(..)) =
    account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: first,
        epoch:,
        change: store.MakeLeader(guild: other, name: "Abe Cd", data: 1),
      ),
    )
    as "the lead of a circle passes"

  assert deletion(store:, founder: first)
    == store.ForSelect(store.Deleted(store.GuildLeaderRefused(led: 2)))
    as "it leads two"
  let assert store.ForSelect(store.Deleted(store.CharacterDeletedFromGuilds(
    guild_ids:,
  ))) = deletion(store:, founder: member)
    as "one that leads none goes"
  assert list.sort(guild_ids, fn(a, b) {
      let GuildId(a) = a
      let GuildId(b) = b
      int.compare(a, b)
    })
    == [oak, ring, other]
    as "all three are answered"
  account_store_support.stop(store)
}

pub fn circle_store_the_tax_goes_to_the_named_guild_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, second) = guild_store_support.two_founders(store:)
  // The circle is founded first, so its id is the lower.
  let ring =
    guild_store_support.founded_circle(store:, founder: first, name: "One Ring")
  let oak =
    guild_store_support.founded(store:, founder: second, name: "Iron Oak")
  let looter = another(store:, account: first.account, name: "Bo Fen")
  guild_store_support.joins(store:, number: looter.number, guild: ring)
  guild_store_support.joins(store:, number: looter.number, guild: oak)
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let assert ForGuilds(store.GuildNoted(store.FlagsWritten(..), _)) =
    account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: second,
        epoch:,
        change: store.SetFlags(guild: oak, flags: 1),
      ),
    )
    as "the guild's tax is on"
  let held = guild_store_support.held_credits(store:, number: looter.number)
  let #(kept, part) = guild_change.taxed(sum: 100)
  assert part > 0

  assert account_store_support.ask(
      store:,
      request: store.Items(store.TakeTaxedCredits(
        account_id: looter.account,
        character_id: looter.character,
        session_epoch: looter.epoch,
        held:,
        after: held + 100,
        guild: oak,
      )),
    )
    == store.ForItems(store.CurrencySet(amount: held + kept))
  let GuildId(oak) = oak
  assert guild_store_support.count(
      store:,
      query: "select bank_money::bigint from guild where guild_id = "
        <> int.to_string(oak),
    )
    == part
  account_store_support.stop(store)
}
