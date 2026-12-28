//// What the character makes and gathers: a craft, a circuit craft, a grid craft and a harvest
//// node.

import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_step
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/gather
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/tradeskill/tradeskill_step
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/world/grid_point
import genesis_prime/platform/random
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The entropy drawn for a decision of a craft or a gather (`character.CraftWaiting`).
pub fn drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  waiting waiting: character.CraftWaiting,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  case waiting {
    character.WaitingAdditive(addition:, seq:) ->
      additive_drawn(state:, rules:, addition:, seq:, entropy:)
    character.WaitingCircuitStart(starting:, facts:) ->
      circuit_start_drawn(state:, rules:, starting:, facts:, entropy:)
    character.WaitingCircuitRoll(judged:, held:, facts:) ->
      circuit_rolled(state:, rules:, judged:, held:, facts:, entropy:)
    character.WaitingGather(gathered:, facts:) ->
      gather_drawn(state:, rules:, now:, gathered:, facts:, entropy:)
  }
}

/// The answer to an ask of this feature (`character_ask.CraftReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.CraftReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadCrafting(crafted:, facts:, answer:) ->
      craft_answered(state:, rules:, now:, crafted:, facts:, answer:)
    character_ask.ReadGridCraft(save:, answer:) ->
      grid_answered(state:, rules:, now:, save:, answer:)
    character_ask.ReadGathering(gain:, facts:, answer:) ->
      gather_answered(state:, rules:, now:, gain:, facts:, answer:)
  }
}

/// The craft the unit's cast raised. One of a recipe of a circuit tradeskill that is no plain
/// one is the start of a circuit craft, raised at its press; every other is a plain craft at its
/// last go, which `craft.decide` judges over what the character holds. One that makes nothing is
/// logged and the client is told 0x853 pass 0 (it keeps a craft pending until that arrives); one
/// it accepts asks the store for the materials, the item and the experience together, and the
/// frames and the state wait for the answer.
pub fn craft_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  station station: Int,
  schematic schematic: Int,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let circuit =
    craft.schematic_row(tables: rules.tables, schematic_id: schematic)
    |> result.map(fn(row) {
      !craft_spell.is_plain(schematic: row)
      && craft_spell.is_of_a_circuit_tradeskill(
        tables: rules.tables,
        schematic: row,
      )
    })
    |> result.unwrap(False)
  use <- bool.lazy_guard(when: circuit, return: fn() {
    circuit_started(state:, rules:, station:, schematic:, count:, facts:)
  })
  let decided =
    craft.decide(
      window: state.window,
      station:,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      book: state.tradeskills,
      known: state.schematics,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      logged: state.logged,
      now_unix_ms: step.unix_milliseconds(now:),
      schematic_id: schematic,
      count:,
      bonuses: tradeskill_step.bonuses_of(state:, rules:),
    )
  case decided {
    Error(why) ->
      craft_refused(state:, schematic:, why: craft.refusal_text(why))
    Ok(crafted) ->
      character_step.asks_store(
        state: State(..state, logged: crafted.logged),
        request: store.Items(
          store.CraftItem(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_id: crafted.tradeskill_id,
            experience: crafted.entry.experience,
            experience_after: crafted.experience_after,
            taken: crafted.taken,
            satchel: crafted.satchel,
            placed: [crafted.placed],
          ),
        ),
        kind: character_ask.Crafting(crafted:, facts:),
      )
  }
}

