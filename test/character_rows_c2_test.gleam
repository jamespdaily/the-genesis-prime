//// Rows of the decisions that tests of the combined connection rule in
//// `game_connection_inventory_test` and `game_connection_departures_test` made, each at the
//// rule that decides it: the character's rule and the world entry's. Expected values come from
//// these places.
//// - `opcode.0x182`, `opcode.0x569`, `opcode.0x56a`: the client moves one item at a time; the
////   answer to a saved move is 0x569, and an equip the store does not save is the client's
////   code 5 (DbFailure) in 0x56A with no 0x567.
//// - Item2 bindFlags 16 (bind on equip): the incoming item of an equip sets bit 0 of its flags.
//// - A store that gives no answer leaves the outcome of a move unknown: the connection ends
////   with an error line and writes nothing (`inventory.answered`'s failure row).
//// - The Engineer's (class 2) worn Novice set, `world_entry_support.novice_items`: the chest
////   piece is worn in slot 0.
//// - `opcode.0x637`: the client moves its old unit until the join's 0xAD reaches it, so the
////   unit drops a move until the stay's first 0xF2 (`readiness.InWorldLoading`).
//// - `opcode.0x805.fields`, Quest2 10528: the yes of a terminal's window ends its cast; the
////   terminal lands the player while the quest is open, Achieved or Completed
////   (Prerequisite 41793: type 43, type 6 values 2 and 3).
//// - A join the map refuses is not entered (`map_message.NotJoined`), and the character
////   select refuses the play (`world_entry.NotInTheWorld`).

import cast_support
import character_intent_support
import character_rule_driver_support as driver
import character_tables
import facts_support
import game_client
import game_connection_support
import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/character.{type State, State}
import genesis_prime/game/character_ask
import genesis_prime/game/character_rule.{
  type Out, type Rules, Ask, Ends, ToLink, ToUnit,
}
import genesis_prime/game/connection/casting
import genesis_prime/game/connection/movement as connection_movement
import genesis_prime/game/connection/objective as connection_objective
import genesis_prime/game/copies
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/movement
import genesis_prime/game/objective
import genesis_prime/game/shown
import genesis_prime/game/start_place
import genesis_prime/game/target_group
import genesis_prime/game/vendor_sale
import genesis_prime/game/world_entry
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/message/item_action_failed.{ItemActionFailed}
import genesis_prime/message/item_move
import genesis_prime/message/item_place
import genesis_prime/message/player_movement.{PlayerMovement}
import genesis_prime/shared/copy.{GearKind, ItemsKind, Quests}
import genesis_prime/shared/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature_path
import genesis_prime/shared/departures
import genesis_prime/shared/gear
import genesis_prime/shared/objective_event
import genesis_prime/step.{ConnectionId, LogError}
import genesis_prime/store.{AccountId, ForItems, ItemMove, ItemWords, MoveItems}
import genesis_prime/table/id.{Creature2Id}
import genesis_prime/table/loader/store as table_store
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/readiness.{
  ClientLoading, ClientReady, InWorldLoading, Placed,
}
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/spawn_id.{SpawnId}
import genesis_prime/world_map/unit_address
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import item_flags_support
import owned_test
import place_support
import quest_support
import spawn_support
import tutorial_support
import unit_take_support
import world_entry_support
import worn_item_support

const engineer = 2

/// The Engineer of level 1 entered on these tables: its character, the rules and the unit's
/// address.
fn an_engineer_on(
  tables tables: table_store.Tables,
) -> #(State, Rules, unit_address.UnitAddress) {
  let character =
    world_entry_support.character(class: engineer, faction: 166, level: 1)
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [],
      now: world_entry_support.now(),
    )
  #(
    played,
    world_entry_support.character_rules(character: played, tables:),
    unit.address,
  )
}

