//// The cast rule's shortcut cast (`genesis_prime/unit/cast/cast.shortcut`): the player's press of
//// the button an open cast-a-spell objective gave it, on the client's own rows and a clock the
//// test drives. Expected values come from these places:
//// - `opcode.0x9d`: the press names the client's cast id (never 0), the Spell4 id of the
////   shortcut and a target.
//// - `0x14039b340`: the client refuses a press of a spell it holds no shortcut for with result
////   1 (`UnableToCreateSpell`).
//// - `0x14055bdc0`: a spell of targetType 0, 2, 6 or 7 takes the caster, and 1, 3, 5 or 8 the
////   player's target.
//// - `opcode.0x9d.target_checks`, `CheckCast 0x1403ae8c0`, `CheckCastAndPrerequisites
////   0x1403ace00`, `CheckCastActivateSpell 0x1403b44b0`, `CheckCastUnitTargetRange
////   0x1403b2240`: what the client tests of a unit a press names, in its order: 91 for no
////   unit, 32 for the caster, 106 and 107, 108, 102, 89, the range (104, 105), then the
////   caster's and the target's cast conditions (151, 281).
//// - Spell4 25306 (Q3915): castTime 2000, Spell4Base 11896... the objective 5197's spell.
//// - Spell4 34448 (row 10349's spell): prerequisiteIdCasterCast 11700, `0x1403ace00`.
//// - Spell4 70503 (row 18165's spell): Spell4Base 47487, castMethod 5 (a client-side
////   interaction), whose answer 0x805 carries the Spell4Base id plus 1 (`opcode.0x805.fields`).
//// - Spell4 35436 (row 11555's spell): targetType 1, a Knockdown on the target that lasts
////   until removed, which the plan drops.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/cast_result
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/quest/prerequisite as prerequisite_rule
import genesis_prime/shared/spell/activate.{type Target, Body, Usable}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/unit/unit_news.{CastStarted}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import genesis_prime/unit/sight/held_state
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/shortcut_spell
import support/client_tables
import support/fixture_tables
import unit/cast/cast_support as support

import connection/intent_support
import genesis_prime/data/message/crowd_control_state.{
  type CrowdControlState, Stun,
}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/spell_go
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/creature/creature_path
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import support/place_support
import support/planted_table.{Integer}
import support/player_state_support
import tools/owned_test
import unitest

const the_self_spell = 25_306

const the_prerequisite_spell = 34_448

const the_interaction_spell = 70_503

/// Spell4Base 47487 plus 1, the word the client's 0x805 carries for spell 70503.
const the_interaction_word = 47_488

const clients_cast_id = 7

/// The caster's own unit id (`support.caster`).
const the_caster = 7

const the_hologram_spell = 42_735

/// The edge of a creature's body, whatever it is: the gap tests below are edge to edge.
const creature_radius = 1.0

fn shortcuts() -> shortcut_spell.Shortcuts {
  shortcut_spell.shortcuts(tables: fixture_tables.shared())
}

fn press_body(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  target target: Int,
) -> BitArray {
  let assert Ok(body) =
    cast_objective_ability.encode(CastObjectiveAbility(
      client_cast_id:,
      spell4_id:,
      target_unit_id: target,
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the message fits"
  body
}

/// A creature the caster's client shows: its unit id, its Creature2 row, its faction and how
/// far its edge stands from the caster's edge, to the east.
type Unit {
  Unit(
    unit_id: Int,
    creature_id: Int,
    faction_id: Int,
    gap: Float,
    alive: Bool,
    in_combat: Bool,
    /// The crowd-control states the caster's client was told the creature holds.
    held: List(CrowdControlState),
    /// A harvest node the caster may not gather.
    barred: Bool,
    /// The health and maximum health the caster's picture holds of it, none when no news
    /// told its maximum.
    health: Option(prerequisite_rule.Vital),
  )
}

/// What the caster's client shows: creatures and other players, by unit id.
type Scene {
  Scene(units: List(Unit), players: List(Int))
}

fn nothing_shown() -> Scene {
  Scene(units: [], players: [])
}

fn unit(id unit_id: Int, of creature_id: Int, at gap: Float) -> Unit {
  Unit(
    unit_id:,
    creature_id:,
    faction_id: 0,
    gap:,
    alive: True,
    in_combat: False,
    held: [],
    barred: False,
    health: None,
  )
}

fn place_of(unit unit: Unit) -> start_place.Place {
  support.place_beside_the_player(radius: creature_radius, gap: unit.gap)
}

fn picture_of(scene scene: Scene) -> shown.Picture {
  list.map(scene.units, fn(unit) {
    #(
      unit.unit_id,
      shown.ShownCreature(
        spawn_id: SpawnId(1),
        creature_id: Creature2Id(unit.creature_id),
        faction_id: unit.faction_id,
        checklist_index: 0,
        path: creature_path.Standing(at: place_of(unit:)),
        life: 100,
        alive: unit.alive,
        hit_radius: creature_radius,
        attackable: Attackable(exile: True, dominion: True),
        hostile_to: Hostile(exile: False, dominion: False),
        in_combat: unit.in_combat,
        held: list.map(unit.held, fn(state) {
          held_state.HeldState(state:, instance_id: 1)
        }),
        unit_states: [],
        face: option.None,
        faced_yaw: option.None,
        area_pickable: True,
      ),
    )
  })
  |> list.append(
    list.map(scene.players, fn(id) {
      #(id, shown.ShownPlayer(state: player_state_support.a_player()))
    }),
  )
  |> dict.from_list
}

/// What the unit is to the caster, as the connection reads it from the picture.
fn target_of(scene scene: Scene) -> fn(Int) -> Target {
  fn(unit_id) {
    case list.contains(scene.players, unit_id) {
      True -> activate.AnotherPlayer
      False ->
        case list.find(scene.units, fn(unit) { unit.unit_id == unit_id }) {
          Error(Nil) -> activate.Unseen
          Ok(unit) -> {
            let assert Ok(row) =
              creature2.get(
                tables: fixture_tables.shared(),
                id: Creature2Id(unit.creature_id),
              )
              as "the creature is a root of the fixture"
            Usable(
              spawn_id: SpawnId(1),
              faction_id: unit.faction_id,
              creature_id: unit.creature_id,
              creature: activate.creature_of(row:),
              checklist_index: 0,
              link: activate.NoLink,
              body: Body(place: place_of(unit:), radius: creature_radius),
              alive: unit.alive,
              in_combat: unit.in_combat,
              held: unit.held,
              unit_states: [],
              withheld: None,
              barred: unit.barred,
            )
          }
        }
    }
  }
}

/// The standing caster with the health its picture holds of the scene's creatures.
fn caster_seeing(scene scene: Scene) -> cast_state.Caster {
  cast_state.Caster(
    ..support.caster(),
    creatures_health: list.filter_map(scene.units, fn(unit) {
        option.to_result(unit.health, Nil)
        |> result.map(fn(vital) {
          let health =
            shown.CreatureHealth(
              health: float.truncate(vital.current),
              maximum: Some(float.truncate(vital.maximum)),
            )
          #(unit.unit_id, health)
        })
      })
      |> dict.from_list,
  )
}

/// The press of the spell by the standing caster, who holds these buttons and sees this
/// scene.
fn press_in(
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  scene scene: Scene,
  state state: State,
  spell4_id spell4_id: Int,
  held held: Set(Int),
  client_cast_id client_cast_id: Int,
  target target: Int,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  let picture = picture_of(scene:)
  cast.shortcut(
    cast: state,
    press: intent_support.shortcut(body: press_body(
      client_cast_id:,
      spell4_id:,
      target:,
    )),
    caster: caster_seeing(scene:),
    shortcuts:,
    held:,
    activations: activate.activations(tables: fixture_tables.shared()),
    target_of: target_of(scene:),
    in_cast_group: fn(group, unit_id) {
      shown.in_group(
        tables: fixture_tables.shared(),
        picture:,
        group:,
        unit_id:,
      )
    },
    caster_radius: place_support.player_hit_radius,
    now: support.at(ms:),
  )
}

fn press_holding(
  state state: State,
  spell4_id spell4_id: Int,
  held held: Set(Int),
  client_cast_id client_cast_id: Int,
  target target: Int,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  press_in(
    shortcuts: shortcuts(),
    scene: nothing_shown(),
    state:,
    spell4_id:,
    held:,
    client_cast_id:,
    target:,
    at: ms,
  )
}

/// The press, at a unit, of a held spell, which the rule must take whatever it answers.
fn press_at(
  scene scene: Scene,
  state state: State,
  spell4_id spell4_id: Int,
  target target: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  press_at_with(
    shortcuts: shortcuts(),
    scene:,
    state:,
    spell4_id:,
    target:,
    at: ms,
  )
}

/// The same, for the shortcuts of these tables.
fn press_at_with(
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  scene scene: Scene,
  state state: State,
  spell4_id spell4_id: Int,
  target target: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    press_in(
      shortcuts:,
      scene:,
      state:,
      spell4_id:,
      held: set.from_list([spell4_id]),
      client_cast_id: clients_cast_id,
      target:,
      at: ms,
    )
    as "a 0x9d that fits the message is taken, started or refused"
  taken
}

/// Every effect of a press played out on a clock the test drives: the press's, then each
/// timer's in turn, with each go striking nobody. Returns the time each timer fired at.
fn played(
  state state: State,
  pressed pressed: List(Effect),
  at ms: Int,
) -> #(List(Int), List(Effect)) {
  let #(state, started) =
    support.answered_with_no_targets(state:, effects: pressed, at: ms)
  let #(_, steps) = support.run_timers(state:, effects: started, from_ms: ms)
  #(
    list.map(steps, fn(step) { step.0 }),
    list.append(started, flattened(steps:)),
  )
}

