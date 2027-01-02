//// The player's casts and strikes on the game connection
//// (genesis_prime/connection/connection): the cast messages, the cast and strike
//// timers, the creatures' answers to a strike, and both rules' effects carried
//// out.
////
//// - **Casts** are a feature of their own (genesis_prime/unit/cast/cast): the player's
////   `unit/state.State` keeps its cast state, the routing table sends 0x9a, 0x4DB and 0x801 to it
////   from inside 0x038C with the player in the world, and the timers `cast_state.owns`
////   names are its (`other_timer_fired`). The rule turns its
////   effects into writes to the caster, tells of news to the viewers
////   (`CastStarted`, `CastWent`, `CastFinished`, in the run of the player's map),
////   timers and log lines. A viewer writes a 0x7ff only for a caster it shows, and
////   a go or finish only for a start it wrote (`client_casts`, by cast id, kept
////   with the caster's unit id, so a removed unit's casts are finished before its
////   0x355 is written).
//// - **Strikes** are a feature of their own (genesis_prime/unit/spell/strike): a go the cast
////   rule asks for (`cast.Strike`) selects its targets from the units the client
////   shows, draws the caster's rolls from the unit's own stream, and tells each
////   creature a `Strike` through the player's map (`unit/tell.creature`),
////   which passes it on to the creature. The creature
////   answers by a send, taken as `SentByTarget`; the round closes when each answer is in
////   or the one strike timer, `strike.strike_timer`, fires for its deadline, and the
////   closed round is the cast rule's `went`, given the pose each Hit creature has in the
////   picture at that moment (`shown.poses_of`) for its Proxies' target gates. A viewer
////   writes a creature's health and
////   death (`Health`, `Died`) for a creature it shows, whatever its own casts.
//// - **Heals** are the cast rule's: a `CasterChangeStarts` whose change is a `Heal`
////   raises the player's health or shield by its amount and tells the player's client and its viewers
////   (genesis_prime/unit/life/healing), where one whose change is a `Property` is
////   applied to the player's properties (genesis_prime/unit/sight/properties).
//// - **Absorbs** are the cast rule's too: a `CasterChangeStarts` whose change is an `Absorb`
////   gives the player's life a pool, and a `CasterChangeEnds` is carried out for both owners
////   of a caster change in turn, the properties then the life, each by source
////   (genesis_prime/unit/life/absorption).
//// - **Disguises** are the cast rule's too: a `CasterChangeStarts` whose change is a `Look`
////   starts the disguise on the player's look and tells the player's client and its
////   viewers the slots that changed, and each `CasterChangeEnds` ends a property modifier
////   and a disguise of its source, whichever the source holds
////   (genesis_prime/unit/sight/look). A death, a type 80 removal, a persistence end
////   and the node's end by time end the disguise as they end a modifier; a camp sends no
////   0x933.
//// - **Modifiers on a creature** are the cast rule's: a `TargetChangeStarts` or
////   `TargetChangeEnds` is told to the creature of the life the go struck, through the
////   player's map, as `ModifierStarts` or `ModifierEnds`; the creature applies or
////   removes it and tells its viewers (genesis_prime/unit/creature/creature). With no player
////   in the world it is dropped. A `CreatureControlsEnd` is told the same way, as
////   `ControlsEnd`.
//// - **Stealth** is the cast rule's (genesis_prime/unit/cast/cast): its `StealthChanged` is
////   carried out as the owner's 0x8f5, the viewers' news, and last a tell to the run of
////   the player's map, so the map keeps the player out of every creature's ring
////   (genesis_prime/map/map `StealthChanged`). The connection tells the map `Moved`,
////   `Ready` and `StealthChanged` from its own process, so the map takes them in the order
////   the connection decided them:
////
////   ```
////   connection (cast rule)                         map                           creature
////   a toggle press, a landed blow on 83834 or a death moves the stealth
////     StealthChanged(s) ─▶ 0x8f5 {owner, s}         ─▶ the owner's client
////                       ─▶ Tell(map, PlayerBroadcast(Stealth(s)))
////                       ─▶ Tell(map, StealthChanged(connection, s))
////                                                    ─▶ a change: Withdrew(connection) when s,
////                                                       Approached when not s ─────────────▶ near
////   ```
////
////   - The tell goes once per change: the cast rule emits only on a change, so a repeat is
////     never sent. A player with no map to tell (no player in the world) tells none.
////   - A camp or the Holocrypt clears the stealth in the cast state with no
////     `StealthChanged`, so no tell follows; the map's `Leave` removes the player with its
////     copy, and the next stay starts unstealthed on both sides.
////   - A connection that ends while stealthed tells nothing: the map's watch removes the
////     player and sends its creatures `Unwatched`.
////   - A tell the map takes after the connection's `Leave` is an error line in the map and
////     changes nothing; the connection sends none, and a map that is not running is
////     the tell's dropped send, as for `Moved`.
//// - **Persistence** is checked at the end of each input of a player in the world
////   (`persisted`, called by the connection's two places that settle an input: the
////   frames it takes and everything else), and the casts it ends are written after what
////   the input wrote itself.

import genesis_prime/character/message as character_message
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/server_clock
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/class_start
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/innate
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/ride
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/pet_unit
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/creature_view
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/gate as cast_gate
import genesis_prime/unit/cast/heal as cast_heal
import genesis_prime/unit/cast/persist as cast_persist
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/cast/tool_press
import genesis_prime/unit/combat_log_options
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/heal_split
import genesis_prime/unit/life/healing as connection_healing
import genesis_prime/unit/life/landing as connection_landing
import genesis_prime/unit/life/player_control
import genesis_prime/unit/life/resource as connection_resource
import genesis_prime/unit/movement/projector
import genesis_prime/unit/movement/projector_step
import genesis_prime/unit/player/copies
import genesis_prime/unit/player/objective as connection_objective
import genesis_prime/unit/player/prerequisite_player
import genesis_prime/unit/ride/ride_step
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/look as connection_look
import genesis_prime/unit/spell/item_spend as connection_item_spend
import genesis_prime/unit/spell/item_use

import genesis_prime/data/message/cast_activate.{type CastActivate}
import genesis_prime/data/message/cast_bar_shortcut.{type CastBarShortcut}
import genesis_prime/data/message/cast_bind_point.{type CastBindPoint}
import genesis_prime/data/message/cast_objective_ability.{
  type CastObjectiveAbility,
}
import genesis_prime/data/message/client_activate_unit.{type ClientActivateUnit}
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/item_use as item_use_message
import genesis_prime/data/message/rapid_transport_request.{
  type RapidTransportRequest,
}
import genesis_prime/data/message/recall_action.{type RecallAction}
import genesis_prime/data/message/stuck_recall.{type StuckRecall}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft.{type TradeskillCraft}
import genesis_prime/data/message/tradeskill_grid_finish.{
  type TradeskillGridFinish,
}
import genesis_prime/data/message/unit_health.{UnitHealth}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{
  type Creature2Id, type Item2Id, type Spell4BaseId, type Spell4EffectsId,
  type Spell4Id, Creature2Id, Faction2Id, RaceId, Spell4Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/platform/random
import genesis_prime/platform/step/step.{
  type Now, type TimerId, LogError, LogWarning,
}
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type PlayerAnswered, type PlayerEvent, type Pushed,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/summon
import genesis_prime/shared/spell/unit_state as held_unit_state
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/portal
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/sight/player_state
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/class_attack
import genesis_prime/unit/spell/passed_in_value
import genesis_prime/unit/spell/shortcut_spell
import genesis_prime/unit/spell/spell_surge
import genesis_prime/unit/spell/strike
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/bot_step
import genesis_prime/unit/summon/summoned_unit
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bit_array
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// What the cast messages do, taken from inside 0x038C, in the world
/// (genesis_prime/unit/cast/cast): the press is refused or accepted and its writes,
/// tells and timers are carried out, the cancel ends a cast, and a refusal ends
/// the connection. A dead player's press is checked as the client checks it
/// (`caster_of`), and the unit a press names is judged from the player's picture
/// (`activate_target`).
pub fn cast_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: intent_unit.Cast,
) -> #(unit_state.State, List(Out)) {
  let WorldCast(caster:, target_of:, ..) =
    world_cast(unit_settings:, now:, entered:)
  case
    cast.take(
      cast: entered.cast,
      asked:,
      caster:,
      plans: unit_settings.held_plans(unit_settings:, entered:),
      target_of:,
      now:,
    )
  {
    Ok(#(updated, effects)) ->
      cast_effects(
        entered: with_cast(entered:, cast: updated),
        unit_settings:,
        now:,
        effects:,
      )
    Error(refusal) -> #(entered, [
      out.End(text: cast_frame.describe(refusal), notice: None),
    ])
  }
}

/// The player's right-click of a unit, its 0x97, from inside 0x038C in the world: the
/// cast rule decides what the unit is to the player from the picture (`activate_target`),
/// refuses or starts the activate cast, and a refusal of the frame ends the connection.
pub fn activate_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: CastActivate,
) -> #(unit_state.State, List(Out)) {
  pressed(entered:, unit_settings:, now:, decide: fn(world_cast) {
    cast.activate(
      cast: entered.cast,
      press:,
      caster: world_cast.caster,
      activations: unit_settings.activations(unit_settings:),
      target_of: world_cast.target_of,
      caster_radius: world_cast.caster_radius,
      now:,
    )
  })
}

/// The player's right-click of a Transmat Terminal, its 0x98, from inside 0x038C in the
/// world: the cast rule decides it as it decides an activate press (`cast.bind`), and its
/// last go raises the bind, which `effect_carried` sends to the character.
pub fn bind_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: CastBindPoint,
) -> #(unit_state.State, List(Out)) {
  pressed(entered:, unit_settings:, now:, decide: fn(world_cast) {
    cast.bind(
      cast: entered.cast,
      press:,
      caster: world_cast.caster,
      activations: unit_settings.activations(unit_settings:),
      target_of: world_cast.target_of,
      caster_radius: world_cast.caster_radius,
      now:,
    )
  })
}

/// The player's press of a recall button of the Stuck window, its 0x831, from inside 0x038C
/// in the world: the cast rule decides it as it decides a press of the player's own spell
/// (`cast.recall`), and its last go raises the recall, which `effect_carried` sends to the
/// character.
pub fn recall_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: StuckRecall,
) -> #(unit_state.State, List(Out)) {
  pressed(entered:, unit_settings:, now:, decide: fn(world_cast) {
    cast.recall(
      cast: entered.cast,
      press:,
      caster: world_cast.caster,
      activations: unit_settings.activations(unit_settings:),
      now:,
    )
  })
}

/// The player's press of a rapid transport to a taxi node, its 0x141, from inside 0x038C in
/// the world: the unit decides the node with `rapid_transport.decide`, and the cast rule
/// decides the press as it decides a press of the player's own spell (`cast.rapid_transport`).
/// Its last go raises the ride, which `effect_carried` sends to the character.
pub fn rapid_transport_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: RapidTransportRequest,
) -> #(unit_state.State, List(Out)) {
  pressed(entered:, unit_settings:, now:, decide: fn(world_cast) {
    cast.rapid_transport(
      cast: entered.cast,
      press:,
      verdict: rapid_transport.decide(
        tables: unit_settings.tables,
        node_id: press.taxi_node_id,
        place: world_cast.caster.place,
        faction: faction_of(entered:),
        player: world_cast.caster.player,
        in_combat: world_cast.caster.in_combat,
      ),
      caster: world_cast.caster,
      activations: unit_settings.activations(unit_settings:),
      now:,
    )
  })
}

/// The player's press of Craft at a station, its 0x852, from inside 0x038C in the world: the
/// cast rule decides it as it decides a press of the player's own spell (`cast.craft`), and its
/// last go raises the craft, which `effect_carried` sends to the character.
pub fn craft_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: TradeskillCraft,
) -> #(unit_state.State, List(Out)) {
  pressed(entered:, unit_settings:, now:, decide: fn(world_cast) {
    cast.craft(
      cast: entered.cast,
      press:,
      caster: world_cast.caster,
      activations: unit_settings.activations(unit_settings:),
      verdict: craft_spell.verdict(
        tables: unit_settings.tables,
        schematic_id: press.schematic_id,
        count: press.count,
      ),
      now:,
    )
  })
}

/// The player's press of Finish on a grid craft, its 0x850, from inside 0x038C in the world:
/// the cast rule decides it (`cast.grid_finish`), and what the cast does is told to the
/// character, which holds the craft.
pub fn grid_finish_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: TradeskillGridFinish,
) -> #(unit_state.State, List(Out)) {
  pressed(entered:, unit_settings:, now:, decide: fn(world_cast) {
    cast.grid_finish(
      cast: entered.cast,
      press:,
      caster: world_cast.caster,
      activations: unit_settings.activations(unit_settings:),
      verdict: craft_spell.grid_verdict(
        tables: unit_settings.tables,
        schematic_id: press.schematic_id,
      ),
      now:,
    )
  })
}

/// The client's 0x84f, the finish of a circuit craft, decided as a grid finish is
/// (`cast.circuit_finish`).
pub fn circuit_finish_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: TradeskillCircuitFinish,
) -> #(unit_state.State, List(Out)) {
  pressed(entered:, unit_settings:, now:, decide: fn(world_cast) {
    cast.circuit_finish(
      cast: entered.cast,
      press:,
      caster: world_cast.caster,
      activations: unit_settings.activations(unit_settings:),
      verdict: craft_spell.circuit_verdict(
        tables: unit_settings.tables,
        schematic_id: press.schematic_id,
      ),
      now:,
    )
  })
}

/// The player's faction, Exile or Dominion, from its unit's faction id.
pub fn faction_of(
  entered entered: unit_state.State,
) -> player_faction.PlayerFaction {
  let assert Ok(faction) =
    player_faction.faction_of(entered.unit.tail.faction_id)
    as "a character's faction is Exile or Dominion (start_place)"
  faction
}

/// A press of a unit the cast rule `decide`s from the player's picture: its effects are
/// carried out on the unit, and a refusal of the frame ends the connection.
fn pressed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  decide decide: fn(WorldCast) ->
    Result(#(cast_state.State, List(cast_state.Effect)), cast_state.Refusal),
) -> #(unit_state.State, List(Out)) {
  case decide(world_cast(unit_settings:, now:, entered:)) {
    Ok(#(updated, effects)) ->
      cast_effects(
        entered: with_cast(entered:, cast: updated),
        unit_settings:,
        now:,
        effects:,
      )
    Error(refusal) -> #(entered, [
      out.End(text: cast_frame.describe(refusal), notice: None),
    ])
  }
}

