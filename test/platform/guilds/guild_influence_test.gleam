//// The influence of kills (`genesis_prime/platform/guilds/guild_influence`). The pace, 1 for
//// each 10 experience and as much again while the day's bonus lasts, is bezgelor's, the
//// project's marked guess. GameFormula 744 is the cap, 2,500,000, and GameFormula 1020 the
//// day's pool, 200,000, with the factor 1.0.

import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_result
import genesis_prime/platform/guilds/guild_change.{
  BankFacts, Facts, InsertTab, Membership,
}
import genesis_prime/platform/guilds/guild_influence.{Held, Limits}
import genesis_prime/platform/store/store.{BuyTab, GuildId}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import qcheck
import tools/owned_test

/// The client's two GameFormula rows.
const limits =
  Limits(cap: 2_500_000, pool: 200_000, bonus_factor: 1.0, perks: [])

pub fn guild_influence_is_a_tenth_of_the_experience_and_the_bonus_doubles_it_test() -> Nil {
  use <- owned_test.run(5000)
  let after = fn(influence, bonus_used, experience) {
    guild_influence.gained(
      held: Held(influence:, bonus_used:),
      experience:,
      limits:,
      perks: [],
    )
  }
  assert after(0, 200_000, 3750) == Held(influence: 375, bonus_used: 200_000)
    as "a tenth of the experience with the pool spent"
  assert after(0, 0, 3750) == Held(influence: 750, bonus_used: 375)
    as "doubled while the pool lasts"
  assert after(0, 199_900, 3750) == Held(influence: 475, bonus_used: 200_000)
    as "a pool of 100 left adds 100"
  assert after(5, 0, 9) == Held(influence: 5, bonus_used: 0)
    as "less than 10 experience is no influence"
}

/// One thing that happens to a guild.
type Step {
  Kills(experience: Int)
  Buys(cost: Int)
  Midnight
}

fn step() -> qcheck.Generator(Step) {
  let experience =
    qcheck.from_generators(qcheck.bounded_int(from: 0, to: 20_000), [
      qcheck.bounded_int(from: 0, to: 40_000_000),
    ])
  qcheck.map2(
    qcheck.bounded_int(from: 0, to: 9),
    experience,
    fn(kind, experience) {
      case kind {
        0 -> Midnight
        1 -> Buys(cost: experience)
        _ -> Kills(experience:)
      }
    },
  )
}

/// What a purchase of the first tab for `cost` leaves of `influence`, as the store's rule
/// decides it: the leader's own right, a guild with no tab.
fn bought(influence: Int, cost: Int) -> Int {
  let facts =
    Facts(
      kind: Some(guild_kind.guild),
      memberships: 1,
      actor: Some(Membership(
        guild: GuildId(1),
        character: store.character_id(1),
        rank_index: 0,
        permissions: guild_kind.guild.rights,
      )),
      member_count: 1,
      other: None,
      ranks: [],
      held_ranks: [],
      bank: BankFacts(
        money: 0,
        used: None,
        today: 0,
        influence:,
        tabs: [],
        items: [],
        perks: [],
      ),
    )
  case
    guild_change.decide(
      facts:,
      change: BuyTab(guild: GuildId(1), tab: 0, cost:),
    )
  {
    Ok(InsertTab(cost:, ..)) -> influence - cost
    Error(refusal) -> {
      assert refusal == guild_result.InsufficientInfluence
      assert cost > influence
      influence
    }
    Ok(_) -> panic as "a purchase writes a tab"
  }
}

pub fn guild_influence_never_passes_the_cap_or_the_days_pool_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(300),
    qcheck.list_from(step()),
    fn(steps) {
      let _last =
        list.fold(steps, #(Held(influence: 0, bonus_used: 0), 0), fn(at, step) {
          let #(held, bonus_today) = at
          let #(held, bonus_today) = case step {
            Midnight -> #(Held(..held, bonus_used: 0), 0)
            Buys(cost:) -> #(
              Held(..held, influence: bought(held.influence, cost)),
              bonus_today,
            )
            Kills(experience:) -> {
              let after =
                guild_influence.gained(held:, experience:, limits:, perks: [])
              let added = after.influence - held.influence
              let base = experience / 10
              let pool_left = limits.pool - held.bonus_used
              assert added
                == int.min(
                  base + int.min(base, pool_left),
                  limits.cap - held.influence,
                )
                as "what the cap leaves room for, and no less"
              let bonus = after.bonus_used - held.bonus_used
              assert bonus >= 0 && bonus <= added
              #(after, bonus_today + bonus)
            }
          }
          assert held.influence >= 0 && held.influence <= limits.cap
            as string.inspect(step)
          assert bonus_today <= limits.pool as string.inspect(step)
          assert held.bonus_used == bonus_today as string.inspect(step)
          #(held, bonus_today)
        })
      Nil
    },
  )
}
