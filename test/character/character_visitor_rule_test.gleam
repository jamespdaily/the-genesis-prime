//// A visitor on another player's plot, as the character's rule holds it: what its entry is
//// sent, what it may change, what its client's reports stand, and what a read of the home
//// that gets no answer leaves. Expected values come from these places.
//// - `housing.entry_order`, `opcode.0x4df.foreign`: the client keeps a home by its property's
////   map zone, one for every home of the Skyplot, so a visitor is sent the visited home alone.
//// - `opcode.0x4e6.visitor`: the client reports the props and doors of any home it holds, and
////   a removal reported by a visitor does not mean the decor is gone.
//// - `HousingLib.HousingResult.visit`: 23 is the visit that failed, 26 "residence is private"
////   and 27 "is ignoring you", each with the owner's name; 38 is another's residence and 14 a
////   change from off the plot (`HousingLib.HousingResult`).
//// - Sending out a visitor who may no longer enter is a marked guess (another server does it);
////   who may enter is `privacy.may_enter`, on the plot as at the press.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/friendship
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/house
import genesis_prime/character/residence/visit
import genesis_prime/character/world_entry
import genesis_prime/data/message/action_bar_shortcuts
import genesis_prime/data/message/client_request
import genesis_prime/data/message/float32
import genesis_prime/data/message/friend_window_asked
import genesis_prime/data/message/housing_basics
import genesis_prime/data/message/housing_decor
import genesis_prime/data/message/housing_decor_asked
import genesis_prime/data/message/housing_decor_crate_all.{HousingDecorCrateAll}
import genesis_prime/data/message/housing_decor_item_use.{HousingDecorItemUse}
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport, HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/data/message/housing_plots
import genesis_prime/data/message/housing_plug_asked
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/housing_visit_asked
import genesis_prime/data/message/neighbour_level.{Normal, Roommate}
import genesis_prime/data/message/residence_privacy_level.{
  NeighborsOnly, Private, Public, RoommatesOnly,
}
import genesis_prime/data/message/residence_privacy_request.{
  ResidencePrivacyRequest,
}
import genesis_prime/data/table/id.{HousingDecorInfoId, Item2Id}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldDecor, FreeDecor, HeldDecor, HomeRead, NoOwner,
}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/friendship/neighbour_tell
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import support/character_rule_driver_support as driver
import support/decor_entry_support
import support/decor_rule_support
import support/facts_support
import support/friendship_support
import support/game_connection_support
import support/house_door_support
import support/item_builder
import support/neighbour_support
import support/own_status_support
import support/path_unlock_support
import support/visit_support
import tools/owned_test

/// A decor of HousingDecorInfo 49 standing on plot 0 of the visited home, stored as the chair
/// whose report `decor_entry_support.chair_report` is.
fn a_prop() -> HeldDecor {
  HeldDecor(
    decor_id: 1_099_511_627_776,
    housing_decor_info_id: HousingDecorInfoId(49),
    color_shift_id: 0,
    placed: Some(
      store.Placement(
        ..decor_rule_support.placement(placed_type: FreeDecor, x: 0.0, y: 0.0),
        position: store.DecorPosition(x: 10.0, y: 0.5, z: 20.0),
      ),
    ),
  )
}

fn prop_report(
  residence_id residence_id: Int,
  state state: Int,
  x x: Float,
) -> HousingDecorPropReport {
  HousingDecorPropReport(
    ..decor_entry_support.chair_report(
      realm: 1,
      residence_id:,
      decor_id: a_prop().decor_id,
      state:,
    ),
    position_x: float32.to_bits(x),
  )
}

fn entry_of_the_home(
  rules: Rules,
  residence: store.HeldResidence,
  held: List(HeldDecor),
) -> List(Frame) {
  list.append(
    house.frames(
      tables: rules.tables,
      realm_id: rules.realm_id,
      owner: 43,
      residence:,
    ),
    decor.entry_frames(realm_id: rules.realm_id, residence:, decor: held),
  )
}

