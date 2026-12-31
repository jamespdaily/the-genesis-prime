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

import bots/game_client
import character/item/item_flags_support
import character/quest/quest_turn_in_support
import character/quest/tutorial_support
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ask, Ends, ToLink, ToUnit,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/character/world_entry
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_action_failed.{ItemActionFailed}
import genesis_prime/data/message/item_delete
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_place
import genesis_prime/data/message/item_split.{ItemSplit}
import genesis_prime/data/message/player_health
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_log as quest_message
import genesis_prime/data/message/quest_objective_progress.{
  QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state.{QuestState}
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/message/unit_item_visuals_changed
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed
import genesis_prime/data/message/unit_stat_shield
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId, LogError, TimerId}
import genesis_prime/platform/store/store.{
  AccountId, ForItems, ItemMove, MoveItems,
}
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/spell/activate
import genesis_prime/shared/unit/copy.{GearKind, ItemsKind, Quests, QuestsKind}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/copies
import genesis_prime/unit/player/copy as connection_copy
import genesis_prime/unit/player/objective as connection_objective
import genesis_prime/unit/readiness.{
  ClientLoading, ClientReady, InWorldLoading, Placed,
}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/casting
import genesis_prime/unit/start.{UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import genesis_prime/unit/tell as unit_tell
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import map/map_support
import root/unit_take_support
import shared/creature/spawn_support
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support
import support/kill_credit_support
import support/place_support
import support/planted_table
import support/player_state_support
import support/quest_support
import support/shown_creature_support
import support/unit_support
import support/vendor_support
import support/worn_item_support
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support

const engineer = 2

/// The Engineer of level 1 entered on these tables: its character, the rules and the unit's
/// address.
fn an_engineer_on(
  tables tables: table_store.Tables,
) -> #(State, Rules, unit_address.UnitAddress) {
  let #(played, rules, unit) = an_engineer_with_unit_on(tables:)
  #(played, rules, unit.address)
}

/// `an_engineer_on` with the unit the entry made.
fn an_engineer_with_unit_on(
  tables tables: table_store.Tables,
) -> #(State, Rules, unit_state.State) {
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
    unit,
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
        durability_lost: 0,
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
            durability_lost: 0,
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
              store.SoldWord(item_guid: 60, words: store.plain_words),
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
      given_entitlements: world_entry_support.given_entitlements(),
      origin: world_entry_support.origin(),
      now: world_entry_support.now(),
    )
    as "a refused join is not entered"
  assert character_id == 42
  assert warning
    == "the map refused the join of character 42: no Novice set holds class 1 and faction 166"
}

// ---- inventory_rows_3: what the unit writes of a gear copy ----

/// The copies in the outs applied to the unit in order, as the unit takes them once its
/// standing spells stand: what the unit writes and tells for them, and the standing spells it
/// starts and ends after them.
fn unit_takes(
  unit unit: unit_state.State,
  outs outs: List(Out),
) -> List(unit_out.Out) {
  // The unit's standing spells (the innate's passive) were started when it began.
  let #(standing, _) =
    casting.standing_changed(
      entered: unit,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  let #(_, made) =
    list.fold(outs, #(standing, []), fn(taken, out) {
      let #(unit, made) = taken
      case out {
        ToUnit(unit_message.Copy(revision:, change:, before:, ..)) -> {
          let assert Ok(connection_copy.Copied(state:, outs:, standing:)) =
            connection_copy.applied(
              entered: unit,
              unit_settings: world_entry_support.unit_settings(),
              now: world_entry_support.now(),
              revision:,
              change:,
              before:,
            )
            as "the unit takes the copy"
          let #(state, followed) = case standing {
            True ->
              casting.standing_changed(
                entered: state,
                unit_settings: world_entry_support.unit_settings(),
                now: world_entry_support.now(),
              )
            False -> #(state, [])
          }
          #(state, list.flatten([made, outs, followed]))
        }
        _ -> taken
      }
    })
  made
}

fn written(outs outs: List(unit_out.Out)) -> List(Frame) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.Write(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

fn decoded(
  frames frames: List(Frame),
  message_id message_id: Int,
  decode decode: fn(BitArray) -> Result(a, b),
) -> List(a) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == message_id {
      True -> result.replace_error(decode(frame.body), Nil)
      False -> Error(Nil)
    }
  })
}

/// A worn item of the Engineer's Novice set moved to the bag or deleted, taken by the
/// character and then its copies by the unit: the ids the unit writes for the gear (the
/// character's 0x569 and 0x148 go before them), the look, the properties, the health and the
/// shield it writes, and the news it tells the viewers.
pub fn inventory_rows_3_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(entry, rules, unit) = an_engineer_with_unit_on(tables:)
  let shield_slot = item_place.ItemPlace(location: 0, bag_index: 15)
  let boots_slot = item_place.ItemPlace(location: 0, bag_index: 4)
  let deleted = fn(place) {
    let assert Ok(body) = item_delete.encode(item_delete.ItemDelete(place:))
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.Inventory(
        asked: character_intent_support.inventory(
          message_id: item_delete.message_id,
          body:,
        ),
      ),
      facts: facts_support.none(),
    )
  }
  let after = fn(message) {
    let #(_, outs) =
      driver.steps(state: entry, rules:, messages: [message, saved()])
    unit_takes(unit:, outs:)
  }
  let ids = fn(frames: List(Frame)) {
    list.map(frames, fn(frame) { frame.message_id })
  }
  let looks = fn(frames) {
    list.map(
      decoded(
        frames:,
        message_id: 0x0933,
        decode: unit_item_visuals_changed.decode,
      ),
      fn(message) { message.item_visuals },
    )
  }
  let properties = fn(frames) {
    list.map(
      decoded(
        frames:,
        message_id: 0x093A,
        decode: unit_properties_changed.decode,
      ),
      fn(message) { message.properties },
    )
  }
  // The chest (worn slot 0) goes to the bag: the gear without it, the health cut to its maximum.
  let chest_told = after(moving(seq: 1, from: chest_slot, to: bag_slot))
  let chest_frames = written(outs: chest_told)
  assert ids(chest_frames) == [0x0569, 0x0933, 0x093A, 0x092F]
    as "record D: the move's own frame, then the look, the properties and the health the new maximum cuts"
  assert looks(chest_frames)
    == [[game_connection_support.look(slot: 1, display: 0)]]
    as "opcode.0x933.empty_display: the chest's slot 1 is emptied"
  assert properties(chest_frames)
    == [game_connection_support.without_the_chest()]
    as "opcode.0x93a: the three properties the chest gave, as worked out"
  assert list.map(
      decoded(
        frames: chest_frames,
        message_id: 0x092F,
        decode: player_health.decode,
      ),
      fn(message) { message.health },
    )
    == [586]
    as "a player at full health, 736, is cut to the new maximum 586"
  assert list.contains(
    chest_told,
    unit_tell.broadcast(
      entered: unit,
      news: unit_news.Health(health: 586, dead: False),
    ),
  )
    as "each viewer is told the capped health"
  assert list.contains(
    chest_told,
    unit_tell.broadcast(
      entered: unit,
      news: unit_news.LookChanged(item_visuals: [
        game_connection_support.look(slot: 1, display: 0),
      ]),
    ),
  )
    as "and the look"
  // The boots (worn slot 4) are deleted: the same gear frames, the boots' slot emptied.
  let boots_frames = written(outs: after(deleted(boots_slot)))
  assert ids(boots_frames) == [0x0148, 0x0933, 0x093A, 0x092F]
    as "record B: the delete's 0x148, then the look, the properties and the health, as a move of a worn item gives"
  assert looks(boots_frames)
    == [[game_connection_support.look(slot: 5, display: 0)]]
    as "opcode.0x933.empty_display: the boots' slot 5 is emptied"
  let assert [entries] = properties(boots_frames)
  assert list.filter(entries, fn(entry) { entry.property_id != 35 })
    == [
      game_connection_support.property(id: 7, number: 646.0),
      game_connection_support.property(id: 42, number: 212.5),
    ]
    as "the boots hold 0.75 of the five slot modifiers' 5.0: 90 of the 600 and 37.5 of the 250"
  // The shield (worn slot 15) goes to the bag: the shield's properties are the defaults.
  let shield_frames =
    written(outs: after(moving(seq: 1, from: shield_slot, to: bag_slot)))
  assert properties(shield_frames)
    == [
      [
        game_connection_support.property(id: 41, number: 0.0),
        game_connection_support.property(id: 175, number: 0.0),
        game_connection_support.property(id: 176, number: 0.25),
        game_connection_support.property(id: 178, number: 2500.0),
      ],
    ]
    as "UnitProperty2's defaultValue of ShieldCapacityMax 0, ShieldMitigationMax 0, ShieldRegenPct 0.25 and ShieldRebootTime 2500, where the shield's own 450, 0.625, 0.15 and 5125 were"
  assert list.map(
      decoded(
        frames: shield_frames,
        message_id: 0x0938,
        decode: unit_stat_changed.decode,
      ),
      fn(message) { message.change },
    )
    == [unit_stat_change.Shield(unit_stat_shield.UnitStatShield(value: 0))]
    as "opcode.0x938: the full shield of 450 is cut to the maximum 0, stat 20"
  // The shield put back is at 0 of its 450: the shield item's reboot time starts the clock.
  let #(unequipped, taken_off) =
    driver.steps(state: entry, rules:, messages: [
      moving(seq: 1, from: shield_slot, to: bag_slot),
      saved(),
    ])
  let #(settled, _) =
    driver.steps(state: unequipped, rules:, messages: [
      applied(unit: unit.address, kind: ItemsKind),
      applied(unit: unit.address, kind: GearKind),
    ])
  let #(_, put_back) =
    driver.steps(state: settled, rules:, messages: [
      moving(seq: 2, from: bag_slot, to: shield_slot),
      saved(),
    ])
  assert list.filter_map(
      unit_takes(unit:, outs: list.append(taken_off, put_back)),
      fn(out) {
        case out {
          unit_out.StartTimer(timer:, after_ms:) -> Ok(#(timer, after_ms))
          _ -> Error(Nil)
        }
      },
    )
    == [#(TimerId(9), 5125)]
    as "player_life's rule for a shield below its maximum (shield_rebooted): the shield worn again is at 0 of 450, so ShieldRebootTime 5125 of the shield item starts its clock"
}

// ---- inventory_rows_4: an equip at the character's level ----

/// An Engineer of `level` wearing the Novice set but its item of `worn_slot`, holding
/// `item2_id` in bag slot 0 (guid 9), and the rules for it.
fn an_engineer_holding(
  tables tables: table_store.Tables,
  level level: Int,
  item2_id item2_id: Int,
  worn_slot worn_slot: Int,
) -> #(State, Rules, unit_state.State) {
  let character =
    world_entry_support.character(class: engineer, faction: 166, level:)
  let worn =
    list.filter(world_entry_support.novice_items(character:), fn(item) {
      item.bag_index != worn_slot
    })
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: list.append(worn, [
        worn_item_support.held(
          item2_id:,
          item_guid: 9,
          location: 1,
          bag_index: 0,
        ),
      ]),
      quests: [],
      now: world_entry_support.now(),
    )
  #(
    played,
    world_entry_support.character_rules(character: played, tables:),
    unit,
  )
}

