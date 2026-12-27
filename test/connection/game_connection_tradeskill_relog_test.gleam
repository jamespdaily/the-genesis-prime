//// A tradeskill the character learned is in the client's list after a relog, through the real
//// store. Expected values come from these places.
//// - The learn is the character's own (`character_rule`, `tradeskill_book.learn`): the store is
////   asked to save the entry, and the client is told it with a 0x0860 once the store answers
////   (`opcode.0x860`). The test connection's account, character and epoch are not the stored
////   character's, so `through_the_store` makes the ask the stored character's own.
//// - The client's list holds only what a 0x0860 told it in the login (`opcode.0x860`), so a relog
////   needs the entry in the list message 0x856, whose profession record is the record of 0x860
////   (`opcode.0x856`, reader `0x1400a3900`): the next login's load gives the store's rows back,
////   and the play sends them in one 0x856.
//// - Gap: the learn is made through the character rule, not by a 0x857 frame on a connection.

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_rule.{Ask, ToLink}
import genesis_prime/data/message/profession_entry.{ProfessionEntry}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/link/message as link_message
import genesis_prime/platform/store/store.{
  ForTradeskills, HeldTradeskill, TradeskillsSaved,
}
import gleam/list
import platform/store/account_store_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/tradeskill_learn_support as learning
import tools/owned_test

pub fn a_learned_tradeskill_is_in_the_login_list_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  // The first login: the character learns tradeskill 1 and the store saves it.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(asking, asked) =
    learning.clicked(
      state: player.character,
      rules:,
      seq: 1,
      learn_id: 1,
      replaced_id: 0,
    )
  let assert [Ask(request:, ..)] =
    list.filter(asked, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    as "the learn asks the store once"
  let answer = store_support.through_the_store(stored:, request:)
  assert answer == ForTradeskills(TradeskillsSaved)
    as "the store saves the entry"
  let #(_, answered) =
    learning.answered(state: asking, rules:, outcome: Answered(answer))
  let assert [told] =
    list.filter_map(answered, fn(out) {
      case out {
        ToLink(link_message.Settled(frames:, ..)) -> Ok(frames)
        _ -> Error(Nil)
      }
    })
    as "the answer settles the learn once"
  let assert [update] = told as "the client is told the entry in one 0x0860"
  let assert Ok(update) = tradeskill_update.decode(update.body)
    as "the 0x0860 is a body the codec reads"
  assert update.entry
    == ProfessionEntry(
      tradeskill_id: 1,
      experience: 0,
      active: 1,
      property_proficiency_mask: 0,
      talent_points: 0,
      talent_bonus_ids: <<0:size(320)>>,
    )
    as "the client is told tradeskill 1, no experience, active"
  // The relog: the next login's load gives the row back, and the play sends it in a 0x856.
  assert store_support.tradeskills_found(stored:)
    == [
      HeldTradeskill(tradeskill_id: 1, experience: 0, active: True),
      HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
    ]
    as "the next login's load holds the entry the store saved, and Cooking"
  let #(effects, character) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer: store_support.found(stored:),
    )
  assert character.tradeskills
    == [
      HeldTradeskill(tradeskill_id: 1, experience: 0, active: True),
      HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
    ]
    as "the character holds the stored entry and Cooking"
  let assert [listing] =
    world_entry_support.professions_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0x856"
  assert listing.professions
    == [update.entry, ProfessionEntry(..update.entry, tradeskill_id: 2)]
    as "the list holds the entry active with its experience, as the 0x0860 told it"
  account_store_support.stop(stored.store)
}
