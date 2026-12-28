//// The drops a kill owes the player: their pick and money, the loot holder and the take.
////
//// - **A kill's drop** is decided at the character that takes the kill
////   (`event_step.loot_owed_by`), and no process waits for it: a creature with a list owes the player one pick of it for each item a kill
////   drops (`State.loot_owed`), and the end of the input starts the first when nothing else
////   waits (`Completing`: no ask out, no draw being answered). The pick takes 4 bytes of the
////   connection's stream (`creature_drop.pick`); the picked item is put in the player's holder
////   (`loot_holder`), which sends the loot notify and the pickup unit and asks nothing of the
////   bags, a full bag included. The holder's one timer ends the drops of a corpse when the corpse
////   ends, and a map change, a camp or a logout gives them up. The creature's list is a retail
////   record, so every dropped value is marked: the items and weights by their rows' `source`,
////   the count per kill and the stack count as `game_number` rows of source `server_choice`
////   (migration 0057).
//// - **A kill's money** is owed behind its items, as the player's share before the roll
////   (`kill_money`); at its turn it takes 4 bytes of the connection's stream and the rolled
////   amount is put in the holder as cash. The amount is this server's guess.
////
//// | a kill of a creature with no list | no item is owed |
//// | a kill of a creature with no weight (difficulty 0), or one owed for its quests only | no money is owed |
//// | a kill or a use that gives a collect objective its item | 1 of the item is owed, behind the drop; at its turn it is given only if an open objective is still short of it (what the holder holds counts): a kill's item goes to the holder as a drop does, a use's to the bags by the ask of a purchase of no cost, reason 15; no roll |
//// | a kill taken while a draw, an ask or an earlier drop waits | the drop is queued behind it and started at a later end of input, one at a time, never overwriting the one that waits |
//// | the roll is made, and the list holds a quest item (Item2Family 24 that a type 4 objective names) | the item is left out of the pick unless an open objective of an Accepted quest is still short of it, judged with the state when the entropy arrives, not when the kill happened; the rest are picked by their recorded weights (`creature_drop.only`) |
//// | the roll is made, and the list holds an item that starts a quest (Item2 `quest2IdActivation`) whose faction rule (Quest2 `questPlayerFactionEnum`) refuses the player's faction | the item is left out of the pick, judged with the character's faction when the entropy arrives; the rest keep their recorded weights; the quest's other conditions (level, prerequisites, exclusions, repeat period) are not judged (`quest_start_item`) |
//// | every item of the list is left out | nothing is picked, asked or logged as an error: the drop is over and the next owed item starts |
//// | the bags have no room for the picked item | the drop is put in the holder all the same; the bags are not touched |
//// | the corpse's time runs out | the holder's timer fires: one loot remove for the corpse and one removal of each of its pickup units are sent |
//// | a use of a creature gives a collect item | the bags are asked as for a purchase of no cost: no room is one info log line, `ItemsNotSaved` or `SaveRefused` one warning or error line, and a store that does not answer ends the connection |
//// | the picked item's Item2 row is missing | cannot happen: the load refuses the list (`creature_drop.select`), and a row that went missing ends the connection as a purchase's does |

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Log, MovesDeadline, OfLoot,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/guild/guild_step
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step
import genesis_prime/character/loot_holder
import genesis_prime/character/loot_take
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_start_item
import genesis_prime/character/tradeskill/tool_grant
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/data/message/take_loot.{type TakeLoot}
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/platform/random
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogDebug, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_drop.{type DropList}
import genesis_prime/shared/creature/kill_money
import genesis_prime/shared/unit/pinata_look
import genesis_prime/shared/unit/unit_facts
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The answer to an ask of this feature (`character_ask.LootReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.LootReading,
) -> #(State, List(Out)) {
  let character_ask.ReadTakingCash(
    loot_id:,
    currency_type_id:,
    held:,
    looter_unit_id:,
    taxing:,
    answer:,
  ) = reading
  cash_taken_answered(
    state:,
    rules:,
    now:,
    loot_id:,
    currency_type_id:,
    held:,
    looter_unit_id:,
    taxing:,
    answer:,
  )
}

/// The first owed item is started. A drop asks the host for the entropy its pick takes, with
/// the facts the unit gave at this end of input. A collect item is asked of the bags at once,
/// when an open objective is still short of it; an item the bags filled meanwhile is not given.
pub fn loot_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.loot_owed {
    [] -> #(state, [])
    [character.Rolled(drops:, corpse:), ..rest] ->
      character_step.draws_or(
        state: State(..state, loot_owed: rest),
        count: creature_drop.pick_bytes,
        waiting: character.WaitingLoot(drops:, corpse:, facts:),
        otherwise: fn(state) { #(state, []) },
      )
    [character.Money(share:, corpse:), ..rest] ->
      character_step.draws_or(
        state: State(..state, loot_owed: rest),
        count: random.word_bytes,
        waiting: character.WaitingMoney(share:, corpse:, facts:),
        otherwise: fn(state) { #(state, []) },
      )
    [character.Given(item2_id:, corpse:), ..rest] -> {
      let state = State(..state, loot_owed: rest)
      case
        collect_source.short(
          view: quest_log.view(log: state.quests),
          tables: rules.tables,
          items: state.items,
          holding: state.loot_holder,
          item: item2_id,
          materials: state.materials,
        )
      {
        True ->
          case corpse {
            Some(corpse) ->
              loot_held(
                state:,
                rules:,
                now:,
                corpse:,
                loot_type: loot_holder.ItemLoot(item2_id:),
                count: 1,
                facts:,
              )
            None ->
              loot_granted(state:, rules:, now:, item2_id:, count: 1, facts:)
          }
        False -> loot_started(state:, rules:, now:, facts:)
      }
    }
    [character.Tool(item2_id:), ..rest] -> {
      let state = State(..state, loot_owed: rest)
      case tool_grant.held(items: state.items, item2_id:) {
        True -> loot_started(state:, rules:, now:, facts:)
        False ->
          holding_step.given(
            state:,
            rules:,
            now:,
            facts:,
            item2_id:,
            count: 1,
            logged_as: "a talk gives the gathering tool Item2 "
              <> int.to_string(item2_id.value),
          )
      }
    }
    [character.Taking(loot_id:), ..rest] ->
      loot_take_started(
        state: State(..state, loot_owed: rest),
        rules:,
        now:,
        facts:,
        loot_id:,
      )
  }
}

/// The client's 0x014F: a take the client's checks would not have sent is logged and settled
/// (`loot_take.clicked`); one that holds owes the take of the drop, which the end of the input
/// starts (`loot_take_started`) once nothing else is out.
pub fn loot_take_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  take take: TakeLoot,
) -> #(State, List(Out)) {
  case
    loot_take.clicked(
      holder: state.loot_holder,
      take:,
      dead: facts.life.dead,
      player: character_step.standing_of(state:, place: facts.place),
      tables: rules.tables,
    )
  {
    Ok(drop) -> loot_taking_owed(state:, seq:, loot_ids: [drop.loot_id])
    Error(refusal) ->
      character_step.intent_settled(
        state:,
        seq:,
        before: [
          Log(
            level: case loot_take.expected(refusal:) {
              True -> LogDebug
              False -> LogWarning
            },
            text: "the take of loot "
              <> int.to_string(take.loot_id)
              <> " was refused: "
              <> loot_take.describe(refusal:),
          ),
        ],
        frames: [],
        told: character_step.quiet,
        copied: [],
      )
  }
}

/// The client's 0x01AD: the takes of every drop in reach, in loot id order
/// (`loot_take.vacuumed`).
pub fn loot_vacuum_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  loot_taking_owed(
    state:,
    seq:,
    loot_ids: loot_take.vacuumed(
      holder: state.loot_holder,
      dead: facts.life.dead,
      player: character_step.standing_of(state:, place: facts.place),
      tables: rules.tables,
    ),
  )
}

/// The takes owed for the loot ids, but for any the character already owes or has out, and the
/// intent settled: the drops stay in the holder until the store has saved each take.
fn loot_taking_owed(
  state state: State,
  seq seq: Int,
  loot_ids loot_ids: List(Int),
) -> #(State, List(Out)) {
  let new_ids =
    list.filter(loot_ids, fn(loot_id) { !loot_taking(state:, loot_id:) })
  character_step.intent_settled(
    state: State(
      ..state,
      loot_owed: list.append(
        state.loot_owed,
        list.map(new_ids, fn(loot_id) { character.Taking(loot_id:) }),
      ),
    ),
    seq:,
    before: [],
    frames: [],
    told: character_step.quiet,
    copied: [],
  )
}

/// Whether the take of the loot id is owed, being rolled or out with the store.
fn loot_taking(state state: State, loot_id loot_id: Int) -> Bool {
  let item_take = vendor_purchase.Taking(loot_id:)
  list.contains(state.loot_owed, character.Taking(loot_id:))
  || case state.asking {
    Some(character_ask.Buying(purchase:, ..)) -> purchase.kind == item_take
    Some(character_ask.TakingCash(loot_id: asked, ..)) -> asked == loot_id
    Some(_) | None -> False
  }
  || case state.rolling {
    Some(character.Rolling(
      waiting: character.WaitingPurchase(purchase:, ..),
      ..,
    )) -> purchase.kind == item_take
    Some(_) | None -> False
  }
}

/// The take of a drop the player asked for is started: a drop the holder no longer holds (its
/// corpse ran out meanwhile) goes on to the next owed item; cash asks the store to set the
/// currency, and an item asks for the stack as a purchase of no cost (`vendor_purchase.taking`).
/// A bag with no room keeps the drop in the holder and goes on to the next owed item.
fn loot_take_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  loot_id loot_id: Int,
) -> #(State, List(Out)) {
  case loot_holder.find(holder: state.loot_holder, loot_id:) {
    Error(Nil) -> loot_started(state:, rules:, now:, facts:)
    Ok(
      loot_holder.Drop(loot_type: loot_holder.CashLoot(currency_type_id:), ..) as drop,
    ) -> {
      let held = currency.held(currencies: state.currencies, currency_type_id:)
      let after =
        currency.added(
          held:,
          paid: guild_perk_bonus.raised(
            guild.bonus(
              state: state.guild,
              tables: rules.tables,
              now_unix_ms: step.unix_milliseconds(now:),
            ),
            guild_perk_bonus.Currency(currency_type_id),
            drop.count,
          ),
          cap: currency.cap(tables: rules.tables, currency_type_id:),
        )
      let #(request, taxing) =
        cash_request(state:, rules:, currency_type_id:, held:, after:)
      character_step.asks_store(
        state:,
        request: store.Items(request),
        kind: character_ask.TakingCash(
          loot_id:,
          currency_type_id:,
          held:,
          looter_unit_id: facts.own_unit_id,
          taxing:,
        ),
      )
    }
    Ok(loot_holder.Drop(loot_type: loot_holder.ItemLoot(item2_id:), ..) as drop) -> {
      let taken =
        vendor_purchase.taking(
          loot_id:,
          item2_id:,
          count: drop.count,
          materials: state.materials,
          items: state.items,
          currencies: state.currencies,
          tables: rules.tables,
          now_unix_ms: step.unix_milliseconds(now:),
          logged: state.logged,
        )
      let #(state, outs) =
        holding_step.purchase_decided(
          state:,
          rules:,
          facts:,
          seq: None,
          before: [],
          taken:,
        )
      // A refusal the rule cannot decide ends the connection, which `purchase_decided` wrote, so
      // only a refusal with effects goes on to the next owed take.
      let refused =
        taken
        |> result.map(vendor_purchase.is_refused)
        |> result.unwrap(or: False)
      case refused {
        True -> {
          let #(state, more) = loot_started(state:, rules:, now:, facts:)
          #(state, list.append(outs, more))
        }
        False -> #(state, outs)
      }
    }
  }
}

/// The drop of the loot id has left the holder, a take that the store saved: the 0x08A5 that
/// tells the client the looter took it, and the move of the holder's timer. A drop the holder
/// no longer held (its corpse ran out while the store was asked) tells the client nothing.
pub fn loot_left_holder(
  state state: State,
  now now: Now,
  loot_id loot_id: Int,
  looter_unit_id looter_unit_id: Int,
) -> #(State, List(Frame), List(Out)) {
  case loot_holder.find(holder: state.loot_holder, loot_id:) {
    Error(Nil) -> #(state, [], [])
    Ok(drop) -> {
      let #(holder, moves) =
        loot_holder.without(
          holder: state.loot_holder,
          loot_id:,
          now_ms: now.monotonic_ms,
        )
      #(
        State(..state, loot_holder: holder),
        [loot_holder.taken_frame(drop:, looter_unit_id:)],
        list.map(moves, fn(move) { MovesDeadline(timer: OfLoot, move:) }),
      )
    }
  }
}

/// What the store is asked for a take of cash, and the tax it asks with: looted credits of a
/// guild with the tax on go to the purse and the guild's bank together, any other sum to the
/// purse alone.
fn cash_request(
  state state: State,
  rules rules: Rules,
  currency_type_id currency_type_id: Int,
  held held: Int,
  after after: Int,
) -> #(store.ItemsRequest, Option(character_ask.Taxing)) {
  let session_epoch = state.saves.session_epoch
  case guild.taxing_guild(state: state.guild) {
    Some(guild) if currency_type_id == currency.credits_type -> #(
      store.TakeTaxedCredits(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch:,
        held:,
        after:,
        guild:,
      ),
      Some(character_ask.Taxing(guild:, after:)),
    )
    _ -> #(
      store.SetCurrency(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch:,
        currency_type_id:,
        held:,
        after:,
      ),
      None,
    )
  }
}

/// The store answered the set of a currency for a take of cash: the total the answer holds, the
/// client's frames and the answer to the looter, and the drop out of the holder; or the failure
/// logged once and the drop kept. A total short of the one asked paid the guild's tax, which the
/// guilds service is told.
pub fn cash_taken_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  loot_id loot_id: Int,
  currency_type_id currency_type_id: Int,
  held held: Int,
  looter_unit_id looter_unit_id: Int,
  taxing taxing: Option(character_ask.Taxing),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let what = "the take of the cash of loot " <> int.to_string(loot_id)
  case answer {
    store.CurrencySet(amount:) -> {
      let state =
        State(
          ..state,
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id:,
            total: amount,
          ),
        )
      let #(state, taken, moves) =
        loot_left_holder(state:, now:, loot_id:, looter_unit_id:)
      let #(state, written) =
        character_step.writing(
          state:,
          frames: list.append(
            currency.total_frames(
              currency_type_id:,
              before: held,
              total: amount,
            ),
            taken,
          ),
        )
      let #(state, told) = case taxing {
        Some(character_ask.Taxing(guild: taxed, after:)) if amount < after ->
          guild_step.guild_decided(
            state:,
            decided: guild.tax_paid(
              state: state.guild,
              player: guild_step.guild_player(state:, rules:),
              guild: taxed,
            ),
          )
        _ -> #(state, [])
      }
      #(state, list.flatten([written, moves, told]))
    }
    store.ItemsNotSaved as answer
    | store.SaveRefused(..) as answer
    | store.ItemsSaved as answer
    | store.ItemMade(..) as answer
    | store.StacksMade(..) as answer
    | store.Bought(..) as answer
    | store.Sold(..) as answer
    | store.TurnedIn(..) as answer
    | store.DailyLoginClaimed(..) as answer
    | store.RewardTrackClaimed(..) as answer
    | store.RewardTrackAlreadyClaimed(..) as answer
    | store.DailyLoginAlreadyClaimed(..) as answer ->
      character_step.currency_set_missed(state:, what:, answer:)
  }
}

/// The host drew the entropy of a drop's pick: the item is the pick of the list's items that
/// this player may be given now (`collect_source.rollable`, and `quest_start_item.allows` for the
/// player's faction as the loaded character holds it), and the bags are asked to hold
/// `GameNumbers.loot_stack_count` of it. A list with none left drops nothing.
pub fn loot_drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  drops drops: DropList,
  corpse corpse: loot_holder.Corpse,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let state = State(..state, rolling: None)
  let view = quest_log.view(log: state.quests)
  let keep = fn(item) {
    collect_source.rollable(
      view:,
      tables: rules.tables,
      items: state.items,
      holding: state.loot_holder,
      item: Item2Id(item),
      materials: state.materials,
    )
    && quest_start_item.allows(
      tables: rules.tables,
      faction: state.loaded.faction_id,
      item: Item2Id(item),
    )
  }
  case creature_drop.only(list: drops, keep:) {
    Some(rollable_drops) ->
      loot_held(
        state:,
        rules:,
        now:,
        corpse:,
        loot_type: loot_holder.ItemLoot(
          Item2Id(creature_drop.pick(list: rollable_drops, entropy:)),
        ),
        count: rules.numbers.loot_stack_count,
        facts:,
      )
    None -> loot_started(state:, rules:, now:, facts:)
  }
}

/// The host drew the entropy of a kill's money: the rolled amount of cash, in credits, is put
/// in the holder at the corpse.
pub fn money_drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  share share: Float,
  corpse corpse: loot_holder.Corpse,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  loot_held(
    state: State(..state, rolling: None),
    rules:,
    now:,
    corpse:,
    loot_type: loot_holder.CashLoot(currency.credits_type),
    count: kill_money.amount(
      share:,
      spread: rules.numbers.kill_money_spread,
      entropy:,
    ),
    facts:,
  )
}

/// The drop of `count` of the loot is put in the holder at the corpse it came from, and the
/// client is sent it; the bags are not asked, a full bag included. The next owed item goes on
/// at once, as the holder asks nothing.
fn loot_held(
  state state: State,
  rules rules: Rules,
  now now: Now,
  corpse corpse: loot_holder.Corpse,
  loot_type loot_type: loot_holder.LootKind,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let loot_holder.Held(holder:, frames:, moves:) =
    loot_holder.hold(
      holder: state.loot_holder,
      corpse:,
      loot_type:,
      count:,
      look: pinata_look.choose(tables: rules.tables, loot: case loot_type {
        loot_holder.ItemLoot(item2_id:) -> pinata_look.Item(item2_id:)
        loot_holder.CashLoot(..) -> pinata_look.Cash(amount: count)
      }),
      now_ms: now.monotonic_ms,
    )
  let #(state, written) =
    character_step.writing(state: State(..state, loot_holder: holder), frames:)
  let #(state, next) = loot_started(state:, rules:, now:, facts:)
  #(
    state,
    list.flatten([
      written,
      list.map(moves, fn(move) { MovesDeadline(timer: OfLoot, move:) }),
      next,
    ]),
  )
}

/// The bags are asked to hold `count` of the item, as for a purchase of no cost. A bag with no
/// room loses the item with one log line. Only an item a use gave comes here: a kill's drops
/// go to the holder.
fn loot_granted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  item2_id item2_id: Item2Id,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  holding_step.purchase_decided(
    state:,
    rules:,
    facts:,
    seq: None,
    before: [],
    taken: vendor_purchase.looted(
      item2_id:,
      count:,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    ),
  )
}

/// The loot holder's timer ran out: the drops whose corpses are gone are removed.
pub fn holder_timer_fired(
  state state: State,
  rules _rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let loot_holder.Held(holder:, frames:, moves:) =
    loot_holder.due(holder: state.loot_holder, now_ms: now.monotonic_ms)
  let #(state, written) =
    character_step.writing(state: State(..state, loot_holder: holder), frames:)
  #(
    state,
    list.append(
      written,
      list.map(moves, fn(move) { MovesDeadline(timer: OfLoot, move:) }),
    ),
  )
}
