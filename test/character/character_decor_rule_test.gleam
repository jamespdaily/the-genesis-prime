//// A change of decor and the use of a decor item, from the client's intent to what the
//// character asks the store and tells the client (genesis_prime/character/character_rule,
//// genesis_prime/character/residence/decor, `character_ask` `Decorating`). Expected values come
//// from these places.
//// - `opcode.0x50b`: operation 0 buys a decor into the crate, operation 1 changes one, operation
////   2 destroys one.
//// - `opcode.0x53c` and `opcode.0x4e6`: edit mode and a prop's report ask nothing of the server;
////   `opcode.0x4e6.door` and `opcode.0x4e6.decor_id_0` name the ids no decor has.
//// - `0x1405aaeb0`: the client keeps nothing of a refused change, so the stored entry is sent
////   again (bezgelor).
//// - HousingDecorInfo 27 costs 5,000 credits and 109 costs 1,000; a colour costs one service
////   token (account currency 9) when the token bit is set (GameFormula 2369).
//// - 0x0919 tells a currency's total, 0x0967 an account currency's, `opcode.0x4de` the decor.
//// - `opcode.0x536`: the housing result, whose name is empty here; result 30 is
////   Decor_CannotDelete, 21 Decor_CannotAfford and 1 Failed.
//// - Item2 15082 is the decor item of HousingDecorInfo 27 and stacks.
//// - A save that gets no answer ends the connection, as a buy's does (`character_ask`).

import character/character_loot_support
import character/world_entry_support as support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{type Outcome}
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ends, StopsWaiting,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor.{HousingDecor}
import genesis_prime/data/message/housing_decor_asked
import genesis_prime/data/message/housing_decor_item_use.{HousingDecorItemUse}
import genesis_prime/data/message/housing_decor_prop_report.{
  HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/data/message/housing_edit_mode.{HousingEditMode}
import genesis_prime/data/message/housing_result.{HousingResult}
import genesis_prime/data/table/id.{HousingDecorInfoId, Item2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type HeldDecor, CurrencyChange, DecorPosition, DecorRotation, ForDecor,
  FreeDecor, HeldDecor, HeldItem, NewDecor, Placement,
}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/unit/unit_facts
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/decor_entry_support
import support/facts_support
import support/item_builder
import support/path_unlock_support
import tools/owned_test

const residence_id = 9

const realm = 1

const credits = 1

const service_token = 9

const frame_0x4de = 0x04DE

/// A medic in the world owning a residence, with 100,000 credits, 2 service tokens and no
/// decor.
fn owning(
  decor decor: List(HeldDecor),
  credits_held credits_held: Int,
) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(
    State(
      ..player.character,
      residence: Some(store.HeldResidence(
        residence_id:,
        housing_property_info_id: 35,
      )),
      decor:,
      currencies: currency.from_held(held: [
        store.HeldCurrency(currency_type_id: credits, amount: credits_held),
      ]),
      account_currencies: account_currency.from_held(held: [
        store.HeldAccountCurrency(
          account_currency_type_id: service_token,
          amount: 2,
        ),
      ]),
    ),
    rules,
  )
}

fn entry(
  info info: Int,
  decor_id decor_id: Int,
  colour colour: Int,
) -> DecorEntry {
  decor_entry_support.crate_entry(
    realm:,
    residence_id:,
    decor_id:,
    info:,
    colour:,
  )
}

fn held(
  decor_id decor_id: Int,
  info info: Int,
  colour colour: Int,
) -> HeldDecor {
  HeldDecor(
    decor_id:,
    housing_decor_info_id: HousingDecorInfoId(info),
    color_shift_id: colour,
    placed: None,
  )
}

/// The player's intent, read by the unit at `place`.
fn asks(
  state state: State,
  rules rules: Rules,
  asked asked: housing_decor_asked.HousingDecorAsked,
  place place: Place,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.Decor(asked:),
      facts: unit_facts.Facts(..facts_support.none(), place:),
    ),
  ])
}

/// One entry of operation `operation` sent from the player's own plot.
fn sends(
  state state: State,
  rules rules: Rules,
  operation operation: Int,
  entry entry: DecorEntry,
  token token: Int,
) -> #(State, List(Out)) {
  changes(state:, rules:, operation:, entries: [entry], tokens: [token])
}

/// The store's answer, and the unit's applying of every copy it brings.
fn answered(
  state state: State,
  rules rules: Rules,
  outcome outcome: Outcome,
) -> #(State, List(Out)) {
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [character_message.Answered(outcome)])
  let #(state, applied) = driver.applied_each(state:, rules:, outs:)
  #(state, list.append(outs, applied))
}