/// The start of a circuit craft: a refusal is told as 0x854 with the craft held, since the
/// client is busy from its press until a 0x854 or a 0x853 comes; a start the rule accepts draws
/// the element of each socket.
fn circuit_started(
  state state: State,
  rules rules: Rules,
  station station: Int,
  schematic schematic: Int,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case
    circuit_craft.start(
      at: grid_at(state:, rules:, station:, facts:),
      current: state.grid_craft.current,
      schematic_id: schematic,
      count:,
      book: state.tradeskills,
      known: state.schematics,
      materials: state.materials,
      items: state.items,
      bonuses: tradeskill_step.bonuses_of(state:, rules:),
    )
  {
    Error(why) ->
      grid_unfinished(
        state:,
        what: "the start of a circuit craft of " <> craft.named(schematic),
        why: circuit_craft.refusal_text(why),
      )
    Ok(starting) ->
      character_step.draws_or(
        state:,
        count: circuit_craft.draw_bytes(sockets: starting.sockets),
        waiting: character.WaitingCraft(character.WaitingCircuitStart(
          starting:,
          facts:,
        )),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the elements: the store is asked for the materials and the craft.
pub fn circuit_start_drawn(
  state state: State,
  rules rules: Rules,
  starting starting: circuit_craft.Starting,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let start =
    grid_craft.Start(
      ..starting.start,
      socket_groups: circuit_craft.elements(
        sockets: starting.sockets,
        drawable: starting.drawable,
        entropy:,
      ),
    )
  craft_start_asked(state:, rules:, start:, facts:, seq: None)
}

/// The store is asked for the materials and the craft of `start`.
fn craft_start_asked(
  state state: State,
  rules rules: Rules,
  start start: grid_craft.Start,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
) -> #(State, List(Out)) {
  grid_saves(
    state:,
    save: grid_craft.SavingStart(start:, facts:, seq:),
    request: store.StartCraft(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      tradeskill_id: start.tradeskill_id,
      experience: start.experience,
      tradeskill_schematic2_id: start.schematic_id,
      craft_count: start.count,
      socket_groups: start.socket_groups,
      taken: start.taken,
      satchel_out: start.satchel,
    ),
  )
}

/// Whether the finish `press` of the craft held may be made at the station.
fn circuit_judged(
  state state: State,
  rules rules: Rules,
  now now: Now,
  held held: store.CurrentCraft,
  press press: TradeskillCircuitFinish,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> Result(circuit_craft.Judged, circuit_craft.Refusal) {
  circuit_craft.judge(
    at: grid_at(state:, rules:, station:, facts:),
    craft: held,
    press:,
    book: state.tradeskills,
    materials: state.materials,
    items: state.items,
    currencies: state.currencies,
    entitlements: character_step.entitlement_counts(state, rules),
    logged: state.logged,
    now_unix_ms: step.unix_milliseconds(now:),
    crafter_character_id: store.character_id_number(state.character_id),
    bonuses: tradeskill_step.bonuses_of(state:, rules:),
  )
}

/// The finish cast of a circuit craft began: the craft held is pinned to it when the whole
/// finish may be made.
fn circuit_began(
  state state: State,
  rules rules: Rules,
  now now: Now,
  client_cast_id client_cast_id: Int,
  press press: TradeskillCircuitFinish,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let what =
    "the finish cast of the circuit craft of "
    <> craft.named(press.schematic_id)
  case
    grid_craft.began(
      state: state.grid_craft,
      client_cast_id:,
      schematic_id: press.schematic_id,
      circuit: Some(press),
    )
  {
    Ok(grid_craft.State(current: Some(held), ..) as grid) ->
      case
        circuit_judged(
          state:,
          rules:,
          now:,
          held:,
          press:,
          station: press.station_unit_id,
          facts:,
        )
      {
        Ok(_) -> #(State(..state, grid_craft: grid), [])
        Error(why) ->
          grid_unfinished(state:, what:, why: circuit_craft.refusal_text(why))
      }
    Ok(grid_craft.State(current: None, ..)) | Error(Nil) ->
      grid_unfinished(
        state:,
        what:,
        why: "the character holds no circuit craft of it",
      )
  }
}

/// The finish cast of the circuit craft `held` landed: the finish is judged again over what the
/// character holds now, and then rolled.
fn circuit_landed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  held held: store.CurrentCraft,
  press press: TradeskillCircuitFinish,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case circuit_judged(state:, rules:, now:, held:, press:, station:, facts:) {
    Error(why) ->
      grid_unfinished(
        state:,
        what: "the finish of the circuit craft of "
          <> craft.named(held.tradeskill_schematic2_id),
        why: circuit_craft.refusal_text(why),
      )
    Ok(judged) ->
      character_step.draws_or(
        state:,
        count: random.word_bytes,
        waiting: character.WaitingCraft(character.WaitingCircuitRoll(
          judged:,
          held:,
          facts:,
        )),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the roll: the store is asked once for the end of the craft, the core, the
/// credits, the item or the fail item and the experience.
pub fn circuit_rolled(
  state state: State,
  rules rules: Rules,
  judged judged: circuit_craft.Judged,
  held held: store.CurrentCraft,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let #(outcome, crafted) = circuit_craft.rolled(judged:, entropy:)
  let credits = currency.credits(currencies: state.currencies)
  let credits_after = credits - judged.figures.cost
  grid_saves(
    state: State(..state, logged: crafted.logged),
    save: grid_craft.SavingCircuit(
      crafted:,
      outcome:,
      credits_after:,
      craft: held,
      facts:,
    ),
    request: store.FinishCircuit(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      craft_id: held.craft_id,
      credits_held: credits,
      credits_after:,
      tradeskill_id: crafted.tradeskill_id,
      experience: crafted.entry.experience,
      experience_after: crafted.experience_after,
      taken: crafted.taken,
      satchel: crafted.satchel,
      placed: [crafted.placed],
    ),
  )
}

/// A craft that made nothing: the log says why and the client is told 0x853 pass 0.
fn craft_refused(
  state state: State,
  schematic schematic: Int,
  why why: String,
) -> #(State, List(Out)) {
  let #(state, written) =
    character_step.writing(
      state:,
      frames: craft_spell.failed_frames(schematic_id: schematic),
    )
  #(state, [
    Log(
      level: LogWarning,
      text: "the craft of the schematic "
        <> int.to_string(schematic)
        <> " made nothing: "
        <> why,
    ),
    ..written
  ])
}

/// The store answered a craft. Saved: the materials leave the bags and the satchel, the item is
/// made (with the guid the store gave it) or its stack grows, the experience is added and the
/// recipes the new tier teaches join the set; the client is told in that order, then the
/// result. A save the store did not make changes nothing and tells pass 0. Any other answer ends
/// the connection, the state kept.
pub fn craft_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  crafted crafted: craft.Crafted,
  facts facts: unit_facts.Facts,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.StacksMade(made:) ->
      craft_saved(
        state:,
        rules:,
        now:,
        crafted:,
        facts:,
        made:,
        outcome: craft_spell.Passed(craft_spell.NoHint),
        before_result: [],
      )
    store.ItemsNotSaved ->
      craft_refused(
        state:,
        schematic: crafted.schematic_id,
        why: "a later login holds the character, or the bags, the satchel or the experience are not as held",
      )
    store.SaveRefused(constraint:) ->
      craft_refused(
        state:,
        schematic: crafted.schematic_id,
        why: "the store refused it by the constraint " <> constraint,
      )
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      holding_step.items_answer_ends(
        state:,
        named: "the craft of the schematic "
          <> int.to_string(crafted.schematic_id),
        answer:,
        held: "the bags, the satchel and the experience",
        asked: "a craft",
      )
  }
}