/// An equip is checked against the character's own level, and the gear it builds is at that
/// level, not at the item's power level. Item2 50770 (required level 3) is refused with the
/// client's code 42 (Item_LevelToLow) at level 2 and asked of the store at level 3. Item2
/// 27106, a level-scaled chest (flags bit 3, power level 1), worn by a level 5 player gives
/// its properties at 5: Base Health CreatureLevel row 5's 735.861 with the set's 450 and the
/// armor's 375, 1561; property 34 is 115.625; the Assault Rating 22.5 over the set's 194.0625
/// and the Armor 156.25 over its 187.5 (`scaled_fill.py 27106 5 5 0 0 0 0 0 0`: FillItemInfo
/// 0x1404445d0, then BuildItemProperties 0x14040c310 with the scaling words set to 5).
pub fn inventory_rows_4_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let to_the_chest = moving(seq: 1, from: bag_slot, to: chest_slot)
  let refused =
    list.map([2, 3], fn(level) {
      let #(entry, rules, _) =
        an_engineer_holding(tables:, level:, item2_id: 50_770, worn_slot: 0)
      let #(_, outs) =
        driver.steps(state: entry, rules:, messages: [to_the_chest])
      #(
        list.any(outs, fn(out) {
          case out {
            Ask(..) -> True
            _ -> False
          }
        }),
        list.filter_map(link_frames(outs), fn(frame) {
          item_action_failed.decode(frame.body)
          |> result.map(fn(failure) { failure.code })
          |> result.replace_error(Nil)
        }),
      )
    })
  assert refused == [#(False, [42]), #(True, [])]
    as "a level 3 chest at level 2 is refused with code 42 and asks nothing; at level 3 it asks the store"
  let #(entry, rules, unit) =
    an_engineer_holding(tables:, level: 5, item2_id: 27_106, worn_slot: 0)
  let #(_, outs) =
    driver.steps(state: entry, rules:, messages: [to_the_chest, saved()])
  let frames = written(outs: unit_takes(unit:, outs:))
  assert list.map(frames, fn(frame) { frame.message_id })
    == [0x0569, 0x0567, 0x0933, 0x093A]
    as "the move's frame, the binding (Item2 27106 binds on equip, bindFlags 16), the look with the chest shown, and the properties the chest gives"
  assert list.map(
      decoded(
        frames:,
        message_id: 0x093A,
        decode: unit_properties_changed.decode,
      ),
      fn(message) { message.properties },
    )
    == [
      [
        game_connection_support.property(id: 7, number: 1561.0),
        game_connection_support.property(id: 34, number: 115.625),
        game_connection_support.property(id: 35, number: 216.5625),
        game_connection_support.property(id: 42, number: 343.75),
      ],
    ]
    as "the chest's properties at level 5, over the worn Novice set without a chest"
}

// ---- inventory_rows_5: moves one after another, and a split's answer ----

/// Two worn items moved one after the other, the second asked once the first's copies are
/// settled: each save builds the gear from the items as they are then, so the first gear
/// lacks the chest only and the second lacks the boots too (the Base Health 736 less the
/// chest's 150 and the boots' 90, and the Armor 250 less their 62.5 and 37.5). A split's
/// answer sends the source's count and the new stack, and the next move names the new stack by
/// the guid the store made (`opcode.0x17d`, `opcode.0x111.guid`).
pub fn inventory_rows_5_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(entry, rules, unit) = an_engineer_with_unit_on(tables:)
  let boots_slot = item_place.ItemPlace(location: 0, bag_index: 4)
  let #(unequipped, first) =
    driver.steps(state: entry, rules:, messages: [
      moving(seq: 1, from: chest_slot, to: bag_slot),
      saved(),
    ])
  let #(settled, _) =
    driver.steps(state: unequipped, rules:, messages: [
      applied(unit: unit.address, kind: ItemsKind),
      applied(unit: unit.address, kind: GearKind),
    ])
  let #(_, second) =
    driver.steps(state: settled, rules:, messages: [
      moving(
        seq: 2,
        from: boots_slot,
        to: item_place.ItemPlace(location: 1, bag_index: 1),
      ),
      saved(),
    ])
  let properties = fn(outs) {
    list.map(
      decoded(
        frames: written(outs: unit_takes(unit:, outs:)),
        message_id: 0x093A,
        decode: unit_properties_changed.decode,
      ),
      fn(message) { message.properties },
    )
  }
  assert properties(first) == [game_connection_support.without_the_chest()]
    as "the chest's three entries: the boots are still worn when the first is saved"
  let assert [_, second_gear] = properties(list.append(first, second))
  assert list.filter(second_gear, fn(entry) { entry.property_id != 35 })
    == [
      game_connection_support.property(id: 7, number: 496.0),
      game_connection_support.property(id: 42, number: 150.0),
    ]
    as "the gear after both moves: the chest's 150 and the boots' 90 off the 600, and their 62.5 and 37.5 off the armor 250"
  // A split of a stack of 10 of Item2 1039 in bag slot 1, 3 of it to slot 2.
  let stack =
    vendor_support.in_bag(
      guid: 20,
      item2_id: fixture_tables.root(table: "Item2", id: 1039),
      index: 1,
      count: 10,
    )
  let #(held, _, _) = an_engineer_with_unit_on(tables:)
  let held = State(..held, items: list.append(held.items, [stack]))
  let split_to_2 = {
    let assert Ok(body) =
      item_split.encode(ItemSplit(
        item_guid: 20,
        to: item_place.ItemPlace(location: 1, bag_index: 2),
        count: 3,
      ))
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.Inventory(
        asked: character_intent_support.inventory(
          message_id: item_split.message_id,
          body:,
        ),
      ),
      facts: facts_support.none(),
    )
  }
  let #(splitting, asked) =
    driver.steps(state: held, rules:, messages: [split_to_2])
  let assert [
    Ask(request: store.Items(store.SplitItem(source:, count: 3, ..)), ..),
  ] = asked
    as "the accepted split is the store's ask"
  assert source == stack as "the stack as held"
  let #(split, answered) =
    driver.steps(state: splitting, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: ForItems(answer: store.ItemMade(item_guid: 77)),
        ),
      ),
    ])
  assert list.map(
      list.flat_map(answered, fn(out) {
        case out {
          ToUnit(unit_message.Copy(before:, ..)) -> before
          _ -> []
        }
      }),
      fn(frame) { frame.message_id },
    )
    == [0x017F, 0x0111]
    as "opcode.0x17f then opcode.0x111: the source's count and the new stack, with the store's guid, ahead of the unit's copy"
  let #(_, next) =
    driver.steps(state: split, rules:, messages: [
      moving(
        seq: 2,
        from: item_place.ItemPlace(location: 1, bag_index: 2),
        to: item_place.ItemPlace(location: 1, bag_index: 3),
      ),
    ])
  let assert [Ask(request: store.Items(MoveItems(moves: [move], ..)), ..)] =
    next
    as "the move of the new stack asks the store"
  assert move.item_guid == 77
    as "opcode.0x111.guid: the move finds the new stack at its slot, and names it by the guid the store made"
}