fn saved(added added: List(HeldDecor)) -> Outcome {
  character_ask.Answered(ForDecor(store.DecorSaved(added:)))
}

fn decor_frame(decor decor: List(DecorEntry)) -> Frame {
  Frame(
    message_id: frame_0x4de,
    body: bit_stream.must(
      HousingDecor(messages_remaining: 0, decor:),
      housing_decor.encode,
    ),
  )
}

fn result_frame(code code: Int) -> Frame {
  Frame(
    message_id: housing_result.message_id,
    body: bit_stream.must(
      HousingResult(realm: 0, field_2: 0, name: "", result: code),
      housing_result.encode,
    ),
  )
}

fn save_of(
  state state: State,
  rules rules: Rules,
  added added: List(store.NewDecor),
  currencies currencies: List(store.CurrencyChange),
  account_currencies account_currencies: List(store.CurrencyChange),
) -> store.Request {
  store.Decor(store.SaveDecor(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    residence_id:,
    added:,
    changed: [],
    removed: [],
    currencies:,
    account_currencies:,
  ))
}

pub fn a_saved_purchase_tells_the_money_then_the_decor_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) = owning(decor: [], credits_held: 100_000)
  let #(asking, outs) =
    sends(state:, rules:, operation: 0, entry: entry(27, 0, 0), token: 0)
  assert path_unlock_support.asked(outs:)
    == [
      save_of(
        state:,
        rules:,
        added: [NewDecor(HousingDecorInfoId(27), 0, None)],
        currencies: [
          CurrencyChange(
            currency_type_id: credits,
            held: 100_000,
            after: 95_000,
          ),
        ],
        account_currencies: [],
      ),
    ]
    as "one save of the decor and the money"
  assert driver.all_frames(outs) == []
    as "nothing is told before the store answers"
  assert asking.decor == [] as "and nothing is the character's yet"
  assert currency.held(currencies: asking.currencies, currency_type_id: credits)
    == 100_000

  let new = held(1_099_511_627_776, 27, 0)
  let #(after, told) =
    answered(state: asking, rules:, outcome: saved(added: [new]))
  assert driver.all_frames(told)
    == [
      currency.changed_frame(currency_type_id: credits, total: 95_000),
      decor_frame([entry(27, new.decor_id, 0)]),
    ]
    as "the money, then the decor"
  assert after.decor == [new]
  assert currency.held(currencies: after.currencies, currency_type_id: credits)
    == 95_000
  assert after.asking == None

  // More decor than one message holds: in the world no message says that more follow.
  let many =
    list.map(int.range(from: 101, to: 0, with: [], run: list.prepend), held(
      _,
      27,
      0,
    ))
  let #(_, told) = answered(state: asking, rules:, outcome: saved(added: many))
  let entries = list.map(many, fn(one) { entry(27, one.decor_id, 0) })
  assert driver.all_frames(told)
    == [
      currency.changed_frame(currency_type_id: credits, total: 95_000),
      decor_frame(list.take(entries, 100)),
      decor_frame(list.drop(entries, 100)),
    ]
    as "101 decor are two messages, neither with a remaining above 0"

  // A colour paid with a token tells the token total between the two.
  let #(asking, outs) =
    sends(state:, rules:, operation: 0, entry: entry(27, 0, 2), token: 1)
  assert path_unlock_support.asked(outs:)
    == [
      save_of(
        state:,
        rules:,
        added: [NewDecor(HousingDecorInfoId(27), 2, None)],
        currencies: [
          CurrencyChange(
            currency_type_id: credits,
            held: 100_000,
            after: 95_000,
          ),
        ],
        account_currencies: [
          CurrencyChange(currency_type_id: service_token, held: 2, after: 1),
        ],
      ),
    ]
  let coloured = held(new.decor_id, 27, 2)
  let #(after, told) =
    answered(state: asking, rules:, outcome: saved(added: [coloured]))
  assert driver.all_frames(told)
    == [
      currency.changed_frame(currency_type_id: credits, total: 95_000),
      account_currency.total_frame(
        account_currency_type_id: service_token,
        total: 1,
      ),
      decor_frame([entry(27, new.decor_id, 2)]),
    ]
  assert account_currency.held(
      account_currencies: after.account_currencies,
      account_currency_type_id: service_token,
    )
    == 1
}