/// The client's 0x182 of the item at `from` to `to`, as the unit forwards it.
fn moving(
  seq seq: Int,
  from from: item_place.ItemPlace,
  to to: item_place.ItemPlace,
) -> character_message.Message {
  character_message.Forwarded(
    seq:,
    intent: intent_character.Inventory(
      asked: character_intent_support.inventory(
        message_id: item_move.message_id,
        body: game_connection_support.item_move_body(from:, to:),
      ),
    ),
    facts: facts_support.none(),
  )
}

fn saved() -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: ForItems(answer: store.ItemsSaved)),
  )
}

/// The frames the link is given in the outs, the settled intent's included.
fn link_frames(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      _ -> []
    }
  })
}

fn copies_of(outs outs: List(Out)) -> List(copy.Change) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change:, ..)) -> Ok(change)
      _ -> Error(Nil)
    }
  })
}

fn applied(
  unit unit: unit_address.UnitAddress,
  kind kind: copy.Kind,
) -> character_message.Message {
  character_message.Applied(from: unit, kind:, revision: 1)
}

const chest_slot = item_place.ItemPlace(location: 0, bag_index: 0)

const bag_slot = item_place.ItemPlace(location: 1, bag_index: 0)

// ---- inventory_rows_1: the character's rule on a move of a worn item ----

/// A move whose store gives no answer leaves its outcome unknown: the character ends the
/// connection with an error line, writes and sends nothing, and holds the items as they were,
/// so the next entry builds from the saved ones (`inventory.answered`'s failure row; the place
/// is saved and 0x036A reason 8 sent by the host that carries `Ends` out). An unequip saved
/// sends the items and then the gear, and an equip back restores the entry gear.
pub fn inventory_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(entry, rules, unit) = an_engineer_on(tables:)
  let assert [chest, ..] =
    list.filter(entry.items, fn(item) {
      item.location == 0 && item.bag_index == 0
    })
    as "the Novice set's chest piece is worn in slot 0"
  let #(asked, outs) =
    driver.steps(state: entry, rules:, messages: [
      moving(seq: 1, from: chest_slot, to: bag_slot),
    ])
  let assert [Ask(request: store.Items(MoveItems(moves:, ..)), ..)] = outs
    as "the accepted unequip asks the store"
  assert moves
    == [
      ItemMove(
        item_guid: chest.item_guid,
        from: store.ItemPlace(location: 0, bag_index: 0),
        to: store.ItemPlace(location: 1, bag_index: 0),
        flags_set: 0,
      ),
    ]
  list.each(
    [
      #(
        "the store is unavailable",
        character_ask.Answered(answer: store.Unavailable),
        "the store is unavailable",
      ),
      #(
        "the store is not running",
        character_ask.NotRunning,
        "the store was not running",
      ),
      #(
        "no answer in time",
        character_ask.NoAnswerInTime,
        "the store gave no answer in time",
      ),
      #(
        "the store ended before it answered",
        character_ask.EndedBeforeAnswer,
        "the store ended before it answered",
      ),
    ],
    fn(row) {
      let #(name, outcome, why) = row
      let #(ended, outs) =
        driver.steps(state: asked, rules:, messages: [
          character_message.Answered(outcome:),
        ])
      assert outs
        == [Ends(level: LogError, text: "the item was not moved: " <> why)]
        as { name <> ": an error line and the end, nothing written or copied" }
      assert ended.items == entry.items && ended.gear == entry.gear
        as { name <> ": the items and the gear stay as the store holds them" }
    },
  )
  let #(unequipped, outs) =
    driver.steps(state: asked, rules:, messages: [saved()])
  assert cast_support.ids(frames: link_frames(outs)) == []
    as "the 0x569 rides in the items copy"
  assert list.map(copies_of(outs), copy.kind_of) == [ItemsKind, GearKind]
  assert unequipped.gear != entry.gear
    as "the chest's properties are no longer the gear's"
  let #(settled, _) =
    driver.steps(state: unequipped, rules:, messages: [
      applied(unit:, kind: ItemsKind),
      applied(unit:, kind: GearKind),
    ])
  let #(_, outs) =
    driver.steps(state: settled, rules:, messages: [
      moving(seq: 2, from: bag_slot, to: chest_slot),
      saved(),
    ])
  let assert [_, copy.GearChanged(gear: geared)] = copies_of(outs)
    as "the equip back is saved: the items, then the gear"
  assert geared == entry.gear
    as "the gear after the chest is worn again is the gear the entry built from the same items"
}