/// The press of a held spell, which the rule must take.
fn press(
  state state: State,
  spell4_id spell4_id: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    press_holding(
      state:,
      spell4_id:,
      held: set.from_list([spell4_id]),
      client_cast_id: clients_cast_id,
      target: 0,
      at: ms,
    )
    as "a 0x9d that fits the message is taken"
  taken
}

fn flattened(steps steps: List(#(Int, List(Effect)))) -> List(Effect) {
  list.flat_map(steps, fn(step) { step.1 })
}

pub fn a_press_of_a_held_self_spell_casts_on_the_caster_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), spell4_id: the_self_spell, at: 1000)
  assert support.ids(frames: support.writes(effects: pressed)) == [0x07FD]
    as "opcode.0x9d: the caster is told its cast started"
  let assert [frame] = support.writes(effects: pressed)
  let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
  assert confirmed.client_cast_id == clients_cast_id
    && confirmed.primary_target_unit_id == 7
    as "0x14055bdc0: targetType 0 takes the caster, unit 7, whatever the press names"
  let assert [CastStarted(start: started), ..] = support.tells(effects: pressed)
    as "the map is told the start"
  assert started.spell4_id == the_self_spell
    && started.caster_unit_id == 7
    && started.primary_target_unit_id == 7
    as "the viewers see Spell4 25306 cast by the caster on itself"
  assert support.shortcut_casts(effects: pressed) == []
    as "nothing counts at the press: a cast counts when the spell lands"
  let #(_, steps) = support.run_timers(state:, effects: pressed, from_ms: 1000)
  assert list.map(steps, fn(step) { step.0 }) == [3000]
    as "Spell4 25306's castTime is 2000"
  let effects = flattened(steps:)
  assert support.ids(frames: support.writes(effects:)) == [0x07F4, 0x07FE]
    as "the go, then the finish"
  let before_the_count =
    list.take_while(effects, fn(effect) {
      support.shortcut_casts(effects: [effect]) == []
    })
  assert support.ids(frames: support.writes(effects: before_the_count))
    == [0x07F4, 0x07FE]
    as "the go's finish 0x7fe is written before the count its go raises"
  assert support.shortcut_casts(effects:)
    == [cast_state.ShortcutCast(spell4_id: the_self_spell, target: None)]
    as "the go raises ShortcutCast for the spell, once, with no unit: it was cast on the caster"
}

pub fn a_press_of_a_spell_not_held_is_refused_with_result_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(#(state, effects)) =
    press_holding(
      state: cast_state.new(),
      spell4_id: the_self_spell,
      held: set.new(),
      client_cast_id: clients_cast_id,
      target: 0,
      at: 1000,
    )
    as "a press of a spell not held is refused, not an error"
  let assert [frame] = support.writes(effects:)
    as "a refused press writes one 0x7fc and nothing else"
  let assert Ok(refused) = spell_cast_refused.decode(frame.body)
  assert refused.client_cast_id == clients_cast_id
    && refused.spell4_id == the_self_spell
    && cast_result.to_value(refused.result) == 1
    as "0x14039b340: the client's own refusal of a spell it holds no shortcut for is result 1"
  assert support.tells(effects:) == [] && support.started_timers(effects:) == []
    as "no cast starts"
  assert state == cast_state.new() as "the state is unchanged"
}

pub fn a_shortcut_press_with_cast_id_0_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  assert press_holding(
      state: cast_state.new(),
      spell4_id: the_self_spell,
      held: set.from_list([the_self_spell]),
      client_cast_id: 0,
      target: 0,
      at: 1000,
    )
    == Error(cast_state.NoClientCastId)
    as "opcode.0x9d: the cast id is the client's counter, which never gives 0"
}

pub fn a_cancelled_shortcut_cast_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), spell4_id: the_self_spell, at: 1000)
  let #(_, left_alone) =
    support.run_timers(state:, effects: pressed, from_ms: 1000)
  assert support.shortcut_casts(effects: flattened(steps: left_alone))
    == [cast_state.ShortcutCast(spell4_id: the_self_spell, target: None)]
    as "the same press left alone counts at its go, so the nothing below is the cancel's"
  let id = support.pressed_id(effects: pressed)
  let assert Ok(#(cancelled, effects)) =
    support.cancelled(
      state:,
      cast_id: id,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 1500,
    )
    as "opcode.0x801: 6 with the bit 1 is what the client sends for a cast that ends"
  assert support.shortcut_casts(effects:) == []
    && support.ids(frames: support.writes(effects:)) == [0x07FE]
    as "the cast ends with its finish, and counts nothing"
  let assert [#(timer, _)] = support.started_timers(effects: pressed)
  let #(_, late) = support.fired(state: cancelled, timer:, at: 3000)
  assert support.shortcut_casts(effects: late) == []
    as "the go's timer firing after the cancel raises nothing"
}

pub fn a_shortcut_press_whose_caster_cast_prerequisite_fails_is_refused_151_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, effects) =
    press(state: cast_state.new(), spell4_id: the_prerequisite_spell, at: 1000)
  assert support.refusal_results(effects:)
    == [cast_result.to_value(cast_result.PrereqCasterCast)]
    as "Spell4 34448's prerequisiteIdCasterCast is Prerequisite 11700, which the caster with no quest fails: 0x1403ace00 refuses with 151"
  assert support.tells(effects:) == [] && support.started_timers(effects:) == []
    as "no cast starts"
}

pub fn a_pressed_creatures_subject_carries_the_states_the_press_holds_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 77268's TargetCast, Prerequisite 36053, takes a gate of type 56 on Taunt (state 13):
  // the first unit of the gate is the pressed creature, and its table is the states the caster's
  // client was told the creature holds (`Usable.held`; `0x14045d440.count`, `0x1404a2100` case
  // 56).
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 36_053, with: [
    #("flags", Integer(0)),
    #("prerequisiteTypeId0", Integer(56)),
    #("prerequisiteTypeId1", Integer(0)),
    #("prerequisiteComparisonId0", Integer(1)),
    #("prerequisiteComparisonId1", Integer(0)),
    #("value0", Integer(13)),
    #("value1", Integer(0)),
    #("objectId0", Integer(0)),
  ])
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let scene_of = fn(held) {
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 910, of: 30_233, at: 3.0), held:),
    ])
  }
  let at_the_creature = fn(held) {
    press_at_with(
      shortcuts:,
      scene: scene_of(held),
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 910,
      at: 1000,
    ).1
  }
  let taunting = at_the_creature([crowd_control_state.Taunt])
  assert support.refusal_results(effects: taunting) == []
    && confirmed_targets(effects: taunting) == [910]
    as "a creature held under Taunt meets the gate of state 13: the cast starts"
  assert support.warning_lines(effects: taunting) == []
    as "the condition is read, so no warning about an unread condition is written"
  assert support.refusal_results(effects: at_the_creature([]))
    == [code(cast_result.PrereqTargetCast)]
    as "a creature that holds no state fails the gate: refused 281"
  assert support.refusal_results(effects: at_the_creature([Stun]))
    == [code(cast_result.PrereqTargetCast)]
    as "a creature held under another state (Stun, 0) fails the gate of state 13: refused 281"
}