/// The player's use of an item, its 0x943, from inside 0x038C in the world: the cast rule
/// takes the item from the place the message names among the items the character holds,
/// applies the client's checks of the item (genesis_prime/unit/spell/item_use) with the quest log
/// and the level, and starts the activate cast of the item's spell at the unit, which the
/// connection counts at its go as an activate cast's is counted. A refusal of the frame ends
/// the connection.
pub fn item_use_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: item_use_message.ItemUse,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let WorldCast(caster:, caster_radius:, target_of:) =
    world_cast(unit_settings:, now:, entered:)
  case
    cast.use_item(
      cast: entered.cast,
      press:,
      caster:,
      // An item in a bank is not held for a use: the client uses none from there.
      held_at: fn(place) {
        use <- bool.guard(
          when: bank_place.in_a_bank(place:),
          return: option.None,
        )
        item_lookup.held_at(items: copies.usable(entered.copies), place:)
        |> result.map(fn(held) {
          cast_state.ItemAtPlace(
            item2_id: held.item2_id,
            charges: held.words.charges,
          )
        })
        |> option.from_result
      },
      check: fn(item, second_item, prerequisite) {
        item_use.check(tables:, item:, second_item:, prerequisite:)
      },
      late_check: fn(checked, charges, target_checklist_index) {
        item_use.late_check(
          tables:,
          checked:,
          charges:,
          quests: caster.quests,
          target_checklist_index:,
        )
      },
      activations: unit_settings.activations(unit_settings:),
      shortcuts: unit_settings.shortcut_spells(unit_settings:),
      item_cast_of: fn(item) {
        cast_state.Item(
          item_level: passed_in_value.level_of_item(tables:, item2_id: item),
          passed_in: passed_in_value.of_item(tables:, item2_id: item),
        )
      },
      target_of:,
      in_cast_group: fn(group, unit_id) {
        shown.in_group(tables:, picture: entered.shown, group:, unit_id:)
      },
      caster_radius:,
      now:,
    )
  {
    Ok(cast_state.Frames(cast: updated, effects:)) ->
      cast_effects(
        entered: with_cast(entered:, cast: updated),
        unit_settings:,
        now:,
        effects:,
      )
    Ok(cast_state.Started(press:, start:)) ->
      connection_item_spend.pressed(
        entered:,
        unit_settings:,
        now:,
        press:,
        start:,
        release: fn(entered, effects) {
          cast_effects(entered:, unit_settings:, now:, effects:)
        },
      )
    Error(refusal) -> #(entered, [
      out.End(text: cast_frame.describe(refusal), notice: None),
    ])
  }
}

/// The player's 0x9d, the press of the button an open cast objective gave it, from inside
/// 0x038C in the world: the cast rule refuses the press of a spell the client holds no
/// button for, judges the unit a targeted spell names from the picture (`activate_target`,
/// `shown.in_group`), and starts the cast, whose first go the connection counts for the
/// objectives (`cast.ShortcutCast`). A refusal of the frame ends the connection.
pub fn shortcut_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: CastObjectiveAbility,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let WorldCast(caster:, caster_radius:, target_of:) =
    world_cast(unit_settings:, now:, entered:)
  case
    cast.shortcut(
      cast: entered.cast,
      press:,
      caster:,
      shortcuts: unit_settings.shortcut_spells(unit_settings:),
      held: entered.copies.quests.held_buttons,
      activations: unit_settings.activations(unit_settings:),
      target_of:,
      in_cast_group: fn(group, unit_id) {
        shown.in_group(tables:, picture: entered.shown, group:, unit_id:)
      },
      caster_radius:,
      now:,
    )
  {
    Ok(#(updated, effects)) ->
      cast_effects(
        entered: with_cast(entered:, cast: updated),
        unit_settings:,
        now:,
        effects:,
      )
    Error(refusal) -> #(entered, [
      out.End(text: cast_frame.describe(refusal), notice: None),
    ])
  }
}

/// The player's 0x96, the press of a pet bar button that places its spell on the ground,
/// from inside 0x038C in the world: the cast rule casts the slot's spell at the point, and
/// refuses the press of a slot that shows none.
pub fn bar_shortcut_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  press press: CastBarShortcut,
) -> #(unit_state.State, List(Out)) {
  let shortcuts = unit_settings.shortcut_spells(unit_settings:)
  let spell =
    summoned_unit.go_to_spell(
      state: entered.summoned,
      tables: unit_settings.tables,
      bar: press.bar,
      slot: press.slot,
    )
    |> result.try(fn(spell4_id) {
      case shortcut_spell.planned_of(shortcuts:, spell4_id: spell4_id.value) {
        Ok(shortcut_spell.Planned(spell:))
        | Ok(shortcut_spell.Aimed(spell:, ..)) -> Ok(spell)
        Ok(shortcut_spell.NoSpell4Row)
        | Ok(shortcut_spell.CannotBePlanned(..))
        | Error(Nil) -> Error(Nil)
      }
    })
  case
    cast.go_to(
      cast: entered.cast,
      press:,
      spell:,
      caster: seeing(
        caster: caster_of(tables: unit_settings.tables, entered:),
        entered:,
        now:,
      ),
      now:,
    )
  {
    Ok(taken) -> cast_carried(entered:, unit_settings:, now:, taken:)
    Error(refusal) -> #(entered, [
      out.End(text: cast_frame.describe(refusal), notice: None),
    ])
  }
}

/// The caster of a press with where it stands and the units its client holds at the time:
/// what a prerequisite of type 31 reads (`0x14049ed50`).
fn seeing(
  caster caster: cast_state.Caster,
  entered entered: unit_state.State,
  now now: Now,
) -> cast_state.Caster {
  cast_state.Caster(
    ..caster,
    surroundings: Some(
      prerequisite.Surroundings(player: caster.place, held: fn(creature_id) {
        shown.places_of(
          picture: entered.shown,
          creature_id:,
          now_ms: now.monotonic_ms,
        )
      }),
    ),
  )
}

/// What a message that casts at a unit needs of the player's world: the caster, the
/// radius of its body and what each unit is to the player (`activate_target`).
type WorldCast {
  WorldCast(
    caster: cast_state.Caster,
    caster_radius: Float,
    target_of: fn(Int) -> activate.Target,
  )
}

fn world_cast(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> WorldCast {
  let tables = unit_settings.tables
  let caster = seeing(caster: caster_of(tables:, entered:), entered:, now:)
  // The player's Race row is in the tables (the load fails otherwise), so a missing one
  // crashes.
  let assert Ok(caster_radius) =
    hit_radius.of_player(tables:, race_id: RaceId(caster.player.race_id))
    as "hit_radius.requirements fails the load when a playable race has no Race row"
  let faction = faction_of(entered:)
  WorldCast(
    caster:,
    caster_radius:,
    target_of: activate_target(
      tables:,
      picture: entered.shown,
      player: interaction_player.Player(
        race_id: entered.identity.race_id,
        faction:,
        place: movement.place(state: entered.movement),
        level: unit_state.level_of(entered:),
      ),
      now_ms: now.monotonic_ms,
      link_of: link_of(
        tables:,
        activations: unit_settings.activations(unit_settings:),
        state: entered.cast,
        caster:,
      ),
      barred_of: tool_press.barred_of(
        tables:,
        activations: unit_settings.activations(unit_settings:),
        cast: entered.cast,
        caster:,
      ),
    ),
  )
}

/// The player's 0xb3, the use of a unit with no activate spell (genesis_prime/unit/cast/cast
/// `activate_unit`), whose go the rule raises at once: the connection counts it for the
/// objectives as an activate cast's go is counted. `use_targets` says whether a use of a
/// unit counts now, for an open objective (`objective.use_targets`) or a path mission
/// (`path_target.offers`); the caller builds it.
pub fn activate_unit_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  activation activation: ClientActivateUnit,
  use_targets use_targets: fn(
    target_group.Unit,
    Int,
    objective_event.SpawnedUnit,
  ) -> Bool,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let caster = seeing(caster: caster_of(tables:, entered:), entered:, now:)
  // The player's Race row is in the tables (the load fails otherwise), so a missing one
  // crashes.
  let assert Ok(caster_radius) =
    hit_radius.of_player(tables:, race_id: RaceId(caster.player.race_id))
    as "hit_radius.requirements fails the load when a playable race has no Race row"
  let effects =
    cast.activate_unit(
      cast: entered.cast,
      used: activation,
      caster:,
      activations: unit_settings.activations(unit_settings:),
      unit_of: used_unit(
        tables:,
        picture: entered.shown,
        use_targets:,
        link_of: link_of(
          tables:,
          activations: unit_settings.activations(unit_settings:),
          state: entered.cast,
          caster:,
        ),
        now_ms: now.monotonic_ms,
      ),
      caster_radius:,
    )
  cast_effects(entered:, unit_settings:, now:, effects:)
}

/// What the creature or object a 0xb3 names is to the player, from the units the client
/// shows: its Creature2 id and activate columns, its checklist index, its body now (a
/// creature where its path puts it) and whether the server offers its use now (what
/// `use_targets` says of it), or `Error(Nil)` for another player or no unit.
fn used_unit(
  tables tables: table_store.Tables,
  picture picture: shown.Picture,
  use_targets use_targets: fn(
    target_group.Unit,
    Int,
    objective_event.SpawnedUnit,
  ) -> Bool,
  link_of link_of: fn(Int, creature2.Creature2, Int) -> activate.Link,
  now_ms now_ms: Int,
) -> fn(Int) -> Result(cast_state.UsedUnit, Nil) {
  fn(unit_id) {
    use one <- result.try(dict.get(picture, unit_id))
    use #(unit, alive, body) <- result.try(case one {
      shown.ShownPlayer(..) | shown.ShownPet(..) -> Error(Nil)
      shown.ShownObject(spawn_id:, place:, hit_radius:, ..) ->
        Ok(#(
          objective_event.SpawnedUnit(unit_id:, spawn_id:),
          True,
          activate.Body(place:, radius: hit_radius),
        ))
      shown.ShownCreature(spawn_id:, path:, hit_radius:, alive:, ..) ->
        Ok(#(
          objective_event.SpawnedUnit(unit_id:, spawn_id:),
          alive,
          activate.Body(
            place: creature_path.place_at(path:, now_ms:),
            radius: hit_radius,
          ),
        ))
    })
    used_unit_at(
      tables:,
      one:,
      offered_to: fn(target, checklist_index) {
        use_targets(target, checklist_index, unit)
      },
      link_of: fn(row, index) { link_of(unit_id, row, index) },
      alive:,
      body:,
    )
  }
}

/// The shown unit `unit_id` as the quest log remembers a use of it: by the spawn the
/// picture holds for it (`shown.spawn_of`), with the unit id the release names.
/// `Error(Nil)` for another player's, and for an object the map made for this run only, which
/// is a decor's prop or a duel's flag, which no client can use. The check refuses a use of any prop, since the picture does not hold whose
/// plot a prop stands on, so a use on another player's plot counts for nothing either
/// (`decor.gaps`). A use of one's own prop counts for no objective (marked guess): quests 9732
/// and 9772 (objectives 18639 and 18729, TargetGroup 11100, creature 66088 the Candy Bowl;
/// texts 623391 and 631199) say "Collect candy from ... on different housing sky plots", and
/// quests 10459 and 10460 (texts 735351 and 735385) "Sing jingles at ... on different housing
/// sky plots". 72513, the creature of the last two, is locked to a path, so it has no unit.
pub fn spawned_unit(
  shown one: shown.Shown,
  unit_id unit_id: Int,
) -> Result(objective_event.SpawnedUnit, Nil) {
  use spawn_id <- result.try(shown.spawn_of(shown: one))
  let prop = case one {
    shown.ShownObject(..) -> spawn_source.is_run_only_id(id: spawn_id)
    shown.ShownPlayer(..) | shown.ShownCreature(..) | shown.ShownPet(..) ->
      False
  }
  case prop {
    True -> Error(Nil)
    False -> Ok(objective_event.SpawnedUnit(unit_id:, spawn_id:))
  }
}

fn used_unit_at(
  tables tables: table_store.Tables,
  one one: shown.Shown,
  offered_to offered_to: fn(target_group.Unit, Int) -> Bool,
  link_of link_of: fn(creature2.Creature2, Int) -> activate.Link,
  alive alive: Bool,
  body body: activate.Body,
) -> Result(cast_state.UsedUnit, Nil) {
  use #(unit, checklist_index) <- result.try(shown.target_of(
    tables:,
    shown: one,
  ))
  use #(creature, link) <- result.map(creature_and_link(
    tables:,
    creature_id: unit.creature_id,
    checklist_index:,
    link_of:,
  ))
  cast_state.UsedUnit(
    creature_id: unit.creature_id.value,
    creature:,
    checklist_index:,
    link:,
    body:,
    alive:,
    offered: offered_to(unit, checklist_index)
      || zone_exit.offers_press(tables:, creature_id: unit.creature_id),
    limits: zone_exit.press_limits(tables:, creature_id: unit.creature_id),
  )
}

/// A shown unit's activate row and its link to the caster's objectives, or `Error(Nil)`
/// when its Creature2 row is not in the tables.
fn creature_and_link(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
  checklist_index checklist_index: Int,
  link_of link_of: fn(creature2.Creature2, Int) -> activate.Link,
) -> Result(#(activate.Creature, activate.Link), Nil) {
  use row <- result.map(creature2.get(tables:, id: creature_id))
  #(activate.creature_of(row:), link_of(row, checklist_index))
}

/// Whether the caster's quest log opens a creature's link to an objective, for the unit
/// `unit_id` that stands as the second unit of the creature's prerequisite
/// (genesis_prime/shared/quest/objective_link `of`).
fn link_of(
  tables tables: table_store.Tables,
  activations activations: activate.Activations,
  state state: cast_state.State,
  caster caster: cast_state.Caster,
) -> fn(Int, creature2.Creature2, Int) -> activate.Link {
  let open_interactions = open_interactions(tables:, cast: state)
  fn(unit_id, row, checklist_index) {
    objective_link.of(
      tables:,
      activations:,
      subject: cast_press.subject_for_use(
        cast: state,
        caster:,
        unit_id:,
        checklist_index:,
      )
        |> prerequisite.with_open_interactions(open_interactions:),
      quests: caster.quests,
      row:,
      checklist_index:,
    )
  }
}

