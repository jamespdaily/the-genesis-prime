//// The character's rule for experience, level and the bars (part 7a1; the Design's
//// 4.3 and 4.6, part 0 row C and decision 1, and the review of the shape). Each decision is a
//// row of a table at the layer that makes it: the unit's copy rule, the barrier, the rule's
//// step. Expected values come from the Design's text, the opcodes the existing tests name
//// (`game_wire_ability_test`: a rise from 3 to 4 gives a Medic 0x111 and 0x1a0; the rise to 10
//// gives 0x169) and the rows each table names, never from the rule under test.

import character/ability/limited_action_set_support as limited
import character/character_take_support
import character/quest/dorian_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/barrier.{
  type Barrier, type Release, Release, Settled, Wait,
}
import genesis_prime/character/character.{State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ask, AskMap, Log, SaveDone, ToLink, ToUnit,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/chat_step
import genesis_prime/character/chat/dev_command
import genesis_prime/character/experience.{
  Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/item/inventory
import genesis_prime/character/message as character_message
import genesis_prime/character/path_window
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/action_set_switch_request.{
  ActionSetSwitchRequest,
}
import genesis_prime/data/message/amp_reset_request.{AmpResetRequest}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/chat_zone_named
import genesis_prime/data/message/disconnect_reason
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_place
import genesis_prime/data/message/reward_rotation as reward_rotation_message
import genesis_prime/data/table/id.{
  Creature2Id, EldanAugmentationId, Faction2Id, Item2Id,
}
import genesis_prime/data/world/start_place
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  ConnectionId, LogDebug, LogError, LogInfo, LogWarning,
}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell.{type Line, Line, Said, Speaker}
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/item/worn_gear
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/save_retry
import genesis_prime/shared/unit/copy.{
  type Kind, type Revisions, BarsChanged, BarsKind, GearKind, ItemsKind,
  LevelChanged, LevelKind, PathChanged, PathKind, QuestsKind, Revisions,
  TitleKind,
}
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/life/player_life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/player/copies.{type Copies, Applied, Copies, Stale}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import map/map_support
import shared/spell/ability_book_support
import support/character_intent_support
import support/character_rule_driver_support.{type Player, Seen} as driver
import support/character_tables
import support/facts_support
import support/game_connection_support
import support/kill_credit_support
import support/place_support
import support/quest_support
import support/vendor_support
import support/worn_item_support
import tools/owned_test
import unit/cast/cast_support

fn frame(id: Int) -> Frame {
  Frame(id, <<>>)
}

fn no_bars() -> copy.Bars {
  copy.Bars(open_sets: [], held_tiers: [], held_amps: [], bar: [])
}

fn no_quests() -> copy.Quests {
  let assert Ok(log) =
    quest_log.from_rows(rows: [], tables: character_tables.shared())
    as "an empty log is made from no rows"
  copy.Quests(view: quest_log.view(log:), held_buttons: set.new())
}

// ---- 1. the unit's copy rule: applied only above the held revision, for each kind ----

pub fn a_copy_is_applied_only_above_the_held_revision_for_each_copy_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let amps =
    copy.Bars(
      open_sets: [],
      held_tiers: [],
      held_amps: [EldanAugmentationId(220)],
      bar: [],
    )
  let level_change =
    LevelChanged(
      level: 4,
      gear: a_weapon_gear(),
      gear_revision: 7,
      after_stat: [],
    )
  let quests_change = copy.QuestsChanged(quests: no_quests())
  let items_change =
    copy.ItemsChanged(
      items: [a_bag_item()],
      answered: 0,
      schematics: set.new(),
      generic_unlocks: set.new(),
      looks: set.new(),
      collected: [],
      offered: set.new(),
    )
  let gear_change = copy.GearChanged(gear: a_weapon_gear())
  let path_change = PathChanged(path: 2)
  // The held revisions of the six kinds, the copy's revision and change, then what the unit
  // holds after: Ok(copies) when applied, Error(held revision of the kind) when not.
  let held_at = fn(bars, level, quests, items, gear) {
    Revisions(
      bars:,
      level:,
      quests:,
      items:,
      gear:,
      path: 0,
      title: 0,
      body: 0,
      guild: 0,
      tradeskills: 0,
      achievements: 0,
      group: 0,
      pvp_flag: 0,
    )
  }
  let path_at = fn(path) { Revisions(..held_at(0, 0, 0, 0, 0), path:) }
  let rows = [
    #(
      "bars: a revision above the held one is applied",
      held_at(2, 0, 0, 0, 0),
      #(3, BarsChanged(bars: amps)),
      Ok(
        Copies(..a_unit_holding(revisions: held_at(3, 0, 0, 0, 0)), bars: amps),
      ),
    ),
    #(
      "bars: the held revision again is not applied",
      held_at(2, 0, 0, 0, 0),
      #(2, BarsChanged(bars: amps)),
      Error(2),
    ),
    #(
      "bars: an older revision is not applied",
      held_at(2, 0, 0, 0, 0),
      #(1, BarsChanged(bars: amps)),
      Error(2),
    ),
    #(
      "level: a revision above the held one is applied, holds the gear it carries and moves the level's and the gear's revisions",
      held_at(5, 1, 0, 0, 0),
      #(2, level_change),
      Ok(
        Copies(
          ..a_unit_holding(revisions: held_at(5, 2, 0, 0, 7)),
          gear: a_weapon_gear(),
        ),
      ),
    ),
    #(
      "level: the held revision again is not applied",
      held_at(5, 3, 0, 0, 0),
      #(3, level_change),
      Error(3),
    ),
    #(
      "level: an older revision is not applied",
      held_at(0, 3, 0, 0, 0),
      #(2, level_change),
      Error(3),
    ),
    #(
      "a revision of one kind is judged against that kind's, not the other's (bars held at 9)",
      held_at(9, 0, 0, 0, 0),
      #(1, level_change),
      Ok(
        Copies(
          ..a_unit_holding(revisions: held_at(9, 1, 0, 0, 7)),
          gear: a_weapon_gear(),
        ),
      ),
    ),
    #(
      "quests: a revision above the held one is applied and moves only the quests' revision",
      held_at(4, 1, 6, 0, 0),
      #(7, quests_change),
      Ok(a_unit_holding(revisions: held_at(4, 1, 7, 0, 0))),
    ),
    #(
      "quests: the held revision again is not applied",
      held_at(4, 1, 6, 0, 0),
      #(6, quests_change),
      Error(6),
    ),
    #(
      "quests: an older revision is not applied, whatever the other kinds hold",
      held_at(9, 9, 6, 9, 9),
      #(5, quests_change),
      Error(6),
    ),
    #(
      "items: a revision above the held one is applied, holds the items and moves only the items' revision",
      held_at(1, 1, 1, 3, 8),
      #(4, items_change),
      Ok(
        Copies(..a_unit_holding(revisions: held_at(1, 1, 1, 4, 8)), items: [
          a_bag_item(),
        ]),
      ),
    ),
    #(
      "items: the held revision again is not applied",
      held_at(0, 0, 0, 3, 0),
      #(3, items_change),
      Error(3),
    ),
    #(
      "items: an older revision is not applied, whatever the gear holds",
      held_at(0, 0, 0, 3, 9),
      #(2, items_change),
      Error(3),
    ),
    #(
      "gear: a revision above the held one is applied, holds the gear and moves only the gear's revision",
      held_at(1, 1, 1, 8, 3),
      #(4, gear_change),
      Ok(
        Copies(
          ..a_unit_holding(revisions: held_at(1, 1, 1, 8, 4)),
          gear: a_weapon_gear(),
        ),
      ),
    ),
    #(
      "gear: the held revision again is not applied",
      held_at(0, 0, 0, 0, 3),
      #(3, gear_change),
      Error(3),
    ),
    #(
      "gear: an older revision is not applied, whatever the items hold",
      held_at(0, 0, 0, 9, 3),
      #(2, gear_change),
      Error(3),
    ),
    #(
      "path: a revision above the held one is applied",
      path_at(2),
      #(3, path_change),
      Ok(Copies(..a_unit_holding(revisions: path_at(3)), path: 2)),
    ),
    #(
      "path: the held revision again is not applied",
      path_at(3),
      #(3, path_change),
      Error(3),
    ),
    #(
      "path: an older revision is not applied, whatever the other kinds hold",
      Revisions(..held_at(9, 9, 9, 9, 9), path: 3),
      #(2, path_change),
      Error(3),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, revisions, #(revision, change), then) = row
    let taken =
      copies.take(copies: a_unit_holding(revisions:), revision:, change:)
    case then {
      Ok(copies) -> {
        assert taken == Applied(copies:, change:, corrections: []) as name
      }
      Error(at) -> {
        assert taken == Stale(held: at) as name
      }
    }
  })
}

pub fn a_copy_of_any_kind_is_applied_over_unconfirmed_spends_and_keeps_them_test() -> Nil {
  use <- owned_test.run(10_000)
  let spend =
    copies.Unconfirmed(ref: 1, item_guid: 5, stack_limit: None, max_charges: 1)
  let held =
    Copies(
      ..a_unit_holding(revisions: Revisions(
        bars: 0,
        level: 0,
        quests: 0,
        items: 0,
        gear: 0,
        path: 0,
        title: 0,
        body: 0,
        guild: 0,
        tradeskills: 0,
        achievements: 0,
        group: 0,
        pvp_flag: 0,
      )),
      unconfirmed: [spend],
    )
  let amps =
    copy.Bars(
      open_sets: [],
      held_tiers: [],
      held_amps: [EldanAugmentationId(220)],
      bar: [],
    )
  // A copy of a kind that carries no items leaves the unspent list as it was and writes no
  // true frame: its own frames tell the client (shape review L4).
  let rows = [
    #("bars", BarsChanged(bars: amps), Copies(..held, bars: amps)),
    #("quests", copy.QuestsChanged(quests: no_quests()), held),
    #("path", PathChanged(path: 2), Copies(..held, path: 2)),
    #(
      "gear",
      copy.GearChanged(gear: a_weapon_gear()),
      Copies(..held, gear: a_weapon_gear()),
    ),
    #(
      "level",
      LevelChanged(
        level: 4,
        gear: a_weapon_gear(),
        gear_revision: 7,
        after_stat: [],
      ),
      Copies(..held, gear: a_weapon_gear()),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, change, expected) = row
    let assert Applied(copies: taken, corrections: [], ..) =
      copies.take(copies: held, revision: 7, change:)
      as { name <> ": a copy of this kind is applied over unconfirmed spends" }
    assert taken.unconfirmed == [spend]
      as { name <> " keeps the unconfirmed spends" }
    assert Copies(..taken, revisions: expected.revisions) == expected as name
  })
}

/// What a unit holds when it has taken no copy but its start, with these revisions.
fn a_unit_holding(revisions revisions: Revisions) -> Copies {
  Copies(
    bars: no_bars(),
    quests: no_quests(),
    items: [],
    gear: no_gear(),
    path: 0,
    revisions:,
    unconfirmed: [],
    answered: 0,
    schematics: set.new(),
    tradeskill_tiers: dict.new(),
    achievements: dict.new(),
    generic_unlocks: set.new(),
    looks: set.new(),
    collected: [],
    offered: set.new(),
  )
}

fn no_gear() -> worn_gear.Gear {
  gear.of_items(tables: character_tables.shared(), items: [], level: 1)
}

/// A gear that differs from `no_gear` in its weapon.
fn a_weapon_gear() -> worn_gear.Gear {
  worn_gear.Gear(..no_gear(), weapon: Some(Item2Id(91_747)))
}

/// One item in the first bag slot: the Chua Tighty-Whitey Deflector.
fn a_bag_item() -> store.HeldItem {
  worn_item_support.deflector_at(location: 1, bag_index: 0)
}

// ---- 2. a client intent is settled only after the unit applied each copy it changed ----

fn settled(seq: Int, frames: List(Frame)) -> Release {
  Release(frames: [], settled: Some(Settled(seq:, frames:)))
}

const nothing = Release(frames: [], settled: None)

fn fresh() -> Barrier {
  barrier.new(revisions: Revisions(
    bars: 0,
    level: 0,
    quests: 0,
    items: 0,
    gear: 0,
    path: 0,
    title: 0,
    body: 0,
    guild: 0,
    tradeskills: 0,
    achievements: 0,
    group: 0,
    pvp_flag: 0,
  ))
}

/// One step of a barrier table.
type Move {
  Decide(seq: Int, waits: List(barrier.Wait), frames: List(Frame))
  Apply(kind: Kind, revision: Int)
  Reattach(revisions: copy.Revisions)
}

/// Runs the moves in order from a fresh barrier and gives each release.
fn run(moves: List(Move)) -> List(Release) {
  let #(_, releases) =
    list.fold(moves, #(fresh(), []), fn(held, move) {
      let #(barrier, releases) = held
      let #(barrier, release) = case move {
        Decide(seq:, waits:, frames:) ->
          barrier.intent_decided(barrier:, seq:, waits:, frames:)
        Apply(kind:, revision:) -> barrier.applied(barrier:, kind:, revision:)
        Reattach(revisions:) -> barrier.reattached(barrier:, revisions:)
      }
      #(barrier, list.append(releases, [release]))
    })
  releases
}

pub fn a_client_intent_is_settled_only_after_the_unit_applied_each_copy_it_changed_test() -> Nil {
  use <- owned_test.run(10_000)
  let bars_1 = Wait(kind: BarsKind, revision: 1, before: [frame(0x19D)])
  let level_1 = Wait(kind: LevelKind, revision: 1, before: [])
  let rows = [
    #("no copy changed: settled at once", [Decide(1, [], [frame(0x1)])], [
      settled(1, [frame(0x1)]),
    ]),
    #(
      "one copy: settled at its Applied, not before",
      [Decide(1, [bars_1], [frame(0x1)]), Apply(BarsKind, 1)],
      [nothing, settled(1, [frame(0x1)])],
    ),
    #(
      "two copies, one Applied: not settled until both are (bars first)",
      [
        Decide(1, [bars_1, level_1], []),
        Apply(BarsKind, 1),
        Apply(LevelKind, 1),
      ],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "two copies, one Applied: not settled until both are (level first)",
      [
        Decide(1, [bars_1, level_1], []),
        Apply(LevelKind, 1),
        Apply(BarsKind, 1),
      ],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "an Applied of an older revision does not end a wait on a newer one",
      [
        Decide(1, [Wait(..bars_1, revision: 2)], []),
        Apply(BarsKind, 1),
        Apply(BarsKind, 2),
      ],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "an Applied above the waited revision ends it: the unit applies a kind in order",
      [Decide(1, [bars_1], []), Apply(BarsKind, 3)],
      [nothing, settled(1, [])],
    ),
    #(
      "an Applied of another kind does not end a wait",
      [Decide(1, [bars_1], []), Apply(LevelKind, 1), Apply(BarsKind, 1)],
      [nothing, nothing, settled(1, [])],
    ),
    #("an Applied with nothing waiting changes nothing", [Apply(BarsKind, 1)], [
      nothing,
    ]),
    // A new unit start, after a Copy sent to the unit that left, in both orders (the
    // character takes the old unit's end before the join, so `Attached` is either after
    // the Copy or, with the Copy never sent, before the intent is decided).
    #(
      "the Copy went to the unit that left, then the new unit: its start ends the wait, and the answer the copy carried is written first (review L1)",
      [
        Decide(1, [bars_1], [frame(0x1)]),
        Reattach(Revisions(
          bars: 1,
          level: 0,
          quests: 0,
          items: 0,
          gear: 0,
          path: 0,
          title: 0,
          body: 0,
          guild: 0,
          tradeskills: 0,
          achievements: 0,
          group: 0,
          pvp_flag: 0,
        )),
      ],
      [
        nothing,
        Release(frames: [frame(0x19D)], settled: Some(Settled(1, [frame(0x1)]))),
      ],
    ),
    #(
      "the new unit first, the old unit's late Applied after: nothing waits, nothing is released",
      [
        Reattach(Revisions(
          bars: 1,
          level: 0,
          quests: 0,
          items: 0,
          gear: 0,
          path: 0,
          title: 0,
          body: 0,
          guild: 0,
          tradeskills: 0,
          achievements: 0,
          group: 0,
          pvp_flag: 0,
        )),
        Apply(BarsKind, 1),
      ],
      [nothing, nothing],
    ),
    #(
      "the frames of an intent come after the frames of its copy: the unit's burst is written at Applied, then Settled",
      [Decide(7, [bars_1], [frame(0x5), frame(0x6)]), Apply(BarsKind, 1)],
      [nothing, settled(7, [frame(0x5), frame(0x6)])],
    ),
  ]
  let items_1 = Wait(kind: ItemsKind, revision: 1, before: [frame(0x569)])
  let gear_1 = Wait(kind: GearKind, revision: 1, before: [])
  let path_1 = Wait(kind: PathKind, revision: 1, before: [])
  let path_rows = [
    #(
      "a path copy: settled at its Applied, not before",
      [Decide(1, [path_1], [frame(0x1)]), Apply(PathKind, 1)],
      [nothing, settled(1, [frame(0x1)])],
    ),
    #(
      "an Applied of another kind does not end a wait on the path",
      [Decide(1, [path_1], []), Apply(GearKind, 1), Apply(PathKind, 1)],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "the Copy of the path went to the unit that left, then the new unit: its start ends the wait",
      [
        Decide(1, [path_1], [frame(0x1)]),
        Reattach(Revisions(
          bars: 0,
          level: 0,
          quests: 0,
          items: 0,
          gear: 0,
          path: 1,
          title: 0,
          body: 0,
          guild: 0,
          tradeskills: 0,
          achievements: 0,
          group: 0,
          pvp_flag: 0,
        )),
      ],
      [nothing, settled(1, [frame(0x1)])],
    ),
  ]
  let item_rows = [
    #(
      "items and gear: not settled until both are applied (items first)",
      [
        Decide(1, [items_1, gear_1], [frame(0x1)]),
        Apply(ItemsKind, 1),
        Apply(GearKind, 1),
      ],
      [nothing, nothing, settled(1, [frame(0x1)])],
    ),
    #(
      "items and gear: not settled until both are applied (gear first)",
      [
        Decide(1, [items_1, gear_1], []),
        Apply(GearKind, 1),
        Apply(ItemsKind, 1),
      ],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "an Applied of the items does not end a wait on the gear",
      [Decide(1, [gear_1], []), Apply(ItemsKind, 1), Apply(GearKind, 1)],
      [nothing, nothing, settled(1, [])],
    ),
    #(
      "the Copy of the items went to the unit that left, then the new unit: its start ends both waits, and the 0x569 the items copy carried is written first",
      [
        Decide(1, [items_1, gear_1], [frame(0x1)]),
        Reattach(Revisions(
          bars: 0,
          level: 0,
          quests: 0,
          items: 1,
          gear: 1,
          path: 0,
          title: 0,
          body: 0,
          guild: 0,
          tradeskills: 0,
          achievements: 0,
          group: 0,
          pvp_flag: 0,
        )),
      ],
      [
        nothing,
        Release(frames: [frame(0x569)], settled: Some(Settled(1, [frame(0x1)]))),
      ],
    ),
  ]
  list.each(list.flatten([rows, item_rows, path_rows]), fn(row) {
    let #(name, moves, releases) = row
    assert run(moves) == releases as name
  })
  // The revision of each kind is counted by its own, and only a level holds the character's
  // frames while it is unapplied.
  let #(sent, items_revision) = barrier.sent(barrier: fresh(), kind: ItemsKind)
  let #(sent, gear_revision) = barrier.sent(barrier: sent, kind: GearKind)
  let #(sent, next_items_revision) =
    barrier.sent(barrier: sent, kind: ItemsKind)
  assert #(items_revision, gear_revision, next_items_revision) == #(1, 1, 2)
    as "each kind's revision is counted from its own"
  assert sent.sent
    == Revisions(
      bars: 0,
      level: 0,
      quests: 0,
      items: 2,
      gear: 1,
      path: 0,
      title: 0,
      body: 0,
      guild: 0,
      tradeskills: 0,
      achievements: 0,
      group: 0,
      pvp_flag: 0,
    )
    as "the other kinds' revisions do not move"
  assert sent.level_wait == None
    as "an item or gear copy holds none of the character's frames"
  // A path copy is counted from its own as well. Only `LevelKind` sets the level wait
  // (`barrier.sent`): the path copy holds the intent that changed it, and so the client's next
  // frame until its Applied, and sets no wait of the level kind (an earlier level wait still
  // holds frames).
  let #(sent, path_revision) = barrier.sent(barrier: fresh(), kind: PathKind)
  assert path_revision == 1 as "the first path copy is revision 1"
  assert sent.sent
    == Revisions(
      bars: 0,
      level: 0,
      quests: 0,
      items: 0,
      gear: 0,
      path: 1,
      title: 0,
      body: 0,
      guild: 0,
      tradeskills: 0,
      achievements: 0,
      group: 0,
      pvp_flag: 0,
    )
    as "the other kinds' revisions do not move"
  assert sent.level_wait == None
    as "a path copy sets no level wait: only a level does, and the path copy holds its own intent"
}

/// The Applied of an address that is not the attached unit is dropped by the character before
/// the barrier, and the new unit's start (`Attached`) ends what the old unit left waiting:
/// the rule's step, on a real entry (Design 4.2a, review M2).
pub fn the_rule_takes_an_applied_only_from_the_attached_unit_and_attached_releases_the_waits_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = a_spellslinger_at(level: 10)
  let old = entered.unit.address
  let other = map_support.address(number: 99)
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: a_pick_of_amps(),
        facts: facts_support.none(),
      ),
    )
  let assert [ToUnit(unit_message.Copy(revision: 1, ..))] = outs
    as "the pick changes the bars: one copy, revision 1"
  // A message of an address that is not the attached unit's is dropped with a log line.
  let #(dropped, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(
        from: other,
        kind: BarsKind,
        revision: 1,
      ),
    )
  assert dropped == state as "an Applied from another unit changes nothing"
  assert list.all(outs, is_log) as "and is only logged"
  // The unit's own Applied settles the intent.
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(from: old, kind: BarsKind, revision: 1),
    )
  assert outs == [ToLink(link_message.Settled(seq: 1, frames: []))]
    as "the attached unit's Applied settles intent 1 (the answer went in the copy)"
  // The title's copy follows the same guard: no intent waits on it, so the attached unit's
  // Applied changes nothing and one from another address is dropped with a log line.
  let #(after_title, title_outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(
        from: old,
        kind: TitleKind,
        revision: 1,
      ),
    )
  assert after_title == state && title_outs == []
    as "the attached unit's Applied of a title copy releases nothing"
  let #(title_dropped, title_dropped_outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(
        from: other,
        kind: TitleKind,
        revision: 1,
      ),
    )
  assert title_dropped == state && list.all(title_dropped_outs, is_log)
    as "an Applied of a title copy from another unit is only logged"
  // Order 1: the unit leaves before it applies, the new unit is attached: the wait ends.
  let new = map_support.address(number: 100)
  let #(attached, outs) =
    attached(
      state:,
      address: new,
      report: the_unit_reports(
        revision: 0,
        at: entered.unit.entered_at,
        health: 100,
      ),
    )
  let assert [ToLink(link_message.Frames(answer)), ToLink(settled)] = outs
    as "the answer the lost copy carried is written, then the intent is settled"
  assert list.map(answer, fn(frame) { frame.message_id })
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
    as "the builder's answer (opcode.0xb2 and the existing builder test's order)"
  assert settled == link_message.Settled(seq: 1, frames: [])
  assert attached.unit == new as "the character is attached to the new unit"
  // Order 2: the old unit's late Applied after the new unit is attached is dropped.
  let #(after, outs) =
    character_rule.step(
      state: attached,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Applied(from: old, kind: BarsKind, revision: 1),
    )
  assert after == attached
    as "a late Applied of the unit that left changes nothing"
  assert list.all(outs, is_log)
}

// ---- 3. a character frame after an unapplied level waits for its Applied ----