pub fn a_press_of_a_spell_whose_cast_gate_reads_a_state_is_decided_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 34448's CasterCast, Prerequisite 11700, takes a gate of type 56 on Root (state 2), and
  // Spell4 77268's TargetCast, Prerequisite 36053, a gate of type 77 on comparison 2 (no state
  // held). `0x1403ace00` decides each from the table of the unit it names: the caster's own
  // is the states its casts hold, the creature's the states its client was told.
  use tables <- fixture_tables.changes(edits: [
    #("Prerequisite", 11_700, [
      #("flags", Integer(0)),
      #("prerequisiteTypeId0", Integer(56)),
      #("prerequisiteTypeId1", Integer(0)),
      #("prerequisiteComparisonId0", Integer(1)),
      #("prerequisiteComparisonId1", Integer(0)),
      #("value0", Integer(2)),
      #("value1", Integer(0)),
    ]),
    #("Prerequisite", 36_053, [
      #("flags", Integer(0)),
      #("prerequisiteTypeId0", Integer(77)),
      #("prerequisiteTypeId1", Integer(0)),
      #("prerequisiteComparisonId0", Integer(2)),
      #("prerequisiteComparisonId1", Integer(0)),
      #("value0", Integer(0)),
      #("value1", Integer(0)),
      #("objectId0", Integer(0)),
    ]),
  ])
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let rooted =
    cast_state.State(
      ..cast_state.new(),
      restrictions: dict.insert(
        dict.new(),
        unit_properties.Source(cast_id: 5, effect_id: Spell4EffectsId(1)),
        cast_state.HeldRestriction(
          state: crowd_control_state.Root,
          instance_id: 1,
        ),
      ),
    )
  let by_the_caster = fn(state) {
    press_at_with(
      shortcuts:,
      scene: nothing_shown(),
      state:,
      spell4_id: the_prerequisite_spell,
      target: 0,
      at: 1000,
    ).1
  }
  let free = by_the_caster(cast_state.new())
  assert support.refusal_results(effects: free)
    == [code(cast_result.PrereqCasterCast)]
    && support.warning_lines(effects: free) == []
    as "a caster whose casts hold no Root fails the gate of state 2: refused 151, with the condition read"
  let held = by_the_caster(rooted)
  assert support.refusal_results(effects: held) == []
    && support.tells(effects: held) != []
    as "a caster whose cast holds Root meets the gate: the cast starts"
  let at_the_creature = fn(held) {
    press_at_with(
      shortcuts:,
      scene: Scene(..nothing_shown(), units: [
        Unit(..unit(id: 910, of: 30_233, at: 3.0), held:),
      ]),
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 910,
      at: 1000,
    ).1
  }
  let calm = at_the_creature([])
  assert support.refusal_results(effects: calm) == []
    && confirmed_targets(effects: calm) == [910]
    as "a creature that holds no state meets the gate of no state held: the cast starts"
  assert support.refusal_results(effects: at_the_creature([Stun]))
    == [code(cast_result.PrereqTargetCast)]
    as "a creature that holds a state fails it: refused 281"
}

pub fn the_press_refuses_a_target_gate_on_jump_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 34448's CasterCast, Prerequisite 11700, and Spell4 77268's TargetCast, Prerequisite
  // 36053, each take a gate of type 86 (bit 0x40 of the first unit's state flags word,
  // `unit.state_flags`). The caster's word is the one its client sent last, 0 when it has sent none;
  // a pressed creature's bit is clear, because the server keeps no jump flag for a creature.
  let gate = fn(comparison) {
    [
      #("flags", Integer(0)),
      #("prerequisiteTypeId0", Integer(86)),
      #("prerequisiteTypeId1", Integer(0)),
      #("prerequisiteComparisonId0", Integer(comparison)),
      #("prerequisiteComparisonId1", Integer(0)),
      #("value0", Integer(0)),
      #("value1", Integer(0)),
      #("objectId0", Integer(0)),
    ]
  }
  let refusals = fn(comparison: Int, spell4_id: Int, target: Int) {
    use tables <- fixture_tables.changes(edits: [
      #("Prerequisite", 11_700, gate(comparison)),
      #("Prerequisite", 36_053, gate(comparison)),
    ])
    let effects =
      press_at_with(
        shortcuts: shortcut_spell.shortcuts(tables:),
        scene: Scene(..nothing_shown(), units: [
          unit(id: 910, of: 30_233, at: 3.0),
        ]),
        state: cast_state.new(),
        spell4_id:,
        target:,
        at: 1000,
      ).1
    #(support.refusal_results(effects:), support.warning_lines(effects:))
  }
  assert refusals(1, 77_268, 910) == #([code(cast_result.PrereqTargetCast)], [])
    as "a pressed creature whose jump bit is clear fails a gate asking for it set: refused 281, with the condition read"
  assert refusals(2, 77_268, 910) == #([], [])
    as "and meets a gate asking for it clear: the cast starts"
  assert refusals(1, the_prerequisite_spell, 0)
    == #([code(cast_result.PrereqCasterCast)], [])
    as "a caster whose word is 0 fails a gate asking for the jump bit set: refused 151"
  assert refusals(2, the_prerequisite_spell, 0) == #([], [])
    as "and meets a gate asking for it clear"
}

pub fn a_client_side_interaction_shortcut_cast_counts_after_its_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), spell4_id: the_interaction_spell, at: 1000)
  assert support.ids(frames: support.writes(effects: pressed)) == [0x07FD]
    as "opcode.0x7fd.csi: the caster is told the start, and no go: the cast waits for the client's answer"
  assert support.started_timers(effects: pressed) == []
    && support.shortcut_casts(effects: pressed) == []
    as "castMethod 5 has no cast time to wait out, and nothing counts yet"
  let id = support.pressed_id(effects: pressed)
  let answer = fn(result) {
    let assert Ok(taken) = interaction_answered(state:, cast_id: id, result:)
      as "an answer naming the waiting interaction and its spell is taken"
    taken
  }
  let #(answered, asked) = answer(interaction_result.Succeeded)
  // The go asks the picture for the units it strikes; the caster's own cast strikes none.
  let #(_, succeeded) =
    support.answered_with_no_targets(state: answered, effects: asked, at: 1200)
  assert support.ids(frames: support.writes(effects: succeeded))
    == [0x07F4, 0x07FE]
    as "the success answer sends the go, then the finish"
  assert support.shortcut_casts(effects: succeeded)
    == [cast_state.ShortcutCast(spell4_id: the_interaction_spell, target: None)]
    as "the go raises ShortcutCast for the spell, once"
  let #(_, failed) = answer(interaction_result.Failed)
  assert support.shortcut_casts(effects: failed) == []
    && support.ids(frames: support.writes(effects: failed)) == [0x07F9, 0x07FE]
    as "opcode.0x7fe.csi: a failed interaction fails the cast with 0x7f9 and its finish, and counts nothing"
}

pub fn a_second_answer_while_the_first_success_strikes_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), spell4_id: the_interaction_spell, at: 1000)
  let id = support.pressed_id(effects: pressed)
  let assert Ok(#(answered, _)) =
    interaction_answered(
      state:,
      cast_id: id,
      result: interaction_result.Succeeded,
    )
    as "the first answer is taken"
  assert interaction_answered(
      state: answered,
      cast_id: id,
      result: interaction_result.Succeeded,
    )
    == Error(cast_state.NoInteractionWaits(cast_id: id))
    as "csi.ends: one interaction sends exactly one of 0, 1 or 2, so a second answer, before the strike round of the first one is answered, names no waiting interaction"
}

/// The client's 0x805 for the interaction spell's cast, at 1200 ms.
fn interaction_answered(
  state state: cast_state.State,
  cast_id cast_id: Int,
  result result: interaction_result.InteractionResult,
) -> Result(#(cast_state.State, List(Effect)), cast_state.Refusal) {
  support.interaction_answered(
    state:,
    cast_id:,
    result:,
    word: the_interaction_word,
    caster: support.caster(),
    at: 1200,
  )
}

/// The primary target unit of each 0x7fd the effects write.
fn confirmed_targets(effects effects: List(Effect)) -> List(Int) {
  list.map(support.confirmed_in(effects:), fn(confirmed) {
    confirmed.primary_target_unit_id
  })
}

/// What a press at `target` answers with a unit shown: the refusal results, from a fresh
/// state.
fn refused_at(
  scene scene: Scene,
  spell4_id spell4_id: Int,
  target target: Int,
) -> List(Int) {
  refused_with(shortcuts: shortcuts(), scene:, spell4_id:, target:)
}

/// The same, for the shortcuts of these tables.
fn refused_with(
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  scene scene: Scene,
  spell4_id spell4_id: Int,
  target target: Int,
) -> List(Int) {
  let #(_, effects) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id:,
      target:,
      at: 1000,
    )
  assert support.tells(effects:) == [] && support.started_timers(effects:) == []
    as "a refused press starts no cast"
  support.refusal_results(effects:)
}