/// The ClientSideInteraction ids of the player's casts that wait for the client's answer: the
/// question or other interaction the client holds open, which a prerequisite of type 170 reads.
fn open_interactions(
  tables tables: table_store.Tables,
  cast cast: cast_state.State,
) -> List(Int) {
  list.filter_map(dict.values(cast.casts), fn(live) {
    case live.interaction {
      cast_state.AwaitingAnswer ->
        spell4_base.get(tables:, id: live.spell.spell4_base_id)
        |> result.map(fn(row) { row.client_side_interaction_id })
      cast_state.NoInteraction | cast_state.AnswerSucceeded -> Error(Nil)
    }
  })
}

/// The player placed at the landing of the projector `creature_id` after its cast went, and what
/// is written for it (genesis_prime/unit/movement/projector_step).
fn projector_moved(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  creature_id creature_id: Creature2Id,
  link link: activate.Link,
) -> #(unit_state.State, List(Out)) {
  case projector_step.landing(entered:, unit_settings:, creature_id:, link:) {
    Ok(place) -> server_moved(entered:, unit_settings:, now:, place:)
    Error(projector.NotAProjector) | Error(projector.NotOffered(..)) -> #(
      entered,
      [],
    )
  }
}

/// The server puts the player at `place` in its world: a ride ends first, so the player is
/// placed on foot (genesis_prime/unit/movement/projector_step `placed_at`). The placement
/// names no platform, so the movement is in the world's frame before the ride ends.
pub fn server_moved(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  place place: Place,
) -> #(unit_state.State, List(Out)) {
  let entered =
    unit_state.State(
      ..entered,
      movement: movement.placed(
        state: entered.movement,
        place: movement.place(state: entered.movement),
      ),
    )
  let #(entered, dismounted) =
    ride_stepped(entered:, unit_settings:, now:, input: ride.ServerMoved)
  let #(entered, moved) =
    projector_step.placed_at(entered:, unit_settings:, now:, place:)
  #(entered, list.append(dismounted, moved))
}

/// One input of the ride rule that no cast's go brings, carried out.
pub fn ride_stepped(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  input input: ride.Input,
) -> #(unit_state.State, List(Out)) {
  cast_carried(
    entered:,
    unit_settings:,
    now:,
    taken: cast.ride_stepped(cast: entered.cast, input:, now:),
  )
}

/// A ride the rule put on: the mount made and the rider seated. A mount that cannot be made
/// ends the ride's cast, with one error line.
fn ride_boarded(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  ride ride: ride.Ride,
) -> #(unit_state.State, List(Out)) {
  case ride_step.boarded(entered:, unit_settings:, now:, ride:) {
    Ok(boarded) -> boarded
    Error(why) -> {
      let #(entered, ended) =
        ride_stepped(
          entered:,
          unit_settings:,
          now:,
          input: ride.NotMade(ride.key.cast_id),
        )
      #(entered, [
        out.Log(
          level: LogError,
          text: "no mount of Creature2 "
            <> int.to_string(ride.mount.creature_id.value)
            <> " is made: "
            <> pet_unit.body_error_text(why),
        ),
        ..ended
      ])
    }
  }
}

/// A rider whose crowd-control states now stop it, or hold Daze, is off its mount.
fn thrown_off(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  case
    ride.riding(state: entered.cast.ride),
    unit_state.own_control(entered:).held_states
  {
    None, _ | Some(_), [] -> #(entered, [])
    Some(_), states ->
      ride_stepped(
        entered:,
        unit_settings:,
        now:,
        input: ride.Held(
          states:,
          stopping_mask: crowd_control.stopping_mask(
            tables: unit_settings.tables,
          ),
        ),
      )
  }
}

/// Whether the player's quest log opens the link of the creature a go used, as the press
/// saw it (`link_of`).
fn projector_link(
  unit_settings unit_settings: UnitSettings,
  entered entered: unit_state.State,
  now now: Now,
  target target: target_group.Unit,
  unit_id unit_id: Int,
  checklist_index checklist_index: Int,
) -> activate.Link {
  let tables = unit_settings.tables
  case creature2.get(tables:, id: target.creature_id) {
    Ok(row) ->
      link_of(
        tables:,
        activations: unit_settings.activations(unit_settings:),
        state: entered.cast,
        caster: seeing(caster: caster_of(tables:, entered:), entered:, now:),
      )(unit_id, row, checklist_index)
    Error(Nil) -> activate.NoLink
  }
}

/// What the unit a right-click names is to the player, from the units its client shows:
/// a creature or static object with its creature's activate row, its body now (a creature
/// where its path puts it), whether it lives and whether the client offers it no use (in
/// combat, or hostile to the player), another player or nothing shown.
fn activate_target(
  tables tables: table_store.Tables,
  picture picture: shown.Picture,
  player player: interaction_player.Player,
  now_ms now_ms: Int,
  link_of link_of: fn(Int, creature2.Creature2, Int) -> activate.Link,
  barred_of barred_of: fn(Int, creature2.Creature2, Int) -> Bool,
) -> fn(Int) -> activate.Target {
  fn(unit_id) {
    case dict.get(picture, unit_id) {
      Error(Nil) | Ok(shown.ShownPet(..)) -> activate.Unseen
      Ok(shown.ShownPlayer(..)) -> activate.AnotherPlayer
      Ok(shown.ShownCreature(
        spawn_id:,
        creature_id:,
        faction_id:,
        checklist_index:,
        path:,
        alive:,
        hit_radius:,
        hostile_to:,
        in_combat:,
        held:,
        unit_states:,
        ..,
      )) ->
        usable(
          tables:,
          creature_id:,
          spawn_id:,
          faction_id:,
          unit_id:,
          checklist_index:,
          link_of:,
          barred_of:,
          body: activate.Body(
            place: creature_path.place_at(path:, now_ms:),
            radius: hit_radius,
          ),
          alive:,
          in_combat:,
          held: list.map(held, fn(held) { held.state }),
          unit_states: list.map(unit_states, fn(held) { held.state }),
          withheld: case in_combat {
            True -> Some(activate.InCombat)
            False ->
              case interaction_player.hostile_to(player:, hostile_to:) {
                True -> Some(activate.HostileToPlayer)
                False -> None
              }
          },
        )
      Ok(shown.ShownObject(
        spawn_id:,
        creature_id:,
        faction_id:,
        checklist_index:,
        place:,
        hit_radius:,
        ..,
      )) ->
        usable(
          tables:,
          creature_id:,
          spawn_id:,
          faction_id:,
          unit_id:,
          checklist_index:,
          link_of:,
          barred_of:,
          body: activate.Body(place:, radius: hit_radius),
          alive: True,
          in_combat: False,
          held: [],
          unit_states: [],
          withheld: None,
        )
    }
  }
}

/// A shown creature or object as an activate target; one whose Creature2 row is not in
/// the tables is as good as unseen, as a use of it is (`used_unit`).
fn usable(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
  spawn_id spawn_id: SpawnId,
  faction_id faction_id: Int,
  unit_id unit_id: Int,
  checklist_index checklist_index: Int,
  link_of link_of: fn(Int, creature2.Creature2, Int) -> activate.Link,
  barred_of barred_of: fn(Int, creature2.Creature2, Int) -> Bool,
  body body: activate.Body,
  alive alive: Bool,
  in_combat in_combat: Bool,
  held held: List(CrowdControlState),
  unit_states unit_states: List(Int),
  withheld withheld: Option(activate.Withheld),
) -> activate.Target {
  case
    creature_and_link(
      tables:,
      creature_id:,
      checklist_index:,
      link_of: fn(row, index) { link_of(unit_id, row, index) },
    )
  {
    Ok(#(creature, link)) ->
      activate.Usable(
        creature_id: creature_id.value,
        spawn_id:,
        faction_id:,
        creature:,
        checklist_index:,
        link:,
        body:,
        alive:,
        in_combat:,
        held:,
        unit_states:,
        withheld:,
        barred: creature2.get(tables:, id: creature_id)
          |> result.map(barred_of(unit_id, _, checklist_index))
          |> result.unwrap(False),
      )
    Error(Nil) -> activate.Unseen
  }
}

/// A creature's answer to a strike this player told in this stay (`stay_sent`):
/// the strike rule files it in the round it belongs to, and a round that closes is
/// the cast rule's `went`; an answer for a round that is closed is dropped
/// (genesis_prime/unit/spell/strike).
pub fn target_taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  answered answered: Answered,
) -> #(unit_state.State, List(Out)) {
  let #(updated, effects) =
    strike.answered(strike: entered.strike, answer: answered, now:)
  round_carried(entered:, unit_settings:, now:, updated:, effects:)
}

/// The duel opponent's answer to this player's blow: filed as a creature's is, so the round
/// that closes is the cast rule's `went` (genesis_prime/unit/spell/strike `foe_answered`).
pub fn foe_taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  answered answered: Answered,
) -> #(unit_state.State, List(Out)) {
  let #(updated, effects) =
    strike.foe_answered(strike: entered.strike, answer: answered, now:)
  round_carried(entered:, unit_settings:, now:, updated:, effects:)
}

/// A healed player's answer to a heal this player told in this stay (`stay_sent`): filed
/// as a creature's is, so the round that closes is the cast rule's `went`
/// (genesis_prime/unit/spell/strike `player_answered`).
pub fn player_taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  answered answered: PlayerAnswered,
) -> #(unit_state.State, List(Out)) {
  let #(updated, effects) =
    strike.player_answered(strike: entered.strike, answer: answered, now:)
  round_carried(entered:, unit_settings:, now:, updated:, effects:)
}

/// The casts of this player that a creature's ledger replaced (`SentByPushOff`): the strike
/// rule files the push in its open rounds first (a node not yet made is never made), then the
/// cast rule ends the nodes already made on the creature, and the effects it asks for are
/// carried out. A tell for a stay this unit has left is dropped by the stay fence
/// (`connection.stay_sent`).
pub fn pushed_off_taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  pushed pushed: Pushed,
) -> #(unit_state.State, List(Out)) {
  let entered =
    with_strike(
      entered:,
      strike: strike.pushed_off(strike: entered.strike, pushed:),
    )
  cast_carried(
    entered:,
    unit_settings:,
    now:,
    taken: cast.pushed_off(cast: entered.cast, now:, pushed:),
  )
}

/// The events of a blow on the ally `event.unit_id` that its connection told this caster
/// (`PlayerTell.Event`): they are pending as events of that ally, and the pass that draws and
/// fires follows (`raised`), so the entries the cast holds on that ally take their chance words
/// from the unit's own stream. A tell for a stay this unit has left is dropped by the stay
/// fence (`connection.stay_sent`), and one for an ally no entry is held on draws and fires
/// nothing.
pub fn ally_event_taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  event event: PlayerEvent,
) -> #(unit_state.State, List(Out)) {
  raised(
    entered: with_cast(
      entered:,
      cast: cast.ally_events_raised(
        cast: entered.cast,
        unit_id: event.unit_id,
        events: event.events,
      ),
    ),
    unit_settings:,
    now:,
  )
}