// ---- inventory_rows_6: the equip spell of a worn item ----

/// A worn item with an equip spell: an equip writes the move's frame and the gear's frames,
/// then starts the spell (0x7ff and its go 0x7f4, carrying the item's level, Item2.powerLevel),
/// then the modifiers' 0x93a frames when the spell holds any; an unequip ends the cast with
/// its 0x7fe after the gear's frames; an equip again starts a new cast.
pub fn inventory_rows_6_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let rows = [
    // #(reason, Item2, worn slot, equip spell, item level, the spell holds modifiers)
    #(
      "a spell with a Proc row only (the deflector's 82325)",
      worn_item_support.deflector,
      15,
      worn_item_support.deflector_spell,
      5,
      False,
    ),
    #(
      "a spell whose root holds UnitPropertyModifier rows (Item2 38020's 62538, a weapon with a look)",
      38_020,
      16,
      62_538,
      50,
      True,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, item2_id, worn_slot, spell4_id, item_level, holds_modifiers) =
      row
    let slot = item_place.ItemPlace(location: 0, bag_index: worn_slot)
    let #(entry, rules, unit) =
      an_engineer_holding(tables:, level: 1, item2_id:, worn_slot:)
    let #(equipped, on) =
      driver.steps(state: entry, rules:, messages: [
        moving(seq: 1, from: bag_slot, to: slot),
        saved(),
      ])
    let on_frames = written(outs: unit_takes(unit:, outs: on))
    let on_ids = list.map(on_frames, fn(frame) { frame.message_id })
    let started = list.take_while(on_ids, fn(id) { id != 0x07FF })
    assert list.take(started, 2) == [0x0569, 0x093A]
      || list.take(started, 3) == [0x0569, 0x0933, 0x093A]
      as {
        name
        <> ": the move's frame and the gear's frames come before the equip spell"
      }
    assert list.drop_while(on_ids, fn(id) { id != 0x07FF })
      |> list.drop(2)
      |> list.all(fn(id) { id == 0x093A })
      as { name <> ": after the 0x7ff and its go only the modifiers' 0x93a" }
    assert list.take(list.drop_while(on_ids, fn(id) { id != 0x07FF }), 2)
      == [0x07FF, 0x07F4]
      as { name <> ": the equip spell's 0x7ff, then its go" }
    assert game_connection_support.started_spells(frames: on_frames)
      == [spell4_id]
      as { name <> ": the equip spell is the one cast the equip starts" }
    assert game_connection_support.started_item_levels(frames: on_frames)
      == [#(spell4_id, item_level)]
      as {
        name
        <> ": opcode.0x7ff.caster_item_level: its 0x7ff tells the worn item's level, Item2.powerLevel"
      }
    let modifier_frames =
      list.drop(list.drop_while(on_ids, fn(id) { id != 0x07FF }), 2)
    assert { modifier_frames != [] } == holds_modifiers
      as {
        name <> ": a spell that holds modifiers writes 0x93a frames of its own"
      }
    // Unequipped: the copies settle first, then the item goes back to the bag.
    let #(settled, _) =
      driver.steps(state: equipped, rules:, messages: [
        applied(unit: unit.address, kind: ItemsKind),
        applied(unit: unit.address, kind: GearKind),
      ])
    let #(_, off) =
      driver.steps(state: settled, rules:, messages: [
        moving(seq: 2, from: slot, to: bag_slot),
        saved(),
      ])
    let off_ids =
      list.map(
        written(outs: unit_takes(unit:, outs: list.append(on, off))),
        fn(frame) { frame.message_id },
      )
    assert list.last(off_ids) == Ok(0x07FE)
      as {
        name
        <> ": an unequip ends the equip spell's cast with its 0x7fe, after the gear's frames"
      }
  })
}

// ---- inventory_rows_7: the standing spells a unit starts when it begins ----

/// The unit's begin starts its standing spells after the burst: the class's passive first
/// (`Class.spell4IdInnateAbilityPassive00`: the Engineer's is 45000; Classes 3, 4 and 7 hold
/// none), then the equip spell of each worn item (`ItemSpecial.spell4IdOnEquip`), once, with the
/// item's level (Item2 91747's powerLevel 5, `opcode.0x7ff.caster_item_level`), whether the
/// player enters alive or saved dead.
pub fn inventory_rows_7_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let rows = [
    // #(reason, class, the health the last save kept, the slot-0 passive)
    #("an Engineer saved alive", 2, None, Some(45_000)),
    #(
      "an Engineer saved dead: a standing spell starts at each join, alive or dead",
      2,
      Some(0),
      Some(45_000),
    ),
    #("a class 3 with no passive", 3, None, None),
    #("a class 4 with no passive", 4, None, None),
    #("a class 7 with no passive", 7, None, None),
  ]
  list.each(rows, fn(row) {
    let #(name, class_id, saved_health, passive) = row
    let character =
      world_entry_support.character(class: class_id, faction: 166, level: 1)
    let items =
      list.append(
        list.filter(world_entry_support.novice_items(character:), fn(item) {
          item.bag_index != 15
        }),
        [worn_item_support.deflector_at(location: 0, bag_index: 15)],
      )
    let world_entry_support.Played(
      character: played,
      start:,
      placement:,
      block:,
      ..,
    ) =
      world_entry_support.played_in(world_entry_support.answered_at(
        tables:,
        character:,
        items:,
        quests: [],
        now: world_entry_support.now(),
      ))
    let assert Ok(unit) =
      unit_entry.start(
        start: UnitStart(..start, saved_health:),
        placement:,
        unit_settings: world_entry_support.unit_settings(),
      )
      as "the tables hold the level's rows"
    let #(_, outs) =
      unit_take.take(
        state: unit,
        unit_settings: world_entry_support.unit_settings(),
        now: world_entry_support.now(),
        input: unit_input.FromCharacter(message: unit_message.Begin(
          from: played.address,
          block:,
          quests: played.sent_quests,
        )),
      )
    let frames = unit_out.frames(outs:)
    // The begin ends with the player's own sprint cast; the casts of the class and the items
    // come before it.
    let started =
      list.filter(
        game_connection_support.started_spells(frames:),
        fn(spell4_id) { spell4_id != game_connection_support.sprint_spell },
      )
    assert list.last(
        list.filter(
          game_connection_support.started_item_levels(frames:),
          fn(start) { start.0 != game_connection_support.sprint_spell },
        ),
      )
      == Ok(#(worn_item_support.deflector_spell, 5))
      as {
        name
        <> ": opcode.0x7ff.caster_item_level: the equip spell's 0x7ff tells the deflector's level"
      }
    case passive {
      Some(passive) -> {
        assert list.first(started) == Ok(passive)
          as {
            name <> ": the class's passive is the first cast the begin starts"
          }
        assert list.last(started) == Ok(worn_item_support.deflector_spell)
          as {
            name
            <> ": the equip spell of the worn item is started after the passive's"
          }
        assert list.count(started, fn(spell4_id) {
            spell4_id == worn_item_support.deflector_spell
          })
          == 1
          as { name <> ": and once" }
      }
      None -> {
        assert started == [worn_item_support.deflector_spell]
          as {
            name
            <> ": with no passive the worn item's spell is the begin's only cast"
          }
      }
    }
  })
}

