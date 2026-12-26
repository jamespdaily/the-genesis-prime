//// Decor on the game connection (`genesis_prime/connection/connection`,
//// `genesis_prime/character/character_rule`): the client's messages in, the ask and the frames
//// out, for what the connection alone decides. Expected values come from these places.
//// - `asking.drive`: the shell takes no input while an ask is out, so a second change is judged
////   on what the first left.
//// - `opcode.0x50b`: operation 1 changes a decor, operation 2 destroys one; `opcode.0x4ec`: put
////   all placed decor in the crate.
//// - `opcode.0x50b.colour`: a colour is charged when it is not the stored one, 100,000 credits
////   (GameFormula 2369).
//// - `opcode.0x4e6.while_loading`: a prop's report comes before the client says it is in the
////   world (0xf2), which no row here sends.
//// - `opcode.0x4e6.door` and `opcode.0x4e6.decor_id_0`: the door's ids are the residence id and
////   that with the top bit set, and a part of the house has the id 0.

import character/world_entry_support
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/message/housing_decor_crate_all.{HousingDecorCrateAll}
import genesis_prime/data/message/housing_decor_prop_report.{
  HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{
  type HeldDecor, Character, CurrencyChange, DecorPosition, DecorRotation,
  ForDecor, FreeDecor, HeldDecor, Placement,
}
import genesis_prime/unit/exchange.{type Request} as _
import gleam/list
import gleam/option.{None, Some}
import support/connection_rule_support as rule_support
import support/decor_entry_support
import support/game_connection_support as support
import tools/owned_test

const residence_id = 9

/// A decor 27 standing on plot 0 at this x.
fn standing(decor_id decor_id: Int, x x: Float) -> HeldDecor {
  HeldDecor(
    decor_id:,
    housing_decor_info_id: HousingDecorInfoId(27),
    color_shift_id: 0,
    placed: Some(Placement(
      placed_type: FreeDecor,
      mannequin_word: 0,
      plot_index: 0,
      scale: 1.0,
      position: DecorPosition(x:, y: 0.0, z: 0.0),
      rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
      parent_decor_id: None,
    )),
  )
}

const a_id = 1_099_511_627_776

const b_id = 1_099_511_627_777

/// The player in the world on its plot, holding two placed decor and 100,000 credits.
fn decorating() {
  support.entered_decorating(
    character: Character(
      ..support.world_character(),
      place: Some(world_entry_support.skyplot_place()),
    ),
    residence: store.HeldResidence(residence_id:, housing_property_info_id: 35),
    decor: [standing(a_id, 0.0), standing(b_id, 1.0)],
    currencies: [store.HeldCurrency(currency_type_id: 1, amount: 100_000)],
    account_currencies: [],
  ).0
}

/// The entry of `decor` at this x, in this colour.
fn entry(decor_id decor_id: Int, x x: Float, colour colour: Int) -> DecorEntry {
  decor_entry_support.placed(
    entry: decor_entry_support.crate_entry(
      realm: support.settings().realm_id,
      residence_id:,
      decor_id:,
      info: 27,
      colour:,
    ),
    decor_type: 4,
    x:,
    y: 0.0,
    z: 0.0,
  )
}

fn update(operation operation: Int, entry entry: DecorEntry) -> BitArray {
  let assert Ok(body) =
    housing_decor_update.encode(
      HousingDecorUpdate(operation:, entries: [entry], pay_with_tokens: [0]),
    )
    as "the 0x050B encodes"
  support.world_message(message_id: housing_decor_update.message_id, body:)
}

fn crate_all() -> BitArray {
  let assert Ok(body) =
    housing_decor_crate_all.encode(HousingDecorCrateAll(
      residence_realm: support.settings().realm_id,
      residence_id:,
    ))
    as "the 0x04EC encodes"
  support.world_message(message_id: housing_decor_crate_all.message_id, body:)
}

/// The changed decor and the money of the save the step asks.
fn save_asked(
  taken: ConnectionStep(Request),
) -> #(List(HeldDecor), List(store.CurrencyChange)) {
  let assert AskStore(store.Decor(store.SaveDecor(changed:, currencies:, ..))) =
    support.ask_request(taken)
    as "a save of decor"
  #(changed, currencies)
}