/// The strike state an answer left and the effects it asked for, carried out in order.
fn round_carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  updated updated: strike.State,
  effects effects: List(strike.Effect),
) -> #(unit_state.State, List(Out)) {
  carry_strike(
    entered: with_strike(entered:, strike: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// The strike timer fired: the rounds whose deadline has passed close with the
/// units that answered (genesis_prime/unit/spell/strike `timer_fired`).
pub fn strike_due(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(updated, effects) = strike.timer_fired(strike: entered.strike, now:)
  carry_strike(
    entered: with_strike(entered:, strike: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// A timer of the player's cast rule fired: its go, child cast or held press.
pub fn cast_due(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  let #(entered, heal_rolls) =
    heal_rolls_drawn(
      entered:,
      count: cast_tick.heal_rolls_needed(
        cast: entered.cast,
        timer:,
        caster: entered.unit_id,
        now_ms: now.monotonic_ms,
      ),
    )
  let #(updated, effects) =
    cast.timer_fired(
      cast: entered.cast,
      timer:,
      caster: caster_of(tables: unit_settings.tables, entered:),
      now:,
      heal_rolls:,
    )
  cast_effects(
    entered: with_cast(entered:, cast: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// What an input decided, with the casts whose persistence stopped holding ended after the
/// input's own effects (genesis_prime/unit/cast/cast `persisted`), and a rider thrown off by the
/// states it holds now. With no ride, no summon and no cast whose spell has a persistence
/// column it changes nothing and draws nothing.
pub fn persisted(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(
    when: ride.riding(state: entered.cast.ride) == None
      && summon.out(entered.cast.summons) == []
      && !cast_persist.persists(cast: entered.cast),
    return: #(entered, []),
  )
  let #(updated, ended) =
    cast.persisted(
      cast: entered.cast,
      caster: caster_of(tables: unit_settings.tables, entered:),
      now:,
      place_of: fn(unit_id) {
        shown.place_of(
          picture: entered.shown,
          unit_id:,
          now_ms: now.monotonic_ms,
        )
      },
    )
  let #(entered, ended) =
    cast_effects(
      entered: with_cast(entered:, cast: updated),
      unit_settings:,
      now:,
      effects: ended,
    )
  let #(entered, thrown) = thrown_off(entered:, unit_settings:, now:)
  #(entered, list.append(ended, thrown))
}

/// The player's cast state compared against what the creatures were told
/// (`creature_view.compared`), and the tell of each change.
pub fn creatures_settled(
  entered entered: unit_state.State,
) -> #(cast_state.State, List(Out)) {
  let #(compared, changes) =
    creature_view.compared(cast: entered.cast, caster_unit_id: entered.unit_id)
  #(
    compared,
    list.map(changes, fn(change) {
      case change {
        creature_view.ViewSet(unit_id:, life:, view:) ->
          unit_tell.creature(
            entered:,
            unit_id:,
            life:,
            payload: map_message.CastViewSet(view:),
          )
        creature_view.ViewEnds(unit_id:, life:, cast_id:) ->
          unit_tell.creature(
            entered:,
            unit_id:,
            life:,
            payload: map_message.CastViewEnds(cast_id:),
          )
      }
    }),
  )
}

/// The player as its cast rule takes it: who it is, where it stands, what it
/// holds, who sees it, whether it is dead or in combat and its health and shield.
pub fn caster_of(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
) -> cast_state.Caster {
  let life = entered.life
  let level = unit_state.level_of(entered:)
  let chances =
    rating.chances_of(
      formulas: rating.formulas(tables:),
      level:,
      properties: entered.properties,
    )
  cast_state.Caster(
    unit_id: entered.unit_id,
    place: movement.place(entered.movement),
    abilities: ability_book.bag(loadout: entered.loadout, level:),
    book: ability_book.book(tables:, loadout: entered.loadout, level:),
    locked: ability_book.locked(
      gates: ability_book.gates(loadout: entered.loadout, level:),
      amps: entered.copies.bars.held_amps,
    ),
    surge_spell: spell_surge.spell(tables:),
    weapon: entered.copies.gear.weapon,
    attack: attack_of(tables:, entered:),
    held_target: entered.held_target,
    players_in_sight: player_address.in_sight(
      viewers: entered.viewers,
      picture: entered.shown,
    ),
    other_players: player_address.states_in_sight(
      viewers: entered.viewers,
      picture: entered.shown,
    ),
    creatures_dead: shown.dead_creatures_of(picture: entered.shown),
    creatures_health: entered.creature_health,
    creatures_held: shown.held_creatures_of(picture: entered.shown),
    hit_radius: hit_radius.of_playing(
      tables:,
      race_id: entered.identity.race_id,
    ),
    pvp_flagged: player_state.flagged(pvp_flags: entered.unit.pvp_flags),
    group_id: entered.unit.group_id,
    duel_opponent: entered.duel_opponent,
    dead: player_life.state(life:) == player_life.Dead,
    held: player_control.states(state: entered.controls),
    resources: entered.resources,
    in_combat: player_life.in_combat(life:),
    life_vitals: dict.from_list([
      #(
        cast_state.health_vital,
        prerequisite.Vital(
          current: int.to_float(player_life.health(life:)),
          maximum: int.to_float(player_life.max_health(life:)),
        ),
      ),
      #(
        cast_state.shield_vital,
        prerequisite.Vital(
          current: int.to_float(player_life.shield(life:)),
          maximum: int.to_float(player_life.max_shield(life:)),
        ),
      ),
    ]),
    factions: prerequisite.Factions(
      current: entered.unit.tail.faction_id,
      base: entered.unit.tail.base_faction_id,
    ),
    stats: stats_of(tables:, entered:),
    vitals: player_life.vitals(life:),
    heal_scaling: heal_split.scaling_of(properties: entered.properties),
    critical: chances.critical,
    multi_hit: chances.multi,
    quests: unit_state.quests_of(entered:),
    schematics: entered.copies.schematics,
    collected: entered.copies.collected,
    player: prerequisite_player.of(tables:, entered:),
    checker: prerequisite_player.checker_of(entered:),
    bind_held: entered.bind_held,
    goals: entered.goals,
    surroundings: None,
    state_flags: movement.state_flags(state: entered.movement),
    charges_of: fn(base) {
      let tier =
        list.key_find(entered.copies.bars.held_tiers, base)
        |> result.unwrap(1)
      ability_charges.at_tier(tables:, base:, tier:)
    },
  )
}

/// The attack the player's auto-attack press casts: its class's primary one with an item
/// in slot 16, else its unarmed one; none when the class is not a playable one.
fn attack_of(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
) -> Option(class_attack.Attack) {
  class_attack.of_class(tables:, class_id: entered.identity.class_id.value)
  |> option.from_result
  |> option.map(class_attack.chosen(
    attacks: _,
    weapon: entered.copies.gear.weapon,
  ))
}

/// What the player's damage and heals read of it: its level, its Assault and Support
/// Rating, its attributes and the passed-in value at its level.
fn stats_of(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
) -> damage.Attacker {
  let level = unit_state.level_of(entered:)
  damage.attacker_of(
    properties: entered.properties,
    level:,
    passed_in: passed_in_value.of_level(tables:, level:),
  )
}

/// The unit with its cast state replaced.
pub fn with_cast(
  entered entered: unit_state.State,
  cast cast: cast_state.State,
) -> unit_state.State {
  unit_state.State(..entered, cast:)
}

/// The spells the player's standing casts should hold for its class: the loadout's innate
/// passive, then the class's start passive (genesis_prime/shared/spell/class_start), each as
/// its plan with no item. A warning for one whose Spell4Base the plans lack, which leaves it
/// out of the list. The warning is also written at each regear, not only at a join; it cannot
/// be reached, since the load fails without a plan for every class's passives.
pub fn standing_wanted(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  plans plans: spell_plan.Plans,
) -> #(List(cast_state.Standing), List(cast_state.Effect)) {
  let innate = case entered.loadout.innate {
    Some(innate.Innate(passive: Some(passive), ..)) -> [
      #("innate passive", passive),
    ]
    Some(innate.Innate(passive: None, ..)) | None -> []
  }
  let start = case
    class_start.passive(tables:, class_id: entered.identity.class_id.value)
  {
    Ok(passive) -> [#("start passive", passive)]
    Error(Nil) -> []
  }
  let #(wanted, warnings) =
    list.append(innate, start)
    |> list.map(fn(held) {
      let #(name, passive) = held
      spell_plan.in_plans(plans:, base: passive.spell4_base_id)
      |> result.map(cast_state.Standing(spell: _, from: None))
      |> result.replace_error(cast_state.Log(
        level: LogWarning,
        text: "the "
          <> name
          <> " with Spell4Base "
          <> int.to_string(passive.spell4_base_id.value)
          <> " is in no plan, so it is not started",
      ))
    })
    |> result.partition
  #(list.reverse(wanted), list.reverse(warnings))
}

/// The spells the worn items put on the player, each as its plan from `equip_plans`
/// (`spell_plan.standing_plans`): the equip spells of the items in worn order, then those of
/// their runes, each with the item or rune it is from, then the set bonus spells, each at its
/// set's level. Also the Spell4 ids of those the plans leave out, which the cast rule logs once
/// (`cast.standing_unbuilt`).
pub fn worn_wanted(
  gear gear: gear.Gear,
  tables tables: table_store.Tables,
  equip_plans equip_plans: dict.Dict(Int, spell_plan.Spell),
) -> #(List(cast_state.Standing), List(Int)) {
  let #(equipped, equipped_left_out) =
    wanted_from(
      sources: list.append(gear.equip_spells, gear.rune_spells),
      plans: equip_plans,
      spell4_id_of: fn(worn) { worn.spell4_id },
      from: fn(worn) { worn_pressed_from(tables:, item2_id: worn.item2_id) },
    )
  let #(sets, sets_left_out) =
    wanted_from(
      sources: gear.set_spells,
      plans: equip_plans,
      spell4_id_of: fn(set) { set.spell4_id },
      from: fn(set) {
        Some(cast_state.Item(
          item_level: set.level,
          passed_in: passed_in_value.of_level(tables:, level: set.level),
        ))
      },
    )
  #(list.append(equipped, sets), list.append(equipped_left_out, sets_left_out))
}

/// `standing` with one spell left in each stack group that a rune or set spell of `gear` is in:
/// the highest `stackPriority`, and at equal priority the first listed. The pick is made of
/// the spells the plans hold, so a higher tier they lack leaves the lower one, and over every
/// source, so no two of them push each other off at each gear change. A group with no rune or
/// set spell is left as it is. Every rune and set spell's group holds one stack on a unit
/// (`Spell4StackGroup.stackCap`).
fn one_per_rune_group(
  standing standing: List(cast_state.Standing),
  gear gear: gear.Gear,
  equip_plans equip_plans: dict.Dict(Int, spell_plan.Spell),
) -> List(cast_state.Standing) {
  let groups =
    list.append(
      list.map(gear.rune_spells, fn(rune) { rune.spell4_id }),
      list.map(gear.set_spells, fn(set) { set.spell4_id }),
    )
    |> list.filter_map(dict.get(equip_plans, _))
    |> list.map(fn(spell) { spell.stack.group_id })
    |> list.filter(fn(group_id) { group_id != 0 })
    |> list.unique
  list.fold(groups, standing, fn(standing, group_id) {
    let in_group = fn(one: cast_state.Standing) {
      one.spell.stack.group_id == group_id
    }
    case
      list.filter(standing, in_group)
      |> list.reduce(fn(best, next) {
        case next.spell.stack.priority > best.spell.stack.priority {
          True -> next
          False -> best
        }
      })
    {
      Ok(winner) ->
        list.filter(standing, fn(one) { !in_group(one) || one == winner })
      Error(Nil) -> standing
    }
  })
}

/// The spells the AMPs of the active set put on the player, in AMP id order, each as its plan
/// from `amp_plans` (`spell_plan.amp_plans`) with no item, and the Spell4 ids of those the plans
/// leave out, which the cast rule logs once (`cast.standing_unbuilt`). Only the active set
/// stands (`limited_action_set.active_set`): the set a player picks into and the one the server
/// judges. A held AMP has a row: the entry drops a stored list the check refuses, which holds
/// an AMP with no row (`limited_action_set.entering`), and a pick is checked against the rows
/// (`amp_spec.check`).
fn amp_wanted(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  amp_plans amp_plans: dict.Dict(Int, spell_plan.Spell),
) -> #(List(cast_state.Standing), List(Int)) {
  wanted_from(
    sources: list.map(entered.copies.bars.held_amps, fn(id) {
      let assert Ok(row) = eldan_augmentation.get(tables:, id:)
        as "a held AMP has an EldanAugmentation row: the entry and the pick check it"
      row
    }),
    plans: amp_plans,
    spell4_id_of: fn(amp) { amp.spell4_id_augment },
    from: fn(_) { None },
  )
}

/// The sources whose spell the plans hold, as standing spells in the sources' order with what
/// each is pressed from, and the Spell4 ids of the sources whose spell the plans leave out.
fn wanted_from(
  sources sources: List(source),
  plans plans: dict.Dict(Int, spell_plan.Spell),
  spell4_id_of spell4_id_of: fn(source) -> Int,
  from from: fn(source) -> Option(cast_state.PressedFrom),
) -> #(List(cast_state.Standing), List(Int)) {
  let #(planned, left_out) =
    list.partition(sources, fn(source) {
      dict.has_key(plans, spell4_id_of(source))
    })
  #(
    list.filter_map(planned, fn(source) {
      dict.get(plans, spell4_id_of(source))
      |> result.map(fn(spell) {
        cast_state.Standing(spell:, from: from(source))
      })
    }),
    list.map(left_out, spell4_id_of),
  )
}

/// What a worn item's standing spell is pressed from: the item's level and the passed-in value
/// at it, which the cast tells and its children read. An item with Item2.flags bit 3 has none:
/// the client's curve level for it is the builder's scaling level, not Item2.powerLevel
/// (`0x14040d060`), which the server reads at the wearer's level (`item_property`), so its
/// cast tells 0, as a cast with no item does, and its children read the player's own value.
fn worn_pressed_from(
  tables tables: table_store.Tables,
  item2_id item2_id: Item2Id,
) -> Option(cast_state.PressedFrom) {
  let assert Ok(row) = item2.get(tables:, id: item2_id)
    as "a worn item's Item2 row is in the tables: the gear read it"
  case item_property.is_level_scaled(flags: row.flags) {
    True -> None
    False ->
      Some(cast_state.Item(
        item_level: row.power_level,
        passed_in: passed_in_value.of_item(tables:, item2_id:),
      ))
  }
}

/// What the player's standing casts should be: the spells in the order they start, the
/// warnings the class passives' lookup gives, and the Spell4 ids of the spells of the worn
/// items, their runes and sets, and the AMPs that the plans leave out.
pub type Wanted {
  Wanted(
    standing: List(cast_state.Standing),
    warnings: List(cast_state.Effect),
    left_out: List(Int),
  )
}

/// The player's standing casts: the class's innate and start passives first, then the spells
/// of the worn items, their runes and their rune sets, then the spells of the AMPs the active set holds in AMP
/// id order (`standing_wanted`, `worn_wanted`, `amp_wanted`), with one spell in each stack
/// group of a rune or set spell (`one_per_rune_group`).
pub fn wanted_of(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  plans plans: spell_plan.Plans,
) -> Wanted {
  let #(class, warnings) = standing_wanted(entered:, tables:, plans:)
  let equip_plans = spell_plan.standing_plans(tables)
  let #(worn, worn_left_out) =
    worn_wanted(gear: entered.copies.gear, tables:, equip_plans:)
  let #(amps, amps_left_out) =
    amp_wanted(entered:, tables:, amp_plans: spell_plan.amp_plans(tables))
  let #(licence, licence_left_out) =
    licence_wanted(entered:, licence_plans: spell_plan.licence_plans(tables))
  Wanted(
    standing: one_per_rune_group(
      standing: list.flatten([class, worn, amps, licence]),
      gear: entered.copies.gear,
      equip_plans:,
    ),
    warnings:,
    left_out: list.flatten([worn_left_out, amps_left_out, licence_left_out]),
  )
}

/// The riding licence that stands on a rider: of the licences the character holds, the one
/// that adds the most to the mount's speed (`ability_book.Licence`), as its plan from
/// `licence_plans` (`spell_plan.licence_plans`); none on foot. Both licences are of one Spell4StackGroup with a cap of 1, so
/// one alone counts. Also its Spell4 id when the plans leave it out.
fn licence_wanted(
  entered entered: unit_state.State,
  licence_plans licence_plans: dict.Dict(Int, spell_plan.Spell),
) -> #(List(cast_state.Standing), List(Int)) {
  let best =
    list.filter_map(entered.copies.collected, fn(held) {
      case held.kind {
        ability_book.Licence(speed:) -> Ok(#(speed, held.spell4_id))
        ability_book.Mount | ability_book.Pet -> Error(Nil)
      }
    })
    |> list.max(fn(one, other) { float.compare(one.0, other.0) })
  case ride.riding(state: entered.cast.ride), best {
    None, _ | _, Error(Nil) -> #([], [])
    Some(_), Ok(#(_, spell4_id)) ->
      case dict.get(licence_plans, spell4_id) {
        Ok(spell) -> #([cast_state.Standing(spell:, from: None)], [])
        Error(Nil) -> #([], [spell4_id])
      }
  }
}

/// The action set changed: each bot whose button the set does not hold ends.
pub fn action_set_changed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  cast_carried(
    entered:,
    unit_settings:,
    now:,
    taken: cast.action_set_changed(
      cast: entered.cast,
      caster: caster_of(tables: unit_settings.tables, entered:),
      bases: set.from_list(option.values(entered.copies.bars.bar)),
      now:,
    ),
  )
}