fn code(result: cast_result.CastResult) -> Int {
  cast_result.to_value(result)
}

pub fn a_press_of_a_targeted_spell_at_a_cast_group_unit_starts_on_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 900, of: 41_604, at: 10.0)])
  let #(state, pressed) =
    press_at(
      scene:,
      state: cast_state.new(),
      spell4_id: the_hologram_spell,
      target: 900,
      at: 1000,
    )
  assert support.refusal_results(effects: pressed) == []
    && support.ids(frames: support.writes(effects: pressed)) == [0x07FD]
    as "Spell4 42735 (Spell4Base 26923: cast group 5506 holds Creature2 41604, range 15) at a unit 10 m off passes every check, and the caster is told its cast started"
  assert confirmed_targets(effects: pressed) == [900]
    as "0x14055bdc0: targetType 1 takes the unit the press names"
  let assert [CastStarted(start: started), ..] = support.tells(effects: pressed)
    as "the map is told the start"
  assert started.spell4_id == the_hologram_spell
    && started.caster_unit_id == the_caster
    && started.primary_target_unit_id == 900
    as "the viewers see the cast by the caster on the unit"
  let #(_, effects) = played(state:, pressed:, at: 1000)
  assert support.ids(frames: support.writes(effects:))
    == [0x07FD, 0x07F4, 0x07FE]
    as "Spell4 42735 has castTime 0: the start, the go, then the finish"
  assert support.shortcut_casts(effects:)
    == [
      cast_state.ShortcutCast(
        spell4_id: the_hologram_spell,
        target: Some(cast_state.PressedAt(unit_id: 900, alive_at_press: True)),
      ),
    ]
    as "the go raises ShortcutCast with the unit the press named, alive"
}

pub fn a_targeted_press_with_no_target_is_refused_91_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 900, of: 41_604, at: 10.0)])
  assert refused_at(scene:, spell4_id: the_hologram_spell, target: 0)
    == [code(cast_result.NoTarget)]
    as "CheckCast 0x1403ae8c0: a press that names no unit is refused 91 (CasterMustHaveTarget is 31, TargetUnknown 90)"
}

pub fn a_targeted_press_at_a_unit_not_shown_is_refused_91_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 900, of: 41_604, at: 10.0)])
  assert refused_at(scene:, spell4_id: the_hologram_spell, target: 901)
    == [code(cast_result.NoTarget)]
    as "a unit the caster's client does not show is refused 91 too"
}

pub fn a_targeted_press_at_the_caster_itself_is_refused_32_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 900, of: 41_604, at: 10.0)])
  assert refused_at(scene:, spell4_id: the_hologram_spell, target: the_caster)
    == [code(cast_result.CasterCannotBePrimaryTarget)]
    as "Spell4TargetMechanics 3's flags are 16, without value 2: the caster cannot be its own primary target (32)"
}

pub fn a_targeted_press_at_a_unit_outside_the_cast_group_is_refused_89_test() -> Nil {
  use <- owned_test.run(10_000)
  let near =
    Scene(..nothing_shown(), units: [unit(id: 902, of: 32_668, at: 10.0)])
  assert refused_at(scene: near, spell4_id: the_hologram_spell, target: 902)
    == [code(cast_result.TargetGroup)]
    as "TargetGroup 5506 holds Creature2 41604, 41609, 41611 and 41613, not 32668"
  let far =
    Scene(..nothing_shown(), units: [unit(id: 902, of: 32_668, at: 40.0)])
  assert refused_at(scene: far, spell4_id: the_hologram_spell, target: 902)
    == [code(cast_result.TargetGroup)]
    as "the cast group is tested before the range, so 40 m off is 89 too, not 105"
}

pub fn with_no_cast_group_a_creature_only_its_own_spells_may_target_test() -> Nil {
  use <- owned_test.run(10_000)
  let own =
    Scene(..nothing_shown(), units: [unit(id: 903, of: 39_073, at: 10.0)])
  let #(_, started) =
    press_at(
      scene: own,
      state: cast_state.new(),
      spell4_id: 41_218,
      target: 903,
      at: 1000,
    )
  assert support.refusal_results(effects: started) == []
    && confirmed_targets(effects: started) == [903]
    as "Spell4 41218 has no cast group and is Creature2 39073's activate spell (Creature2.spell4IdActivate00): it is taken"
  let other =
    Scene(..nothing_shown(), units: [unit(id: 904, of: 8047, at: 10.0)])
  assert refused_at(scene: other, spell4_id: 41_218, target: 904)
    == [code(cast_result.TargetGroup)]
    as "Creature2 8047's flags bit 0 allows a cast only by its own activate spell (5725): 41218 is refused 89"
  let plain =
    Scene(..nothing_shown(), units: [unit(id: 905, of: 30_233, at: 3.0)])
  let #(_, free) =
    press_at(
      scene: plain,
      state: cast_state.new(),
      spell4_id: 30_485,
      target: 905,
      at: 1000,
    )
  assert support.refusal_results(effects: free) == []
    && confirmed_targets(effects: free) == [905]
    as "Spell4 30485 has no cast group and Creature2 30233's flags bit 0 is clear: any spell may target it"
}

pub fn a_targeted_press_too_close_or_too_far_is_refused_104_or_105_test() -> Nil {
  use <- owned_test.run(10_000)
  let at = fn(gap) {
    Scene(..nothing_shown(), units: [unit(id: 906, of: 32_668, at: gap)])
  }
  assert refused_at(scene: at(3.0), spell4_id: 36_050, target: 906)
    == [code(cast_result.TargetRangeMin)]
    as "Spell4 36050's targetMinRange is 5: a unit 3 m off is too close (104)"
  assert refused_at(scene: at(20.0), spell4_id: 36_050, target: 906)
    == [code(cast_result.TargetRangeMax)]
    as "Spell4 36050's targetMaxRange is 15: a unit 20 m off is too far (105)"
  let #(_, effects) =
    press_at(
      scene: at(10.0),
      state: cast_state.new(),
      spell4_id: 36_050,
      target: 906,
      at: 1000,
    )
  assert support.refusal_results(effects:) == []
    && confirmed_targets(effects:) == [906]
    as "10 m is within 5 to 15"
}

pub fn a_targeted_press_at_a_dead_unit_is_refused_106_and_a_living_one_107_test() -> Nil {
  use <- owned_test.run(10_000)
  let dead = fn(creature, gap) {
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 907, of: creature, at: gap), alive: False),
    ])
  }
  assert refused_at(scene: dead(32_668, 10.0), spell4_id: 36_050, target: 907)
    == [code(cast_result.TargetCannotBeDead)]
    as "Spell4Conditions 15 tests the target's life (mask 129, value 0): a dead unit is refused 106"
  assert refused_at(scene: dead(32_526, 10.0), spell4_id: 36_050, target: 907)
    == [code(cast_result.TargetCannotBeDead)]
    as "the life test comes before the cast group: a dead unit outside the group is 106, not 89"
  let alive =
    Scene(..nothing_shown(), units: [unit(id: 907, of: 34_081, at: 3.0)])
  assert refused_at(scene: alive, spell4_id: 38_090, target: 907)
    == [code(cast_result.TargetMustBeDead)]
    as "Spell4Conditions 16 (mask 225, value 1) wants the target dead: a living unit is refused 107"
  let #(_, effects) =
    press_at(
      scene: dead(34_081, 3.0),
      state: cast_state.new(),
      spell4_id: 38_090,
      target: 907,
      at: 1000,
    )
  assert support.refusal_results(effects:) == []
    && confirmed_targets(effects:) == [907]
    as "a dead unit of the group 4075 within 5 m is taken"
}

pub fn a_targeted_press_at_a_unit_in_combat_is_refused_108_test() -> Nil {
  use <- owned_test.run(10_000)
  let fighting = fn(in_combat) {
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 908, of: 32_526, at: 10.0), in_combat:),
    ])
  }
  assert refused_at(scene: fighting(True), spell4_id: 36_212, target: 908)
    == [code(cast_result.TargetCannotBeInCombat)]
    as "Spell4Conditions 17 (mask 227, value 0) tests the target's combat as well as its life: a unit in combat is refused 108"
  let #(_, effects) =
    press_at(
      scene: fighting(False),
      state: cast_state.new(),
      spell4_id: 36_212,
      target: 908,
      at: 1000,
    )
  assert support.refusal_results(effects:) == []
    && confirmed_targets(effects:) == [908]
    as "the same unit out of combat is taken"
}

pub fn a_press_at_a_player_is_refused_102_when_the_valid_targets_forbid_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene = Scene(units: [], players: [909])
  assert refused_at(scene:, spell4_id: 27_684, target: 909)
    == [code(cast_result.TargetCannotBePlayer)]
    as "Spell4ValidTargets 10's targetBitmask is 3: bit 0 refuses a player"
}

