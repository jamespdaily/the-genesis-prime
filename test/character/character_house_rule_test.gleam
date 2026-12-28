//// A home owner buys, replaces and removes the house of the house plot, from the client's
//// intent to what the character asks the store and tells the client and its map
//// (genesis_prime/character/character_rule, genesis_prime/character/residence/house). Expected
//// values come from these places.
//// - `opcode.0x510`: operation 1 places or replaces a plug, 2 removes it, 4 pays into it; the
////   first four bytes of each of the five contributions are that cost row's price; a removal
////   sends plug 0, facing 0 and no contribution.
//// - `opcode.0x525`, `opcode.0x508`: kind 0 asks for the plug list; the client reads an entry's
////   plug id alone.
//// - `0x1404b72b0`: what the client checks before it sends a placement.
//// - `opcode.0x536`: the refusal codes; no 0x053B is sent, since state 4 on a standing house
////   makes the client refuse every later placement.
//// - HousingPlugItem 295 costs 1 copper, 367 2,500 and 291 3,000,000 (HousingContributionInfo
////   of type 1); 80, 83, 86, 291 to 299, 367, 530, 534, 543, 554 and 557 are listed. 125 has no
////   HousingBuild row, 531 is the Construction Yard.
//// - HousingPlotInfo 165 is the house plot (index 0, WorldSocket 1159), 166 the next plot.
//// - HousingPlugItem's worldIdPlug02: 295 is World 1829, 367 1995, 531 3281.
//// - Client text 581200: every decor on the plot returns to the crate on a replace or removal.
////   A decor below -60 from the plot's height is inside the house (GameFormula 1099).

import character/world_entry_support as support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/residence/decor
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_request
import genesis_prime/data/message/housing_decor.{HousingDecor}
import genesis_prime/data/message/housing_plot.{type HousingPlot}
import genesis_prime/data/message/housing_plots
import genesis_prime/data/message/housing_plug_asked
import genesis_prime/data/message/housing_plug_update.{
  type HousingPlugUpdate, HousingPlugUpdate,
}
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/housing_vendor_entry.{HousingVendorEntry}
import genesis_prime/data/message/housing_vendor_list.{HousingVendorList}
import genesis_prime/data/message/housing_vendor_list_request.{
  HousingVendorListRequest,
}
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type HeldDecor, type HeldResidence, CurrencyChange, DecorPosition, ForDecor,
  FreeDecor, HeldDecor, Placement,
}
import genesis_prime/shared/creature/static_object
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{type Option, None, Some}
import support/character_rule_driver_support as driver
import support/decor_rule_support
import support/path_unlock_support
import tools/owned_test

const residence_id = 9

const realm = 1

const credits = 1

const socket = 1159

const purse = 100_000

/// A medic in the world holding this residence, with this many credits and this decor.
fn owning(
  residence residence: HeldResidence,
  credits_held credits_held: Int,
  decor decor: List(HeldDecor),
) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(
    State(
      ..player.character,
      residence: Some(residence),
      decor:,
      currencies: currency.from_held(held: [
        store.HeldCurrency(currency_type_id: credits, amount: credits_held),
      ]),
    ),
    rules,
  )
}

/// The player's order about its plug, read by the unit at `place`.
fn sends_from(
  state state: State,
  rules rules: Rules,
  order order: HousingPlugUpdate,
  place place: Place,
) -> #(State, List(Out)) {
  decor_rule_support.intends(
    state:,
    rules:,
    intent: intent_character.AfterUnit(
      client_request.HousingPlug(asked: housing_plug_asked.HousingPlugUpdate(
        order,
      )),
    ),
    place:,
  )
}

/// `sends_from` the player's plot.
fn sends(
  state state: State,
  rules rules: Rules,
  order order: HousingPlugUpdate,
) -> #(State, List(Out)) {
  sends_from(state:, rules:, order:, place: support.skyplot_place())
}

const no_contribution = <<0:size(160)>>

