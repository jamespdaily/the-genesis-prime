//// What the character does with 0x0144 and the store's answer to it
//// (`genesis_prime/character/stylist/stylist_step`). Expected values come from these places.
//// - `StylistAnswer` (`platform/store/store`): `NewLookNotSaved` and `NewLookRefused` both say
////   that nothing was stored, so the character holds what it held before the ask.
//// - The new total of credits is 0x0919 (opcode.0x919), written before the body the unit draws.
//// - Label 1 costs 250,000 (CharacterCustomizationSelection row 3), and 0x2A to the bones of an
////   Aurin man are 46 floats.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Styling}
import genesis_prime/character/character_out.{Ask, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/stylist/stylist
import genesis_prime/data/message/client_request
import genesis_prime/data/message/new_look_request.{NewLookRequest}
import genesis_prime/data/message/stylist_asked
import genesis_prime/data/table/id.{CharacterCustomizationLabelId, RaceId}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store.{
  Character, CurrencyChange, LookEntry, PaidInCredits,
}
import genesis_prime/shared/item/appearance
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/trainer_support as trainers
import tools/owned_test

const old_pairs = [
  #(1, 1),
  #(2, 1),
  #(3, 1),
  #(4, 1),
  #(7, 1),
  #(10, 1),
  #(25, 1),
]

fn new_pairs() -> List(#(Int, Int)) {
  list.key_set(old_pairs, 1, 2)
}

fn look(pairs: List(#(Int, Int))) -> List(store.LookEntry) {
  list.map(pairs, fn(pair) {
    LookEntry(label: CharacterCustomizationLabelId(pair.0), value: pair.1)
  })
}

fn old_bones() -> List(Int) {
  list.repeat(0x3F000000, 46)
}

fn new_bones() -> List(Int) {
  list.repeat(0x3F400000, 46)
}

/// An Aurin man in the world at the stylist's open window, holding 1,000,000 credits.
fn at_the_stylist() -> #(State, Rules) {
  let tables = character_tables.shared()
  let held =
    Character(
      ..world_entry_support.character(class: 1, faction: 167, level: 3),
      race_id: RaceId(4),
      gender: 0,
      look: look(old_pairs),
      bones: old_bones(),
    )
  let #(_, played, _) =
    world_entry_support.entry_holding_played(
      tables:,
      character: held,
      items: [],
    )
  #(
    State(
      ..played,
      window: Some(interaction.Stylist(unit_id: trainers.unit)),
      currencies: currency.with_amount(
        currencies: played.currencies,
        currency_type_id: currency.credits_type,
        total: 1_000_000,
      ),
    ),
    world_entry_support.character_rules(character: played, tables:),
  )
}

/// The client's buy of the new look as the unit forwards it, beside the stylist.
fn buy(seq: Int) -> character_message.Message {
  character_message.Forwarded(
    seq:,
    intent: intent_character.AfterUnit(
      client_request.Stylist(
        asked: stylist_asked.NewLookRequest(NewLookRequest(
          race_id: 4,
          sex: 0,
          customisation_labels: list.map(new_pairs(), fn(pair) { pair.0 }),
          customisation_values: list.map(new_pairs(), fn(pair) { pair.1 }),
          bone_values: new_bones(),
          service_token: 0,
        )),
      ),
    ),
    facts: facts_support.at(
      picture: trainers.picture(creature_id: 51_913, gap: 1.0, alive: True),
      now_ms: 0,
    ),
  )
}

fn paid() -> store.CurrencyChange {
  CurrencyChange(currency_type_id: 1, held: 1_000_000, after: 750_000)
}

pub fn a_saved_look_is_paid_and_copied_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(before, rules) = at_the_stylist()
  let change =
    stylist.Change(
      look: look(new_pairs()),
      bones: new_bones(),
      paid: Some(PaidInCredits(paid())),
    )
  let #(asking, outs) = driver.steps(state: before, rules:, messages: [buy(1)])
  assert outs
    == [
      Ask(
        request: store.Stylist(store.SaveNewLook(
          account_id: rules.account_id,
          character_id: before.character_id,
          session_epoch: before.saves.session_epoch,
          look: change.look,
          bones: change.bones,
          paid: change.paid,
        )),
        kind: Styling(change:, seq: 1),
      ),
    ]
  assert asking.loaded == before.loaded
    && asking.currencies == before.currencies
    as "nothing changes before the store's answer"

  let said = fn(answer) {
    driver.answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(answer: store.ForStylist(answer:)),
    )
  }
  let #(saved, outs) = said(store.NewLookSaved)
  assert saved.loaded.look == change.look && saved.loaded.bones == change.bones
  let #(currencies, frames) =
    currency.paid(currencies: before.currencies, paid: Some(paid()))
  assert saved.currencies == currencies
  assert outs
    == [
      ToUnit(unit_message.Copy(
        from: saved.address,
        revision: 1,
        change: copy.BodyChanged(
          visuals: appearance.body_visuals(
            index: appearance.index(character_tables.shared()),
            race_id: RaceId(4),
            sex: 0,
            faction_id: 167,
            look: change.look,
          ),
          bones: change.bones,
        ),
        before: frames,
      )),
    ]

  list.each(
    [
      #(store.NewLookNotSaved, LogWarning),
      #(store.NewLookRefused(constraint: "any"), LogError),
    ],
    fn(row) {
      let #(answer, level) = row
      let #(after, outs) = said(answer)
      assert after.loaded == before.loaded
        && after.currencies == before.currencies
        as "nothing was stored, so nothing changes"
      assert after.asking == None
      assert driver.all_frames(outs:) == []
      assert list.map(driver.logs(outs:), fn(line) { line.0 }) == [level]
    },
  )

  // The same request again: nothing changes, so nothing is asked or paid.
  let #(settled, _) = driver.applied_each(state: saved, rules:, outs:)
  let #(again, outs) = driver.steps(state: settled, rules:, messages: [buy(2)])
  assert again.asking == None
  assert again.currencies == saved.currencies
  assert list.map(driver.logs(outs:), fn(line) { line.0 }) == [LogWarning]
  assert driver.all_frames(outs:) == []
}