/// The saved craft: the state changes, and the client is told in order.
fn craft_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  crafted crafted: craft.Crafted,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
  outcome outcome: craft_spell.Outcome,
  before_result before_result: List(Frame),
) -> #(State, List(Out)) {
  let held_before = state.items
  let placed = crafted.placed
  let items =
    list.append(
      inventory.grown(
        items: inventory.lowered(items: held_before, taken: crafted.taken),
        grow: placed.grow,
      ),
      made,
    )
  let state =
    character_step.achievements_owed_by(
      state:,
      rules:,
      subjects: list.repeat(
        achievement_earn.ItemCrafted(item2_id: placed.item2_id.value),
        crafted.crafts,
      ),
    )
  let #(state, joined, experience_told) =
    tradeskill_step.earned(
      state:,
      rules:,
      entry: crafted.entry,
      experience_after: crafted.experience_after,
      satchel: crafted.satchel,
    )
  let unix_ms = step.unix_milliseconds(now:)
  let reason = item_frame.crafting
  let frames =
    list.flatten([
      list.map(crafted.taken, fn(stack) {
        inventory.lowered_frame(stack:, reason:)
      }),
      item_frame.grown_then_made_frames(
        tables: rules.tables,
        grow: placed.grow,
        made:,
        now_unix_ms: unix_ms,
        reason:,
      ),
      character_frame.supply_satchel_frames(changes: crafted.satchel),
      experience_told,
      before_result,
      [
        case outcome {
          craft_spell.Passed(hint:) ->
            craft_spell.passed_frame(
              schematic_id: crafted.schematic_id,
              item2_id: placed.item2_id.value,
              experience: crafted.experience_after - crafted.entry.experience,
              hint:,
            )
          craft_spell.Failed ->
            craft_spell.failed_item_frame(
              schematic_id: crafted.schematic_id,
              item2_id: placed.item2_id.value,
              experience: crafted.experience_after - crafted.entry.experience,
            )
        },
      ],
    ])
  earned_left(
    state:,
    rules:,
    now:,
    facts:,
    held_before:,
    items:,
    joined:,
    frames:,
  )
}