/// A placement as the client sends it for a plug of one money cost.
fn order(plug plug: Int, price price: Int) -> HousingPlugUpdate {
  decor_rule_support.plug_placement(realm:, residence_id:, plug:, price:)
}

fn money_frame(total: Int) -> Frame {
  currency.changed_frame(currency_type_id: credits, total:)
}

/// The save the change of the house plot's plug asks of the store.
fn save_of(
  state state: State,
  rules rules: Rules,
  known known: Option(Int),
  plug plug: Option(Int),
  changed changed: List(HeldDecor),
  currencies currencies: List(store.CurrencyChange),
) -> store.Request {
  store.Decor(store.SaveHousePlug(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    residence_id:,
    plot_index: 0,
    known:,
    plug:,
    changed:,
    currencies:,
  ))
}

fn paid(held held: Int, after after: Int) -> List(store.CurrencyChange) {
  [CurrencyChange(currency_type_id: credits, held:, after:)]
}

/// What the outs tell the map about plugs.
fn plugs_told(outs: List(Out)) -> List(List(static_object.Plug)) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.TellMap(told: map_message.StandPlugs(plugs:, ..), ..)) ->
        Ok(plugs)
      _ -> Error(Nil)
    }
  })
}

/// The ids of the messages the outs send the client, in order.
fn ids(outs: List(Out)) -> List(Int) {
  list.map(driver.all_frames(outs), fn(frame) { frame.message_id })
}

/// The plug, facing, build state and stage of the house plot in the one 0x04E1 of the outs.
fn house_plot_told(outs: List(Out)) -> HousingPlot {
  let assert [message] =
    support.housing_plots_of(frames: driver.all_frames(outs))
    as "one 0x04E1"
  let assert [plot, ..] = message.plots
  plot
}

fn parts_told(outs: List(Out)) -> List(Int) {
  let assert [message] =
    support.housing_residences_of(frames: driver.all_frames(outs))
    as "one 0x04DF"
  let assert [record] = message.residences
  [
    record.residence_info_id,
    record.wallpaper_info_id,
    record.entryway_decor_info_id,
    record.roof_decor_info_id,
    record.door_decor_info_id,
  ]
}

pub fn the_plug_list_names_the_listed_house_designs_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    owning(residence: decor_rule_support.yard(), credits_held: purse, decor: [])
  let listed = [
    80, 83, 86, 291, 292, 293, 294, 295, 296, 297, 298, 299, 367, 530, 534, 543,
    554, 557,
  ]
  [
    #(
      0,
      list.map(listed, fn(plug) {
        HousingVendorEntry(
          unread_1: 0,
          plug_item_id: plug,
          unread_3: 0,
          unread_4: 0,
        )
      }),
      "the plug list",
    ),
    #(1, [], "another kind"),
  ]
  |> list.each(fn(row) {
    let #(kind, entries, reason) = row
    let #(_, outs) =
      decor_rule_support.intends(
        state:,
        rules:,
        intent: intent_character.AfterUnit(
          client_request.HousingPlug(
            asked: housing_plug_asked.HousingVendorListRequest(
              HousingVendorListRequest(
                residence_realm: realm,
                residence_id:,
                kind:,
              ),
            ),
          ),
        ),
        place: support.skyplot_place(),
      )
    assert driver.all_frames(outs)
      == [
        Frame(
          message_id: housing_vendor_list.message_id,
          body: bit_stream.must(
            HousingVendorList(entries:, kind:),
            housing_vendor_list.encode,
          ),
        ),
      ]
      as reason
    assert path_unlock_support.asked(outs:) == [] as reason
  })
}

