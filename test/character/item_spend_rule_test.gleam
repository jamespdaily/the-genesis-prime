//// The optimistic item spend at the layers that decide it (part 7b2; the Design's 4.6,
//// R9, R12, R13, part 0 rows F to I and decision 2): the unit's pure press and copy rule
//// (`copies.predicted`, `copies.take`) and the character's pure `Spend` rule
//// (`character_rule.step`), driven by a small scene that carries the messages between them
//// the way the processes will, one sender's messages in order.
////
//// The scene keeps what the player's client shows of each item, folded from every frame the
//// unit writes: the predicted frame of a press, each copy's `before` and each true frame. The
//// expected values are the store's own rows after each store write and the client's frames
//// (`opcode.0x17f`, `opcode.0xca`, `opcode.0x148`, `opcode.0x111`: absolute values, so the
//// client holds what the last frame said).
////
//// The host of this step holds every input of the connection while the character's ask is out,
//// so a second press, a copy that crosses a press and a `Spend` during another ask cannot reach
//// the rule outside these tests until the processes split. Each such row says so; none is a
//// connection test.

import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/barrier
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ask, Breaks, Ends, Log, ToUnit,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/action_set
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_charges_changed
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/item_removed
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{
  type HeldItem, DeleteItem, ForItems, ItemsNotSaved, ItemsSaved, SpendItem,
}
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/unit/copy.{BarsChanged, ItemsChanged, ItemsKind}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/player/copies.{type Copies, Applied, Stale}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import qcheck
import shared/item/item_charge_support as support_items
import support/character_tables
import support/facts_support
import support/fixture_tables
import tools/owned_test

const single_guid = 4_000_001

const stack_guid = 4_000_002

/// What the client shows of an item: its count and its charges.
type Shown {
  Shown(count: Int, charges: Int)
}

/// The unit and the character with the messages between them and what the client shows.
type Scene {
  Scene(
    tables: table_store.Tables,
    rules: Rules,
    address: UnitAddress,
    unit: Copies,
    character: State,
    /// What the store holds.
    store: List(HeldItem),
    client: Dict(Int, Shown),
    /// The message ids the unit wrote to the client, in order.
    written: List(Int),
    /// The unit's messages for the character, oldest first.
    to_character: List(character_message.Message),
    /// The character's copies for the unit, oldest first.
    to_unit: List(unit_message.CharacterMessage),
    /// The store request the character is waiting on.
    asked: Option(#(store.Request, character_ask.Kind)),
    logs: List(#(step.LogLevel, String)),
    /// The connection the character ended, with its line.
    ended: Option(String),
    /// Whether the unit left: the character's copies are dropped.
    unit_gone: Bool,
  )
}

/// A player holding `items`, whose unit and character agree and whose client shows them.
fn scene(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
) -> Scene {
  let character =
    world_entry_support.character(class: 4, faction: 167, level: 3)
  let #(_, played, entered) =
    world_entry_support.entry_holding_played(tables:, character:, items:)
  let character = State(..played, items:)
  Scene(
    tables:,
    rules: world_entry_support.character_rules(character: played, tables:),
    address: entered.address,
    unit: copies.Copies(..entered.copies, items:),
    character:,
    store: items,
    client: shown_of(items:),
    written: [],
    to_character: [],
    to_unit: [],
    asked: None,
    logs: [],
    ended: None,
    unit_gone: False,
  )
}

fn shown_of(items items: List(HeldItem)) -> Dict(Int, Shown) {
  list.map(items, fn(item) {
    #(
      item.item_guid,
      Shown(count: item.stack_count, charges: item.words.charges),
    )
  })
  |> dict.from_list
}

/// The client's view after a frame: what each inventory frame of the spend says.
fn shown_after(
  client client: Dict(Int, Shown),
  frame frame: Frame,
) -> Dict(Int, Shown) {
  case frame.message_id {
    0x017F -> {
      let assert Ok(changed) = item_count_changed.decode(frame.body)
        as "the 0x17f decodes"
      case dict.get(client, changed.item_guid) {
        Ok(held) ->
          dict.insert(
            client,
            changed.item_guid,
            Shown(..held, count: changed.count),
          )
        Error(Nil) -> client
      }
    }
    0x00CA -> {
      let assert Ok(changed) = item_charges_changed.decode(frame.body)
        as "the 0xca decodes"
      case dict.get(client, changed.item_guid) {
        Ok(held) ->
          dict.insert(
            client,
            changed.item_guid,
            Shown(..held, charges: changed.charges),
          )
        Error(Nil) -> client
      }
    }
    0x0148 -> {
      let assert Ok(removed) = item_removed.decode(frame.body)
        as "the 0x148 decodes"
      dict.delete(client, removed.item_guid)
    }
    0x0111 -> {
      let assert Ok(added) = item_added.decode(frame.body)
        as "the 0x111 decodes"
      let item = added.held_item.item
      dict.insert(
        client,
        item.item_guid,
        Shown(count: item.stack_count, charges: item.charges),
      )
    }
    // The set an unlock item opened: no item changes.
    0x019D -> client
    other ->
      panic as {
        "a frame of the scene is no inventory frame: " <> int.to_string(other)
      }
  }
}

fn written(scene scene: Scene, frames frames: List(Frame)) -> Scene {
  Scene(
    ..scene,
    client: list.fold(frames, scene.client, fn(client, frame) {
      shown_after(client:, frame:)
    }),
    written: list.append(
      scene.written,
      list.map(frames, fn(f) { f.message_id }),
    ),
  )
}

fn limits(scene scene: Scene, item item: HeldItem) -> #(Option(Int), Int) {
  let tables = scene.tables
  let assert Ok(stack_limit) =
    item_property.stack_limit(tables:, item2_id: item.item2_id.value)
    as "the row is in the tables"
  let assert Ok(max_charges) =
    item_property.max_charges(tables:, item2_id: item.item2_id.value)
    as "the row is in the tables"
  #(stack_limit, max_charges)
}