/// What a saved craft or gather leaves: the unit writes the frames once it holds the items
/// (`items_left`). Recipes that joined with no item changed still reach the unit's copy, which
/// then carries the frames.
fn earned_left(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  held_before held_before: List(HeldItem),
  items items: List(HeldItem),
  joined joined: Bool,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(state, joined_copy, frames) = case joined && items == held_before {
    True -> {
      let #(state, copied, _) =
        holding_step.items_copied(state:, items:, before: frames)
      #(state, copied, [])
    }
    False -> #(state, [], frames)
  }
  let #(state, left) =
    holding_step.items_left(
      state:,
      rules:,
      now:,
      facts:,
      seq: None,
      left: ItemsLeft(
        logs: [],
        frames:,
        items:,
        currencies: state.currencies,
        buyback: state.buyback,
        spend_answered: None,
        timer: fn(held) {
          holding_step.items_timer(before: held_before, after: held, now:)
        },
      ),
    )
  #(state, list.append(joined_copy, left))
}

/// 0x851, 0x84a or 0x84d: a start and an additive the rule refuses change nothing and the
/// client is told the craft it holds; an accepted one waits for the store, and so does the
/// intent. An additive draws where it lands first. An abandon with no craft held is answered at
/// once.
pub fn grid_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: grid_craft.Asked,
) -> #(State, List(Out)) {
  case asked {
    grid_craft.Starts(press:) ->
      case
        grid_craft.start(
          at: grid_at(state:, rules:, station: press.station_unit_id, facts:),
          current: state.grid_craft.current,
          press:,
          book: state.tradeskills,
          known: state.schematics,
          materials: state.materials,
          items: state.items,
          bonuses: tradeskill_step.bonuses_of(state:, rules:),
        )
      {
        Error(why) ->
          grid_unchanged(
            state:,
            seq:,
            what: "the start of a grid craft of the schematic "
              <> int.to_string(press.schematic_id),
            why: grid_craft.refusal_text(why),
          )
        Ok(start) ->
          craft_start_asked(state:, rules:, start:, facts:, seq: Some(seq))
      }
    grid_craft.Adds(press:) ->
      case
        grid_craft.addition(
          at: grid_at(state:, rules:, station: press.station_unit_id, facts:),
          state: state.grid_craft,
          press:,
          currencies: state.currencies,
        )
      {
        Error(why) ->
          grid_unchanged(
            state:,
            seq:,
            what: "the additive item " <> int.to_string(press.additive_item2_id),
            why: grid_craft.refusal_text(why),
          )
        Ok(addition) ->
          character_step.draws_or(
            state:,
            count: grid_craft.landing_bytes,
            waiting: character.WaitingCraft(character.WaitingAdditive(
              addition:,
              seq:,
            )),
            otherwise: fn(_) { panic as "an additive's landing takes entropy" },
          )
      }
    grid_craft.Abandons ->
      case state.grid_craft.current {
        None ->
          grid_unchanged(
            state:,
            seq:,
            what: "the abandon of a grid craft",
            why: grid_craft.refusal_text(grid_craft.NoCraft),
          )
        Some(held) ->
          grid_saves(
            state:,
            save: grid_craft.SavingAbandon(craft: held, seq:),
            request: store.AbandonCraft(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              craft_id: held.craft_id,
              additive_count: held.additive_count,
            ),
          )
      }
  }
}