pub fn a_character_frame_after_an_unapplied_level_waits_for_its_applied_test() -> Nil {
  use <- owned_test.run(10_000)
  let quest = frame(0x35C)
  let chat = frame(0x1C3)
  let own = fn(kind_of_frame: Frame) {
    // The frames the character makes by itself: a timer-driven quest frame, a chat frame.
    fn(barrier: Barrier) {
      barrier.own_frames(barrier:, frames: [kind_of_frame])
    }
  }
  let #(sent, revision) = barrier.sent(barrier: fresh(), kind: LevelKind)
  assert revision == 1 as "the first Level is revision 1"
  // Before the Level is sent a frame goes out at once.
  let #(_, now) = own(quest)(fresh())
  assert now == [quest] as "no level waits: the frame is written at once"
  // After the Level is sent and before its Applied: held, in order.
  let #(held, now) = own(quest)(sent)
  assert now == [] as "a timer-driven quest frame waits for the Applied"
  let #(held, now) = own(chat)(held)
  assert now == [] as "a chat frame waits too"
  // A client intent decided in the window waits as well, with no copy of its own.
  let #(held, released) =
    barrier.intent_decided(barrier: held, seq: 4, waits: [], frames: [
      frame(0x569),
    ])
  assert released == nothing
    as "a client intent's frames wait for the Level's Applied"
  // The Level's Applied releases the held frames in order, then the intent's Settled.
  let #(open, released) =
    barrier.applied(barrier: held, kind: LevelKind, revision: 1)
  assert released
    == Release(frames: [quest, chat], settled: Some(Settled(4, [frame(0x569)])))
    as "after the Applied: the held frames oldest first, then the Settled"
  let #(_, now) = own(quest)(open)
  assert now == [quest] as "after the Applied frames go out at once again"
  // A second Level sent before the first is applied moves the wait: the first Applied
  // releases nothing, the second does.
  let #(twice, second) = barrier.sent(barrier: sent, kind: LevelKind)
  assert second == 2
  let #(twice, _) = own(quest)(twice)
  let #(twice, released) =
    barrier.applied(barrier: twice, kind: LevelKind, revision: 1)
  assert released == nothing as "Applied 1 does not end the wait on revision 2"
  let #(_, released) =
    barrier.applied(barrier: twice, kind: LevelKind, revision: 2)
  assert released == Release(frames: [quest], settled: None)
    as "Applied 2 releases what was held"
  // A copy of another kind is no level wait: a bars copy holds no frame.
  let #(bars, _) = barrier.sent(barrier: fresh(), kind: BarsKind)
  let #(_, now) = own(chat)(bars)
  assert now == [chat] as "only a Level holds the character's own frames"
}

// ---- 4. the level message carries the character's frames in the client's order ----

fn a_spellslinger_at(level level: Int) -> #(Player, Rules) {
  driver.a_character_of(class_id: limited.spellslinger, level:)
}

fn a_pick_of_amps() -> intent_character.Intent {
  intent_character.ActionSetSaved(
    save: character_intent_support.action_set_save(
      body: limited.amps_body(class_id: limited.spellslinger, amp_ids: [
        259,
        220,
        221,
        222,
      ]),
    ),
  )
}

fn is_log(out: Out) -> Bool {
  case out {
    Log(..) -> True
    _ -> False
  }
}

/// What a `Level` copy carries, as the frame ids and the level: the character's frames before
/// the unit's 0x938 and after it.
fn level_copy(out: Out) -> #(Int, Int, List(Int), List(Int)) {
  let assert ToUnit(unit_message.Copy(
    revision:,
    change: LevelChanged(level:, after_stat:, ..),
    before:,
    ..,
  )) = out
    as "a level copy"
  #(
    revision,
    level,
    cast_support.ids(frames: before),
    cast_support.ids(frames: after_stat),
  )
}

pub fn the_level_message_carries_the_characters_frames_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_medic_at(level: 3)
  let gain = fn(effects, level) {
    character_message.Credited(credited: Credited(
      progress: Progress(experience: 3000, level:, rest_experience: 0),
      effects:,
    ))
  }
  // A gain that makes no rise sends no level message: the 0x1ac goes to the link.
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain([GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7)], 3),
    )
  let assert [ToLink(link_message.Frames(frames))] = outs
    as "a gain with no rise is the character's frame alone, and no copy"
  assert cast_support.ids(frames: frames) == [0x01AC]
  assert state.experience == 3000 as "the experience is the character's"
  // A rise from 3 to 4 gives a Medic Fissure: 0x1ac first (before the unit's 0x938), then the
  // ability and its book entry after it (the wire test's order: 0x1ac, 0x938, 0x111, 0x1a0).
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7), LevelRose(level: 4)],
        4,
      ),
    )
  let assert [one] = outs as "one message for the rise"
  assert level_copy(one) == #(1, 4, [0x01AC], [0x0111, 0x01A0])
    as "revision 1: 0x1ac before the level, then 0x111 and 0x1a0 after it, then the unit's bases"
  let assert ToUnit(unit_message.Copy(
    change: LevelChanged(gear: geared, gear_revision:, ..),
    ..,
  )) = one
    as "a level copy"
  assert geared
    == gear.of_items(
      tables: rules.tables,
      items: entered.character.items,
      level: 4,
    )
    as "the gear the level copy carries is what the worn items give at the new level"
  assert gear_revision == 1
    as "the gear follows the level with the next revision of its own"
  assert state.loaded.level == 4 as "the level is the character's"
  // A rise to 10 sends the points (0x169, the client's re-read after 0x938).
  let #(ten, rules_ten) = driver.a_medic_at(level: 9)
  let #(_, outs) =
    character_rule.step(
      state: ten.character,
      rules: rules_ten,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, rest: 0, kind: 3, unit_id: 0), LevelRose(level: 10)],
        10,
      ),
    )
  let assert [rise] = outs
  let #(_, level, before, after) = level_copy(rise)
  assert level == 10
  assert before == [0x01AC]
  assert list.take(after, 1) == [0x0169]
    as "XpPerLevel.abilityPointsPerLevel: the rise to 10 gives the first point (the wire test of the rise)"
  // Two rises in a row: the second copy is revision 2, and the first Applied does not
  // release what the character holds.
  let #(after_one, _) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7), LevelRose(level: 4)],
        4,
      ),
    )
  let #(_, outs) =
    character_rule.step(
      state: after_one,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7), LevelRose(level: 5)],
        5,
      ),
    )
  let assert [two] = outs
  let #(revision, level, before, _) = level_copy(two)
  assert #(revision, level, before) == #(2, 5, [0x01AC])
    as "the second rise is revision 2, with its own 0x1ac"
  // A command's gain comes in as `Credited` as a kill's does: the same message.
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: gain(
        [
          GainSent(gain: 1000, rest: 0, kind: 6, unit_id: 0),
          LevelRose(level: 4),
        ],
        4,
      ),
    )
  let assert [command] = outs
  assert level_copy(command).2 == [0x01AC]
    as "a command's gain: 0x1ac with kind of the command"
  // A kill's credit from the attached unit is a gain; from another unit it is dropped.
  let credit =
    Credit(
      unit_id: 7,
      creature_id: Creature2Id(73_464),
      faction_id: Faction2Id(0),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms: 60_000,
      share: kill_credit_support.paid_in_full(),
      checklist_index: 0,
    )
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Event(
        from: entered.unit.address,
        facts: facts_support.none(),
        event: character_message.Killed(credit:),
      ),
    )
  let assert [ToLink(link_message.Frames(killed))] = outs
    as "a kill of the attached unit gives 0x1ac"
  assert cast_support.ids(frames: killed) == [0x01AC]
  let #(unchanged, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Event(
        from: map_support.address(number: 99),
        facts: facts_support.none(),
        event: character_message.Killed(credit:),
      ),
    )
  assert unchanged == entered.character
    as "a kill told by another unit changes nothing"
  assert list.all(outs, is_log)
}

// ---- the ability builder: the answer rides in the copy, an unchanged save settles at once ----

/// The rotations the level copy of `out` carries after the level message.
fn rotations_after_the_level(
  out: Out,
) -> List(reward_rotation_message.RewardRotation) {
  let assert ToUnit(unit_message.Copy(change: LevelChanged(after_stat:, ..), ..)) =
    out
    as "a level copy"
  list.filter(after_stat, fn(frame) {
    frame.message_id == reward_rotation_message.message_id
  })
  |> list.map(fn(frame) {
    let assert Ok(told) = reward_rotation_message.decode(frame.body)
      as "the 0x07CA decodes"
    told
  })
}

pub fn a_level_that_first_opens_the_pool_puts_the_rotation_after_the_level_message_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // Every RewardRotationEssence row has minPlayerLevel 50, so the pool opens at level 50 and a
  // character that held no rotation (the client lists none below it) needs it told then.
  let rise = fn(from, to) {
    let #(entered, rules) = driver.a_medic_at(level: from)
    let #(_, outs) =
      character_rule.step(
        state: entered.character,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Credited(
          credited: Credited(
            progress: Progress(experience: 3000, level: to, rest_experience: 0),
            effects: [
              GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7),
              LevelRose(level: to),
            ],
          ),
        ),
      )
    let assert [copy] = outs as "one message for the rise"
    rotations_after_the_level(copy)
  }
  // The rises, how many rotations each puts after the level message, and why.
  [
    #(49, 50, 1, "49 to 50 first opens the pool"),
    #(47, 52, 1, "a jump from 47 to 52 opens it once"),
    #(50, 51, 0, "50 to 51: the pool was open, the client holds the rotation"),
    #(48, 49, 0, "48 to 49: the pool is still empty"),
  ]
  |> list.each(fn(row) {
    let #(from, to, expected, why) = row
    let told = rise(from, to)
    assert list.length(told) == expected as why
    list.each(told, fn(rotation) {
      assert list.map(rotation.entries, fn(entry) { entry.content_id })
        == [41, 42, 43, 44]
        as { why <> ": one entry for each content of type 2" }
      assert list.all(rotation.entries, fn(entry) { entry.kind == 2 })
        as { why <> ": each entry is a RewardRotationEssence row" }
    })
  })
}

pub fn a_rise_after_the_told_period_ended_sends_no_rotation_because_the_reset_timer_sends_the_next_day_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_medic_at(level: 49)
  assert quest_log.told_reset(log: entered.character.quests) > 0
    as "the entry told the quest log, so the reset the rotation names is not 0"
  let at_entry = world_entry_support.now()
  // Two days on: the told reset's period has ended, and the reset timer has not yet told the next.
  let later =
    step.Now(..at_entry, filetime: at_entry.filetime + 2 * 86_400 * 10_000_000)
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: later,
      message: character_message.Credited(
        credited: Credited(
          progress: Progress(experience: 3000, level: 50, rest_experience: 0),
          effects: [
            GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7),
            LevelRose(level: 50),
          ],
        ),
      ),
    )
  let assert [copy] = outs as "one message for the rise"
  assert rotations_after_the_level(copy) == []
    as "the entry id is the told reset, whose period ended, so no time is left and the reset timer's frame is the only one for the new day (no second essence entry)"
}

pub fn a_save_that_changes_the_bars_sends_a_copy_with_the_answer_and_one_that_does_not_settles_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = a_spellslinger_at(level: 10)
  let #(state, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: a_pick_of_amps(),
        facts: facts_support.none(),
      ),
    )
  let assert [
    ToUnit(unit_message.Copy(
      revision: 1,
      change: BarsChanged(bars:),
      before:,
      ..,
    )),
  ] = outs
    as "the pick changes the held AMPs: one copy of the bars"
  assert bars.held_amps
    == [
      EldanAugmentationId(220),
      EldanAugmentationId(221),
      EldanAugmentationId(222),
      EldanAugmentationId(259),
    ]
    as "the AMPs, ascending (the existing builder test)"
  assert cast_support.ids(frames: before)
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
    as "the answer is in the copy, before the unit's standing spells (the existing builder test's order)"
  // The same save again changes no bars: the answer settles the intent at once.
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 2,
        intent: a_pick_of_amps(),
        facts: facts_support.none(),
      ),
    )
  let assert [ToLink(link_message.Settled(seq: 2, frames:))] = outs
    as "no copy: Settled at once, with the answer"
  assert cast_support.ids(frames: frames)
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
}

/// The Spellslinger's gated ability (SpellLevel 1101, Spell4Base 23274, level 16) and the AMPs
/// that make it available: 196 and the 11 power of category 3's tiers 0 and 1 it needs.
const gated_ability = 23_274

const gating_amps = [178, 182, 183, 184, 185, 196]

/// The frames the answer to a save of the class's own bar and these AMPs carries before the
/// copy, for a Spellslinger of level 50.
fn answer_to_amps(amp_ids amp_ids: List(Int)) -> List(Frame) {
  let #(entered, rules) = a_spellslinger_at(level: 50)
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: intent_character.ActionSetSaved(
          save: character_intent_support.action_set_save(
            body: limited.amps_body(class_id: limited.spellslinger, amp_ids:),
          ),
        ),
        facts: facts_support.none(),
      ),
    )
  case outs {
    [ToUnit(unit_message.Copy(before:, ..))] -> before
    [ToLink(link_message.Settled(frames:, ..))] -> frames
    _ -> panic as "a save is answered by one copy or one settled intent"
  }
}

pub fn an_accepted_save_that_makes_a_gated_ability_available_sends_its_tier_frame_after_the_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let answer = answer_to_amps(amp_ids: gating_amps)
  assert cast_support.ids(frames: answer)
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
    as "the tier frame follows the answer and the AMPs follow the tier frame"
  let tiers =
    ability_book_support.tiers_in(frames: answer)
    |> list.filter(fn(tier) {
      tier.spell4_base_id == gated_ability && tier.action_set_index == 0
    })
  assert list.map(tiers, fn(tier) { tier.tier }) == [1]
    as "the gated ability is in the active set's tiers at tier 1, so the client's builder offers it (a guess: no recording holds the order of an AMP unlock)"
}

pub fn an_accepted_save_that_picks_no_amp_gating_an_ability_sends_the_tier_frame_with_that_ability_at_tier_0_test() -> Nil {
  use <- owned_test.run(10_000)
  // Every accepted save answers with the book's tiers (0x01A0): a save that picks none of the
  // AMPs that gate abilities sends them with each gated ability at tier 0, which the client's
  // builder draws locked.
  let answer = answer_to_amps(amp_ids: [182, 183, 184])
  assert cast_support.ids(frames: answer)
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
  let tiers =
    ability_book_support.tiers_in(frames: answer)
    |> list.filter(fn(tier) {
      tier.spell4_base_id == gated_ability && tier.action_set_index == 0
    })
  assert list.map(tiers, fn(tier) { tier.tier }) == [0]
    as "the gated ability stays at tier 0 while 196 is not picked"
}

// ---- part 7a2: the save, the asks, the unattached senders, the events during an ask ----

fn the_unit_reports(
  revision revision: Int,
  at place: start_place.Place,
  health health: Int,
) -> unit_report.Report {
  unit_report.Report(revision:, place:, health: Some(health))
}

fn moved_to(place place: start_place.Place, x x: Float) -> start_place.Place {
  start_place.moved(
    place:,
    x:,
    y: start_place.y(place),
    z: start_place.z(place),
  )
}

/// The character as the map's answer to a join leaves it: attached to the unit `address`, its
/// entry place the first report held (`world_entry.joined`), then `character_rule.attached`.
fn attached(
  state state: character.State,
  address address: unit_address.UnitAddress,
  report report: unit_report.Report,
) -> #(character.State, List(Out)) {
  character_rule.attached(
    state: character.State(..state, unit: address, report: Some(report)),
  )
}

/// What a save row expects of its last message.
type Saves {
  /// One statement saves the report's place and health, numbered `sequence`, then `then`;
  /// `warned` says a warning line comes first.
  SavesReport(
    sequence: Int,
    report: unit_report.Report,
    then: after_save.AfterSave,
    warned: Bool,
  )
  /// Dropped with one debug line: nothing is saved and nothing changes.
  Dropped
}

pub fn the_save_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let other = map_support.address(number: 99)
  let here = entered.unit.entered_at
  let there = moved_to(place: here, x: 100.0)
  let elsewhere = moved_to(place: here, x: 200.0)
  let first = the_unit_reports(revision: 1, at: there, health: 90)
  let entry =
    unit_report.Report(
      revision: 0,
      place: here,
      health: Some(player_life.saved_health(life: entered.unit.life)),
    )
  let pull = character_message.Timer(timer: character_message.SaveTimer)
  let reported = fn(from, request, report) {
    character_message.Reported(from:, request:, report:)
  }
  let answered =
    character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForMove(
        answer: store.PlaceSaved,
      )),
    )
  let lost = after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  // The messages before the last, the last, and what it does. Source: Design 4.4, 4.7, 4.8.
  let rows = [
    #(
      "a report that names the request and comes from the attached unit is saved",
      [pull],
      reported(unit, 1, first),
      SavesReport(1, first, after_save.Playing, False),
    ),
    #(
      "another request id is dropped",
      [pull],
      reported(unit, 2, first),
      Dropped,
    ),
    #(
      "another unit's address is dropped",
      [pull],
      reported(other, 1, first),
      Dropped,
    ),
    #(
      "a report with no request out is dropped",
      [],
      reported(unit, 1, first),
      Dropped,
    ),
    #(
      "a revision that is not above the held one is dropped",
      [pull, reported(unit, 1, first), answered, pull],
      reported(
        unit,
        2,
        the_unit_reports(revision: 1, at: elsewhere, health: 50),
      ),
      Dropped,
    ),
    #(
      "a health change with no move is above the held revision and is saved",
      [pull, reported(unit, 1, first), answered, pull],
      reported(unit, 2, the_unit_reports(revision: 2, at: there, health: 40)),
      SavesReport(
        2,
        the_unit_reports(revision: 2, at: there, health: 40),
        after_save.Playing,
        False,
      ),
    ),
    #(
      "the deadline passed saves the last report held, with a warning",
      [pull, reported(unit, 1, first), answered, pull],
      character_message.ReportLate(request: 2),
      SavesReport(2, first, after_save.Playing, True),
    ),
    #(
      "the deadline passed before the unit ever reported saves the place it entered at",
      [pull],
      character_message.ReportLate(request: 1),
      SavesReport(1, entry, after_save.Playing, True),
    ),
    #(
      "the deadline of another request is dropped",
      [pull],
      character_message.ReportLate(request: 7),
      Dropped,
    ),
    #(
      "a final report on camp is saved, then the camp goes on",
      [],
      character_message.Camped(from: unit, report: first),
      SavesReport(1, first, after_save.Camped, False),
    ),
    #(
      "a final report on the map's end is saved, then the connection ends with reason 8",
      [],
      character_message.MapEnded(from: unit, report: first),
      SavesReport(1, first, lost, True),
    ),
    #(
      "the unit ended unexpectedly: the last report held is saved, then reason 8",
      [pull, reported(unit, 1, first), answered],
      driver.unit_ended(unit),
      SavesReport(2, first, lost, True),
    ),
    #(
      "the unit ended unexpectedly before any report: the place it entered at is saved, reason 8",
      [],
      driver.unit_ended(unit),
      SavesReport(1, entry, lost, True),
    ),
    #(
      "a final report from another unit is dropped",
      [],
      character_message.Camped(from: other, report: first),
      Dropped,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, before, last, expected) = row
    let #(held, _) =
      driver.steps(state: entered.character, rules:, messages: before)
    let #(after, outs) = driver.steps(state: held, rules:, messages: [last])
    // The deadline of the pull an answer ends is cancelled first: `a_pull_starts_the_report_deadline_and_an_answer_cancels_it_test`.
    let outs =
      list.filter(outs, fn(out) {
        case out {
          character_out.CancelsReportDeadline(..) -> False
          _ -> True
        }
      })
    case expected {
      Dropped -> {
        let assert [Log(level: LogDebug, ..)] = outs as name
        assert after.report == held.report && after.asking == held.asking
          as name
      }
      SavesReport(sequence:, report:, then:, warned:) -> {
        let asked = case warned, outs {
          True, [Log(level: LogWarning, ..), asked] -> asked
          False, [asked] -> asked
          _, _ -> panic as name
        }
        let assert Ask(
          request: store.Move(store.SavePlace(
            account_id:,
            character_id:,
            session_epoch:,
            save_sequence:,
            place:,
            health:,
            experience:,
            level:,
            ..,
          )),
          kind: asking,
        ) = asked
          as name
        assert #(account_id, character_id)
          == #(AccountId(7), store.character_id(42))
          as name
        assert session_epoch == held.saves.session_epoch as name
        assert save_sequence == sequence as name
        assert #(place, health) == #(report.place, report.health) as name
        assert #(experience, level) == #(held.experience, held.loaded.level)
          as "the character's own columns ride in the same statement"
        assert asking == character_ask.SavingPlace(then:) as name
        assert after.asking == Some(asking)
          && after.report == Some(report)
          && after.pulling == None
          as "the ask is held, the report is the newest taken, no report is waited for"
      }
    }
  })
}

pub fn a_character_that_holds_no_report_saves_nothing_when_the_unit_is_late_or_ends_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let bare = character.State(..entered.character, report: None)
  let lost = after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  let pull = character_message.Timer(timer: character_message.SaveTimer)
  let #(_, outs) =
    driver.steps(state: bare, rules:, messages: [
      pull,
      character_message.ReportLate(request: 1),
    ])
  let assert [Log(level: LogWarning, ..), SaveDone(then: after_save.Playing)] =
    outs
    as "a late unit that never reported: nothing is saved, a warning says so, the player goes on"
  let #(after, outs) =
    driver.steps(state: bare, rules:, messages: [
      driver.unit_ended(entered.unit.address),
    ])
  let assert [Log(level: LogWarning, ..), SaveDone(then: done)] = outs
    as "a unit that ended before any report: nothing is saved"
  assert done == lost && after.pulling == None
}

/// A save's answer that comes after the connection noted the stop is read as any answer is: the
/// rule has no stop input, so the place the store kept ends each save kind the same way. A
/// `Leaving` and a `Playing` save end with `SaveDone`; a camp's save goes on to the map's leave,
/// which the shell does not send while stopping, and its `StoppedWaiting` answer ends the host.
/// A save that changed nothing or that the database refused ends without a retry: completion is
/// not persistence, and the line says which. No row asks the store again. The test does not
/// model the stop: the rule takes no exit, so each row gives the answer alone, the same input
/// whether a stop came before it or not; the stop's part is the shell's (`ask_test`,
/// `game_wire_stop_save_test`).
pub fn a_save_answered_after_a_stop_ends_each_kind_cleanly_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let leaving =
    after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  let leave = character_ask.LeavingMap(then: character_ask.ToCharacterSelect)
  let ends = fn(then) {
    case then {
      after_save.Camped -> #(
        AskMap(
          message: map_message.Leave(unit: entered.character.unit),
          kind: leave,
        ),
        Some(leave),
      )
      after_save.Playing | after_save.Leaving(..) | after_save.Rejoining(..) -> #(
        SaveDone(then:),
        None,
      )
    }
  }
  // The answer, and the lines it says: none for a save, a note for nothing changed, a fault for
  // a refusal. Source: `character_ask.saved`.
  let answers = [
    #("a saved place", store.PlaceSaved, []),
    #("nothing saved", store.NothingSaved, [LogInfo]),
    #("a refused place", store.PlaceRefused(constraint: "c"), [LogError]),
  ]
  let kinds = [
    #("a periodic save", after_save.Playing),
    #("an end save", leaving),
    #("a camp save", after_save.Camped),
  ]
  list.each(kinds, fn(kind) {
    let #(kind_name, then) = kind
    list.each(answers, fn(row) {
      let #(answer_name, answer, lines) = row
      let name = kind_name <> " answered with " <> answer_name
      let #(after, outs) =
        driver.steps(
          state: State(
            ..entered.character,
            asking: Some(character_ask.SavingPlace(then:)),
          ),
          rules:,
          messages: [
            character_message.Answered(
              outcome: character_ask.Answered(answer: store.ForMove(answer:)),
            ),
          ],
        )
      let #(ending, asking) = ends(then)
      let levels =
        list.filter_map(outs, fn(out) {
          case out {
            Log(level:, ..) -> Ok(level)
            _ -> Error(Nil)
          }
        })
      let rest = list.filter(outs, fn(out) { !is_log(out) })
      // A refusal of a periodic, an end or a camp save also says the place was not saved
      // (`save_retry.decide` gives up).
      let lines = case answer, then {
        store.PlaceRefused(..), after_save.Playing
        | store.PlaceRefused(..), after_save.Leaving(..)
        | store.PlaceRefused(..), after_save.Camped
        -> list.append(lines, [LogWarning])
        _, _ -> lines
      }
      assert levels == lines as { name <> ": the lines the answer says" }
      assert rest == [ending] as { name <> ": one end, and nothing after it" }
      assert !list.any(outs, is_ask)
        as { name <> ": the store is not asked again" }
      assert after.asking == asking
        as { name <> ": what the character waits for" }
      case then {
        after_save.Camped -> {
          let #(_, outs) =
            driver.steps(state: after, rules:, messages: [
              character_message.Answered(outcome: character_ask.StoppedWaiting),
            ])
          assert outs == [character_out.StopsWaiting]
            as { name <> ": the stopped leave ends the host" }
        }
        after_save.Playing
        | after_save.Leaving(..)
        | after_save.Rejoining(..) -> Nil
      }
    })
  })
}