pub fn a_refused_decor_change_tells_its_result_and_the_stored_entry_test() {
  use <- owned_test.run(60_000)
  let lamp = held(1_099_511_627_776, 86, 0)
  let #(state, rules) = owning(decor: [lamp], credits_held: 100)
  // A destroy that names another decor's info id: the result, and the stored entry again.
  let #(after, outs) =
    sends(
      state:,
      rules:,
      operation: 2,
      entry: entry(27, lamp.decor_id, 0),
      token: 0,
    )
  assert path_unlock_support.asked(outs:) == [] as "nothing to save"
  assert driver.all_frames(outs)
    == [result_frame(30), decor_frame([entry(86, lamp.decor_id, 0)])]
    as "HousingAlerts shows the result; the stored entry puts the crate back"
  assert after.decor == [lamp] && after.asking == None
  // A purchase there is no money for: the result alone.
  let #(_, outs) =
    sends(state:, rules:, operation: 0, entry: entry(27, 0, 0), token: 0)
  assert path_unlock_support.asked(outs:) == []
  assert driver.all_frames(outs) == [result_frame(21)]
    as "a refused purchase has no stored entry"
  // A store that changed nothing: the result 1, Failed.
  let #(rich, rules) = owning(decor: [], credits_held: 100_000)
  let #(asking, _) =
    sends(state: rich, rules:, operation: 0, entry: entry(27, 0, 0), token: 0)
  let #(after, outs) =
    answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(ForDecor(store.DecorNotSaved)),
    )
  assert driver.all_frames(outs) == [result_frame(1)]
  assert after.decor == [] && after.asking == None
}

/// The medic holding a stack of two of the decor item Item2 15082.
fn with_item() -> #(State, Rules, store.HeldItem) {
  let #(state, rules) = owning(decor: [], credits_held: 100_000)
  let item =
    HeldItem(
      ..item_builder.held_item(),
      item_guid: 500,
      item2_id: Item2Id(15_082),
      bag_index: 30,
      stack_count: 2,
    )
  #(State(..state, items: [item, ..state.items]), rules, item)
}

pub fn a_decor_item_used_away_from_the_plot_sends_no_decor_message_test() {
  use <- owned_test.run(60_000)
  let #(state, rules, item) = with_item()
  let #(asking, outs) =
    asks(
      state:,
      rules:,
      asked: housing_decor_asked.HousingDecorItemUse(HousingDecorItemUse(
        item_guid: item.item_guid,
      )),
      place: support.join_place(),
    )
  assert path_unlock_support.asked(outs:)
    == [
      store.Decor(store.CrateDecorItem(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch: state.saves.session_epoch,
        residence_id:,
        item:,
        stack_count: Some(1),
        decor: NewDecor(HousingDecorInfoId(27), 0, None),
      )),
    ]
  assert driver.all_frames(outs) == [] as "nothing is told before the answer"

  let new = held(1_099_511_627_776, 27, 0)
  let #(after, told) =
    answered(state: asking, rules:, outcome: saved(added: [new]))
  // The item's frame goes to the unit with its copy of the items, to write first.
  assert character_loot_support.written(outs: told)
    == [
      item_frame.count_changed_frame(
        guid: item.item_guid,
        count: 1,
        reason: item_frame.consume_charge,
      ),
    ]
    as "the stack is lowered and no 0x04DE is sent: the client holds no residence there"
  assert after.decor == [new]
    as "the character keeps it, so the next entry onto the plot lists it"
  let assert Ok(left) =
    list.find(after.items, fn(held) { held.item_guid == item.item_guid })
  assert left.stack_count == 1

  // The item's GUID again, when the character holds it no more, is refused with result 31.
  let gone = State(..after, items: state.items |> list.drop(1))
  let #(_, outs) =
    asks(
      state: gone,
      rules:,
      asked: housing_decor_asked.HousingDecorItemUse(HousingDecorItemUse(
        item_guid: item.item_guid,
      )),
      place: support.join_place(),
    )
  assert path_unlock_support.asked(outs:) == []
  assert driver.all_frames(outs) == [result_frame(31)]
}