fn grid_at(
  state state: State,
  rules rules: Rules,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> grid_craft.At {
  grid_craft.At(
    window: state.window,
    station:,
    player: character_step.standing_of(state:, place: facts.place),
    facts:,
    tables: rules.tables,
  )
}

fn grid_saves(
  state state: State,
  save save: grid_craft.Save,
  request request: store.GridCraftRequest,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: store.GridCraft(request:),
    kind: character_ask.GridCrafting(save:),
  )
}

/// A grid craft intent that changes nothing: the log says why and the client is told 0x854 with
/// the craft it holds, never 0x853, which clears the client's craft.
fn grid_unchanged(
  state state: State,
  seq seq: Int,
  what what: String,
  why why: String,
) -> #(State, List(Out)) {
  character_step.intent_settled(
    state:,
    seq:,
    before: [grid_nothing_line(what:, why:)],
    frames: [grid_craft.frame(current: state.grid_craft.current)],
    told: character_step.quiet,
    copied: [],
  )
}

/// A grid finish, or a circuit craft's start or finish, that makes nothing: a craft held stays,
/// and the client is told of it as after any other refusal.
fn grid_unfinished(
  state state: State,
  what what: String,
  why why: String,
) -> #(State, List(Out)) {
  let #(state, written) =
    character_step.writing(state:, frames: [
      grid_craft.frame(current: state.grid_craft.current),
    ])
  #(state, [grid_nothing_line(what:, why:), ..written])
}

fn grid_nothing_line(what what: String, why why: String) -> Out {
  Log(level: LogWarning, text: what <> " changed nothing: " <> why)
}

/// The host drew where the additive lands: the store is asked for the credits and the marker.
pub fn additive_drawn(
  state state: State,
  rules rules: Rules,
  addition addition: grid_craft.Addition,
  seq seq: Int,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let held = addition.craft
  let added =
    store.CurrentCraft(
      ..held,
      additive_count: held.additive_count + 1,
      marker: grid_craft.landed(
        marker: held.marker,
        additive: addition.additive,
        entropy:,
      ),
    )
  let credits = currency.credits(currencies: state.currencies)
  let credits_after = credits - addition.price
  grid_saves(
    state:,
    save: grid_craft.SavingAdditive(craft: added, credits_after:, seq:),
    request: store.AddAdditive(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      craft_id: held.craft_id,
      additive_count: held.additive_count,
      credits_held: credits,
      credits_after:,
      marker: added.marker,
    ),
  )
}

/// What the unit tells of the grid finish cast: a cast that begins pins the craft held, one
/// that breaks lets it go, and one that lands finishes the craft it is pinned to.
pub fn grid_finish_told(
  state state: State,
  rules rules: Rules,
  now now: Now,
  cast cast: craft_spell.FinishCast,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let client_cast_id = cast.client_cast_id
  let unpinned =
    State(
      ..state,
      grid_craft: grid_craft.unpinned(state: state.grid_craft, client_cast_id:),
    )
  case cast.event {
    craft_spell.Began(tradeskill_schematic2_id:) ->
      case
        grid_craft.began(
          state: state.grid_craft,
          client_cast_id:,
          schematic_id: tradeskill_schematic2_id,
          circuit: None,
        )
      {
        Ok(grid) -> #(State(..state, grid_craft: grid), [])
        Error(Nil) ->
          grid_unfinished(
            state:,
            what: "the finish cast of the schematic "
              <> int.to_string(tradeskill_schematic2_id),
            why: "the character holds no grid craft of it",
          )
      }
    craft_spell.BeganCircuit(press:) ->
      circuit_began(state:, rules:, now:, client_cast_id:, press:, facts:)
    craft_spell.Broke -> #(unpinned, [])
    craft_spell.Landed(station_unit_id:) ->
      case grid_craft.pinned(state: state.grid_craft, client_cast_id:) {
        Error(Nil) -> #(unpinned, [
          grid_nothing_line(
            what: "a grid or circuit finish cast that landed",
            why: "no craft held is pinned to it",
          ),
        ])
        // `pinned` found the pin, so it is this cast's.
        Ok(held) ->
          case state.grid_craft.finishing {
            Some(grid_craft.Finishing(circuit: Some(press), ..)) ->
              circuit_landed(
                state: unpinned,
                rules:,
                now:,
                held:,
                press:,
                station: station_unit_id,
                facts:,
              )
            Some(grid_craft.Finishing(circuit: None, ..)) | None ->
              grid_finished(
                state: unpinned,
                rules:,
                now:,
                held:,
                station: station_unit_id,
                facts:,
              )
          }
      }
  }
}