/// An equip the store does not save binds nothing: `ItemsNotSaved` and `SaveRefused` are the
/// 0x56A with the client's code 5 and no 0x567, and the same equip asks the same bits again
/// (`inventory.answered`).
pub fn inventory_rows_1_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- item_flags_support.with_bind_flags(
    item2_id: item_flags_support.chest(),
    bind_flags: item_flags_support.bind_on_equip,
    flags: None,
  )
  let #(entry, rules, unit) = an_engineer_on(tables:)
  let assert [chest, ..] =
    list.filter(entry.items, fn(item) {
      item.location == 0 && item.bag_index == 0
    })
    as "the chest piece is worn in slot 0"
  let #(unequipped, _) =
    driver.steps(state: entry, rules:, messages: [
      moving(seq: 1, from: chest_slot, to: bag_slot),
      saved(),
      applied(unit:, kind: ItemsKind),
      applied(unit:, kind: GearKind),
    ])
  let #(asked, outs) =
    driver.steps(state: unequipped, rules:, messages: [
      moving(seq: 2, from: bag_slot, to: chest_slot),
    ])
  let assert [Ask(request: first, ..)] = outs as "the equip asks the store"
  assert first
    == store.Items(
      MoveItems(
        account_id: AccountId(7),
        character_id: store.character_id(42),
        session_epoch: asked.saves.session_epoch,
        moves: [
          ItemMove(
            item_guid: chest.item_guid,
            from: store.ItemPlace(location: 1, bag_index: 0),
            to: store.ItemPlace(location: 0, bag_index: 0),
            flags_set: 1,
          ),
        ],
      ),
    )
    as "the incoming item binds (bit 0)"
  list.each(
    [store.ItemsNotSaved, store.SaveRefused(constraint: "a_check")],
    fn(answer) {
      let #(refused, outs) =
        driver.steps(state: asked, rules:, messages: [
          character_message.Answered(
            outcome: character_ask.Answered(answer: ForItems(answer:)),
          ),
        ])
      assert cast_support.ids(frames: link_frames(outs)) == [0x056A]
        as "opcode.0x56a only: no 0x569, 0x568 or 0x567"
      let assert [failure] = link_frames(outs)
      assert item_action_failed.decode(failure.body)
        == Ok(ItemActionFailed(unread_1: chest.item_guid, code: 5))
        as "the client's code 5, DbFailure, for the item moved"
      assert copies_of(outs) == [] as "nothing is copied to the unit"
      assert refused.items == unequipped.items as "the item is as it was held"
      let #(_, again) =
        driver.steps(state: refused, rules:, messages: [
          moving(seq: 3, from: bag_slot, to: chest_slot),
        ])
      let assert [Ask(request: repeated, ..)] = again
      assert repeated == first as "the same equip asks the same bits"
    },
  )
}

// ---- inventory_rows_2: a sale of a worn item ----

