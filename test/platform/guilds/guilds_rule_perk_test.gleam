//// The guilds service's rule and the end of a guild perk. Expected values come from these
//// places.
//// - Spell4Effects of spell 45838 (GuildPerk row 10's) and its like: an activation lasts
////   604800000 ms, seven days.
//// - `opcode.0x4ba`: the client shows a perk as active until this message, and never ends one
////   itself.

import genesis_prime/platform/guilds/guilds_rule.{
  type Delivery, Change, NewsAdded, PerkActive, PerkEnded,
}
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/platform/store/store.{
  type GuildPerkHeld, ForGuilds, GuildId, GuildNewsLine, GuildNoted,
  GuildPerkHeld, GuildStanding, PerkActivated, PerkWasActivated,
}
import gleam/list
import gleam/option.{Some}
import support/guilds_rule_support as support
import tools/owned_test

const day_ms = 86_400_000

const guild = 5

/// The settle's answer for character 1, a member whose guild has these perks.
fn of_the_guild(perks: List(GuildPerkHeld)) {
  let standing = support.standing(1, guild:, rank: 0, members: 1)
  support.settled([
    support.in_guild(1, standing: GuildStanding(..standing, perks:)),
  ])
}

/// Perk `perk`, ending `at_ms` after the tests' first moment.
fn ending(perk: Int, at_ms: Int) -> GuildPerkHeld {
  GuildPerkHeld(
    perk_id: perk,
    active_until_ms: Some(support.start_unix_ms + at_ms),
  )
}

/// The timers of more than a minute a step starts, which are no settle's and no batch's.
fn perk_timers(stepped: support.Stepped) -> List(#(TimerId, Int)) {
  list.filter(support.timers(stepped), fn(timer) { timer.1 > 60_000 })
}

fn ends(stepped: support.Stepped) -> List(Delivery) {
  list.filter(support.sent_to(stepped, number: 1), fn(delivery) {
    case delivery {
      PerkEnded(..) -> True
      _ -> False
    }
  })
}

pub fn guild_rule_a_perk_ends_at_its_time_also_after_a_restart_test() -> Nil {
  use <- owned_test.run(5000)
  // A service that starts anew knows the ends only from the standings of its settle.
  let entered = support.enter(state: support.new(), ms: 0, number: 1)
  let done =
    support.answered(
      state: entered.state,
      ms: 1000,
      ask: support.ask_id(entered),
      outcome: of_the_guild([ending(10, 5 * day_ms), ending(6, 3 * day_ms)]),
    )
  let assert [#(first, after_ms)] = perk_timers(done)
    as "one timer, for the earlier end"
  assert after_ms == 3 * day_ms - 1000

  let fired = support.fired(state: done.state, ms: 3 * day_ms, timer: first)
  assert ends(fired) == [PerkEnded(guild: GuildId(guild), perk: 6)]
  let assert [#(second, after_ms)] = perk_timers(fired)
    as "the timer of the next end"
  assert after_ms == 2 * day_ms
  let fired = support.fired(state: fired.state, ms: 5 * day_ms, timer: second)
  assert ends(fired) == [PerkEnded(guild: GuildId(guild), perk: 10)]
  assert perk_timers(fired) == []

  // An activation starts the timer too, seven days out.
  let asked =
    support.at(
      state: fired.state,
      ms: 5 * day_ms,
      event: support.from(
        on: 1,
        number: 1,
        command: Change(
          change: store.ActivatePerk(
            guild: GuildId(guild),
            perk: 10,
            cost: 150_000,
            lasts_ms: Some(7 * day_ms),
          ),
          guild_name: "Guild5",
          account_id: store.AccountId(1),
          session_epoch: support.session_epoch(),
          sent_ms: 5 * day_ms,
        ),
      ),
    )
  let until = support.start_unix_ms + 12 * day_ms
  let line =
    GuildNewsLine(
      entry_id: 1,
      event: PerkWasActivated(10),
      at_ms: support.start_unix_ms + 5 * day_ms,
    )
  let activated =
    support.answered(
      state: asked.state,
      ms: 5 * day_ms,
      ask: support.ask_id(asked),
      outcome: step.Answer(
        ForGuilds(
          GuildNoted(
            done: PerkActivated(
              perk: 10,
              active_until_ms: until,
              influence: 0,
              bonus_used: 0,
            ),
            lines: [line],
          ),
        ),
      ),
    )
  let shown =
    list.filter(support.sent_to(activated, number: 1), fn(delivery) {
      case delivery {
        PerkActive(..) | NewsAdded(..) -> True
        _ -> False
      }
    })
  assert shown
    == [
      PerkActive(
        guild: GuildId(guild),
        perk: 10,
        active_until_ms: until,
        own: True,
      ),
      NewsAdded(guild: GuildId(guild), line:),
    ]
  let assert [#(third, after_ms)] = perk_timers(activated)
  assert after_ms == 7 * day_ms
  let fired =
    support.fired(state: activated.state, ms: 12 * day_ms, timer: third)
  assert ends(fired) == [PerkEnded(guild: GuildId(guild), perk: 10)]
}