/// The finish of the craft `held`: the store is asked once for the end of the craft, the item
/// and the experience.
fn grid_finished(
  state state: State,
  rules rules: Rules,
  now now: Now,
  held held: store.CurrentCraft,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case
    grid_craft.finish(
      at: grid_at(state:, rules:, station:, facts:),
      craft: held,
      book: state.tradeskills,
      known: state.schematics,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      logged: state.logged,
      now_unix_ms: step.unix_milliseconds(now:),
      places: item_step.places_of(state:),
      distances: discovery.HintDistances(
        hot: rules.numbers.craft_hot_distance,
        warm: rules.numbers.craft_warm_distance,
      ),
    )
  {
    Error(why) ->
      grid_unfinished(
        state:,
        what: "the finish of the grid craft of the schematic "
          <> int.to_string(held.tradeskill_schematic2_id),
        why: grid_craft.refusal_text(why),
      )
    Ok(grid_craft.Finished(crafted:, found:, centres:, ..) as finished) ->
      grid_saves(
        state: State(..state, logged: crafted.logged),
        save: grid_craft.SavingFinish(finished:, craft: held, facts:),
        request: store.FinishCraft(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          craft_id: held.craft_id,
          additive_count: held.additive_count,
          tradeskill_id: crafted.tradeskill_id,
          experience: crafted.entry.experience,
          experience_after: crafted.experience_after,
          satchel_in: crafted.satchel,
          placed: [crafted.placed],
          centres:,
          found:,
        ),
      )
  }
}

/// The store answered a save of a grid craft. A save it did not make changes nothing, and the
/// client is told the craft it holds.
pub fn grid_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  save save: grid_craft.Save,
  answer answer: store.GridCraftAnswer,
) -> #(State, List(Out)) {
  let ended =
    State(..state, grid_craft: grid_craft.State(current: None, finishing: None))
  case answer, save {
    store.CraftNotSaved, _ ->
      grid_not_saved(
        state:,
        save:,
        why: "a later login holds the character, or a row is not as held",
      )
    store.CraftRefused(constraint:), _ ->
      grid_not_saved(
        state:,
        save:,
        why: "the store refused it by the constraint " <> constraint,
      )
    store.CraftStarted(craft_id:), grid_craft.SavingStart(start:, facts:, seq:)
    -> grid_started(state:, rules:, now:, start:, facts:, seq:, craft_id:)
    store.CraftFinished(made:),
      grid_craft.SavingCircuit(crafted:, outcome:, credits_after:, facts:, ..)
    ->
      circuit_crafted(
        state: ended,
        rules:,
        now:,
        crafted:,
        outcome:,
        credits_after:,
        facts:,
        made:,
      )
    store.AdditiveAdded, grid_craft.SavingAdditive(craft:, credits_after:, seq:)
    -> grid_added(state:, craft:, credits_after:, seq:)
    store.CraftFinished(made:), grid_craft.SavingFinish(finished:, facts:, ..)
    -> grid_crafted(state: ended, rules:, now:, finished:, facts:, made:)
    store.CraftAbandoned, grid_craft.SavingAbandon(seq:, ..) ->
      character_step.intent_settled(
        state: ended,
        seq:,
        before: [],
        frames: [grid_craft.frame(current: None)],
        told: character_step.quiet,
        copied: [],
      )
    store.CraftStarted(..), _
    | store.AdditiveAdded, _
    | store.CraftFinished(..), _
    | store.CraftAbandoned, _
    -> panic as "the store answers a grid craft save with that save's end"
  }
}