pub fn choosing_a_design_charges_its_price_and_stands_it_test() {
  use <- owned_test.run(60_000)
  [#(295, 1, 1829), #(367, 2500, 1995)]
  |> list.each(fn(row) {
    let #(plug, price, world_id) = row
    let #(state, rules) =
      owning(
        residence: decor_rule_support.yard(),
        credits_held: purse,
        decor: [],
      )
    let #(asking, outs) = sends(state:, rules:, order: order(plug:, price:))
    assert path_unlock_support.asked(outs:)
      == [
        save_of(
          state:,
          rules:,
          known: None,
          plug: Some(plug),
          changed: [],
          currencies: paid(held: purse, after: purse - price),
        ),
      ]
      as "one save of the plug and the money"
    assert driver.all_frames(outs) == [] as "nothing is told before the answer"

    let #(after, told) =
      decor_rule_support.answered(
        state: asking,
        rules:,
        outcome: decor_rule_support.saved(),
      )
    assert ids(told)
      == [
        0x0919,
        housing_residences.message_id,
        housing_plots.message_id,
      ]
      as "the money, the residence, the plots, and no 0x053B"
    assert list.first(driver.all_frames(told)) == Ok(money_frame(purse - price))
    let plot = house_plot_told(told)
    assert #(plot.plug_item_id, plot.build_state, plot.build_stage)
      == #(plug, 4, 0)
    assert plugs_told(told)
      == [[static_object.Plug(world_socket_id: socket, world_id:)]]
      as "the map is told the new building"
    assert after.residence == Some(decor_rule_support.housed(plug))
      && after.asking == None
    assert currency.held(
        currencies: after.currencies,
        currency_type_id: credits,
      )
      == purse - price
  })
  // A save the store did not make changes nothing and answers 35.
  let #(state, rules) =
    owning(residence: decor_rule_support.yard(), credits_held: purse, decor: [])
  let #(asking, _) = sends(state:, rules:, order: order(plug: 295, price: 1))
  let #(after, told) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(ForDecor(store.DecorNotSaved)),
    )
  assert driver.all_frames(told) == [decor.result_frame(code: 35)]
  assert plugs_told(told) == []
  assert after.residence == Some(decor_rule_support.yard())
    && after.asking == None
}

pub fn a_plug_change_the_server_cannot_take_is_refused_with_its_code_test() {
  use <- owned_test.run(60_000)
  let good = order(plug: 295, price: 1)
  let at_plot = support.skyplot_place()
  let inside =
    start_place.moved(
      place: at_plot,
      x: start_place.x(at_plot),
      y: -800.0,
      z: start_place.z(at_plot),
    )
  let price_elsewhere =
    HousingPlugUpdate(..good, contribution_0: no_contribution, contribution_1: <<
      1:size(32)-little,
      0:size(128),
    >>)
  [
    #(
      "a plug with no build",
      order(plug: 125, price: 0),
      decor_rule_support.yard(),
      at_plot,
      33,
    ),
    #(
      "the yard itself",
      order(plug: 531, price: 0),
      decor_rule_support.housed(295),
      at_plot,
      33,
    ),
    #(
      "a plot that is not the house plot",
      HousingPlugUpdate(..good, plot_info_id: 166),
      decor_rule_support.yard(),
      at_plot,
      33,
    ),
    #(
      "too little money",
      order(plug: 291, price: 3_000_000),
      decor_rule_support.yard(),
      at_plot,
      34,
    ),
    #(
      "another price",
      order(plug: 295, price: 2),
      decor_rule_support.yard(),
      at_plot,
      35,
    ),
    #(
      "a price in another contribution",
      price_elsewhere,
      decor_rule_support.yard(),
      at_plot,
      35,
    ),
    #(
      "the plug already there",
      good,
      decor_rule_support.housed(295),
      at_plot,
      35,
    ),
    #("a player inside", good, decor_rule_support.yard(), inside, 35),
    #(
      "a payment into a plug",
      HousingPlugUpdate(..good, operation: 4),
      decor_rule_support.yard(),
      at_plot,
      35,
    ),
    #(
      "an operation the client has none of",
      HousingPlugUpdate(..good, operation: 7),
      decor_rule_support.yard(),
      at_plot,
      35,
    ),
    #(
      "a facing the client places no house with",
      HousingPlugUpdate(..good, plug_facing: 2),
      decor_rule_support.yard(),
      at_plot,
      35,
    ),
    #(
      "a removal with no house",
      decor_rule_support.removal(realm:, residence_id:),
      decor_rule_support.yard(),
      at_plot,
      35,
    ),
    #(
      "a removal that names a facing",
      HousingPlugUpdate(
        ..decor_rule_support.removal(realm:, residence_id:),
        plug_facing: 4,
      ),
      decor_rule_support.housed(295),
      at_plot,
      35,
    ),
    #(
      "a removal from inside",
      decor_rule_support.removal(realm:, residence_id:),
      decor_rule_support.housed(295),
      inside,
      35,
    ),
    #(
      "another residence's id",
      HousingPlugUpdate(..good, residence_id: 10),
      decor_rule_support.yard(),
      at_plot,
      38,
    ),
    #(
      "not on their own plot",
      good,
      decor_rule_support.yard(),
      support.join_place(),
      14,
    ),
  ]
  |> list.each(fn(row) {
    let #(reason, asked, residence, place, code) = row
    let #(state, rules) = owning(residence:, credits_held: purse, decor: [])
    let #(after, outs) = sends_from(state:, rules:, order: asked, place:)
    assert driver.all_frames(outs) == [decor.result_frame(code:)] as reason
    assert path_unlock_support.asked(outs:) == [] as reason
    assert plugs_told(outs) == [] as reason
    assert after.residence == Some(residence) && after.asking == None as reason
  })
}