/// Item2 61522, an ArmorGadget worn in slot 11, whose equip spell 83570 the unit starts and ends
/// by the gear it is given: a sale of the worn gadget sends the items and then the gear without
/// it, as an unequip does, so the unit ends the equip spell as for an unequip.
pub fn inventory_rows_2_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(entry, rules, _) = an_engineer_on(tables:)
  let gadget =
    worn_item_support.held(
      item2_id: 61_522,
      item_guid: 60,
      location: 0,
      bag_index: 11,
    )
  let items = list.append(entry.items, [gadget])
  let words =
    ItemWords(
      random_stats: 0,
      charges: 0,
      item_flags: 0,
      expires_at_unix_ms: None,
    )
  let selling =
    character_ask.Selling(
      sale: vendor_sale.Sale(
        unit_id: 7,
        first: vendor_sale.SoldItem(
          item_guid: 60,
          item2_id: gadget.item2_id,
          location: 0,
          held_count: 1,
          sold_count: 1,
          paid: 12,
        ),
        rest: [],
        currency_type_id: 1,
        held: 100,
        after: 112,
      ),
      facts: facts_support.none(),
      seq: 5,
    )
  let wearing =
    State(
      ..entry,
      items:,
      gear: gear.of_items(tables:, items:, level: 1),
      asking: Some(selling),
    )
  let #(sold, outs) =
    driver.steps(state: wearing, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: ForItems(
            answer: store.Sold(amount: 112, words: [
              store.SoldWord(item_guid: 60, words:),
            ]),
          ),
        ),
      ),
    ])
  assert list.map(copies_of(outs), copy.kind_of) == [ItemsKind, GearKind]
    as "the items, then the gear: the unit ends the equip spell by the gear, as it does for an unequip"
  let assert [_, copy.GearChanged(gear: geared)] = copies_of(outs)
  assert geared == gear.of_items(tables:, items: entry.items, level: 1)
    as "the gear is what the items left give: no gadget"
  assert sold.items == entry.items
    as "the character holds the items without the gadget"
}

// ---- departures_rows_1: the map refuses the landing's join ----

/// A join the map refuses at the landing is not entered: the world entry gives the warning
/// that names the character and the missing Novice set, and the character is not in the world
/// (`world_entry.NotInTheWorld`); the host then writes 0x0594 and lists the characters again
/// (`game_connection_select_test`).
pub fn departures_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 1)
  let #(_, played, entered) =
    world_entry_support.entry_played(tables:, character:)
  let landing =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.16015625,
      y: -665.9780883789062,
      z: -5165.10009765625,
    )
  let assert Ok(#(state, _)) =
    world_entry.rejoining(
      character: played,
      moving: movement.is_moving(state: entered.movement),
      place: landing,
      health: None,
      told: None,
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: world_entry_support.origin(),
    )
    as "the character entered once, so the tables hold its unit's rows"
  let assert Ok(world_entry.NotInTheWorld(character_id:, warning:)) =
    world_entry.joined(
      state:,
      answer: map_message.NotJoined(reason: map_message.NoLoadout(
        class_id: 1,
        faction_id: 166,
      )),
      realm_id: 1,
      next_whisper: 1,
      numbers: spawn_support.numbers,
      chain: tutorial_support.none(),
      arrival_objectives: set.new(),
      scripts: objective.no_rows(),
      held_objectives: set.new(),
      tables:,
      origin: world_entry_support.origin(),
      now: world_entry_support.now(),
    )
    as "a refused join is not entered"
  assert character_id == 42
  assert warning
    == "the map refused the join of character 42: no Novice set holds class 1 and faction 166"
}

// ---- departures_rows_3: the use that starts a terminal's move ----

