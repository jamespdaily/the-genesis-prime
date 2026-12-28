//// The character the decor rules are tested on (`genesis_prime/character/residence/decor`): one
//// on its own plot with money and no decor, the decor it may hold, and the entries of 0x050B it
//// sends (`opcode.0x50b`, `opcode.0x4de.decor_entry`).

import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{type Outcome}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/item/wearer
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/decor.{
  type At, type Judged, At, Judged, Refusal,
}
import genesis_prime/data/message/client_request
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/message/housing_decor_asked.{type HousingDecorAsked}
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport,
}
import genesis_prime/data/message/housing_plug_update.{
  type HousingPlugUpdate, HousingPlugUpdate,
}
import genesis_prime/data/table/id.{ClassId, HousingDecorInfoId, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store.{
  type HeldDecor, type HeldResidence, type PlacedType, type Placement,
  DecorPosition, DecorRotation, HeldAccountCurrency, HeldAchievement,
  HeldCurrency, HeldDecor, HeldResidence, HousedResidence, Placement,
}
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{type Option, None, Some}
import shared/spell/ability_book_support
import support/character_rule_driver_support as driver
import support/decor_entry_support
import support/facts_support
import support/quest_support

pub const realm = 3

pub const residence_id = 9

pub const credits = 1

pub const renown = 2

pub const winterfest = 9

pub const service_token = 9

pub const purse = 1_000_000

/// The player's residence with the Construction Yard on its house plot.
pub fn yard() -> HeldResidence {
  HeldResidence(residence_id:, housing_property_info_id: 35)
}

/// The player's residence with the house of this plug.
pub fn housed(plug: Int) -> HeldResidence {
  HousedResidence(
    residence_id:,
    housing_property_info_id: 35,
    house_plug_item_id: plug,
  )
}

/// A character at the faction, holding the achievements, on its own plot, holding no decor,
/// with a purse of 1,000,000 of each currency and 5 service tokens, under the limit of 1,000.
pub fn at_with(
  tables tables: table_store.Tables,
  faction_id faction_id: Int,
  achievements achievements: List(Int),
) -> At {
  At(
    residence: Some(yard()),
    realm_id: realm,
    on_plot: True,
    decor: [],
    currencies: currency.from_held(held: [
      HeldCurrency(currency_type_id: credits, amount: purse),
      HeldCurrency(currency_type_id: renown, amount: purse),
      HeldCurrency(currency_type_id: winterfest, amount: purse),
    ]),
    account_currencies: account_currency.from_held(held: [
      HeldAccountCurrency(account_currency_type_id: service_token, amount: 5),
    ]),
    owned_limit: 1000,
    placed_limits: decor.PlacedLimits(inside: 500, outside: 500),
    wearer: wearer.of(
      tables:,
      faction_id:,
      level: 50,
      race_id: RaceId(1),
      class_id: ClassId(1),
      path: 0,
      gender: 0,
      world_id: 1229,
      zone: 1136,
      items: [],
      materials: [],
      tradeskills: [],
      achievements: list.map(achievements, fn(achievement_id) {
        HeldAchievement(
          achievement_id:,
          word_a: 1,
          word_b: 0,
          completed_filetime: 132_000_000_000_000_000,
        )
      }),
      loadout: ability_book_support.loadout_of(tables:, class_id: 1),
      open_sets: [],
    ),
    quests: quest_support.view_of(rows: []),
  )
}

/// `at_with` for an Exile (faction 167) with no achievement.
pub fn at(tables tables: table_store.Tables) -> At {
  at_with(tables:, faction_id: 167, achievements: [])
}

/// An entry as HousingLib.PurchaseDecorIntoCrate writes it: the residence, decor id 0, the crate
/// type, the info id and the colour, and no place.
pub fn entry(info info: Int, colour colour: Int) -> DecorEntry {
  decor_entry_support.crate_entry(
    realm:,
    residence_id:,
    decor_id: 0,
    info:,
    colour:,
  )
}

pub fn held(decor_id decor_id: Int, info info: Int) -> HeldDecor {
  HeldDecor(
    decor_id:,
    housing_decor_info_id: HousingDecorInfoId(info),
    color_shift_id: 0,
    placed: None,
  )
}

/// Where a decor stands at this x and height on plot 0, with no turn, scale 1 and no link.
pub fn placement(
  placed_type placed_type: PlacedType,
  x x: Float,
  y y: Float,
) -> Placement {
  Placement(
    placed_type:,
    mannequin_word: 0,
    plot_index: 0,
    scale: 1.0,
    position: DecorPosition(x:, y:, z: 0.0),
    rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
    parent_decor_id: None,
  )
}

/// What a message of `operation` with these entries gives, none paid with a token.
pub fn judged(
  tables tables: table_store.Tables,
  at at: At,
  operation operation: Int,
  entries entries: List(DecorEntry),
) -> Judged {
  decor.judge(
    tables:,
    at:,
    operation:,
    entries:,
    pay_with_tokens: list.map(entries, fn(_) { 0 }),
  )
}

/// A message whose one refused entry leaves nothing to change, the decor of `decor_id` sent
/// again as it is stored.
pub fn refused(code code: Int, decor_id decor_id: Option(Int)) -> Judged {
  Judged(change: None, refusals: [Refusal(code:, decor_id:)])
}

/// The player's intent about its decor, read by the unit at `place`.
pub fn asks(
  state state: State,
  rules rules: Rules,
  asked asked: HousingDecorAsked,
  place place: Place,
) -> #(State, List(Out)) {
  intends(
    state:,
    rules:,
    intent: intent_character.AfterUnit(client_request.HousingDecor(asked:)),
    place:,
  )
}