// ---- objective_rows_2: what the character tells of a counted use ----

/// One use of a creature as unit `unit_id` (checklist index `checklist_index`) told to the
/// character: the state after it, and the 0x361 and 0x35c frames and the released units of its
/// step.
fn used_creature(
  state state: State,
  rules rules: Rules,
  from from: unit_address.UnitAddress,
  creature_id creature_id: Int,
  unit_id unit_id: Int,
  checklist_index checklist_index: Int,
) -> #(State, #(List(#(Int, BitArray)), List(Int))) {
  let target =
    target_group.Unit(
      creature_id: Creature2Id(creature_id),
      faction_id: id.Faction2Id(0),
      unit_race_id: id.UnitRaceId(0),
      set_id: 0,
    )
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Event(
        from:,
        facts: facts_support.none(),
        event: character_message.Counted(event: objective_event.Used(
          target:,
          checklist_index:,
          unit: quest_support.unit_ref(unit_id:),
          by_item: False,
        )),
      ),
    ])
  #(
    after,
    #(
      list.filter_map(link_frames(outs), fn(frame) {
        case frame.message_id == 0x0361 || frame.message_id == 0x035C {
          True -> Ok(#(frame.message_id, frame.body))
          False -> Error(Nil)
        }
      }),
      list.filter_map(outs, fn(out) {
        case out {
          ToUnit(unit_message.TellMap(told: map_message.Released(unit_id:), ..)) ->
            Ok(unit_id)
          _ -> Error(Nil)
        }
      }),
    ),
  )
}

/// The uses in order, each as `#(creature, unit, checklist index)`, and what the character tells
/// for each: its (frames, released units).
fn uses_told(
  rows rows: List(store.QuestRow),
  reusing reusing: List(Int),
  uses uses: List(#(Int, Int, Int)),
) -> List(#(List(#(Int, BitArray)), List(Int))) {
  let #(entered, rules) = driver.a_player_with(quests: rows)
  let rules =
    character_settings.Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        reused_unit_objectives: set.from_list(reusing),
      ),
    )
  let #(_, told) =
    list.fold(uses, #(entered.character, []), fn(so_far, pressed) {
      let #(state, told) = so_far
      let #(creature_id, unit_id, checklist_index) = pressed
      let #(state, one) =
        used_creature(
          state:,
          rules:,
          from: entered.unit.address,
          creature_id:,
          unit_id:,
          checklist_index:,
        )
      #(state, list.append(told, [one]))
    })
  told
}

fn progress_of(
  quest quest_id: Int,
  index objective_index: Int,
  count progress: Int,
) -> #(Int, BitArray) {
  let assert Ok(body) =
    quest_objective_progress.encode(QuestObjectiveProgress(
      quest_id:,
      objective_index:,
      progress:,
    ))
  #(0x0361, body)
}

fn state_of(quest quest_id: Int, state state: Int) -> #(Int, BitArray) {
  let assert Ok(body) =
    quest_state.encode(QuestState(quest_id:, state:, objective_id: 0))
  #(0x035C, body)
}