pub fn a_visitors_entry_sends_the_visited_home_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, rules) = visit_support.a_resident()
  let yard = visit_support.yard()
  let visiting = visit_support.entering(state, yard)
  let #(_, asked) =
    world_entry_support.rejoin_asked(
      character: visiting,
      entered: unit,
      landing: visit_support.arrival(),
    )
  let assert [plugs] =
    list.filter_map(asked, fn(effect) {
      case effect {
        world_entry.AskMap(message: map_message.Join(plugs:, ..), ..) ->
          Ok(plugs)
        _ -> Error(Nil)
      }
    })
  assert plugs == [house.building(tables: rules.tables, residence: yard)]
    as "the map stands the visited home's building"
  let #(joined, _, effects) =
    world_entry_support.rejoined_at(
      character: visiting,
      entered: unit,
      landing: visit_support.arrival(),
    )
  let burst = world_entry_support.frames_of(effects)
  let sent = list.map(burst, fn(frame) { frame.message_id })
  assert !list.any(
    [
      housing_residences.message_id,
      housing_plots.message_id,
      housing_decor.message_id,
    ],
    list.contains(sent, _),
  )
    as "nothing of any home's house or decor is in the burst"
  let assert [basics] =
    list.filter_map(burst, fn(frame) {
      case frame.message_id == housing_basics.message_id {
        True -> housing_basics.decode(frame.body) |> result.replace_error(Nil)
        False -> Error(Nil)
      }
    })
  assert basics.residence_id == visit_support.own_id
    as "the visitor's own residence id"
  assert list.contains(sent, action_bar_shortcuts.message_id)
    as "the housing bar"
  // The stay's first read of the home.
  let #(asking, outs) = visit_support.fired(joined, rules:)
  assert path_unlock_support.asked(outs)
    == [
      store.Homes(store.ReadHome(
        residence_id: visit_support.visited_id,
        reader: state.character_id,
        rows: store.EveryRow,
      )),
    ]
  let read = fn(answer) {
    visit_support.answered(state: asking, rules:, answer:)
  }
  let held = [a_prop()]
  let #(_, outs) =
    read(HomeRead(
      home: visit_support.home(yard),
      ignored: False,
      level: residence_privacy_level.Public,
      link: None,
      decor: held,
    ))
  assert driver.all_frames(outs) == entry_of_the_home(rules, yard, held)
    as "the home, its owner's id, and its placed decor"
  assert decor_rule_support.told(outs) == []
    as "the building the map stands is the home's still"
  let housed = visit_support.housed()
  let #(_, outs) =
    read(
      HomeRead(
        home: visit_support.home(housed),
        ignored: False,
        level: residence_privacy_level.Public,
        link: None,
        decor: [],
      ),
    )
  assert driver.all_frames(outs) == entry_of_the_home(rules, housed, [])
  assert decor_rule_support.told(outs)
    == [
      map_message.StandPlugs(unit: asking.unit, plugs: [
        house.building(tables: rules.tables, residence: housed),
      ]),
    ]
    as "a house built since the burst is stood"
  list.each(
    [#("the home is gone", read(NoOwner)), ..unanswered(asking, rules)],
    fn(row) {
      let #(name, #(after, outs)) = row
      assert visit_support.results(outs) == [#(23, "Ab Cd")] as name
      assert driver.moves(outs:)
        == visit_support.gone_to(asking, visit_support.arrival())
        as { name <> ": the player goes to its own plot" }
      assert visit_support.joined_maps(after, unit, visit_support.arrival())
        == [visit_support.map_of(visit_support.own_id)]
        as name
    },
  )
}

/// Each way the store gives no answer, and what the rule makes of it.
fn unanswered(
  asking: State,
  rules: Rules,
) -> List(#(String, #(State, List(Out)))) {
  list.map(driver.no_answers(), fn(row) {
    let #(name, outcome) = row
    #(name, decor_rule_support.answered(state: asking, rules:, outcome:))
  })
}

/// What each prop the outs ask the map to stand stands for.
fn stands(outs: List(Out)) -> List(map_message.StandsFor) {
  list.filter_map(decor_rule_support.told(outs), fn(told) {
    case told {
      map_message.StandProp(prop:, ..) -> Ok(prop.stands_for)
      _ -> Error(Nil)
    }
  })
}

/// The map tells the character that the owner changed the home.
fn plot_changed(
  state state: State,
  rules rules: Rules,
  placed placed: List(Int),
  gone gone: List(Int),
  house house: map_answer.HouseChange,
) -> State {
  driver.steps(state:, rules:, messages: [
    character_message.Event(
      from: state.unit,
      facts: facts_support.none(),
      event: character_message.MapAnswered(
        answer: map_answer.PlotChanged(change: map_answer.PlotChange(
          placed:,
          gone:,
          house:,
        )),
      ),
    ),
  ]).0
}

/// What a visitor on the plot holds: the visit shown, and the props of the plot.
fn a_visitor(
  residence: store.HeldResidence,
  held: List(HeldDecor),
) -> #(State, Rules) {
  let #(state, _, rules) = visit_support.a_resident()
  #(
    State(..state, visiting: visit_support.shown(residence:, decor: held)),
    rules,
  )
}

pub fn a_visitor_changes_nothing_of_a_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_visitor(visit_support.yard(), [a_prop()])
  let state = State(..state, decor: [a_prop()])
  list.each(
    [
      #(visit_support.visited_id, 38),
      #(visit_support.own_id, 14),
    ],
    fn(row) {
      let #(residence_id, code) = row
      let entry = fn(decor_id) {
        decor_entry_support.crate_entry(
          realm: 1,
          residence_id:,
          decor_id:,
          info: 49,
          colour: 0,
        )
      }
      let update = fn(operation, decor_id) {
        intent_character.AfterUnit(
          client_request.HousingDecor(
            asked: housing_decor_asked.HousingDecorUpdate(
              HousingDecorUpdate(
                operation:,
                entries: [entry(decor_id)],
                pay_with_tokens: [0],
              ),
            ),
          ),
        )
      }
      list.each(
        [
          #("a purchase", update(0, 0)),
          #("a move or a crating", update(1, a_prop().decor_id)),
          #("a destroy", update(2, a_prop().decor_id)),
          #(
            "crate all",
            intent_character.AfterUnit(
              client_request.HousingDecor(
                asked: housing_decor_asked.HousingDecorCrateAll(
                  HousingDecorCrateAll(residence_realm: 1, residence_id:),
                ),
              ),
            ),
          ),
          #(
            "a house",
            intent_character.AfterUnit(
              client_request.HousingPlug(
                asked: housing_plug_asked.HousingPlugUpdate(
                  decor_rule_support.plug_placement(
                    realm: 1,
                    residence_id:,
                    plug: 295,
                    price: 1,
                  ),
                ),
              ),
            ),
          ),
        ],
        fn(asked) {
          let #(name, intent) = asked
          let #(after, outs) =
            decor_rule_support.intends(
              state:,
              rules:,
              intent:,
              place: world_entry_support.skyplot_place(),
            )
          assert path_unlock_support.asked(outs) == [] as name
          assert driver.all_frames(outs) == [decor.result_frame(code:)] as name
          assert after.decor == state.decor as name
        },
      )
    },
  )
}