pub fn a_second_change_waits_for_the_first_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) = owning(decor: [], credits_held: 7000)
  let #(asking, _) =
    sends(state:, rules:, operation: 0, entry: entry(27, 0, 0), token: 0)
  // The shell gives a character with an ask out nothing but its answer, so the second change
  // waits.
  let assert Some(character_ask.Decorating(..)) = asking.asking
    as "the first change is out until the store answers"
  let #(after, _) =
    answered(
      state: asking,
      rules:,
      outcome: saved(added: [held(1_099_511_627_776, 27, 0)]),
    )
  assert after.asking == None
  let #(_, outs) =
    sends(state: after, rules:, operation: 0, entry: entry(27, 0, 0), token: 0)
  assert path_unlock_support.asked(outs:) == []
  assert driver.all_frames(outs) == [result_frame(21)]
    as "judged on the 2,000 credits left, not on the 7,000 it was sent with"
  let #(_, outs) =
    sends(state: after, rules:, operation: 0, entry: entry(109, 0, 0), token: 0)
  assert path_unlock_support.asked(outs:)
    == [
      save_of(
        state: after,
        rules:,
        added: [NewDecor(HousingDecorInfoId(109), 0, None)],
        currencies: [
          CurrencyChange(currency_type_id: credits, held: 2000, after: 1000),
        ],
        account_currencies: [],
      ),
    ]
}

pub fn a_decor_save_without_an_answer_ends_the_connection_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) = owning(decor: [], credits_held: 100_000)
  let #(asking, _) =
    sends(state:, rules:, operation: 0, entry: entry(27, 0, 0), token: 0)
  [
    #(character_ask.Answered(store.Unavailable), "the store is unavailable"),
    #(character_ask.NotRunning, "the store was not running"),
    #(character_ask.EndedBeforeAnswer, "the store ended before it answered"),
    #(character_ask.NoAnswerInTime, "the store gave no answer in time"),
  ]
  |> list.each(fn(row) {
    let #(outcome, why) = row
    let #(after, outs) =
      driver.steps(state: asking, rules:, messages: [
        character_message.Answered(outcome),
      ])
    assert list.filter_map(outs, fn(out) {
        case out {
          Ends(text:, ..) -> Ok(text)
          _ -> Error(Nil)
        }
      })
      == ["a change of decor: " <> why]
      as why
    assert driver.all_frames(outs) == []
      as "no frame is sent for a change that may be stored"
    assert after.decor == []
  })
  let #(_, stopping) =
    driver.steps(state: asking, rules:, messages: [
      character_message.Answered(character_ask.StoppedWaiting),
    ])
  assert stopping == [StopsWaiting]
}

/// A decor 27 standing on plot 0 at this x, y 0, linked to `parent`.
fn standing(
  decor_id decor_id: Int,
  x x: Float,
  parent parent: option.Option(Int),
) -> HeldDecor {
  HeldDecor(
    ..held(decor_id, 27, 0),
    placed: Some(Placement(
      placed_type: FreeDecor,
      mannequin_word: 0,
      plot_index: 0,
      scale: 1.0,
      position: DecorPosition(x:, y: 0.0, z: 0.0),
      rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
      parent_decor_id: parent,
    )),
  )
}

/// The wire entry of `decor` as it stands.
fn stood_entry(decor decor: HeldDecor) -> DecorEntry {
  let assert Some(placement) = decor.placed as "a placed decor"
  decor_entry.DecorEntry(
    ..decor_entry_support.placed(
      entry: entry(27, decor.decor_id, decor.color_shift_id),
      decor_type: 4,
      x: placement.position.x,
      y: placement.position.y,
      z: placement.position.z,
    ),
    parent_decor_id: option.unwrap(placement.parent_decor_id, 0),
  )
}

fn changes(
  state state: State,
  rules rules: Rules,
  operation operation: Int,
  entries entries: List(DecorEntry),
  tokens tokens: List(Int),
) -> #(State, List(Out)) {
  asks(
    state:,
    rules:,
    asked: housing_decor_asked.HousingDecorUpdate(HousingDecorUpdate(
      operation:,
      entries:,
      pay_with_tokens: tokens,
    )),
    place: support.skyplot_place(),
  )
}

/// Whether the outs settle the intent with nothing written.
fn settled_with_nothing(outs outs: List(Out)) -> Bool {
  path_unlock_support.asked(outs:) == []
  && driver.all_frames(outs) == []
  && list.contains(
    outs,
    character_rule.ToLink(link_message.Settled(seq: 1, frames: [])),
  )
}