// ---- the ask table ----

/// What the table makes of the store's answer of the items for a kind of ask of the items: the
/// kind's own data goes with the answer, so the rule that reads it never matches the kind again.
fn items_reading(
  kind kind: character_ask.Kind,
  answer answer: store.ItemsAnswer,
) -> character_ask.Next {
  character_ask.ReadStore(reading: case kind {
    character_ask.TurningIn(turn_in:, facts:, seq:) ->
      character_ask.ForQuest(character_ask.ReadTurnIn(
        turn_in:,
        facts:,
        seq:,
        answer:,
      ))
    character_ask.MovingItem(moving:, facts:, seq:) ->
      character_ask.ForItem(character_ask.ReadMovingItem(
        moving:,
        facts:,
        seq:,
        answer:,
      ))
    character_ask.Buying(purchase:, facts:, seq:) ->
      character_ask.ForVendor(character_ask.ReadBuying(
        purchase:,
        facts:,
        seq:,
        answer:,
      ))
    character_ask.Selling(sale:, facts:, seq:) ->
      character_ask.ForVendor(character_ask.ReadSelling(
        sale:,
        facts:,
        seq:,
        answer:,
      ))
    character_ask.Granting(grant:) ->
      character_ask.ForCurrency(character_ask.ReadGranting(grant:, answer:))
    character_ask.Spending(ref:, item:, spend:, facts:, gives:) ->
      character_ask.ForItem(character_ask.ReadSpending(
        ref:,
        item:,
        spend:,
        facts:,
        gives:,
        answer:,
      ))
    character_ask.Unlocking(unlock:, seq:) ->
      character_ask.ForPath(character_ask.ReadUnlocking(unlock:, seq:, answer:))
    character_ask.Changing(change:, seq:, place:) ->
      character_ask.ForPath(character_ask.ReadChanging(
        change:,
        seq:,
        place:,
        answer:,
      ))
    _ -> panic as "a kind of ask that asks the store for the items"
  })
}

/// Every kind of ask of the held items and the currency, by name: the delete, move, split and
/// merge of a held item, the buy, buy back, sale and sale of every junk stack of a vendor, and the
/// currency a development command sets.
fn item_asks() -> List(#(String, character_ask.Kind)) {
  let held = a_bag_item()
  let moving =
    character_ask.MovingItem(
      moving: inventory.Moving(
        guid: held.item_guid,
        change: inventory.Deleted(item: held, by: inventory.RemovedByPlayer),
        items: [held],
      ),
      facts: facts_support.none(),
      seq: Some(3),
    )
  let buying =
    character_ask.Buying(
      purchase: vendor_purchase.Purchase(
        kind: vendor_purchase.Bought,
        unit_id: 7,
        item2_id: Item2Id(91_747),
        reuse_item_guid: None,
        items_bought: 1,
        cost: 5,
        currency_type_id: 1,
        held: 100,
        grow: [],
        make: [],
        satchel: [],
      ),
      facts: facts_support.none(),
      seq: Some(4),
    )
  let selling =
    character_ask.Selling(
      sale: vendor_sale.Sale(
        unit_id: 7,
        first: vendor_sale.SoldItem(
          item_guid: 5,
          item2_id: Item2Id(91_747),
          location: 1,
          held_count: 2,
          sold_count: 2,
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
  let granting =
    character_ask.Granting(grant: dev_command.Grant(
      currency_type_id: 1,
      held: 5,
    ))
  let granting_account =
    character_ask.Granting(grant: dev_command.AccountGrant(
      account_currency_type_id: 9,
      held: 5,
    ))
  let a_move = fn(change) {
    character_ask.MovingItem(
      moving: inventory.Moving(guid: held.item_guid, change:, items: [held]),
      facts: facts_support.none(),
      seq: Some(3),
    )
  }
  let character_ask.Buying(purchase: bought, ..) = buying
  let buying_back =
    character_ask.Buying(
      purchase: vendor_purchase.Purchase(
        ..bought,
        kind: vendor_purchase.BoughtBack(buyback_id: 3, item_guid: 6),
      ),
      facts: facts_support.none(),
      seq: Some(4),
    )
  let selling_junk =
    character_ask.Selling(
      sale: vendor_sale.Sale(
        unit_id: 7,
        first: vendor_sale.SoldItem(
          item_guid: 5,
          item2_id: Item2Id(91_747),
          location: 1,
          held_count: 2,
          sold_count: 2,
          paid: 12,
        ),
        rest: [
          vendor_sale.SoldItem(
            item_guid: 6,
            item2_id: Item2Id(91_748),
            location: 1,
            held_count: 3,
            sold_count: 3,
            paid: 8,
          ),
        ],
        currency_type_id: 1,
        held: 100,
        after: 120,
      ),
      facts: facts_support.none(),
      seq: 5,
    )
  let spending =
    character_ask.Spending(
      ref: 1,
      item: held,
      spend: item_charge.Gone,
      facts: facts_support.none(),
      gives: item_gives.nothing,
    )
  let unlocking =
    character_ask.Unlocking(
      unlock: path_window.Unlock(
        held_paths: 0b0001,
        paths_after: 0b0101,
        held: 100,
        after: 40,
      ),
      seq: 6,
    )
  let changing =
    character_ask.Changing(
      change: path_window.Change(
        held_path: 0,
        path_after: 1,
        unlocked_paths: 0b0011,
        held_changed_at: None,
        changed_at_after: 1_000_000,
        fee: 10,
        held: 100,
        after: 90,
      ),
      seq: 7,
      place: game_connection_support.entry_place(),
    )
  [
    #("a delete", moving),
    #("a move", a_move(inventory.Moved(moves: [], moved: []))),
    #(
      "a split",
      a_move(inventory.Split(
        source: held,
        count: 1,
        to: store.ItemPlace(location: 1, bag_index: 5),
      )),
    ),
    #("a merge", a_move(inventory.Merged(source: held, target: held, count: 1))),
    #("a buy", buying),
    #("a buy back", buying_back),
    #("a sale", selling),
    #("a sale of every junk stack", selling_junk),
    #("a currency set", granting),
    #("an account currency set", granting_account),
    #("a spend", spending),
    #("a path unlock", unlocking),
    #("a path change", changing),
  ]
}

pub fn each_character_ask_ends_by_its_row_for_each_outcome_test() -> Nil {
  use <- owned_test.run(10_000)
  let credited =
    Credited(
      progress: Progress(experience: 0, level: 1, rest_experience: 0),
      effects: [],
    )
  let assert Ok(log) =
    quest_log.from_rows(rows: [], tables: character_tables.shared())
  let turn_in =
    quest_turn_in.TurnIn(
      source: quest_turn_in.OfQuest(10_520),
      log:,
      credited:,
      credits_held: 0,
      credits_after: 0,
      currencies: [],
      placed: [],
      gains: [],
      account_currencies: [],
      tradeskills: [],
      achievements: [],
      track_points: None,
    )
  let turning =
    character_ask.TurningIn(turn_in:, facts: facts_support.none(), seq: Some(3))
  let saving = fn(then) { character_ask.SavingPlace(then:) }
  let items = fn(answer) {
    character_ask.Answered(answer: store.ForItems(answer:))
  }
  let moves = fn(answer) {
    character_ask.Answered(answer: store.ForMove(answer:))
  }
  let lost = fn(why) {
    character_ask.Ended(character_ask.Lost(
      text: "the turn-in of quest 10520: " <> why,
    ))
  }
  let warns = fn(outcome) {
    character_ask.SaveUnanswered(outcome:, saved: character_ask.NotSaved)
  }
  let unknown = fn(outcome) {
    character_ask.SaveUnanswered(outcome:, saved: character_ask.MaybeSaved)
  }
  let leaving =
    after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  // kind, outcome, what the ask does next. Source: Design 4.8, 4.9; the failure table of
  // `game_connection_quest_turn_in_test`, and `game_connection_save_test` for the save.
  let rows = [
    #(
      "a turn-in saved",
      turning,
      items(store.TurnedIn(credits: 0, made: [], account_currencies: [])),
      items_reading(
        turning,
        store.TurnedIn(credits: 0, made: [], account_currencies: []),
      ),
    ),
    #(
      "a turn-in the store did not save",
      turning,
      items(store.ItemsNotSaved),
      items_reading(turning, store.ItemsNotSaved),
    ),
    #(
      "a turn-in the database refused",
      turning,
      items(store.SaveRefused(constraint: "c")),
      items_reading(turning, store.SaveRefused(constraint: "c")),
    ),
    #(
      "a turn-in with the store unavailable discards the pending work",
      turning,
      character_ask.Answered(answer: store.Unavailable),
      lost("the store is unavailable"),
    ),
    #(
      "a turn-in with the store not running",
      turning,
      character_ask.NotRunning,
      lost("the store was not running"),
    ),
    #(
      "a turn-in whose store ended before it answered",
      turning,
      character_ask.EndedBeforeAnswer,
      lost("the store ended before it answered"),
    ),
    #(
      "a turn-in with no answer in time is unknown, so nothing is saved",
      turning,
      character_ask.NoAnswerInTime,
      lost("the store gave no answer in time"),
    ),
    #(
      "a turn-in met by the server stopping",
      turning,
      character_ask.StoppedWaiting,
      character_ask.Ended(character_ask.Stopped),
    ),
    #(
      "a turn-in answered by a process it did not ask",
      turning,
      character_ask.Misdirected,
      character_ask.Ended(character_ask.NotAsked(
        text: "the turn-in of quest 10520: the answer is none a turn-in asked for",
      )),
    ),
    #(
      "a turn-in answered with a save's answer",
      turning,
      moves(store.PlaceSaved),
      character_ask.Ended(character_ask.NotAsked(
        text: "the turn-in of quest 10520: the answer is none a turn-in asked for",
      )),
    ),
    #(
      "a save answered",
      saving(after_save.Playing),
      moves(store.PlaceSaved),
      character_ask.ReadStore(
        reading: character_ask.ForSave(character_ask.ReadSave(
          then: after_save.Playing,
          answer: store.PlaceSaved,
        )),
      ),
    ),
    #(
      "a save with the store unavailable goes on",
      saving(after_save.Playing),
      character_ask.Answered(answer: store.Unavailable),
      warns(save_retry.Unavailable),
    ),
    #(
      "a save with no answer in time goes on, and says it may have been kept",
      saving(after_save.Playing),
      character_ask.NoAnswerInTime,
      unknown(save_retry.NoAnswerInTime),
    ),
    #(
      "a save whose store was not running goes on",
      saving(leaving),
      character_ask.NotRunning,
      warns(save_retry.NotRunning),
    ),
    #(
      "a camp's save whose store ended goes on",
      saving(after_save.Camped),
      character_ask.EndedBeforeAnswer,
      warns(save_retry.EndedBeforeAnswer),
    ),
    #(
      "a save met by the server stopping",
      saving(after_save.Playing),
      character_ask.StoppedWaiting,
      warns(save_retry.StoppedWaiting),
    ),
    #(
      "a save answered with an item answer",
      saving(after_save.Playing),
      items(store.ItemsSaved),
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none a save of the player's place asked for",
      )),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, kind, outcome, expected) = row
    assert character_ask.next(kind:, outcome:) == expected as name
  })
  // The item asks: each with its own words for what was not done and for the answer it did not
  // ask for. A store that gave no answer ends the connection with the player's place saved
  // (`inventory.answered`, `vendor_trade.answered`); a store that refused or did not save is
  // the kind's own rule to read. Source: `game_connection_inventory_test`, `vendor_purchase_test`,
  // `vendor_sale_test` and `game_connection_dev_command_test`, whose lines these are.
  let asks = item_asks()
  let ask = fn(name) {
    let assert Ok(kind) = list.key_find(asks, name)
    kind
  }
  // kind, what the log says was not done, the answer's name, and the store's own answer.
  let item_kinds = [
    #(
      "a delete",
      ask("a delete"),
      "the item was not deleted",
      "an item change",
      store.ItemsSaved,
    ),
    #(
      "a move",
      ask("a move"),
      "the item was not moved",
      "an item change",
      store.ItemsSaved,
    ),
    #(
      "a split",
      ask("a split"),
      "the stack was not split",
      "an item change",
      store.ItemsSaved,
    ),
    #(
      "a merge",
      ask("a merge"),
      "the stacks were not merged",
      "an item change",
      store.ItemsSaved,
    ),
    #(
      "a buy",
      ask("a buy"),
      "the purchase of 1 of Item2 91747 for 5 of currency type 1 was not saved",
      "a buy",
      store.Bought(amount: 95, made: []),
    ),
    #(
      "a buy back",
      ask("a buy back"),
      "the buy back of entry 3, 1 of Item2 91747 for 5 of currency type 1 was not saved",
      "a buy",
      store.Bought(amount: 95, made: []),
    ),
    #(
      "a sale",
      ask("a sale"),
      "the sale of 2 of Item2 91747 for 12 of currency type 1 was not saved",
      "a sale",
      store.Sold(amount: 112, words: []),
    ),
    #(
      "a sale of every junk stack",
      ask("a sale of every junk stack"),
      "the sale of 2 of Item2 91747, 3 of Item2 91748 for 20 of currency type 1 was not saved",
      "a sale",
      store.Sold(amount: 120, words: []),
    ),
    #(
      "a currency set",
      ask("a currency set"),
      "dev command !currency 1",
      "a currency set",
      store.CurrencySet(amount: 9),
    ),
    #(
      "an account currency set",
      ask("an account currency set"),
      "dev command !currency account 9",
      "a currency set",
      store.CurrencySet(amount: 9),
    ),
    // A spend's store failing ends the connection with the charge unspent and no copy
    // (Design 4.6, the first failure row).
    #(
      "a spend",
      ask("a spend"),
      "the spend of a charge of the item 50",
      "a spend",
      store.ItemsSaved,
    ),
    // A path unlock whose store finds the held mask or total changed, refuses it or does not
    // answer ends the connection with the saved state kept: the next login loads it.
    #(
      "a path unlock",
      ask("a path unlock"),
      "the path unlock to the mask 5",
      "a path unlock",
      store.CurrencySet(amount: 40),
    ),
    // A path change whose store finds the held path, mask, time or total changed, refuses it or
    // does not answer ends the connection the same way.
    #(
      "a path change",
      ask("a path change"),
      "the path change to the path 1",
      "a path change",
      store.CurrencySet(amount: 90),
    ),
  ]
  list.each(item_kinds, fn(entry) {
    let #(name, kind, what, asked, saved) = entry
    let ends = fn(why) {
      character_ask.Ended(character_ask.Lost(text: what <> ": " <> why))
    }
    let rows = [
      #(name <> " saved", items(saved), items_reading(kind, saved)),
      #(
        name <> " the store did not save",
        items(store.ItemsNotSaved),
        items_reading(kind, store.ItemsNotSaved),
      ),
      #(
        name <> " the database refused",
        items(store.SaveRefused(constraint: "c")),
        items_reading(kind, store.SaveRefused(constraint: "c")),
      ),
      #(
        name <> " with the store unavailable ends the connection",
        character_ask.Answered(answer: store.Unavailable),
        ends("the store is unavailable"),
      ),
      #(
        name <> " with the store not running",
        character_ask.NotRunning,
        ends("the store was not running"),
      ),
      #(
        name <> " whose store ended before it answered",
        character_ask.EndedBeforeAnswer,
        ends("the store ended before it answered"),
      ),
      #(
        name <> " with no answer in time",
        character_ask.NoAnswerInTime,
        ends("the store gave no answer in time"),
      ),
      #(
        name <> " met by the server stopping",
        character_ask.StoppedWaiting,
        character_ask.Ended(character_ask.Stopped),
      ),
      #(
        name <> " answered by a process it did not ask",
        character_ask.Misdirected,
        character_ask.Ended(character_ask.NotAsked(
          text: what <> ": the answer is none " <> asked <> " asked for",
        )),
      ),
      #(
        name <> " answered with a save's answer",
        moves(store.PlaceSaved),
        character_ask.Ended(character_ask.NotAsked(
          text: what <> ": the answer is none " <> asked <> " asked for",
        )),
      ),
    ]
    list.each(rows, fn(row) {
      let #(row_name, outcome, expected) = row
      assert character_ask.next(kind:, outcome:) == expected as row_name
    })
  })
  // The asks of the map and of world entry: what main's `summon_answered`, `leave_answered` and
  // `entry_answered` do with each outcome. A map that is not running or ended is a leave that is
  // done and a summon that is "not summoned"; a store answer to a map kind is the server's bug,
  // reason 8. Source: `connection/chat.gleam` `summon_answered`, `connection/world.gleam`
  // `leave_answered` and `entry_answered`, whose texts these are.
  let summoning =
    character_ask.Summoning(creature2_id: Creature2Id(1), level: None)
  let leaving_map =
    character_ask.LeavingMap(then: character_ask.ToCharacterSelect)
  let summoned = character_ask.Mapped(answer: map_message.Summoned(unit_id: 5))
  let refused =
    character_ask.Mapped(answer: map_message.NotSummoned(
      reason: map_message.NoPlayerHere,
    ))
  let left = character_ask.Mapped(answer: map_message.Left)
  let map_rows = [
    #(
      "a summon the map started",
      summoning,
      summoned,
      character_ask.ReadMap(
        character_ask.ForTravelMap(character_ask.ReadSummoned(unit_id: 5)),
      ),
    ),
    #(
      "a summon the map refused",
      summoning,
      refused,
      character_ask.ReadMap(
        character_ask.ForTravelMap(character_ask.ReadNotSummoned(
          reason: map_message.NoPlayerHere,
        )),
      ),
    ),
    #(
      "a summon with the map not running",
      summoning,
      character_ask.NotRunning,
      character_ask.ReadMap(
        character_ask.ForTravelMap(character_ask.NotAnswered(
          text: "the map was not running",
        )),
      ),
    ),
    #(
      "a summon whose map ended before it answered",
      summoning,
      character_ask.EndedBeforeAnswer,
      character_ask.ReadMap(
        character_ask.ForTravelMap(character_ask.NotAnswered(
          text: "the map ended before it answered",
        )),
      ),
    ),
    #(
      "a summon with no answer in time",
      summoning,
      character_ask.NoAnswerInTime,
      character_ask.ReadMap(
        character_ask.ForTravelMap(character_ask.NotAnswered(
          text: "the map gave no answer in time",
        )),
      ),
    ),
    #(
      "a summon met by the server stopping",
      summoning,
      character_ask.StoppedWaiting,
      character_ask.Ended(character_ask.Stopped),
    ),
    #(
      "a summon answered by the store",
      summoning,
      items(store.ItemsSaved),
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none a summon asked for",
      )),
    ),
    #(
      "a summon answered by a process it did not ask",
      summoning,
      character_ask.Misdirected,
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none a summon asked for",
      )),
    ),
    #(
      "a summon answered with a leave's answer",
      summoning,
      left,
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none a summon asked for",
      )),
    ),
    #(
      "a leave the map answered Left",
      leaving_map,
      left,
      character_ask.ReadMap(character_ask.ForTravelMap(character_ask.ReadLeft)),
    ),
    #(
      "a leave with the map not running is done",
      leaving_map,
      character_ask.NotRunning,
      character_ask.ReadMap(character_ask.ForTravelMap(character_ask.NoMapHolds)),
    ),
    #(
      "a leave whose map ended before it answered is done",
      leaving_map,
      character_ask.EndedBeforeAnswer,
      character_ask.ReadMap(character_ask.ForTravelMap(character_ask.NoMapHolds)),
    ),
    #(
      "a leave with no answer in time ends the connection",
      leaving_map,
      character_ask.NoAnswerInTime,
      character_ask.Ended(character_ask.Unanswered(
        text: "the map gave no answer in time",
      )),
    ),
    #(
      "a leave met by the server stopping",
      leaving_map,
      character_ask.StoppedWaiting,
      character_ask.Ended(character_ask.Stopped),
    ),
    #(
      "a leave answered by the store",
      leaving_map,
      items(store.ItemsSaved),
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none the leave of the map asked for",
      )),
    ),
    #(
      "a leave answered with a summon's answer",
      leaving_map,
      summoned,
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none the leave of the map asked for",
      )),
    ),
    #(
      "a load with the store unavailable",
      character_ask.Loading,
      character_ask.Answered(answer: store.Unavailable),
      character_ask.Ended(character_ask.Unanswered(
        text: "the store is unavailable",
      )),
    ),
    #(
      "a load with the store not running",
      character_ask.Loading,
      character_ask.NotRunning,
      character_ask.Ended(character_ask.Unanswered(
        text: "the store was not running",
      )),
    ),
    #(
      "a load whose store ended before it answered",
      character_ask.Loading,
      character_ask.EndedBeforeAnswer,
      character_ask.Ended(character_ask.Unanswered(
        text: "the store ended before it answered",
      )),
    ),
    #(
      "a load with no answer in time",
      character_ask.Loading,
      character_ask.NoAnswerInTime,
      character_ask.Ended(character_ask.Unanswered(
        text: "the store gave no answer in time",
      )),
    ),
    #(
      "a load answered by a process it did not ask",
      character_ask.Loading,
      character_ask.Misdirected,
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none world entry asked for",
      )),
    ),
    #(
      "a load answered with an item answer",
      character_ask.Loading,
      items(store.ItemsSaved),
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none world entry asked for",
      )),
    ),
    #(
      "a join with the map not running",
      character_ask.Joining,
      character_ask.NotRunning,
      character_ask.Ended(character_ask.Unanswered(
        text: "the map was not running",
      )),
    ),
    #(
      "a join whose map ended before it answered",
      character_ask.Joining,
      character_ask.EndedBeforeAnswer,
      character_ask.Ended(character_ask.Unanswered(
        text: "the map ended before it answered",
      )),
    ),
    #(
      "a join with no answer in time",
      character_ask.Joining,
      character_ask.NoAnswerInTime,
      character_ask.Ended(character_ask.Unanswered(
        text: "the map gave no answer in time",
      )),
    ),
    #(
      "a join answered by a process it did not ask",
      character_ask.Joining,
      character_ask.Misdirected,
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none world entry asked for",
      )),
    ),
    #(
      "a join answered with a leave's answer",
      character_ask.Joining,
      left,
      character_ask.Ended(character_ask.NotAsked(
        text: "the answer is none world entry asked for",
      )),
    ),
    #(
      "a join met by the server stopping",
      character_ask.Joining,
      character_ask.StoppedWaiting,
      character_ask.Ended(character_ask.Stopped),
    ),
  ]
  list.each(map_rows, fn(row) {
    let #(name, kind, outcome, expected) = row
    assert character_ask.next(kind:, outcome:) == expected as name
  })
}

// ---- a message from an address the character is not attached to ----