/// Any intent of the player's, read by the unit at `place`.
pub fn intends(
  state state: State,
  rules rules: Rules,
  intent intent: intent_character.Intent,
  place place: Place,
) -> #(State, List(Out)) {
  let facts = unit_facts.Facts(..facts_support.none(), place:)
  intends_with(state:, rules:, intent:, facts:)
}

/// Any intent of the player's, read by the unit with these facts.
pub fn intends_with(
  state state: State,
  rules rules: Rules,
  intent intent: intent_character.Intent,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Forwarded(seq: 1, intent:, facts:),
  ])
}

/// The client's 0x04E6, read by the unit of a player on its plot.
pub fn reports(
  state state: State,
  rules rules: Rules,
  report report: HousingDecorPropReport,
) -> #(State, List(Out)) {
  asks(
    state:,
    rules:,
    asked: housing_decor_asked.HousingDecorPropReport(report),
    place: world_entry_support.skyplot_place(),
  )
}

/// The messages the outs tell the map, in order.
pub fn told(outs: List(Out)) -> List(map_message.CharacterTold) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.ToUnit(unit_message.TellMap(told:, ..)) -> Ok(told)
      _ -> Error(Nil)
    }
  })
}

/// The store's answer to a saved change of decor or plugs.
pub fn saved() -> Outcome {
  character_ask.Answered(store.ForDecor(store.DecorSaved(added: [])))
}

/// A removal of the house plot's plug as the client sends it: operation 2, with no plug, facing
/// or cost (`opcode.0x510`).
pub fn removal(
  realm realm: Int,
  residence_id residence_id: Int,
) -> HousingPlugUpdate {
  HousingPlugUpdate(
    ..plug_placement(realm:, residence_id:, plug: 0, price: 0),
    plug_facing: 0,
    operation: 2,
  )
}

/// The map's answer that the prop of `decor_id` stands as the unit `unit_id`.
pub fn prop_stood(
  state state: State,
  decor_id decor_id: Int,
  unit_id unit_id: Int,
) -> character_message.Message {
  character_message.Event(
    from: state.unit,
    facts: facts_support.none(),
    event: character_message.MapAnswered(answer: map_answer.PropStood(
      decor_id:,
      unit_id:,
    )),
  )
}

/// The store's answer, and the unit's applying of every copy it brings.
pub fn answered(
  state state: State,
  rules rules: Rules,
  outcome outcome: Outcome,
) -> #(State, List(Out)) {
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [character_message.Answered(outcome)])
  let #(state, applied) = driver.applied_each(state:, rules:, outs:)
  #(state, list.append(outs, applied))
}

/// A placement of `plug` on the house plot (HousingPlotInfo 165) as the client sends it for a
/// plug of one money cost of `price` copper (`opcode.0x510`).
pub fn plug_placement(
  realm realm: Int,
  residence_id residence_id: Int,
  plug plug: Int,
  price price: Int,
) -> HousingPlugUpdate {
  let none = <<0:size(160)>>
  HousingPlugUpdate(
    residence_realm: realm,
    residence_id:,
    plot_info_id: 165,
    plug_item_id: plug,
    plug_facing: 4,
    unused: 0,
    operation: 1,
    contribution_0: <<price:size(32)-little, 0:size(128)>>,
    contribution_1: none,
    contribution_2: none,
    contribution_3: none,
    contribution_4: none,
  )
}