pub fn a_change_saved_away_from_home_shows_and_tells_nothing_on_the_visited_plot_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_visitor(visit_support.yard(), [])
  let item =
    store.HeldItem(
      ..item_builder.held_item(),
      item_guid: 500,
      item2_id: Item2Id(15_082),
      bag_index: 30,
      stack_count: 2,
    )
  let state = State(..state, items: [item, ..state.items])
  let #(asking, _) =
    decor_rule_support.asks(
      state:,
      rules:,
      asked: housing_decor_asked.HousingDecorItemUse(HousingDecorItemUse(
        item_guid: item.item_guid,
      )),
      place: world_entry_support.skyplot_place(),
    )
  let new = decor_rule_support.held(decor_id: 1_099_511_627_777, info: 27)
  let #(after, outs) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(
        store.ForDecor(store.DecorSaved(added: [new])),
      ),
    )
  assert after.decor == [new] as "the decor goes to the own crate"
  assert list.filter(driver.all_frames(outs), fn(frame) {
      frame.message_id == housing_decor.message_id
    })
    == []
    as "no own decor is sent on another's plot"
  assert decor_rule_support.told(outs) == []
    as "and the visited plot's map is told nothing"
  // At home the same store answer tells the plot's map what changed, for who visits it.
  let #(at_home, _, _) = visit_support.a_resident()
  let at_home = State(..at_home, decor: [a_prop()])
  let #(asking, _) =
    decor_rule_support.asks(
      state: at_home,
      rules:,
      asked: housing_decor_asked.HousingDecorCrateAll(HousingDecorCrateAll(
        residence_realm: 1,
        residence_id: visit_support.own_id,
      )),
      place: world_entry_support.skyplot_place(),
    )
  let #(_, outs) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: decor_rule_support.saved(),
    )
  assert list.first(decor_rule_support.told(outs))
    == Ok(map_message.PlotChanged(
      unit: at_home.unit,
      change: map_answer.PlotChange(
        placed: [],
        gone: [a_prop().decor_id],
        house: map_answer.SameHouse,
      ),
    ))
    as "before the map takes the prop down, so no visitor reads too early"
  let at_home =
    State(
      ..at_home,
      decor: [],
      currencies: currency.from_held(held: [
        store.HeldCurrency(currency_type_id: 1, amount: 100),
      ]),
    )
  let #(asking, _) =
    decor_rule_support.intends(
      state: at_home,
      rules:,
      intent: intent_character.AfterUnit(
        client_request.HousingPlug(
          asked: housing_plug_asked.HousingPlugUpdate(
            decor_rule_support.plug_placement(
              realm: 1,
              residence_id: visit_support.own_id,
              plug: 295,
              price: 1,
            ),
          ),
        ),
      ),
      place: world_entry_support.skyplot_place(),
    )
  let #(_, outs) =
    decor_rule_support.answered(
      state: asking,
      rules:,
      outcome: decor_rule_support.saved(),
    )
  assert list.first(decor_rule_support.told(outs))
    == Ok(map_message.PlotChanged(
      unit: at_home.unit,
      change: map_answer.PlotChange(
        placed: [],
        gone: [],
        house: map_answer.HouseNow(plug_item_id: Some(295)),
      ),
    ))
    as "a new house is a change of the plot"
}

pub fn a_visitors_reports_stand_the_visited_homes_props_and_doors_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_visitor(visit_support.yard(), [a_prop()])
  let report = fn(state, report) {
    decor_rule_support.reports(state:, rules:, report:)
  }
  let visited = visit_support.visited_id
  let assert Some(placement) = a_prop().placed
  let loaded =
    prop_report(
      residence_id: visited,
      state: 0,
      x: decor_entry_support.chair_at.0,
    )
  let #(standing, outs) = report(state, loaded)
  assert stands(outs) == [map_message.StoredAt(placement:)]
    as "the visited home's decor stands"
  let #(_, outs) =
    report(state, prop_report(residence_id: visited, state: 0, x: 1591.0))
  assert decor_rule_support.told(outs) == [] as "a wrong place stands nothing"
  let #(_, outs) =
    report(
      state,
      prop_report(
        residence_id: visit_support.own_id,
        state: 0,
        x: decor_entry_support.chair_at.0,
      ),
    )
  assert decor_rule_support.told(outs) == []
    as "the visitor's own home is not the one stood on"
  // The client's removal is its own affair: the map is told nothing, and a load stands again.
  let #(removed, outs) =
    report(
      standing,
      prop_report(
        residence_id: visited,
        state: 2,
        x: decor_entry_support.chair_at.0,
      ),
    )
  assert decor_rule_support.told(outs) == []
  assert driver.logs(outs:) == []
  let #(_, outs) = report(removed, loaded)
  assert stands(outs) == [map_message.StoredAt(placement:)]
    as "the map is told of it again"
  // A removal that comes after the player left the home is quiet.
  let home_again = State(..standing, visiting: visit.NotVisiting)
  list.each([1, 2], fn(prop_state) {
    let #(_, outs) =
      report(
        home_again,
        prop_report(
          residence_id: visited,
          state: prop_state,
          x: decor_entry_support.chair_at.0,
        ),
      )
    assert decor_rule_support.told(outs) == []
    assert driver.logs(outs:) == []
  })
  // A door of the visited house.
  let house_295 = house_door_support.house_295()
  let #(state, rules) = a_visitor(visit_support.housed(), [])
  let #(_, outs) =
    decor_rule_support.reports(
      state:,
      rules:,
      report: house_door_support.report(
        realm: 1,
        residence_id: visited,
        decor_id: house_door_support.plain_id(residence_id: visited),
        info: house_295.door_decor,
        state: 0,
        door: house_295.outside,
      ),
    )
  assert stands(outs) == [map_message.DoorOf(plug_item_id: 295)]
  Nil
}