pub fn a_message_from_an_unattached_address_is_dropped_by_the_character_for_each_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let old = entered.unit.address
  let new = map_support.address(number: 100)
  let credit =
    Credit(
      unit_id: 7,
      creature_id: Creature2Id(73_464),
      faction_id: Faction2Id(0),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms: 60_000,
      share: kill_credit_support.paid_in_full(),
      checklist_index: 0,
    )
  let report =
    the_unit_reports(revision: 1, at: entered.unit.entered_at, health: 90)
  // Each kind of message of a unit, from `from`.
  let kinds = [
    #("Event", fn(from) {
      character_message.Event(
        from:,
        facts: facts_support.none(),
        event: character_message.Killed(credit:),
      )
    }),
    #("Moved", fn(from) {
      character_message.Event(
        from:,
        facts: facts_support.none(),
        event: character_message.Moved,
      )
    }),
    #("Reported", fn(from) {
      character_message.Reported(from:, request: 1, report:)
    }),
    #("Camped", fn(from) { character_message.Camped(from:, report:) }),
    #("MapEnded", fn(from) { character_message.MapEnded(from:, report:) }),
    #("UnitEnded", fn(from) { driver.unit_ended(from) }),
    #("Applied", fn(from) {
      character_message.Applied(from:, kind: BarsKind, revision: 1)
    }),
    // The item the unit spends is none the character holds, so the attached unit's spend is
    // answered with the true copy. Design 4.2a.
    #("Spend", fn(from) {
      character_message.Spend(
        from:,
        ref: 1,
        item_guid: 50,
        facts: facts_support.none(),
        gives: item_gives.nothing,
      )
    }),
  ]
  list.each(kinds, fn(kind) {
    let #(name, message) = kind
    let pulled = character_message.Timer(timer: character_message.SaveTimer)
    // Order 1: the old unit's message arrives while it is attached: it is taken.
    let #(held, _) =
      driver.steps(state: entered.character, rules:, messages: [pulled])
    let #(_, taken) =
      driver.steps(state: held, rules:, messages: [message(old)])
    // An `Applied` that no wait is on, or a move with no quest open, changes nothing.
    assert list.contains(["Applied", "Moved"], name) || !list.all(taken, is_log)
      as { name <> " from the attached unit is taken" }
    // Order 2: after `Attached` the old unit's message is dropped with one debug line.
    let #(moved, _) =
      attached(
        state: held,
        address: new,
        report: the_unit_reports(
          revision: 0,
          at: entered.unit.entered_at,
          health: 100,
        ),
      )
    let #(after, dropped) =
      driver.steps(state: moved, rules:, messages: [message(old)])
    let assert [Log(level: LogDebug, ..)] = dropped
      as { name <> " from the old unit is dropped" }
    assert after == moved as { name <> " changes nothing" }
    // A message from an address that never was attached is dropped the same.
    let stranger = map_support.address(number: 99)
    let #(_, strange) =
      driver.steps(state: moved, rules:, messages: [message(stranger)])
    let assert [Log(level: LogDebug, ..)] = strange
      as { name <> " from an unknown address is dropped" }
  })
}

// ---- events and timers taken after an ask's answer, in the legal order ----

const the_scientist = 26_037

pub fn an_event_or_a_timer_during_a_character_ask_is_taken_after_the_answer_in_its_legal_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_hunter()
  let unit = entered.unit.address
  let place = entered.unit.entered_at
  // The shell takes no message during an ask, so the answer is taken first and the message
  // after it. Each message's result is its own, whatever ask it waited behind.
  let saved_then = fn() {
    let #(out, _) =
      driver.steps(state: entered.character, rules:, messages: [
        character_message.Timer(timer: character_message.SaveTimer),
        character_message.Reported(
          from: unit,
          request: 1,
          report: the_unit_reports(revision: 1, at: place, health: 90),
        ),
      ])
    assert out.asking
      == Some(character_ask.SavingPlace(then: after_save.Playing))
      as "the save is out"
    let #(answered, _) =
      driver.steps(state: out, rules:, messages: [
        character_message.Answered(
          outcome: character_ask.Answered(answer: store.ForMove(
            answer: store.PlaceSaved,
          )),
        ),
      ])
    assert answered.asking == None as "the answer ends the ask"
    answered
  }
  let after_a_save = saved_then()
  // 1. A kill after the answer is counted at once: the experience, then the objective.
  let #(_, outs) =
    driver.steps(state: after_a_save, rules:, messages: [
      driver.a_kill_of(creature: the_scientist, from: unit),
    ])
  assert driver.written_ids(outs:) == [0x01AC, 0x0361]
    as "a kill taken after a save's answer gives its experience and its objective's progress"
  // 2. The save timer after the answer pulls a report numbered after the save just made.
  let #(pulling, outs) =
    driver.steps(state: after_a_save, rules:, messages: [
      character_message.Timer(timer: character_message.SaveTimer),
    ])
  assert outs
    == [
      character_out.StartsSaveTimer,
      character_out.StartsReportDeadline(request: 2),
      ToUnit(unit_message.ReportNow(from: after_a_save.address, request: 2)),
    ]
    as "the next pull is numbered 2"
  assert pulling.pulling
    == Some(character.Pulling(request: 2, then: after_save.Playing))
  // 3. The quest deadline timer with no quest running writes and asks nothing.
  let #(_, outs) =
    driver.steps(state: after_a_save, rules:, messages: [
      character_message.Timer(timer: character_message.QuestDeadlineTimer),
    ])
  assert driver.written_ids(outs:) == [] && !list.any(outs, is_ask)
    as "no deadline is due"
  let #(_, outs) =
    driver.steps(state: after_a_save, rules:, messages: [
      character_message.Timer(timer: character_message.LootHolderTimer),
    ])
  assert outs == []
    as "the holder timer with nothing held writes, asks and moves nothing"
  // 4. The quest reset timer starts the next reset's timer.
  let #(_, outs) =
    driver.steps(state: after_a_save, rules:, messages: [
      character_message.Timer(timer: character_message.QuestResetTimer),
    ])
  assert list.any(outs, fn(out) {
    case out {
      character_out.StartsQuestResetTimer(..) -> True
      _ -> False
    }
  })
    as "the reset's timer is started again"
  // The same four messages after a turn-in's answer. Source: Design 4.2, 4.9, R3.
  let #(dorian, dorian_rules, facts) =
    dorian_support.a_player_at_dorian(tables: character_tables.shared())
  let #(turning, outs) =
    driver.steps(state: dorian.character, rules: dorian_rules, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: character_intent_support.turn_in_of(quest_id: 10_520),
        facts:,
      ),
    ])
  let #(turning, _) = case outs {
    [character_out.Draw(count:)] ->
      driver.steps(state: turning, rules: dorian_rules, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    _ -> #(turning, outs)
  }
  assert turning.asking != None as "the turn-in is out"
  let #(after_a_turn_in, _) =
    driver.steps(state: turning, rules: dorian_rules, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(answer: store.ForItems(
          answer: store.ItemsNotSaved,
        )),
      ),
    ])
  assert after_a_turn_in.asking == None as "the answer ends the ask"
  let #(_, outs) =
    driver.steps(state: after_a_turn_in, rules: dorian_rules, messages: [
      driver.a_kill_of(creature: 73_464, from: dorian.unit.address),
    ])
  assert driver.written_ids(outs:) == [0x01AC]
    as "a kill after a turn-in's answer gives its experience"
  let #(_, outs) =
    driver.steps(state: after_a_turn_in, rules: dorian_rules, messages: [
      character_message.Timer(timer: character_message.SaveTimer),
    ])
  assert outs
    == [
      character_out.StartsSaveTimer,
      character_out.StartsReportDeadline(request: 1),
      ToUnit(unit_message.ReportNow(from: after_a_turn_in.address, request: 1)),
    ]
    as "the first pull is numbered 1 whatever the turn-in's save was: pulls have their own count"
  let #(_, outs) =
    driver.steps(state: after_a_turn_in, rules: dorian_rules, messages: [
      character_message.Timer(timer: character_message.QuestDeadlineTimer),
    ])
  assert driver.written_ids(outs:) == [] && !list.any(outs, is_ask)
    as "no deadline is due after a turn-in's answer"
  let #(_, outs) =
    driver.steps(state: after_a_turn_in, rules: dorian_rules, messages: [
      character_message.Timer(timer: character_message.LootHolderTimer),
    ])
  assert outs == []
    as "the holder timer with nothing held does nothing after a turn-in's answer"
  let #(_, outs) =
    driver.steps(state: after_a_turn_in, rules: dorian_rules, messages: [
      character_message.Timer(timer: character_message.QuestResetTimer),
    ])
  assert list.any(outs, fn(out) {
    case out {
      character_out.StartsQuestResetTimer(..) -> True
      _ -> False
    }
  })
    as "the reset's timer is started again after a turn-in's answer"
  // Pairs that do not commute, each order with its own result. Source: Design 4.2, R3.
  let abandon = fn() {
    character_message.Forwarded(
      seq: 1,
      intent: character_intent_support.quest_abandon_of(quest_id: 5895),
      facts: facts_support.none(),
    )
  }
  let kill = driver.a_kill_of(creature: the_scientist, from: unit)
  let #(kill_first, outs) =
    driver.steps(state: after_a_save, rules:, messages: [kill, abandon()])
  assert list.contains(settled_ids(state: kill_first, rules:, outs:), 0x035C)
    as "a kill and then an abandon: the abandon answers 0x35c, when the unit applied the quests"
  let #(abandon_first, outs) =
    driver.steps(state: after_a_save, rules:, messages: [abandon(), kill])
  assert driver.written_ids(outs:) == [0x01AC]
    as "an abandon and then a kill: the kill counts for no objective of a quest that is gone"
  assert quest_log.stored_state(log: kill_first.quests, quest_id: 5895)
    == quest_log.stored_state(log: abandon_first.quests, quest_id: 5895)
    as "both orders end with the quest not held"
  // A kill that achieves a quest leaves the next message for the completion ask's answer.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.unreceived_5859(),
  ])
  let #(player, rules) =
    driver.a_player_in(tables:, level: 4, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let owing = character.State(..player.character, completing: [5859])
  let #(asked, outs) =
    driver.steps(state: owing, rules:, messages: [
      character_message.Completing(facts: facts_support.none()),
    ])
  let #(asked, outs) = case outs {
    [character_out.Draw(count:)] ->
      driver.steps(state: asked, rules:, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    _ -> #(asked, outs)
  }
  let assert [Ask(kind: character_ask.TurningIn(seq: None, ..), ..)] = outs
    as "the server's completion asks the store, as a turn-in does"
  assert asked.completing == [] && option.is_some(asked.asking)
    as "the quest is taken off the list and the ask is held"
  items_during_an_ask()
}

/// The unit's copies in the outs, as (kind, revision, the ids of the frames it carries first).
fn copies_sent(outs outs: List(Out)) -> List(#(Kind, Int, List(Int))) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(revision:, change:, before:, ..)) ->
        Ok(#(copy.kind_of(change:), revision, cast_support.ids(frames: before)))
      _ -> Error(Nil)
    }
  })
}

/// The item expiry timer and the asks of the held items, each taken after the answer to the one
/// before it. Source: Design 4.2, 4.3 and R2: the shell takes nothing during an ask, so a firing
/// is taken after the answer; an item that ran out has no intent behind it, and the unit is
/// given the items and then the gear it judges on. The 0x148 of an item that ran out and the
/// 0x569 of a move ride in the items copy, so the unit writes them first
/// (`game_connection_item_expiry_test`, `game_connection_inventory_test`).
fn items_during_an_ask() -> Nil {
  let #(player, rules) = driver.a_player_with(quests: [])
  let unit = player.unit.address
  let facts = facts_support.none()
  let items = player.character.items
  let assert [worn, ..] = list.filter(items, fn(item) { item.location == 0 })
    as "the Novice set is worn"
  let running_out = fn(item: store.HeldItem) {
    store.HeldItem(
      ..item,
      words: store.ItemWords(..item.words, expires_at_unix_ms: Some(1)),
    )
  }
  let expiring =
    character.State(
      ..player.character,
      items: list.map(items, fn(item) {
        case item.item_guid == worn.item_guid {
          True -> running_out(item)
          False -> item
        }
      }),
    )
  let kept = list.filter(items, fn(item) { item.item_guid != worn.item_guid })
  let saved =
    character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForItems(
        answer: store.ItemsSaved,
      )),
    )
  // 1. A worn item runs out: the store is asked to delete it, for no intent.
  let #(asked, outs) =
    driver.steps(state: expiring, rules:, messages: [
      character_message.Expiring(facts:),
    ])
  let assert [
    Ask(
      kind: character_ask.MovingItem(
        moving: inventory.Moving(
          change: inventory.Deleted(item:, by: inventory.RemovedByExpiry),
          ..,
        ),
        seq: None,
        ..,
      ),
      ..,
    ),
  ] = outs
    as "the item that ran out is deleted as the player's own delete is, for no intent"
  assert item.item_guid == worn.item_guid
  assert option.is_some(asked.asking) as "the ask is held"
  // 2. Its answer: the unit is given the items, with the 0x148 first, then the gear without it.
  let #(answered, outs) = driver.steps(state: asked, rules:, messages: [saved])
  assert copies_sent(outs:) == [#(ItemsKind, 1, [0x0148]), #(GearKind, 1, [])]
    as "the items copy carries the 0x148, and the gear copy follows it with the next revision"
  assert answered.items == kept && answered.asking == None
    as "the character holds the items without the one that ran out"
  let assert [
    ToUnit(unit_message.Copy(change: copy.ItemsChanged(items: sent, ..), ..)),
    ToUnit(unit_message.Copy(change: copy.GearChanged(gear: geared), ..)),
    ..
  ] = outs
    as "the items, then the gear"
  assert sent == kept
  assert geared == gear.of_items(tables: rules.tables, items: kept, level: 3)
    as "the gear is what the items left give at the character's level"
  assert list.contains(
    outs,
    character_out.MovesDeadline(
      timer: character_out.OfItems,
      move: deadline_timer.CancelDeadlineTimer,
    ),
  )
    as "the timer that fired is cancelled, and no item is left to run out"
  // 3. The firing that came during the ask, taken after the answer, finds nothing due: the item
  // is deleted once.
  let #(applied, _) =
    driver.steps(state: answered, rules:, messages: [
      character_message.Applied(from: unit, kind: ItemsKind, revision: 1),
      character_message.Applied(from: unit, kind: GearKind, revision: 1),
    ])
  let #(_, outs) =
    driver.steps(state: applied, rules:, messages: [
      character_message.Expiring(facts:),
    ])
  assert outs
    == [
      character_out.MovesDeadline(
        timer: character_out.OfItems,
        move: deadline_timer.CancelDeadlineTimer,
      ),
    ]
    as "a second firing asks nothing and starts no timer"
  // 4. A client's unequip, then a firing: the move's frames ride in the items copy, the intent
  // is settled when both copies are applied, and the firing is taken after.
  let unequip =
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.Inventory(
        asked: character_intent_support.inventory(
          message_id: item_move.message_id,
          body: game_connection_support.item_move_body(
            from: item_place.ItemPlace(location: 0, bag_index: worn.bag_index),
            to: item_place.ItemPlace(location: 1, bag_index: 0),
          ),
        ),
      ),
      facts:,
    )
  let #(moving, outs) =
    driver.steps(state: expiring, rules:, messages: [unequip])
  let assert [Ask(kind: character_ask.MovingItem(seq: Some(1), ..), ..)] = outs
    as "the accepted move asks the store for the client's intent"
  let #(moved, outs) = driver.steps(state: moving, rules:, messages: [saved])
  assert copies_sent(outs:) == [#(ItemsKind, 1, [0x0569]), #(GearKind, 1, [])]
    as "the 0x569 is the items copy's, as it was written before the look and the properties"
  let settled_at = ToLink(link_message.Settled(seq: 1, frames: []))
  let #(half, outs) =
    driver.steps(state: moved, rules:, messages: [
      character_message.Applied(from: unit, kind: ItemsKind, revision: 1),
    ])
  assert !list.contains(outs, settled_at) && half.barrier.unsettled != None
    as "the unit applied the items but not the gear: the intent waits"
  let #(moved, outs) =
    driver.steps(state: half, rules:, messages: [
      character_message.Applied(from: unit, kind: GearKind, revision: 1),
    ])
  assert list.contains(outs, settled_at)
    as "the intent is settled by the unit's last Applied, with no frame after the unit's burst"
  let #(_, outs) =
    driver.steps(state: moved, rules:, messages: [
      character_message.Expiring(facts:),
    ])
  let assert [
    Ask(
      kind: character_ask.MovingItem(
        moving: inventory.Moving(
          change: inventory.Deleted(by: inventory.RemovedByExpiry, ..),
          ..,
        ),
        seq: None,
        ..,
      ),
      ..,
    ),
  ] = outs
    as "the item, now in the bag, is deleted when the firing is taken after the move's answer"
  // 5. A firing held during any other ask is taken after that ask's answer too: the store did
  // not save what the ask asked, and the item that ran out is deleted.
  list.each(item_asks(), fn(entry) {
    let #(name, kind) = entry
    let #(after_answer, _) =
      driver.steps(
        state: character.State(..expiring, asking: Some(kind)),
        rules:,
        messages: [
          character_message.Answered(
            outcome: character_ask.Answered(answer: store.ForItems(
              answer: store.ItemsNotSaved,
            )),
          ),
        ],
      )
    assert after_answer.asking == None as { name <> " ends its ask" }
    let #(_, outs) =
      driver.steps(state: after_answer, rules:, messages: [
        character_message.Expiring(facts:),
      ])
    let assert [
      Ask(
        kind: character_ask.MovingItem(
          moving: inventory.Moving(
            change: inventory.Deleted(by: inventory.RemovedByExpiry, ..),
            ..,
          ),
          seq: None,
          ..,
        ),
        ..,
      ),
    ] = outs
      as {
        name
        <> ": the firing taken after its answer deletes the item that ran out"
      }
    Nil
  })
  Nil
}

/// The ids of the frames the client's intent is settled with once the unit applied each copy the
/// outs sent (`driver.applied_each`).
fn settled_ids(
  state state: character.State,
  rules rules: Rules,
  outs outs: List(Out),
) -> List(Int) {
  let #(_, released) = driver.applied_each(state:, rules:, outs:)
  list.flat_map(released, fn(out) {
    case out {
      ToLink(link_message.Settled(frames:, ..)) -> cast_support.ids(frames:)
      _ -> []
    }
  })
}

fn is_ask(out: Out) -> Bool {
  case out {
    Ask(..) -> True
    _ -> False
  }
}

// ---- a kill that rises a level: the objective frames ride in the level message ----

pub fn the_level_message_carries_the_kills_objective_frames_after_the_levels_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_hunter()
  // Level 3 is one point short of level 4 (XpPerLevel 2860), so the kill's experience rises it.
  let state = character.State(..entered.character, experience: 2859)
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature: the_scientist, from: entered.unit.address),
    ])
  let assert [
    ToUnit(unit_message.Copy(
      change: LevelChanged(level: 4, after_stat:, ..),
      before:,
      ..,
    )),
    ToUnit(unit_message.Copy(change: copy.QuestsChanged(..), ..)),
  ] = outs
    as "a rise is one Level copy, then the quest view the kill changed"
  assert cast_support.ids(frames: before) == [0x01AC]
  let ids = cast_support.ids(frames: after_stat)
  assert list.last(ids) == Ok(0x0361)
    as "the objective's progress comes after the level's own frames (part 0 row C); the gear's 0x93a follows both, as the client does not read their order (0x1403da360 raises one throttled UI event no quest UI hears)"
  // Without a rise the objective frames are the character's own.
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_kill_of(creature: the_scientist, from: entered.unit.address),
    ])
  assert list.take(driver.written_ids(outs:), 2) == [0x01AC, 0x0361]
    as "no rise: 0x1ac, then 0x361"
}

// ---- a save is never older than one already written (review M1) ----

pub fn a_fallback_save_never_writes_a_place_older_than_one_already_saved_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.unreceived_5859(),
  ])
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 4, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let unit = entered.unit.address
  let here = entered.unit.entered_at
  let there = moved_to(place: here, x: 100.0)
  let facts = unit_facts.Facts(..facts_support.none(), place: there)
  // The save timer's report put the player at `here`; then a turn-in saved `there`.
  let #(state, _) =
    driver.steps(
      state: character.State(..entered.character, completing: [5859]),
      rules:,
      messages: list.append(
        the_save_is_answered_at(
          unit:,
          report: the_unit_reports(revision: 1, at: here, health: 90),
        ),
        [
          character_message.Completing(facts:),
        ],
      ),
    )
  let #(state, _) = case outs_draw(state:) {
    Some(count) ->
      driver.steps(state:, rules:, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    None -> #(state, [])
  }
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(
            answer: store.TurnedIn(credits: 0, made: [], account_currencies: []),
          ),
        ),
      ),
    ])
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [driver.unit_ended(unit)])
  let assert [
    Log(..),
    Ask(request: store.Move(store.SavePlace(place:, ..)), ..),
  ] = outs
    as "the unit's end saves"
  assert place == there as "the place the turn-in saved, not the older report's"
}

fn the_save_is_answered_at(
  unit unit: unit_address.UnitAddress,
  report report: unit_report.Report,
) -> List(character_message.Message) {
  [
    character_message.Timer(timer: character_message.SaveTimer),
    character_message.Reported(from: unit, request: 1, report:),
    character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForMove(
        answer: store.PlaceSaved,
      )),
    ),
  ]
}

/// How many values the turn-in the state is rolling needs: none when it is not rolling.
fn outs_draw(state state: character.State) -> option.Option(Int) {
  option.map(state.rolling, fn(rolling) { rolling.count })
}

// ---- a client's turn-in: the intent is settled by the answer, whatever it is ----

pub fn a_turn_in_the_client_asked_is_settled_by_its_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules, facts) =
    dorian_support.a_player_at_dorian(tables: character_tables.shared())
  let turn_in =
    character_message.Forwarded(
      seq: 1,
      intent: character_intent_support.turn_in_of(quest_id: 10_520),
      facts:,
    )
  let asked = fn() {
    let #(state, outs) =
      driver.steps(state: entered.character, rules:, messages: [turn_in])
    let #(state, outs) = case outs {
      [character_out.Draw(count:)] ->
        driver.steps(state:, rules:, messages: [
          character_message.Drawn(entropy: dorian_support.zeros(count:)),
        ])
      _ -> #(state, outs)
    }
    let assert [
      Ask(
        request: store.Items(store.TurnInQuest(save_sequence: 1, ..)),
        kind: character_ask.TurningIn(seq: Some(1), ..),
      ),
    ] = outs
      as "an accepted turn-in asks the store, numbered 1, for the client's intent 1"
    state
  }
  // The store did not save it: a line, nothing changes, and the intent is settled at once.
  let #(not_saved, outs) =
    driver.steps(state: asked(), rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(answer: store.ForItems(
          answer: store.ItemsNotSaved,
        )),
      ),
    ])
  assert list.any(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(seq: 1, ..)) -> True
      _ -> False
    }
  })
    as "an answer that saved nothing settles intent 1, or the link waits for good"
  assert not_saved.asking == None
    && not_saved.quests == entered.character.quests
    as "the ask is over and the log is as it was"
  // The turn-in saved: the intent is settled after the rewards' frames.
  let #(done, outs) =
    driver.steps(state: asked(), rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(
            answer: store.TurnedIn(credits: 0, made: [], account_currencies: []),
          ),
        ),
      ),
    ])
  let assert Ok(ToUnit(unit_message.Copy(
    revision:,
    change: copy.QuestsChanged(..),
    ..,
  ))) = list.last(outs)
    as "the completed quest changes the view the unit reads: the last out is that copy"
  let #(_, outs) =
    driver.steps(state: done, rules:, messages: [
      character_message.Applied(
        from: entered.unit.address,
        kind: LevelKind,
        revision: 1,
      ),
      character_message.Applied(
        from: entered.unit.address,
        kind: QuestsKind,
        revision:,
      ),
    ])
  let assert [ToLink(link_message.Settled(seq: 1, ..))] = outs
    as "the intent is settled when the unit applied the level and the quests"
  assert done.experience == 1055
    && quest_log.stored_state(log: done.quests, quest_id: 10_520) == 3
    as "quest 10520 gives 1055 experience and is Completed"
}

// ---- 5. chat: written by the process that takes each input ----

fn another_player() -> chat_tell.Speaker {
  Speaker(..driver.speaker(), character_id: 9, name: "Cd Ef", unit_id: 6)
}

fn the_zone_channel() -> step.Address {
  step.ZoneChannel(
    map: MapId(world_id: 3460, instance: 0),
    incarnation: 77,
    top_zone_id: driver.top_zone_4961,
  )
}

fn line_of(channel_type: chat_channel.ChannelType, channel_id: Int) -> Line {
  Line(
    channel_type:,
    channel_id:,
    text: bit_stream.utf16_units("Hello"),
    formats: [],
  )
}