/// A use the character counts is told as the objective's 0x361, and the unit it used is
/// released when the objective counts a unit once (`QuestObjective.type.12`, `type.32.sources`:
/// the client keeps no record of a unit it used, so the once and the release are the server's
/// choice); a second use of the same unit credits and releases nothing; an objective in the
/// server's reuse set counts the same unit again and releases nothing, as a station used over and
/// over (QuestObjective 8093, 16373, 16557 and 6692: one spawn each, for a count above it); a
/// use that sets a checklist bit (type 28, `0x1405517a0`) is told as the mask; a TargetGroup
/// objective (type 23) counts a unit once and releases it (`objective.counts`). The scenes are quests 3480
/// (objective 4470: type 12, Creature2 11070, count 3), 3741 (4813: type 32, Creature2 12919,
/// count 6), 10527 (21324: type 12, Creature2 73419 once 21321 and 21322 are done), 5261 (7647:
/// type 28 on Creature2 35249) and 9122 (16479: type 23, captives 52900 to 52905, count 9) and 6723 (10383: type 23 on TargetGroup 3568,
/// Creature2 30826 and 30827, count 15).
pub fn objective_rows_2_test() -> Nil {
  use <- owned_test.run(10_000)
  let survivors = fn(uses, reusing) {
    uses_told(
      rows: [quest_support.accepted(quest_id: 3480, progress: [0, 0])],
      reusing:,
      uses: list.map(uses, fn(one: #(Int, Int)) { #(11_070, one.0, one.1) }),
    )
  }
  let crates = fn(uses) {
    uses_told(
      rows: [quest_support.untouched(quest_id: 3741)],
      reusing: [],
      uses: list.map(uses, fn(one: #(Int, Int)) { #(12_919, one.0, one.1) }),
    )
  }
  let rows = [
    #(
      "the first use of a survivor counts one and releases it; the same unit again credits nothing; two others reach 3 of 3",
      survivors([#(40, 0), #(40, 0), #(41, 0), #(42, 0)], []),
      [
        #([progress_of(quest: 3480, index: 0, count: 1)], [40]),
        #([], []),
        #([progress_of(quest: 3480, index: 0, count: 2)], [41]),
        #([progress_of(quest: 3480, index: 0, count: 3)], [42]),
      ],
    ),
    #(
      "an objective in the reuse set counts the same unit again and releases nothing",
      survivors([#(40, 0), #(40, 0)], [4470]),
      [
        #([progress_of(quest: 3480, index: 0, count: 1)], []),
        #([progress_of(quest: 3480, index: 0, count: 2)], []),
      ],
    ),
    #(
      "five uses of one crate count once and release it once",
      crates([#(40, 0), #(40, 0), #(40, 0), #(40, 0), #(40, 0)]),
      [
        #([progress_of(quest: 3741, index: 0, count: 1)], [40]),
        #([], []),
        #([], []),
        #([], []),
        #([], []),
      ],
    ),
    #(
      "six different crates count 1 to 6 of 6, release each, and the sixth achieves the quest",
      crates([#(40, 0), #(41, 0), #(42, 0), #(43, 0), #(44, 0), #(45, 0)]),
      [
        #([progress_of(quest: 3741, index: 0, count: 1)], [40]),
        #([progress_of(quest: 3741, index: 0, count: 2)], [41]),
        #([progress_of(quest: 3741, index: 0, count: 3)], [42]),
        #([progress_of(quest: 3741, index: 0, count: 4)], [43]),
        #([progress_of(quest: 3741, index: 0, count: 5)], [44]),
        #(
          [
            progress_of(quest: 3741, index: 0, count: 6),
            state_of(quest: 3741, state: 2),
          ],
          [45],
        ),
      ],
    ),
    #(
      "a static object that credits a type 12 objective is released; one no objective names credits nothing",
      list.append(
        uses_told(
          rows: [
            quest_support.active(
              quest_id: 10_527,
              state: 1,
              placeholder: 0,
              tracked: False,
              done_mask: 0b11,
              progress: [1, 1, 0, 0, 0],
            ),
          ],
          reusing: [],
          uses: [#(73_619, 42, 0)],
        ),
        uses_told(
          rows: [
            quest_support.active(
              quest_id: 10_527,
              state: 1,
              placeholder: 0,
              tracked: False,
              done_mask: 0b11,
              progress: [1, 1, 0, 0, 0],
            ),
          ],
          reusing: [],
          uses: [#(73_419, 41, 0)],
        ),
      ),
      [#([], []), #([progress_of(quest: 10_527, index: 2, count: 1)], [41])],
    ),
    #(
      "a use that sets a checklist bit tells the mask and releases the unit",
      uses_told(
        rows: [quest_support.untouched(quest_id: 5261)],
        reusing: [],
        uses: [#(35_249, 40, 0)],
      ),
      [#([progress_of(quest: 5261, index: 0, count: 1)], [40])],
    ),
    #(
      "two creatures of one group count once each: the same unit again counts nothing",
      uses_told(
        rows: [quest_support.untouched(quest_id: 6723)],
        reusing: [],
        uses: [#(30_826, 40, 0), #(30_826, 40, 0), #(30_827, 41, 0)],
      ),
      [
        #([progress_of(quest: 6723, index: 0, count: 1)], [40]),
        #([], []),
        #([progress_of(quest: 6723, index: 0, count: 2)], [41]),
      ],
    ),
    #(
      "a captive of a TargetGroup objective counts once and is released: the same unit again counts nothing",
      uses_told(
        rows: [quest_support.untouched(quest_id: 9122)],
        reusing: [],
        uses: [#(52_900, 40, 0), #(52_900, 40, 0)],
      ),
      [#([progress_of(quest: 9122, index: 2, count: 1)], [40]), #([], [])],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, told, expected) = row
    assert told == expected as name
  })
  // The release follows the frames of the use that credited it.
  let #(entered, rules) =
    driver.a_player_with(quests: [quest_support.untouched(quest_id: 5261)])
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.Event(
        from: entered.unit.address,
        facts: facts_support.none(),
        event: character_message.Counted(event: objective_event.Used(
          target: target_group.Unit(
            creature_id: Creature2Id(35_249),
            faction_id: id.Faction2Id(0),
            unit_race_id: id.UnitRaceId(0),
            set_id: 0,
          ),
          checklist_index: 0,
          unit: quest_support.unit_ref(unit_id: 40),
          by_item: False,
        )),
      ),
    ])
  assert list.last(outs)
    == Ok(
      ToUnit(unit_message.TellMap(
        from: entered.character.address,
        told: map_message.Released(unit_id: 40),
      )),
    )
    as "the use that sets a checklist bit releases the unit after its 0x361: the release is the last out"
}

// ---- objective_rows_3: what the character tells of a kill ----

/// The kills in order, each as `#(creature, faction)`, taken by the character of a player holding
/// `rows` on these tables: the ids of the frames each writes, and the frames after the
/// experience's.
fn kills_told(
  tables tables: table_store.Tables,
  rows rows: List(store.QuestRow),
  kills kills: List(#(Int, Int)),
) -> List(#(List(Int), List(#(Int, BitArray)))) {
  let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: rows)
  let #(_, told) =
    list.fold(kills, #(entered.character, []), fn(so_far, kill) {
      let #(state, told) = so_far
      let #(state, outs) =
        driver.steps(state:, rules:, messages: [
          character_message.Event(
            from: entered.unit.address,
            facts: facts_support.none(),
            event: character_message.Killed(
              credit: Credit(
                ..kill_credit_support.credit(),
                creature_id: Creature2Id(kill.0),
                faction_id: id.Faction2Id(kill.1),
              ),
            ),
          ),
        ])
      #(
        state,
        list.append(told, [
          #(
            driver.written_ids(outs:),
            list.drop(
              list.map(link_frames(outs), fn(frame) {
                #(frame.message_id, frame.body)
              }),
              1,
            ),
          ),
        ]),
      )
    })
  told
}

/// A kill is told as the experience first, then the progress of the objective it counts and,
/// when that was the quest's last open objective, the quest's Achieved state (0x1ac, 0x361,
/// 0x35c). A kill of a TargetGroup (type 8) objective counts by the faction the credit carries
/// (TargetGroup 847 is type 3 with value 248: its members are the units whose current Faction2 is
/// 248, `0x1403b4a20`); a named group (type 15, Strange Brew's reward pane of the Raken, Elja and
/// Meloth in that order, `0x140551840`) shows no progress until its last member is dead. The
/// scenes are quest 1857's objective 1961 as type 2 on the Beast (Creature2 73464) and as type 8
/// on group 847, and quest 7908's objective 14233.
pub fn objective_rows_3_test() -> Nil {
  use <- owned_test.run(10_000)
  let beast = [quest_support.accepted(quest_id: 1857, progress: [0])]
  let done = [
    progress_of(quest: 1857, index: 0, count: 1),
    state_of(quest: 1857, state: 2),
  ]
  let experience_and_done = [0x01AC, 0x0361, 0x035C]
  let type_2 = {
    use tables <- fixture_tables.changed(
      table: "QuestObjective",
      id: 1961,
      with: [#("data", planted_table.Integer(73_464))],
    )
    kills_told(tables:, rows: beast, kills: [#(73_464, 0)])
  }
  assert type_2 == [#(experience_and_done, done)]
    as "a kill of the creature the objective names: the experience, the progress, the Achieved state"
  let type_8 = {
    use tables <- fixture_tables.changed(
      table: "QuestObjective",
      id: 1961,
      with: [
        #("type", planted_table.Integer(8)),
        #("data", planted_table.Integer(847)),
      ],
    )
    kills_told(tables:, rows: beast, kills: [#(73_464, 249), #(73_464, 248)])
  }
  assert type_8 == [#([0x01AC], []), #(experience_and_done, done)]
    as "a kill of Faction2 249 is no member of group 847, so only the experience is told; one of 248 is a member and finishes the objective"
  let strange_brew = 7908
  let named =
    kills_told(
      tables: character_tables.shared(),
      rows: [quest_support.accepted(quest_id: strange_brew, progress: [0])],
      kills: [#(38_117, 0), #(38_125, 0), #(40_502, 0)],
    )
  assert named
    == [
      #([0x01AC], []),
      #([0x01AC], []),
      #(experience_and_done, [
        progress_of(quest: strange_brew, index: 0, count: 1),
        state_of(quest: strange_brew, state: 2),
      ]),
    ]
    as "the named group's first two members leave the objective at 0 and tell only the experience; the third completes it"
}

// ---- objective_rows_4: what the character tells when the items it holds change ----

/// A held stack of Item2 14838 (quest 1854's objective 1959 once its data is changed to it,
/// type 4, count 3), the guid differing between the stacks.
fn stack_of_14838(slot slot: Int, count count: Int) -> store.HeldItem {
  vendor_support.in_bag(
    guid: 3_993_000 + slot,
    item2_id: 14_838,
    index: slot,
    count:,
  )
}

/// A player holding `quests` and `items` on these tables, and the rules for it.
fn holding(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
  items items: List(store.HeldItem),
) -> #(State, Rules, unit_address.UnitAddress) {
  let character =
    world_entry_support.character(class: engineer, faction: 166, level: 3)
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items:,
      quests:,
      now: world_entry_support.now(),
    )
  #(
    played,
    world_entry_support.character_rules(character: played, tables:),
    unit.address,
  )
}

/// The ids of the frames the unit writes ahead of its copies (the move's 0x569, a delete's 0x148,
/// a split's 0x17f and 0x111), in order.
fn copy_before_ids(outs outs: List(Out)) -> List(Int) {
  list.flat_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(before:, ..)) ->
        list.map(before, fn(frame) { frame.message_id })
      _ -> []
    }
  })
}

fn ids_and_quest_frames(
  outs outs: List(Out),
) -> #(List(Int), List(#(Int, BitArray))) {
  #(
    list.append(
      copy_before_ids(outs:),
      list.map(link_frames(outs), fn(frame) { frame.message_id }),
    ),
    list.filter_map(link_frames(outs), fn(frame) {
      case frame.message_id == 0x0361 || frame.message_id == 0x035C {
        True -> Ok(#(frame.message_id, frame.body))
        False -> Error(Nil)
      }
    }),
  )
}

/// A held collect objective (type 4) counts the items of the locations 0, 1, 8 and 9 (`0x140552550`)
/// and is told when the items change: a destroy that leaves 2 of the 3 takes the Achieved quest
/// back to Accepted (0x148, then 0x361, then 0x35c 1: the client counts nothing for a collect
/// objective and sets it done when the value reaches the count, `0x1406115a0`), and one that leaves
/// none tells 0 with no state; a buy that finishes the objective tells 0x361 and 0x35c 2 after the
/// new stack's 0x111; accepting the quest counts the held items, and a visit (type 17) counts the
/// zone the player is in (prerequisite 26, `0x1403c92e0`). The scenes are quest 1854 (objective
/// 1959 with its data changed to Item2 14838, Dorian Walker given it as `questIdReceive01`) and
/// quest 1862 (objective 1965 with its data changed to zone 6009).
pub fn objective_rows_4_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    #("QuestObjective", 1959, [#("data", planted_table.Integer(14_838))]),
    #("QuestObjective", 1965, [#("data", planted_table.Integer(6009))]),
    #("Creature2", 74_812, [
      #("questIdReceive01", planted_table.Integer(1854)),
    ]),
    #("Quest2", 1854, [#("flags", planted_table.Integer(4))]),
    #("Quest2", 1862, [#("flags", planted_table.Integer(4))]),
  ])
  let forwarded = fn(intent) {
    character_message.Forwarded(seq: 1, intent:, facts: facts_support.none())
  }
  let destroyed = fn(slot) {
    let assert Ok(body) =
      item_delete.encode(
        item_delete.ItemDelete(place: item_place.ItemPlace(
          location: 1,
          bag_index: slot,
        )),
      )
    forwarded(
      intent_character.Inventory(asked: character_intent_support.inventory(
        message_id: item_delete.message_id,
        body:,
      )),
    )
  }
  let accepts = fn(quest_id) {
    let assert Ok(body) =
      quest_accept.encode(QuestAccept(
        item: item_place.ItemPlace(location: 300, bag_index: 4_294_967_295),
        quest_id:,
      ))
    forwarded(
      intent_character.Quest(asked: character_intent_support.quest(
        message_id: quest_accept.message_id,
        body:,
      )),
    )
  }
  // The player holds 1 + 2 of the item, so quest 1854 is Achieved as the log saved it.
  let #(entry, rules, _) =
    holding(
      tables:,
      quests: [
        quest_support.active(
          quest_id: 1854,
          state: 2,
          placeholder: 0,
          tracked: False,
          done_mask: 1,
          progress: [3],
        ),
      ],
      items: [
        stack_of_14838(slot: 0, count: 1),
        stack_of_14838(slot: 1, count: 2),
      ],
    )
  let #(_, first) =
    driver.steps(state: entry, rules:, messages: [destroyed(0), saved()])
  assert ids_and_quest_frames(first)
    == #([0x0148, 0x0361, 0x035C], [
      progress_of(quest: 1854, index: 0, count: 2),
      state_of(quest: 1854, state: 1),
    ])
    as "a destroy leaves 2 of 3: the count is lowered and the quest is Accepted"
  let #(after_first, _) =
    driver.steps(state: entry, rules:, messages: [destroyed(0), saved()])
  let #(_, second) =
    driver.steps(state: after_first, rules:, messages: [destroyed(1), saved()])
  assert ids_and_quest_frames(second)
    == #([0x0148, 0x0361], [progress_of(quest: 1854, index: 0, count: 0)])
    as "no held item is no count, and an Accepted quest has no state to send"
  // The quest comes by the communicator: accepted holding 2 of the 3 items, and 1862 in its zone.
  let #(known, rules, unit) =
    holding(
      tables:,
      quests: [quest_support.known(1854, 5), quest_support.known(1862, 5)],
      items: [stack_of_14838(slot: 0, count: 2)],
    )
  let #(_, accepted) =
    driver.steps(state: known, rules:, messages: [
      accepts(1854),
      applied(unit:, kind: QuestsKind),
    ])
  assert { ids_and_quest_frames(accepted) }.1
    == [
      state_of(quest: 1854, state: 1),
      progress_of(quest: 1854, index: 0, count: 2),
    ]
    as "the accept, then the 2 of 3 held"
  let #(_, visited) =
    driver.steps(state: known, rules:, messages: [
      accepts(1862),
      applied(unit:, kind: QuestsKind),
    ])
  assert { ids_and_quest_frames(visited) }.1
    == [
      state_of(quest: 1862, state: 1),
      progress_of(quest: 1862, index: 0, count: 1),
      state_of(quest: 1862, state: 2),
    ]
    as "a quest accepted in the zone counts its visit at once, then the state it finishes"
  // A buy of the item that finishes the objective, whose count is made 1.
  use one <- quest_turn_in_support.with_changes(changes: [
    #("QuestObjective", 1959, [
      #("data", planted_table.Integer(14_838)),
      #("count", planted_table.Integer(1)),
    ]),
  ])
  let #(fresh, rules, unit) =
    holding(
      tables: one,
      quests: [quest_support.accepted(quest_id: 1854, progress: [0])],
      items: [],
    )
  let made = stack_of_14838(slot: 0, count: 1)
  let buying =
    character.State(
      ..fresh,
      asking: Some(character_ask.Buying(
        purchase: vendor_purchase.Purchase(
          kind: vendor_purchase.Bought,
          unit_id: 7,
          item2_id: Item2Id(14_838),
          reuse_item_guid: None,
          items_bought: 1,
          cost: 33,
          currency_type_id: 1,
          held: 100,
          grow: [],
          make: [
            store.NewStack(
              location: 1,
              bag_index: 0,
              stack_count: 1,
              words: made.words,
            ),
          ],
          satchel: [],
        ),
        facts: facts_support.none(),
        seq: Some(4),
      )),
    )
  let #(bought, answered) =
    driver.steps(state: buying, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: ForItems(answer: store.Bought(amount: 67, made: [made])),
        ),
      ),
    ])
  let #(_, settled) =
    driver.steps(state: bought, rules:, messages: [
      applied(unit:, kind: ItemsKind),
    ])
  assert list.drop_while(
      list.flatten([
        copy_before_ids(outs: answered),
        driver.written_ids(outs: answered),
        driver.written_ids(outs: settled),
      ]),
      fn(id) { id != 0x0111 },
    )
    |> list.filter(fn(id) { id == 0x0111 || id == 0x0361 || id == 0x035C })
    == [0x0111, 0x0361, 0x035C]
    as "the new stack's 0x111, then 0x361 and 0x35c"
}