/// The player dismissed these bots from its pet bar: each ends.
pub fn dismissed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  unit_ids unit_ids: List(Int),
) -> #(unit_state.State, List(Out)) {
  cast_carried(
    entered:,
    unit_settings:,
    now:,
    taken: cast.dismissed(cast: entered.cast, unit_ids:, now:),
  )
}

/// The client's 0x82f: the vanity pet of `base` is summoned by its spell, or dismissed when it
/// is out (`cast.pet_asked`).
pub fn pet_asked(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  base base: Spell4BaseId,
) -> #(unit_state.State, List(Out)) {
  cast_carried(
    entered:,
    unit_settings:,
    now:,
    taken: cast.pet_asked(
      cast: entered.cast,
      caster: caster_of(tables: unit_settings.tables, entered:),
      base:,
      plans: unit_settings.held_plans(unit_settings:, entered:),
      now:,
    ),
  )
}

/// The player leaves its map: each summon ends, a bot with its limiter, while the map still holds
/// the player, so every viewer is told.
pub fn owner_left(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  cast_carried(
    entered:,
    unit_settings:,
    now:,
    taken: cast.owner_left(cast: entered.cast, now:),
  )
}

/// The player's standing casts made what `wanted_of` lists: the cast rule logs each spell
/// the plans leave out, starts each wanted spell that does not stand and ends each standing
/// spell no longer wanted (`cast.standing_changed`), and its effects are carried out as any
/// cast's are.
pub fn standing_changed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(entered, effects) = standing_decided(entered:, unit_settings:, now:)
  cast_effects(entered:, unit_settings:, now:, effects:)
}

/// The buff of each rented mount whose time is not over, started for the time left at a join:
/// the mount is summoned only while a spell of its group stands
/// (genesis_prime/shared/spell/mount_rental).
pub fn rentals_lent(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let now_unix_ms = step.unix_milliseconds(now:)
  let #(entered, outs) =
    ability_book.rentals(collected: entered.copies.collected)
    |> list.filter(fn(rental) { rental.1 > now_unix_ms })
    |> list.map_fold(from: entered, with: fn(entered, rental) {
      let #(mount, ends_at_unix_ms) = rental
      case spell_plan.rental_buff(tables:, mount:) {
        Ok(spell) ->
          cast_carried(
            entered:,
            unit_settings:,
            now:,
            taken: cast.lent_started(
              cast: entered.cast,
              caster: caster_of(tables:, entered:),
              spell:,
              left_ms: ends_at_unix_ms - now_unix_ms,
              now:,
            ),
          )
        Error(Nil) -> #(entered, [
          out.Log(
            level: LogWarning,
            text: "the rented mount with Spell4 "
              <> int.to_string(mount)
              <> " has no planned buff, so it cannot be summoned",
          ),
        ])
      }
    })
  #(entered, list.flatten(outs))
}

/// What `standing_changed` decides, kept in the unit, with the effects still to be carried out.
fn standing_decided(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(cast_state.Effect)) {
  let wanted =
    wanted_of(
      entered:,
      tables: unit_settings.tables,
      plans: unit_settings.plans(unit_settings:),
    )
  let #(logged, unbuilt) =
    cast.standing_unbuilt(cast: entered.cast, spell4_ids: wanted.left_out)
  let #(changed, decided) =
    cast.standing_changed(
      cast: logged,
      caster: caster_of(tables: unit_settings.tables, entered:),
      wanted: wanted.standing,
      now:,
    )
  #(
    with_cast(entered:, cast: changed),
    list.flatten([wanted.warnings, unbuilt, decided]),
  )
}

/// The number held of each charged ability of the player's book is told, and a recharge
/// step starts for each below its most (`cast.charges_told`): the client's own count can
/// differ from the server's at an entry and after a tier save, and its effects are carried
/// out as any cast's are.
pub fn charges_told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(changed, decided) =
    cast.charges_told(
      cast: entered.cast,
      caster: caster_of(tables: unit_settings.tables, entered:),
    )
  cast_effects(
    entered: with_cast(entered:, cast: changed),
    unit_settings:,
    now:,
    effects: decided,
  )
}

/// The unit a go's use counts for, with its checklist index and the shown unit: a creature
/// or object the player still sees, unless it lived at the press and is shown dead now (the
/// client cancels the cast of a target that dies during it, and not one whose target was
/// dead at the press), or `Error(Nil)`.
fn counted_target(
  tables tables: table_store.Tables,
  picture picture: shown.Picture,
  unit_id unit_id: Int,
  alive_at_press alive_at_press: Bool,
) -> Result(#(target_group.Unit, Int, shown.Shown), Nil) {
  use one <- result.try(dict.get(picture, unit_id))
  case one {
    shown.ShownCreature(alive: False, ..) if alive_at_press -> Error(Nil)
    shown.ShownCreature(..)
    | shown.ShownPlayer(..)
    | shown.ShownObject(..)
    | shown.ShownPet(..) ->
      shown.target_of(tables:, shown: one)
      |> result.map(fn(target) { #(target.0, target.1, one) })
  }
}

/// What a cast a press started does at its last go. Escape House moves the player itself
/// (`put_back_on_the_plot`); for the others the character is told: the recall's action with the
/// unit's life, the rapid transport's ride and cast with the unit's life, the craft's station,
/// recipe and count with the unit's facts, or the grid finish's cast and station with the unit's
/// facts. A press that raises no completion does nothing.
fn completed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  from from: cast_state.PressedFrom,
) -> #(unit_state.State, List(Out)) {
  case from {
    cast_state.Escape -> put_back_on_the_plot(entered:, unit_settings:, now:)
    cast_state.Recall(action:) -> #(entered, [
      recall_asked(entered:, action:, source: character_message.Pressed),
    ])
    cast_state.Craft(station_unit_id:, schematic_id:, count:) -> #(entered, [
      out.ToCharacter(message: character_message.Craft(
        from: entered.address,
        station: station_unit_id,
        schematic: schematic_id,
        count:,
        facts: unit_state.facts_of(entered:, now:),
      )),
    ])
    cast_state.RapidTransport(ride:, client_cast_id:, spell4_id:) -> #(entered, [
      out.ToCharacter(message: character_message.RapidTransport(
        from: entered.address,
        ride:,
        client_cast_id:,
        spell4_id:,
        health: player_life.health(life: entered.life),
        alive: player_life.state(life: entered.life) == player_life.Alive,
      )),
    ])
    cast_state.GridFinish(client_cast_id:, station_unit_id:) -> #(entered, [
      finish_told(
        entered:,
        now:,
        cast: craft_spell.FinishCast(
          client_cast_id:,
          event: craft_spell.Landed(station_unit_id:),
        ),
      ),
    ])
    // The bots are told the point, and go at their next step (`drive.settled`).
    cast_state.GoTo(spot:) -> #(
      unit_state.State(
        ..entered,
        summoned: summoned_unit.go_to(state: entered.summoned, point: spot),
      ),
      [],
    )
    cast_state.QuestButton | cast_state.Item(..) -> #(entered, [])
  }
}

/// What the character is told of a grid finish cast, with the unit's facts of the moment.
fn finish_told(
  entered entered: unit_state.State,
  now now: Now,
  cast cast: craft_spell.FinishCast,
) -> Out {
  out.ToCharacter(message: character_message.GridFinish(
    from: entered.address,
    cast:,
    facts: unit_state.facts_of(entered:, now:),
  ))
}

/// The Escape House button's move: the player is placed where a player arrives on the plot it is
/// on, its own or another's, and stays in the same map (`server_moved`). The client's
/// texts say it moves within the plot: Spell4 41323 is "Teleport to safe area in front of house"
/// and Spell4Base 25520 "Return to Teleporter". They name no place, so the plot's arrival place
/// is a marked guess.
///
/// The client sends the cast in any world while the item is held (`0x14077faa0`), so the server
/// refuses it outside World 1229. A dead player is refused too, a marked guess. The placement
/// has no cast to stop, as `!go` has: the button's own cast has ended by its last go.
fn put_back_on_the_plot(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let refused = fn(why) {
    #(entered, [
      out.Log(
        level: LogWarning,
        text: "an Escape House press was refused: " <> why,
      ),
    ])
  }
  case
    entered.map.world_id == start_place.skyplot_world,
    player_life.state(life: entered.life)
  {
    False, _ -> refused("the player is not on a plot of the Skyplot")
    True, player_life.Dead -> refused("the player is dead")
    True, player_life.Alive ->
      server_moved(
        entered:,
        unit_settings:,
        now:,
        place: unit_settings.plot_arrival,
      )
  }
}

/// What the unit does not do for a press of Escape House, each a marked guess.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Housing entry",
      missing: "the place Escape House puts a player at: the server takes the plot's arrival place, a marked guess, since the client says \"safe area in front of house\" and names no place",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "a dead player's Escape House: the server moves nobody, a marked guess, since the client names no rule",
    ),
  ]
}

/// Creature2 26350, the Protostar housing hologram of the quests "Housing of the Future"
/// (Quest2 9160 and 9159), whose use is their last objective (QuestObjective 18082 and 18081).
const housing_hologram = Creature2Id(26_350)

/// Creature2 6153, "Generic Micro Exit Teleporter", the exit pad of a plot: its activate spell,
/// Spell4 1817, holds no row that names a move, so the server moves the player by the creature
/// (a marked guess).
const plot_exit_pad = Creature2Id(6153)

/// The way off its plot the unit asks of its character for a use of the exit pad, with the life
/// and the map it asks from; the character judges it.
fn leave_plot_asked(entered entered: unit_state.State) -> Out {
  out.ToCharacter(message: character_message.LeavePlot(
    from: entered.address,
    health: player_life.health(life: entered.life),
    alive: player_life.state(life: entered.life) == player_life.Alive,
    map: entered.map,
  ))
}

/// The recall the unit asks of its character, with the life and the map it asks from; the
/// character judges it.
fn recall_asked(
  entered entered: unit_state.State,
  action action: RecallAction,
  source source: character_message.RecallSource,
) -> Out {
  out.ToCharacter(message: character_message.Recall(
    from: entered.address,
    action:,
    source:,
    health: player_life.health(life: entered.life),
    alive: player_life.state(life: entered.life) == player_life.Alive,
    map: entered.map,
    place: movement.place(state: entered.movement),
  ))
}

/// The unit a go's use counts for, with the objective event of that use: a creature or object
/// the player still sees (`counted_target`), as `Activated` counts it.
fn use_event(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  alive_at_press alive_at_press: Bool,
  by_item by_item: Bool,
) -> Result(#(target_group.Unit, Int, objective_event.Event), Nil) {
  use counted <- result.try(counted_target(
    tables:,
    picture: entered.shown,
    unit_id:,
    alive_at_press:,
  ))
  use unit <- result.map(spawned_unit(shown: counted.2, unit_id:))
  #(
    counted.0,
    counted.1,
    objective_event.Used(
      target: counted.0,
      checklist_index: counted.1,
      unit:,
      by_item:,
    ),
  )
}

/// The objective event of a quest button's cast of the spell at the unit the press named, if it
/// took one: none when that unit is no longer counted (`counted_target`), as `ShortcutCast`
/// counts it.
fn cast_event(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
  spell4_id spell4_id: Int,
  target target: Option(cast_state.PressedAt),
) -> Result(objective_event.Event, Nil) {
  case target {
    None ->
      Ok(objective_event.Cast(spell4_id: Spell4Id(spell4_id), target: None))
    Some(cast_state.PressedAt(unit_id:, alive_at_press:)) -> {
      use counted <- result.try(counted_target(
        tables:,
        picture: entered.shown,
        unit_id:,
        alive_at_press:,
      ))
      use ref <- result.map(spawned_unit(shown: counted.2, unit_id:))
      objective_event.Cast(
        spell4_id: Spell4Id(spell4_id),
        target: Some(objective_event.CastTarget(
          unit: counted.0,
          ref:,
          checklist_index: counted.1,
        )),
      )
    }
  }
}

/// The event of the use or cast a QuestAdvanceObjective row was applied with
/// (`cast_state.AdvanceWith`), as `Activated` and `ShortcutCast` count it, or none when it
/// counted nothing. A unit that has left the picture since the press counts as it did at its
/// go, since a delayed row comes after it: a use that counts a unit new to an objective
/// releases it, so the unit of a delayed row is no longer shown. A use is then rebuilt from
/// the Creature2 row, which names the creature (the objectives a use counts name the
/// creature, not its faction), and the unit, spawn and checklist index the press named (the
/// index is the unit's bit in a checklist objective). A cast at the unit is
/// rebuilt as a cast of the spell with no unit, which an objective of the spell counts all
/// the same. A unit still shown is judged as at the go.
fn advance_event(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
  with with: cast_state.AdvanceWith,
) -> Option(objective_event.Event) {
  case with {
    cast_state.WithNothing -> None
    cast_state.WithUse(
      unit_id:,
      creature_id:,
      spawn_id:,
      checklist_index:,
      alive_at_press:,
      by_item:,
    ) ->
      case dict.has_key(entered.shown, unit_id) {
        True ->
          use_event(tables:, entered:, unit_id:, alive_at_press:, by_item:)
          |> result.map(fn(used) { used.2 })
          |> option.from_result
        False ->
          creature2.get(tables:, id: Creature2Id(creature_id))
          |> result.map(fn(row) {
            objective_event.Used(
              target: target_group.Unit(
                creature_id: Creature2Id(creature_id),
                faction_id: Faction2Id(0),
                unit_race_id: creature2.unit_race_id(row),
                // The use's unit is rebuilt from its Creature2 row alone, so it carries 0
                // and no TargetGroup of type 9 holds it: a use that waits on a type 9
                // group is not served (genesis_prime/shared/creature/creature_set).
                set_id: 0,
              ),
              checklist_index:,
              unit: objective_event.SpawnedUnit(unit_id:, spawn_id:),
              by_item:,
            )
          })
          |> option.from_result
      }
    cast_state.WithCast(spell4_id:, target: Some(pressed)) ->
      case dict.has_key(entered.shown, pressed.unit_id) {
        True ->
          cast_event(tables:, entered:, spell4_id:, target: Some(pressed))
          |> option.from_result
        False ->
          Some(objective_event.Cast(
            spell4_id: Spell4Id(spell4_id),
            target: None,
          ))
      }
    cast_state.WithCast(spell4_id:, target: None) ->
      cast_event(tables:, entered:, spell4_id:, target: None)
      |> option.from_result
  }
}