pub fn a_second_order_of_the_standing_design_charges_nothing_test() {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    owning(residence: decor_rule_support.yard(), credits_held: purse, decor: [])
  let #(asking, _) = sends(state:, rules:, order: order(plug: 295, price: 1))
  let #(stood, _) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: decor_rule_support.saved(),
    )
  let #(after, outs) =
    sends(state: stood, rules:, order: order(plug: 295, price: 1))
  assert path_unlock_support.asked(outs:) == []
  assert driver.all_frames(outs) == [decor.result_frame(code: 35)]
  assert currency.held(currencies: after.currencies, currency_type_id: credits)
    == purse - 1
}

/// A character that ends with no save of its own is logged in at the last place saved. A change
/// of the house is taken only outside it, so the place saved with the change is outside, and no
/// login arrives where the replaced house's rooms were.
pub fn a_saved_change_of_the_house_saves_the_players_place_test() {
  use <- owned_test.run(60_000)
  let housed = decor_rule_support.housed(295)
  [
    #(decor_rule_support.yard(), order(plug: 295, price: 1), "a build"),
    #(housed, order(plug: 367, price: 2500), "a replace"),
    #(housed, decor_rule_support.removal(realm:, residence_id:), "a removal"),
  ]
  |> list.each(fn(row) {
    let #(residence, order, reason) = row
    let #(state, rules) = owning(residence:, credits_held: purse, decor: [])
    let #(asking, asked) = sends(state:, rules:, order:)
    assert place_asks(asked) == 0 as reason
    let #(_, refused) =
      decor_rule_support.answered(
        state: asking,
        rules:,
        outcome: character_ask.Answered(ForDecor(store.DecorNotSaved)),
      )
    assert place_asks(refused) == 0 as reason
    let #(_, saved) =
      decor_rule_support.answered(
        state: asking,
        rules:,
        outcome: decor_rule_support.saved(),
      )
    assert place_asks(saved) == 1 as reason
  })
}

/// How often the outs ask the unit for the place the next save stores.
fn place_asks(outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      ToUnit(unit_message.ReportNow(..)) -> True
      _ -> False
    }
  })
}

/// A decor placed on the plot index at this height, linked to `parent`.
fn placed(
  decor_id decor_id: Int,
  plot plot: Int,
  height height: Float,
  parent parent: Option(Int),
) -> HeldDecor {
  HeldDecor(
    decor_id:,
    housing_decor_info_id: HousingDecorInfoId(27),
    color_shift_id: 0,
    placed: Some(
      Placement(
        ..decor_rule_support.placement(placed_type: FreeDecor, x: 0.0, y: 0.0),
        plot_index: plot,
        position: DecorPosition(x: 2.0, y: height, z: 3.0),
        parent_decor_id: parent,
      ),
    ),
  )
}