/// The saved finish: the circles stored with it are the character's, a hidden recipe it found
/// is learned and told with its circle before the 0x853, which clears the client's craft, and
/// then what any saved craft does.
fn grid_crafted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  finished finished: grid_craft.Finished,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let grid_craft.Finished(crafted:, hint:, found:, centres:) = finished
  let state =
    State(
      ..state,
      hidden_centres: dict.merge(
        state.hidden_centres,
        discovery.stored_centres(held: centres),
      ),
    )
  let #(state, logs, learned) =
    item_step.recipes_taught(
      state:,
      rules:,
      teaches: option.values([found]),
      because: "a grid craft's finish",
    )
  let #(state, outs) =
    craft_saved(
      state:,
      rules:,
      now:,
      crafted:,
      facts:,
      made:,
      outcome: craft_spell.Passed(hint),
      before_result: learned,
    )
  #(state, list.append(logs, outs))
}

/// The saved finish of a circuit craft: the credits leave, and then what any saved craft does,
/// its 0x853 passed or not.
fn circuit_crafted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  crafted crafted: craft.Crafted,
  outcome outcome: craft_spell.Outcome,
  credits_after credits_after: Int,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let state =
    State(
      ..state,
      currencies: currency.with_amount(
        currencies: state.currencies,
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
    )
  craft_saved(
    state:,
    rules:,
    now:,
    crafted:,
    facts:,
    made:,
    outcome:,
    before_result: [
      currency.changed_frame(
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
    ],
  )
}

fn grid_not_saved(
  state state: State,
  save save: grid_craft.Save,
  why why: String,
) -> #(State, List(Out)) {
  let what = grid_craft.save_text(save)
  case save {
    grid_craft.SavingStart(seq: Some(seq), ..)
    | grid_craft.SavingAdditive(seq:, ..)
    | grid_craft.SavingAbandon(seq:, ..) ->
      grid_unchanged(state:, seq:, what:, why:)
    grid_craft.SavingStart(seq: None, ..)
    | grid_craft.SavingFinish(..)
    | grid_craft.SavingCircuit(..) -> grid_unfinished(state:, what:, why:)
  }
}

/// The saved start: the materials leave the bags and the satchel and the craft is the
/// character's, its marker in the middle.
fn grid_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  start start: grid_craft.Start,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  craft_id craft_id: Int,
) -> #(State, List(Out)) {
  let held_before = state.items
  let current =
    Some(store.CurrentCraft(
      craft_id:,
      tradeskill_schematic2_id: start.schematic_id,
      craft_count: start.count,
      additive_count: 0,
      marker: grid_point.origin,
      socket_groups: start.socket_groups,
    ))
  let state =
    State(
      ..state,
      materials: supply_satchel.after(
        held: state.materials,
        changes: start.satchel,
      ),
      grid_craft: grid_craft.State(current:, finishing: None),
    )
  holding_step.items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq:,
    left: ItemsLeft(
      logs: [],
      frames: list.flatten([
        list.map(start.taken, fn(stack) {
          inventory.lowered_frame(stack:, reason: item_frame.crafting)
        }),
        character_frame.supply_satchel_frames(changes: start.satchel),
        [grid_craft.frame(current:)],
      ]),
      items: inventory.lowered(items: held_before, taken: start.taken),
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) {
        holding_step.items_timer(before: held_before, after: held, now:)
      },
    ),
  )
}