/// The unit's press of the item `guid`: what the unit holds lowered, the predicted frame
/// written, and a `Spend` for the character. `Error(Nil)` when the unit holds no such item: the
/// press is refused at the press (`cast.use_item` finds no item at the place).
fn press(scene scene: Scene, guid guid: Int) -> Result(Scene, Nil) {
  use item <- result.try(
    list.find(scene.unit.items, fn(held) { held.item_guid == guid }),
  )
  let #(stack_limit, max_charges) = limits(scene:, item:)
  case copies.predicted(copies: scene.unit, item:, stack_limit:, max_charges:) {
    None -> Error(Nil)
    Some(copies.Predicted(copies: unit, ref:, frame:)) ->
      Ok(
        Scene(
          ..written(scene:, frames: [frame]),
          unit:,
          to_character: list.append(scene.to_character, [
            character_message.Spend(
              from: scene.address,
              ref:,
              item_guid: guid,
              facts: facts_support.none(),
              gives: item_gives.nothing,
            ),
          ]),
        ),
      )
  }
}

/// What the character decided, taken into the scene.
fn carried(scene scene: Scene, outs outs: List(Out)) -> Scene {
  list.fold(outs, scene, fn(scene, out) {
    case out {
      Ask(request:, kind:) -> Scene(..scene, asked: Some(#(request, kind)))
      ToUnit(message:) ->
        Scene(..scene, to_unit: list.append(scene.to_unit, [message]))
      Log(level:, text:) ->
        Scene(..scene, logs: list.append(scene.logs, [#(level, text)]))
      Ends(text:, ..) | Breaks(text:) -> Scene(..scene, ended: Some(text))
      _ -> scene
    }
  })
}

fn the_character_takes(
  scene scene: Scene,
  message message: character_message.Message,
) -> Scene {
  let #(character, outs) =
    character_rule.step(
      state: scene.character,
      rules: scene.rules,
      now: world_entry_support.now(),
      message:,
    )
  carried(scene: Scene(..scene, character:), outs:)
}

/// The character takes the unit's oldest message, when it waits on no store answer.
fn deliver_spend(scene scene: Scene) -> Scene {
  case scene.to_character, scene.asked {
    [message, ..rest], None ->
      the_character_takes(scene: Scene(..scene, to_character: rest), message:)
    [], _ | _, Some(_) -> scene
  }
}

/// How the store answers the character's ask.
type Answer {
  /// It writes what was asked when the row is as the request holds it, as the real store does
  /// (`spend_character_item.sql` fences on the held count and charges).
  Writes
  /// It refuses the write (`ItemsNotSaved`).
  Refuses
  /// It cannot answer.
  Unavailable
}

fn answer(scene scene: Scene, how how: Answer) -> Scene {
  case scene.asked {
    None -> scene
    Some(#(request, _)) -> {
      let #(store_rows, answer) = case how {
        Unavailable -> #(scene.store, store.Unavailable)
        Refuses -> #(scene.store, ForItems(ItemsNotSaved))
        Writes -> write(rows: scene.store, request:)
      }
      the_character_takes(
        scene: Scene(..scene, store: store_rows, asked: None),
        message: character_message.Answered(outcome: character_ask.Answered(
          answer:,
        )),
      )
    }
  }
}

fn write(
  rows rows: List(HeldItem),
  request request: store.Request,
) -> #(List(HeldItem), store.Answer) {
  case request {
    store.Items(SpendItem(item:, stack_count:, charges:, ..)) ->
      case list.contains(rows, item) {
        False -> #(rows, ForItems(ItemsNotSaved))
        True -> #(
          list.map(rows, fn(row) {
            case row == item {
              True ->
                store.HeldItem(
                  ..row,
                  stack_count:,
                  words: store.ItemWords(..row.words, charges:),
                )
              False -> row
            }
          }),
          ForItems(ItemsSaved),
        )
      }
    store.Items(DeleteItem(item:, ..)) ->
      case list.contains(rows, item) {
        False -> #(rows, ForItems(ItemsNotSaved))
        True -> #(
          list.filter(rows, fn(row) { row != item }),
          ForItems(ItemsSaved),
        )
      }
    _ -> panic as "the scene's character asks only for a spend"
  }
}

/// The character gives the unit `count` more of the stack, as a reward does: its items and
/// the store's, and a copy whose `before` is the reward's 0x17f.
fn reward(scene scene: Scene, count count: Int) -> Scene {
  case
    scene.asked,
    list.find(scene.character.items, fn(i) { i.item_guid == stack_guid })
  {
    None, Ok(held) -> {
      let grown = store.HeldItem(..held, stack_count: held.stack_count + count)
      let items = replaced(items: scene.character.items, with: grown)
      changed_by_the_character(scene:, items:, before: [
        item_frame.count_changed_frame(
          guid: stack_guid,
          count: grown.stack_count,
          reason: 0,
        ),
      ])
    }
    Some(_), _ | None, Error(Nil) -> scene
  }
}

/// The item ran out for the character, as the expiry timer's delete leaves it: a copy whose
/// `before` is the 0x148 of the reason Expired.
fn expire(scene scene: Scene, guid guid: Int) -> Scene {
  case
    scene.asked,
    list.any(scene.character.items, fn(i) { i.item_guid == guid })
  {
    None, True ->
      changed_by_the_character(
        scene:,
        items: list.filter(scene.character.items, fn(i) { i.item_guid != guid }),
        before: [item_frame.item_removed_frame(guid:, reason: 26)],
      )
    Some(_), _ | None, False -> scene
  }
}

fn replaced(
  items items: List(HeldItem),
  with changed: HeldItem,
) -> List(HeldItem) {
  list.map(items, fn(item) {
    case item.item_guid == changed.item_guid {
      True -> changed
      False -> item
    }
  })
}

fn changed_by_the_character(
  scene scene: Scene,
  items items: List(HeldItem),
  before before: List(Frame),
) -> Scene {
  let #(barrier, revision) =
    barrier.sent(barrier: scene.character.barrier, kind: ItemsKind)
  Scene(
    ..scene,
    character: State(..scene.character, items:, barrier:),
    store: items,
    to_unit: list.append(scene.to_unit, [
      unit_message.Copy(
        from: scene.character.address,
        revision:,
        change: ItemsChanged(
          items:,
          answered: scene.character.spend_answered,
          schematics: scene.character.schematics,
          generic_unlocks: set.from_list(scene.character.generic_unlocks),
          looks: set.new(),
          collected: scene.character.collected,
          offered: set.new(),
        ),
        before:,
      ),
    ]),
  )
}

/// The unit takes the character's oldest copy: its `before` frames, then each true frame.
fn deliver_copy(scene scene: Scene) -> Scene {
  case scene.to_unit {
    [] -> scene
    [unit_message.Copy(revision:, change:, before:, ..), ..rest] -> {
      let scene = Scene(..scene, to_unit: rest)
      case scene.unit_gone {
        True -> scene
        False -> unit_takes(scene:, revision:, change:, before:)
      }
    }
    [_, ..] -> panic as "the character sends the unit only copies here"
  }
}

fn unit_takes(
  scene scene: Scene,
  revision revision: Int,
  change change: copy.Change,
  before before: List(Frame),
) -> Scene {
  case copies.take(copies: scene.unit, revision:, change:) {
    Stale(held:) ->
      panic as {
        "a copy at "
        <> int.to_string(revision)
        <> " was stale against "
        <> int.to_string(held)
      }
    Applied(copies: unit, corrections:, ..) ->
      Scene(..scene, unit:)
      |> written(frames: before)
      |> written(
        frames: list.flat_map(corrections, fn(correction) {
          item_charge.trued(
            tables: character_tables.shared(),
            predicted: correction.predicted,
            held: correction.held,
            now_unix_ms: 0,
          )
        }),
      )
  }
}

/// Every message delivered and every ask answered as the store writes, until none is left.
fn drained(scene scene: Scene) -> Scene {
  case scene.ended, scene.asked, scene.to_character, scene.to_unit {
    Some(_), _, _, _ -> scene
    None, Some(_), _, _ -> drained(scene: answer(scene:, how: Writes))
    None, None, [_, ..], _ -> drained(scene: deliver_spend(scene:))
    None, None, [], [_, ..] -> drained(scene: deliver_copy(scene:))
    None, None, [], [] -> scene
  }
}

fn the_press(scene scene: Scene, guid guid: Int) -> Scene {
  let assert Ok(pressed) = press(scene:, guid:) as "the unit holds the item"
  pressed
}

fn count_of(client client: Dict(Int, Shown), guid guid: Int) -> Option(Shown) {
  option.from_result(dict.get(client, guid))
}

/// Whether the client, the unit, the character and the store hold the same items.
fn all_agree(scene scene: Scene) -> Bool {
  let held = fn(items: List(HeldItem)) {
    list.sort(items, fn(a, b) { int.compare(a.item_guid, b.item_guid) })
  }
  held(scene.unit.items) == held(scene.character.items)
  && held(scene.character.items) == held(scene.store)
  && scene.client == shown_of(items: scene.store)
}

/// The items the character holds with every spend of the unit it has not answered applied: the
/// one it asked the store for, then the ones still on their way.
fn with_pending_spends(scene scene: Scene) -> List(HeldItem) {
  let asked = case scene.asked {
    Some(#(_, character_ask.Spending(item:, ..))) -> [item.item_guid]
    Some(_) | None -> []
  }
  let queued =
    list.filter_map(scene.to_character, fn(message) {
      case message {
        character_message.Spend(item_guid:, ..) -> Ok(item_guid)
        _ -> Error(Nil)
      }
    })
  list.fold(list.append(asked, queued), scene.character.items, fn(items, guid) {
    case list.find(items, fn(item) { item.item_guid == guid }) {
      Error(Nil) -> items
      Ok(item) -> {
        let #(stack_limit, max_charges) = limits(scene:, item:)
        item_charge.spent(
          items:,
          item:,
          spend: item_charge.spend(item:, stack_limit:, max_charges:),
        ).0
      }
    }
  })
}

/// With no copy on its way, the unit's items and what the client shows are the character's with
/// every unanswered spend applied: no copy that crossed a press gave a charge back, even for the
/// moment between that copy and the spend's answer.
fn shows_every_spend_not_yet_answered(scene scene: Scene) -> Bool {
  case scene.to_unit, scene.unit_gone {
    [_, ..], _ | _, True -> True
    [], False -> {
      let expected = with_pending_spends(scene:)
      let held = fn(items: List(HeldItem)) {
        list.sort(items, fn(a, b) { int.compare(a.item_guid, b.item_guid) })
      }
      held(scene.unit.items) == held(expected)
      && scene.client == shown_of(items: expected)
    }
  }
}

// ---- 1. the rows ----

/// What a row expects once its steps ran and the scene was drained.
type Row {
  Row(
    why: String,
    items: List(HeldItem),
    steps: fn(Scene) -> Scene,
    /// What the client shows of the item `guid` at the end, `None` when it shows none.
    client: Option(Shown),
    /// What the store holds of it.
    store: Option(HeldItem),
    guid: Int,
  )
}

pub fn the_optimistic_item_spend_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- support_items.with_charged_rows
  let at_the_end = fn(scene: Scene) { drained(scene:) }
  let rows = [
    Row(
      why: "a stack of 5 used once: the press shows 4 by 0x17f at the press, the store saves 4, the copy that names the ref agrees: no true frame follows",
      items: [support_items.stack(count: 5)],
      steps: fn(scene) { the_press(scene:, guid: stack_guid) |> at_the_end },
      client: Some(Shown(count: 4, charges: 1)),
      store: Some(support_items.stack(count: 4)),
      guid: stack_guid,
    ),
    Row(
      why: "a store that refuses the write: the cast stood, the client was told 4, and the true copy makes the unit write the item's true frame (5) after its predicted one",
      items: [support_items.stack(count: 5)],
      steps: fn(scene) {
        let scene = the_press(scene:, guid: stack_guid) |> deliver_spend
        answer(scene:, how: Refuses) |> drained
      },
      client: Some(Shown(count: 5, charges: 1)),
      store: Some(support_items.stack(count: 5)),
      guid: stack_guid,
    ),
    Row(
      why: "the last charge, refused: the client was told 0x148 at the press, the true frame adds the item again (0x111) with its charge",
      items: [support_items.single(charges: 1)],
      steps: fn(scene) {
        let scene = the_press(scene:, guid: single_guid) |> deliver_spend
        answer(scene:, how: Refuses) |> drained
      },
      client: Some(Shown(count: 1, charges: 1)),
      store: Some(support_items.single(charges: 1)),
      guid: single_guid,
    ),
    Row(
      why: "an item that expired within one copy delivery of the press (the host cannot reach this until the processes split): the character holds none, writes nothing, the client ends with none and is told the removal once",
      items: [support_items.stack(count: 5)],
      steps: fn(scene) {
        let scene = the_press(scene:, guid: stack_guid)
        expire(scene:, guid: stack_guid) |> at_the_end
      },
      client: None,
      store: None,
      guid: stack_guid,
    ),
    Row(
      why: "a reward of 3 crosses the press of a stack of 5 and its spend (shape review B1, the host cannot reach this until the processes split): the copy of 8 is shown by the reward's own 0x17f, the spend applied again gives 7, which the true frame shows; the spend's copy then agrees. The client ends with 7",
      items: [support_items.stack(count: 5)],
      steps: fn(scene) {
        let scene = the_press(scene:, guid: stack_guid)
        // The reward reaches the character first (it holds 8), then the unit's Spend.
        let scene = reward(scene:, count: 3) |> deliver_copy
        assert count_of(client: scene.client, guid: stack_guid)
          == Some(Shown(count: 7, charges: 1))
          as "between the reward's copy and the spend's answer the client already shows 7, not 8: the unit applied its unconfirmed spend again over the copy"
        at_the_end(scene)
      },
      client: Some(Shown(count: 7, charges: 1)),
      store: Some(support_items.stack(count: 7)),
      guid: stack_guid,
    ),
    Row(
      why: "two presses of a stack of 5 before the first answers, the first refused (the host cannot reach this until the processes split): the second is applied on the true count 5, so the client ends with 4 and the store with 4",
      items: [support_items.stack(count: 5)],
      steps: fn(scene) {
        let scene =
          the_press(scene:, guid: stack_guid) |> the_press(guid: stack_guid)
        let scene = deliver_spend(scene:) |> answer(how: Refuses)
        drained(scene:)
      },
      client: Some(Shown(count: 4, charges: 1)),
      store: Some(support_items.stack(count: 4)),
      guid: stack_guid,
    ),
    Row(
      why: "a unit that died before the answer (the copy goes to a gone address): the character already has the spend and the store keeps it spent",
      items: [support_items.stack(count: 5)],
      steps: fn(scene) {
        let scene = the_press(scene:, guid: stack_guid)
        Scene(..scene, unit_gone: True) |> at_the_end
      },
      client: Some(Shown(count: 4, charges: 1)),
      store: Some(support_items.stack(count: 4)),
      guid: stack_guid,
    ),
  ]
  list.each(rows, fn(row) {
    let end = row.steps(scene(tables:, items: row.items))
    assert end.ended == None as row.why
    assert count_of(client: end.client, guid: row.guid) == row.client as row.why
    assert list.find(end.store, fn(held) { held.item_guid == row.guid })
      |> option.from_result
      == row.store
      as row.why
  })
  // Rows that read more than the end.
  let single_last = scene(tables:, items: [support_items.single(charges: 1)])
  let pressed = the_press(scene: single_last, guid: single_guid)
  assert press(scene: pressed, guid: single_guid) == Error(Nil)
    as "a second press of the last charge before the write answers is refused at the press: the unit's own items no longer hold it (the host cannot reach this until the processes split)"
  let stack_scene = scene(tables:, items: [support_items.stack(count: 5)])
  let predicted = the_press(scene: stack_scene, guid: stack_guid)
  assert predicted.written == [0x017F]
    && predicted.to_character
    == [
      character_message.Spend(
        from: stack_scene.address,
        ref: 1,
        item_guid: stack_guid,
        facts: facts_support.none(),
        gives: item_gives.nothing,
      ),
    ]
    as "the press writes the inventory frame (0x17f, the stack lowered) and tells the character the spend numbered 1"
  let #(refused, logged) = {
    let scene =
      the_press(scene: stack_scene, guid: stack_guid)
      |> deliver_spend
      |> answer(how: Refuses)
      |> drained
    #(scene, scene.logs)
  }
  assert list.any(logged, fn(line) { line.0 == LogWarning })
    && refused.written == [0x017F, 0x017F, 0x00CA]
    as "a refused write is logged and the unit's true frame (0x17f and 0xca, absolute) follows its predicted one"
  let errors =
    the_press(scene: stack_scene, guid: stack_guid)
    |> deliver_spend
    |> answer(how: Unavailable)
  assert errors.ended != None
    && errors.to_unit == []
    && errors.store == stack_scene.store
    as "a store that cannot answer ends the connection (reason 8) with the charge unspent and no copy"
  let gone =
    expire(
      scene: the_press(scene: stack_scene, guid: stack_guid),
      guid: stack_guid,
    )
    |> drained
  assert gone.written == [0x017F, 0x0148]
    as "the item that expired meets no second 0x148: the unit wrote the predicted frame and the expiry's removal once"
  let constraint =
    the_press(scene: stack_scene, guid: stack_guid)
    |> deliver_spend
  let assert Some(#(_, kind)) = constraint.asked
  let assert character_ask.Spending(ref: 1, ..) = kind
  Nil
}

// ---- 2. the property ----

/// One step of the property's scene.
type Step {
  Press(guid: Int)
  Deliver
  Answers(how: Int)
  Reward(count: Int)
  Expires(guid: Int)
  Copies
}

fn a_step() -> qcheck.Generator(Step) {
  qcheck.from_generators(qcheck.return(Deliver), [
    qcheck.map(qcheck.bounded_int(from: 0, to: 1), fn(i) {
      Press(guid: single_guid + i)
    }),
    qcheck.return(Copies),
    qcheck.map(qcheck.bounded_int(from: 0, to: 1), fn(how) { Answers(how:) }),
    qcheck.map(qcheck.bounded_int(from: 1, to: 3), fn(count) { Reward(count:) }),
    qcheck.map(qcheck.bounded_int(from: 0, to: 1), fn(i) {
      Expires(guid: single_guid + i)
    }),
  ])
}

fn ran(scene scene: Scene, step step: Step) -> Scene {
  case step {
    Press(guid:) ->
      case press(scene:, guid:) {
        Ok(pressed) -> pressed
        Error(Nil) -> scene
      }
    Deliver -> deliver_spend(scene:)
    Answers(how: 0) -> answer(scene:, how: Writes)
    Answers(how: _) -> answer(scene:, how: Refuses)
    Reward(count:) -> reward(scene:, count:)
    Expires(guid:) -> expire(scene:, guid:)
    Copies -> deliver_copy(scene:)
  }
}

pub fn the_units_items_equal_the_characters_after_every_spend_and_copy_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- support_items.with_charged_rows
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    qcheck.list_from(a_step()),
    fn(steps) {
      let end =
        list.fold(
          steps,
          scene(tables:, items: [
            support_items.single(charges: 3),
            support_items.stack(count: 5),
          ]),
          fn(scene, step) {
            let scene = ran(scene:, step:)
            assert shows_every_spend_not_yet_answered(scene:)
            scene
          },
        )
        |> drained
      // Every spend and copy answered: what the client shows, the unit's items, the
      // character's and the store's are the same, whatever order the copies crossed the presses
      // in and whichever writes the store refused.
      assert all_agree(scene: end)
      assert end.unit.unconfirmed == []
    },
  )
}