/// A chat decision is written in one order while a level is unapplied: the character holds the
/// whole decision (the 0x1c2, the line for the map, the chat's tells) until the level's
/// `Applied`, so the speaker never gets the map's relay of its line (0x1c8) before the client's own
/// accept of it (0x1c2). Without a level pending, a decision is made at once. Source: `opcode.0x1c2`
/// is the speaker's own answer and main wrote it first; the finding of the part 7 review of
/// the chat step (a say during a level wait wrote the 0x1c8 before its 0x1c2).
pub fn a_chat_decision_is_written_in_one_order_while_a_level_is_pending_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = driver.a_chatter()
  let #(waiting, revision) =
    barrier.sent(barrier: state.barrier, kind: copy.LevelKind)
  let step_on = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let first_watch = step.WatchId(101)
  // The speaker's whisper was made before the level was sent, so its target's reply is read.
  let #(whispered, _) = step_on(state, driver.whispered_by_the_player("Cd Ef"))
  let rows = [
    #(
      "the player's say",
      state,
      driver.said_by_the_player(chat_channel.Say, 0, "Hello"),
      Seen(
        ..driver.nothing_seen(),
        frames: [chat_line_accepted.message_id],
        said: [
          Said(speaker: driver.speaker(), line: line_of(chat_channel.Say, 0)),
        ],
      ),
    ),
    #(
      "the player's zone line",
      state,
      driver.said_by_the_player(chat_channel.Zone, 1, "Hello"),
      Seen(
        ..driver.nothing_seen(),
        frames: [chat_line_accepted.message_id],
        chatted: [
          chat.Tell(
            to: the_zone_channel(),
            tell: chat_tell.ZoneLine(
              speaker: driver.speaker(),
              top_zone_id: driver.top_zone_4961,
              line: line_of(chat_channel.Zone, 1),
            ),
          ),
        ],
      ),
    ),
    #(
      "the player's whisper",
      state,
      driver.whispered_by_the_player("Cd Ef"),
      Seen(..driver.nothing_seen(), chatted: [
        chat.Watch(
          watch: first_watch,
          target: step.CharacterNamed(folded_name: "cd ef"),
        ),
        chat.TellWatched(
          watch: first_watch,
          tell: chat_tell.Whisper(
            whisper: 1,
            speaker: driver.speaker(),
            from: ConnectionId(1),
            line: Line(
              ..line_of(chat_channel.Whisper, 0),
              text: bit_stream.utf16_units("Hi"),
            ),
          ),
        ),
      ]),
    ),
    #(
      "the target's whisper: its 0x1c8 comes before the Heard it answers",
      state,
      character_message.Told(tell: chat_tell.Whisper(
        whisper: 7,
        speaker: another_player(),
        from: ConnectionId(2),
        line: line_of(chat_channel.Whisper, 0),
      )),
      Seen(..driver.nothing_seen(), frames: [chat_line.message_id], chatted: [
        chat.Tell(
          to: step.Connection(ConnectionId(2)),
          tell: chat_tell.Heard(whisper: 7, name: "Ab Cd", reply: None),
        ),
      ]),
    ),
    #(
      "the speaker's Heard: its 0x1c2 comes before the watch it drops",
      whispered,
      character_message.Told(tell: chat_tell.Heard(
        whisper: 1,
        name: "Cd Ef",
        reply: None,
      )),
      Seen(
        ..driver.nothing_seen(),
        frames: [chat_line_accepted.message_id],
        chatted: [
          chat.Unwatch(watch: first_watch),
        ],
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, from, message, decided) = row
    let #(_, now) = step_on(from, message)
    assert driver.seen(now) == decided
      as { name <> ": with no level pending it is decided at once" }
    let pending = State(..from, barrier: waiting)
    let #(held, held_outs) = step_on(pending, message)
    assert driver.seen(held_outs) == driver.nothing_seen()
      as {
        name <> ": nothing is written, told or run while the level is unapplied"
      }
    let #(_, released) =
      step_on(
        held,
        character_message.Applied(
          from: held.unit,
          kind: copy.LevelKind,
          revision:,
        ),
      )
    assert driver.seen(released) == decided
      as { name <> ": the level's Applied decides it, as it would have been" }
    let position = fn(wanted: fn(Out) -> Bool) {
      list.index_map(released, fn(out, index) { #(out, index) })
      |> list.find(fn(entry) { wanted(entry.0) })
      |> result.map(fn(entry) { entry.1 })
    }
    let accepted =
      position(fn(out) {
        case out {
          ToLink(link_message.Frames(..)) -> True
          _ -> False
        }
      })
    let told =
      position(fn(out) {
        case out {
          ToUnit(unit_message.TellMap(told: map_message.Say(..), ..)) -> True
          character_out.Chatted(effect: chat.Tell(..))
          | character_out.Chatted(effect: chat.TellWatched(..)) -> True
          _ -> False
        }
      })
    case accepted, told {
      Ok(frame_at), Ok(told_at) -> {
        assert frame_at < told_at
          as { name <> ": the frame comes before the line told" }
        Nil
      }
      _, _ -> Nil
    }
  })
}

/// A refused `!summon` is answered while a level is unapplied: the line "not summoned: ..." is
/// the character's own frame, so it waits for the level's `Applied` and is written after the
/// 0x1c2 that answers the `!summon` line, as every chat decision is. With no level pending it is
/// written at once. Source: `opcode.0x1c2` and `opcode.0x1c8` (the speaker's accept and a line
/// written for a reader); the order of the two for a command's refusal is open: no client code
/// settles it, so it is the order of every chat decision (the 0x1c2 first).
pub fn a_refused_summon_answered_while_a_level_is_pending_writes_its_line_after_the_0x1c2_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = driver.a_chatter()
  let rules = Rules(..rules, dev_commands: True)
  let #(waiting, revision) =
    barrier.sent(barrier: state.barrier, kind: copy.LevelKind)
  let step_on = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let line_text = fn(outs: List(Out)) {
    list.flat_map(outs, fn(out) {
      case out {
        ToLink(link_message.Frames(frames:)) ->
          list.filter_map(frames, fn(frame) {
            case frame.message_id == chat_line.message_id {
              False -> Error(Nil)
              True -> {
                let assert Ok(line) = chat_line.decode(frame.body)
                let assert Ok(text) = bit_stream.from_utf16(line.text)
                Ok(text)
              }
            }
          })
        _ -> []
      }
    })
  }
  let rows = [
    #(
      "the map refused: no player here",
      character_ask.Mapped(answer: map_message.NotSummoned(
        reason: map_message.NoPlayerHere,
      )),
      "not summoned: the player is not in the map",
    ),
    #(
      "the map refused: a level with no row",
      character_ask.Mapped(
        answer: map_message.NotSummoned(
          reason: map_message.CreatureRefused(refusal: spawn.NoCreatureLevelRow(
            level: 200,
          )),
        ),
      ),
      "not summoned: CreatureLevel 200 has no row",
    ),
    #(
      "the map refused: the creature did not start",
      character_ask.Mapped(
        answer: map_message.NotSummoned(reason: map_message.CreatureNotStarted(
          reason: "no supervisor",
        )),
      ),
      "not summoned: the creature did not start",
    ),
    #(
      "the map gave no answer",
      character_ask.NotRunning,
      "not summoned: the map was not running",
    ),
  ]
  let summon = driver.said_by_the_player(chat_channel.Say, 0, "!summon 73464")
  list.each(rows, fn(row) {
    let #(name, outcome, line) = row
    let answer = character_message.Answered(outcome:)
    // No level pending: the line is written at once.
    let #(asked, _) = step_on(state, summon)
    let #(_, now) = step_on(asked, answer)
    assert line_text(now) == [line]
      as { name <> ": at once with no level pending" }
    // A level pending: nothing is written until the Applied, which writes the 0x1c2 first.
    let #(asked, _) = step_on(State(..state, barrier: waiting), summon)
    let #(answered, outs) = step_on(asked, answer)
    assert driver.seen(outs) == driver.nothing_seen()
      as { name <> ": nothing is written while the level is unapplied" }
    let #(_, released) =
      step_on(
        answered,
        character_message.Applied(
          from: answered.unit,
          kind: copy.LevelKind,
          revision:,
        ),
      )
    assert list.flat_map(released, fn(out) {
        case out {
          ToLink(link_message.Frames(frames:)) -> cast_support.ids(frames:)
          _ -> []
        }
      })
      == [chat_line_accepted.message_id, chat_line.message_id]
      as { name <> ": the 0x1c2 first, then the line" }
    assert line_text(released) == [line] as { name <> ": the line told" }
  })
}

/// A chat command typed while a level is unapplied is run at once, and only the frames it writes
/// wait for the level's `Applied`: the host takes a command, or the ask a `!summon` makes, as the
/// last out of the step of a chat line, and cannot take one at an `Applied` (it would end the
/// connection). The 0x1c2 that answers the line is written at the `Applied`, in its order.
/// Source: `dev_command.gleam` (a command is run by the connection that owns what it changes);
/// `opcode.0x1c2` is the speaker's own answer.
pub fn a_chat_command_typed_while_a_level_is_pending_is_run_at_once_and_its_frames_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = driver.a_chatter()
  let rules = Rules(..rules, dev_commands: True)
  let #(waiting, revision) =
    barrier.sent(barrier: state.barrier, kind: copy.LevelKind)
  let pending = State(..state, barrier: waiting)
  let step_on = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let is_ask_or_command = fn(out) {
    case out {
      character_out.AskMap(..) | character_out.RunCommand(..) -> True
      _ -> False
    }
  }
  list.each(
    [
      #("a !summon, which asks the map", "!summon 73464"),
      #("an !item, which a command runs", "!item 90021 3"),
    ],
    fn(row) {
      let #(name, text) = row
      let #(held, outs) =
        step_on(pending, driver.said_by_the_player(chat_channel.Say, 0, text))
      assert list.any(outs, is_ask_or_command)
        as { name <> ": it is carried out at once, not held for the level" }
      assert driver.seen(outs).frames == []
        as { name <> ": its 0x1c2 waits for the level's Applied" }
      let #(_, released) =
        step_on(
          State(..held, asking: None),
          character_message.Applied(
            from: held.unit,
            kind: copy.LevelKind,
            revision:,
          ),
        )
      assert driver.seen(released).frames == [chat_line_accepted.message_id]
        as { name <> ": the Applied writes the 0x1c2 held" }
      assert !list.any(released, is_ask_or_command)
        as {
          name
          <> ": the Applied asks and runs nothing, which the host could not take"
        }
    },
  )
}

pub fn a_chat_input_is_written_by_the_process_that_takes_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = driver.a_chatter()
  let unit = world_entry_unit()
  let step_on = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let first_watch = step.WatchId(101)
  // (what the input is, the state it meets, the input, what the step decided).
  // Sources: opcode.0x1c2 (the speaker's own answer), opcode.0x1c8 (a line written for a
  // reader), opcode.0x1da and opcode.0x1bc (the zone channel's name and join), the chat
  // module's header (who tells what to whom) and part 7's map (the character takes the chat).
  let rows = [
    #(
      "the player's say: the character answers 0x1c2 and gives the unit the line for its map",
      driver.said_by_the_player(chat_channel.Say, 0, "Hello"),
      Seen(
        ..driver.nothing_seen(),
        frames: [chat_line_accepted.message_id],
        said: [
          Said(speaker: driver.speaker(), line: line_of(chat_channel.Say, 0)),
        ],
      ),
    ),
    #(
      "the player's zone line: 0x1c2 and a tell to the zone channel of its run and top zone",
      driver.said_by_the_player(chat_channel.Zone, 1, "Hello"),
      Seen(
        ..driver.nothing_seen(),
        frames: [chat_line_accepted.message_id],
        chatted: [
          chat.Tell(
            to: the_zone_channel(),
            tell: chat_tell.ZoneLine(
              speaker: driver.speaker(),
              top_zone_id: driver.top_zone_4961,
              line: line_of(chat_channel.Zone, 1),
            ),
          ),
        ],
      ),
    ),
    #(
      "the player's whisper: watched and told through the watch by the target's folded name",
      driver.whispered_by_the_player("Cd Ef"),
      Seen(..driver.nothing_seen(), chatted: [
        chat.Watch(
          watch: first_watch,
          target: step.CharacterNamed(folded_name: "cd ef"),
        ),
        chat.TellWatched(
          watch: first_watch,
          tell: chat_tell.Whisper(
            whisper: 1,
            speaker: driver.speaker(),
            from: ConnectionId(1),
            line: Line(
              ..line_of(chat_channel.Whisper, 0),
              text: bit_stream.utf16_units("Hi"),
            ),
          ),
        ),
      ]),
    ),
    #(
      "a whisper another connection told: written as 0x1c8 and answered Heard with the player's name",
      character_message.Told(tell: chat_tell.Whisper(
        whisper: 7,
        speaker: another_player(),
        from: ConnectionId(2),
        line: line_of(chat_channel.Whisper, 0),
      )),
      Seen(..driver.nothing_seen(), frames: [chat_line.message_id], chatted: [
        chat.Tell(
          to: step.Connection(ConnectionId(2)),
          tell: chat_tell.Heard(whisper: 7, name: "Ab Cd", reply: None),
        ),
      ]),
    ),
    #(
      "a zone line of another player of the run and top zone: written as 0x1c8",
      character_message.Told(tell: chat_tell.ZoneLine(
        speaker: another_player(),
        top_zone_id: driver.top_zone_4961,
        line: line_of(chat_channel.Zone, 1),
      )),
      Seen(..driver.nothing_seen(), frames: [chat_line.message_id]),
    ),
    #(
      "a reply to a whisper the player never made is dropped",
      character_message.Told(tell: chat_tell.Heard(
        whisper: 5,
        name: "Cd Ef",
        reply: None,
      )),
      driver.nothing_seen(),
    ),
    #(
      "the unit's report of zone 0: 0x1da with 0 and the zone channel left",
      character_message.Event(
        from: unit,
        facts: facts_support.none(),
        event: character_message.ZoneChanged(world_zone_id: 0),
      ),
      Seen(
        ..driver.nothing_seen(),
        frames: [chat_zone_named.message_id],
        chatted: [
          chat.LeaveGroup(address: the_zone_channel()),
        ],
      ),
    ),
    #(
      "the unit's first terrain report of the stay writes the zone channel's 0x1bc again",
      character_message.Event(
        from: unit,
        facts: facts_support.none(),
        event: character_message.TerrainReady(world_zone_id: 6009),
      ),
      Seen(
        ..driver.nothing_seen(),
        frames: list.repeat(chat_channel_joined.message_id, 4),
      ),
    ),
    #(
      "a zone report from another unit is dropped",
      character_message.Event(
        from: map_support.address(number: 99),
        facts: facts_support.none(),
        event: character_message.ZoneChanged(world_zone_id: 0),
      ),
      driver.nothing_seen(),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, message, expected) = row
    let #(_, outs) = step_on(state, message)
    assert driver.seen(outs) == expected as name
  })
  // A relayed local line is written by the unit that took it from the map, never by the
  // character: the character has no message for it, and the write is the chat's `said`.
  let relayed =
    chat.said(
      own_faction_id: driver.speaker().faction_id,
      map: driver.speaker().map,
      incarnation: driver.speaker().incarnation,
      said: Said(speaker: another_player(), line: line_of(chat_channel.Say, 0)),
    )
  assert list.map(relayed, fn(effect) {
      let assert chat.Send(frame:) = effect as "a line is one write"
      frame.message_id
    })
    == [chat_line.message_id]
    as "opcode.0x1c8: a viewer's line is one 0x1c8, written with no step of the character"
  // A whisper that finds no player in the world is answered NotHeard; any other tell is
  // dropped (the chat module's header).
  assert chat_step.without_player(tell: chat_tell.Whisper(
      whisper: 7,
      speaker: another_player(),
      from: ConnectionId(2),
      line: line_of(chat_channel.Whisper, 0),
    ))
    == [
      character_out.Chatted(effect: chat.Tell(
        to: step.Connection(ConnectionId(2)),
        tell: chat_tell.NotHeard(whisper: 7),
      )),
    ]
    as "the whisper's speaker is told no one heard it"
  assert chat_step.without_player(tell: chat_tell.ZoneLine(
      speaker: another_player(),
      top_zone_id: driver.top_zone_4961,
      line: line_of(chat_channel.Zone, 1),
    ))
    == []
    as "a zone line with no player is dropped"
  // The whisper counter is the character's: each whisper takes the next number, and the
  // number the next entry starts from is the count the state holds.
  let #(one, _) = step_on(state, driver.whispered_by_the_player("Cd Ef"))
  let #(two, outs) = step_on(one, driver.whispered_by_the_player("Ef Gh"))
  assert chat.next_whisper(chat: two.chat) == 3
    as "two whispers made: the next is the third, and a camp carries that number on"
  let assert [chat.Watch(watch: step.WatchId(102), ..), ..] =
    driver.seen(outs).chatted
    as "the second whisper is watched under its own number"
  // A reply to the player's whisper writes its answer and forgets the whisper.
  let #(_, outs) =
    step_on(
      one,
      character_message.Told(tell: chat_tell.Heard(
        whisper: 1,
        name: "Cd Ef",
        reply: None,
      )),
    )
  assert driver.seen(outs)
    == Seen(
      ..driver.nothing_seen(),
      frames: [chat_line_accepted.message_id],
      chatted: [
        chat.Unwatch(watch: first_watch),
      ],
    )
    as "opcode.0x1c2: the speaker's whisper is accepted once its target is heard"
  // While a level is unapplied the character holds its own frames: a tell's frames wait for
  // the unit's Applied (part 0 decision 1) and are written after it, in order.
  let #(barrier, revision) =
    barrier.sent(barrier: state.barrier, kind: LevelKind)
  let waiting = State(..state, barrier:)
  let line_told =
    character_message.Told(tell: chat_tell.ZoneLine(
      speaker: another_player(),
      top_zone_id: driver.top_zone_4961,
      line: line_of(chat_channel.Zone, 1),
    ))
  let #(waiting, outs) = step_on(waiting, line_told)
  assert driver.seen(outs) == driver.nothing_seen()
    as "a zone line told while a level is unapplied is held"
  let #(_, outs) =
    step_on(
      waiting,
      character_message.Applied(from: unit, kind: LevelKind, revision:),
    )
  assert driver.seen(outs)
    == Seen(..driver.nothing_seen(), frames: [chat_line.message_id])
    as "the Applied releases the held line"
}

fn world_entry_unit() -> unit_address.UnitAddress {
  let #(entered, _) = driver.a_medic_at(level: 3)
  entered.unit.address
}

// ---- the leave and the join (Design 4.7, R6) ----

/// What an out is, in one word, for a row that reads the order the outs come in.
fn leave_word(out: Out) -> String {
  case out {
    character_out.Chatted(..) -> "chat"
    character_out.CancelsStayTimers -> "timers"
    ToUnit(unit_message.Leave(..)) -> "unit leaves"
    ToUnit(unit_message.ReportNow(..)) -> "report"
    character_out.StartsReportDeadline(..) -> "report deadline"
    character_out.CancelsReportDeadline(..) -> "report deadline cancelled"
    character_out.AskMap(
      message: map_message.Leave(..),
      kind: character_ask.LeavingMap(then: character_ask.ToCharacterSelect),
    ) -> "asks the camp's leave"
    character_out.AskMap(
      message: map_message.Leave(..),
      kind: character_ask.LeavingMap(then: character_ask.JoinAt(..)),
    ) -> "asks the move's leave"
    character_out.AskMap(message: map_message.Summon(..), ..) -> "asks summon"
    character_out.Joins(..) -> "joins"
    ToLink(link_message.ToSelect(..)) -> "to select"
    Log(level: LogDebug, ..) -> "debug"
    Ask(..) -> "asks the store"
    SaveDone(..) -> "save done"
    _ -> "other"
  }
}

/// The words of the outs, a run of the same word counted once.
fn leave_words(outs outs: List(Out)) -> List(String) {
  list.map(outs, leave_word)
  |> list.chunk(fn(word) { word })
  |> list.map(fn(run) {
    let assert [word, ..] = run
    word
  })
}

pub fn the_leave_and_join_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let state = entered.character
  let here = entered.unit.entered_at
  let there = moved_to(place: here, x: 500.0)
  let report = the_unit_reports(revision: 1, at: here, health: 90)
  let saved =
    character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForMove(
        answer: store.PlaceSaved,
      )),
    )
  let answered = fn(outcome) { character_message.Answered(outcome:) }
  let mapped = character_ask.Mapped(answer: map_message.Left)
  let change =
    character_message.MapChange(
      from: unit,
      move: character_message.Move(
        place: there,
        health: Some(40),
        told: Some("moved"),
        kind: character_message.Ordered,
      ),
    )
  let to_select = character_ask.ToCharacterSelect
  let join_at =
    character_ask.JoinAt(place: there, health: Some(40), told: Some("moved"))
  // The camp: the unit's leave and the character's chat and timers first (main's `world_left`
  // runs before the save is asked), then the save, and only after its answer the map's leave.
  // Source: Design 4.7; `connection/effects.gleam` `LeavesWorld`.
  let #(camping, started) =
    driver.steps(state:, rules:, messages: [
      character_message.Save(then: after_save.Camped),
    ])
  assert leave_words(started)
    == ["chat", "unit leaves", "timers", "report deadline", "report"]
    as "a camp starts with the leave's clean-up, then starts the report's deadline and pulls it"
  let assert Some(character.Pulling(request:, ..)) = camping.pulling
  let #(saving, asked) =
    driver.steps(state: camping, rules:, messages: [
      character_message.Reported(from: unit, request:, report:),
    ])
  assert leave_words(asked) == ["report deadline cancelled", "asks the store"]
    as "the camp's report is saved, its deadline cancelled"
  let #(camped, outs) = driver.steps(state: saving, rules:, messages: [saved])
  assert leave_words(outs) == ["asks the camp's leave"]
    as "the save's answer goes on to the map's leave, with no SaveDone for the host"
  assert camped.leaving
    == Some(character.Leaving(unit:, then: to_select, left: False, ended: False))
    as "the leave is held"
  // A map change by the Holocrypt, a departures terminal or a `!go`: no save.
  let #(moving, outs) = driver.steps(state:, rules:, messages: [change])
  assert leave_words(outs)
    == ["chat", "unit leaves", "timers", "asks the move's leave"]
    as "a map change leaves with no save"
  assert moving.leaving
    == Some(character.Leaving(unit:, then: join_at, left: False, ended: False))
    as "the move's leave is held"
  // Both orders of the map's answer and the unit's end. Source: R6. The leave cancels the stay's
  // timers as the unit is gone, for a claim made again while it waited starts them again.
  let ended = driver.unit_ended(unit)
  let rows = [
    #("camp, Left then the unit's end", camped, [answered(mapped), ended], [
      "timers",
      "to select",
    ]),
    #("camp, the unit's end then Left", camped, [ended, answered(mapped)], [
      "timers",
      "to select",
    ]),
    #(
      "camp, the map not running",
      camped,
      [answered(character_ask.NotRunning), ended],
      ["timers", "to select"],
    ),
    #(
      "camp, the map ended before it answered",
      camped,
      [answered(character_ask.EndedBeforeAnswer), ended],
      ["timers", "to select"],
    ),
    #("move, Left then the unit's end", moving, [answered(mapped), ended], [
      "timers",
      "joins",
    ]),
    #("move, the unit's end then Left", moving, [ended, answered(mapped)], [
      "timers",
      "joins",
    ]),
    #(
      "move, the map not running",
      moving,
      [answered(character_ask.NotRunning), ended],
      ["timers", "joins"],
    ),
    #(
      "move, the map ended before it answered",
      moving,
      [answered(character_ask.EndedBeforeAnswer), ended],
      ["timers", "joins"],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, from, messages, expected) = row
    let #(after, outs) = driver.steps(state: from, rules:, messages:)
    assert leave_words(outs) == expected as name
    assert after.leaving == None as { name <> ": the leave is done" }
  })
  // Neither order goes on before both have come.
  let #(half, quiet) =
    driver.steps(state: camped, rules:, messages: [answered(mapped)])
  assert quiet == [] && half.leaving != None as "Left waits for the unit's end"
  let #(half, quiet) = driver.steps(state: camped, rules:, messages: [ended])
  assert quiet == [] && half.leaving != None as "the unit's end waits for Left"
  // The map's leave with no answer in time ends the connection, nothing saved.
  let #(_, outs) =
    driver.steps(state: camped, rules:, messages: [
      answered(character_ask.NoAnswerInTime),
    ])
  assert leave_words(outs) == ["other"]
    as "no answer in time ends the connection"
  // A message of the leaving unit but its end is dropped with a debug line (M3).
  let credit =
    Credit(
      unit_id: 7,
      creature_id: Creature2Id(73_464),
      faction_id: Faction2Id(0),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms: 60_000,
      share: kill_credit_support.paid_in_full(),
      checklist_index: 0,
    )
  let kinds = [
    #("Camped", character_message.Camped(from: unit, report:)),
    #("MapEnded", character_message.MapEnded(from: unit, report:)),
    #("Reported", character_message.Reported(from: unit, request: 1, report:)),
    #("MapChange", change),
    #(
      "Event",
      character_message.Event(
        from: unit,
        facts: facts_support.none(),
        event: character_message.Killed(credit:),
      ),
    ),
    #(
      "Applied",
      character_message.Applied(from: unit, kind: BarsKind, revision: 1),
    ),
    #(
      "Spend",
      character_message.Spend(
        from: unit,
        ref: 1,
        item_guid: 50,
        facts: facts_support.none(),
        gives: item_gives.nothing,
      ),
    ),
  ]
  list.each([camped, moving], fn(leaving) {
    list.each(kinds, fn(kind) {
      let #(name, message) = kind
      let #(after, outs) =
        driver.steps(state: leaving, rules:, messages: [message])
      let assert [Log(level: LogDebug, ..)] = outs
        as { name <> " from the leaving unit is dropped" }
      assert after == leaving as { name <> " changes nothing" }
    })
  })
  // The unit ends with no leave out: the unexpected end of the save rows, not a leave.
  let #(_, unexpected) = driver.steps(state:, rules:, messages: [ended])
  assert !list.contains(leave_words(unexpected), "to select")
    && !list.contains(leave_words(unexpected), "joins")
    as "an end with no leave out goes to neither select nor a join"
}