fn saved() {
  step.Answer(FromStore(ForDecor(store.DecorSaved(added: []))))
}

pub fn a_change_waits_while_a_decor_save_is_out_test() {
  use <- owned_test.run(60_000)
  let moved = standing(a_id, 5.0)
  let #(state, taken) =
    support.read(decorating(), update(1, entry(a_id, 5.0, 0)))
  assert save_asked(taken) == #([moved], [])
  assert support.written_ids(taken) == [] as "nothing until the store answers"
  // Move B arrives while the save of A is out: it is taken after the answer.
  let #(_, after) =
    support.taken_after(
      answered: support.answer(state:, taken:, outcome: saved()),
      arrived: [support.read(_, update(1, entry(b_id, 6.0, 0)))],
    )
  assert save_asked(after) == #([standing(b_id, 6.0)], [])
    as "A is stored as moved, so only B is saved"

  // One colour twice: paid once.
  let red = HeldDecor(..standing(a_id, 0.0), color_shift_id: 2)
  let #(state, taken) =
    support.read(decorating(), update(1, entry(a_id, 0.0, 2)))
  assert save_asked(taken)
    == #([red], [
      CurrencyChange(currency_type_id: 1, held: 100_000, after: 0),
    ])
  let #(_, after) =
    support.taken_after(
      answered: support.answer(state:, taken:, outcome: saved()),
      arrived: [support.read(_, update(1, entry(a_id, 0.0, 2)))],
    )
  assert rule_support.asked(after) == None
    as "the second finds the colour stored and saves nothing"

  // A move then Crate All leaves nothing placed.
  let #(state, taken) =
    support.read(decorating(), update(1, entry(a_id, 5.0, 0)))
  let #(_, after) =
    support.taken_after(
      answered: support.answer(state:, taken:, outcome: saved()),
      arrived: [support.read(_, crate_all())],
    )
  assert save_asked(after)
    == #(
      [
        HeldDecor(..moved, placed: None),
        HeldDecor(..standing(b_id, 1.0), placed: None),
      ],
      [],
    )
}

fn report(decor_id: Int, state: Int) -> BitArray {
  let assert Ok(body) =
    housing_decor_prop_report.encode(HousingDecorPropReport(
      residence_realm: support.settings().realm_id,
      residence_id:,
      decor_id:,
      housing_decor_info_id: 27,
      state:,
      position_x: 0,
      position_y: 0,
      position_z: 0,
      rotation_x: 0,
      rotation_y: 0,
      rotation_z: 0,
      rotation_w: 0x3F800000,
    ))
    as "the 0x04E6 encodes"
  support.world_message(message_id: housing_decor_prop_report.message_id, body:)
}

pub fn a_prop_report_before_the_world_is_entered_ends_no_connection_test() {
  use <- owned_test.run(60_000)
  // The entry is written and no 0x00F2 has been read.
  let #(state, taken) =
    support.read(decorating(), update(2, entry(a_id, 0.0, 0)))
  let #(state, _) = support.answer(state:, taken:, outcome: saved())
  let #(state, _) =
    list.fold(
      [
        #(residence_id, 0, "the outside door"),
        #(0x8000000000000009, 0, "the inside door"),
        #(0, 2, "a part of the house"),
        #(a_id, 2, "a decor just destroyed"),
      ],
      #(state, Nil),
      fn(so_far, row) {
        let #(decor_id, status, reason) = row
        let #(state, taken) = support.read(so_far.0, report(decor_id, status))
        assert support.written_ids(taken) == [] as reason
        assert rule_support.asked(taken) == None as reason
        assert !rule_support.stops(taken) as reason
        #(state, Nil)
      },
    )
  // The connection takes the next change.
  let #(_, taken) = support.read(state, update(1, entry(b_id, 7.0, 0)))
  assert save_asked(taken) == #([standing(b_id, 7.0)], [])
}
