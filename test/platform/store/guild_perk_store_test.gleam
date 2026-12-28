//// A guild's perks and news on the real store, against a migrated database of the test's own.
//// Expected values come from these places.
//// - GuildPerk row 6: 2000000 influence to buy and 150000 to activate; Spell4Effects of spell
////   43323: 604800000 ms.
//// - `lua.GuildLib.GuildResult` 97, PerkNotActivateable: an active perk answers it, the
////   server's choice.
//// - The news list keeps its newest 200 lines: bezgelor's number.
//// - GuildLib.CodeEnumGuildEventType: 1 perk unlocked, 2 perk activated, 6 message of the day.

import genesis_prime/data/message/guild_result
import genesis_prime/platform/store/store.{ForGuilds, GuildId, GuildNewsLine}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import platform/store/guild_store_support
import support/chat_store_support
import tools/owned_test

const seven_days_ms = 604_800_000

fn buys(guild: store.GuildId) -> store.GuildChange {
  store.BuyPerk(
    guild:,
    perk: 6,
    cost: 2_000_000,
    requires: [],
    needs_achievement: False,
  )
}

pub fn guild_store_two_activations_pay_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 3)
  let #(first, second) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  guild_store_support.joins(store:, number: second.number, guild:)
  chat_store_support.run(store:, sql: "update guild set influence = 2500000")
  // The member's rank gets bSpendInfluence, bit 4.
  chat_store_support.run(
    store:,
    sql: "update guild_rank set permissions = permissions | 16 where rank_index = 9",
  )
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  let influence = fn() {
    guild_store_support.count(
      store:,
      query: "select influence::bigint from guild",
    )
  }

  let assert ForGuilds(store.GuildNoted(
    done: store.PerkUnlocked(perk: 6, influence: 500_000, ..),
    lines: [GuildNewsLine(event: store.PerkWasUnlocked(6), ..)],
  )) =
    account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: first,
        epoch:,
        change: buys(guild),
      ),
    )

  let activates =
    store.ActivatePerk(
      guild:,
      perk: 6,
      cost: 150_000,
      lasts_ms: Some(seven_days_ms),
    )
  let answers =
    guild_store_support.both(
      store:,
      first: guild_store_support.change_of(
        founder: first,
        epoch:,
        change: activates,
      ),
      second: guild_store_support.change_of(
        founder: second,
        epoch:,
        change: activates,
      ),
    )
  let #(done, refused) =
    list.partition(answers, fn(answer) {
      answer
      != ForGuilds(store.GuildChangeRefused(guild_result.PerkNotActivateable))
    })
  assert list.length(refused) == 1 as "the second is told it is active"
  let assert [
    ForGuilds(store.GuildNoted(
      done: store.PerkActivated(perk: 6, influence: 350_000, ..),
      lines: [GuildNewsLine(event: store.PerkWasActivated(6), ..)],
    )),
  ] = done
  assert influence() == 350_000 as "the influence is taken once"
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_news",
    )
    == 2

  // Every member's next standing carries the perk, with the time it ends.
  let #(_, standings) =
    guild_store_support.settle(store:, characters: [second.character])
  let assert [store.CharacterStanding(standing: Some(standing), ..)] = standings
  let assert [store.GuildPerkHeld(perk_id: 6, active_until_ms: Some(until))] =
    standing.perks
  let now_ms =
    guild_store_support.count(
      store:,
      query: "select (extract(epoch from now()) * 1000)::bigint",
    )
  assert until > now_ms + seven_days_ms - 60_000
    && until <= now_ms + seven_days_ms

  // A perk whose time is over is held as not active.
  chat_store_support.run(
    store:,
    sql: "update guild_perk set active_until = now() - interval '1 second'",
  )
  let #(_, standings) =
    guild_store_support.settle(store:, characters: [second.character])
  let assert [store.CharacterStanding(standing: Some(standing), ..)] = standings
  assert standing.perks
    == [store.GuildPerkHeld(perk_id: 6, active_until_ms: None)]
  account_store_support.stop(store)
}

pub fn guild_store_news_keeps_the_newest_200_lines_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(first, _) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: first, name: "Iron Oak")
  let GuildId(number) = guild
  let #(epoch, _) = guild_store_support.settle(store:, characters: [])
  // 200 lines, numbered 1 to 200 by their value.
  chat_store_support.run(
    store:,
    sql: "insert into guild_news (guild_id, kind, value_1) select "
      <> int.to_string(number)
      <> ", 1, line from generate_series(1, 200) as line",
  )
  let news = fn() {
    let assert ForGuilds(store.GuildNewsRead(lines:)) =
      account_store_support.ask(
        store:,
        request: store.Guilds(store.ReadGuildNews(guild)),
      )
    lines
  }
  let assert [GuildNewsLine(event: store.PerkWasUnlocked(200), ..), ..] = news()
  assert list.length(news()) == 200

  let assert ForGuilds(store.GuildNoted(
    done: store.MessageWritten("Raid"),
    lines: [added],
  )) =
    account_store_support.ask(
      store:,
      request: guild_store_support.change_of(
        founder: first,
        epoch:,
        change: store.SetMessageOfTheDay(guild:, text: "Raid"),
      ),
    )
  assert added.event == store.MessageOfTheDayWasSet
  let lines = news()
  assert list.length(lines) == 200
  let assert [newest, ..] = lines
  assert newest == added
  let assert Ok(oldest) = list.last(lines)
  assert oldest.event == store.PerkWasUnlocked(2) as "the oldest line is gone"
  assert guild_store_support.count(
      store:,
      query: "select count(*) from guild_news",
    )
    == 200
  account_store_support.stop(store)
}