pub fn a_press_at_a_player_that_reaches_the_faction_test_is_not_built_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 30485's target conditions row 15 (mask 129, value 0) refuses a dead target, so
  // the press would stop at the life and combat branch before the faction test. The row is
  // planted without it: any life, combat allowed, and no cast group (Spell4Base 30485's
  // targetGroupIdCastGroup is 0), so the press can reach only the faction test.
  use tables <- fixture_tables.changed(table: "Spell4", id: 30_485, with: [
    #("spell4ConditionsIdTarget", Integer(0)),
  ])
  let scene = Scene(units: [], players: [909])
  let #(_, effects) =
    press_at_with(
      shortcuts: shortcut_spell.shortcuts(tables:),
      scene:,
      state: cast_state.new(),
      spell4_id: 30_485,
      target: 909,
      at: 1000,
    )
  assert support.refusal_results(effects:)
    == [code(cast_result.IllegalSpellCast)]
    as "Spell4 30485 (valid targets bitmask 2) lets a player be its target, and a player reaches the client's player faction test (0x1403b4560), which is not built: refused 285"
  let assert [line] = support.warning_lines(effects:)
  assert string.contains(
      line,
      "30485 names another player, who reaches the client's player faction test",
    )
    && !string.contains(line, "life and combat")
    && !string.contains(line, "cast group")
    && string.ends_with(line, ": it is refused with 285")
    && !string.contains(line, "#")
    as "the log names the spell and the faction test, not the life and combat branch, and names no issue"
  let #(_, own) =
    press_at(
      scene: nothing_shown(),
      state: cast_state.new(),
      spell4_id: 77_268,
      target: the_caster,
      at: 1000,
    )
  assert support.refusal_results(effects: own)
    == [code(cast_result.IllegalSpellCast)]
    as "Spell4TargetMechanics 4's flags (11) have value 2: the caster may be its own target, and then the player faction test judges it: refused 285"
  let assert [own_line] = support.warning_lines(effects: own)
  assert string.ends_with(
      own_line,
      "names the caster itself, which the client's player faction test judges: it is refused with 285",
    )
    && !string.contains(own_line, "#")
    as "the log says what is missing, the caster itself reaching the faction test, and names no issue"
}

pub fn a_target_condition_reads_the_casts_the_player_holds_on_the_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 910, of: 30_233, at: 3.0)])
  assert refused_at(scene:, spell4_id: 77_268, target: 910)
    == [code(cast_result.PrereqTargetCast)]
    as "Spell4 77268's prerequisiteIdTargetCast is Prerequisite 36053 (type 15, comparison 1, value 77269): the unit holds no cast of 77269, so 0x1403ace00 refuses with 281"
}

/// A press that names a unit reaches a TargetCast of type 38 only through a spell that an
/// objective, a creature's activate column or an item names. The 16 Spell4 rows whose
/// TargetCast holds a type 38 condition (Spell4 31373, 31532, 33392 and 13 more) are none of
/// them, so a real row cannot be pressed at a creature; the test below plants the shape of
/// the client's Prerequisite 8895 on a spell an objective names, and this one fails when a
/// real row of that kind appears.
pub fn no_real_spell_a_press_reaches_has_a_creature_id_target_cast_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let with_type_38 =
    prerequisite.all(tables)
    |> list.filter(fn(row) {
      list.contains(
        [
          row.prerequisite_type_id0,
          row.prerequisite_type_id1,
          row.prerequisite_type_id2,
        ],
        38,
      )
    })
    |> list.map(fn(row) { row.id })
  let pressed_at_a_unit =
    list.flatten([
      objective_spells(tables:),
      creature2.all(tables)
        |> list.flat_map(fn(row) {
          [
            row.spell4_id_activate00,
            row.spell4_id_activate01,
            row.spell4_id_activate02,
            row.spell4_id_activate03,
          ]
        }),
      item_property.spells_on_activate(tables:),
    ])
  let reaching =
    spell4.all(tables)
    |> list.filter(fn(row) {
      list.contains(with_type_38, row.prerequisite_id_target_cast)
      && list.contains(pressed_at_a_unit, row.id)
    })
    |> list.map(fn(row) { row.id })
  assert reaching == []
    as "no spell an objective, a creature's activate column or an item names has a TargetCast with a type 38 condition, so a test of the creature id reaching that check plants the row"
}

fn objective_spells(tables tables: table_store.Tables) -> List(Int) {
  quest_objective.all(tables)
  |> list.filter_map(fn(row) {
    case objective_kind.cast_spell(objective_kind.of_row(row)) {
      Ok(spell4_id) if spell4_id.value != 0 -> Ok(spell4_id.value)
      Ok(_) | Error(Nil) -> Error(Nil)
    }
  })
}

pub fn a_pressed_creatures_id_reaches_its_target_check_test() -> Nil {
  use <- owned_test.run(10_000)
  // No real row can be pressed at a creature with a type 38 TargetCast (the test above), so
  // Spell4 77268's TargetCast, Prerequisite 36053, takes the shape of the client's
  // Prerequisite 8895 (`table_rows -- Prerequisite 8895`, of Spell4 31532): flags 1 (any of)
  // and two conditions of type 38 comparison 1, on Creature2 ids. The type compares the
  // first unit's Creature2 id with the value (0x14049ecc0), and a pressed creature's id is
  // `Usable.creature_id`.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 36_053, with: [
    #("flags", Integer(1)),
    #("prerequisiteTypeId0", Integer(38)),
    #("prerequisiteTypeId1", Integer(38)),
    #("prerequisiteComparisonId0", Integer(1)),
    #("prerequisiteComparisonId1", Integer(1)),
    #("value0", Integer(52_428)),
    #("value1", Integer(30_233)),
  ])
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let scene =
    Scene(..nothing_shown(), units: [
      unit(id: 910, of: 30_233, at: 3.0),
      unit(id: 911, of: 41_884, at: 3.0),
    ])
  let #(_, at_the_creature) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 910,
      at: 1000,
    )
  assert support.refusal_results(effects: at_the_creature) == []
    && confirmed_targets(effects: at_the_creature) == [910]
    as "a press at the creature of Creature2 30233 meets the second condition, and flags 1 takes either: the cast starts"
  let #(_, at_another) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 911,
      at: 1000,
    )
  assert support.refusal_results(effects: at_another)
    == [code(cast_result.PrereqTargetCast)]
    as "a press at a creature of Creature2 41884 (flags 16388, bit 0 clear, so it passes the cast group of Spell4Base 53267, which has none) meets neither condition (52428, 30233): refused 281"
  assert support.warning_lines(effects: at_another) == []
    as "the condition is read, so no warning about an unread condition is written"
}