pub fn a_home_read_with_no_answer_keeps_the_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, rules) = visit_support.a_resident()
  // A press: the player stays where it is and is told the visit failed.
  let #(asking, _) =
    visit_support.pressed(
      state:,
      rules:,
      asked: visit_support.by_name("Bea Owner"),
    )
  list.each(unanswered(asking, rules), fn(row) {
    let #(name, #(after, outs)) = row
    assert visit_support.results(outs) == [#(23, "Ab Cd")] as name
    assert driver.moves(outs:) == [] as name
    assert after.visiting == visit.NotVisiting as name
    assert after.asking == None as name
  })
  // The first read: the player is on a plot with nothing of the home, so it goes to its own.
  let #(asking, _) =
    visit_support.fired(
      visit_support.entering(state, visit_support.yard()),
      rules:,
    )
  list.each(unanswered(asking, rules), fn(row) {
    let #(name, #(after, outs)) = row
    assert visit_support.results(outs) == [#(23, "Ab Cd")] as name
    assert driver.moves(outs:)
      == visit_support.gone_to(asking, visit_support.arrival())
      as name
    assert visit_support.joined_maps(after, unit, visit_support.arrival())
      == [visit_support.map_of(visit_support.own_id)]
      as name
  })
  // A later read: what was shown stays.
  let #(shown, rules) = a_visitor(visit_support.yard(), [a_prop()])
  let changed =
    plot_changed(
      state: shown,
      rules:,
      placed: [a_prop().decor_id],
      gone: [],
      house: map_answer.SameHouse,
    )
  let #(asking, outs) = visit_support.fired(changed, rules:)
  assert path_unlock_support.asked(outs)
    == [
      store.Homes(store.ReadHome(
        residence_id: visit_support.visited_id,
        reader: shown.character_id,
        rows: store.OnlyRows(decor_ids: [a_prop().decor_id]),
      )),
    ]
  list.each(unanswered(asking, rules), fn(row) {
    let #(name, #(after, outs)) = row
    assert driver.all_frames(outs) == [] as name
    assert driver.moves(outs:) == [] as name
    assert visit.shown_decor(visit: after.visiting, own: []) == [a_prop()]
      as name
  })
}

pub fn a_decor_crated_and_placed_again_stands_again_for_a_visitor_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_visitor(visit_support.yard(), [a_prop()])
  let report = fn(state, prop_state) {
    decor_rule_support.reports(
      state:,
      rules:,
      report: prop_report(
        residence_id: visit_support.visited_id,
        state: prop_state,
        x: decor_entry_support.chair_at.0,
      ),
    )
  }
  // The read of the decor the owner's change named, which finds `decor` placed.
  let read = fn(state, placed, gone, decor) {
    let changed =
      plot_changed(state:, rules:, placed:, gone:, house: map_answer.SameHouse)
    let #(asking, _) = visit_support.fired(changed, rules:)
    visit_support.answered(
      state: asking,
      rules:,
      answer: HomeRead(
        home: visit_support.home(visit_support.yard()),
        ignored: False,
        level: residence_privacy_level.Public,
        link: None,
        decor:,
      ),
    ).0
  }
  let assert Some(placement) = a_prop().placed
  let id = a_prop().decor_id
  let #(standing, outs) = report(state, 0)
  assert stands(outs) == [map_message.StoredAt(placement:)]
  let crated = read(standing, [], [id], [])
  // The client takes its prop down after the read took the decor from it.
  let #(removed, outs) = report(crated, 2)
  assert decor_rule_support.told(outs) == []
  let placed_again = read(removed, [id], [], [a_prop()])
  let #(_, outs) = report(placed_again, 0)
  assert stands(outs) == [map_message.StoredAt(placement:)]
    as "placed again where it was, it is asked of the map again"
}

pub fn a_visitor_inside_a_house_that_is_replaced_is_put_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let visited = visit_support.visited_id
  let house_295 = house_door_support.house_295()
  let rebuilt =
    store.HousedResidence(
      residence_id: visited,
      housing_property_info_id: 35,
      house_plug_item_id: 296,
    )
  let arrival = visit_support.arrival()
  list.each(
    [
      #("from inside", house_295.inside, True),
      #("from outside", house_295.outside, False),
    ],
    fn(row) {
      let #(name, door, put_out) = row
      let #(state, rules) = a_visitor(visit_support.housed(), [])
      let #(holding, _) =
        decor_rule_support.reports(
          state:,
          rules:,
          report: house_door_support.report(
            realm: 1,
            residence_id: visited,
            decor_id: house_door_support.plain_id(residence_id: visited),
            info: house_295.door_decor,
            state: 0,
            door: house_295.outside,
          ),
        )
      assert dict.size(decor_prop.doors(held: holding.props)) == 1 as name
      let changed =
        plot_changed(
          state: holding,
          rules:,
          placed: [],
          gone: [],
          house: map_answer.HouseNow(plug_item_id: Some(296)),
        )
      let place = start_place.moved(arrival, x: door.x, y: door.y, z: door.z)
      let #(asking, _) =
        visit_support.fired_with(
          changed,
          rules:,
          facts: unit_facts.Facts(..facts_support.none(), place:),
        )
      let #(after, outs) =
        visit_support.answered(
          state: asking,
          rules:,
          answer: HomeRead(
            home: visit_support.home(rebuilt),
            ignored: False,
            level: residence_privacy_level.Public,
            link: None,
            decor: [],
          ),
        )
      let moved =
        list.filter(outs, fn(out) {
          case out {
            character_out.ToUnit(unit_message.Place(..)) -> True
            _ -> False
          }
        })
      assert moved
        == case put_out {
          True -> [
            character_out.ToUnit(unit_message.Place(
              from: asking.address,
              place: arrival,
            )),
          ]
          False -> []
        }
        as name
      assert decor_rule_support.told(outs)
        == [
          map_message.StandPlugs(unit: asking.unit, plugs: [
            house.building(tables: rules.tables, residence: rebuilt),
          ]),
        ]
        as { name <> ": the new building is stood, once" }
      assert decor_prop.doors(held: after.props) == dict.new()
        as { name <> ": the doors held are forgotten" }
    },
  )
}

