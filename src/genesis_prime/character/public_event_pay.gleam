//// What a won public event pays a player's character: the experience and the money a quest of
//// the player's level and one Quest2Difficulty pays
//// (genesis_prime/character/quest/quest_turn_in `experience_of`, `credits_of`), made as a
//// turn-in, so it is asked of the store and told to the client as a quest's rewards are.
////
//// That an event pays as a quest of a difficulty, and which difficulty each medal takes, are
//// the project's guesses (the difficulties of bezgelor's `public_event/rewards.ex`), for a
//// won dungeon as for a world event.

import genesis_prime/character/experience
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/quest/quest_turn_in.{type TurnIn, TurnIn}
import genesis_prime/data/table/id.{
  type PublicEventId, type Quest2DifficultyId, Quest2DifficultyId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/event_medal.{
  type Reward, Bronze, Completion, Gold, Individual, NoMedal, Script, Silver,
  Speed, Unranked,
}
import gleam/option.{None}
import gleam/result

/// The Quest2Difficulty an ordinary quest has, which an event with no medals pays as.
const ordinary = 3

/// The turn-in that pays the event `event_id` won with `reward`, for the character as it
/// stands: its quest log goes on unchanged. Its guild's `bonus` raises the experience.
pub fn turn_in(
  event_id event_id: PublicEventId,
  reward reward: Reward,
  log log: QuestLog,
  progress progress: experience.Progress,
  currencies currencies: Currencies,
  bonus bonus: guild_perk_bonus.Bonus,
  tables tables: table_store.Tables,
) -> TurnIn {
  let level = progress.level
  let difficulty_id = difficulty(reward)
  let gain =
    quest_turn_in.experience_of(
      con_level: level,
      difficulty_id:,
      level:,
      tables:,
    )
    |> result.unwrap(0)
  let credits_held = currency.credits(currencies:)
  TurnIn(
    source: quest_turn_in.OfEvent(event_id:, medal: reward.tier),
    log:,
    credited: experience.gained(
      progress:,
      gain: guild_perk_bonus.raised(bonus, guild_perk_bonus.Experience, gain),
      kind: experience.event_kind,
      unit_id: 0,
      tables:,
    ),
    credits_held:,
    credits_after: currency.added(
      held: credits_held,
      paid: quest_turn_in.credits_of(con_level: level, difficulty_id:, tables:),
      cap: currency.cap(tables:, currency_type_id: currency.credits_type),
    ),
    currencies: [],
    placed: [],
    gains: [],
    account_currencies: [],
    tradeskills: [],
    achievements: [],
    track_points: None,
  )
}

/// The difficulty the pay is read at: a ranked event's by its medal, one higher for each.
fn difficulty(reward: Reward) -> Quest2DifficultyId {
  Quest2DifficultyId(case reward.kind {
    Unranked -> ordinary
    Individual | Speed | Completion | Script ->
      case reward.tier {
        NoMedal -> ordinary - 1
        Bronze -> ordinary
        Silver -> ordinary + 1
        Gold -> ordinary + 2
      }
  })
}