/// The fixture rows with TargetGroup 90001, a copy of the client's group 307, made a group of
/// this type naming these words, and Prerequisite 36053 (the TargetCast of Spell4 77268, which
/// an objective names) made one condition of type 44, comparison 1, on that group: the shape of
/// Prerequisite 31022, type 44 on group 10538 (a type 1 group naming Creature2 62550 and 62554).
fn rows_with_a_type_44_target_cast(
  group_type group_type: Int,
  words words: List(Int),
) -> fixture_tables.Rows {
  let cells =
    list.zip(
      ["data0", "data1", "data2", "data3", "data4", "data5", "data6"],
      list.append(words, list.repeat(0, times: 7 - list.length(words))),
    )
    |> list.map(fn(cell) { #(cell.0, Integer(cell.1)) })
  let assert Ok(rows) =
    fixture_tables.add(
      rows: fixture_tables.rows(),
      table: "TargetGroup",
      copy_of: 307,
      id: 90_001,
      with: [#("type", Integer(group_type)), ..cells],
    )
    as "the fixture holds TargetGroup 307 and no row 90001"
  let assert Ok(rows) =
    fixture_tables.change(rows:, table: "Prerequisite", id: 36_053, with: [
      #("prerequisiteTypeId0", Integer(44)),
      #("prerequisiteComparisonId0", Integer(1)),
      #("value0", Integer(90_001)),
    ])
    as "the fixture holds Prerequisite 36053 and its columns"
  rows
}

pub fn a_target_cast_gate_of_type_44_judges_the_pressed_creature_by_its_creature2_id_or_its_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 76099's TargetCast, Prerequisite 36982, holds type 44 rows nested in an any-of with
  // type 15 conditions (`table_rows -- Prerequisite 36982 36980 36981 36983`), and no spell a
  // press at a unit reaches holds a TargetCast of type 44 alone, so Spell4 77268's TargetCast
  // takes the shape of Prerequisite 31022: one type 44 condition, comparison 1
  // (`Prerequisite.prerequisiteTypeId.44`, `0x14049ee40`: the unit is in the group), on a type 1
  // group. The first unit of a TargetCast is the pressed creature (`Usable.creature_id`).
  use creatures <- fixture_tables.on_rows(
    rows: rows_with_a_type_44_target_cast(group_type: 1, words: [30_233, 52_428]),
    reaching: [],
  )
  let shortcuts = shortcut_spell.shortcuts(tables: creatures)
  let scene =
    Scene(..nothing_shown(), units: [
      unit(id: 910, of: 30_233, at: 3.0),
      unit(id: 911, of: 41_884, at: 3.0),
    ])
  let #(_, inside) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 910,
      at: 1000,
    )
  assert support.refusal_results(effects: inside) == []
    && confirmed_targets(effects: inside) == [910]
    as "a press at the creature of Creature2 30233, which the group names, passes the gate: the cast starts"
  let #(_, outside) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 911,
      at: 1000,
    )
  assert support.refusal_results(effects: outside)
    == [code(cast_result.PrereqTargetCast)]
    as "a press at a creature of Creature2 41884, which the group does not name, fails the gate: refused 281"
  assert support.warning_lines(effects: outside) == []
    as "the condition is read, so no warning about an unread condition is written"
  // The same condition on a type 3 group naming Faction2 876 and 994 (the shape of Prerequisite
  // 35898, the TargetCast of Spell4 35736) tests the pressed creature's current faction, the
  // one its 0x262 gave.
  use factions <- fixture_tables.on_rows(
    rows: rows_with_a_type_44_target_cast(group_type: 3, words: [876, 994]),
    reaching: [],
  )
  let shortcuts = shortcut_spell.shortcuts(tables: factions)
  let scene =
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 910, of: 30_233, at: 3.0), faction_id: 876),
      Unit(..unit(id: 911, of: 41_884, at: 3.0), faction_id: 167),
    ])
  let #(_, of_the_group) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 910,
      at: 1000,
    )
  assert support.refusal_results(effects: of_the_group) == []
    && confirmed_targets(effects: of_the_group) == [910]
    as "a press at a creature of Faction2 876, which the group names, passes the gate: the cast starts"
  let #(_, of_another) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id: 77_268,
      target: 911,
      at: 1000,
    )
  assert support.refusal_results(effects: of_another)
    == [code(cast_result.PrereqTargetCast)]
    as "a press at a creature of Faction2 167, which the group does not name, fails the gate: refused 281"
  assert support.warning_lines(effects: of_another) == []
    as "the condition is read, so no warning about an unread condition is written"
}

pub fn a_target_check_on_a_faction_judges_the_pressed_creatures_own_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 30873, the tool of objective 8389, has TargetCast Prerequisite 22552: one
  // condition of type 4, comparison 2, value 306, so the pressed creature's current faction
  // must not be Faction2 306, "Dawngrazer Aggressive" (`Prerequisite.prerequisiteTypeId.4`).
  // Creature2 24248, the Gentle Dawngrazer, is of Faction2 307, "Dawngrazer Neutral".
  let dawngrazer = fn(faction_id) {
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 920, of: 24_248, at: 3.0), faction_id:),
    ])
  }
  let #(_, neutral) =
    press_at(
      scene: dawngrazer(307),
      state: cast_state.new(),
      spell4_id: 30_873,
      target: 920,
      at: 1000,
    )
  assert support.refusal_results(effects: neutral) == []
    as "a Dawngrazer shown with the neutral faction passes the gate"
  assert confirmed_targets(effects: neutral) == [920] as "the cast starts"
  let #(_, aggressive) =
    press_at(
      scene: dawngrazer(306),
      state: cast_state.new(),
      spell4_id: 30_873,
      target: 920,
      at: 1000,
    )
  assert support.refusal_results(effects: aggressive)
    == [code(cast_result.PrereqTargetCast)]
    as "a Dawngrazer shown with the aggressive faction fails the gate: refused 281"
  assert support.warning_lines(effects: aggressive) == []
    as "the condition is read, so no warning about an unread condition is written"
}

pub fn a_shortcut_cast_reads_the_health_of_its_target_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 43164's TargetCast is Prerequisite 17071: a Defiled Protector (Creature2 41884)
  // at 50 % health or less.
  let at_health = fn(current) {
    let protector =
      Unit(
        ..unit(id: 911, of: 41_884, at: 5.0),
        health: Some(prerequisite_rule.Vital(current:, maximum: 100_000.0)),
      )
    press_at(
      scene: Scene(..nothing_shown(), units: [protector]),
      state: cast_state.new(),
      spell4_id: 43_164,
      target: 911,
      at: 1000,
    ).1
  }
  let above = at_health(51_000.0)
  assert support.refusal_results(effects: above)
    == [code(cast_result.PrereqTargetCast)]
    as "51 % is refused 281"
  assert support.warning_lines(effects: above) == []
    as "the condition is read, so no warning about an unread condition is written"
  let at_the_limit = at_health(50_000.0)
  assert support.refusal_results(effects: at_the_limit) == []
    as "50 % is accepted"
  assert support.ids(frames: support.writes(effects: at_the_limit)) == [0x07FD]
    as "the caster is told its cast started"
}

pub fn a_target_condition_the_server_does_not_hold_refuses_as_not_built_test() -> Nil {
  use <- owned_test.run(10_000)
  // The server reads the health condition of Spell4 43164's TargetCast, so its first
  // condition, Prerequisite 17071's type 71, is replaced by one of type 188, which the
  // server does not read.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 17_071, with: [
    #("prerequisiteTypeId0", Integer(188)),
    #("prerequisiteComparisonId0", Integer(1)),
    #("value0", Integer(0)),
    #("objectId0", Integer(0)),
  ])
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 911, of: 41_884, at: 5.0)])
  let #(state, first) =
    press_at_with(
      shortcuts:,
      scene:,
      state: cast_state.new(),
      spell4_id: 43_164,
      target: 911,
      at: 1000,
    )
  assert support.refusal_results(effects: first)
    == [code(cast_result.PrereqTargetCast)]
    as "a condition of a type the server does not read: refused as the cast cannot be judged"
  let assert [line] = support.warning_lines(effects: first)
  assert string.contains(line, "43164") && string.contains(line, "188")
    as "the log names the spell and the type"
  assert string.ends_with(
      line,
      ", which the server does not read: it is refused with 281",
    )
    && !string.contains(line, "#")
    as "the log says what is missing, a prerequisite type the server does not read, and names no issue"
  let #(_, second) =
    press_at_with(
      shortcuts:,
      scene:,
      state:,
      spell4_id: 43_164,
      target: 911,
      at: 2000,
    )
  assert support.refusal_results(effects: second)
    == [code(cast_result.PrereqTargetCast)]
    && support.warning_lines(effects: second) == []
    as "a second press is refused the same and not logged again"
}

pub fn a_caster_condition_of_an_unread_type_refuses_as_not_built_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 32581's CasterCast is Prerequisite 28094; its type 16 condition is replaced by one of
  // type 188, which the server does not read.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 28_094, with: [
    #("flags", Integer(0)),
    #("prerequisiteTypeId0", Integer(188)),
    #("prerequisiteTypeId1", Integer(0)),
    #("prerequisiteComparisonId0", Integer(1)),
    #("prerequisiteComparisonId1", Integer(0)),
    #("value0", Integer(0)),
    #("value1", Integer(0)),
    #("objectId0", Integer(0)),
  ])
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 912, of: 27_545, at: 10.0)])
  let #(_, effects) =
    press_at_with(
      shortcuts: shortcut_spell.shortcuts(tables:),
      scene:,
      state: cast_state.new(),
      spell4_id: 32_581,
      target: 912,
      at: 1000,
    )
  assert support.refusal_results(effects:)
    == [code(cast_result.PrereqCasterCast)]
    as "Spell4 32581's CasterCast is Prerequisite 28094, here a type 188 the server does not read"
  let assert [line] = support.warning_lines(effects:)
  assert string.contains(line, "188") as "the log names the type"
  assert string.ends_with(
      line,
      ", which the server does not read: it is refused with 151",
    )
    && !string.contains(line, "#")
    as "the log says what is missing, a prerequisite type the server does not read, and names no issue"
}