// ---- objective_rows_5: what the character tells when the player moves into a marker ----

/// The player of `rows` as the saved log gives it, on these tables, with these arrival
/// objectives, and the rules for it.
fn arriving(
  tables tables: table_store.Tables,
  rows rows: List(store.QuestRow),
  arrival arrival: List(Int),
) -> #(character.State, Rules, unit_address.UnitAddress) {
  let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: rows)
  let assert Ok(log) = quest_log.from_rows(rows:, tables:)
    as "the saved rows are quests of the tables"
  let held =
    character.State(
      ..entered.character,
      quests: log,
      sent_quests: character.quests_copy(
        quests: log,
        buttons: entered.character.buttons,
      ),
    )
  #(
    held,
    character_settings.Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        arrival_objectives: set.from_list(arrival),
      ),
    ),
    entered.unit.address,
  )
}

/// The ids of the 0x361 and 0x35c frames the player's move to `x` tells the character, which
/// settles the log at the place.
fn moved_to_x(
  state state: character.State,
  rules rules: Rules,
  from from: unit_address.UnitAddress,
  x x: Float,
) -> #(character.State, List(#(Int, BitArray))) {
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Event(
        from:,
        facts: shown.facts(
          picture: dict.new(),
          addresses: dict.new(),
          life: player_life_support.alive(),
          control: facts_support.free(),
          place: place_support.at(
            world_id: 3460,
            world_zone_id: 6009,
            x:,
            y: -853.8716,
            z: -560.188,
          ),
          own_unit_id: facts_support.own_unit_id,
          now_ms: 0,
        ),
        event: character_message.Moved,
      ),
    ])
  #(
    after,
    list.filter_map(link_frames(outs), fn(frame) {
      case frame.message_id == 0x0361 || frame.message_id == 0x035C {
        True -> Ok(#(frame.message_id, frame.body))
        False -> Error(Nil)
      }
    }),
  )
}