fn crated(decor: HeldDecor) -> HeldDecor {
  HeldDecor(..decor, placed: None)
}

fn unlinked(decor: HeldDecor) -> HeldDecor {
  let assert Some(placement) = decor.placed
  HeldDecor(
    ..decor,
    placed: Some(Placement(..placement, parent_decor_id: None)),
  )
}

pub fn replacing_a_house_crates_the_decor_of_the_house_plot_test() {
  use <- owned_test.run(60_000)
  let outside = placed(decor_id: 1001, plot: 0, height: 0.5, parent: None)
  let inside =
    placed(decor_id: 1002, plot: 0x7fffffff, height: -100.0, parent: None)
  let elsewhere = placed(decor_id: 1003, plot: 1, height: 0.5, parent: None)
  let in_the_crate =
    crated(placed(decor_id: 1004, plot: 0, height: 0.5, parent: None))
  // On another plot, linked to a decor of the house plot: it stays, unlinked.
  let child = placed(decor_id: 1005, plot: 2, height: 0.5, parent: Some(1001))
  let #(state, rules) =
    owning(
      residence: decor_rule_support.housed(295),
      credits_held: purse,
      decor: [outside, inside, elsewhere, in_the_crate, child],
    )
  let changed = [crated(outside), crated(inside), unlinked(child)]
  let #(asking, outs) =
    sends(state:, rules:, order: order(plug: 367, price: 2500))
  assert path_unlock_support.asked(outs:)
    == [
      save_of(
        state:,
        rules:,
        known: Some(295),
        plug: Some(367),
        changed:,
        currencies: paid(held: purse, after: purse - 2500),
      ),
    ]
  let #(after, told) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: decor_rule_support.saved(),
    )
  assert ids(told)
    == [
      0x0919,
      housing_decor.message_id,
      housing_residences.message_id,
      housing_plots.message_id,
    ]
  let assert [_, decor_frame, ..] = driver.all_frames(told)
  let assert Ok(HousingDecor(decor: entries, ..)) =
    housing_decor.decode(decor_frame.body)
  assert list.map(entries, fn(entry) { #(entry.decor_id, entry.decor_type) })
    == [#(1001, 0), #(1002, 0), #(1005, 4)]
    as "the two are in the crate and the third stands where it did"
  assert after.decor
    == [
      crated(outside),
      crated(inside),
      elsewhere,
      in_the_crate,
      unlinked(child),
    ]
}

pub fn removing_the_house_puts_the_construction_yard_back_test() {
  use <- owned_test.run(60_000)
  let lamp = placed(decor_id: 1001, plot: 0, height: 0.5, parent: None)
  let #(state, rules) =
    owning(
      residence: decor_rule_support.housed(295),
      credits_held: purse,
      decor: [lamp],
    )
  let #(asking, outs) =
    sends(
      state:,
      rules:,
      order: decor_rule_support.removal(realm:, residence_id:),
    )
  assert path_unlock_support.asked(outs:)
    == [
      save_of(
        state:,
        rules:,
        known: Some(295),
        plug: None,
        changed: [crated(lamp)],
        currencies: [],
      ),
    ]
    as "no refund"
  let #(after, told) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: decor_rule_support.saved(),
    )
  assert ids(told)
    == [
      housing_decor.message_id,
      housing_residences.message_id,
      housing_plots.message_id,
    ]
  assert house_plot_told(told).plug_item_id == 531
  assert parts_told(told) == [0, 0, 0, 0, 0]
  assert plugs_told(told)
    == [[static_object.Plug(world_socket_id: socket, world_id: 3281)]]
  assert after.residence == Some(decor_rule_support.yard())
}
