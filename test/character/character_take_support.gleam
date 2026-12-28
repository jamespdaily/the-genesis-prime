//// What the tests of the take and the vacuum share (`character_loot_take_test`): a character whose
//// holder holds drops at set distances from the player, the client's take and vacuum as the unit
//// forwards them, the end of an input as the connection fires it, and what a step wrote.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/loot_holder.{type Drop, Corpse}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/loot_taken.{type LootTaken}
import genesis_prime/data/message/take_loot.{TakeLoot}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/world/start_place
import genesis_prime/shared/unit/pinata_look.{Look}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import support/facts_support
import support/game_connection_support
import unit/life/player_life_support

/// The unit id of the first corpse the drops lie at: the drop of index `n` lies at unit `first_corpse + n`.
pub const first_corpse = 7

/// The monotonic time the tests' corpses end at: after every step of these tests.
pub const corpse_ends_ms = 60_000

/// The place `distance` ground units east of the place the tests' player stands at.
pub fn east_of_the_player(distance distance: Float) -> start_place.Place {
  let player = game_connection_support.entry_place()
  game_connection_support.standing_at(
    x: start_place.x(player) +. distance,
    y: start_place.y(player),
    z: start_place.z(player),
  )
}

/// The player's state with each drop put in its holder: the item, the count and how far from the
/// player its corpse lies. Every pickup unit carries the look of item 7439 (creature 29195, display
/// 26493), which no take test reads. The drops get the loot ids of the holder in order and each lies at a
/// corpse of its own.
pub fn holding(
  state state: State,
  drops drops: List(#(Int, Int, Float)),
) -> State {
  list.index_fold(drops, state, fn(state, drop, index) {
    let #(item2, count, distance) = drop
    let held =
      loot_holder.hold(
        holder: state.loot_holder,
        corpse: Corpse(
          unit_id: first_corpse + index,
          place: east_of_the_player(distance:),
          deadline_ms: corpse_ends_ms,
        ),
        item2_id: Item2Id(item2),
        count:,
        look: Look(creature_id: 29_195, display_info_id: 26_493),
        now_ms: 0,
      )
    character.State(..state, loot_holder: held.holder)
  })
}

/// The drop of the holder at this index, in the order the drops were put in.
pub fn drop_at(state state: State, index index: Int) -> Drop {
  let assert Ok(drop) = list.drop(state.loot_holder.drops, index) |> list.first
    as "the test put that many drops in the holder"
  drop
}

/// The holder's drop at the index, changed by `change`.
pub fn changed_drop(
  state state: State,
  index index: Int,
  change change: fn(Drop) -> Drop,
) -> State {
  let holder = state.loot_holder
  character.State(
    ..state,
    loot_holder: loot_holder.Holder(
      ..holder,
      drops: list.index_map(holder.drops, fn(drop, at) {
        case at == index {
          True -> change(drop)
          False -> drop
        }
      }),
    ),
  )
}

/// The holder's drop at the index made a cash drop of `amount` of the currency type: the
/// client's loot type 2, whose id in its table is the currency type.
pub fn made_cash(
  state state: State,
  index index: Int,
  currency_type_id currency_type_id: Int,
  amount amount: Int,
) -> State {
  changed_drop(state:, index:, change: fn(drop) {
    loot_holder.Drop(
      ..drop,
      loot_type: loot_holder.CashLoot,
      item2_id: Item2Id(currency_type_id),
      count: amount,
    )
  })
}

/// The holder with its drops in the reverse of the order they were put in, so a rule that takes
/// them in loot id order is told from one that takes them as the holder lists them.
pub fn reversed(state state: State) -> State {
  character.State(
    ..state,
    loot_holder: loot_holder.Holder(
      ..state.loot_holder,
      drops: list.reverse(state.loot_holder.drops),
    ),
  )
}

/// The facts of a player who is dead, at the place the tests' player stands at.
pub fn dead_facts() -> unit_facts.Facts {
  shown.facts(
    picture: dict.new(),
    addresses: dict.new(),
    life: player_life_support.dead(),
    control: facts_support.free(),
    place: game_connection_support.entry_place(),
    own_unit_id: facts_support.own_unit_id,
    now_ms: 0,
  )
}

/// The client's take of the drop as the unit forwards it, with the player's facts.
pub fn take(drop drop: Drop) -> character_message.Message {
  take_naming(
    owner_unit_id: drop.corpse.unit_id,
    loot_id: drop.loot_id,
    one_item: 0,
  )
}

/// The client's take naming this owner, this loot id and this bit.
pub fn take_naming(
  owner_unit_id owner_unit_id: Int,
  loot_id loot_id: Int,
  one_item one_item: Int,
) -> character_message.Message {
  forwarded(
    intent: intent_character.LootTake(take: TakeLoot(
      owner_unit_id:,
      loot_id:,
      one_item:,
    )),
    facts: facts_support.none(),
  )
}

/// The client's vacuum as the unit forwards it.
pub fn vacuum() -> character_message.Message {
  forwarded(intent: intent_character.LootVacuum, facts: facts_support.none())
}

/// A forwarded intent with these facts, numbered 1.
pub fn forwarded(
  intent intent: intent_character.Intent,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  character_message.Forwarded(seq: 1, intent:, facts:)
}

/// One input of the connection: the message, then the end of the input when the character owes
/// something, as the connection fires it: the state after and every out of both.
pub fn input(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  let #(state, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  case character.owes_completion(state:) {
    False -> #(state, outs)
    True -> {
      let #(state, more) =
        character_rule.step(
          state:,
          rules:,
          now: world_entry_support.now(),
          message: loot.end_of_input(),
        )
      #(state, list.append(outs, more))
    }
  }
}

/// The inputs in order: the state after and every out.
pub fn inputs(
  state state: State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
) -> #(State, List(Out)) {
  list.fold(messages, #(state, []), fn(so_far, message) {
    let #(state, outs) = input(state: so_far.0, rules:, message:)
    #(state, list.append(so_far.1, outs))
  })
}

/// The 0x08A5 frames the outs write, decoded.
pub fn taken_frames(outs outs: List(Out)) -> List(LootTaken) {
  loot.written(outs:)
  |> list.filter(fn(frame) { frame.message_id == loot_taken.message_id })
  |> list.map(fn(frame) {
    let assert Ok(message) = loot_taken.decode(frame.body)
      as "the rule wrote an answer the client's reader reads"
    message
  })
}

/// The refused step changed nothing the player sees or holds: the state is the state before but
/// for the barrier of the intent's seq, no frame was written, and nothing was asked.
pub fn unchanged(
  before before: State,
  after after: State,
  outs outs: List(Out),
  why why: String,
) -> Nil {
  assert character.State(..after, barrier: before.barrier) == before
    as { why <> ": the state is as it was" }
  assert loot.written(outs:) == []
    as { why <> ": nothing is written to the client" }
  assert !list.any(outs, loot.is_ask) as { why <> ": the store is not asked" }
  assert list.all(outs, fn(out) {
    case out {
      character_out.Ends(..) -> False
      _ -> True
    }
  })
    as { why <> ": the connection goes on" }
}

/// The message is accepted as the control of a refusal: it asks the store for the item, so the
/// refusal beside it is of the one thing that was changed.
pub fn asks_for(
  state state: State,
  rules rules: character_settings.Rules,
  message message: character_message.Message,
  item2_id item2_id: Int,
  why why: String,
) -> Nil {
  let #(_, outs) = input(state:, rules:, message:)
  assert loot.asked_item(outs:) == Ok(item2_id)
    as { why <> ": the control is accepted" }
}