/// Another owner's tell that who may enter the home `residence_id` may have changed.
fn told_changed(
  state state: State,
  rules rules: Rules,
  residence_id residence_id: Int,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.FriendTold(tell: friend_tell.HomeChanged(residence_id:)),
  ])
}

/// The delays of the visit's timer the outs start.
fn visit_timers(outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.MovesDeadline(
        timer: character_out.OfVisit,
        move: deadline_timer.StartDeadlineTimer(after_ms:),
      ) -> Ok(after_ms)
      _ -> Error(Nil)
    }
  })
}

/// The read of a visited home as the store answers it, with no decor asked.
fn home_now(
  residence residence: store.HeldResidence,
  ignored ignored: Bool,
  level level: residence_privacy_level.ResidencePrivacyLevel,
  link link: Option(neighbour_level.NeighbourLevel),
) -> store.HomeAnswer {
  HomeRead(
    home: visit_support.home(residence),
    ignored:,
    level:,
    link:,
    decor: [],
  )
}

/// The visit's timer running out after a tell, up to the ask of the store.
fn read_asked(state state: State, rules rules: Rules) -> State {
  let #(told, outs) =
    told_changed(state:, rules:, residence_id: visit_support.visited_id)
  assert visit_timers(outs) == [500]
  let #(asking, outs) = visit_support.fired(told, rules:)
  assert path_unlock_support.asked(outs)
    == [
      store.Homes(store.ReadHome(
        residence_id: visit_support.visited_id,
        reader: state.character_id,
        rows: store.OnlyRows(decor_ids: []),
      )),
    ]
    as "one read of the home, with no decor"
  asking
}

/// The player sent home from the visited plot, told `code` about its owner.
fn sent_home(
  before before: State,
  outs outs: List(Out),
  code code: Int,
  name name: String,
) -> Nil {
  assert visit_support.results(outs) == [#(code, "Bea Owner")] as name
  assert driver.moves(outs:)
    == visit_support.gone_to(before, visit_support.arrival())
    as name
}

pub fn a_visitor_who_may_no_longer_stay_goes_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_visitor(visit_support.yard(), [])
  let yard = visit_support.yard()
  list.each(
    [
      #("closed", False, Private, None, Some(26)),
      #("ignored", True, Public, None, Some(27)),
      #("the level lowered", False, NeighborsOnly, None, Some(26)),
      #("evicted under Neighbours only", False, NeighborsOnly, None, Some(26)),
      #(
        "set back to Normal under Roommates only",
        False,
        RoommatesOnly,
        Some(Normal),
        Some(26),
      ),
      #("evicted under Public", False, Public, None, None),
      #(
        "a neighbour under Neighbours only",
        False,
        NeighborsOnly,
        Some(Normal),
        None,
      ),
    ],
    fn(row) {
      let #(name, ignored, level, link, code) = row
      let asking = read_asked(state:, rules:)
      let #(after, outs) =
        visit_support.answered(
          state: asking,
          rules:,
          answer: home_now(residence: yard, ignored:, level:, link:),
        )
      case code {
        Some(code) -> sent_home(before: asking, outs:, code:, name:)
        None -> {
          assert driver.all_frames(outs) == [] as name
          assert driver.moves(outs:) == [] as name
          assert after.visiting == state.visiting as name
        }
      }
    },
  )
  // A tell for a home the player is not visiting.
  let #(after, outs) = told_changed(state:, rules:, residence_id: 99)
  assert outs == [] as "a tell for another home"
  assert after == state
  // Before the arrival read is asked, that read covers the change.
  let entering = visit_support.entering(state, yard)
  let #(told, outs) =
    told_changed(
      state: entering,
      rules:,
      residence_id: visit_support.visited_id,
    )
  assert outs == [] as "while entering"
  let #(asking, _) = visit_support.fired(told, rules:)
  let #(_, outs) =
    visit_support.answered(
      state: asking,
      rules:,
      answer: home_now(
        residence: yard,
        ignored: False,
        level: Private,
        link: None,
      ),
    )
  sent_home(before: asking, outs:, code: 26, name: "while entering")
  // The home closes while the arrival read is out: the shell holds the tell until the answer,
  // and a second read refuses.
  let #(asking, _) = visit_support.fired(entering, rules:)
  let #(shown, outs) =
    visit_support.answered(
      state: asking,
      rules:,
      answer: home_now(
        residence: yard,
        ignored: False,
        level: Public,
        link: None,
      ),
    )
  assert driver.moves(outs:) == []
  let asking = read_asked(state: shown, rules:)
  let #(_, outs) =
    visit_support.answered(
      state: asking,
      rules:,
      answer: home_now(
        residence: yard,
        ignored: False,
        level: Private,
        link: None,
      ),
    )
  sent_home(before: asking, outs:, code: 26, name: "closed as it arrived")
  // A read with no answer leaves the visitor, and the next change reads again.
  let asking = read_asked(state:, rules:)
  list.each(unanswered(asking, rules), fn(row) {
    let #(name, #(after, outs)) = row
    assert driver.all_frames(outs) == [] as name
    assert driver.moves(outs:) == [] as name
    let _again = read_asked(state: after, rules:)
  })
  // Inside the house: the way home is any way home.
  let #(inside, rules) = a_visitor(visit_support.housed(), [])
  let house_295 = house_door_support.house_295()
  let place =
    start_place.moved(
      visit_support.arrival(),
      x: house_295.inside.x,
      y: house_295.inside.y,
      z: house_295.inside.z,
    )
  let #(told, _) =
    told_changed(state: inside, rules:, residence_id: visit_support.visited_id)
  let #(asking, _) =
    visit_support.fired_with(
      told,
      rules:,
      facts: unit_facts.Facts(..facts_support.none(), place:),
    )
  let #(_, outs) =
    visit_support.answered(
      state: asking,
      rules:,
      answer: home_now(
        residence: visit_support.housed(),
        ignored: False,
        level: Private,
        link: None,
      ),
    )
  sent_home(before: asking, outs:, code: 26, name: "inside the house")
  // Two changes within the delay are one read, and a third after the way home began is
  // dropped.
  let #(state, rules) = a_visitor(yard, [])
  let #(told, first) =
    told_changed(state:, rules:, residence_id: visit_support.visited_id)
  let #(told, second) =
    told_changed(state: told, rules:, residence_id: visit_support.visited_id)
  assert #(visit_timers(first), visit_timers(second)) == #([500], [])
  let #(asking, _) = visit_support.fired(told, rules:)
  let #(gone, outs) =
    visit_support.answered(
      state: asking,
      rules:,
      answer: home_now(
        residence: yard,
        ignored: False,
        level: Private,
        link: None,
      ),
    )
  sent_home(before: asking, outs:, code: 26, name: "two tells")
  let #(_, late) =
    told_changed(state: gone, rules:, residence_id: visit_support.visited_id)
  assert late == [] as "the player is on its way home"
}

