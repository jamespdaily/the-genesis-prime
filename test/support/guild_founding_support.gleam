//// What the tests of founding a guild and a circle share: the founder at its registrar and the
//// client's 0x0481 as its rule takes it.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/guild_register.{type GuildRegister}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/trainer_support as trainers

/// Thayd's guild registrar (Creature2 activationFlags 0x100).
pub const registrar = 31_736

pub const exile = 167

/// An Exile of `level` holding `credits`, with the unit of its character and the registrar a
/// yard from it.
pub fn a_founder(level level: Int, credits credits: Int) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: character_tables.shared(),
      faction: exile,
      level:,
      quests: [],
    )
  let state =
    State(
      ..player.character,
      currencies: currency.with_amount(
        currencies: player.character.currencies,
        currency_type_id: currency.credits_type,
        total: credits,
      ),
    )
  #(state, rules)
}

/// The character takes the client's 0x0481 with the registrar `gap` from it.
pub fn registered(
  state state: State,
  rules rules: Rules,
  register register: GuildRegister,
  gap gap: Float,
) -> #(State, List(Out)) {
  let picture = trainers.picture(creature_id: registrar, gap:, alive: True)
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.GuildRegister(register:),
      facts: facts_support.at(picture:, now_ms: 0),
    ),
  )
}
