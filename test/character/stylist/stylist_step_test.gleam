//// What the character does with 0x0144 and the store's answer to it
//// (`genesis_prime/character/stylist/stylist_step`). Expected values come from these places.
//// - `StylistAnswer` (`platform/store/store`): `NewLookNotSaved` and `NewLookRefused` both say
////   that nothing was stored, so the character holds what it held before the ask.
//// - The new total of credits is 0x0919 (opcode.0x919), written before the body the unit draws.
//// - Label 1 costs 250,000 (CharacterCustomizationSelection row 3), and 0x2A to the bones of an
////   Aurin man are 46 floats.
//// - Another race or sex costs 300 service tokens (CharacterCustomizationSelection label 27),
////   and creation offers an Exile Mordesh the warrior's class.
//// - A saved new body leaves the world as a camp does (`opcode.0x594`): a marked server guess
////   that it leaves at once.

import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Styling}
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{Ask, ToLink, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/path_window
import genesis_prime/character/stylist/stylist
import genesis_prime/data/message/client_request
import genesis_prime/data/message/new_look_request.{NewLookRequest}
import genesis_prime/data/message/stylist_asked
import genesis_prime/data/table/id.{RaceId}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store.{CurrencyChange, PaidInCredits}
import genesis_prime/shared/item/appearance
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/place_support
import support/stylist_support
import support/trainer_support as trainers
import tools/owned_test

fn new_pairs() -> List(#(Int, Int)) {
  list.key_set(stylist_support.aurin, 1, 2)
}

/// An Aurin man in the world at the stylist's open window, holding 1,000,000 credits.
fn at_the_stylist() -> #(State, Rules) {
  let tables = character_tables.shared()
  let #(_, played, _) =
    world_entry_support.entry_holding_played(
      tables:,
      character: stylist_support.aurin_man(stylist_support.aurin),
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
          bone_values: stylist_support.new_bones(),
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
      new_body: None,
      look: character_tables.look(new_pairs()),
      bones: stylist_support.new_bones(),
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
          new_body: None,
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
  let #(saved, copied) = said(store.NewLookSaved)
  assert saved.loaded.look == change.look && saved.loaded.bones == change.bones
  let #(currencies, frames) =
    currency.paid(currencies: before.currencies, paid: Some(paid()))
  assert saved.currencies == currencies
  assert copied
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

  // The same request sent while the first waited is taken after the answer, before the unit has
  // applied the body: nothing changes, so nothing is asked or paid.
  let #(second, outs) = driver.steps(state: saved, rules:, messages: [buy(2)])
  assert second.asking == None && second.currencies == saved.currencies
    as "a request that waited for the first pays nothing"
  assert list.map(driver.logs(outs:), fn(line) { line.0 }) == [LogWarning]

  // The same request again: nothing changes, so nothing is asked or paid.
  let #(settled, _) = driver.applied_each(state: saved, rules:, outs: copied)
  let #(again, outs) = driver.steps(state: settled, rules:, messages: [buy(2)])
  assert again.asking == None
  assert again.currencies == saved.currencies
  assert list.map(driver.logs(outs:), fn(line) { line.0 }) == [LogWarning]
  assert driver.all_frames(outs:) == []
}

/// The client's buy of a Mordesh's body of this sex, paid in tokens.
fn buy_a_new_body(seq: Int, sex: Int) -> character_message.Message {
  character_message.Forwarded(
    seq:,
    intent: intent_character.AfterUnit(
      client_request.Stylist(
        asked: stylist_asked.NewLookRequest(NewLookRequest(
          race_id: 16,
          sex:,
          customisation_labels: list.map(stylist_support.mordesh, fn(pair) {
            pair.0
          }),
          customisation_values: list.map(stylist_support.mordesh, fn(pair) {
            pair.1
          }),
          bone_values: stylist_support.new_bones(),
          service_token: 1,
        )),
      ),
    ),
    facts: facts_support.at(
      picture: trainers.picture(creature_id: 51_913, gap: 1.0, alive: True),
      now_ms: 0,
    ),
  )
}

pub fn a_saved_new_body_ends_the_play_as_a_camp_does_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(at_window, rules) = at_the_stylist()
  let before =
    State(
      ..at_window,
      account_currencies: account_currency.from_held(held: [
        store.HeldAccountCurrency(
          account_currency_type_id: path_window.service_token_type,
          amount: 600,
        ),
      ]),
    )
  let #(asking, _) =
    driver.steps(state: before, rules:, messages: [buy_a_new_body(1, 0)])
  let said = fn(answer) {
    driver.answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(answer: store.ForStylist(answer:)),
    )
  }

  let #(refused, outs) = said(store.NewLookNotSaved)
  assert refused.pulling == None && refused.loaded == before.loaded
    as "nothing saved: the player stays"
  assert list.map(driver.logs(outs:), fn(line) { line.0 }) == [LogWarning]

  let #(camping, outs) = said(store.NewLookSaved)
  assert camping.loaded.race_id == RaceId(16) && camping.loaded.gender == 0
  assert list.contains(
    driver.all_frames(outs:),
    account_currency.total_frame(
      account_currency_type_id: path_window.service_token_type,
      total: 300,
    ),
  )
  assert list.contains(outs, ToUnit(unit_message.Leave(from: camping.address)))
  assert !list.any(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(..)) -> True
      _ -> False
    }
  })
    as "the unit that leaves is copied no body"

  // The other sex, sent behind the first while the camp runs, would cost 300 more.
  let #(second, outs) =
    driver.steps(state: camping, rules:, messages: [buy_a_new_body(2, 1)])
  assert second.asking == None && second.pulling == camping.pulling
    as "a player on its way out buys nothing"
  assert list.map(driver.logs(outs:), fn(line) { line.0 }) == [LogWarning]

  // The camp's own way out: the place saved, the map left, then character select.
  let assert Some(character.Pulling(request:, then: after_save.Camped)) =
    camping.pulling
  let report =
    unit_report.Report(
      revision: 1,
      place: place_support.live_character_place(),
      health: Some(90),
    )
  let #(saving, _) =
    driver.steps(state: camping, rules:, messages: [
      character_message.Reported(from: camping.unit, request:, report:),
    ])
  let #(leaving, _) =
    driver.answered(
      state: saving,
      rules:,
      outcome: character_ask.Answered(answer: store.ForMove(
        answer: store.PlaceSaved,
      )),
    )
  let #(_, outs) =
    driver.steps(state: leaving, rules:, messages: [
      character_message.Answered(outcome: character_ask.Mapped(
        answer: map_message.Left,
      )),
      driver.unit_ended(leaving.unit),
    ])
  assert list.contains(
    outs,
    ToLink(link_message.ToSelect(frames: [character_frame.leave_world_frame()])),
  )
}