/// The character's last report, as its unit answers a pull.
fn a_report(state: State) -> unit_report.Report {
  unit_report.Report(
    revision: 1,
    place: visit_support.arrival(),
    health: Some(state.loaded.level),
  )
}

fn step_each(
  state: State,
  rules: Rules,
  messages: List(character_message.Message),
) -> State {
  driver.steps(state:, rules:, messages:).0
}

/// Each way a player is out of the world's play or on its way out of it.
fn ways_out(state: State, rules: Rules) -> List(#(String, fn(State) -> State)) {
  let saved = fn(then) {
    fn(state) { step_each(state, rules, [character_message.Save(then:)]) }
  }
  [
    #("paused", fn(state) { step_each(state, rules, [character_message.Pause]) }),
    #("camping with the report awaited", saved(after_save.Camped)),
    #("camping with the save held", fn(start) {
      let pulling = saved(after_save.Camped)(start)
      let assert Some(character.Pulling(request:, ..)) = pulling.pulling
      let held =
        step_each(pulling, rules, [
          character_message.Reported(
            from: state.unit,
            request:,
            report: a_report(state),
          ),
          character_message.Answered(outcome: character_ask.Answered(
            store.Unavailable,
          )),
        ])
      assert character.camp_held(held.retry) as "the camp's save waits"
      held
    }),
    #("the connection ending", saved(after_save.Leaving(notice: None))),
    #("leaving its map", fn(state) {
      State(
        ..state,
        leaving: Some(character.Leaving(
          unit: state.unit,
          then: character_ask.ToCharacterSelect,
          left: False,
          ended: False,
        )),
      )
    }),
  ]
}

pub fn a_visitor_on_the_way_out_is_not_judged_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_visitor(visit_support.yard(), [])
  let state = neighbour_support.listing(state, [neighbour_support.friend()])
  list.each(ways_out(state, rules), fn(row) {
    let #(name, way_out) = row
    let out = way_out(state)
    let #(told, outs) =
      told_changed(state: out, rules:, residence_id: visit_support.visited_id)
    assert visit_timers(outs) == [] as name
    let assert visit.Shown(unread:, ..) = told.visiting as name
    assert unread.timing as { name <> ": the change is kept" }
    // An own change is kept as a tell is.
    let #(changed, outs) =
      neighbour_support.told(state: out, rules:, news: neighbour_tell.Removed)
    assert visit_timers(outs) == [] as name
    let assert visit.Shown(unread:, ..) = changed.visiting as name
    assert unread.timing as name
    let #(_, outs) = visit_support.fired(told, rules:)
    assert path_unlock_support.asked(outs) == [] as name
    let #(_, outs) =
      visit_support.fired(
        way_out(visit_support.entering(state, visit_support.yard())),
        rules:,
      )
    assert path_unlock_support.asked(outs) == []
      as { name <> ": nor is the arrival read asked" }
  })
  // A pause ends: the claim made again starts one timer for what was kept.
  list.each(
    [
      #(state, [500]),
      #(visit_support.entering(state, visit_support.yard()), [0]),
    ],
    fn(row) {
      let #(before, delays) = row
      let paused = step_each(before, rules, [character_message.Pause])
      let #(told, _) =
        told_changed(
          state: paused,
          rules:,
          residence_id: visit_support.visited_id,
        )
      let #(probed, _) = visit_support.fired(told, rules:)
      let resumed = step_each(probed, rules, [character_message.Resume])
      assert visit.timer_started(visit: resumed.visiting) == delays
    },
  )
}