// ---- development commands ----

pub fn a_development_command_is_run_by_the_process_that_owns_what_it_changes_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = Rules(..rules, dev_commands: True)
  let state = entered.character
  let facts =
    shown.facts(
      picture: entered.unit.shown,
      addresses: dict.new(),
      life: entered.unit.life,
      control: unit_state.own_control(entered: entered.unit),
      place: movement.place(state: entered.unit.movement),
      own_unit_id: entered.unit.unit_id,
      now_ms: 0,
    )
  let unit = entered.unit.address
  let there = moved_to(place: entered.unit.entered_at, x: 500.0)
  // Message in, the last word of what the character does, and who it asks. The character owns
  // what the commands change (items, currencies, experience, the quest log, the place of another
  // world's leave) and asks the store or the map itself; the host carries out only what is the
  // unit's (`!go` in the player's world). Source: `dev_command.gleam:74-100`.
  let rows = [
    #(
      "!summon asks the map through the character",
      driver.said_by_the_player(chat_channel.Say, 0, "!summon 73464"),
      "asks summon",
    ),
    #(
      "!item asks the store through the character",
      character_message.ItemsGiven(
        facts:,
        item2_id: Item2Id(91_747),
        count: 1,
        logged_as: "dev command !item 91747 1",
      ),
      "asks the store",
    ),
    #(
      "!currency asks the store through the character",
      character_message.CurrencySet(currency_type_id: 1, amount: 9),
      "asks the store",
    ),
    #(
      "!currency account asks the store through the character",
      character_message.AccountCurrencySet(
        account_currency_type_id: 9,
        total: 60,
      ),
      "asks the store",
    ),
    #(
      "!quest N done is completed in the character's log, which it counts and tells",
      character_message.QuestDone(facts:, quest_id: 5972),
      "other",
    ),
    #(
      "!go into another world is the character's leave",
      character_message.MapChange(
        from: unit,
        move: character_message.Move(
          place: there,
          health: None,
          told: Some("moved"),
          kind: character_message.Ordered,
        ),
      ),
      "asks the move's leave",
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, message, last) = row
    let #(_, outs) = driver.steps(state:, rules:, messages: [message])
    let words = leave_words(outs)
    assert list.last(words) == Ok(last) as name
    assert !list.any(outs, fn(out) {
      case out {
        character_out.RunCommand(..) -> True
        _ -> False
      }
    })
      as { name <> ": nothing is handed back" }
  })
  // `!quest 5972 done` (a quest with no entry): the entry is Completed in the character's own log,
  // the client is told state 3 (0x35C) before the one system line (0x1C2), and the quest
  // deadline timer moves with the log (`dev_command.gleam` `CompleteQuest`).
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.QuestDone(facts:, quest_id: 5972),
    ])
  assert after.quests != state.quests
    as "the log is the character's: the entry is made"
  assert quest_log.finished(
    log: after.quests,
    quest_id: 5972,
    tables: rules.tables,
    numbers: rules.numbers,
    unix_ms: step.unix_milliseconds(now: world_entry_support.now()),
  )
    as "the quest is Completed in the current period"
  let #(_, again) =
    driver.steps(state: after, rules:, messages: [
      character_message.QuestDone(facts:, quest_id: 5972),
    ])
  let line = chat.system_line_frame(text: "").message_id
  assert driver.written_ids(outs) == [0x035C, line]
    && driver.written_ids(again) == [line]
    as "a quest not done writes 0x35C and a line, and one already done writes the line alone"
}

/// A new unit that ends before it reports: its entry place is the report the character holds
/// from the join's answer, and it is saved, with a warning first (Design 4.7, 4.8).
pub fn a_new_unit_that_ends_before_it_reports_has_its_entry_place_saved_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let other = map_support.address(number: 100)
  let entry =
    the_unit_reports(revision: 0, at: entered.unit.entered_at, health: 70)
  let #(state, _) =
    attached(state: entered.character, address: other, report: entry)
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [driver.unit_ended(other)])
  let assert [
    Log(level: LogWarning, ..),
    Ask(request: store.Move(store.SavePlace(place:, health:, ..)), ..),
  ] = outs
    as "the unit's end with no leave out saves the report held, with a warning first"
  assert #(place, health) == #(entry.place, entry.health)
    as "the place it entered at and its health"
}

// ---- part 10a: the probe, the pulls, the pause and the unit's last messages ----

/// The request numbers of the reports `outs` ask the unit for.
fn pulls_of(outs outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.ReportNow(request:, ..)) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// The pulls whose deadline `outs` start.
fn deadlines_started(outs outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.StartsReportDeadline(request:) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// The pulls whose deadline `outs` cancel.
fn deadlines_cancelled(outs outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.CancelsReportDeadline(request:) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

fn is_debug_line(outs outs: List(Out)) -> Bool {
  case outs {
    [Log(level: LogDebug, ..)] -> True
    _ -> False
  }
}

const periodic_save = character_message.Timer(timer: character_message.SaveTimer)

fn the_answer_to_a_save() -> character_message.Message {
  a_save_answered(answer: store.PlaceSaved)
}

pub fn a_trigger_that_reads_unit_facts_is_probed_and_taken_with_the_units_facts_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = Rules(..rules, dev_commands: True)
  let unit = entered.unit.address
  let facts = facts_support.none()
  // The trigger, and the input it was before the character asked the unit for the facts
  // (Design 4.5, X3 and its mirror D2): the answer gives that input.
  let rows = [
    #(
      "the item expiry timer (`world.gleam`)",
      character_message.ItemExpiry,
      character_message.Expiring(facts:),
    ),
    #(
      "the end of an input that owes a quest (`character.gleam` `completing`)",
      character_message.OwedCompletion,
      character_message.Completing(facts:),
    ),
    #(
      "a development command's !item",
      character_message.ItemGiven(
        item2_id: Item2Id(91_747),
        count: 1,
        logged_as: "dev command !item 91747 1",
      ),
      character_message.ItemsGiven(
        facts:,
        item2_id: Item2Id(91_747),
        count: 1,
        logged_as: "dev command !item 91747 1",
      ),
    ),
    #(
      "a development command's !quest N done",
      character_message.QuestFinished(quest_id: 5972),
      character_message.QuestDone(facts:, quest_id: 5972),
    ),
    #(
      "what the player holds changed",
      character_message.HeldChange,
      character_message.HeldChanged(facts:),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, trigger, direct) = row
    let #(probing, asked) =
      driver.steps(state: entered.character, rules:, messages: [
        character_message.Fired(trigger:),
      ])
    let assert [ToUnit(unit_message.Probe(from:, probe:))] = asked as name
    assert from == entered.character.address as name
    assert probing.probing == [character.Probing(probe:, trigger:)] as name
    let #(answered, outs) =
      character_rule.step(
        state: probing,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Faced(from: unit, probe:, facts:),
      )
    let #(taken_directly, expected) =
      character_rule.step(
        state: entered.character,
        rules:,
        now: world_entry_support.now(),
        message: direct,
      )
    assert outs == expected as name
    assert answered == State(..taken_directly, probing: [], probe_counter: 1)
      as name
  })
}

pub fn a_second_firing_of_a_trigger_while_its_probe_is_out_sends_no_second_probe_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let fire = character_message.Fired(trigger: character_message.ItemExpiry)
  let #(once, first) =
    driver.steps(state: entered.character, rules:, messages: [fire])
  assert list.length(first) == 1
  let #(twice, second) = driver.steps(state: once, rules:, messages: [fire])
  assert !list.any(second, fn(out) {
    case out {
      ToUnit(..) -> True
      _ -> False
    }
  })
    as "a trigger that fires again while its probe is out sends no second probe"
  assert twice.probing == once.probing as "and keeps the one in flight"
  // Another trigger has its own probe.
  let #(both, other) =
    driver.steps(state: once, rules:, messages: [
      character_message.Fired(trigger: character_message.OwedCompletion),
    ])
  assert list.length(both.probing) == 2
  let assert [ToUnit(unit_message.Probe(probe:, ..))] = other
  assert Ok(probe)
    != list.first(list.map(once.probing, fn(each) { each.probe }))
    as "each probe has its own number"
}

pub fn each_development_command_is_probed_while_another_of_its_kind_is_out_test() -> Nil {
  use <- owned_test.run(20_000)
  // A command is one decision of the player's: `!item 91747 1` and then `!item 12345 1`, or the
  // same twice, give two items, as each did when it ran the moment it was typed
  // (`dev_command.gleam`). Only the timer and the end of an input, which a probe already out
  // answers for, wait for it.
  let #(entered, rules) = driver.a_player_with(quests: [])
  let item = fn(item2_id, count) {
    character_message.ItemGiven(
      item2_id: Item2Id(item2_id),
      count:,
      logged_as: "dev command",
    )
  }
  let rows = [
    #("another item", item(91_747, 1), item(12_345, 1)),
    #("the same item again", item(91_747, 1), item(91_747, 1)),
    #(
      "another quest",
      character_message.QuestFinished(quest_id: 5972),
      character_message.QuestFinished(quest_id: 5973),
    ),
    #(
      "the same quest again",
      character_message.QuestFinished(quest_id: 5972),
      character_message.QuestFinished(quest_id: 5972),
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, first, second) = row
    let #(once, _) =
      driver.steps(state: entered.character, rules:, messages: [
        character_message.Fired(trigger: first),
      ])
    let #(twice, outs) =
      driver.steps(state: once, rules:, messages: [
        character_message.Fired(trigger: second),
      ])
    let assert [ToUnit(unit_message.Probe(..))] = outs
      as { reason <> ": the second command is probed" }
    assert list.map(twice.probing, fn(each) { each.trigger }) == [first, second]
      as { reason <> ": both commands wait for their facts" }
  })
}

pub fn a_faced_from_an_old_unit_or_for_no_probe_is_dropped_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let facts = facts_support.none()
  let #(probing, asked) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.Fired(trigger: character_message.ItemExpiry),
    ])
  let assert [ToUnit(unit_message.Probe(probe:, ..))] = asked
  let rows = [
    #(
      "from a unit that is not attached",
      probing,
      character_message.Faced(
        from: map_support.address(number: 99),
        probe:,
        facts:,
      ),
    ),
    #(
      "for a probe that was never sent",
      probing,
      character_message.Faced(from: unit, probe: probe + 40, facts:),
    ),
    #(
      "with no probe out",
      entered.character,
      character_message.Faced(from: unit, probe:, facts:),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, state, message) = row
    let #(after, outs) =
      character_rule.step(
        state:,
        rules:,
        now: world_entry_support.now(),
        message:,
      )
    assert is_debug_line(outs) as name
    assert after == state as name
  })
  // Answered once, a second answer to the same probe is dropped.
  let #(answered, _) =
    driver.steps(state: probing, rules:, messages: [
      character_message.Faced(from: unit, probe:, facts:),
    ])
  let #(_, outs) =
    driver.steps(state: answered, rules:, messages: [
      character_message.Faced(from: unit, probe:, facts:),
    ])
  assert is_debug_line(outs) as "a second answer to a probe is dropped"
}

pub fn a_pull_takes_its_id_from_its_own_counter_and_not_the_save_sequence_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let here = entered.unit.entered_at
  // A login that has asked five saves: the next save is 6, and the first pull is still 1.
  let state =
    State(
      ..entered.character,
      saves: character.Saves(..entered.character.saves, save_sequence: 5),
    )
  let #(pulling, outs) = driver.steps(state:, rules:, messages: [periodic_save])
  assert pulls_of(outs:) == [1]
    as "a pull takes the next number of its own counter, not the save sequence's"
  assert pulling.pull_counter == 1
  let #(saved, _) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.Reported(
        from: unit,
        request: 1,
        report: the_unit_reports(revision: 1, at: here, health: 90),
      ),
      the_answer_to_a_save(),
    ])
  assert saved.saves.save_sequence == 6 as "the save took the next save number"
  let #(_, outs) = driver.steps(state: saved, rules:, messages: [periodic_save])
  assert pulls_of(outs:) == [2]
    as "the second pull is 2, though the next save is 7"
}

pub fn a_camp_pull_supersedes_an_outstanding_periodic_pull_and_the_late_report_is_dropped_by_its_id_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let there = moved_to(place: entered.unit.entered_at, x: 100.0)
  let before_camp = the_unit_reports(revision: 1, at: there, health: 90)
  let after_camp = the_unit_reports(revision: 2, at: there, health: 80)
  let camp = character_message.Save(then: after_save.Camped)
  let reported = fn(request, report) {
    character_message.Reported(from: unit, request:, report:)
  }
  // A periodic pull, then the camp's: the camp's supersedes it.
  let #(periodic, _) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  let #(camping, outs) = driver.steps(state: periodic, rules:, messages: [camp])
  assert pulls_of(outs:) == [2] as "the camp pulls with a number of its own"
  assert deadlines_cancelled(outs:) == [1]
    as "the periodic pull's deadline is cancelled: it fires for nothing"
  assert deadlines_started(outs:) == [2]
  assert camping.pulling
    == Some(character.Pulling(request: 2, then: after_save.Camped))
  let #(late, outs) =
    driver.steps(state: camping, rules:, messages: [reported(1, before_camp)])
  assert is_debug_line(outs)
    as "the periodic pull's late report is dropped by its id"
  assert late.pulling == camping.pulling
  let #(saving, _) =
    driver.steps(state: camping, rules:, messages: [reported(2, after_camp)])
  assert saving.report == Some(after_camp)
    as "the camp saves with its own report, taken after its cleanup"
  assert saving.asking
    == Some(character_ask.SavingPlace(then: after_save.Camped))
  // The camp first, then a periodic save: it sends no pull while one is out.
  let #(camping, _) =
    driver.steps(state: entered.character, rules:, messages: [camp])
  let #(still, outs) =
    driver.steps(state: camping, rules:, messages: [periodic_save])
  assert pulls_of(outs:) == []
    as "a periodic save sends no pull while one is out"
  assert deadlines_started(outs:) == []
  assert still.pulling == camping.pulling
    && still.pull_counter == camping.pull_counter
  let #(saving, _) =
    driver.steps(state: still, rules:, messages: [reported(1, after_camp)])
  assert saving.report == Some(after_camp)
    as "the camp saves with its own report"
  assert saving.asking
    == Some(character_ask.SavingPlace(then: after_save.Camped))
}

pub fn the_report_deadline_is_per_pull_and_a_superseded_pulls_deadline_fires_for_nothing_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let camp = character_message.Save(then: after_save.Camped)
  let #(camping, _) =
    driver.steps(state: entered.character, rules:, messages: [
      periodic_save,
      camp,
    ])
  let #(after, outs) =
    driver.steps(state: camping, rules:, messages: [
      character_message.ReportLate(request: 1),
    ])
  assert is_debug_line(outs) as "a superseded pull's deadline fires for nothing"
  assert after == camping
  let #(_, outs) =
    driver.steps(state: camping, rules:, messages: [
      character_message.ReportLate(request: 2),
    ])
  let assert [Log(level: LogWarning, ..), Ask(..)] = outs
    as "the camp's own deadline saves the last report held, with a warning"
  Nil
}

/// What an out of a save is to the shell, in one word: a cancel, a deadline start, a tell to the
/// unit, an ask, a log, or the end of the save (`SaveDone`, with which an end of the connection
/// goes on); `other` is an out that ends a step in a way the end's save has no use for.
fn a_save_out_word(out: Out) -> String {
  case out {
    character_out.CancelsReportDeadline(..) -> "cancel"
    character_out.StartsReportDeadline(..) -> "deadline"
    ToUnit(unit_message.ReportNow(..)) -> "tell"
    Ask(..) -> "ask"
    Log(..) -> "log"
    SaveDone(then: after_save.Leaving(..)) -> "end"
    _ -> "other"
  }
}

pub fn a_save_of_an_end_returns_only_effects_the_shell_carries_out_in_every_state_of_the_pull_test() -> Nil {
  use <- owned_test.run(20_000)
  // `pull` and `final` give the outs of `Save(Leaving)`; the shell (`connection/state.saving`)
  // carries them out in the order given.
  let #(entered, rules) = driver.a_player_with(quests: [])
  let #(pulling, _) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  let ended = State(..entered.character, unit_ended: True)
  let rows = [
    #("no pull out", entered.character, ["deadline", "tell"], [1]),
    #("a pull out", pulling, ["cancel", "deadline", "tell"], [2]),
    #("the unit ended with a report held", ended, ["ask"], []),
    #(
      "the unit ended with none (a state the shell does not reach: the entry holds one)",
      State(..ended, report: None),
      ["log", "end"],
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, state, words, pulls) = row
    let #(_, outs) =
      driver.steps(state:, rules:, messages: [
        character_message.Save(then: after_save.Leaving(notice: None)),
      ])
    assert list.map(outs, a_save_out_word) == words
      as {
        name
        <> ": a cancel, a deadline start, a tell, an ask or a log, in the order the pull gives"
      }
    assert pulls_of(outs:) == pulls
      as { name <> ": the pull is numbered by the character's own count" }
  })
}

pub fn a_pull_starts_the_report_deadline_and_an_answer_cancels_it_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let #(pulling, outs) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  assert outs
    == [
      character_out.StartsSaveTimer,
      character_out.StartsReportDeadline(request: 1),
      ToUnit(unit_message.ReportNow(from: entered.character.address, request: 1)),
    ]
    as "a pull starts its deadline, then asks the unit, after the next save's timer"
  let #(_, outs) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.Reported(
        from: unit,
        request: 1,
        report: the_unit_reports(
          revision: 1,
          at: entered.unit.entered_at,
          health: 90,
        ),
      ),
    ])
  let assert [character_out.CancelsReportDeadline(request: 1), Ask(..)] = outs
    as "the answer cancels the deadline, then saves"
  Nil
}

pub fn a_report_not_answered_in_time_saves_with_the_last_report_held_and_a_warning_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let entry = entered.character.report
  let #(pulling, pulled) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  assert deadlines_started(outs: pulled) == [1]
    as "the pull started the deadline the host's timer fires"
  let #(after, outs) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.ReportLate(request: 1),
    ])
  let assert [Log(level: LogWarning, ..), Ask(..)] = outs
    as "a warning, then the save of the report held"
  assert after.report == entry && after.pulling == None
}

pub fn a_report_that_comes_after_the_deadline_is_dropped_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let #(pulling, pulled) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  assert deadlines_started(outs: pulled) == [1]
    as "the pull started the deadline the host's timer fires"
  let #(late, _) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.ReportLate(request: 1),
    ])
  let #(after, outs) =
    driver.steps(state: late, rules:, messages: [
      character_message.Reported(
        from: unit,
        request: 1,
        report: the_unit_reports(
          revision: 1,
          at: entered.unit.entered_at,
          health: 90,
        ),
      ),
    ])
  assert is_debug_line(outs)
    as "a report that comes after its deadline is dropped"
  assert after == late
}

pub fn a_map_change_taken_while_paused_is_bounced_whole_to_the_unit_and_one_taken_after_the_resume_is_carried_out_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let there = moved_to(place: entered.unit.entered_at, x: 500.0)
  let landing =
    character_message.Move(
      place: there,
      health: Some(736),
      told: None,
      kind: character_message.Landing,
    )
  // A command's move for a dead player: its saved health is 0 and it goes through.
  let command =
    character_message.Move(
      place: there,
      health: Some(0),
      told: Some("moved to the Holocrypt"),
      kind: character_message.Ordered,
    )
  let move_of = fn(move) { character_message.MapChange(from: unit, move:) }
  let paused = character_message.Pause
  let resumed = character_message.Resume
  let carried_out = fn(move) {
    driver.steps(state: entered.character, rules:, messages: [move_of(move)])
  }
  let list_rows = [
    #("a departure", landing),
    #("an administrative move with its line and saved health", command),
  ]
  list.each(list_rows, fn(row) {
    let #(name, move) = row
    // Pause, then the move: bounced whole to the unit, nothing else done.
    let #(held, outs) =
      driver.steps(state: entered.character, rules:, messages: [
        paused,
        move_of(move),
      ])
    assert outs
      == [
        ToUnit(unit_message.DepartureHeld(
          from: entered.character.address,
          move:,
        )),
      ]
      as name
    assert held.leaving == None && held.asking == None
      as "a bounced move starts no leave"
    // The move, then the pause: the leave began and the pause changes nothing of it.
    let #(expected_state, expected_outs) = carried_out(move)
    let #(leaving, outs) =
      driver.steps(state: entered.character, rules:, messages: [
        move_of(move),
        paused,
      ])
    assert outs == [] as name
    assert leaving.leaving == expected_state.leaving as name
    assert expected_outs != [] as name
    // Resume, then the move: carried out as it is with no pause.
    let #(_, outs) =
      driver.steps(state: entered.character, rules:, messages: [
        paused,
        resumed,
        move_of(move),
      ])
    assert outs == expected_outs as name
  })
  // A move from an old unit is dropped, paused or not.
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      paused,
      character_message.MapChange(
        from: map_support.address(number: 99),
        move: landing,
      ),
    ])
  assert is_debug_line(outs) as "a move from an old unit is dropped"
}

pub fn a_unit_gone_with_no_terminal_message_saves_the_last_report_and_ends_with_reason_8_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let entry = entered.character.report
  let lost = after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  // The unit stopped in the entry window: the report the character holds is the entry report.
  let #(after, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.UnitLost(from: unit),
    ])
  let assert [Log(level: LogWarning, ..), Ask(request: store.Move(..), kind:)] =
    outs
    as "a warning, then the entry report is saved"
  assert kind == character_ask.SavingPlace(then: lost)
  assert after.report == entry
  // After a terminal message already taken, or from another unit, it is dropped.
  let rows = [
    #("after a terminal message", [driver.unit_ended(unit)], unit),
    #("from another unit", [], map_support.address(number: 99)),
  ]
  list.each(rows, fn(row) {
    let #(name, before, from) = row
    let #(held, _) =
      driver.steps(state: entered.character, rules:, messages: before)
    let #(after, outs) =
      driver.steps(state: held, rules:, messages: [
        character_message.UnitLost(from:),
      ])
    assert is_debug_line(outs) as name
    assert after == held as name
  })
}

pub fn a_unit_failed_message_ends_the_character_as_end_for_does_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let failed = fn(notice) {
    character_message.UnitFailed(
      from: unit,
      text: "the unit failed",
      notice:,
      report: the_unit_reports(
        revision: 1,
        at: movement.place(state: entered.unit.movement),
        health: 100,
      ),
    )
  }
  // `end_for` writes no notice (`state.gleam`); a copy the unit cannot take tells the client
  // reason 8 (`take.gleam` `copied`).
  let rows = [
    #("a refused innate choice or an invalid camp: no notice", None),
    #("a failed copy: reason 8", Some(disconnect_reason.LostUserServer)),
  ]
  list.each(rows, fn(row) {
    let #(name, notice) = row
    let #(_, outs) =
      driver.steps(state: entered.character, rules:, messages: [failed(notice)])
    assert outs == [character_out.Fails(text: "the unit failed", notice:)]
      as name
  })
  let rows = [
    #(
      "another unit's",
      [],
      character_message.UnitFailed(
        from: map_support.address(number: 99),
        text: "x",
        notice: None,
        report: the_unit_reports(
          revision: 1,
          at: movement.place(state: entered.unit.movement),
          health: 100,
        ),
      ),
    ),
    #("after a terminal message", [driver.unit_ended(unit)], failed(None)),
  ]
  list.each(rows, fn(row) {
    let #(name, before, message) = row
    let #(held, _) =
      driver.steps(state: entered.character, rules:, messages: before)
    let #(after, outs) = driver.steps(state: held, rules:, messages: [message])
    assert is_debug_line(outs) as name
    assert after == held as name
  })
}