/// What the unit does for what the cast rule decided, in order: a write, a tell of news to a
/// viewer in the run of the player's map, a timer or a log line, a stealth change written to the
/// player, told to its viewers and last to the player's map, a press's costs paid from the class
/// resource and a go's gains given to it (genesis_prime/unit/life/resource), and a go
/// asked, which selects and strikes its targets (`strike_begins`).
pub fn cast_effects(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(cast_state.Effect),
) -> #(unit_state.State, List(Out)) {
  carried_out(entered:, unit_settings:, now:, effects:)
  |> procs_fired(unit_settings:, now:)
}

/// A step of the cast rule asked for by another part of the unit: the rule's new cast state kept
/// in the unit, and the effects it decided carried out (`cast_effects`).
pub fn cast_carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  taken taken: #(cast_state.State, List(cast_state.Effect)),
) -> #(unit_state.State, List(Out)) {
  let #(updated, effects) = taken
  cast_effects(
    entered: with_cast(entered:, cast: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// The held procs fire for the events raised outside a cast rule's step: a change of the
/// class resource (genesis_prime/unit/life/resource) or the start of a move
/// (`moved`), already pending in the player's cast state. With nothing pending it draws
/// nothing.
pub fn raised(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  procs_fired(done: #(entered, []), unit_settings:, now:)
}

/// The held procs fire for a start of moving: the player's movement is not moving in `from`,
/// the movement before a message of the client's, and is moving in the unit now
/// (`movement.started_moving`). Nothing is raised, and nothing drawn, when it is not.
pub fn moved(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  from from: movement.State,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(
    when: !movement.started_moving(from:, to: entered.movement),
    return: #(entered, []),
  )
  raised(
    entered: with_cast(
      entered:,
      cast: cast.raised(cast: entered.cast, facts: [cast_state.StartedMoving]),
    ),
    unit_settings:,
    now:,
  )
}

/// What the move `moved` of an activation writes first: its 0x83c stops the cast the activation
/// made (`opcode.0x83c`), so that cast's end (`cast.activation_stopped`) is carried out before the
/// move's frames. Nothing when the activation moved no one or made no cast.
fn stopped_by_move(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  cast_id cast_id: Option(Int),
  moved moved: List(Out),
) -> #(unit_state.State, List(Out)) {
  case moved, cast_id {
    [_, ..], Some(cast_id) -> {
      let #(stopped, effects) =
        cast.activation_stopped(cast: entered.cast, cast_id:)
      carried_out(
        entered: with_cast(entered:, cast: stopped),
        unit_settings:,
        now:,
        effects:,
      )
    }
    [], _ | _, None -> #(entered, [])
  }
}

/// The player's current cast stopped by a placement the server made, as the client's 0x83c
/// stops it (`cast.stopped_by_placement`): the cast's end is written before the placement's
/// frames. A player with no current cast changes nothing.
pub fn stopped_by_placement(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(stopped, effects) =
    cast.stopped_by_placement(
      cast: entered.cast,
      caster: caster_of(tables: unit_settings.tables, entered:),
      now:,
    )
  cast_effects(
    entered: with_cast(entered:, cast: stopped),
    unit_settings:,
    now:,
    effects:,
  )
}

/// The effects carried out in order, with no proc fired: a strike's own results are carried
/// out inside the effect that asked for them, and the pending events wait for the input's
/// effects to end (`cast_effects`).
fn carried_out(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(cast_state.Effect),
) -> #(unit_state.State, List(Out)) {
  list.fold(effects, #(entered, []), fn(so_far, effect) {
    let #(entered, done) = so_far
    let #(entered, more) =
      effect_carried(entered:, unit_settings:, now:, effect:)
    #(entered, list.append(done, more))
  })
}

/// What a step left, then the standing casts made what the unit now wants
/// (`standing_decided`): a riding licence stands while the unit rides. The ride changes inside
/// an effect, so no proc fires here (`carried_out`).
fn then_standing(
  done done: #(unit_state.State, List(Out)),
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(entered, outs) = done
  let #(entered, effects) = standing_decided(entered:, unit_settings:, now:)
  let #(entered, standing) =
    carried_out(entered:, unit_settings:, now:, effects:)
  #(entered, list.append(outs, standing))
}

/// One effect of the cast rule carried out on the unit as it is.
fn effect_carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effect effect: cast_state.Effect,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  case effect {
    cast_state.FinishTold(cast:) -> #(entered, [
      finish_told(entered:, now:, cast:),
    ])
    cast_state.Send(frame:) -> #(entered, [out.Write(frame:)])
    cast_state.SendLogged(frame:, kind:, unit_id:) -> #(
      entered,
      combat_log_options.written(
        options: entered.combat_log,
        kind:,
        unit_id:,
        own_unit_id: entered.unit_id,
        frame:,
      ),
    )
    cast_state.Broadcast(news:) -> #(entered, [
      unit_tell.broadcast(entered:, news:),
    ])
    cast_state.StartTimer(timer:, after_ms:) -> #(entered, [
      out.StartTimer(timer:, after_ms:),
    ])
    cast_state.CancelTimer(timer:) -> #(entered, [out.CancelTimer(timer:)])
    cast_state.Log(level:, text:) -> #(entered, [out.Log(level:, text:)])
    cast_state.Strike(asked:) ->
      strike_begins(entered:, unit_settings:, now:, asked:)
    cast_state.TickStrike(asked:) ->
      tick_strike_begins(entered:, unit_settings:, now:, asked:)
    cast_state.FindFieldUnits(asked:) ->
      field_units_found(entered:, unit_settings:, now:, asked:)
    cast_state.FindProxyTickUnits(asked:) ->
      proxy_tick_units_found(entered:, unit_settings:, now:, asked:)
    cast_state.SummonMade(summon:) ->
      bot_made(entered:, unit_settings:, now:, summon:)
    cast_state.SummonGone(summon:) -> bot_gone(entered:, summon:)
    cast_state.RideBoarded(ride:) ->
      ride_boarded(entered:, unit_settings:, now:, ride:)
      |> then_standing(unit_settings:, now:)
    cast_state.RideLeft(ride:) ->
      ride_step.left(entered:, now:, ride:)
      |> then_standing(unit_settings:, now:)
    cast_state.Bound(bind_point_id:) -> #(entered, [
      out.ToCharacter(message: character_message.Bind(
        from: entered.address,
        bind_point_id:,
      )),
    ])
    cast_state.Completed(from:) ->
      completed(entered:, unit_settings:, now:, from:)
    cast_state.Activated(unit_id:, alive_at_press:, by_item:, cast_id:, ..) ->
      // The go is raised even when the unit has left the picture or died, and a use
      // of a creature the player no longer sees, or that died since the press, counts
      // for no objective (`SetUnitDeathState` 0x14045e740 cancels the player's current
      // cast that targets a unit when the unit's death state is set).
      case use_event(tables:, entered:, unit_id:, alive_at_press:, by_item:) {
        Ok(#(target, checklist_index, event)) -> {
          // The projector's link is read before the count, which can close the
          // objective it opens; the move follows the count's writes.
          let link =
            projector_link(
              unit_settings:,
              entered:,
              now:,
              target:,
              unit_id:,
              checklist_index:,
            )
          let #(entered, counted) =
            connection_objective.used(
              entered:,
              unit_settings:,
              now:,
              target:,
              event:,
            )
          let #(entered, moved) =
            projector_moved(
              entered:,
              unit_settings:,
              now:,
              creature_id: target.creature_id,
              link:,
            )
          let #(entered, stopped) =
            stopped_by_move(entered:, unit_settings:, now:, cast_id:, moved:)
          // A use of the housing hologram visits the player's home: it asks for the move the
          // House recall asks for, after the use is counted.
          let visit = case target.creature_id == housing_hologram {
            True -> [
              recall_asked(
                entered:,
                action: recall_action.RecallHouse,
                source: character_message.Hologram,
              ),
            ]
            False -> []
          }
          // A use of the plot's exit pad takes the player off the plot.
          let leave = case target.creature_id == plot_exit_pad {
            True -> [leave_plot_asked(entered:)]
            False -> []
          }
          // A click of a clicked dungeon entrance asks to enter.
          let #(entered, asked) = portal.clicked(entered:, tables:, unit_id:)
          #(
            entered,
            list.flatten([counted, stopped, moved, visit, leave, asked]),
          )
        }
        Error(Nil) -> #(entered, [])
      }
    cast_state.ShortcutCast(spell4_id:, target:) ->
      // A cast at a unit the player no longer sees, or that died since the press,
      // counts for no objective, as a use does.
      case cast_event(tables:, entered:, spell4_id:, target:) {
        Ok(event) ->
          connection_objective.counted(entered:, unit_settings:, now:, event:)
        Error(Nil) -> #(entered, [])
      }
    cast_state.QuestAdvanced(advances:, with:) ->
      connection_objective.advanced(
        entered:,
        unit_settings:,
        now:,
        advances:,
        with: advance_event(tables:, entered:, with:),
      )
    cast_state.Pay(payments:) -> connection_resource.paid(entered:, payments:)
    cast_state.Gain(gains:, fired:) ->
      connection_resource.gained(entered:, gains:, fired:)
    cast_state.CasterChangeStarts(
      source:,
      change: cast_state.HeldChange(change:),
    ) ->
      connection_landing.started(
        entered:,
        unit_settings:,
        now:,
        source:,
        change: player_change.Applies(change:),
      )
    cast_state.CasterChangeStarts(
      change: cast_state.Heal(vital:, amount:, multi:, ..),
      ..,
    ) ->
      connection_healing.healed(
        entered:,
        unit_settings:,
        now:,
        vital:,
        amount:,
        extra: option.map(multi, fn(multi) { multi.amount }),
      )
    cast_state.CasterChangeStarts(source:, change: cast_state.Look(disguise:)) ->
      connection_look.started(entered:, source:, disguise:)
    cast_state.CasterChangeEnds(source:) ->
      connection_landing.ended(entered:, unit_settings:, now:, source:)
    cast_state.OtherPlayerChangeStarts(
      address:,
      source:,
      change:,
      sight:,
      spell4_id:,
      effect:,
    ) -> #(entered, [
      unit_tell.landing(
        entered:,
        to: address.address,
        landing: map_message.ChangeStart(
          change: player_change.PlayerChangeStarts(
            from: entered.address,
            source:,
            change:,
            sight:,
            spell4_id:,
            effect:,
          ),
        ),
      ),
    ])
    cast_state.OtherPlayerChangeEnds(address:, source:) -> #(entered, [
      unit_tell.landing(
        entered:,
        to: address.address,
        landing: map_message.ChangeEnd(change: player_change.PlayerChangeEnds(
          from: entered.address,
          source:,
        )),
      ),
    ])
    cast_state.OtherPlayerCastWent(address:, cast_id:) -> #(entered, [
      unit_tell.landing(
        entered:,
        to: address.address,
        landing: map_message.CastWent(change: player_change.PlayerCastWent(
          from: entered.address,
          cast_id:,
        )),
      ),
    ])
    cast_state.StealthChanged(stealthed:) -> #(entered, [
      out.Write(frame: connection_frames.unit_stealth_frame(
        unit_id: entered.unit_id,
        stealthed:,
      )),
      unit_tell.broadcast(entered:, news: unit_news.Stealth(stealthed:)),
      // The map keeps a stealthed player out of every creature's ring: the server's
      // choice. Told last, after the owner's 0x8f5 and the viewers' news.
      unit_tell.to_the_map(told: map_message.StealthChanged(
        unit: entered.address,
        stealthed:,
      )),
    ])
    cast_state.TargetChangeStarts(unit_id:, life:, source:, modifier:) -> #(
      entered,
      [
        unit_tell.creature(
          entered:,
          unit_id:,
          life:,
          payload: map_message.ModifierStarts(source:, modifier:),
        ),
      ],
    )
    cast_state.TargetChangeEnds(unit_id:, life:, source:) -> #(entered, [
      unit_tell.creature(
        entered:,
        unit_id:,
        life:,
        payload: map_message.ModifierEnds(source:),
      ),
    ])
    cast_state.ForcedMoveStarts(unit_id:, life:, move:) -> {
      let #(entered, tell) =
        creature_thrown(entered:, unit_settings:, unit_id:, life:, move:)
      #(entered, [tell])
    }
    cast_state.CreatureDespawns(unit_id:, life:, went_at_ms:, delay_ms:) -> #(
      entered,
      [
        creature_despawned(
          entered:,
          unit_id:,
          life:,
          went_at_ms:,
          delay_ms:,
          end: map_message.Leaves,
        ),
      ],
    )
    cast_state.UsedUnitDespawns(unit_id:, went_at_ms:, delay_ms:, end:) -> #(
      entered,
      used_unit_despawned(
        entered:,
        unit_id:,
        went_at_ms:,
        delay_ms:,
        end: case end {
          activate.Leaves -> map_message.Leaves
          activate.Dies ->
            map_message.Dies(
              unit_id: entered.unit_id,
              group_id: entered.unit.group_id,
            )
        },
      ),
    )
    cast_state.CreatureHoldsUnitStates(unit_id:, life:, went_at_ms:, rows:) -> #(
      entered,
      [
        creature_holds_unit_states(
          entered:,
          unit_id:,
          life:,
          went_at_ms:,
          rows:,
        ),
      ],
    )
    cast_state.CreatureControlsEnd(unit_id:, life:, cast_id:) -> #(entered, [
      unit_tell.creature(
        entered:,
        unit_id:,
        life:,
        payload: map_message.ControlsEnd(cast_id:),
      ),
    ])
  }
}