pub fn a_press_of_a_targeted_spell_that_cannot_be_planned_stays_not_built_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 35436's Spell4Effects 212028 aimed by a flag with bit 8 (targetFlags 9), which
  // `spell_plan.aim_of` does not read, so the spell cannot be planned.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 212_028,
    with: [#("targetFlags", Integer(9))],
  )
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 913, of: 32_668, at: 10.0)])
  let #(_, effects) =
    press_at_with(
      shortcuts: shortcut_spell.shortcuts(tables:),
      scene:,
      state: cast_state.new(),
      spell4_id: 35_436,
      target: 913,
      at: 1000,
    )
  assert support.refusal_results(effects:)
    == [code(cast_result.IllegalSpellCast)]
    as "a bit-8 aim is not read, so the plan refuses the spell and its press is refused 285"
  let assert [line] = support.warning_lines(effects:)
  assert string.contains(line, "35436")
    && string.ends_with(line, ": it is refused with 285")
    as "the log names the spell and what is missing, the plan's refusal"
}

pub fn a_press_that_drops_crowd_control_effects_logs_once_drops_them_and_goes_on_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 35436's Spell4Effects 212028 is a Knockdown (dataBits00 8) aimed at the primary
  // target (targetFlags 2) that lasts until removed (flags bit 2), with no prerequisite.
  // No rule of the server ends a creature's state with its spell, so the plan drops the
  // row and the rest of the spell plans: the press starts, and the cast logs the gap.
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 913, of: 31_474, at: 10.0)])
  let #(state, pressed) =
    press_at(
      scene:,
      state: cast_state.new(),
      spell4_id: 35_436,
      target: 913,
      at: 1000,
    )
  assert support.refusal_results(effects: pressed) == []
    && confirmed_targets(effects: pressed) == [913]
    as "the press is taken and the caster is told at once, as for any planned spell"
  let assert [line] = support.warning_lines(effects: pressed)
  assert string.contains(line, "35436")
    && string.contains(line, "212028")
    && string.ends_with(
      line,
      "each a state on another unit held until removed that the server leaves out: its spell never ends, or its apply prerequisite is one the plan cannot read",
    )
    && !string.contains(line, "#")
    as "the log names the spell, the dropped row and what is missing, and names no issue"
  let #(_, again) =
    press_at(scene:, state:, spell4_id: 35_436, target: 913, at: 20_000)
  assert support.warning_lines(effects: again) == []
    as "a second press does not log the gap again"
  let assert Ok(shortcut_spell.Aimed(spell:, ..)) =
    shortcut_spell.planned_of(shortcuts: shortcuts(), spell4_id: 35_436)
    as "the spell plans as an aimed one"
  assert spell_plan.payloads(spell:, as_kind: spell_plan.as_control) == []
    && spell.dropped_controls == [Spell4EffectsId(212_028)]
    as "Spell4Effects 212028 lands nothing: it is the one row dropped"
}

pub fn an_aimed_shortcut_press_despawns_its_target_creature_after_the_go_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 35436 (targetType 1) holds Spell4Effects 71140: a DespawnUnit row aimed at the
  // primary target (targetFlags 2), delayTime 4000, phaseFlags 1. A press of an aimed
  // shortcut gives the pressed unit as the primary target (`cast.aimed_in_range`), so the
  // creature the go struck is the one the row removes, with the row's delay; the go's
  // frames are written before the creature is told.
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 913, of: 31_474, at: 10.0)])
  let #(state, pressed) =
    press_at(
      scene:,
      state: cast_state.new(),
      spell4_id: 35_436,
      target: 913,
      at: 1000,
    )
  let hit =
    cast_state.Hit(
      unit_id: 913,
      unit: cast_state.HitCreature(life: 2),
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    )
  let #(state, started) =
    support.answered_by(state:, effects: pressed, at: 1000, struck: [hit])
  let #(_, steps) =
    support.run_timers_striking(
      state:,
      effects: started,
      from_ms: 1000,
      struck: [hit],
    )
  let effects = list.flatten([pressed, started, flattened(steps:)])
  let assert [despawn] = support.despawns(effects:)
    as "the go tells the one creature it struck to leave, once"
  let assert cast_state.CreatureDespawns(unit_id:, life:, delay_ms:, ..) =
    despawn
    as "the tell is a creature's removal"
  assert unit_id == 913 && life == 2 && delay_ms == 4000
    as "the pressed creature, in the life the round hit, with the row's delay of 4000"
  let position_of = fn(wanted) {
    let assert Ok(found) =
      list.key_find(
        list.index_map(effects, fn(effect, i) { #(effect, i) }),
        wanted,
      )
    found
  }
  let assert [go, ..] =
    support.frames_of(message_id: spell_go.message_id, effects:)
    as "the go's frame is written"
  assert position_of(cast_state.Send(frame: go)) < position_of(despawn)
    as "the go's frame is written before the creature is told"
}

pub fn an_aimed_shortcut_press_at_a_node_the_player_may_not_gather_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The press `an_aimed_shortcut_press_despawns_its_target_creature_after_the_go_test`
  // takes, at a node barred to the caster: 181 TradeskillTier (`0x140466b90`).
  let scene =
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 913, of: 31_474, at: 10.0), barred: True),
    ])
  assert refused_at(scene:, spell4_id: 35_436, target: 913)
    == [code(cast_result.TradeskillTier)]
}

pub fn a_press_of_a_target_type_3_spell_tests_its_faction_cast_group_test() -> Nil {
  use <- owned_test.run(10_000)
  let of_faction = fn(faction_id) {
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 914, of: 30_233, at: 10.0), faction_id:),
    ])
  }
  let #(_, effects) =
    press_at(
      scene: of_faction(390),
      state: cast_state.new(),
      spell4_id: 30_832,
      target: 914,
      at: 1000,
    )
  assert support.refusal_results(effects:) == []
    && confirmed_targets(effects:) == [914]
    as "Spell4 30832's cast group 2591 is type 3 (a faction) holding Faction2 390: a unit of faction 390 is taken"
  assert refused_at(scene: of_faction(1017), spell4_id: 30_832, target: 914)
    == [code(cast_result.TargetGroup)]
    as "a unit of another faction is refused 89"
}

pub fn a_press_of_a_target_type_5_spell_starts_on_its_target_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 915, of: 26_145, at: 10.0)])
  let #(state, pressed) =
    press_at(
      scene:,
      state: cast_state.new(),
      spell4_id: 25_207,
      target: 915,
      at: 1000,
    )
  assert confirmed_targets(effects: pressed) == [915]
    && support.shortcut_casts(effects: pressed) == []
    as "the caster is told at once, and nothing counts before the go"
  let #(times, effects) = played(state:, pressed:, at: 1000)
  assert times == [3000, 33_000]
    as "Spell4 25207's castTime is 2000, pressed at 1000; its type 71 row 40441 is kept for its durationTime of 30000 after the go (`Spell4Effects.effectType.71`)"
  assert support.shortcut_casts(effects:)
    == [
      cast_state.ShortcutCast(
        spell4_id: 25_207,
        target: Some(cast_state.PressedAt(unit_id: 915, alive_at_press: True)),
      ),
    ]
    as "the go at 3000 raises ShortcutCast with the unit"
}