pub fn edit_mode_and_prop_reports_change_nothing_test() {
  use <- owned_test.run(60_000)
  let lamp = standing(1_099_511_627_776, 0.0, None)
  let #(state, rules) = owning(decor: [lamp], credits_held: 100_000)
  let report = fn(decor_id, info, status) {
    housing_decor_asked.HousingDecorPropReport(HousingDecorPropReport(
      residence_realm: realm,
      residence_id:,
      decor_id:,
      housing_decor_info_id: info,
      state: status,
      position_x: 0,
      position_y: 0,
      position_z: 0,
      rotation_x: 0,
      rotation_y: 0,
      rotation_z: 0,
      rotation_w: float32.to_bits(1.0),
    ))
  }
  let edit = fn(enabled) {
    housing_decor_asked.HousingEditMode(HousingEditMode(
      residence_realm: realm,
      residence_id:,
      enabled:,
    ))
  }
  let plot = support.skyplot_place()
  [
    #(edit(1), plot, "edit mode on"),
    #(edit(0), plot, "edit mode off"),
    #(report(lamp.decor_id, 27, 0), plot, "a decor's prop"),
    #(report(residence_id, 0, 0), plot, "the outside door"),
    #(report(0x8000000000000009, 0, 0), plot, "the inside door"),
    #(report(0, 0, 2), plot, "a part of the house"),
    #(report(77, 27, 2), plot, "an id the server does not know"),
    #(report(lamp.decor_id, 27, 0), support.join_place(), "away from the plot"),
  ]
  |> list.each(fn(row) {
    let #(asked, place, reason) = row
    let #(after, outs) = asks(state:, rules:, asked:, place:)
    assert settled_with_nothing(outs:) as reason
    assert after.decor == [lamp] as reason
  })
}

pub fn a_refused_move_sends_the_stored_place_back_test() {
  use <- owned_test.run(60_000)
  let a = standing(1_099_511_627_776, 0.0, None)
  let b = standing(1_099_511_627_777, 1.0, Some(a.decor_id))
  let c = standing(1_099_511_627_778, 2.0, None)
  let #(state, rules) = owning(decor: [a, b, c], credits_held: 200_000)
  // 101 is above the highest a decor stands.
  let high =
    decor_entry.DecorEntry(..stood_entry(a), position_y: float32.to_bits(101.0))
  let moved_a = standing(a.decor_id, 5.0, None)
  let #(after, outs) =
    changes(state:, rules:, operation: 1, entries: [high], tokens: [0])
  assert path_unlock_support.asked(outs:) == []
  assert driver.all_frames(outs)
    == [result_frame(20), decor_frame([stood_entry(a)])]
    as "refused by the rule: the stored entry goes back"
  assert after.decor == [a, b, c]

  // The same decor accepted then refused, and refused then accepted: what is sent back is the
  // place the save left it at.
  list.each(
    [
      [stood_entry(moved_a), high],
      [high, stood_entry(moved_a)],
    ],
    fn(entries) {
      let #(asking, outs) =
        changes(
          state:,
          rules:,
          operation: 1,
          entries:,
          tokens: list.map(entries, fn(_) { 0 }),
        )
      assert path_unlock_support.asked(outs:)
        == [
          store.Decor(
            store.SaveDecor(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              residence_id:,
              added: [],
              changed: [moved_a],
              removed: [],
              currencies: [],
              account_currencies: [],
            ),
          ),
        ]
      let #(after, told) =
        answered(state: asking, rules:, outcome: saved(added: []))
      assert driver.all_frames(told)
        == [
          decor_frame([stood_entry(moved_a)]),
          result_frame(20),
          decor_frame([stood_entry(moved_a)]),
        ]
      assert after.decor == [moved_a, b, c]
    },
  )

  // A save rolled back: A is crated, which unlinks B, C is coloured for money and one entry is
  // refused. Every decor the message tried to change is sent as it is held, and nothing is paid.
  let crating =
    decor_entry.DecorEntry(..entry(27, a.decor_id, 0), decor_type: 0)
  let colouring = decor_entry.DecorEntry(..stood_entry(c), color_shift_id: 2)
  let refused_b =
    decor_entry.DecorEntry(..stood_entry(b), position_y: float32.to_bits(101.0))
  let #(asking, _) =
    changes(
      state:,
      rules:,
      operation: 1,
      entries: [
        crating,
        colouring,
        refused_b,
      ],
      tokens: [0, 0, 0],
    )
  list.each(
    [store.DecorNotSaved, store.DecorRefused("a_constraint")],
    fn(answer) {
      let #(after, told) =
        answered(
          state: asking,
          rules:,
          outcome: character_ask.Answered(ForDecor(answer)),
        )
      assert driver.all_frames(told)
        == [
          result_frame(1),
          result_frame(20),
          decor_frame([stood_entry(b)]),
          decor_frame([stood_entry(a), stood_entry(c)]),
        ]
      assert after.decor == [a, b, c]
      assert currency.held(
          currencies: after.currencies,
          currency_type_id: credits,
        )
        == 200_000
        as "no money moves"
    },
  )
}
