//// The bonuses of a guild's active perks, and that a member has them by its guild's standing
//// alone. Expected values come from these places.
//// - Spell4Effects, one row of each perk's spell: rows 99045 (GuildPerk 6, experience),
////   104212 (17, prestige), 104215 (18, reputation), 107054 (19, renown) and 107055 (20,
////   money) are effect type 50 with 0.1; row 107061 (10, influence) is type 17 with 1.08.
////   The currency ids: 1 money, 2 renown, 5 prestige. That the part of a unit is cut off is
////   the server's choice.
//// - GameFormula 744 and 1020: the influence cap, and the daily bonus pool and its factor.
//// - `opcode.0x4b6` and `opcode.0x4ba`: a perk is active with the days it has left, and over.
//// - `0x140090840`: the guild's data holds each active perk with its days left.

import bots/bot_frames
import character/character_take_support as take_support
import genesis_prime/character/character.{State}
import genesis_prime/character/guild/guild.{type State as Feature, Send}
import genesis_prime/character/guild/guild_bank
import genesis_prime/character/guild/guild_perk_bonus.{
  Currency, Experience, Influence, Reputation,
}
import genesis_prime/character/item/currency
import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_perk.{GuildPerk}
import genesis_prime/data/message/guild_perk_activated.{GuildPerkActivated}
import genesis_prime/data/message/guild_perk_ended.{GuildPerkEnded}
import genesis_prime/platform/guilds/guild_influence
import genesis_prime/platform/guilds/guilds_rule.{
  type Delivery, Addressed, PerkActive, PerkEnded, Standing,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type GuildPerkHeld, GuildId, GuildPerkHeld, GuildStanding,
}
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/guilds_rule_support as guilds
import support/path_unlock_support
import tools/owned_test

const day_ms = 86_400_000

const now_unix_ms = 1_700_000_000_000

pub fn guild_perk_bonus_is_ten_in_a_hundred_and_eight_for_influence_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let gains = [
    Experience,
    Currency(1),
    Currency(2),
    Currency(5),
    Reputation,
    Influence,
  ]
  let raised = fn(perks) {
    let bonus = guild_perk_bonus.of(tables:, perks:)
    list.map(gains, guild_perk_bonus.raised(bonus, _, 1009))
  }
  // Each perk raises its gain alone: 100.9 more is 100, and 80.72 is 80.
  assert raised([]) == [1009, 1009, 1009, 1009, 1009, 1009]
  assert raised([6]) == [1109, 1009, 1009, 1009, 1009, 1009]
  assert raised([20]) == [1009, 1109, 1009, 1009, 1009, 1009]
  assert raised([19]) == [1009, 1009, 1109, 1009, 1009, 1009]
  assert raised([17]) == [1009, 1009, 1009, 1109, 1009, 1009]
  assert raised([18]) == [1009, 1009, 1009, 1009, 1109, 1009]
  assert raised([10]) == [1009, 1009, 1009, 1009, 1009, 1089]
  assert raised([6, 10, 17, 18, 19, 20]) == [1109, 1109, 1109, 1109, 1109, 1089]
  // The perks that are no bonus raise nothing.
  assert raised([27, 31, 36]) == [1009, 1009, 1009, 1009, 1009, 1009]

  // The service counts the influence: the earned 1009 and as much of the day's pool, and 8 in
  // a hundred more of both. The pool is used by the 1009 alone.
  let limits = guild_bank.limits(tables:)
  assert limits.perks == [#(10, 8)]
  assert guild_influence.gained_with(
      held: guild_influence.Held(influence: 0, bonus_used: 0),
      experience: 10_090,
      limits:,
      percent: 8,
    )
    == guild_influence.Held(influence: 2179, bonus_used: 1009)
}

/// What the character 1's feature makes of the delivery.
fn delivered(state: Feature, delivery: Delivery) -> #(Feature, List(Frame)) {
  let #(state, effects) =
    guild.delivered(
      state:,
      player: guilds.player(1),
      addressed: Addressed(to: guilds.character(1), delivery: case delivery {
        Standing(guild:, online_count:, ..) ->
          Standing(guild:, online_count:, enter_number: state.enter_number)
        other -> other
      }),
      now_unix_ms:,
    )
  let frames =
    list.filter_map(effects, fn(effect) {
      case effect {
        Send(frame:) -> Ok(frame)
        _ -> Error(Nil)
      }
    })
  #(state, frames)
}