/// A use of a departures terminal whose landing the player's log still opens keeps the landing
/// and starts the 0 ms timer of the move after telling the count; a log that does not open it
/// (the quest gone, the talk not done) or a creature that is no terminal tells the count and
/// starts nothing. The count itself is the character's (`objective.advance`), so an Achieved
/// or Completed quest, which counts nothing, still lands (`departures.landing`). The move after
/// the timer is `unit_rule_test`'s DeparturesTimer rows and `character_rule_test`'s map change.
pub fn departures_rows_3_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(_, entered) =
    world_entry_support.entry(
      tables:,
      character: world_entry_support.character(class: 1, faction: 166, level: 1),
    )
  let landing =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.16015625,
      y: -665.9780883789062,
      z: -5165.10009765625,
    )
  let holding = fn(rows) {
    unit_state.State(
      ..entered,
      copies: copies.Copies(
        ..entered.copies,
        quests: Quests(
          view: quest_support.view_of(rows:),
          held_buttons: set.new(),
        ),
      ),
    )
  }
  let bon_voyage = fn(state, done_mask, progress) {
    [
      quest_support.active(
        quest_id: 10_528,
        state:,
        placeholder: 0,
        tracked: False,
        done_mask:,
        progress:,
      ),
    ]
  }
  let used = fn(unit, creature_id) {
    let target =
      target_group.Unit(
        creature_id: Creature2Id(creature_id),
        faction_id: id.Faction2Id(0),
        unit_race_id: id.UnitRaceId(0),
      )
    let event =
      objective_event.Used(
        target:,
        checklist_index: 0,
        unit: quest_support.unit_ref(unit_id: 77),
        by_item: False,
      )
    let #(after, outs) =
      connection_objective.used(
        entered: unit,
        rules: world_entry_support.unit_rules(),
        now: world_entry_support.now(),
        target:,
        event:,
      )
    #(
      after.departing,
      list.filter_map(outs, fn(out) {
        case out {
          unit_out.StartTimer(timer:, after_ms:) -> Ok(#(timer, after_ms))
          _ -> Error(Nil)
        }
      }),
    )
  }
  let moves = [#(departures.timer, 0)]
  let rows = [
    #(
      "the travel open: the landing is kept and the move starts at once",
      used(holding(bon_voyage(1, 1, [1, 0, 0, 0, 0])), 73_606),
      #(Some(landing), moves),
    ),
    #(
      "the quest Achieved (a second yes): the landing too",
      used(holding(bon_voyage(2, 7, [1, 1, 1, 0, 0])), 73_606),
      #(Some(landing), moves),
    ),
    #(
      "the quest Completed and out of the active list: the landing too",
      used(holding([quest_support.completed(quest_id: 10_528, at: 7)]), 73_606),
      #(Some(landing), moves),
    ),
    #(
      "no Bon Voyage in the log: no landing and no move",
      used(holding([]), 73_606),
      #(None, []),
    ),
    #(
      "a creature that is no terminal: no landing and no move",
      used(holding(bon_voyage(1, 1, [1, 0, 0, 0, 0])), 73_463),
      #(None, []),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, #(kept, timers), #(expected_kept, expected_timers)) = row
    assert option.map(kept, fn(place) {
        #(start_place.world_id(place), start_place.x(place))
      })
      == option.map(expected_kept, fn(place) {
        #(start_place.world_id(place), start_place.x(place))
      })
      as name
    assert timers == expected_timers as { name <> ": the timers" }
  })
}

// ---- departures_rows_4: the moves of the ghost the client keeps until the landing's 0xAD ----

/// The client moves its old unit until the join's 0xAD reaches it (`opcode.0x637`): a 0x637 of
/// a player whose join came from inside the world is dropped until the stay's first 0xF2, and
/// so is one before the client took a placement; a player loading a play, or ready, is moved
/// (`readiness.InWorldLoading`'s doc).
pub fn departures_rows_4_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(_, entered) =
    world_entry_support.entry(
      tables:,
      character: world_entry_support.character(class: 1, faction: 166, level: 1),
    )
  let before = start_place.x(movement.place(entered.movement))
  let moved_x = fn(readiness) {
    let #(after, outs) =
      connection_movement.take(
        entered: unit_state.State(..entered, readiness:),
        rules: world_entry_support.unit_rules(),
        now: world_entry_support.now(),
        movement: intent_unit.PlayerMoved(
          moves: PlayerMovement(client_clock: 1000, commands: [
            game_client.position_command(x: before +. 3.0, y: 2.5, z: 500.0),
          ]),
        ),
      )
    #(start_place.x(movement.place(after.movement)) != before, outs == [])
  }
  let rows = [
    #(
      "the ghost of a join from inside the world is dropped, and tells nothing",
      moved_x(InWorldLoading),
      #(False, True),
    ),
    #(
      "a move before the client took a placement is dropped",
      moved_x(Placed(echo_value: 7, before: ClientReady)),
      #(False, True),
    ),
    #(
      "a player loading a play is moved",
      moved_x(ClientLoading),
      #(True, False),
    ),
    #("a ready player is moved", moved_x(ClientReady), #(True, False)),
  ]
  list.each(rows, fn(row) {
    let #(name, #(changed, silent), #(expected_changed, expected_silent)) = row
    assert changed == expected_changed as { name <> ": the place" }
    assert silent == expected_silent as { name <> ": the outs" }
  })
}