/// A move into the marker of an arrival objective (a type 5 place script, `QuestObjective.type.5`:
/// nothing the client sends completes it) tells its 0x361 at the objective's count and, when it
/// was the last open objective, the quest's Achieved state; a second move inside tells nothing,
/// the objective being done; a position outside the marker tells nothing. A place objective is
/// reached within the row's radius (`0x140485fa0`). The scenes are quest 3667 "The Tower"
/// (objective 4770, marker WorldLocation2 7778, radius 5) and quest 5362 "Missing in Action"
/// (objective 8074, marker 17073, radius 1 m, then the type 12 objective 8075), each with its marker
/// moved into World 3460, zone 6009 and centred at x 60.
pub fn objective_rows_5_test() -> Nil {
  use <- owned_test.run(10_000)
  let marker = fn(location) {
    #("WorldLocation2", location, [
      #("worldId", planted_table.Integer(3460)),
      #("worldZoneId", planted_table.Integer(6009)),
      #("position0", planted_table.Float(60.0)),
      #("position1", planted_table.Float(-853.8716)),
      #("position2", planted_table.Float(-560.188)),
    ])
  }
  let tower = {
    use tables <- quest_turn_in_support.with_changes(changes: [marker(7778)])
    let #(state, rules, from) =
      arriving(
        tables:,
        rows: [quest_support.accepted(quest_id: 3667, progress: [0])],
        arrival: [4770],
      )
    let #(state, outside) = moved_to_x(state:, rules:, from:, x: 29.0)
    let #(state, inside) = moved_to_x(state:, rules:, from:, x: 62.0)
    let #(_, again) = moved_to_x(state:, rules:, from:, x: 63.0)
    [outside, inside, again]
  }
  assert tower
    == [
      [],
      [
        progress_of(quest: 3667, index: 0, count: 1),
        state_of(quest: 3667, state: 2),
      ],
      [],
    ]
    as "outside the marker nothing; inside it the objective's count and the Achieved state; inside again nothing"
  let missing = {
    use tables <- quest_turn_in_support.with_changes(changes: [marker(17_073)])
    let #(state, rules, from) =
      arriving(
        tables:,
        rows: [quest_support.accepted(quest_id: 5362, progress: [0, 0])],
        arrival: [8074],
      )
    let #(_, open) = moved_to_x(state:, rules:, from:, x: 60.5)
    let #(state, rules, from) =
      arriving(
        tables:,
        rows: [
          quest_support.active(
            quest_id: 5362,
            state: 1,
            placeholder: 0,
            tracked: False,
            done_mask: 2,
            progress: [0, 1],
          ),
        ],
        arrival: [8074],
      )
    let #(_, last) = moved_to_x(state:, rules:, from:, x: 60.5)
    [open, last]
  }
  assert missing
    == [
      [progress_of(quest: 5362, index: 0, count: 1)],
      [
        progress_of(quest: 5362, index: 0, count: 1),
        state_of(quest: 5362, state: 2),
      ],
    ]
    as "the marker reached counts objective 8074 and the quest stays Accepted while the one after it is open; with that one done the place finishes the quest"
}

// ---- objective_rows_6: the entry settle at a marker ----

/// A saved quest Accepted with nothing done, entered by a player standing in the marker of its
/// arrival objective (the tests' join place lies inside the Tower's marker, moved to World 3460,
/// zone 6009), is Achieved in the log the client is sent (`opcode.0x35f`): the entry settle
/// completes the place objective (`QuestObjective.type.5`, `place_objective`). The scene is quest
/// 3667 "The Tower", objective 4770 with marker WorldLocation2 7778 centred at the join place.
pub fn objective_rows_6_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    #("WorldLocation2", 7778, [
      #("worldId", planted_table.Integer(3460)),
      #("worldZoneId", planted_table.Integer(6009)),
      #("position0", planted_table.Float(29.128599166870117)),
      #("position1", planted_table.Float(-853.87158203125)),
      #("position2", planted_table.Float(-560.18798828125)),
    ]),
  ])
  let character =
    world_entry_support.character(class: engineer, faction: 166, level: 3)
  let #(_, loaded) =
    world_entry_support.loaded_holding(
      tables:,
      character:,
      items: world_entry_support.novice_items(character:),
      saved_experience: None,
      quests: [quest_support.accepted(quest_id: 3667, progress: [0])],
    )
  let assert world_entry.Join(state:, ..) = loaded
    as "the character is taken into the world"
  let unit =
    unit_support.novice_unit(
      tables:,
      character:,
      place: world_entry_support.join_place(),
      unit_id: 1,
      body: [],
    )
  let assert Ok(world_entry.InTheWorld(block:, ..)) =
    world_entry.joined(
      state:,
      answer: map_message.Joined(
        unit: player_unit.create(unit:, realm_id: 1),
        loadout: player_unit.loadout(unit:),
        address: map_support.address(number: 1),
        incarnation: 1,
        clock_origin_ms: 0,
        buildings: [],
      ),
      realm_id: 1,
      next_whisper: 1,
      numbers: spawn_support.numbers,
      chain: tutorial_support.none(),
      arrival_objectives: set.from_list([4770]),
      scripts: objective.no_rows(),
      held_objectives: set.new(),
      tables:,
      given_entitlements: world_entry_support.given_entitlements(),
      origin: world_entry_support.origin(),
      now: world_entry_support.now(),
    )
    as "the map's answer puts the player in the world"
  let log_frame =
    world_entry_support.only_frame(
      frames: block,
      message_id: quest_message.message_id,
    )
  let assert Ok(message) = quest_message.decode(log_frame.body)
    as "the quest log frame decodes"
  assert list.map(message.active, fn(active) {
      #(active.quest_id, active.state, active.progress)
    })
    == [#(3667, 2, [1])]
    as "the entry log holds quest 3667 Achieved with objective 4770 at its count 1"
}

// ---- objective_rows_7: what the character tells of a use made by an item ----

/// A use made by an item, told with the cast's advances, counts for each objective that names
/// the unit: the grenade thrown at a slaver shack (Creature2 17397) counts QuestObjective 6553
/// (type 14, TargetGroup 2187 holding the shack, 1 of 3) and 7616 (type 12, data 17397, count 1)
/// of quest 4743, which has four objectives, so the quest stays Accepted: two 0x361 in objective
/// order and no 0x35c.
pub fn objective_rows_7_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) =
    driver.a_player_with(quests: [
      quest_support.accepted(quest_id: 4743, progress: [0, 0, 0, 0]),
    ])
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.Event(
        from: entered.unit.address,
        facts: facts_support.none(),
        event: character_message.Counted(event: objective_event.Used(
          target: target_group.Unit(
            creature_id: Creature2Id(17_397),
            faction_id: id.Faction2Id(0),
            unit_race_id: id.UnitRaceId(0),
            set_id: 0,
          ),
          checklist_index: 0,
          unit: quest_support.unit_ref(unit_id: 40),
          by_item: True,
        )),
      ),
    ])
  assert ids_and_quest_frames(outs)
    == #([0x0361, 0x0361], [
      progress_of(quest: 4743, index: 0, count: 1),
      progress_of(quest: 4743, index: 1, count: 1),
    ])
    as "opcode.0x361: objective 0 of quest 4743 is at 1 of 3, and objective 1 at 1 of 1"
}

// ---- objective_rows_8: what the character tells of a talk to a quest target ----

/// The creature `creature_id` shown as unit 40, standing 1.0 from the player's edge straight
/// ahead of the player, alive and hostile to nobody.
fn a_creature_ahead(creature_id creature_id: Int) -> shown.Shown {
  a_creature_shown(
    creature_id:,
    at: vendor_support.ahead_of_the_player(hit_radius: 1.2, gap: 1.0),
    hit_radius: 1.2,
    alive: True,
  )
}

/// The ids and quest frames the player's talk (0x07EA, kind 37) to the creature shown as unit 40
/// has the character write.
fn talked_to(
  state state: State,
  rules rules: Rules,
  unit unit: unit_address.UnitAddress,
  creature_id creature_id: Int,
) -> #(State, #(List(Int), List(#(Int, BitArray)))) {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id: 40, kind: 37))
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: intent_character.Interaction(
          asked: character_intent_support.interaction(message_id: 0x07EA, body:),
        ),
        facts: facts_support.at(
          picture: dict.from_list([#(40, a_creature_ahead(creature_id:))]),
          now_ms: 0,
        ),
      ),
      applied(unit:, kind: QuestsKind),
    ])
  #(after, ids_and_quest_frames(outs))
}

/// A talk to a creature an objective names opens its dialog (0x357) first and then tells the
/// objective's 0x361 and, when it was the quest's last open objective, 0x35c state 2; a second
/// talk to the same creature opens no dialog: the creature holds no open objective and no quest of
/// its own. The scenes are quest 6961 (objective 12889, type 3, Creature2 57050) and quest 3668
/// (objective 4744, type 3, Creature2 12484, whose objectives 1 and 2 stay open).
pub fn objective_rows_8_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) =
    driver.a_player_with(quests: [
      quest_support.accepted(quest_id: 6961, progress: [0]),
    ])
  let #(talked, first) =
    talked_to(
      state: entered.character,
      rules:,
      unit: entered.unit.address,
      creature_id: 57_050,
    )
  assert first
    == #([0x0357, 0x0361, 0x035C], [
      progress_of(quest: 6961, index: 0, count: 1),
      state_of(quest: 6961, state: 2),
    ])
    as "the dialog, then the progress, then the Achieved state of a quest whose last open objective the talk finished"
  let #(_, again) =
    talked_to(
      state: talked,
      rules:,
      unit: entered.unit.address,
      creature_id: 57_050,
    )
  assert again == #([], [])
    as "a second talk opens no dialog and counts nothing"
  let #(entered, rules) =
    driver.a_player_with(quests: [
      quest_support.accepted(quest_id: 3668, progress: [0, 0, 0]),
    ])
  let #(_, partial) =
    talked_to(
      state: entered.character,
      rules:,
      unit: entered.unit.address,
      creature_id: 12_484,
    )
  assert partial
    == #([0x0357, 0x0361], [progress_of(quest: 3668, index: 0, count: 1)])
    as "a talk that leaves the quest open writes the dialog and the progress and no state"
}