fn entered() -> Feature {
  guild.entered(state: guild.new(), player: guilds.player(1), realm_id: 1).0
}

/// The standing of a member of the guild 7 with these perks.
fn member_of(perks: List(GuildPerkHeld)) -> Delivery {
  let standing = guilds.standing(1, guild: 7, rank: 0, members: 2)
  Standing(
    guild: Some(GuildStanding(..standing, perks:)),
    online_count: 1,
    enter_number: 1,
  )
}

const of_none = Standing(guild: None, online_count: 0, enter_number: 1)

/// The experience perk, with `left_ms` of its time left.
fn active(left_ms: Int) -> GuildPerkHeld {
  GuildPerkHeld(perk_id: 6, active_until_ms: Some(now_unix_ms + left_ms))
}

fn experience_of(state: Feature) -> Int {
  let bonus = guild.bonus(state:, tables: character_tables.shared())
  guild_perk_bonus.raised(bonus, Experience, 100)
}

/// The perks of the guild data of each 0x497 and 0x493 among the frames.
fn told_perks(frames: List(Frame)) {
  let listed =
    bot_frames.decoded(frames, guild_list.message_id, guild_list.decode)
    |> list.flat_map(fn(message) {
      list.map(message.guilds, fn(guild) { guild.perks })
    })
  let joined =
    bot_frames.decoded(frames, guild_joined.message_id, guild_joined.decode)
    |> list.map(fn(message) { message.guild.perks })
  list.append(listed, joined)
}

fn days(days: Float) {
  float32.to_bits(value: days)
}

pub fn character_guild_bonus_follows_membership_test() -> Nil {
  use <- owned_test.run(60_000)
  // A login with three days of an activation left.
  let #(state, frames) = delivered(entered(), member_of([active(3 * day_ms)]))
  assert experience_of(state) == 110
  assert told_perks(frames) == [[GuildPerk(perk_id: 6, days_left: days(3.0))]]

  // A join: a character in no guild is told of one whose perk is active.
  let #(none, _) = delivered(entered(), of_none)
  assert experience_of(none) == 100
  let #(joined, frames) = delivered(none, member_of([active(7 * day_ms)]))
  assert experience_of(joined) == 110
  assert told_perks(frames) == [[GuildPerk(perk_id: 6, days_left: days(7.0))]]

  // It leaves.
  let #(left, _) = delivered(joined, of_none)
  assert experience_of(left) == 100

  // A perk activated while the member is in the world, and its end.
  let #(member, _) = delivered(entered(), member_of([]))
  assert experience_of(member) == 100
  let #(activated, frames) =
    delivered(
      member,
      PerkActive(
        guild: GuildId(7),
        perk: 6,
        active_until_ms: now_unix_ms + 7 * day_ms,
        own: False,
      ),
    )
  assert experience_of(activated) == 110
  assert bot_frames.decoded(
      frames,
      guild_perk_activated.message_id,
      guild_perk_activated.decode,
    )
    == [
      GuildPerkActivated(
        realm_id: 1,
        guild_id: 7,
        perk_id: 6,
        days_left: days(7.0),
      ),
    ]
  let #(ended, frames) =
    delivered(activated, PerkEnded(guild: GuildId(7), perk: 6))
  assert experience_of(ended) == 100
  assert bot_frames.decoded(
      frames,
      guild_perk_ended.message_id,
      guild_perk_ended.decode,
    )
    == [GuildPerkEnded(realm_id: 1, guild_id: 7, perk_id: 6)]

  // The character's own rule reads it where a gain is made: 500 looted credits of a member
  // whose guild has the money bonus active are 550.
  let #(player, rules) = driver.a_player_with(quests: [])
  let held =
    take_support.holding(state: player.character, drops: [#(1, 1, 1.0)])
    |> take_support.made_cash(index: 0, currency_type_id: 1, amount: 500)
  let drop = take_support.drop_at(state: held, index: 0)
  let standing = guilds.standing(1, guild: 7, rank: 0, members: 1)
  let money =
    GuildPerkHeld(perk_id: 20, active_until_ms: Some(now_unix_ms + day_ms))
  let member =
    State(
      ..held,
      guild: guilds.view(standing: GuildStanding(..standing, perks: [money])),
    )
  let #(_, outs) =
    take_support.input(state: member, rules:, message: take_support.take(drop:))
  let assert [store.Items(store.SetCurrency(held: before, after:, ..))] =
    path_unlock_support.asked(outs:)
  assert before == currency.credits(currencies: held.currencies)
  assert after - before == 550
}
