//// What the client asks of its house: the plot's plug, the house and the decor, and what their
//// answers change.

import genesis_prime/character/account_currency
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/quest/quest_log
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/house
import genesis_prime/character/residence/house_door
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/visit
import genesis_prime/character/save_step
import genesis_prime/data/message/housing_decor_asked.{type HousingDecorAsked}
import genesis_prime/data/message/housing_plug_asked.{type HousingPlugAsked}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/step/step.{type Now, LogDebug, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The answer to an ask of this feature (`character_ask.DecorReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.DecorReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadDecor(save:, answer:) ->
      decor_answered(state:, rules:, now:, save:, answer:)
  }
}

/// What the client asks of the house plot's plug and its house: the plug list, a press of one
/// of the house's doors (`house_door`), or a change judged against the character as it is now
/// (`house`). An accepted change is saved before the client is told.
pub fn plug_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: HousingPlugAsked,
) -> #(State, List(Out)) {
  let told = fn(frames) {
    character_step.intent_settled(
      state:,
      seq:,
      before: [],
      frames:,
      told: character_step.quiet,
      copied: [],
    )
  }
  case asked {
    housing_plug_asked.HousingVendorListRequest(message) ->
      told([house.list_frame(tables: rules.tables, kind: message.kind)])
    housing_plug_asked.HousingDoorUse(message) -> {
      let pressed =
        house_door.press(
          tables: rules.tables,
          held: visit.stood_on(visit: state.visiting, own: state.residence),
          realm_id: rules.realm_id,
          asked: message,
          standing: decor_prop.doors(held: state.props),
          place: facts.place,
          race_id: state.loaded.race_id,
          dead: facts.life.dead,
        )
      let out = case pressed {
        Ok(place) -> ToUnit(unit_message.Place(from: state.address, place:))
        Error(refusal) ->
          Log(
            level: LogWarning,
            text: "a house door's press was refused: "
              <> house_door.why(refusal:),
          )
      }
      character_step.intent_settled(
        state:,
        seq:,
        before: [out],
        frames: [],
        told: character_step.quiet,
        copied: [],
      )
    }
    housing_plug_asked.HousingPlugUpdate(message) -> {
      let judged =
        house.judge(
          tables: rules.tables,
          at: decor_at(state:, rules:, place: facts.place),
          asked: message,
          place: facts.place,
        )
      case judged {
        Error(code) -> told([decor.result_frame(code:)])
        Ok(house.Replacement(residence:, plug:, change:)) ->
          character_step.asks_store(
            state:,
            request: store.Decor(store.SaveHousePlug(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              residence_id: residence.residence_id,
              plot_index: house.house_plot_index,
              known: store.house_plug(residence:),
              plug:,
              changed: change.changed,
              currencies: change.currencies,
            )),
            kind: character_ask.Decorating(save: decor.SavingPlug(
              plug:,
              change:,
              facts:,
              seq:,
            )),
          )
      }
    }
  }
}

/// Whether a player at `place` is on its own plot, where its changes show and are told.
fn at_home(state state: State, place place: start_place.Place) -> Bool {
  residence_map.on_a_plot(place:) && state.visiting == visit.NotVisiting
}

/// The residence whose decor may be sent again to the client: none on another's plot, where
/// the client holds that home alone.
fn own_on_screen(state state: State) -> Option(store.HeldResidence) {
  case state.visiting {
    visit.NotVisiting -> state.residence
    visit.Entering(..) | visit.Shown(..) -> None
  }
}

/// What a saved change of the own plot tells who visits it: the decor that now stands other
/// than before, the decor that stands no more, and, for a saved plug, the house left standing.
fn plot_changed(
  unit unit: unit_address.UnitAddress,
  save save: decor.Save,
  change change: decor.Change,
  added added: List(store.HeldDecor),
) -> List(map_message.CharacterTold) {
  let stands = fn(held: store.HeldDecor) { option.is_some(held.placed) }
  let ids = fn(held: List(store.HeldDecor)) {
    list.map(held, fn(held) { held.decor_id })
  }
  let #(placed, crated) = list.partition(change.changed, stands)
  let placed = ids(list.append(list.filter(added, stands), placed))
  let gone = ids(list.append(crated, change.removed))
  let house = case save {
    decor.SavingPlug(plug:, ..) -> map_answer.HouseNow(plug_item_id: plug)
    decor.SavingChange(..) | decor.SavingItem(..) -> map_answer.SameHouse
  }
  case placed, gone, house {
    [], [], map_answer.SameHouse -> []
    _, _, map_answer.SameHouse | _, _, map_answer.HouseNow(..) -> [
      map_message.PlotChanged(
        unit:,
        change: map_answer.PlotChange(placed:, gone:, house:),
      ),
    ]
  }
}

/// What the client asks of housing decor, judged against the character as it is now (`decor`).
/// What is accepted is saved before the client is told.
pub fn decor_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: HousingDecorAsked,
) -> #(State, List(Out)) {
  // Built only where it is judged: the client reports each prop and door it loads (0x04E6),
  // which judges nothing.
  let at = fn() { decor_at(state:, rules:, place: facts.place) }
  let told = fn(frames) {
    character_step.intent_settled(
      state:,
      seq:,
      before: [],
      frames:,
      told: character_step.quiet,
      copied: [],
    )
  }
  let saved = fn(request, save) {
    character_step.asks_store(
      state:,
      request: store.Decor(request),
      kind: character_ask.Decorating(save:),
    )
  }
  let save_change = fn(
    change: decor.Change,
    refusals,
    residence: store.HeldResidence,
  ) {
    saved(
      store.SaveDecor(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch: state.saves.session_epoch,
        residence_id: residence.residence_id,
        added: change.added,
        changed: change.changed,
        removed: list.map(change.removed, fn(held) { held.decor_id }),
        currencies: change.currencies,
        account_currencies: change.account_currencies,
      ),
      decor.SavingChange(change:, refusals:, facts:, seq:),
    )
  }
  case asked {
    housing_decor_asked.HousingDecorUpdate(message:) -> {
      let judged =
        decor.judge(
          tables: rules.tables,
          at: at(),
          operation: message.operation,
          entries: message.entries,
          pay_with_tokens: message.pay_with_tokens,
        )
      case judged.change, state.residence {
        // A change is accepted only with a residence.
        Some(change), Some(residence) ->
          save_change(change, judged.refusals, residence)
        _, _ ->
          told(decor.refusal_frames(
            realm_id: rules.realm_id,
            residence: own_on_screen(state:),
            decor: state.decor,
            refusals: judged.refusals,
          ))
      }
    }
    housing_decor_asked.HousingDecorCrateAll(message:) ->
      case
        decor.crate_all(
          at: at(),
          residence_realm: message.residence_realm,
          residence_id: message.residence_id,
        ),
        state.residence
      {
        Ok(Some(change)), Some(residence) -> save_change(change, [], residence)
        Ok(_), _ -> told([])
        Error(code), _ -> told([decor.result_frame(code:)])
      }
    // The client changes its own mode and waits for no answer (`opcode.0x53c`).
    housing_decor_asked.HousingEditMode(message:) -> {
      let logs = case
        decor.own_residence(
          held: state.residence,
          realm_id: rules.realm_id,
          residence_realm: message.residence_realm,
          residence_id: message.residence_id,
        )
      {
        Ok(_) -> []
        Error(code) -> [
          Log(
            level: LogDebug,
            text: "edit mode of a residence the player does not hold, result "
              <> int.to_string(code),
          ),
        ]
      }
      character_step.intent_settled(
        state:,
        seq:,
        before: logs,
        frames: [],
        told: character_step.quiet,
        copied: [],
      )
    }
    // The client reports by itself where a prop or a door stands (`opcode.0x4e6`).
    housing_decor_asked.HousingDecorPropReport(message) -> {
      let #(props, asks, line) =
        decor_prop.reported(
          tables: rules.tables,
          held: state.props,
          report: message,
          unit: state.unit,
          realm_id: rules.realm_id,
          residence: visit.stood_on(visit: state.visiting, own: state.residence),
          decor: visit.shown_decor(visit: state.visiting, own: state.decor),
          visiting: state.visiting != visit.NotVisiting,
        )
      character_step.intent_settled(
        state: State(..state, props:),
        seq:,
        before: list.append(
          option.values([option.map(line, Log(level: LogInfo, text: _))]),
          list.map(asks, character_step.tells_map(state:, told: _)),
        ),
        frames: [],
        told: character_step.quiet,
        copied: [],
      )
    }
    housing_decor_asked.HousingDecorItemUse(message:) ->
      case
        state.residence,
        item_lookup.held_with_guid(items: state.items, guid: message.item_guid)
      {
        None, _ -> told([decor.result_frame(code: decor.no_home)])
        Some(_), None -> told([decor.result_frame(code: decor.not_sold)])
        Some(residence), Some(item) -> {
          use <- character_step.unless_offered(
            state:,
            guids: [item.item_guid],
            refused: fn(guid) { told([character_step.busy_frame(guid)]) },
          )
          case decor.crate_item(tables: rules.tables, at: at(), item:) {
            Error(code) -> told([decor.result_frame(code:)])
            Ok(#(spend, new)) ->
              saved(
                store.CrateDecorItem(
                  account_id: rules.account_id,
                  character_id: state.character_id,
                  session_epoch: state.saves.session_epoch,
                  residence_id: residence.residence_id,
                  item:,
                  stack_count: case spend {
                    item_charge.StackLowered(stack_count:) -> Some(stack_count)
                    item_charge.Gone
                    | item_charge.ChargeLowered(..)
                    | item_charge.NothingToSpend -> None
                  },
                  decor: new,
                ),
                decor.SavingItem(item:, spend:, facts:, seq:),
              )
          }
        }
      }
  }
}

fn decor_at(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
) -> decor.At {
  let reward_decor =
    reward_property.owned_decor_reward(
      tables: rules.tables,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    )
  decor.At(
    residence: state.residence,
    realm_id: rules.realm_id,
    on_plot: at_home(state:, place:),
    decor: state.decor,
    currencies: state.currencies,
    account_currencies: state.account_currencies,
    owned_limit: decor.owned_limit(tables: rules.tables, reward_decor:),
    placed_limits: decor.placed_limits(tables: rules.tables, reward_decor:),
    wearer: character_step.wearer_of(state:, rules:, place:),
    quests: quest_log.view(log: state.quests),
  )
}

/// The store's answer to a change of decor, the use of a decor item or a change of the house
/// plot's plug. A save stored is the character's from here: the client hears of the money or the
/// item, then of its decor when it is on its plot, then of a new plug's house and plots, then of
/// the entries of the message that were refused, and the map is told the new building. A save the
/// store did not make changes nothing and answers HousingResult 1, for a plug 35.
pub fn decor_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  save save: decor.Save,
  answer answer: store.DecorAnswer,
) -> #(State, List(Out)) {
  let #(facts, seq) = #(save.facts, save.seq)
  let unsaved = fn(why) {
    let resent = case save {
      decor.SavingChange(change:, refusals:, ..) ->
        decor.unsaved_frames(
          realm_id: rules.realm_id,
          residence: state.residence,
          decor: state.decor,
          change:,
          refusals:,
        )
      decor.SavingItem(..) | decor.SavingPlug(..) -> []
    }
    let code = case save {
      decor.SavingChange(..) | decor.SavingItem(..) -> decor.failed
      decor.SavingPlug(..) -> house.cannot_place
    }
    character_step.intent_settled(
      state:,
      seq:,
      before: [
        Log(
          level: LogWarning,
          text: decor.save_named(save:) <> " was not saved: " <> why,
        ),
      ],
      frames: [decor.result_frame(code:), ..resent],
      told: character_step.quiet,
      copied: [],
    )
  }
  case answer {
    store.DecorNotSaved -> unsaved("the store holds something else")
    store.DecorRefused(constraint:) ->
      unsaved("the database refused it by " <> constraint)
    store.DecorSaved(added:) -> {
      // Each entry a change adds is one bought; a decor made from an item was not bought.
      let state = case save {
        decor.SavingChange(..) ->
          character_step.achievements_owed_by(
            state:,
            rules:,
            subjects: list.repeat(
              achievement_earn.DecorBought,
              list.length(added),
            ),
          )
        decor.SavingPlug(..) | decor.SavingItem(..) -> state
      }
      let held_before = state.items
      let #(change, refusals, items, item_frames) = case save {
        decor.SavingChange(change:, refusals:, ..) -> #(
          change,
          refusals,
          state.items,
          [],
        )
        decor.SavingPlug(change:, ..) -> #(change, [], state.items, [])
        decor.SavingItem(item:, spend:, ..) -> {
          let #(items, item_frame) =
            item_charge.spent(items: state.items, item:, spend:)
          #(decor.no_change, [], items, option.values([item_frame]))
        }
      }
      let decor_after = decor.applied(held: state.decor, change:, added:)
      let currencies =
        list.fold(change.currencies, state.currencies, fn(held, total) {
          currency.with_amount(
            currencies: held,
            currency_type_id: total.currency_type_id,
            total: total.after,
          )
        })
      let account_currencies =
        list.fold(
          change.account_currencies,
          state.account_currencies,
          fn(held, total) {
            account_currency.saved_total(
              account_currencies: held,
              account_currency_type_id: total.currency_type_id,
              amount: total.after,
            )
          },
        )
      let frames =
        list.flatten([
          list.map(change.currencies, fn(total) {
            currency.changed_frame(
              currency_type_id: total.currency_type_id,
              total: total.after,
            )
          }),
          list.map(change.account_currencies, fn(total) {
            account_currency.total_frame(
              account_currency_type_id: total.currency_type_id,
              total: total.after,
            )
          }),
          item_frames,
        ])
      let at_home = at_home(state:, place: facts.place)
      // The residence as the save left it.
      let residence = case save {
        decor.SavingPlug(plug:, ..) ->
          option.map(state.residence, store.with_house_plug(residence: _, plug:))
        decor.SavingChange(..) | decor.SavingItem(..) -> state.residence
      }
      // On a plot the client hears of the decor. A new plug's house and plots follow for it,
      // and its building goes to the map.
      let #(decor_frames, house_frames, house_told) = case at_home, residence {
        True, Some(residence) -> {
          let decor_frames =
            decor.changed_frames(
              realm_id: rules.realm_id,
              residence:,
              held: list.append(added, change.changed),
              removed: change.removed,
            )
          case save {
            decor.SavingChange(..) | decor.SavingItem(..) -> #(
              decor_frames,
              [],
              [],
            )
            decor.SavingPlug(..) -> #(
              decor_frames,
              house.frames(
                tables: rules.tables,
                realm_id: rules.realm_id,
                owner: store.character_id_number(state.character_id),
                residence:,
              ),
              [
                map_message.StandPlugs(unit: state.unit, plugs: [
                  house.building(tables: rules.tables, residence:),
                ]),
              ],
            )
          }
        }
        _, _ -> #([], [], [])
      }
      // A refused entry is answered with what the save left.
      let refused =
        decor.refusal_frames(
          realm_id: rules.realm_id,
          residence: own_on_screen(state:),
          decor: decor_after,
          refusals:,
        )
      // The props and doors held are those of the plot stood on: on another's, a change of the
      // own decor takes none down, and the map there is told of none.
      let #(props, taken, doors_gone) = case state.visiting {
        visit.NotVisiting -> {
          let #(props, taken) =
            decor_prop.saved(held: state.props, unit: state.unit, decor_after:)
          // A new plug, or none, has other doors than the house before it.
          let #(props, doors_gone) = case save {
            decor.SavingPlug(..) ->
              decor_prop.house_changed(held: props, unit: state.unit)
            decor.SavingChange(..) | decor.SavingItem(..) -> #(props, [])
          }
          #(props, taken, doors_gone)
        }
        visit.Entering(..) | visit.Shown(..) -> #(state.props, [], [])
      }
      // The map is told of the change first, so that no visitor reads it too early for the
      // units it moves.
      let changed = case at_home {
        True -> plot_changed(unit: state.unit, save:, change:, added:)
        False -> []
      }
      let state =
        State(
          ..state,
          account_currencies:,
          decor: decor_after,
          props:,
          residence:,
        )
      let #(state, outs) =
        holding_step.items_left(
          state:,
          rules:,
          now:,
          facts:,
          seq: Some(seq),
          left: ItemsLeft(
            logs: [],
            frames: list.flatten([
              frames,
              decor_frames,
              house_frames,
              refused,
            ]),
            items:,
            currencies:,
            buyback: state.buyback,
            spend_answered: None,
            timer: fn(held) {
              holding_step.items_timer(before: held_before, after: held, now:)
            },
          ),
        )
      // The last place saved may be inside the house that is gone. The player changes the house
      // from outside it, so the place is saved now and not at the next turn of the save timer.
      let #(state, place_saved) = case save {
        decor.SavingPlug(..) ->
          save_step.pull(state:, rules:, now:, then: after_save.Playing)
        decor.SavingChange(..) | decor.SavingItem(..) -> #(state, [])
      }
      #(
        state,
        list.flatten([
          list.map(
            list.flatten([changed, taken, doors_gone, house_told]),
            character_step.tells_map(state:, told: _),
          ),
          outs,
          place_saved,
        ]),
      )
    }
  }
}