/// The saved additive: the credits leave and the marker moves.
fn grid_added(
  state state: State,
  craft craft: store.CurrentCraft,
  credits_after credits_after: Int,
  seq seq: Int,
) -> #(State, List(Out)) {
  let current = Some(craft)
  character_step.intent_settled(
    state: State(
      ..state,
      grid_craft: grid_craft.State(..state.grid_craft, current:),
      currencies: currency.with_amount(
        currencies: state.currencies,
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
    ),
    seq:,
    before: [],
    frames: [
      currency.changed_frame(
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
      grid_craft.frame(current:),
    ],
    told: character_step.quiet,
    copied: [],
  )
}

/// A harvest node the player broke (genesis_prime/character/tradeskill/gather): the host
/// draws the entropy the node's roll takes.
pub fn gather_taken(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  facts facts: unit_facts.Facts,
  gathered gathered: harvest_node.Gathered,
) -> #(State, List(Out)) {
  case
    gather.draw_bytes(tables: rules.tables, harvest: rules.harvest, gathered:)
  {
    Error(why) -> #(state, [nothing_gathered(why)])
    Ok(count) ->
      character_step.draws_or(
        state:,
        count:,
        waiting: character.WaitingCraft(character.WaitingGather(
          gathered:,
          facts:,
        )),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

fn nothing_gathered(why: gather.Nothing) -> Out {
  Log(
    level: LogWarning,
    text: "nothing is gathered: " <> gather.describe(nothing: why),
  )
}

/// The host drew the entropy of a gather: what the node gives is asked of the store as one
/// write, which takes nothing.
pub fn gather_drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  gathered gathered: harvest_node.Gathered,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let decided =
    gather.decide(
      tables: rules.tables,
      harvest: rules.harvest,
      gathered:,
      held: gather.Held(
        book: state.tradeskills,
        materials: state.materials,
        items: state.items,
        currencies: state.currencies,
        logged: state.logged,
      ),
      now_unix_ms: step.unix_milliseconds(now:),
      entropy:,
    )
  case decided {
    Error(why) -> #(state, [nothing_gathered(why)])
    Ok(gather.Decided(gain:, lines:, logged:)) -> {
      let #(state, asked) =
        character_step.asks_store(
          state: State(..state, logged:),
          request: store.Items(store.CraftItem(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_id: gain.entry.tradeskill_id,
            experience: gain.entry.experience,
            experience_after: gain.experience_after,
            taken: [],
            satchel: gain.satchel,
            placed: gain.placed,
          )),
          kind: character_ask.Gathering(gain:, facts:),
        )
      let lines = list.map(lines, fn(text) { Log(level: LogWarning, text:) })
      #(state, list.append(lines, asked))
    }
  }
}

/// The store answered a gather. Saved: the satchel's counts, the grown and made stacks and the
/// experience, told in that order. A save the store did not make changes and tells nothing, with
/// one warning. Any other answer ends the connection, the state kept.
pub fn gather_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  gain gain: gather.Gain,
  facts facts: unit_facts.Facts,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.StacksMade(made:) ->
      gather_saved(state:, rules:, now:, gain:, facts:, made:)
    store.ItemsNotSaved -> #(state, [
      Log(
        level: LogWarning,
        text: "the gather was not saved: a later login holds the character, or the bags, the satchel or the experience are not as held",
      ),
    ])
    store.SaveRefused(constraint:) -> #(state, [
      Log(
        level: LogWarning,
        text: "the gather was not saved: the store refused it by the constraint "
          <> constraint,
      ),
    ])
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      holding_step.items_answer_ends(
        state:,
        named: "the gather of a harvest node",
        answer:,
        held: "the bags, the satchel and the experience",
        asked: "a gather",
      )
  }
}

fn gather_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  gain gain: gather.Gain,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let held_before = state.items
  let grow = list.flat_map(gain.placed, fn(placed) { placed.grow })
  let items = list.append(inventory.grown(items: held_before, grow:), made)
  let #(state, joined, experience_told) =
    tradeskill_step.earned(
      state:,
      rules:,
      entry: gain.entry,
      experience_after: gain.experience_after,
      satchel: gain.satchel,
    )
  let frames =
    list.flatten([
      character_frame.supply_satchel_frames(changes: gain.satchel),
      item_frame.grown_then_made_frames(
        tables: rules.tables,
        grow:,
        made:,
        now_unix_ms: step.unix_milliseconds(now:),
        reason: vendor_purchase.loot_reason,
      ),
      experience_told,
    ])
  earned_left(
    state:,
    rules:,
    now:,
    facts:,
    held_before:,
    items:,
    joined:,
    frames:,
  )
}