pub fn a_caster_target_kind_plans_with_no_aim_and_a_targeted_kind_keeps_its_aim_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x14055bdc0`: targetType 0 takes the caster, 3 and 5 a target.
  let assert Ok(shortcut_spell.Planned(..)) =
    shortcut_spell.planned_of(shortcuts: shortcuts(), spell4_id: the_self_spell)
    as "Spell4 25306 is of targetType 0, a caster kind: it plans with no aim"
  list.each([30_832, 25_207], fn(spell4_id) {
    let assert Ok(shortcut_spell.Aimed(aim:, ..)) =
      shortcut_spell.planned_of(shortcuts: shortcuts(), spell4_id:)
      as "Spells 30832 (targetType 3) and 25207 (5) take a target: they keep their aim"
    assert aim.targeting.kind == target_mechanic.Targeted
  })
}

pub fn a_channelled_objective_spell_goes_twice_and_raises_one_cast_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 916, of: 8047, at: 5.0)])
  let #(state, pressed) =
    press_at(
      scene:,
      state: cast_state.new(),
      spell4_id: 5725,
      target: 916,
      at: 1000,
    )
  let #(_, effects) = played(state:, pressed:, at: 1000)
  assert support.ids(frames: support.writes(effects: pressed)) == [0x07FD]
    as "the caster is told its cast started"
  assert support.ids(frames: support.writes(effects:))
    == [0x07FD, 0x07F4, 0x07F4, 0x07FE]
    as "Spell4 5725 channels 3000 ms: after the start two goes within it, then the finish"
  assert support.shortcut_casts(effects:)
    == [
      cast_state.ShortcutCast(
        spell4_id: 5725,
        target: Some(cast_state.PressedAt(unit_id: 916, alive_at_press: True)),
      ),
    ]
    as "a channel counts once, at its first go"
}

/// Spell4 64944 (the spell of quest 9373's objective 17880, Spell4Base 42972: cast group 8755,
/// which holds Creature2 57226 through its first target group) names Spell4CCConditions row 1 for its
/// target: row 1's ccStateMask 218960739 has bit 0, Stun.
const the_stun_refusing_spell = 64_944

const a_creature_of_its_group = 57_226

pub fn an_aimed_press_at_a_held_creature_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The spell's own target cast, Prerequisite 28001, is of a type the server does not read
  // and refuses 281 whatever the creature holds. No real shortcut spell whose target row
  // masks a state lacks such a prerequisite (64944 and 66447 both hold a type 102 one), so
  // the row is planted without it, and the arms below meet the state test alone.
  use tables <- fixture_tables.changed(
    table: "Spell4",
    id: the_stun_refusing_spell,
    with: [#("prerequisiteIdTargetCast", Integer(0))],
  )
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let stunned = fn(held, gap) {
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 920, of: a_creature_of_its_group, at: gap), held:),
    ])
  }
  assert refused_with(
      shortcuts:,
      scene: stunned([Stun], 10.0),
      spell4_id: the_stun_refusing_spell,
      target: 920,
    )
    == [122]
    as "0x1403b2240: the target's Spell4CCConditions mask has bit 0 and the unit holds Stun: Target_CannotBe_Stunned (122)"
  let #(_, unheld) =
    press_at_with(
      shortcuts:,
      scene: stunned([], 10.0),
      state: cast_state.new(),
      spell4_id: the_stun_refusing_spell,
      target: 920,
      at: 1000,
    )
  assert support.refusal_results(effects: unheld) == []
    && confirmed_targets(effects: unheld) == [920]
    as "the same creature holding no state passes the state test, and with no prerequisite left the cast starts on it"
  assert refused_with(
      shortcuts:,
      scene: stunned([crowd_control_state.Sleep], 10.0),
      spell4_id: the_stun_refusing_spell,
      target: 920,
    )
    == [124]
    as "row 1's mask has bit 1 too: Sleep gives its own Target_CannotBe result (124)"
  let #(_, snared) =
    press_at_with(
      shortcuts:,
      scene: stunned([crowd_control_state.Snare], 10.0),
      state: cast_state.new(),
      spell4_id: the_stun_refusing_spell,
      target: 920,
      at: 1000,
    )
  assert support.refusal_results(effects: snared) == []
    && confirmed_targets(effects: snared) == [920]
    as "row 1's mask 218960739 has no bit 21: a held Snare passes the state test and the cast starts"
  assert refused_with(
      shortcuts:,
      scene: stunned([Stun], 400.0),
      spell4_id: the_stun_refusing_spell,
      target: 920,
    )
    == [122]
    as "0x1403b2240 tests the state before the range: a held unit out of range is refused 122, not 105"
}

pub fn a_held_creature_outside_the_cast_group_is_refused_its_state_before_the_group_test() -> Nil {
  use <- owned_test.run(10_000)
  let outside = fn(held) {
    Scene(..nothing_shown(), units: [
      Unit(..unit(id: 921, of: 32_668, at: 10.0), held:),
    ])
  }
  assert refused_at(
      scene: outside([]),
      spell4_id: the_stun_refusing_spell,
      target: 921,
    )
    == [code(cast_result.TargetGroup)]
    as "Spell4Base 42972's cast group 8755 holds Creature2 57226 and not 32668: a creature holding no state is refused 89"
  assert refused_at(
      scene: outside([Stun]),
      spell4_id: the_stun_refusing_spell,
      target: 921,
    )
    == [122]
    as "0x1403b2240 tests the target's crowd-control states before CheckCastActivateSpell's cast group: a stunned creature outside the group is refused 122, not 89"
}

/// Every effect of the quest button's cast of the spell, from these tables, pressed at the
/// creature 915 the caster sees and played out on the driven clock, for a test of another
/// module.
pub fn pressed_at_the_creature(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> List(Effect) {
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 915, of: 26_145, at: 10.0)])
  let #(state, pressed) =
    press_at_with(
      shortcuts: shortcut_spell.shortcuts(tables:),
      scene:,
      state: cast_state.new(),
      spell4_id:,
      target: 915,
      at: 1000,
    )
  let #(_, effects) = played(state:, pressed:, at: 1000)
  effects
}

pub fn a_proxy_aimed_at_the_primary_target_of_a_quest_button_cast_at_a_creature_starts_its_child_on_the_caster_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 25207 (targetType 5) starts on the creature the press names. Spell4Effects 999101 is
  // a copy of Proxy 83947 (targetFlags 2, Spell4 76766) set in it: only a bag press names a
  // player for a Proxy aimed at the primary target to start its child on
  // (`spell_plan.OnPrimaryTarget`), so the child of a quest button's cast starts on the caster,
  // unit 7, not on the creature the button's cast is aimed at.
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 83_947,
    id: 999_101,
    with: [#("spellId", Integer(25_207))],
  )
  let scene =
    Scene(..nothing_shown(), units: [unit(id: 915, of: 26_145, at: 10.0)])
  let #(state, pressed) =
    press_at_with(
      shortcuts: shortcut_spell.shortcuts(tables:),
      scene:,
      state: cast_state.new(),
      spell4_id: 25_207,
      target: 915,
      at: 1000,
    )
  assert confirmed_targets(effects: pressed) == [915]
    as "the caster is told the button's cast starts on the creature"
  let #(_, effects) = played(state:, pressed:, at: 1000)
  assert list.map(
      list.filter(support.started_in(effects:), fn(start) {
        start.spell4_id == 76_766
      }),
      fn(start) { start.primary_target_unit_id },
    )
    == [the_caster]
    as "its Proxy aimed at the primary target starts the child on the caster"
}

/// One quest-button cast of a spell holding a copy of a row aimed at the primary target: the
/// row copied, the spell it is set in, the unit the button is pressed at, and the effect ids
/// the cast starts on the caster.
type Aimed {
  Aimed(
    why: String,
    row: Int,
    spell4_id: Int,
    target: Int,
    on_the_caster: List(Int),
  )
}

pub fn a_quest_button_cast_at_a_creature_names_no_player_so_a_row_aimed_at_the_primary_target_writes_no_line_about_sight_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Effects 199192 (Spell4 76766) is Interrupt Armor, 229006 (Spell4 87531) a 3000 ms
  // absorb and 64386 (Spell4 33263) a property modifier, each aimed at the primary target
  // (targetFlags 2) (`table_rows -- Spell4Effects 199192 229006 64386`). Only a bag press
  // names a player (`press.at_a_unit`), so these rows of a quest button's cast at creature 915
  // land on no player and write no line about the sight of one; the same modifier row in a
  // spell on the caster (Spell4 25306) starts on the caster.
  let at_a_creature = fn(why, row) {
    Aimed(why:, row:, spell4_id: 25_207, target: 915, on_the_caster: [])
  }
  let rows = [
    at_a_creature(
      "an Interrupt Armor row aimed at the primary target of a cast at a creature",
      199_192,
    ),
    at_a_creature(
      "an absorb row aimed at the primary target of a cast at a creature",
      229_006,
    ),
    at_a_creature(
      "a StruckChange row aimed at the primary target of a cast at a creature",
      64_386,
    ),
    Aimed(
      why: "the control: the StruckChange row of a cast whose primary target is the caster lands on the caster",
      row: 64_386,
      spell4_id: the_self_spell,
      target: 0,
      on_the_caster: [249_999],
    ),
  ]
  list.each(rows, fn(row) {
    use tables <- fixture_tables.added(
      table: "Spell4Effects",
      copy_of: row.row,
      id: 249_999,
      with: [#("spellId", Integer(row.spell4_id))],
    )
    let scene =
      Scene(..nothing_shown(), units: [unit(id: 915, of: 26_145, at: 10.0)])
    let #(state, pressed) =
      press_at_with(
        shortcuts: shortcut_spell.shortcuts(tables:),
        scene:,
        state: cast_state.new(),
        spell4_id: row.spell4_id,
        target: row.target,
        at: 1000,
      )
    let #(_, effects) = played(state:, pressed:, at: 1000)
    assert list.filter(support.debug_lines(effects:), string.contains(
        _,
        "sight",
      ))
      == []
      as { row.why <> ": no line says a player is not in the caster's sight" }
    assert list.map(support.caster_change_starts(effects:), fn(start) {
        start.0.effect_id.value
      })
      == row.on_the_caster
      as { row.why <> ": the changes started on the caster" }
  })
}