// ---- objective_rows_1: what a go counts of the creature it used ----

/// The creature of quest 3480's objective 4470 (type 12, Creature2 11070), shown as unit 40.
fn the_survivor(alive alive: Bool) -> shown.Shown {
  shown.ShownCreature(
    spawn_id: SpawnId(1),
    creature_id: Creature2Id(11_070),
    faction_id: 0,
    checklist_index: 0,
    path: creature_path.Standing(at: place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 5.0,
      y: 0.0,
      z: 0.0,
    )),
    life: 4,
    alive:,
    hit_radius: 3.0,
    attackable: Attackable(exile: True, dominion: True),
    hostile_to: Hostile(exile: False, dominion: False),
    in_combat: False,
    held: [],
    unit_states: [],
    face: None,
    faced_yaw: None,
    area_pickable: True,
  )
}

/// What the unit tells the character of the go of a cast that used unit 40, when the player's
/// picture holds `picture` and the press found the creature `alive_at_press`.
fn counted_at_the_go(
  picture picture: shown.Picture,
  alive_at_press alive_at_press: Bool,
) -> List(objective_event.Event) {
  let #(_, outs) =
    casting.cast_effects(
      entered: unit_state.State(..unit_take_support.entered(), shown: picture),
      rules: unit_take_support.the_rules(),
      now: world_entry_support.now(),
      effects: [
        cast_state.Activated(
          unit_id: 40,
          creature_id: 11_070,
          alive_at_press:,
          by_item: False,
          cast_id: Some(1),
        ),
      ],
    )
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.ToCharacter(character_message.Event(
        event: character_message.Counted(event:),
        ..,
      )) -> Ok(event)
      _ -> Error(Nil)
    }
  })
}

/// A use counts only for a creature the player still sees: the go is raised even when the
/// creature died or left the picture since the press, and then counts for no objective
/// (`SetUnitDeathState` 0x14045e740 cancels a cast whose target dies, and the use of a unit
/// the picture no longer holds has no target). A creature dead at the press, whose spell allows
/// the dead, counts at the go, as the client sends no 0x801 for it.
pub fn objective_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let alive = dict.from_list([#(40, the_survivor(alive: True))])
  let died = shown.with_alive(picture: alive, unit_id: 40, alive: False)
  let used = fn(events: List(objective_event.Event)) {
    list.map(events, fn(event) {
      let assert objective_event.Used(target:, by_item:, ..) = event
        as "a go's count is a use"
      #(target.creature_id, by_item)
    })
  }
  let rows = [
    #(
      "a creature the picture still shows alive is used",
      counted_at_the_go(picture: alive, alive_at_press: True),
      [#(Creature2Id(11_070), False)],
    ),
    #(
      "a creature that died since the press counts nothing",
      counted_at_the_go(picture: died, alive_at_press: True),
      [],
    ),
    #(
      "a creature that left the picture counts nothing",
      counted_at_the_go(picture: dict.new(), alive_at_press: True),
      [],
    ),
    #(
      "a creature dead at the press counts at the go",
      counted_at_the_go(picture: died, alive_at_press: False),
      [#(Creature2Id(11_070), False)],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, events, expected) = row
    assert used(events) == expected as name
  })
}