// ---- objective_rows_9: an accept at a marker ----

/// A quest accepted by a player already standing in the marker of its arrival objective counts the
/// objective at once: 0x35c state 1 for the accept, then 0x361 at the count and 0x35c state 2
/// (`QuestObjective.type.5`, `place_objective`). The scene is quest 3667 "The Tower", given by the
/// communicator (flags 4) with its prerequisite quests taken out and its faction set to either (the
/// player's is not the quest's Exile), its marker WorldLocation2 7778 centred at the player's place.
pub fn objective_rows_9_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    #("WorldLocation2", 7778, [
      #("worldId", planted_table.Integer(3460)),
      #("worldZoneId", planted_table.Integer(6009)),
      #("position0", planted_table.Float(29.128599166870117)),
      #("position1", planted_table.Float(-853.87158203125)),
      #("position2", planted_table.Float(-560.18798828125)),
    ]),
    #("Quest2", 3667, [
      #("flags", planted_table.Integer(4)),
      #("preq_flags", planted_table.Integer(0)),
      #("questPlayerFactionEnum", planted_table.Integer(2)),
      #("preq_quest0", planted_table.Integer(0)),
      #("preq_quest01", planted_table.Integer(0)),
      #("prerequisiteId", planted_table.Integer(0)),
    ]),
  ])
  let #(known, rules, unit) =
    arriving(tables:, rows: [quest_support.known(3667, 5)], arrival: [4770])
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: item_place.ItemPlace(location: 300, bag_index: 4_294_967_295),
      quest_id: 3667,
    ))
  let #(_, accepted) =
    driver.steps(state: known, rules:, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: intent_character.Quest(asked: character_intent_support.quest(
          message_id: quest_accept.message_id,
          body:,
        )),
        facts: facts_support.none(),
      ),
      applied(unit:, kind: QuestsKind),
    ])
  assert { ids_and_quest_frames(accepted) }.1
    == [
      state_of(quest: 3667, state: 1),
      progress_of(quest: 3667, index: 0, count: 1),
      state_of(quest: 3667, state: 2),
    ]
    as "0x35c 1 for the accept, then 0x361 and 0x35c 2: the player already stands in the marker, so the objective completes at accept"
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
        set_id: 0,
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
        unit_settings: world_entry_support.unit_settings(),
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
    let #(after, outs, _) =
      movement_step.take(
        entered: unit_state.State(..entered, readiness:),
        unit_settings: world_entry_support.unit_settings(),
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
  a_creature_shown(
    creature_id: 11_070,
    at: place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 5.0,
      y: 0.0,
      z: 0.0,
    ),
    hit_radius: 3.0,
    alive:,
  )
}

/// A creature shown as it stands at `at`, hostile to nobody, attackable by both factions.
fn a_creature_shown(
  creature_id creature_id: Int,
  at at: start_place.Place,
  hit_radius hit_radius: Float,
  alive alive: Bool,
) -> shown.Shown {
  shown.ShownCreature(
    spawn_id: SpawnId(1),
    creature_id: Creature2Id(creature_id),
    faction_id: 0,
    checklist_index: 0,
    path: creature_path.Standing(at:),
    life: 4,
    alive:,
    hit_radius:,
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
      unit_settings: unit_take_support.the_unit_settings(),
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

/// What the unit tells the map of the removal of unit 40 at the go of its activation, when the
/// player's picture holds `picture`.
fn told_of_the_used_units_removal(
  picture picture: shown.Picture,
) -> List(unit_out.Out) {
  let entered = unit_state.State(..unit_take_support.entered(), shown: picture)
  let #(_, outs) =
    casting.cast_effects(
      entered:,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      effects: [
        cast_state.UsedUnitDespawns(
          unit_id: 40,
          went_at_ms: 1500,
          delay_ms: 900,
          end: activate.Leaves,
        ),
      ],
    )
  let removal =
    unit_tell.creature(
      entered:,
      unit_id: 40,
      life: 4,
      payload: map_message.Despawn(
        delay_ms: 900,
        went_at_ms: 1500,
        end: map_message.Leaves,
      ),
    )
  list.filter(outs, fn(out) { out == removal })
}

/// What the unit of a player in group 77 tells the map of the death of unit 40 at the go of
/// its activation, when the player's picture holds `picture`: the tells that name the unit and
/// group of that player, and every tell of the creature.
fn told_of_the_used_units_death(
  picture picture: shown.Picture,
) -> #(List(unit_out.Out), List(unit_out.Out)) {
  let base = unit_take_support.entered()
  let entered =
    unit_state.State(
      ..base,
      shown: picture,
      unit: UnitCreatePlayer(..base.unit, group_id: 77),
    )
  let #(_, outs) =
    casting.cast_effects(
      entered:,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      effects: [
        cast_state.UsedUnitDespawns(
          unit_id: 40,
          went_at_ms: 1500,
          delay_ms: 3000,
          end: activate.Dies,
        ),
      ],
    )
  let death =
    unit_tell.creature(
      entered:,
      unit_id: 40,
      life: 4,
      payload: map_message.Despawn(
        delay_ms: 3000,
        went_at_ms: 1500,
        end: map_message.Dies(unit_id: entered.unit_id, group_id: 77),
      ),
    )
  let told =
    list.filter(outs, fn(out) {
      case out {
        unit_out.TellMap(..) -> True
        _ -> False
      }
    })
  #(list.filter(told, fn(out) { out == death }), told)
}

/// A pressed death carries the unit and group of the player that pressed, which the creature
/// joins to its hits; a unit dead or gone from the picture is told nothing.
pub fn a_pressed_death_carries_the_pressers_unit_and_group_test() -> Nil {
  use <- owned_test.run(10_000)
  let alive = dict.from_list([#(40, the_survivor(alive: True))])
  let died = shown.with_alive(picture: alive, unit_id: 40, alive: False)
  list.each(
    [
      #("a creature the picture shows alive is told its death", alive, 1),
      #("a creature that died since the press is told nothing", died, 0),
      #("a creature that left the picture is told nothing", dict.new(), 0),
    ],
    fn(row) {
      let #(name, picture, count) = row
      let #(deaths, told) = told_of_the_used_units_death(picture:)
      assert list.length(deaths) == count as name
      assert list.length(told) == count as name
    },
  )
}

/// The removal a go tells for the unit it used reaches only a live creature the player's
/// picture holds: a creature that died or left the picture since the press is told nothing,
/// and the unit's tell carries the creature's life, delay and the go's time.
pub fn an_activation_of_a_unit_that_left_the_picture_or_died_at_the_press_tells_no_despawn_test() -> Nil {
  use <- owned_test.run(10_000)
  let alive = dict.from_list([#(40, the_survivor(alive: True))])
  let died = shown.with_alive(picture: alive, unit_id: 40, alive: False)
  let rows = [
    #(
      "a creature the picture shows alive is told to despawn once",
      told_of_the_used_units_removal(picture: alive),
      1,
    ),
    #(
      "a creature that died since the press is told nothing",
      told_of_the_used_units_removal(picture: died),
      0,
    ),
    #(
      "a creature that left the picture is told nothing",
      told_of_the_used_units_removal(picture: dict.new()),
      0,
    ),
    #(
      "a static object is told nothing, since the map holds no pending state for it",
      told_of_the_used_units_removal(
        picture: dict.from_list([#(40, shown_creature_support.an_object())]),
      ),
      0,
    ),
    #(
      "another player is told nothing",
      told_of_the_used_units_removal(
        picture: dict.from_list([
          #(40, shown.ShownPlayer(state: player_state_support.a_player())),
        ]),
      ),
      0,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, told, expected) = row
    assert list.length(told) == expected as name
  })
}