/// The homes whose visitors the outs tell.
fn tells_visitors(outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Visitors(effect: visit.TellsVisitors(residence_id:)) ->
        Ok(residence_id)
      _ -> Error(Nil)
    }
  })
}

/// The owner's press of the level Private, saved.
fn closes(state: State, rules: Rules) -> #(State, List(Out)) {
  let #(asking, _) =
    visit_support.pressed(
      state:,
      rules:,
      asked: housing_visit_asked.ResidencePrivacyRequest(
        message: ResidencePrivacyRequest(level: Private),
      ),
    )
  decor_rule_support.answered(
    state: asking,
    rules:,
    outcome: character_ask.Answered(store.ForResidence(store.PrivacySaved)),
  )
}

/// The press that changes the neighbour list, and the store's answer to it.
fn neighbour_changed_by(
  state: State,
  rules: Rules,
  asked: friend_window_asked.FriendWindowAsked,
  answer: store.NeighbourAnswer,
) -> #(State, List(Out)) {
  let #(asking, _) = own_status_support.asked(state, rules, asked)
  neighbour_support.written(state: asking, rules:, answer:)
}

fn evicts(state: State, rules: Rules) -> #(State, List(Out)) {
  neighbour_changed_by(
    state,
    rules,
    neighbour_support.evict(
      realm_id: rules.realm_id,
      character_id: neighbour_support.friend_id,
      name: "",
    ),
    store.NeighbourEvicted,
  )
}

/// The store's answer to the write of an entry of this mark about the other player.
fn entry_written(
  state: State,
  rules: Rules,
  mark: friendship.Mark,
) -> #(State, List(Out)) {
  let change =
    friendship.Add(
      request: friendship.Request(
        name: "",
        mark:,
        note: "",
        own_realm: rules.realm_id,
      ),
      other: visit_support.owner(),
    )
  friendship_support.answered(
    state: State(..state, asking: Some(character_ask.Listing(change:))),
    rules:,
    answer: store.FriendshipSaved(friendship_id: 1),
  )
}

pub fn a_change_of_who_may_enter_is_told_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) = visit_support.a_resident()
  let state = neighbour_support.listing(state, [neighbour_support.friend()])
  let own = visit_support.own_id
  list.each(
    [
      #("the level", closes(state, rules), [own]),
      #("an evict", evicts(state, rules), [own]),
      #(
        "the level of a link",
        neighbour_changed_by(
          state,
          rules,
          neighbour_support.level(
            realm_id: rules.realm_id,
            character_id: neighbour_support.friend_id,
            name: "",
            level: Roommate,
          ),
          store.NeighbourLevelSet,
        ),
        [own],
      ),
      #("an ignore added", entry_written(state, rules, friendship.Ignore), [own]),
      #(
        "removed by the other",
        neighbour_support.told(state:, rules:, news: neighbour_tell.Removed),
        [own],
      ),
      #("a friend added", entry_written(state, rules, friendship.Friend), []),
      #("decor crated", crates_all(state, rules), []),
      #(
        "no home",
        neighbour_support.told(
          state: State(..state, residence: None),
          rules:,
          news: neighbour_tell.Removed,
        ),
        [],
      ),
    ],
    fn(row) {
      let #(name, #(_, outs), told) = row
      assert tells_visitors(outs) == told as name
      assert visit_timers(outs) == [] as name
    },
  )
  // A visitor who evicts the owner it visits tells its own visitors and reads for itself.
  let visiting =
    State(
      ..state,
      visiting: visit_support.shown(residence: visit_support.yard(), decor: []),
    )
  let #(_, outs) = evicts(visiting, rules)
  assert tells_visitors(outs) == [own]
  assert visit_timers(outs) == [500] as "the evicting visitor checks its visit"
  // A level saved while its owner is away: its own group is told, and the owner stays.
  let #(closed, outs) = closes(visiting, rules)
  assert tells_visitors(outs) == [own]
  assert visit_timers(outs) == [500]
  let #(asking, _) = visit_support.fired(closed, rules:)
  let #(_, outs) =
    visit_support.answered(
      state: asking,
      rules:,
      answer: home_now(
        residence: visit_support.yard(),
        ignored: False,
        level: Public,
        link: None,
      ),
    )
  assert driver.moves(outs:) == [] as "the other home is open still"
  assert tells_visitors(outs) == []
  two_owners_who_visit_each_other(visiting, rules)
}

fn crates_all(state: State, rules: Rules) -> #(State, List(Out)) {
  let #(asking, _) =
    decor_rule_support.asks(
      state: State(..state, decor: [a_prop()]),
      rules:,
      asked: housing_decor_asked.HousingDecorCrateAll(HousingDecorCrateAll(
        residence_realm: 1,
        residence_id: visit_support.own_id,
      )),
      place: world_entry_support.skyplot_place(),
    )
  decor_rule_support.answered(
    state: asking,
    rules:,
    outcome: decor_rule_support.saved(),
  )
}