/// The held procs fire for the events the input raised (genesis_prime/unit/cast/cast
/// `State.pending`), after the input's own effects: the unit draws what the pending
/// events need from its own stream (`cast_proc.proc_draws_needed`: the chance words first, then
/// the gate rolls) and gives the rule the poses, checklist indexes and kinds of the units the
/// events name that its picture holds, then carries out the effects of the fires, which end
/// in the same pass for what they raise. A fire's own go is a later input, so the passes end:
/// an input with nothing pending draws nothing and makes no second call.
fn procs_fired(
  done done: #(unit_state.State, List(Out)),
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(entered, written) = done
  case cast_proc.has_pending(cast: entered.cast) {
    True -> {
      let #(words, rolls) = cast_proc.proc_draws_needed(cast: entered.cast)
      let #(entered, bytes) =
        drawn(
          entered:,
          count: words * proc_word_bytes + rolls * prerequisite.roll_bytes,
        )
      let assert Ok(word_bytes) =
        bit_array.slice(bytes, 0, words * proc_word_bytes)
        as "the draw is as long as the words it is to give"
      let assert Ok(roll_bytes) =
        bit_array.slice(
          bytes,
          words * proc_word_bytes,
          rolls * prerequisite.roll_bytes,
        )
        as "the draw is as long as the rolls it is to give"
      let unit_ids = cast_proc.pending_units(cast: entered.cast)
      let #(updated, fired) =
        cast.procs_fire(
          cast: entered.cast,
          caster: caster_of(tables: unit_settings.tables, entered:),
          now:,
          poses: shown.poses_of(
            picture: entered.shown,
            unit_ids:,
            now_ms: now.monotonic_ms,
            viewer: unit_state.viewer(entered:),
          ),
          indexes: shown.checklist_indexes_of(picture: entered.shown, unit_ids:),
          units: shown.first_units_of(
            picture: entered.shown,
            unit_ids:,
            caster_unit: entered.unit_id,
          ),
          draws: random.words(bytes: word_bytes),
          rolls: prerequisite.rolls_of(bytes: roll_bytes),
        )
      let #(entered, more) =
        cast_effects(
          entered: with_cast(entered:, cast: updated),
          unit_settings:,
          now:,
          effects: fired,
        )
      #(entered, list.append(written, more))
    }
    False -> done
  }
}

/// The unit with its stream moved on by `count` bytes, and the bytes: every draw of the unit's
/// rule (a proc's, a throw's, a strike's rolls) takes its own stream, which starts from the
/// seed of its start.
fn drawn(
  entered entered: unit_state.State,
  count count: Int,
) -> #(unit_state.State, BitArray) {
  let #(stream, bytes) = random.bytes(entered.random, count)
  #(unit_state.State(..entered, random: stream), bytes)
}

/// The bytes of a chance draw: one 32-bit word (`random.words`).
const proc_word_bytes = 4

/// The unit with its stream moved on by the draws of `count` heals, a critical and a
/// multi-heal roll for each (`hit.heal_draws_of`). A count of 0 draws nothing, so a go or a timer
/// with no heal to roll leaves the stream as it was.
fn heal_rolls_drawn(
  entered entered: unit_state.State,
  count count: Int,
) -> #(unit_state.State, List(hit.HealDraw)) {
  let #(entered, bytes) = drawn(entered:, count: hit.heal_draw_bytes(count:))
  #(entered, hit.heal_draws_of(bytes:))
}

/// The throw of the creature `unit_id` of `life`, told through the player's map as a
/// strike's tell goes: the unit draws `forced_move.draw_bytes` from its stream, reads the two
/// fractions (`forced_move.draws_of`), takes the player's place now and race radius as the
/// `Reference` and tells the creature `Thrown`. The unit it returns holds the stream after the
/// draw.
fn creature_thrown(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  unit_id unit_id: Int,
  life life: Int,
  move move: forced_move.Move,
) -> #(unit_state.State, Out) {
  let #(entered, bytes) = drawn(entered:, count: forced_move.draw_bytes)
  let reference =
    forced_move.Reference(
      place: movement.place(entered.movement),
      radius: hit_radius.of_playing(
        tables: unit_settings.tables,
        race_id: entered.identity.race_id,
      ),
    )
  #(
    entered,
    unit_tell.creature(
      entered:,
      unit_id:,
      life:,
      payload: map_message.Thrown(throw: forced_move.Throw(
        move:,
        draws: forced_move.draws_of(bytes:),
        reference:,
      )),
    ),
  )
}

/// The end of the creature `unit_id` of `life`, told through the player's map as a
/// strike's tell goes: the unit tells the creature `Despawn` with `delay_ms`, `went_at_ms`
/// and how it ends, and draws nothing.
fn creature_despawned(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  life life: Int,
  went_at_ms went_at_ms: Int,
  delay_ms delay_ms: Int,
  end end: map_message.UnitEnd,
) -> Out {
  unit_tell.creature(
    entered:,
    unit_id:,
    life:,
    payload: map_message.Despawn(delay_ms:, went_at_ms:, end:),
  )
}

/// The end of the unit the player used, told to its creature when the picture holds it
/// alive (`creature_despawned`) and to no one when the unit is another player, a static
/// object, dead or gone from the picture: the activate cast names the unit and the creature's
/// process, which holds the life, is the one that carries the end out.
fn used_unit_despawned(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  went_at_ms went_at_ms: Int,
  delay_ms delay_ms: Int,
  end end: map_message.UnitEnd,
) -> List(Out) {
  case dict.get(entered.shown, unit_id) {
    Ok(shown.ShownCreature(life:, alive: True, ..)) -> [
      creature_despawned(
        entered:,
        unit_id:,
        life:,
        went_at_ms:,
        delay_ms:,
        end:,
      ),
    ]
    Ok(shown.ShownCreature(alive: False, ..))
    | Ok(shown.ShownObject(..))
    | Ok(shown.ShownPlayer(..))
    | Ok(shown.ShownPet(..))
    | Error(Nil) -> []
  }
}

/// The unit states the go holds on the creature `unit_id` of `life`, told through the
/// player's map as a removal goes: the unit tells the creature `UnitStates` with the
/// go's `rows` and its time, and draws nothing.
fn creature_holds_unit_states(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  life life: Int,
  went_at_ms went_at_ms: Int,
  rows rows: List(held_unit_state.Row),
) -> Out {
  unit_tell.creature(
    entered:,
    unit_id:,
    life:,
    payload: map_message.UnitStates(rows:, went_at_ms:),
  )
}

/// A go asked: its targets are selected from the units the client shows, the
/// caster's rolls are drawn from the unit's stream, and the strike rule begins
/// its round (genesis_prime/unit/spell/strike).
fn strike_begins(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: cast_state.GoAsked,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let attacker = attacker_of(unit_settings:, entered:)
  let selection =
    strike.select(
      asked:,
      attacker:,
      picture: entered.shown,
      areas: spell_area.areas(tables:),
      now_ms: now.monotonic_ms,
    )
  let #(entered, entropy) =
    drawn(
      entered:,
      count: strike.entropy_needed(selection:, caster: attacker.unit_id),
    )
  let unit_ids =
    list.flatten([
      list.map(selection.units, fn(aimed) { aimed.unit_id }),
      list.map(selection.players, fn(address) { address.unit_id }),
      strike.foe_unit_ids(selection:),
    ])
  let gate =
    cast_tick.strike_gate(
      cast: entered.cast,
      caster: caster_of(tables:, entered:),
      poses: shown.poses_of(
        picture: entered.shown,
        unit_ids:,
        now_ms: now.monotonic_ms,
        viewer: unit_state.viewer(entered:),
      ),
      indexes: shown.checklist_indexes_of(picture: entered.shown, unit_ids:),
      units: shown.first_units_of(
        picture: entered.shown,
        unit_ids:,
        caster_unit: entered.unit_id,
      ),
    )
  let #(updated, effects) =
    strike.begin(
      strike: entered.strike,
      selection:,
      attacker:,
      formulas: rating.formulas(tables:),
      entropy:,
      gate:,
      now:,
    )
  strike_carried_out(
    entered: with_strike(entered:, strike: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// A tick asked: the strike rule begins its round of the one unit the tick lands on,
/// with the caster's rolls drawn from the unit's stream as a go's are.
fn tick_strike_begins(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: cast_state.TickAsked,
) -> #(unit_state.State, List(Out)) {
  let #(entered, entropy) =
    drawn(entered:, count: strike.tick_entropy_needed(asked:))
  let #(updated, effects) =
    strike.begin_tick(
      strike: entered.strike,
      asked:,
      attacker: attacker_of(unit_settings:, entered:),
      formulas: rating.formulas(tables: unit_settings.tables),
      entropy:,
      now:,
    )
  strike_carried_out(
    entered: with_strike(entered:, strike: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// A unit the summon rule made: it stands beside its owner, who is told its unit and pet, and
/// the map its news. One that cannot be made ends, with its limiter and one error
/// line, so that the rule holds none out that nobody sees.
fn bot_made(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  summon summon: summon.Summon,
) -> #(unit_state.State, List(Out)) {
  let place = movement.place(entered.movement)
  case
    summoned_unit.pet_of(
      tables: unit_settings.tables,
      summon:,
      owner_unit_id: entered.unit_id,
      owner_max_health: player_life.max_health(life: entered.life),
      level: unit_state.level_of(entered:),
      faction_id: entered.unit.tail.faction_id,
      place:,
    )
  {
    Ok(pet) -> {
      let summoned = summoned_unit.added(state: entered.summoned, summon:, pet:)
      let frames =
        summoned_unit.made_frames(
          state: summoned,
          summon:,
          pet:,
          server_time_ms: server_clock.server_time(
            origin_ms: entered.clock_origin_ms,
            monotonic_ms: now.monotonic_ms,
          ),
        )
      #(
        unit_state.State(..entered, summoned:),
        list.append(list.map(frames, out.Write), [
          unit_tell.owned(
            entered:,
            unit_id: summon.unit_id,
            news: unit_news.PetAppeared(pet:),
          ),
        ]),
      )
    }
    Error(why) -> {
      let #(entered, ended) =
        dismissed(entered:, unit_settings:, now:, unit_ids: [summon.unit_id])
      #(entered, [
        out.Log(
          level: LogError,
          text: "no "
            <> case summon.kind {
            spell_plan.EngineerBot -> "bot"
            spell_plan.VanityPet -> "vanity pet"
            spell_plan.Fights -> "fighting pet"
            spell_plan.Stands -> "standing unit"
          }
            <> " of Creature2 "
            <> int.to_string(summon.bot.creature_id.value)
            <> " is made: "
            <> pet_unit.body_error_text(why),
        ),
        ..ended
      ])
    }
  }
}

/// A unit the summon rule ended: its timer is cancelled, and its owner is told the pet and
/// the unit are gone, and the map. A summon that made no unit writes nothing.
fn bot_gone(
  entered entered: unit_state.State,
  summon summon: summon.Summon,
) -> #(unit_state.State, List(Out)) {
  case summoned_unit.running(state: entered.summoned, unit_id: summon.unit_id) {
    Error(Nil) -> #(entered, [])
    Ok(running) -> #(
      unit_state.State(
        ..entered,
        summoned: summoned_unit.removed(
          state: entered.summoned,
          key: summon.key,
        ),
      ),
      list.flatten([
        case summoned_unit.timer(running:) {
          Some(timer) -> [out.CancelTimer(timer:)]
          None -> []
        },
        // The cast the bot holds open ends before its unit does.
        case running.bot.phase {
          bot_step.Casting(cast_id:, ..) -> [
            out.Write(frame: cast_frame.finished_frame(cast_id:)),
          ]
          bot_step.Idle(..) -> []
        },
        list.map(
          summoned_unit.gone_frames(state: entered.summoned, summon:),
          out.Write,
        ),
        [
          unit_tell.owned(
            entered:,
            unit_id: summon.unit_id,
            news: unit_news.Removed,
          ),
        ],
      ]),
    )
  }
}

/// A bot's cast goes off: the strike of the one damage row `damage_effect_id` of the spell
/// `spell4_id`, with the owner as it is now. Its go marks the creature when the row aims at
/// the area (`spell_plan.area_effects`).
pub fn bot_strikes(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: strike.BotAsked,
  spell4_id spell4_id: Spell4Id,
  damage_effect_id damage_effect_id: Spell4EffectsId,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let blow =
    spell4_effects.get(tables, damage_effect_id)
    |> result.replace_error(Nil)
    |> result.try(fn(effect) {
      spell_area.damage_row_of(tables:, spell4_id: spell4_id.value, effect:)
      |> result.replace_error(Nil)
      |> result.map(fn(row) {
        #(row, spell_plan.area_effects(effects: [effect]))
      })
    })
  case blow {
    Ok(#(spell_area.Once(effect: blow), area_effects)) -> {
      let #(entered, entropy) =
        drawn(entered:, count: strike.bot_entropy_needed)
      let #(updated, effects) =
        strike.begin_bot(
          strike: entered.strike,
          asked:,
          blow:,
          area_effects:,
          attacker: attacker_of(unit_settings:, entered:),
          formulas: rating.formulas(tables:),
          entropy:,
          now:,
        )
      strike_carried_out(
        entered: with_strike(entered:, strike: updated),
        unit_settings:,
        now:,
        effects:,
      )
    }
    Ok(#(spell_area.Periodic(..), _)) | Error(Nil) -> #(entered, [
      out.Log(
        level: LogError,
        text: "the damage row of the bot's attack, Spell4 "
          <> int.to_string(spell4_id.value)
          <> ", is not one blow, so the bot strikes nothing",
      ),
      ..bot_finished(
        entered:,
        bot_unit_id: asked.bot_unit_id,
        cast_id: asked.cast_id,
      )
    ])
  }
}

/// The go of the cast `cast_id` of the bot's shield spell: the row `heal` restores the
/// owner's shield, worked out from the owner as it is now, as a heal of the owner's own is,
/// its critical and multi-heal rolls among it (a guess, as `cast_heal.heal_rolls_needed` says
/// of a shield heal). The go lists the heal on the owner and the cast ends.
pub fn bot_shields(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  cast_id cast_id: Int,
  bot_unit_id bot_unit_id: Int,
  place place: Place,
  heal heal: spell_plan.Heal,
  area_effects area_effects: set.Set(Int),
) -> #(unit_state.State, List(Out)) {
  let #(entered, rolls) = heal_rolls_drawn(entered:, count: 1)
  let #(heal_roll, _) = hit.heal_roll_taken(rolls:)
  let caster = caster_of(tables: unit_settings.tables, entered:)
  let #(product, _) =
    cast_heal.healed_on(
      row: heal,
      unit_id: entered.unit_id,
      caster:,
      passed_in: None,
      struck: [],
      heal_roll:,
    )
  case product {
    cast_state.Healing(healed:) -> {
      let listed =
        cast_state.listed_without_row(
          effect_id: healed.effect_id,
          delay_ms: healed.delay_ms,
          damage: Some(cast_heal.heal_description(healed:)),
        )
      let go =
        cast_frame.go_message(
          cast_id:,
          phase: 0,
          place:,
          area_effects:,
          in_area: [],
          struck: [],
          listed: [#(entered.unit_id, [listed])],
        )
      let went =
        bot_told(
          entered:,
          bot_unit_id:,
          frame: cast_frame.went_frame(go:),
          news: unit_news.CastWent(go:),
        )
      let #(entered, raised) =
        connection_healing.healed(
          entered:,
          unit_settings:,
          now:,
          vital: healed.vital,
          amount: healed.amount,
          extra: option.map(healed.extra, fn(extra) { extra.amount }),
        )
      #(
        entered,
        list.flatten([
          went,
          raised,
          bot_finished(entered:, bot_unit_id:, cast_id:),
        ]),
      )
    }
    cast_state.Plain | cast_state.Described(..) | cast_state.CooldownKept(..) -> #(
      entered,
      [
        out.Log(
          level: LogError,
          text: "the heal row of the bot's shield, Spell4Effects "
            <> int.to_string(heal.effect_id.value)
            <> ", is not one heal, so the owner is given nothing",
        ),
        ..bot_finished(entered:, bot_unit_id:, cast_id:)
      ],
    )
  }
}

