//// The use of a gathering tool at a harvest node (`genesis_prime/unit/cast/cast`
//// `use_item`, genesis_prime/unit/cast/tool_press), on the client's own rows.
//// Expected values come from these places.
//// - Item2 12631 (Novice Laser Pickaxe) casts Spell4 42389: a channel with its
////   first pulse 500 ms after the start, within 10 m, whose TargetCast is
////   Prerequisite 35899: type 44, TargetGroup 1879, which admits the factions
////   876 and 994 (the Mining nodes'). Item2 16051 (Novice Chainsaw) casts
////   Spell4 42394, whose TargetCast is the Survivalist faction
////   (`Spell4.harvest_tools`).
//// - The node's faction is its Creature2.factionId: 876 for 18563. Creature2
////   24105 is of faction 171, which TargetGroup 1879 does not admit.
//// - Spell4 42389's CasterPersistence is Prerequisite 7295: type 108,
////   PositionalRequirement 1 (centre 0, range 90), so the node stays within 45
////   degrees of the way the player faces (`0x14049d940`). A cast whose
////   persistence fails ends 282. The client never tests a caster persistence itself
////   (`Spell4.prerequisiteIdCasterPersistence`), so testing it as the cast runs is the
////   server's choice.
//// - Item2 12631's prerequisite 40040 is a tier of Mining: a player without it
////   is refused 17 (SpellPreRequisites).
//// - Creature2 18563 is an Iron Node of TradeskillHarvestingInfo 1 (Mining tier
////   row 8); Creature2 20408 is of row 4, whose prerequisite 35190 asks Mining
////   tier 2 and level 15.
//// - A node the player may not gather refuses the cast 181 (TradeskillTier,
////   `0x140466b90`); a dead unit 106; a unit beyond the range 105
////   (`opcode.0x97.range`); a target that fails TargetCast 281.
//// - The client uses the tool in equipped slot 6 (`0x14039d8c0`).

import connection/intent_support
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/item_use.{ItemUse} as use_message
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, Item2Id, PrerequisiteId, Spell4Id,
}
import genesis_prime/data/world/start_place.{Facing}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_area
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import genesis_prime/unit/cast/tool_press
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/item_use
import genesis_prime/unit/spell/passed_in_value
import genesis_prime/unit/spell/shortcut_spell
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/fixture_tables
import support/place_support
import tools/owned_test
import unit/cast/cast_support as support

const pickaxe = 12_631

const chainsaw = 16_051

const iron_node = 18_563

const titanium_node = 20_408

/// A quest giver, of faction 171.
const giver = 24_105

const pickaxe_spell = 42_389

const mining = 13

const survivalist = 15

const tool_slot = ItemPlace(location: 0, bag_index: 6)

const the_node = 5000

/// A level 20 player with these tradeskill tiers, standing at the node's feet.
fn gatherer(
  level level: Int,
  tiers tiers: List(#(Int, Int)),
) -> cast_state.Caster {
  let caster = support.caster()
  cast_state.Caster(
    ..caster,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 4096.0,
      y: 0.0,
      z: 512.0,
    ),
    player: prerequisite.Player(..caster.player, level:),
    checker: prerequisite.Checker(
      ..caster.checker,
      tradeskill_tiers: dict.from_list(tiers),
    ),
  )
}

/// The node as the player's picture shows it, this far off, barred as the
/// unit works it out for the player.
fn node(
  creature_id creature_id: Int,
  caster caster: cast_state.Caster,
  metres metres: Float,
  alive alive: Bool,
) -> activate.Target {
  let tables = fixture_tables.shared()
  let assert activate.Usable(..) as usable =
    support.usable_at(creature_id:, x: 4096.0 +. metres +. 0.75, radius: 0.25)
    as "the node is a usable unit"
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature_id))
    as "the fixture holds the node"
  let barred =
    tool_press.barred_of(
      tables:,
      activations: activate.activations(tables:),
      cast: cast_state.new(),
      caster:,
    )(the_node, row, -1)
  activate.Usable(..usable, faction_id: row.faction_id, alive:, barred:)
}