/// The first player, which visits the second, evicts it, and the second is told: each reads the
/// other's home once, goes home at most once, and going home tells nothing.
fn two_owners_who_visit_each_other(first: State, rules: Rules) -> Nil {
  let first_home =
    store.Home(
      residence: visit_support.own(),
      owner: first.character_id,
      owner_name: "Ab Cd",
    )
  let second =
    neighbour_support.listing(
      State(
        ..first,
        character_id: visit_support.owner(),
        residence: Some(visit_support.yard()),
        visiting: visit.Shown(
          home: first_home,
          decor: [],
          unread: visit.Unread(
            decor_ids: set.new(),
            house: False,
            timing: False,
          ),
        ),
      ),
      [
        neighbour_support.neighbour(
          character_id: store.character_id_number(first.character_id),
          name: "Ab Cd",
        ),
      ],
    )
  let #(first, outs) = evicts(first, rules)
  assert tells_visitors(outs) == [visit_support.own_id]
  let #(second, outs) =
    driver.steps(state: second, rules:, messages: [
      character_message.FriendTold(
        tell: friend_tell.Neighbour(tell: neighbour_tell.Tell(
          to: store.character_id_number(second.character_id),
          from: neighbour_tell.Sender(
            character_id: store.character_id_number(first.character_id),
            name: "Ab Cd",
          ),
          news: neighbour_tell.Removed,
        )),
      ),
    ])
  assert tells_visitors(outs) == [visit_support.visited_id]
  assert visit_timers(outs) == [500]
  // Each takes the other's tell and reads the home it is in.
  list.each(
    [
      #(first, visit_support.home(visit_support.yard())),
      #(second, first_home),
    ],
    fn(row) {
      let #(state, home) = row
      let residence_id = home.residence.residence_id
      let #(told, _) = told_changed(state:, rules:, residence_id:)
      let #(asking, _) = visit_support.fired(told, rules:)
      let #(gone, outs) =
        visit_support.answered(
          state: asking,
          rules:,
          answer: HomeRead(
            home:,
            ignored: False,
            level: NeighborsOnly,
            link: None,
            decor: [],
          ),
        )
      assert list.length(driver.moves(outs:)) == 1
      assert tells_visitors(outs) == [] as "going home tells nothing"
      let #(_, late) = told_changed(state: gone, rules:, residence_id:)
      assert late == [] as "and nobody goes home twice"
    },
  )
}

/// The joins and leaves of visitors' groups the outs make, in order.
fn group_outs(outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      character_out.Visitors(effect: visit.JoinsVisitors(..))
      | character_out.Visitors(effect: visit.LeavesVisitors(..)) -> True
      _ -> False
    }
  })
}

pub fn a_visitor_is_in_the_homes_group_while_it_visits_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) = visit_support.a_resident()
  let visited = visit_support.visited_id
  let joins = [character_out.Visitors(visit.JoinsVisitors(visited))]
  let leaves = [character_out.Visitors(visit.LeavesVisitors(visited))]
  let attached = fn(state) {
    let #(_, outs) = character_rule.attached(state:)
    assert path_unlock_support.asked(outs) == []
      as "the join asks nothing, so it goes out before the arrival read"
    group_outs(outs)
  }
  let found = fn(state, home) {
    let #(asking, _) =
      visit_support.pressed(
        state:,
        rules:,
        asked: visit_support.by_name("Bea Owner"),
      )
    visit_support.answered(
      state: asking,
      rules:,
      answer: store.HomeFound(home:, ignored: False, level: Public, link: None),
    )
  }
  let #(visiting, outs) = found(state, visit_support.home(visit_support.yard()))
  assert group_outs(outs) == [] as "no join before the unit is attached"
  assert attached(visiting) == joins as "a visit"
  assert attached(visit_support.entering(state, visit_support.yard())) == joins
    as "a login on the home"
  assert attached(state) == [] as "the own plot"
  let shown =
    State(
      ..state,
      visiting: visit_support.shown(residence: visit_support.yard(), decor: []),
    )
  // A move that keeps the player on the plot leaves and joins again.
  let #(moved, outs) =
    driver.steps(state: shown, rules:, messages: [
      character_message.MapChange(
        from: shown.unit,
        move: character_message.Move(
          place: visit_support.arrival(),
          health: Some(100),
          told: None,
          kind: character_message.Ordered,
        ),
      ),
    ])
  assert group_outs(outs) == leaves as "a rejoin on the same plot"
  assert attached(moved) == joins
  let #(home, outs) =
    visit_support.pressed(
      state: shown,
      rules:,
      asked: visit_support.take_me_home(),
    )
  assert group_outs(outs) == leaves as "the way home"
  assert attached(home) == []
  // Another home: the group left is the old one's. A join the map refuses attaches no unit, so
  // it leaves the player in no group.
  let other =
    store.Home(
      residence: store.HeldResidence(
        residence_id: 30,
        housing_property_info_id: 35,
      ),
      owner: store.character_id(44),
      owner_name: "Bea Owner",
    )
  let #(another, outs) = found(shown, other)
  assert group_outs(outs) == leaves as "another home"
  assert attached(another) == [character_out.Visitors(visit.JoinsVisitors(30))]
  let #(_, outs) =
    driver.steps(state: shown, rules:, messages: [
      character_message.Save(then: after_save.Camped),
    ])
  assert group_outs(outs) == leaves as "a camp"
  let #(_, outs) =
    driver.steps(state: shown, rules:, messages: [
      character_message.MapLost(
        from: shown.unit,
        carried: unit_carried.Carried(
          ..game_connection_support.carried(),
          report_seq: 5,
        ),
        report: a_report(shown),
      ),
    ])
  assert group_outs(outs) == leaves as "a lost map"
}