// ---- 3. an unlock item ----

const unlock_guid = 4_000_003

/// The one copy of Item2 41263, which opens action set 1.
fn unlock_item() -> HeldItem {
  support_items.held(
    guid: unlock_guid,
    item2: 41_263,
    location: 1,
    bag_index: 2,
    count: 1,
    charges: 1,
  )
}

/// The press of the unlock item, whose `Spend` carries set 1 as the cast's press does.
fn the_unlock_press(scene scene: Scene) -> Scene {
  let pressed = the_press(scene:, guid: unlock_guid)
  Scene(
    ..pressed,
    to_character: list.map(pressed.to_character, fn(message) {
      case message {
        character_message.Spend(..) ->
          character_message.Spend(
            ..message,
            gives: item_gives.ItemGives(..item_gives.nothing, action_sets: [1]),
          )
        _ -> message
      }
    }),
  )
}

/// The `BarsChanged` copies on their way to the unit, as the sets the bars hold open and the
/// frames before them.
fn bar_copies(scene scene: Scene) -> List(#(List(Int), List(Frame))) {
  list.filter_map(scene.to_unit, fn(message) {
    case message {
      unit_message.Copy(change: BarsChanged(bars:), before:, ..) ->
        Ok(#(bars.open_sets, before))
      _ -> Error(Nil)
    }
  })
}

fn asked_to_open(scene scene: Scene) -> List(Int) {
  let assert Some(#(store.Items(DeleteItem(gives:, ..)), _)) = scene.asked
    as "the last charge asks the store to delete the item"
  gives.action_sets
}

pub fn an_unlock_spend_opens_the_set_once_the_store_answers_test() -> Nil {
  use <- owned_test.run(60_000)
  let start = scene(tables: fixture_tables.shared(), items: [unlock_item()])
  let asked = the_unlock_press(scene: start) |> deliver_spend
  assert asked_to_open(scene: asked) == [1]
    as "one store request spends the item and opens the set"
  assert bar_copies(scene: asked) == []
    && limited_action_set.open_sets(saved: asked.character.action_sets) == [0]
    as "nothing opens before the store answers"
  let answered = answer(scene: asked, how: Writes)
  assert limited_action_set.open_sets(saved: answered.character.action_sets)
    == [0, 1]
  let assert [#(open_sets, [frame])] = bar_copies(scene: answered)
    as "one copy of the bars, after one frame"
  assert open_sets == [0, 1] as "the copy tells the unit both sets are open"
  assert frame.message_id == action_set.message_id
  let assert Ok(sent) = action_set.decode(frame.body) as "the 0x19d decodes"
  assert #(sent.action_set_index, sent.unlocked, sent.result) == #(1, 1, 1)
    as "opcode.0x19d.set_value: set 1, unlocked, ok"
  let ended = drained(scene: answered)
  assert ended.unit.bars.open_sets == [0, 1]
  assert ended.written == [0x0148, action_set.message_id]
    as "the item's removal at the press, then the opened set"
  assert ended.store == [] && all_agree(scene: ended)
}

pub fn a_refused_unlock_spend_opens_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let start = scene(tables: fixture_tables.shared(), items: [unlock_item()])
  let asked = the_unlock_press(scene: start) |> deliver_spend
  assert asked_to_open(scene: asked) == [1]
    as "the request the store refuses is the one that would open the set"
  let answered = answer(scene: asked, how: Refuses)
  assert limited_action_set.open_sets(saved: answered.character.action_sets)
    == [0]
    && bar_copies(scene: answered) == []
    as "a refused write opens nothing"
  let ended = drained(scene: answered)
  assert !list.contains(ended.written, action_set.message_id) as "no 0x19d"
  assert ended.store == [unlock_item()] && all_agree(scene: ended)
    as "the item is kept, and the client shows it again"
}