pub fn a_terminal_message_with_a_report_answers_an_outstanding_pull_and_a_second_answer_is_dropped_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let here = entered.unit.entered_at
  let there = moved_to(place: here, x: 100.0)
  let last = the_unit_reports(revision: 5, at: there, health: 70)
  let lost = after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  // A pull is out when the map ends: the last message answers it, and the save carries its report.
  let #(pulling, _) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  let #(after, outs) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.MapEnded(from: unit, report: last),
    ])
  assert deadlines_cancelled(outs:) == [1]
    as "the pull is answered: its deadline is cancelled"
  let assert [_, Log(level: LogWarning, ..), Ask(..)] = outs
  assert after.report == Some(last)
    && after.pulling == None
    && after.asking == Some(character_ask.SavingPlace(then: lost))
    as "it is saved with the last message's report"
  let #(_, outs) =
    driver.steps(state: after, rules:, messages: [
      character_message.Reported(
        from: unit,
        request: 1,
        report: the_unit_reports(revision: 6, at: there, health: 60),
      ),
    ])
  assert is_debug_line(outs)
    as "a report that follows the last message is not wanted"
  // No pull is out and a leave is: the report is only held, and the leave goes on.
  let leaving =
    State(
      ..entered.character,
      leaving: Some(character.Leaving(
        unit:,
        then: character_ask.ToCharacterSelect,
        left: True,
        ended: False,
      )),
    )
  let #(after, outs) =
    driver.steps(state: leaving, rules:, messages: [
      character_message.UnitEnded(
        from: unit,
        carried: unit_carried.Carried(
          ..game_connection_support.carried(),
          report_seq: 5,
        ),
        report: Some(last),
      ),
    ])
  assert after.report == Some(last) as "with no pull out the report is held"
  assert deadlines_cancelled(outs:) == []
  // A report that answered the pull is not answered again by a later end: the older report of
  // the end is not newer than the one held, so the held one is saved.
  let #(answered, _) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.Reported(
        from: unit,
        request: 1,
        report: the_unit_reports(revision: 3, at: there, health: 90),
      ),
      the_answer_to_a_save(),
    ])
  let #(_, outs) =
    driver.steps(state: answered, rules:, messages: [
      character_message.MapEnded(
        from: unit,
        report: the_unit_reports(revision: 2, at: here, health: 10),
      ),
    ])
  assert deadlines_cancelled(outs:) == []
    as "no pull is out, so none is answered"
  let assert [
    Log(level: LogWarning, ..),
    Ask(request: store.Move(store.SavePlace(place:, ..)), ..),
  ] = outs
  assert place == there as "the report held, which is newer, is the one saved"
}

pub fn a_unit_failed_message_is_saved_with_its_report_as_a_maps_end_is_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let there = moved_to(place: entered.unit.entered_at, x: 100.0)
  let last = the_unit_reports(revision: 5, at: there, health: 70)
  // A pull is out when the unit fails: its failure answers it, as a map's end does, and the
  // report it carries is the one the character holds when the connection ends.
  let #(pulling, _) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  let #(after, outs) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.UnitFailed(
        from: unit,
        text: "the unit failed",
        notice: None,
        report: last,
      ),
    ])
  assert deadlines_cancelled(outs:) == [1]
    as "the pull is answered: its deadline is cancelled"
  assert after.report == Some(last) && after.pulling == None
    as "the report of the failure is held and no pull is out"
  assert list.last(outs)
    == Ok(character_out.Fails(text: "the unit failed", notice: None))
    as "the connection ends as a failure does, after the report is taken"
  // With no pull out the report is only held.
  let #(after, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.UnitFailed(
        from: unit,
        text: "the unit failed",
        notice: None,
        report: last,
      ),
    ])
  assert after.report == Some(last) as "with no pull out the report is held"
  assert deadlines_cancelled(outs:) == []
}

/// A unit that sent its last message answers no pull, so the connection's end saves the place
/// the failure's report carried: the save asks the store with it at once, and no pull is sent to
/// the unit or waits for a deadline.
pub fn a_unit_that_fails_leaves_the_place_it_last_stood_at_to_be_saved_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let there = moved_to(place: entered.unit.entered_at, x: 100.0)
  let last = the_unit_reports(revision: 5, at: there, health: 70)
  let #(failed, _) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.UnitFailed(
        from: unit,
        text: "the unit failed",
        notice: None,
        report: last,
      ),
    ])
  let #(after, outs) =
    driver.steps(state: failed, rules:, messages: [
      character_message.Save(then: after_save.Leaving(notice: None)),
    ])
  let assert [Ask(request: store.Move(store.SavePlace(place:, ..)), ..)] = outs
    as "the pull is answered from the held report: one save, no pull to the unit"
  assert place == there as "the place the unit last stood at is the one saved"
  assert after.pulling == None && after.pull_counter == failed.pull_counter
    as "no pull is out and none was counted"
}

pub fn grant_refuses_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 12078 holds flags 0x4000, a deprecated item (`item_property.is_deprecated`): a grant
  // of it is refused with one system line, and the buy, buy back and drop of one are
  // `vendor_purchase_test`'s.
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = Rules(..rules, dev_commands: True)
  let facts =
    facts_support.at(
      picture: vendor_support.picture_with_walker(gap: 1.0),
      now_ms: 0,
    )
  let #(after, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.ItemsGiven(
        facts:,
        item2_id: Item2Id(12_078),
        count: 1,
        logged_as: "dev command !item 12078 1",
      ),
    ])
  assert driver.written_ids(outs:)
    == [chat.system_line_frame(text: "").message_id]
    as "Given: one system line says so"
  assert !list.any(outs, fn(out) {
    case out {
      Ask(..) | character_out.Draw(..) -> True
      _ -> False
    }
  })
    as "nothing is asked of the store"
  assert after.items == entered.character.items as "the bags are as they were"
  assert !list.any(driver.logs(outs:), fn(log) { log.0 == LogInfo })
    as "no 'gave' log line is written for a grant that was refused"
}

// ---- a map that ended while the world stands (`MapLost`) ----

fn a_map_lost(
  from from: unit_address.UnitAddress,
  report report: unit_report.Report,
) -> character_message.Message {
  character_message.MapLost(
    from:,
    carried: unit_carried.Carried(
      ..game_connection_support.carried(),
      report_seq: 5,
    ),
    report:,
  )
}

pub fn a_map_lost_saves_the_last_report_gives_up_the_stay_and_asks_the_host_to_rejoin_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let there = moved_to(place: entered.unit.entered_at, x: 100.0)
  let last = the_unit_reports(revision: 5, at: there, health: 70)
  let rejoining = after_save.Rejoining(place: last.place, health: last.health)
  // A pull is out when the map's run ends: the last message answers it, the stay's timers and
  // chat groups end as a map change's do, and the report's place is saved before the rejoin.
  let #(pulling, _) =
    driver.steps(state: entered.character, rules:, messages: [periodic_save])
  let #(after, outs) =
    driver.steps(state: pulling, rules:, messages: [
      a_map_lost(from: unit, report: last),
    ])
  assert deadlines_cancelled(outs:) == [1]
    as "the pull is answered: its deadline is cancelled"
  assert list.contains(outs, character_out.CancelsStayTimers)
    as "the stay's timers end, as the next entry starts them again"
  assert !list.any(outs, fn(out) {
    case out {
      ToUnit(unit_message.Leave(..)) -> True
      _ -> False
    }
  })
    as "the unit has ended: it is told nothing"
  assert after.report == Some(last)
    && after.pulling == None
    && after.unit_ended
    && after.asking == Some(character_ask.SavingPlace(then: rejoining))
    as "it is saved with the last message's report, and the host rejoins after the save"
  let #(_, outs) =
    driver.steps(state: after, rules:, messages: [the_answer_to_a_save()])
  let assert [SaveDone(then:)] = outs
  assert then == rejoining as "the save's answer hands the rejoin to the host"
  // The message of a unit the character is not attached to is dropped.
  let other = map_support.address(number: 99)
  let #(same, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      a_map_lost(from: other, report: last),
    ])
  assert is_debug_line(outs) && same == entered.character
    as "another unit's map loss is dropped"
}

pub fn a_leave_already_started_wins_over_a_map_lost_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let there = moved_to(place: entered.unit.entered_at, x: 100.0)
  let last = the_unit_reports(revision: 5, at: there, health: 70)
  let lost = a_map_lost(from: unit, report: last)
  let to_select = character_ask.ToCharacterSelect
  let join_at =
    character_ask.JoinAt(place: there, health: Some(40), told: Some("moved"))
  let answered = fn(outcome) { character_message.Answered(outcome:) }
  let leaving = fn(then: character_ask.AfterLeave, left: Bool) {
    State(
      ..entered.character,
      asking: case left {
        True -> None
        False -> Some(character_ask.LeavingMap(then:))
      },
      leaving: Some(character.Leaving(unit:, then:, left:, ended: False)),
    )
  }
  // Order 1: the leave started, then the map's loss arrives. The loss is the old unit's end, so
  // the leave goes on to where it was going; nothing is saved and no rejoin is made.
  // The leave that goes on cancels the stay's timers first, as the unit is gone.
  let rows = [
    #("a camp whose map answered", leaving(to_select, True), [lost], [
      "timers",
      "to select",
    ]),
    #("a move whose map answered", leaving(join_at, True), [lost], [
      "timers",
      "joins",
    ]),
    #(
      "a camp whose map has not answered",
      leaving(to_select, False),
      [lost, answered(character_ask.NotRunning)],
      ["timers", "to select"],
    ),
    #(
      "a move whose map has not answered",
      leaving(join_at, False),
      [lost, answered(character_ask.NotRunning)],
      ["timers", "joins"],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, state, messages, expected) = row
    let #(after, outs) = driver.steps(state:, rules:, messages:)
    assert leave_words(outs) == expected as name
    assert after.leaving == None && after.report == Some(last) as name
    assert !list.any(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
      as { name <> ": no save and no rejoin" }
  })
  let #(half, quiet) =
    driver.steps(state: leaving(to_select, False), rules:, messages: [lost])
  assert quiet == []
    && half.leaving
    == Some(character.Leaving(unit:, then: to_select, left: False, ended: True))
    as "the loss waits for the map's answer, as the unit's end does"
  // Order 2: the loss arrives with a pull for a logout or a camp out. The pull's continuation is
  // kept: the report saves as the pull's would, and the logout or camp goes on after it.
  let #(logging_out, _) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.Save(then: after_save.Leaving(notice: None)),
    ])
  let #(after, outs) =
    driver.steps(state: logging_out, rules:, messages: [lost])
  assert after.asking
    == Some(character_ask.SavingPlace(then: after_save.Leaving(notice: None)))
    as "a logout's pull answered by the loss saves for the logout"
  assert !list.any(outs, fn(out) {
    case out {
      SaveDone(..) -> True
      _ -> False
    }
  })
  let #(camping, _) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.Save(then: after_save.Camped),
    ])
  let #(saving, _) = driver.steps(state: camping, rules:, messages: [lost])
  assert saving.asking
    == Some(character_ask.SavingPlace(then: after_save.Camped))
    as "a camp's pull answered by the loss saves for the camp"
  let #(camped, outs) =
    driver.steps(state: saving, rules:, messages: [the_answer_to_a_save()])
  assert leave_words(outs) == ["asks the camp's leave"]
  assert camped.leaving
    == Some(character.Leaving(unit:, then: to_select, left: False, ended: True))
    as "the camp's leave is held with the old unit's end already come, so the map's answer ends it"
  let #(done, outs) =
    driver.steps(state: camped, rules:, messages: [
      answered(character_ask.NotRunning),
    ])
  assert leave_words(outs) == ["timers", "to select"] && done.leaving == None
    as "the camp ends at the map's answer"
}

// ---- a periodic place save equal to the last acknowledged one is not asked ----

/// The save timer fires at `ms` and the unit answers the pull with `report`: the state and the
/// outs of the report's step.
fn a_periodic_save_at(
  state state: character.State,
  rules rules: Rules,
  ms ms: Int,
  report report: unit_report.Report,
) -> #(character.State, List(Out)) {
  let #(pulling, _) =
    driver.steps_at(state:, rules:, ms:, messages: [periodic_save])
  let assert Some(character.Pulling(request:, ..)) = pulling.pulling
    as "the timer pulls the unit's report"
  driver.steps_at(state: pulling, rules:, ms:, messages: [
    character_message.Reported(from: state.unit, request:, report:),
  ])
}

/// The state after the save the character asked is answered as saved.
fn acknowledged_at(
  state state: character.State,
  rules rules: Rules,
  ms ms: Int,
) -> character.State {
  driver.steps_at(state:, rules:, ms:, messages: [the_answer_to_a_save()]).0
}

/// The save requests the outs ask the store.
fn saves_asked(outs outs: List(Out)) -> List(store.MoveRequest) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Move(request:), kind: character_ask.SavingPlace(..)) ->
        Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// Whether a periodic save's report step asked nothing and ended as the rule says a skipped save
/// ends: the deadline cancelled, `SaveDone(Playing)`, the report held, no pull, no ask, and no
/// sequence number used.
fn is_a_skipped_save(
  before before: character.State,
  after after: character.State,
  outs outs: List(Out),
  report report: unit_report.Report,
) -> Bool {
  let assert Some(character.Pulling(request:, ..)) = before.pulling
    as "the report answers a pull"
  outs
  == [
    character_out.CancelsReportDeadline(request:),
    SaveDone(then: after_save.Playing),
  ]
  && after.report == Some(report)
  && after.pulling == None
  && after.asking == None
  && after.saves.save_sequence == before.saves.save_sequence
}

/// Whether the periodic save at `ms` of `report` is skipped: nothing is asked.
fn a_periodic_save_is_skipped_at(
  state state: character.State,
  rules rules: Rules,
  ms ms: Int,
  report report: unit_report.Report,
) -> Bool {
  let #(pulling, _) =
    driver.steps_at(state:, rules:, ms:, messages: [periodic_save])
  let #(after, outs) =
    driver.steps_at(state: pulling, rules:, ms:, messages: [
      character_message.Reported(
        from: state.unit,
        request: pulling.pull_counter,
        report:,
      ),
    ])
  case saves_asked(outs:) {
    [] -> is_a_skipped_save(before: pulling, after:, outs:, report:)
    [_, ..] -> False
  }
}

/// The age the last acknowledged save may reach before an equal periodic save is asked again:
/// 300_000 ms, a server choice (`place_save`).
const the_age_that_asks_again_ms = 300_000

pub fn an_unchanged_place_save_is_not_asked_until_the_last_write_is_old_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let here = entered.unit.entered_at
  let first = the_unit_reports(revision: 1, at: here, health: 90)
  let again = the_unit_reports(revision: 2, at: here, health: 90)
  let #(saving, outs) =
    a_periodic_save_at(state: entered.character, rules:, ms: 0, report: first)
  assert list.length(saves_asked(outs:)) == 1
    as "no save has been acknowledged: the first save is asked"
  let saved = acknowledged_at(state: saving, rules:, ms: 0)
  // The age counts from the last acknowledged write: this server's own choice, a guess.
  let rows = [
    #("equal input, 60_000 ms after the last write", 60_000, True),
    #(
      "equal input, one millisecond under the age",
      the_age_that_asks_again_ms - 1,
      True,
    ),
    #("equal input, at the age", the_age_that_asks_again_ms, False),
    #("equal input, past the age", the_age_that_asks_again_ms + 60_000, False),
  ]
  list.each(rows, fn(row) {
    let #(name, ms, skipped) = row
    let #(pulling, _) =
      driver.steps_at(state: saved, rules:, ms:, messages: [periodic_save])
    let #(after, outs) =
      driver.steps_at(state: pulling, rules:, ms:, messages: [
        character_message.Reported(
          from: entered.unit.address,
          request: pulling.pull_counter,
          report: again,
        ),
      ])
    case skipped {
      True -> {
        assert is_a_skipped_save(before: pulling, after:, outs:, report: again)
          as name
        assert after.saves.save_sequence == saved.saves.save_sequence
          as { name <> ": no sequence number used" }
      }
      False -> {
        let assert [request] = saves_asked(outs:) as name
        let store.SavePlace(save_sequence:, ..) = request
        assert save_sequence == saved.saves.save_sequence + 1 as name
      }
    }
  })
}

/// Each input field of a save by name, with whether it differs between the two saves: the fields
/// that name the write (who asks, the epoch, the number and the time) are no input and are left
/// out. The pattern holds every field of `SavePlace` with none left to `..`, so a field added to
/// the store's request fails to compile here until it is listed.
fn the_input_fields(
  one one: store.MoveRequest,
  other other: store.MoveRequest,
) -> List(#(String, Bool)) {
  let store.SavePlace(
    account_id: _,
    character_id: _,
    session_epoch: _,
    save_sequence: _,
    saved_at_unix_ms: _,
    place:,
    health:,
    experience:,
    rest_experience:,
    path_experience:,
    level:,
    quests:,
    action_sets:,
    daily_login:,
    return_place: _,
    copy: _,
    wear:,
  ) = one
  [
    #("place", place != other.place),
    #("health", health != other.health),
    #("experience", experience != other.experience),
    #("rest_experience", rest_experience != other.rest_experience),
    #("path_experience", path_experience != other.path_experience),
    #("level", level != other.level),
    #("quests", quests != other.quests),
    #("action_sets", action_sets != other.action_sets),
    #("daily_login", daily_login != other.daily_login),
    #("wear", wear != other.wear),
  ]
}

/// The input fields in which two saves differ.
fn the_fields_that_differ(
  one one: store.MoveRequest,
  other other: store.MoveRequest,
) -> List(String) {
  list.filter_map(the_input_fields(one:, other:), fn(field) {
    case field.1 {
      True -> Ok(field.0)
      False -> Error(Nil)
    }
  })
}

/// One row of the table of changes: what differs in the second save, in the character before the
/// first save, in the character after it, and in the report (`place` and `health`).
type Change {
  Change(
    field: String,
    why: String,
    before: fn(character.State) -> character.State,
    after: fn(character.State) -> character.State,
    place: fn(start_place.Place) -> start_place.Place,
    health: Int,
  )
}

fn a_change(field field: String, why why: String) -> Change {
  Change(
    field:,
    why:,
    before: fn(state) { state },
    after: fn(state) { state },
    place: fn(place) { place },
    health: 90,
  )
}

pub fn a_place_save_differing_in_any_one_field_is_asked_test() -> Nil {
  use <- owned_test.run(60_000)
  let progress_of = fn(first) {
    let count = quest_support.objective_count(quest_id: 1804)
    quest_support.accepted(quest_id: 1804, progress: [
      first,
      ..list.repeat(0, count - 1)
    ])
  }
  let in_log = fn(rows) {
    fn(state: character.State) {
      State(..state, quests: quest_support.log_of(rows:))
    }
  }
  let a_spellslinger = fn(rows) {
    fn(state: character.State) {
      let judged =
        limited.judged_with_rows(
          tables: character_tables.shared(),
          class_id: limited.spellslinger,
          level: 10,
          rows:,
        )
      State(..state, action_sets: judged.saved)
    }
  }
  let slots = limited.rows_of(set: 0, ids: limited.ids_a)
  let changes = [
    Change(..a_change(field: "place", why: "the unit moved"), place: fn(place) {
      moved_to(place:, x: 100.0)
    }),
    Change(..a_change(field: "health", why: "the unit was hurt"), health: 40),
    Change(
      ..a_change(field: "experience", why: "a kill gave experience"),
      after: fn(state) { State(..state, experience: state.experience + 100) },
    ),
    Change(
      ..a_change(field: "rest_experience", why: "the rested pool changed"),
      after: fn(state) {
        State(..state, rest_experience: state.rest_experience + 50)
      },
    ),
    Change(
      ..a_change(field: "path_experience", why: "a path gained experience"),
      after: fn(state) {
        State(
          ..state,
          path_experience: store.PathExperience(
            ..state.path_experience,
            explorer: state.path_experience.explorer + 10,
          ),
        )
      },
    ),
    Change(
      ..a_change(field: "level", why: "the character rose a level"),
      after: fn(state) {
        State(
          ..state,
          loaded: store.Character(..state.loaded, level: state.loaded.level + 1),
        )
      },
    ),
    Change(
      ..a_change(field: "quests", why: "a quest row's progress changed"),
      before: in_log([progress_of(0)]),
      after: in_log([progress_of(1)]),
    ),
    Change(
      ..a_change(field: "action_sets", why: "an action slot changed"),
      before: a_spellslinger(limited.with_rows(slots:, tiers: [], amps: [])),
      after: a_spellslinger(
        limited.with_rows(
          slots: limited.rows_of(set: 0, ids: limited.ids_b),
          tiers: [],
          amps: [],
        ),
      ),
    ),
    Change(
      ..a_change(field: "action_sets", why: "an ability tier changed"),
      before: a_spellslinger(limited.with_rows(slots:, tiers: [], amps: [])),
      after: a_spellslinger(
        limited.with_rows(slots:, tiers: [#(0, 20_684, 2)], amps: []),
      ),
    ),
    Change(
      ..a_change(field: "action_sets", why: "an AMP was taken"),
      before: a_spellslinger(limited.with_rows(slots:, tiers: [], amps: [])),
      after: a_spellslinger(
        limited.with_rows(slots:, tiers: [], amps: [#(0, 220)]),
      ),
    ),
    Change(
      ..a_change(field: "daily_login", why: "a login day was claimed"),
      after: fn(state) {
        State(
          ..state,
          daily_login: store.HeldDailyLogin(
            login_days: 1,
            streak: 1,
            last_login_day: 1,
            claimed_through: 1,
          ),
        )
      },
    ),
    Change(
      ..a_change(field: "wear", why: "a death wore the gear"),
      after: fn(state) {
        State(
          ..state,
          items: list.map(state.items, fn(item) {
            store.HeldItem(
              ..item,
              words: store.ItemWords(..item.words, durability_lost: 1),
            )
          }),
        )
      },
    ),
  ]
  let #(entered, rules) = driver.a_player_with(quests: [])
  let first_ms = 10_000
  let second_ms = 40_000
  let the_differing_save = fn(
    change: Change,
    player: Player,
    rules: Rules,
    unchanged_is_skipped: Bool,
  ) {
    let here = player.unit.entered_at
    let first = the_unit_reports(revision: 1, at: here, health: 90)
    let #(saving, outs) =
      a_periodic_save_at(
        state: change.before(player.character),
        rules:,
        ms: first_ms,
        report: first,
      )
    let assert [held] = saves_asked(outs:)
      as { change.why <> ": the first save is asked" }
    let saved = acknowledged_at(state: saving, rules:, ms: first_ms)
    assert a_periodic_save_is_skipped_at(
        state: saved,
        rules:,
        ms: second_ms,
        report: the_unit_reports(revision: 2, at: here, health: 90),
      )
      == unchanged_is_skipped
      as { change.why <> ": with nothing changed the same save is skipped" }
    let #(_, outs) =
      a_periodic_save_at(
        state: change.after(saved),
        rules:,
        ms: second_ms,
        report: the_unit_reports(
          revision: 2,
          at: change.place(here),
          health: change.health,
        ),
      )
    let assert [asked] = saves_asked(outs:)
      as { change.why <> ": the changed save is asked" }
    assert the_fields_that_differ(one: held, other: asked) == [change.field]
      as { change.why <> ": it differs from the held save in this field alone" }
    list.map(the_input_fields(one: held, other: asked), fn(field) { field.0 })
  }
  let the_fields =
    list.map(changes, fn(change) {
      the_differing_save(change, entered, rules, True)
    })
  // A running timed quest's time left falls with the clock: nothing else differs.
  use tables <- quest_support.with_time_limits(limits: [#(1872, 60_000)])
  let #(timed, timed_rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
    ])
  let running =
    Change(
      ..a_change(field: "quests", why: "a running timed quest's time left fell"),
      health: 90,
    )
  // Its time left falls with the clock, so even with nothing changed the second save differs.
  let the_fields =
    list.flatten([
      the_differing_save(running, timed, timed_rules, False),
      ..the_fields
    ])
  let fields_with_a_row =
    list.map([running, ..changes], fn(change) { change.field })
  assert list.sort(list.unique(fields_with_a_row), string.compare)
    == list.sort(list.unique(the_fields), string.compare)
    as "every input field of the save has a row: a new field has none until it is given one"
}

/// The request a pull out of `state` waits on.
fn the_request_of_the_pull(state state: character.State) -> Int {
  let assert Some(character.Pulling(request:, ..)) = state.pulling
    as "a pull is out"
  request
}

/// What each save the outs ask leads to.
fn what_the_saves_asked_lead_to(
  outs outs: List(Out),
) -> List(after_save.AfterSave) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Move(..), kind: character_ask.SavingPlace(then:)) ->
        Ok(then)
      _ -> Error(Nil)
    }
  })
}