/// The end of a bot's cast, without which the client keeps it.
pub fn bot_finished(
  entered entered: unit_state.State,
  bot_unit_id bot_unit_id: Int,
  cast_id cast_id: Int,
) -> List(Out) {
  bot_told(
    entered:,
    bot_unit_id:,
    frame: cast_frame.finished_frame(cast_id:),
    news: unit_news.CastFinished(cast_id:),
  )
}

/// One message of a bot: written to the owner, and told to the map as the bot's news.
pub fn bot_told(
  entered entered: unit_state.State,
  bot_unit_id bot_unit_id: Int,
  frame frame: frame.Frame,
  news news: unit_news.News,
) -> List(Out) {
  [
    out.Write(frame:),
    unit_tell.owned(entered:, unit_id: bot_unit_id, news:),
  ]
}

/// The round of a summon's blow closed: the owner and the viewers are told the go of the
/// summon's cast and its end. For one that is gone by then the owner is told the end alone,
/// so its client holds no cast of it.
fn bot_went(
  entered entered: unit_state.State,
  asked asked: strike.BotAsked,
  area_effects area_effects: set.Set(Int),
  struck struck: Option(cast_state.Struck),
) -> #(unit_state.State, List(Out)) {
  let cast_id = asked.cast_id
  let gone =
    result.is_error(summoned_unit.running(
      state: entered.summoned,
      unit_id: asked.bot_unit_id,
    ))
  use <- bool.guard(
    when: gone,
    return: #(entered, [
      out.Write(frame: cast_frame.finished_frame(cast_id:)),
    ]),
  )
  let struck = option.values([struck])
  let went =
    cast_frame.creature_went(
      cast_id:,
      phase: 0,
      place: asked.place,
      area_effects:,
      struck:,
    )
  // Each message of the go as the owner is written it and as the map is told it.
  let messages =
    list.flatten([
      [#(cast_frame.went_frame(go: went), unit_news.CastWent(go: went))],
      case cast_frame.creature_missed(cast_id:, struck:) {
        Some(missed) -> [
          #(cast_frame.missed_frame(missed:), unit_news.CastMissed(missed:)),
        ]
        None -> []
      },
      [
        #(cast_frame.finished_frame(cast_id:), unit_news.CastFinished(cast_id:)),
      ],
    ])
  #(
    entered,
    list.flat_map(messages, fn(message) {
      bot_told(
        entered:,
        bot_unit_id: asked.bot_unit_id,
        frame: message.0,
        news: message.1,
      )
    }),
  )
}

/// A tick of a periodic Proxy aimed at the area asked for its units: they are selected
/// from the picture as it is now (`strike.select_proxy_tick`), the poses, checklist indexes
/// and first units its target gate reads are gathered as a go's are, and the cast rule
/// answers in the same input (`cast.proxy_tick_units_found`), its children carried out in
/// place of the ask. No creature is asked and nothing waits.
fn proxy_tick_units_found(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: cast_state.ProxyTickAsked,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let unit_ids =
    strike.select_proxy_tick(
      asked:,
      attacker: attacker_of(unit_settings:, entered:),
      picture: entered.shown,
      areas: spell_area.areas(tables:),
      now_ms: now.monotonic_ms,
    )
  let #(updated, effects) =
    cast.proxy_tick_units_found(
      cast: entered.cast,
      caster: caster_of(tables:, entered:),
      now:,
      asked:,
      units: unit_ids,
      poses: shown.poses_of(
        picture: entered.shown,
        unit_ids:,
        now_ms: now.monotonic_ms,
        viewer: unit_state.viewer(entered:),
      ),
      indexes: shown.checklist_indexes_of(picture: entered.shown, unit_ids:),
      first_units: shown.first_units_of(
        picture: entered.shown,
        unit_ids:,
        caster_unit: entered.unit_id,
      ),
    )
  carried_out(
    entered: with_cast(entered:, cast: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// The units inside a field's area are read from the picture as a tick's are, and the cast
/// rule answers in the same input (`cast.field_looked`), its effects carried out in place of
/// the ask.
fn field_units_found(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  asked asked: cast_state.FieldAsked,
) -> #(unit_state.State, List(Out)) {
  let tables = unit_settings.tables
  let #(inside, places) =
    strike.select_field(
      asked:,
      attacker: attacker_of(unit_settings:, entered:),
      picture: entered.shown,
      areas: spell_area.areas(tables:),
      now_ms: now.monotonic_ms,
    )
  let #(updated, effects) =
    cast.field_looked(
      cast: entered.cast,
      caster: fn() { caster_of(tables:, entered:) },
      asked:,
      inside:,
      places:,
      now:,
    )
  carried_out(
    entered: with_cast(entered:, cast: updated),
    unit_settings:,
    now:,
    effects:,
  )
}

/// The player as its strikes take it: who it is, where it stands and faces, which
/// player faction it is of, what its damage reads of it (its level and its Assault and
/// Support Rating), its health and shield as they are now (a formula's caster kinds
/// read them) and its properties.
fn attacker_of(
  unit_settings unit_settings: UnitSettings,
  entered entered: unit_state.State,
) -> strike.Attacker {
  let place = movement.place(entered.movement)
  let faction = faction_of(entered:)
  strike.Attacker(
    unit_id: entered.unit_id,
    address: entered.address,
    pose: area.pose_of(place:),
    place:,
    move_seq: entered.move_seq,
    hit_radius: hit_radius.of_playing(
      tables: unit_settings.tables,
      race_id: entered.identity.race_id,
    ),
    faction:,
    stats: stats_of(tables: unit_settings.tables, entered:),
    vitals: player_life.vitals(life: entered.life),
    properties: entered.properties,
    players_in_sight: player_address.in_sight(
      viewers: entered.viewers,
      picture: entered.shown,
    ),
    in_group: fn(group, unit_id) {
      shown.in_group(
        tables: unit_settings.tables,
        picture: entered.shown,
        group:,
        unit_id:,
      )
    },
    group_id: entered.unit.group_id,
    duel_opponent: entered.duel_opponent,
  )
}

/// The unit with its strike state replaced.
pub fn with_strike(
  entered entered: unit_state.State,
  strike strike: strike.State,
) -> unit_state.State {
  unit_state.State(..entered, strike:)
}

/// What the strike rule decided, carried out in order, with the unit as they leave
/// it: a strike told to a creature through the player's map, a timer, a closed
/// round's go (the cast rule's `went`), the news held for the round's units, or a log
/// line.
pub fn carry_strike(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(strike.Effect),
) -> #(unit_state.State, List(Out)) {
  strike_carried_out(entered:, unit_settings:, now:, effects:)
  |> procs_fired(unit_settings:, now:)
}

/// The strike's effects carried out in order, with no proc fired: a strike begun inside the
/// effect that asked for it leaves the pending events to the input's end (`cast_effects`).
fn strike_carried_out(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(strike.Effect),
) -> #(unit_state.State, List(Out)) {
  list.fold(effects, #(entered, []), fn(so_far, effect) {
    let #(entered, done) = so_far
    let #(entered, more) = case effect {
      strike.TellStrike(unit_id:, life:, tell:) -> #(entered, [
        unit_tell.creature(
          entered:,
          unit_id:,
          life:,
          payload: map_message.Strike(tell:),
        ),
      ])
      strike.TellPlayerStrike(address:, strike:) -> #(entered, [
        unit_tell.landing(
          entered:,
          to: address.address,
          landing: map_message.HealStrike(strike:),
        ),
      ])
      strike.TellFoeStrike(address:, tell:) -> #(entered, [
        unit_tell.landing(
          entered:,
          to: address.address,
          landing: map_message.FoeStrike(tell:),
        ),
      ])
      strike.StartTimer(timer:, after_ms:) -> #(entered, [
        out.StartTimer(timer:, after_ms:),
      ])
      strike.CancelTimer(timer:) -> #(entered, [out.CancelTimer(timer:)])
      strike.Went(
        asked:,
        in_area:,
        struck:,
        gates_passed:,
        node_left_out:,
        stack_lodged:,
      ) -> {
        let needed =
          cast_gate.rolls_needed(
            cast: entered.cast,
            caster: entered.unit_id,
            cast_id: asked.cast_id,
            phase: asked.phase,
            struck:,
          )
        let #(entered, bytes) =
          drawn(entered:, count: needed * prerequisite.roll_bytes)
        let #(entered, heal_rolls) =
          heal_rolls_drawn(
            entered:,
            count: cast_heal.heal_rolls_needed(
              cast: entered.cast,
              cast_id: asked.cast_id,
              phase: asked.phase,
            ),
          )
        // A row aimed at the primary target reaches it though no hit names it (it
        // deflected the strike), and its target apply prerequisite reads that unit too.
        let unit_ids =
          list.unique([asked.primary_target, ..cast_gate.hit_units(struck:)])
        let #(updated, cast_effects_out) =
          cast.went(
            cast: entered.cast,
            caster: caster_of(tables: unit_settings.tables, entered:),
            now:,
            cast_id: asked.cast_id,
            phase: asked.phase,
            spell: result.map(
              spell_area.of_spell(
                areas: spell_area.areas(tables: unit_settings.tables),
                spell4_id: asked.spell4_id,
              ),
              fn(area) { area.spell },
            ),
            struck:,
            gates_passed:,
            node_left_out:,
            stack_lodged:,
            in_area:,
            poses: shown.poses_of(
              picture: entered.shown,
              unit_ids:,
              now_ms: now.monotonic_ms,
              viewer: unit_state.viewer(entered:),
            ),
            indexes: shown.checklist_indexes_of(
              picture: entered.shown,
              unit_ids:,
            ),
            units: shown.first_units_of(
              picture: entered.shown,
              unit_ids:,
              caster_unit: entered.unit_id,
            ),
            rolls: prerequisite.rolls_of(bytes:),
            heal_rolls:,
            fired: asked.fired,
          )
        carried_out(
          entered: with_cast(entered:, cast: updated),
          unit_settings:,
          now:,
          effects: cast_effects_out,
        )
      }
      strike.Ticked(asked:, struck:) -> {
        let #(updated, cast_effects_out) =
          cast.ticked(
            cast: entered.cast,
            caster: caster_of(tables: unit_settings.tables, entered:),
            now:,
            asked:,
            struck:,
          )
        carried_out(
          entered: with_cast(entered:, cast: updated),
          unit_settings:,
          now:,
          effects: cast_effects_out,
        )
      }
      strike.BotWent(asked:, area_effects:, struck:) ->
        bot_went(entered:, asked:, area_effects:, struck:)
      strike.Released(unit_id:, news:) -> #(
        entered,
        creature_news_frames(entered:, unit_id:, news:),
      )
      strike.Log(level:, text:) -> #(entered, [out.Log(level:, text:)])
    }
    #(entered, list.append(done, more))
  })
}

/// The frame of a creature's news, when its client still shows the creature: 0x937
/// for its health, 0x88c for its death.
pub fn creature_news_frames(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> List(Out) {
  use <- bool.guard(when: !dict.has_key(entered.shown, unit_id), return: [])
  case news {
    unit_news.Health(health:, dead:) -> {
      let body =
        bit_stream.must(
          UnitHealth(unit_id:, health:, dead: connection_frames.bit(dead)),
          unit_health.encode,
        )
      [out.Write(frame: Frame(message_id: unit_health.message_id, body:))]
    }
    unit_news.Died -> [
      out.Write(frame: connection_frames.death_state_frame(unit_id:, dead: True)),
    ]
    unit_news.Shield(shield:) -> [
      out.Write(frame: connection_frames.shield_frame(unit_id:, shield:)),
    ]
    unit_news.CameBack
    | unit_news.DeathLogged
    | unit_news.CameBackLogged
    | unit_news.Appeared(..)
    | unit_news.CreatureAppeared(..)
    | unit_news.Removed
    | unit_news.CastStarted(..)
    | unit_news.CastWent(..)
    | unit_news.CastMissed(..)
    | unit_news.CastTicked(..)
    | unit_news.DrainLogged(..)
    | unit_news.CastTargetsRemoved(..)
    | unit_news.CastStackRemoved(..)
    | unit_news.CastFinished(..)
    | unit_news.CastInterrupted(..)
    | unit_news.CreatureMoved(..)
    | unit_news.CreaturePlaced(..)
    | unit_news.CreatureFaces(..)
    | unit_news.Targeting(..)
    | unit_news.Tagged(..)
    | unit_news.Threat(..)
    | unit_news.CombatState(..)
    | unit_news.CrowdControlApplied(..)
    | unit_news.CrowdControlEnded(..)
    | unit_news.CasterRestrictionApplied(..)
    | unit_news.CasterRestrictionEnded(..)
    | unit_news.UnitStateHeld(..)
    | unit_news.UnitStateEnded(..)
    | unit_news.InterruptArmor(..)
    | unit_news.Absorption(..)
    | unit_news.Level(..)
    | unit_news.Sheathed(..)
    | unit_news.PropertiesChanged(..)
    | unit_news.Stealth(..)
    | unit_news.LookChanged(..)
    | unit_news.TitleChanged(..)
    | unit_news.PvpFlags(..)
    | unit_news.BonesChanged(..)
    | unit_news.GuildChanged(..)
    | unit_news.GroupChanged(..)
    | unit_news.HeldCastEnded(..)
    | unit_news.HeldCastStarted(..)
    | unit_news.PetAppeared(..)
    | unit_news.FieldStood(..)
    | unit_news.FieldGone(..) -> []
  }
}