fn used(
  caster caster: cast_state.Caster,
  item item: Int,
  place place: ItemPlace,
  target target: activate.Target,
) -> #(State, List(Effect)) {
  let tables = fixture_tables.shared()
  let assert Ok(body) =
    use_message.encode(ItemUse(
      client_cast_id: 9,
      item: place,
      target_unit_id: the_node,
      second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the message fits"
  let assert Ok(taken) =
    cast.use_item(
      cast: cast_state.new(),
      press: intent_support.item_use(body:),
      caster:,
      held_at: fn(at) {
        case at == place {
          True ->
            Some(cast_state.ItemAtPlace(item2_id: Item2Id(item), charges: 0))
          False -> None
        }
      },
      check: fn(item, second_item, prerequisite) {
        item_use.check(tables:, item:, second_item:, prerequisite:)
      },
      late_check: fn(checked, charges, index) {
        item_use.late_check(
          tables:,
          checked:,
          charges:,
          quests: caster.quests,
          target_checklist_index: index,
        )
      },
      activations: activate.activations(tables:),
      shortcuts: shortcut_spell.shortcuts(tables:),
      item_cast_of: fn(item) {
        cast_state.Item(
          item_level: passed_in_value.level_of_item(tables:, item2_id: item),
          passed_in: passed_in_value.of_item(tables:, item2_id: item),
        )
      },
      target_of: fn(unit_id) {
        case unit_id == the_node {
          True -> target
          False -> activate.Unseen
        }
      },
      in_cast_group: fn(_, _) { False },
      caster_radius: 0.5,
      now: support.at(ms: 1000),
    )
    as "the use is taken"
  case taken {
    cast_state.Frames(cast:, effects:) -> #(cast, effects)
    cast_state.Started(start:, ..) ->
      cast.item_started(
        cast: cast_state.new(),
        start:,
        now: support.at(ms: 1000),
      )
  }
}

pub fn a_gathering_tool_press_at_a_node_casts_the_tools_spell_at_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = gatherer(level: 20, tiers: [#(mining, 1)])
  let #(state, effects) =
    used(
      caster:,
      item: pickaxe,
      place: tool_slot,
      target: node(creature_id: iron_node, caster:, metres: 2.0, alive: True),
    )
  assert support.refusal_results(effects:) == [] as "the pickaxe's use starts"
  let assert [#(_, timer), ..] =
    list.sort(support.due_of(effects:, now_ms: 1000), fn(a, b) {
      int.compare(a.0, b.0)
    })
    as "the channel waits for its first pulse"
  let #(_, pulse) = support.fired_raw_as(caster:, state:, timer:, at: 1500)
  let assert [asked, ..] = support.goes_asked(effects: pulse)
    as "the first pulse asks for a strike"
  assert #(asked.spell4_id, asked.primary_target)
    == #(Spell4Id(pickaxe_spell), the_node)
    as "the pulse of Spell4 42389 strikes the node the use names"
  let tables = fixture_tables.shared()
  let assert Ok(_) =
    spell_area.of_spell(
      areas: spell_area.areas(tables:),
      spell4_id: Spell4Id(pickaxe_spell),
    )
    as "the tool's spell has an area, without which its strike finds no unit"
  Nil
}

pub fn a_gather_the_player_may_not_do_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let miner = gatherer(level: 20, tiers: [#(mining, 1)])
  let both = gatherer(level: 20, tiers: [#(mining, 1), #(survivalist, 1)])
  let young = gatherer(level: 14, tiers: [#(mining, 2)])
  let untrained = gatherer(level: 20, tiers: [])
  let at = fn(creature_id, caster, metres, alive) {
    node(creature_id:, caster:, metres:, alive:)
  }
  let rows = [
    #(
      miner,
      pickaxe,
      at(titanium_node, miner, 2.0, True),
      181,
      "a node of a tier above the player's",
    ),
    #(
      young,
      pickaxe,
      at(titanium_node, young, 2.0, True),
      181,
      "a node whose prerequisite asks a higher level",
    ),
    #(
      untrained,
      pickaxe,
      at(iron_node, untrained, 2.0, True),
      17,
      "a tool of a tradeskill the player has not learned",
    ),
    #(
      both,
      chainsaw,
      at(iron_node, both, 2.0, True),
      281,
      "a chainsaw at an iron node",
    ),
    #(
      miner,
      pickaxe,
      at(giver, miner, 2.0, True),
      281,
      "a creature of a faction TargetGroup 1879 does not admit",
    ),
    #(miner, pickaxe, at(iron_node, miner, 2.0, False), 106, "a broken node"),
    #(miner, pickaxe, at(iron_node, miner, 11.0, True), 105, "out of range"),
  ]
  list.each(rows, fn(row) {
    let #(caster, item, target, result, why) = row
    let #(_, effects) = used(caster:, item:, place: tool_slot, target:)
    assert support.refusal_results(effects:) == [result] as why
  })
  let assert activate.Usable(barred: True, ..) =
    at(iron_node, untrained, 2.0, True)
    as "a node of a tradeskill the player has not learned is barred to every cast"
  let #(_, effects) =
    used(
      caster: miner,
      item: pickaxe,
      place: ItemPlace(location: 1, bag_index: 0),
      target: at(iron_node, miner, 2.0, True),
    )
  assert support.refusal_results(effects:) == []
    && support.started_timers(effects:) == []
    && list.map(support.logs(effects:), fn(log) { log.0 }) == [LogWarning]
    as "a tool used from the bags is dropped with a warning"
}

pub fn a_gathering_channel_holds_only_while_the_node_is_ahead_test() -> Nil {
  use <- owned_test.run(10_000)
  let caster = gatherer(level: 20, tiers: [#(mining, 1)])
  let target = node(creature_id: iron_node, caster:, metres: 2.0, alive: True)
  let assert activate.Usable(body:, ..) = target as "the node has a body"
  let #(state, _) = used(caster:, item: pickaxe, place: tool_slot, target:)
  // The node stands along +x of the player.
  let ahead = -1.5707964
  let behind = 1.5707964
  let rows = [
    #(ahead, True, [], "facing the node"),
    #(behind, True, [282], "turned from it"),
    #(behind, False, [], "a node gone from the picture has no place to judge"),
  ]
  list.each(rows, fn(row) {
    let #(yaw, seen, results, why) = row
    let turned =
      start_place.turned(
        place: caster.place,
        facing: Facing(yaw:, pitch: 0.0, roll: 0.0),
      )
    let #(_, effects) =
      cast.persisted(
        cast: state,
        caster: cast_state.Caster(..caster, place: turned),
        now: support.at(ms: 1100),
        place_of: fn(unit_id) {
          case seen && unit_id == the_node {
            True -> Ok(body.place)
            False -> Error(Nil)
          }
        },
      )
    assert list.map(support.failed(effects:), fn(failed) { failed.1 })
      == results
      as why
  })
}

pub fn a_quest_tool_reads_the_health_of_its_target_test() -> Nil {
  use <- owned_test.run(10_000)
  // The other caller of the target's subject: the use of a tool. The spell is Spell4 43164,
  // whose TargetCast is Prerequisite 17071, at a Defiled Protector (Creature2 41884).
  let tables = fixture_tables.shared()
  let assert Ok(shortcut_spell.Aimed(spell:, ..)) =
    shortcut_spell.planned_of(
      shortcuts: shortcut_spell.shortcuts(tables:),
      spell4_id: 43_164,
    )
    as "the fixture plans Spell4 43164 as a spell aimed at a unit"
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(17_071),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the fixture holds Prerequisite 17071"
  let verdict = fn(current) {
    let caster =
      cast_state.Caster(
        ..gatherer(level: 20, tiers: []),
        creatures_health: dict.from_list([
          #(
            the_node,
            shown.CreatureHealth(health: current, maximum: Some(100_000)),
          ),
        ]),
      )
    let assert Ok(subject) =
      tool_press.judged(
        cast: cast_state.new(),
        caster:,
        spell:,
        place: tool_slot,
        unit_id: the_node,
        target: support.usable_at(creature_id: 41_884, x: 4098.0, radius: 0.25),
      )
      as "the unit passes the checks of the spell's targeting"
    prerequisite.check(prerequisite: gate, subject:)
  }
  assert verdict(51_000) == prerequisite.Fails as "51 % is above the limit"
  assert verdict(50_000) == prerequisite.Passes as "50 % is at the limit"
}