pub fn a_save_that_ends_or_warns_is_asked_even_when_equal_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let here = entered.unit.entered_at
  let first = the_unit_reports(revision: 1, at: here, health: 90)
  let again = the_unit_reports(revision: 2, at: here, health: 90)
  let #(saving, _) =
    a_periodic_save_at(
      state: entered.character,
      rules:,
      ms: 10_000,
      report: first,
    )
  let saved = acknowledged_at(state: saving, rules:, ms: 10_000)
  assert a_periodic_save_is_skipped_at(
    state: saved,
    rules:,
    ms: 40_000,
    report: again,
  )
    as "the periodic save of the same input, 30_000 ms after the last write, is skipped"
  let lost = after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  let leaving = after_save.Leaving(notice: None)
  let rejoining = after_save.Rejoining(place: again.place, health: again.health)
  let at = fn(state, messages) {
    driver.steps_at(state:, rules:, ms: 40_000, messages:)
  }
  let rows = [
    #("a camp", after_save.Camped, fn() {
      at(saved, [character_message.Camped(from: unit, report: again)]).1
    }),
    #("a logout", leaving, fn() {
      let #(pulling, _) = at(saved, [character_message.Save(then: leaving)])
      at(pulling, [
        character_message.Reported(
          from: unit,
          request: the_request_of_the_pull(state: pulling),
          report: again,
        ),
      ]).1
    }),
    #("a map lost, which the host rejoins", rejoining, fn() {
      at(saved, [a_map_lost(from: unit, report: again)]).1
    }),
    #(
      "a report that is late: the report held is saved with a warning",
      after_save.Playing,
      fn() {
        let #(pulling, _) = at(saved, [periodic_save])
        at(pulling, [
          character_message.ReportLate(request: the_request_of_the_pull(
            state: pulling,
          )),
        ]).1
      },
    ),
    #(
      "a report that never came: the place the player entered at is saved with a warning",
      after_save.Playing,
      fn() {
        let #(pulling, _) =
          driver.steps_at(
            state: entered.character,
            rules:,
            ms: 10_000,
            messages: [
              periodic_save,
            ],
          )
        let #(entry_saving, _) =
          driver.steps_at(state: pulling, rules:, ms: 10_000, messages: [
            character_message.ReportLate(request: the_request_of_the_pull(
              state: pulling,
            )),
          ])
        let entry_saved =
          acknowledged_at(state: entry_saving, rules:, ms: 10_000)
        let #(pulling, _) = at(entry_saved, [periodic_save])
        at(pulling, [
          character_message.ReportLate(request: the_request_of_the_pull(
            state: pulling,
          )),
        ]).1
      },
    ),
    #("a unit that ended while the player played", lost, fn() {
      at(saved, [driver.unit_ended(unit)]).1
    }),
  ]
  list.each(rows, fn(row) {
    let #(name, then, outs) = row
    let outs = outs()
    assert what_the_saves_asked_lead_to(outs:) == [then]
      as {
        name <> ": asked, though its input equals the last acknowledged save's"
      }
  })
}

/// The answer the store gives a place save.
fn a_save_answered(
  answer answer: store.MoveAnswer,
) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: store.ForMove(answer:)),
  )
}

pub fn the_last_save_is_set_only_by_a_place_saved_answer_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let here = entered.unit.entered_at
  let there = moved_to(place: here, x: 100.0)
  let at_here = fn(revision) {
    the_unit_reports(revision:, at: here, health: 90)
  }
  let at_there = fn(revision) {
    the_unit_reports(revision:, at: there, health: 90)
  }
  let answers = [
    #("PlaceSaved", store.PlaceSaved, True),
    #("NothingSaved", store.NothingSaved, False),
    #("PlaceRefused", store.PlaceRefused(constraint: "a_check"), False),
    #("QuestLogRefused", store.QuestLogRefused(constraint: "a_check"), False),
    #("ActionSetRefused", store.ActionSetRefused(constraint: "a_check"), False),
    #("HealthRefused", store.HealthRefused, False),
    #("ExperienceRefused", store.ExperienceRefused, False),
  ]
  list.each(answers, fn(row) {
    let #(name, answer, sets_it) = row
    // No save was acknowledged before: the answer to the first save decides whether the equal
    // save that follows is skipped.
    let #(saving, _) =
      a_periodic_save_at(
        state: entered.character,
        rules:,
        ms: 10_000,
        report: at_here(1),
      )
    let answered =
      driver.steps_at(state: saving, rules:, ms: 10_000, messages: [
        a_save_answered(answer:),
      ]).0
    assert a_periodic_save_is_skipped_at(
        state: answered,
        rules:,
        ms: 40_000,
        report: at_here(2),
      )
      == sets_it
      as {
        name
        <> ": the answer to the first save sets the last save only when it is PlaceSaved"
      }
    // A save was acknowledged before: another answer leaves it as it was.
    let acknowledged =
      acknowledged_at(
        state: a_periodic_save_at(
          state: entered.character,
          rules:,
          ms: 10_000,
          report: at_here(1),
        ).0,
        rules:,
        ms: 10_000,
      )
    let #(moved, outs) =
      a_periodic_save_at(
        state: acknowledged,
        rules:,
        ms: 40_000,
        report: at_there(2),
      )
    assert list.length(saves_asked(outs:)) == 1
      as { name <> ": a save of another place is asked" }
    let answered =
      driver.steps_at(state: moved, rules:, ms: 40_000, messages: [
        a_save_answered(answer:),
      ]).0
    assert a_periodic_save_is_skipped_at(
        state: answered,
        rules:,
        ms: 70_000,
        report: at_here(3),
      )
      == !sets_it
      as {
        name
        <> ": a save equal to the last acknowledged is skipped unless the answer made another place the last"
      }
  })
}

pub fn a_quest_turn_in_clears_the_last_save_so_the_next_equal_save_is_asked_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(dorian, rules, facts) =
    dorian_support.a_player_at_dorian(tables: character_tables.shared())
  let report = fn(revision) {
    the_unit_reports(revision:, at: dorian.unit.entered_at, health: 90)
  }
  let #(saving, _) =
    a_periodic_save_at(
      state: dorian.character,
      rules:,
      ms: 10_000,
      report: report(1),
    )
  let saved = acknowledged_at(state: saving, rules:, ms: 10_000)
  assert a_periodic_save_is_skipped_at(
    state: saved,
    rules:,
    ms: 40_000,
    report: report(2),
  )
    as "without a turn-in the equal save is skipped"
  // The turn-in writes the place, the health and the daily login the character held, with no
  // check against the last save: the last acknowledged save no longer says what the store holds.
  let #(turning, outs) =
    driver.steps_at(state: saved, rules:, ms: 20_000, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: character_intent_support.turn_in_of(quest_id: 10_520),
        facts:,
      ),
    ])
  let #(turning, _) = case outs {
    [character_out.Draw(count:)] ->
      driver.steps_at(state: turning, rules:, ms: 20_000, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    _ -> #(turning, outs)
  }
  assert turning.asking != None as "the turn-in is asked"
  let #(after, _) =
    driver.steps_at(state: turning, rules:, ms: 20_000, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(answer: store.ForItems(
          answer: store.ItemsNotSaved,
        )),
      ),
    ])
  let #(_, outs) =
    a_periodic_save_at(state: after, rules:, ms: 40_000, report: report(3))
  assert list.length(saves_asked(outs:)) == 1
    as "the save after the turn-in is asked, though its input equals the acknowledged save's"
  Nil
}

pub fn a_save_with_no_answer_in_time_clears_the_last_save_so_the_next_equal_save_is_asked_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let here = entered.unit.entered_at
  let there = moved_to(place: here, x: 100.0)
  let #(saving, _) =
    a_periodic_save_at(
      state: entered.character,
      rules:,
      ms: 10_000,
      report: the_unit_reports(revision: 1, at: here, health: 90),
    )
  let saved = acknowledged_at(state: saving, rules:, ms: 10_000)
  // A save of another place gets no answer in time: the store may have written it, so the
  // place it holds is no longer the one acknowledged before.
  let #(moved, outs) =
    a_periodic_save_at(
      state: saved,
      rules:,
      ms: 40_000,
      report: the_unit_reports(revision: 2, at: there, health: 90),
    )
  assert list.length(saves_asked(outs:)) == 1
    as "a save of another place is asked"
  let #(unknown, _) =
    driver.steps_at(state: moved, rules:, ms: 40_000, messages: [
      character_message.Answered(outcome: character_ask.NoAnswerInTime),
    ])
  let #(_, outs) =
    a_periodic_save_at(
      state: unknown,
      rules:,
      ms: 70_000,
      report: the_unit_reports(revision: 3, at: here, health: 90),
    )
  assert list.length(saves_asked(outs:)) == 1
    as "the save of the first place is asked, though its input equals the acknowledged save's"
  Nil
}

pub fn a_skipped_save_leaves_the_age_counting_from_the_last_write_and_uses_no_sequence_number_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let here = entered.unit.entered_at
  let report = fn(revision) {
    the_unit_reports(revision:, at: here, health: 90)
  }
  let #(saving, _) =
    a_periodic_save_at(
      state: entered.character,
      rules:,
      ms: 0,
      report: report(1),
    )
  let saved = acknowledged_at(state: saving, rules:, ms: 0)
  let sequence = saved.saves.save_sequence
  // The save timer fires every 60_000 ms: four ticks are skipped, the fifth is 300_000 ms after
  // the write and is asked, numbered with the next number after the write's.
  let ticks = [1, 2, 3, 4]
  let skipped =
    list.fold(ticks, saved, fn(state, tick) {
      let ms = tick * 60_000
      let #(pulling, _) =
        driver.steps_at(state:, rules:, ms:, messages: [periodic_save])
      let #(after, outs) =
        driver.steps_at(state: pulling, rules:, ms:, messages: [
          character_message.Reported(
            from: entered.unit.address,
            request: the_request_of_the_pull(state: pulling),
            report: report(1 + tick),
          ),
        ])
      assert is_a_skipped_save(
        before: pulling,
        after:,
        outs:,
        report: report(1 + tick),
      )
        as { "tick " <> string.inspect(tick) <> " is skipped" }
      assert after.saves.save_sequence == sequence
        as { "tick " <> string.inspect(tick) <> " uses no sequence number" }
      after
    })
  let #(fifth, outs) =
    a_periodic_save_at(state: skipped, rules:, ms: 300_000, report: report(6))
  let assert [store.SavePlace(save_sequence:, ..)] = saves_asked(outs:)
    as "the tick 300_000 ms after the last write is asked"
  assert save_sequence == sequence + 1
    as "it is numbered with the number after the last write's"
  assert fifth.saves.save_sequence == sequence + 1
  // Once it is acknowledged the age counts from it.
  let renewed = acknowledged_at(state: fifth, rules:, ms: 300_000)
  assert a_periodic_save_is_skipped_at(
    state: renewed,
    rules:,
    ms: 360_000,
    report: report(7),
  )
    as "the next tick is skipped: the age counts from the write that was asked"
}

// ---- the AMP reset: one store transaction, then the client's lists ----

/// A Spellslinger of level 50 holding `credits`, whose set 0 holds AMPs 220 and 221 (category 1,
/// power 1 each) and 204 (category 2), and whose set 1 holds AMP 251. At level 50 one point of
/// power costs 11111 credits to reset (`0x1403d16c0`, the vectors of `amp_reset_test`).
fn an_amp_holder(credits credits: Int) -> #(Player, Rules) {
  let #(entered, rules) = a_spellslinger_at(level: 50)
  let character =
    State(
      ..entered.character,
      action_sets: limited.saved_with_amps(
        tables: character_tables.shared(),
        class_id: limited.spellslinger,
        level: 50,
        amps: [#(0, 220), #(0, 221), #(0, 204), #(1, 251)],
      ),
      currencies: currency.with_amount(
        currencies: entered.character.currencies,
        currency_type_id: currency.credits_type,
        total: credits,
      ),
    )
  #(driver.Player(..entered, character:), rules)
}

/// The facts the unit read at `place` with this health, alive and out of combat.
fn reset_facts(
  at place: start_place.Place,
  health health: Int,
) -> unit_facts.Facts {
  let none = facts_support.none()
  unit_facts.Facts(
    ..none,
    place:,
    life: unit_facts.OwnLife(
      dead: False,
      in_combat: False,
      saved_health: health,
    ),
  )
}

/// The client's 0x0151 of this reset type and id, set 0, taken as intent 1.
fn reset_asked(
  state state: character.State,
  rules rules: Rules,
  reset_type reset_type: Int,
  id id: Int,
  facts facts: unit_facts.Facts,
) -> #(character.State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.AmpReset(request: AmpResetRequest(
        action_set_index: 0,
        reset_type:,
        id:,
      )),
      facts:,
    ),
  )
}

/// The store's answer to the character's ask, taken.
fn store_said(
  state state: character.State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(character.State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForItems(answer:)),
    ),
  ])
}

/// The AMP ids the place save holds for a set.
fn amp_ids_saved(save save: store.MoveRequest, set set: Int) -> List(Int) {
  save.action_sets.amps
  |> list.filter(fn(row) { row.action_set == set })
  |> list.map(fn(row) { row.eldan_augmentation_id })
}

pub fn a_costed_reset_asks_one_store_transaction_with_the_credits_fence_and_the_remaining_lists_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = an_amp_holder(credits: 50_000)
  let here = entered.unit.entered_at
  let #(saving, _) =
    a_periodic_save_at(
      state: entered.character,
      rules:,
      ms: 10_000,
      report: the_unit_reports(revision: 1, at: here, health: 90),
    )
  let saved = acknowledged_at(state: saving, rules:, ms: 10_000)
  assert saved.saves.acknowledged != None as "a save is acknowledged"
  let facts = reset_facts(at: moved_to(place: here, x: 100.0), health: 77)
  // A Section reset of category 1 removes set 0's 220 and 221, 2 power: 22222 credits. Set 1's
  // 251 is of the same category and stays.
  let #(asking, outs) =
    reset_asked(state: saved, rules:, reset_type: 1, id: 1, facts:)
  let assert [
    Ask(
      request: store.Items(store.ResetAmps(
        place_save:,
        credits_held: 50_000,
        credits_after: 27_778,
      )),
      kind: character_ask.ResettingAmps(seq: 1, ..),
    ),
  ] = outs
    as "one ask of the store and nothing else: nothing is sent before it answers"
  assert amp_ids_saved(save: place_save, set: 0) == [204]
    && amp_ids_saved(save: place_save, set: 1) == [251]
    as "the save holds what remains of set 0 and the other set as it was"
  assert place_save.save_sequence == saved.saves.save_sequence + 1
    as "the transaction takes the next save number"
  assert place_save.place == facts.place
    && place_save.health == Some(77)
    && place_save.saved_at_unix_ms
    == step.unix_milliseconds(now: world_entry_support.now())
    as "the place and health are the facts' and the time the clock's"
  assert asking.saves.save_sequence == place_save.save_sequence
    && asking.saves.acknowledged == None
    as "the number is used and the acknowledged save is forgotten"
  assert asking.report
    == Some(unit_report.Report(
      revision: 1,
      place: facts.place,
      health: Some(77),
    ))
    as "what the transaction writes is the newest report held"
  assert asking.action_sets == saved.action_sets
    && asking.currencies == saved.currencies
    as "the state takes the new lists and credits only when they are saved"
}

pub fn an_amp_reset_clears_the_last_save_so_the_next_equal_save_is_asked_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = an_amp_holder(credits: 50_000)
  let here = entered.unit.entered_at
  let report = fn(revision) {
    the_unit_reports(revision:, at: here, health: 90)
  }
  let #(saving, _) =
    a_periodic_save_at(
      state: entered.character,
      rules:,
      ms: 10_000,
      report: report(1),
    )
  let saved = acknowledged_at(state: saving, rules:, ms: 10_000)
  assert a_periodic_save_is_skipped_at(
    state: saved,
    rules:,
    ms: 40_000,
    report: report(2),
  )
    as "without a reset the equal save is skipped"
  let #(asking, _) =
    reset_asked(
      state: saved,
      rules:,
      reset_type: 0,
      id: 0,
      facts: reset_facts(at: here, health: 90),
    )
  assert asking.asking != None as "the reset is asked"
  // Nothing is saved, so the state is as before the reset; only the last save is forgotten.
  let #(after, _) =
    store_said(state: asking, rules:, answer: store.ItemsNotSaved)
  let #(_, outs) =
    a_periodic_save_at(state: after, rules:, ms: 40_000, report: report(3))
  assert list.length(saves_asked(outs:)) == 1
    as "the save after the reset is asked, though its input equals the acknowledged save's"
}

pub fn a_refused_reset_asks_nothing_and_releases_the_intent_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = an_amp_holder(credits: 50_000)
  let #(poor, _) = an_amp_holder(credits: 33_332)
  let alive = reset_facts(at: entered.unit.entered_at, health: 90)
  [
    #(
      "dead",
      entered,
      unit_facts.Facts(
        ..alive,
        life: unit_facts.OwnLife(..alive.life, dead: True),
      ),
    ),
    #(
      "in combat",
      entered,
      unit_facts.Facts(
        ..alive,
        life: unit_facts.OwnLife(..alive.life, in_combat: True),
      ),
    ),
    // A Full reset of 3 power costs 33333.
    #("one credit short", poor, alive),
  ]
  |> list.each(fn(row) {
    let #(name, player, facts) = row
    let #(after, outs) =
      reset_asked(state: player.character, rules:, reset_type: 0, id: 0, facts:)
    let assert [
      Log(level: LogWarning, ..),
      ToLink(link_message.Settled(seq: 1, frames: [])),
    ] = outs
      as { name <> ": a line, no ask and no frame, and the intent is released" }
    assert after.asking == None
      && after.action_sets == player.character.action_sets
      && after.currencies == player.character.currencies
      && after.saves == player.character.saves
      as { name <> ": nothing changes" }
  })
}

/// The frames of a reset of set 0 that leaves it `remaining` and the character `credits`: the
/// 0x0152 (`opcode.0x152`), the 0x01A3 (`opcode.0x1a3`) and the 0x0919 (`opcode.0x919`).
fn reset_frames(
  remaining remaining: List(Int),
  credits credits: Int,
) -> List(Frame) {
  [
    ability_book_frame.amp_reset_result(set: 0),
    ability_book_frame.amp_list(
      set: 0,
      ids: list.map(remaining, EldanAugmentationId),
    ),
    currency.changed_frame(
      currency_type_id: currency.credits_type,
      total: credits,
    ),
  ]
}

pub fn the_stores_answer_sends_the_new_bars_to_the_unit_with_the_reset_frames_before_them_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = an_amp_holder(credits: 50_000)
  let facts = reset_facts(at: entered.unit.entered_at, health: 90)
  // A Section reset of category 1 leaves 204 for 22222 credits; a Full reset leaves no AMP for
  // 33333, and its empty list is still sent.
  [#(1, 1, [204], 27_778), #(0, 0, [], 16_667)]
  |> list.each(fn(row) {
    let #(reset_type, id, remaining, credits) = row
    let #(asking, _) =
      reset_asked(state: entered.character, rules:, reset_type:, id:, facts:)
    assert asking.asking != None as "the reset is asked"
    let #(saved, outs) =
      store_said(
        state: asking,
        rules:,
        answer: store.CurrencySet(amount: credits),
      )
    let assert [
      ToUnit(unit_message.Copy(
        revision:,
        change: BarsChanged(bars:),
        before:,
        ..,
      )),
    ] = outs
      as "the only out is the copy of the bars: the intent waits for the unit"
    assert before == reset_frames(remaining:, credits:)
      as "0x0152, the set's 0x01A3 and the credits, written before the bars start"
    assert list.map(bars.held_amps, fn(amp) { amp.value }) == remaining
      && limited.held_amp_ids(saved: saved.action_sets, set: 0) == remaining
      && currency.credits(currencies: saved.currencies) == credits
      && saved.asking == None
      as "the state holds the new list and the credits"
    let applied = fn(state, from, revision) {
      driver.steps(state:, rules:, messages: [
        character_message.Applied(from:, kind: BarsKind, revision:),
      ])
    }
    let another =
      unit_address.issue(
        map: MapId(world_id: 3460, instance: 0),
        incarnation: 1,
        number: 999,
        rank: 9,
      )
    let #(_, stale) = applied(saved, entered.unit.address, revision - 1)
    let #(_, other) = applied(saved, another, revision)
    assert stale == [] && list.all(other, is_log)
      as "a stale Applied and another unit's release nothing"
    let #(_, outs) = applied(saved, entered.unit.address, revision)
    assert outs == [ToLink(link_message.Settled(seq: 1, frames: []))]
      as "the unit's Applied releases the intent"
    let #(_, outs) = character_rule.attached(state: saved)
    assert list.take(outs, 2)
      == [
        ToLink(link_message.Frames(frames: before)),
        ToLink(link_message.Settled(seq: 1, frames: [])),
      ]
      as "a new unit's start releases the frames the lost copy carried, and the intent"
  })
}

pub fn a_store_answer_that_saved_no_reset_sends_nothing_and_keeps_the_state_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = an_amp_holder(credits: 50_000)
  [
    store.ItemsNotSaved,
    store.SaveRefused(constraint: "character_currency_amount_is_not_negative"),
  ]
  |> list.each(fn(answer) {
    let #(asking, _) =
      reset_asked(
        state: entered.character,
        rules:,
        reset_type: 0,
        id: 0,
        facts: reset_facts(at: entered.unit.entered_at, health: 90),
      )
    assert asking.asking != None as "the reset is asked"
    let #(after, outs) = store_said(state: asking, rules:, answer:)
    let assert [Log(..), ToLink(link_message.Settled(seq: 1, frames: []))] =
      outs
      as "a line and the released intent: no frame and no copy"
    assert after.asking == None
      && after.action_sets == entered.character.action_sets
      && after.currencies == entered.character.currencies
      as "the lists and the credits stay"
  })
}

// ---- the switch of the active set, 0x0174 ----

/// The client's 0x0174 for set `index`, taken as intent 1.
fn switch_asked(
  state state: character.State,
  rules rules: Rules,
  index index: Int,
) -> #(character.State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_take_support.forwarded(
      intent: intent_character.ActionSetSwitched(
        request: ActionSetSwitchRequest(action_set_index: index),
      ),
      facts: facts_support.none(),
    ),
  )
}

pub fn a_switch_sends_the_unit_the_new_bar_and_a_refused_one_sends_no_copy_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = a_spellslinger_at(level: 10)
  let rows =
    store.ActionSets(
      ..limited.with_rows(
        slots: limited.rows_of(set: 1, ids: limited.ids_b),
        tiers: [],
        amps: [],
      ),
      opened_sets: [1],
    )
  let start =
    State(
      ..entered.character,
      action_sets: limited.judged_with_rows(
        tables: character_tables.shared(),
        class_id: limited.spellslinger,
        level: 10,
        rows:,
      ).saved,
    )
  let #(_, outs) = switch_asked(state: start, rules:, index: 1)
  let assert [
    ToUnit(unit_message.Copy(change: BarsChanged(bars:), before:, ..)),
  ] = outs
    as "the switch changes the bar: one copy of the bars"
  assert limited.slot_ids(slots: bars.bar) == limited.ids_b
    as "the unit gets set 1's bar"
  assert cast_support.ids(frames: before)
    == [0x0175, 0x019D, 0x01A0, 0x0169, 0x01A3]
  // Set 2 is not open: a refusal is a line and its answer, and no copy.
  let #(after, outs) = switch_asked(state: start, rules:, index: 2)
  let assert [Log(..), ToLink(link_message.Settled(seq: 1, frames:))] = outs
    as "no copy: the refusal settles the intent at once"
  assert cast_support.ids(frames: frames) == [0x0175]
  assert after.action_sets == start.action_sets
}
