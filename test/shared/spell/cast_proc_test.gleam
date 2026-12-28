//// The cast rule's procs (`genesis_prime/unit/cast/cast` `State.procs`, `settled`, `died`,
//// `combat_left`): a Proc effect a cast holds on the caster casts its spell at the caster
//// when its trigger happens. The Stalker's passive is the client's own, from the real
//// plans where the client is present; every other holder is planted by hand
//// (`cast_support.child` with a Proc row), on a clock the test drives. Expected values come
//// from these places:
//// - `Spell4Effects.effectType.14.dataBits00.217_218`: the passive 45057 holds Proc 147119
////   (kind 217, enters stealth) casting 60724, 147132 (218, leaves stealth) casting 60769 and
////   211002 (218) casting 79932; `.dataBits00.0_44`: 159136 (kind 44, leaves combat) and 202043
////   (kind 0, dies) cast 63366, whose one effect 159134 is a ModifySpellCooldown that sets the
////   cooldown group 182, the Stealth button's, to 250 ms (`Spell4Effects.effectType.73`).
//// - `Spell4.79932`: Empower, four UnitPropertyModifier rows for 3000 ms on the caster:
////   210998 BaseCritChance (UnitProperty2 102) x1.0 + 0.2 and 212528 to 212530
////   DamageDealtMultiplier (141 to 143) x1.08.
//// - `Spell4Effects.effectType.14.limits`: at most dataBits05 fires in dataBits04 ms.
//// - `Spell4.spell4ConditionsIdCaster` with `cast.dead_player`: Spell4Conditions row 1 (mask 225)
////   refuses a dead caster, row 4 (mask 0) does not; 60724, 60769 and 79932 hold row 1, 63366 row 4.
//// - `opcode.0x7ff.root_parent`: a non-zero parent marks a cast no press made, with no 0x7fd.
//// - `Spell4Effects.effectType.14.lifetime`: a Proc with no durationTime and flags bit 2 lasts
////   until removed; a durationTime gives the caster's node that life.
//// - The server's choices, in the rule's doc and the design of the step (section 5): procs are
////   matched once at the end of each input, after its own work; a proc's own event comes before
////   the stealth change; each fire is under its limit, which a fire at exactly the window's end
////   leaves free; a dead holder's refused fire records none; a camp drops the procs; a death
////   leaves the passive's.
//// Skipped where the client's tables are not on the machine, but for the tests that plant the
//// holder.

import connection/intent_support
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_log
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_targets_removed
import genesis_prime/data/table/id.{
  type Spell4BaseId, type Spell4Id, Spell4BaseId, Spell4EffectsId, Spell4Id,
  UnitProperty2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/step/step.{type Now, type TimerId, LogDebug}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{
  type Plans, type ProcRow, type Spell, AliveOrDead, Always, AnySpell, AtHolder,
  BrokenByDamage, ConditionBits, Died, EnteredStealth, InWindow, KeepsStealth,
  KeptOnDamage, LeftCombat, LeftStealth, ProcRow, RemoveStealthRow, Spell,
}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/ticking
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/gate as cast_gate
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/movement/movement
import genesis_prime/unit/sight/player_address
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import map/map_support
import shared/quest/prerequisite_support
import shared/spell/crowd_control_support
import support/client_tables
import support/place_support
import support/spell_tables
import support/whole_data
import tools/owned_test
import unit/cast/cast_support as support
import unitest

// ---- the Stalker, from the client's tables ----

/// A Stalker: its three level-1 abilities (Shred, Impale, Stagger) and its innate, Nano
/// Skin: Lethal, at bag index 3.
fn stalker(in_combat in_combat: Bool) -> Caster {
  cast_state.Caster(
    ..support.caster(),
    abilities: list.map([23_148, 23_161, 23_173, 30_075], Spell4BaseId),
    in_combat:,
  )
}

fn dead(caster caster: Caster) -> Caster {
  cast_state.Caster(..caster, dead: True)
}

fn answered(
  caster caster: Caster,
  state state: State,
  effects effects: List(Effect),
  at ms: Int,
) -> #(State, List(Effect)) {
  support.answered_as(caster:, state:, effects:, at: ms, struck: [], rolls: [])
}

/// The Stalker's passive started at the time, its go answered with no unit struck.
fn joined(caster caster: Caster, at ms: Int) -> #(State, List(Effect)) {
  let #(state, effects) =
    passive_started(
      cast: cast_state.new(),
      caster:,
      plans: support.real_plans(),
      base: Spell4BaseId(29_131),
      now: support.at(ms:),
    )
  answered(caster:, state:, effects:, at: ms)
}

/// A press of the Stalker's innate, Nano Skin: Lethal, with its goes answered.
fn toggled(
  state state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  support.press_as(plans: support.real_plans(), state:, caster:, bag: 3, at: ms)
}

/// A press of the Stalker's first ability, Shred, with its goes answered.
fn shredded(
  state state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  support.press_as(plans: support.real_plans(), state:, caster:, bag: 0, at: ms)
}

// ---- the inputs, each followed by the pass that matches the procs ----

fn then_procs(
  step step: #(State, List(Effect)),
  caster caster: Caster,
  now now: Now,
) -> #(State, List(Effect)) {
  support.then_procs(step:, caster:, at: now.monotonic_ms)
}

fn passive_started(
  cast cast: State,
  caster caster: Caster,
  plans plans: Plans,
  base base: Spell4BaseId,
  now now: Now,
) -> #(State, List(Effect)) {
  support.standing_started(cast:, caster:, plans:, base:, now:)
  |> then_procs(caster:, now:)
}

fn died(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
) -> #(State, List(Effect)) {
  cast.died(cast:, caster:, now:) |> then_procs(caster:, now:)
}

fn combat_left(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
) -> #(State, List(Effect)) {
  cast.combat_left(cast:, caster:, now:) |> then_procs(caster:, now:)
}

fn blow_taken(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
  blow blow: cast_proc.BlowTaken,
) -> #(State, List(Effect)) {
  cast.blow_taken(cast:, caster:, now:, blow:) |> then_procs(caster:, now:)
}

/// The attack spell of the creature that strikes, as its blow's events carry it.
fn attack(groups groups: List(Int)) -> proc_event.EventSpell {
  proc_event.EventSpell(
    spell4_id: Spell4Id(5649),
    spell4_base_id: Spell4BaseId(4947),
    groups:,
    school: 1,
  )
}

/// A blow of creature 31 that landed with these results, by an attack spell of no group.
fn landed(
  lowered lowered: Bool,
  critical critical: Bool,
  shield_depleted shield_depleted: Bool,
) -> cast_proc.BlowTaken {
  cast_proc.BlowLanded(
    striker: 31,
    spell: attack(groups: []),
    lowered:,
    critical:,
    shield_depleted:,
  )
}

/// A blow of creature 31 that lowered the holder's health and was nothing else.
fn lowering() -> cast_proc.BlowTaken {
  landed(lowered: True, critical: False, shield_depleted: False)
}

fn persisted(
  cast cast: State,
  caster caster: Caster,
  now now: Now,
) -> #(State, List(Effect)) {
  cast.persisted(cast:, caster:, now:, place_of: fn(_) { Error(Nil) })
  |> then_procs(caster:, now:)
}

// ---- reading what a step did ----

/// The casts the effects start with a 0x7ff, and a press the effects confirm with a 0x7fd
/// (the spell `pressed` names), as (cast id, Spell4 id).
fn casts_of(
  effects effects: List(Effect),
  pressed pressed: Int,
) -> List(#(Int, Int)) {
  list.filter_map(support.writes(effects:), fn(frame) {
    case frame.message_id {
      0x07FF -> {
        let assert Ok(start) = spell_started.decode(frame.body)
          as "a 0x7ff the rule wrote decodes"
        Ok(#(start.cast_id, start.spell4_id))
      }
      0x07FD -> {
        let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
          as "a 0x7fd the rule wrote decodes"
        Ok(#(confirmed.server_cast_id, pressed))
      }
      _ -> Error(Nil)
    }
  })
}

/// What the steps wrote and decided that matters here, in order, one line each: a cast's
/// start (`start 60724`, a 0x7ff or the press's 0x7fd), its go, its end, a node taken off the
/// caster and the stealth change. A cast is named by its Spell4 id, found among the
/// effects of `earlier` steps and these.
fn trace(
  effects effects: List(Effect),
  earlier earlier: List(List(Effect)),
  pressed pressed: Int,
) -> List(String) {
  let known =
    list.flat_map([effects, ..earlier], fn(step) {
      casts_of(effects: step, pressed:)
    })
    |> dict.from_list
  let named = fn(cast_id) {
    case dict.get(known, cast_id) {
      Ok(spell4_id) -> int.to_string(spell4_id)
      Error(Nil) -> "cast " <> int.to_string(cast_id)
    }
  }
  list.flat_map(effects, fn(effect) {
    case effect {
      cast_state.Send(frame:) ->
        case frame.message_id {
          0x07FF -> {
            let assert Ok(start) = spell_started.decode(frame.body)
              as "a 0x7ff the rule wrote decodes"
            ["start " <> int.to_string(start.spell4_id)]
          }
          0x07FD -> ["start " <> named(support.pressed_id(effects: [effect]))]
          0x07F4 -> {
            let assert Ok(go) = spell_go.decode(frame.body)
              as "a 0x7f4 the rule wrote decodes"
            ["go " <> named(go.cast_id)]
          }
          0x07FE -> ["end " <> named(support.finished_cast_id(frame))]
          0x0811 -> {
            let assert Ok(removed) = spell_targets_removed.decode(frame.body)
              as "a 0x811 the rule wrote decodes"
            ["off " <> named(removed.cast_id)]
          }
          _ -> []
        }
      cast_state.StealthChanged(stealthed: True) -> ["stealth on"]
      cast_state.StealthChanged(stealthed: False) -> ["stealth off"]
      _ -> []
    }
  })
}

/// The lines of a trace from the first one equal to `line` on, or none when it never comes.
fn from(lines lines: List(String), line line: String) -> List(String) {
  list.drop_while(lines, fn(found) { found != line })
}

/// The 0x7ff of the cast of `spell4_id` that the effects write, decoded.
fn started_of(
  spell4_id spell4_id: Int,
  effects effects: List(Effect),
) -> spell_started.SpellStarted {
  support.first_started(effects:, spell4_id:)
}

/// The effect rows the goes of the effects list on the caster, unit 7, in order.
fn listed_on_the_caster(effects effects: List(Effect)) -> List(Int) {
  support.listed_on_unit(effects:, unit_id: 7)
}

fn is_strike(effect effect: Effect) -> Bool {
  case effect {
    cast_state.Strike(..) -> True
    _ -> False
  }
}

/// How many casts of the Spell4 the effects start.
fn starts_of(spell4_id spell4_id: Int, effects effects: List(Effect)) -> Int {
  list.count(trace(effects:, earlier: [], pressed: 0), fn(line) {
    line == "start " <> int.to_string(spell4_id)
  })
}

// ---- the planted holder ----

/// A spell a proc casts: no cast time, no cooldown, and a caster of any life, as 63366's
/// row 4 holds, so a holder's death does not stop it.
fn cast_of_proc(spell4_id spell4_id: Int) -> Spell {
  Spell(
    ..support.child(spell4_id:, base: spell4_id),
    caster_death: AliveOrDead,
    caster_bits: ConditionBits(mask: 0, value: 0),
    target_death: AliveOrDead,
    stealth_change: KeepsStealth,
  )
}

/// A Proc row of this id as the Stalker's passive holds its rows (until removed, no gate, every
/// phase), with the trigger, the spell it casts and its limit.
fn proc(
  id id: Int,
  trigger trigger: spell_plan.Trigger,
  casts casts: Spell,
  window_ms window_ms: Int,
  count count: Int,
) -> ProcRow {
  ProcRow(
    effect_id: Spell4EffectsId(id),
    phase_flags: -1,
    holder: spell_plan.HeldByCaster,
    trigger:,
    spell: casts,
    chance: 1.0,
    limit: InWindow(window_ms:, count:),
    filter: AnySpell,
    aim: AtHolder,
    event_gate: None,
    holder_gate: None,
    delay_ms: 0,
    row: LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
    condition: Always,
    tag: spend.always,
  )
}

/// A spell that holds these procs and nothing else.
fn holding(spell4_id spell4_id: Int, procs procs: List(ProcRow)) -> Spell {
  support.with_effects(
    spell: Spell(
      ..support.child(spell4_id:, base: spell4_id),
      stealth_change: KeepsStealth,
    ),
    kinds: list.map(procs, spell_plan.ProcEffect),
  )
}

/// A caster of the planted plans: its bag holds the planted bases 1, 2 and 3 at 8, 10 and 11.
fn planted_caster() -> Caster {
  support.caster()
}

const bag_of_base_1 = 8

const bag_of_base_2 = 10

const bag_of_base_3 = 11

/// The passive `spell`, started at the time on a fresh state and answered.
fn planted_joined(
  plans plans: Plans,
  spell spell: Spell,
  at ms: Int,
) -> #(State, List(Effect)) {
  let caster = planted_caster()
  let #(state, effects) =
    passive_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: spell.spell4_base_id,
      now: support.at(ms:),
    )
  answered(caster:, state:, effects:, at: ms)
}

fn planted_press(
  plans plans: Plans,
  state state: State,
  bag bag: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  support.press_as(plans:, state:, caster: planted_caster(), bag:, at: ms)
}

/// The spell of base 1 that holds a stealth damage does not end, as 95774 does.
fn stealthing() -> Spell {
  support.with_effects(
    spell: Spell(
      ..support.child(spell4_id: 38_913, base: 1),
      stealth_change: KeepsStealth,
    ),
    kinds: [
      spell_plan.StealthEffect(support.stealth_row(
        id: 95_774,
        breaks: KeptOnDamage,
      )),
    ],
  )
}

// ---- what the passive's go lists ----

pub fn the_stalkers_passive_lists_its_five_proc_rows_on_the_caster_and_lingers_with_no_0x7fe_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(state, effects) = joined(caster: stalker(in_combat: False), at: 1000)
  assert listed_on_the_caster(effects:)
    == [147_119, 147_132, 159_136, 202_043, 211_002]
    as "Spell4Effects.effectType.14: the go lists each Proc row of the passive on its holder, in row order, as it lists any lasting effect"
  assert support.finished_ids(support.writes(effects:)) == []
    as "a Proc with no durationTime and flags bit 2 lasts until removed (.lifetime), so the passive's node lives and its cast lingers with no 0x7fe"
  assert list.map(support.started_timers(effects:), fn(timer) { timer.1 })
    == [50]
    as "no timer ends the node: only 147125's Proxy to 60724 waits its 50 ms"
  assert cast_state.stealthed(cast: state) == False
}

// ---- entering and leaving stealth ----

pub fn entering_stealth_by_the_innate_press_casts_60724_at_the_player_after_the_0x8f5_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, started) = joined(caster:, at: 1000)
  let #(entered, effects) = toggled(state:, caster:, at: 2000)
  let lines = trace(effects:, earlier: [started], pressed: 46_073)
  assert from(lines:, line: "stealth on")
    |> list.take(4)
    == ["stealth on", "start 60724", "go 60724", "end 60724"]
    as "Spell4Effects.effectType.14.dataBits00.217_218: the toggle's Stealth row ends its go, the 0x8f5 {P, 1} is told, then Proc 147119 casts 60724 and its go and finish follow"
  let start = started_of(spell4_id: 60_724, effects:)
  assert start.caster_unit_id == 7 && start.primary_target_unit_id == 7
    as "dataBits03 1: the cast is at the holder, the player"
  assert start.root_spell4_id == 45_057 && start.parent_spell4_id == 45_057
    as "opcode.0x7ff.root_parent: a cast no press made names the holder's spell as root and parent"
  assert support.frames_of(message_id: 0x07FD, effects:)
    |> list.length
    == 1
    as "only the press is confirmed with a 0x7fd: the proc's cast has none"
  let proc_start = started_of(spell4_id: 60_724, effects:)
  assert list.filter(support.tells(effects:), fn(told) {
      told == unit_news.CastStarted(start: proc_start)
    })
    == [unit_news.CastStarted(start: proc_start)]
    as "the map is told the start of the proc's cast, once"
  let #(_, after) = shredded(state: entered, caster:, at: 2100)
  assert support.refusal_results(effects: after) == []
    as "the proc's cast starts no global cooldown (globalCooldownEnum 3, 0x14046afc0), so Shred 100 ms later is not refused 14"
}

/// The effect rows the go of the cast of `spell4_id` lists on the caster, unit 7.
fn listed_by(
  spell4_id spell4_id: Int,
  effects effects: List(Effect),
) -> List(Int) {
  support.listed_on_unit_by_cast(
    effects:,
    cast_id: started_of(spell4_id:, effects:).cast_id,
    unit_id: 7,
  )
}

fn modifier(
  property property: Int,
  mode mode: Int,
  multiplier multiplier: Float,
  flat flat: Float,
) -> unit_properties.Modifier {
  unit_properties.Change(
    property: UnitProperty2Id(property),
    mode:,
    multiplier:,
    flat:,
    per_level: 0.0,
  )
}

pub fn leaving_stealth_by_the_second_press_casts_60769_then_79932_and_empower_lasts_3_seconds_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, joined_effects) = joined(caster:, at: 1000)
  let #(state, entered) = toggled(state:, caster:, at: 2000)
  let #(state, effects) = toggled(state:, caster:, at: 3000)
  let lines =
    trace(effects:, earlier: [joined_effects, entered], pressed: 46_073)
  let before = list.take_while(lines, fn(line) { line != "stealth off" })
  assert list.contains(before, "off 38784")
    as "Spell4Effects 83832 of 38783 force-removes 38784: its node leaves the caster (0x811, which destroys a Normal cast: opcode.0x811)"
  assert from(lines:, line: "stealth off")
    |> list.take(6)
    == [
      "stealth off",
      "start 60769",
      "go 60769",
      "end 60769",
      "start 79932",
      "go 79932",
    ]
    as "the 0x8f5 {P, 0} comes after the removal, then Procs 147132 and 211002 cast 60769 and 79932 in row order; 79932's cast lingers for its 3000 ms, so it has no 0x7fe yet"
  assert list.sort(listed_by(spell4_id: 79_932, effects:), int.compare)
    == [210_998, 212_528, 212_529, 212_530]
    as "Spell4.79932: its four UnitPropertyModifier rows are listed on the caster"
  let starts =
    support.property_starts(effects:)
    |> list.map(fn(start) { start.1 })
    |> list.sort(fn(first, second) {
      int.compare(
        unit_properties.changed_property(modifier: first).value,
        unit_properties.changed_property(modifier: second).value,
      )
    })
  assert starts
    == [
      modifier(
        property: 102,
        mode: 3,
        multiplier: 1.0,
        flat: 0.20000000298023224,
      ),
      modifier(
        property: 141,
        mode: 1,
        multiplier: 1.0800000429153442,
        flat: 0.0,
      ),
      modifier(
        property: 142,
        mode: 1,
        multiplier: 1.0800000429153442,
        flat: 0.0,
      ),
      modifier(
        property: 143,
        mode: 1,
        multiplier: 1.0800000429153442,
        flat: 0.0,
      ),
    ]
    as "Spell4.79932: BaseCritChance 102 x1.0 + 0.2 (dataBits02 1065353216, dataBits03 1045220557) and DamageDealtMultiplier 141 to 143 x1.08 (dataBits02 1066024305), as 32-bit floats"
  let #(_, early) =
    support.run_timers_until(state:, effects:, from_ms: 3000, until_ms: 5999)
  assert list.all(early, fn(step) {
    support.caster_change_ends(effects: step.1) == []
  })
    as "nothing ends before the 3000 ms"
  let #(_, later) = support.run_timers(state:, effects:, from_ms: 3000)
  let ended =
    list.filter(later, fn(step) {
      support.caster_change_ends(effects: step.1) != []
    })
  assert list.unique(list.map(ended, fn(step) { step.0 })) == [6000]
    as "Spell4.79932: durationTime 3000 after the go at 3000"
  let ending = list.flat_map(ended, fn(step) { step.1 })
  assert list.map(support.caster_change_ends(effects: ending), fn(source) {
      source.effect_id.value
    })
    |> list.sort(int.compare)
    == [210_998, 212_528, 212_529, 212_530]
  let after = list.flat_map(later, fn(step) { step.1 })
  assert list.contains(
    trace(effects: after, earlier: [effects], pressed: 46_073),
    "end 79932",
  )
    as "and its cast ends with a 0x7fe"
}

pub fn leaving_stealth_by_an_attack_casts_the_procs_after_the_attacks_0x811_0x7fe_and_0x8f5_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, joined_effects) = joined(caster:, at: 1000)
  let #(state, entered) = toggled(state:, caster:, at: 2000)
  let #(_, effects) = shredded(state:, caster:, at: 3000)
  assert support.refusals(effects:) == [] as "the setup: Shred is accepted"
  let lines =
    trace(effects:, earlier: [joined_effects, entered], pressed: 38_765)
  let before = list.take_while(lines, fn(line) { line != "stealth off" })
  assert list.contains(before, "off 38784")
    as "Spell4.spellCastStealthChange.break: Shred ends the stealth after its go's effects (0x811)"
  assert list.any(before, fn(line) { string.starts_with(line, "end ") })
    as "Shred's own 0x7fe comes before the 0x8f5"
  assert from(lines:, line: "stealth off")
    |> list.take(4)
    == ["stealth off", "start 60769", "go 60769", "end 60769"]
    as "then the 0x8f5, and the procs of leaving stealth"
  assert starts_of(spell4_id: 79_932, effects:) == 1
}

pub fn leaving_stealth_by_damage_casts_the_procs_after_the_0x8f5_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, joined_effects) = joined(caster:, at: 1000)
  let #(state, entered) = toggled(state:, caster:, at: 2000)
  let #(state, struck) =
    blow_taken(
      cast: state,
      caster:,
      now: support.at(ms: 2500),
      blow: lowering(),
    )
  let #(_, effects) = answered(caster:, state:, effects: struck, at: 2500)
  assert trace(effects:, earlier: [joined_effects, entered], pressed: 0)
    == [
      "off 38784",
      "stealth off",
      "start 60769",
      "go 60769",
      "end 60769",
      "start 79932",
      "go 79932",
    ]
    as "Spell4Effects.effectType.83: dataBits02 0 of 83834 breaks the stealth on damage; the 0x811, the 0x8f5, then both procs"
}

pub fn a_cancel_that_ends_the_stealth_of_the_other_casts_fires_the_procs_for_leaving_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // A cast of value 1 that a 0x801 stops after one of its goes ends the other casts'
  // stealth as it stops (`Spell4.spellCastStealthChange.break`), so a leave-stealth event
  // can come from a cancel too.
  let two_goes =
    Spell(
      ..support.child(spell4_id: 38_779, base: 2),
      method: spell_plan.Multiphase,
      phase_delays_ms: [0, 500],
      stealth_change: spell_plan.EndsStealthAfterLastGo,
    )
  let left = cast_of_proc(spell4_id: 250_201)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(id: 1, trigger: LeftStealth, casts: left, window_ms: 500, count: 1),
    ])
  let plans = support.plans_of([stealthing(), two_goes, holder])
  let #(state, joined_effects) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, entered) =
    planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  let caster = planted_caster()
  let #(state, pressed) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 2100,
    )
  let #(state, first) = answered(caster:, state:, effects: pressed, at: 2100)
  assert starts_of(spell4_id: 250_201, effects: first) == 0
    as "the first go ends nothing: the cast ends the stealth after its last"
  let assert Ok(#(state, cancelled)) =
    support.cancelled_in(
      plans:,
      state:,
      cast_id: support.pressed_id(effects: first),
      reason: cast_result.from_value(11),
      bit: 1,
      at: 2200,
    )
  let #(_, effects) = answered(caster:, state:, effects: cancelled, at: 2200)
  let lines =
    trace(effects:, earlier: [joined_effects, entered, first], pressed: 38_779)
  assert from(lines:, line: "stealth off")
    == ["stealth off", "start 250201", "go 250201", "end 250201"]
    as "the 0x801 ends the stealth as the cast stops, and the proc for leaving it is cast after the 0x8f5"
}

// ---- the limit ----

pub fn a_proc_fires_again_only_when_its_window_has_passed_a_fire_at_exactly_its_end_is_allowed_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Stalker's own press cannot show the edge: the Stealth cooldown the toggle sets is
  // 1000 ms, above the 500 ms windows, so the holder is planted with the rows' limits.
  let entered = cast_of_proc(spell4_id: 250_201)
  let left = cast_of_proc(spell4_id: 250_202)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(
        id: 1,
        trigger: EnteredStealth,
        casts: entered,
        window_ms: 500,
        count: 1,
      ),
      proc(id: 2, trigger: LeftStealth, casts: left, window_ms: 500, count: 1),
    ])
  let plans = support.plans_of([broken_by_damage_spell(), holder])
  let caster = planted_caster()
  let damaged = fn(state, at) {
    let #(state, effects) =
      blow_taken(
        cast: state,
        caster:,
        now: support.at(ms: at),
        blow: lowering(),
      )
    answered(caster:, state:, effects:, at:)
  }
  let #(state, _) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, first) =
    planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  assert starts_of(spell4_id: 250_201, effects: first) == 1
  let #(state, first_left) = damaged(state, 2100)
  assert starts_of(spell4_id: 250_202, effects: first_left) == 1
  let #(early, early_effects) =
    planted_press(plans:, state:, bag: bag_of_base_1, at: 2499)
  assert starts_of(spell4_id: 250_201, effects: early_effects) == 0
    as "Spell4Effects.effectType.14.limits: the 217 proc fired at 2000 with dataBits04 500, so 499 ms later it is held back"
  assert cast_state.stealthed(cast: early) as "the stealth itself is entered"
  let #(_, on_time) =
    planted_press(plans:, state:, bag: bag_of_base_1, at: 2500)
  assert starts_of(spell4_id: 250_201, effects: on_time) == 1
    as "500 ms after the fire it casts again: the server's choice of the edge"
  let #(_, held_back) = damaged(early, 2599)
  assert starts_of(spell4_id: 250_202, effects: held_back) == 0
    as "the 218 proc fired at 2100: held back 499 ms later"
  let #(_, free) = damaged(early, 2600)
  assert starts_of(spell4_id: 250_202, effects: free) == 1
    as "and free 500 ms after it"
}

fn broken_by_damage_spell() -> Spell {
  support.with_effects(
    spell: Spell(
      ..support.child(spell4_id: 38_914, base: 1),
      stealth_change: KeepsStealth,
    ),
    kinds: [
      spell_plan.StealthEffect(support.stealth_row(
        id: 83_834,
        breaks: BrokenByDamage,
      )),
    ],
  )
}

pub fn two_procs_of_one_trigger_each_keep_their_own_window_test() -> Nil {
  use <- owned_test.run(60_000)
  let short = cast_of_proc(spell4_id: 250_201)
  let long = cast_of_proc(spell4_id: 250_202)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(id: 1, trigger: LeftStealth, casts: short, window_ms: 500, count: 1),
      proc(id: 2, trigger: LeftStealth, casts: long, window_ms: 1000, count: 1),
    ])
  let plans = support.plans_of([broken_by_damage_spell(), holder])
  let caster = planted_caster()
  let #(state, _) = planted_joined(plans:, spell: holder, at: 1000)
  let cycle = fn(state, at) {
    let #(state, _) = planted_press(plans:, state:, bag: bag_of_base_1, at:)
    let #(state, struck) =
      blow_taken(
        cast: state,
        caster:,
        now: support.at(ms: at + 100),
        blow: lowering(),
      )
    answered(caster:, state:, effects: struck, at: at + 100)
  }
  let #(state, first) = cycle(state, 2000)
  assert starts_of(spell4_id: 250_201, effects: first) == 1
  assert starts_of(spell4_id: 250_202, effects: first) == 1
  let #(_, second) = cycle(state, 2700)
  assert starts_of(spell4_id: 250_201, effects: second) == 1
    as "600 ms after its fire the 500 ms proc is free"
  assert starts_of(spell4_id: 250_202, effects: second) == 0
    as "and the 1000 ms proc, fired at the same time, still waits"
}

pub fn a_proc_with_a_count_above_1_fires_that_often_in_its_window_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.limits: 'Can occur $(eff=129693.data05rawInt) times every
  // $(eff=129693.data04ms)s'.
  let casts = cast_of_proc(spell4_id: 250_201)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(id: 1, trigger: LeftCombat, casts:, window_ms: 1000, count: 2),
    ])
  let plans = support.plans_of([holder])
  let caster = planted_caster()
  let #(state, _) = planted_joined(plans:, spell: holder, at: 0)
  let leaves = fn(state, at) {
    let #(state, effects) =
      combat_left(cast: state, caster:, now: support.at(ms: at))
    let #(state, effects) = answered(caster:, state:, effects:, at:)
    #(state, starts_of(spell4_id: 250_201, effects:))
  }
  let #(state, first) = leaves(state, 1000)
  let #(state, second) = leaves(state, 1100)
  let #(state, third) = leaves(state, 1200)
  let #(state, fourth) = leaves(state, 2000)
  assert [first, second, third, fourth] == [1, 1, 0, 1]
    as "two fires fit in 1000 ms, the third is refused, and once the first is 1000 ms old a fire fits again"
  let #(_, fifth) = leaves(state, 2050)
  assert fifth == 0 as "the fires at 1100 and 2000 are in the window of 2050"
}

pub fn a_fire_draws_no_roll_and_a_held_proc_changes_no_go_rolls_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  // The passive's go applies the five procs; the stealth go of 38784 is the input that
  // fires 60724.
  let #(held, started) =
    passive_started(
      cast: cast_state.new(),
      caster:,
      plans: support.real_plans(),
      base: Spell4BaseId(29_131),
      now: support.at(ms: 1000),
    )
  let assert [cast_state.Strike(passive_go)] = list.filter(started, is_strike)
  assert cast_gate.rolls_needed(
      cast: held,
      caster: support.caster().unit_id,
      cast_id: passive_go.cast_id,
      phase: passive_go.phase,
      struck: [],
    )
    == 0
    as "Spell4Effects.effectType.14.limits: every read row has chance 1.0, so the go that applies the procs needs no roll"
  let #(held, _) = answered(caster:, state: held, effects: started, at: 1000)
  let #(state, pressed) =
    support.pressed_raw_in(
      plans: support.real_plans(),
      state: held,
      caster:,
      bag_index: 3,
      target: 0,
      at: 2000,
    )
  let assert [cast_state.Strike(toggle_go)] = list.filter(pressed, is_strike)
  let #(state, going) =
    support.went(
      cast: state,
      caster:,
      now: support.at(ms: 2000),
      cast_id: toggle_go.cast_id,
      phase: toggle_go.phase,
      struck: [],
    )
  let assert [cast_state.Strike(stealth_go)] = list.filter(going, is_strike)
  assert cast_gate.rolls_needed(
      cast: state,
      caster: support.caster().unit_id,
      cast_id: stealth_go.cast_id,
      phase: stealth_go.phase,
      struck: [],
    )
    == 0
    as "the go that enters stealth and fires 60724 takes no roll either"
  let #(_, effects) = answered(caster:, state:, effects: going, at: 2000)
  assert starts_of(spell4_id: 60_724, effects:) == 1
    as "the answer carries rolls: [], and the proc still fires"
}

pub fn a_procs_cast_names_the_player_as_its_primary_target_for_every_unit_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, joined_effects) = joined(caster:, at: 1000)
  let #(entered, effects) = toggled(state:, caster:, at: 2000)
  assert started_of(spell4_id: 60_724, effects:).primary_target_unit_id == 7
    as "dataBits03 1 (Spell4Effects.effectType.14.dataBits03)"
  let #(state, dying) =
    died(cast: entered, caster: dead(caster:), now: support.at(ms: 3000))
  let #(_, after) =
    answered(caster: dead(caster:), state:, effects: dying, at: 3000)
  assert started_of(spell4_id: 63_366, effects: after).primary_target_unit_id
    == 7
    as "dataBits03 9 on 202043: the go names the player too"
  assert listed_by(spell4_id: 63_366, effects: after) == [159_134]
    as "63366's go lists 159134 on the player"
  assert joined_effects != []
}

// ---- a dead holder ----

pub fn a_lethal_blow_on_a_stealthed_stalker_casts_neither_218_proc_and_writes_a_debug_line_for_each_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, _) = joined(caster:, at: 1000)
  let #(state, _) = toggled(state:, caster:, at: 2000)
  let #(state, struck) =
    blow_taken(
      cast: state,
      caster: dead(caster:),
      now: support.at(ms: 2100),
      blow: lowering(),
    )
  let #(_, effects) =
    answered(caster: dead(caster:), state:, effects: struck, at: 2100)
  assert starts_of(spell4_id: 60_769, effects:) == 0
  assert starts_of(spell4_id: 79_932, effects:) == 0
    as "Spell4.spell4ConditionsIdCaster: row 1 (mask 225) refuses a dead caster, as the client refuses its press (cast.dead_player)"
  assert list.any(support.logs(effects:), fn(line) {
    line.0 == LogDebug
    && string.contains(line.1, "60769")
    && string.contains(line.1, "the Proc effect 147132")
  })
    as "each refused fire writes a debug line naming the spell and the row"
  assert list.any(support.logs(effects:), fn(line) {
    line.0 == LogDebug
    && string.contains(line.1, "79932")
    && string.contains(line.1, "211002")
  })
}

pub fn a_fire_a_dead_holder_was_refused_holds_back_no_later_fire_test() -> Nil {
  use <- owned_test.run(60_000)
  // The refused fire records no time, so the 500 ms window holds nothing back.
  let left = cast_of_proc(spell4_id: 250_202)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(id: 1, trigger: LeftStealth, casts: left, window_ms: 500, count: 1),
    ])
  let living = Spell(..left, caster_death: spell_plan.CannotBeDead)
  let holder =
    support.with_effects(
      spell: holder,
      kinds: list.map(
        list.map(
          spell_plan.payloads(spell: holder, as_kind: spell_plan.as_proc),
          fn(row) { ProcRow(..row, spell: living) },
        ),
        spell_plan.ProcEffect,
      ),
    )
  let plans = support.plans_of([broken_by_damage_spell(), holder])
  let caster = planted_caster()
  let #(state, _) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, _) = planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  let #(state, struck) =
    blow_taken(
      cast: state,
      caster: dead(caster:),
      now: support.at(ms: 2100),
      blow: lowering(),
    )
  let #(state, refused) =
    answered(caster: dead(caster:), state:, effects: struck, at: 2100)
  assert starts_of(spell4_id: 250_202, effects: refused) == 0
  let #(state, _) = planted_press(plans:, state:, bag: bag_of_base_1, at: 2200)
  let #(state, struck) =
    blow_taken(
      cast: state,
      caster:,
      now: support.at(ms: 2300),
      blow: lowering(),
    )
  let #(_, later) = answered(caster:, state:, effects: struck, at: 2300)
  assert starts_of(spell4_id: 250_202, effects: later) == 1
    as "200 ms after the refused fire the living caster's 218 proc fires"
}

// ---- death and combat left ----

/// The dead player's `died`, its casts' goes answered.
fn dies(
  state state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  let dead = dead(caster:)
  let #(state, effects) = died(cast: state, caster: dead, now: support.at(ms:))
  answered(caster: dead, state:, effects:, at: ms)
}

pub fn death_casts_63366_after_the_casts_it_ends_and_cuts_the_stealth_cooldown_to_250_ms_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let in_combat = stalker(in_combat: True)
  let #(state, joined_effects) = joined(caster: in_combat, at: 500)
  let #(state, entered) = toggled(state:, caster: in_combat, at: 1000)
  let #(dead_state, effects) = dies(state:, caster: in_combat, at: 3000)
  let lines =
    trace(effects:, earlier: [joined_effects, entered], pressed: 46_073)
  let before =
    list.take_while(lines, fn(line) { !string.starts_with(line, "start ") })
  assert list.contains(before, "end 38784")
    as "the stealth cast's 0x7fe at the death"
  assert from(lines:, line: "stealth off")
    == ["stealth off", "start 63366", "go 63366", "end 63366"]
    as "Spell4Effects.effectType.14.dataBits00.0_44: 202043 casts 63366 after every cast's 0x7fe and the 0x8f5; 60769 and 79932 are refused for the dead caster"
  assert listed_by(spell4_id: 63_366, effects:) == [159_134]
  // The Stealth button was pressed in combat at 1000, so its cooldown (25000 ms) runs.
  // Spell4Effects.effectType.73: 159134 sets the cooldown group 182 to 250 ms, 150 ms
  // from the press below, which the rule holds as a press within the queue window.
  let woken = stalker(in_combat: False)
  let #(_, press) =
    support.pressed_raw_in(
      plans: support.real_plans(),
      state: dead_state,
      caster: woken,
      bag_index: 3,
      target: 0,
      at: 3100,
    )
  assert support.refusal_results(effects: press) == []
    as "the cooldown left is 150 ms, inside the 500 ms window the client queues"
  let #(without, _) =
    toggled(state: cast_state.new(), caster: in_combat, at: 1000)
  let #(without, _) =
    died(
      cast: without,
      caster: dead(caster: in_combat),
      now: support.at(ms: 3000),
    )
  let #(_, control) =
    support.pressed_raw_in(
      plans: support.real_plans(),
      state: without,
      caster: woken,
      bag_index: 3,
      target: 0,
      at: 3100,
    )
  assert support.refusal_results(effects: control) == [16]
    as "the control: a player who held no passive has 22 s of cooldown left, refused 16: the Stealth button's groups 182 and 248 run too, and an ability press meets the last result (0x1403b14c0)"
}

pub fn leaving_combat_casts_63366_once_a_second_and_cuts_the_stealth_cooldown_to_250_ms_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let in_combat = stalker(in_combat: True)
  let out = stalker(in_combat: False)
  let #(state, _) = joined(caster: in_combat, at: 500)
  let #(state, _) = toggled(state:, caster: in_combat, at: 1000)
  let #(_, before) =
    support.pressed_raw_in(
      plans: support.real_plans(),
      state:,
      caster: out,
      bag_index: 3,
      target: 0,
      at: 5100,
    )
  assert support.refusal_results(effects: before) == [16]
    as "the control: in combat the Stealth button's 25000 ms cooldown stands, and its group 182 with it, whose result 16 an ability press meets (0x1403b14c0)"
  let leaves = fn(state, at) {
    let #(state, effects) =
      combat_left(cast: state, caster: out, now: support.at(ms: at))
    answered(caster: out, state:, effects:, at:)
  }
  let #(state, first) = leaves(state, 5000)
  assert trace(effects: first, earlier: [], pressed: 0)
    == ["start 63366", "go 63366", "end 63366"]
    as "Spell4Effects.effectType.14.dataBits00.0_44: 159136, kind 44, casts 63366"
  let #(_, after) =
    support.pressed_raw_in(
      plans: support.real_plans(),
      state:,
      caster: out,
      bag_index: 3,
      target: 0,
      at: 5100,
    )
  assert support.refusal_results(effects: after) == []
    as "63366 sets the Stealth cooldown to 250 ms (Spell4Effects.effectType.73): 150 ms left at 5100 is held, not refused"
  let #(state, second) = leaves(state, 5999)
  assert starts_of(spell4_id: 63_366, effects: second) == 0
    as "dataBits04 1000: 999 ms after the fire it is held back"
  let #(_, third) = leaves(state, 6000)
  assert starts_of(spell4_id: 63_366, effects: third) == 1
    as "and 1000 ms after it casts again"
}

// ---- event order and matching ----

pub fn a_death_casts_the_died_proc_before_the_proc_for_the_stealth_it_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  let died_cast = cast_of_proc(spell4_id: 250_201)
  let left_cast = cast_of_proc(spell4_id: 250_202)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(
        id: 1,
        trigger: LeftStealth,
        casts: left_cast,
        window_ms: 500,
        count: 1,
      ),
      proc(id: 2, trigger: Died, casts: died_cast, window_ms: 500, count: 1),
    ])
  let plans = support.plans_of([stealthing(), holder])
  let #(state, joined_effects) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, entered) =
    planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  let caster = dead(caster: planted_caster())
  let #(state, effects) = died(cast: state, caster:, now: support.at(ms: 3000))
  let #(_, effects) = answered(caster:, state:, effects:, at: 3000)
  let lines =
    trace(effects:, earlier: [joined_effects, entered], pressed: 38_913)
  assert list.contains(
    list.take_while(lines, fn(line) { line != "stealth off" }),
    "end 38913",
  )
    as "the casts' 0x7fe come first"
  assert from(lines:, line: "stealth off")
    == [
      "stealth off",
      "start 250201",
      "go 250201",
      "end 250201",
      "start 250202",
      "go 250202",
      "end 250202",
    ]
    as "the input's own event, the death, fires before the stealth change it caused, though the LeftStealth row comes first in the holder"
}

pub fn procs_are_matched_after_the_inputs_work_a_removed_holder_fires_nothing_an_applied_one_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  let left_cast = cast_of_proc(spell4_id: 250_202)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(
        id: 1,
        trigger: LeftStealth,
        casts: left_cast,
        window_ms: 500,
        count: 1,
      ),
    ])
  // A go that removes the holder (a type 80 row) and ends the stealth (a type 84 row).
  let removing =
    support.with_effects(
      spell: support.with_effects(
        spell: Spell(
          ..support.child(spell4_id: 38_783, base: 2),
          stealth_change: KeepsStealth,
        ),
        kinds: [
          spell_plan.RemoveEffect(spell_plan.ForceRemove(
            effect_id: Spell4EffectsId(83_832),
            phase_flags: -1,
            aim: spell_plan.AimsAtCaster,
            selector: lasting.Spell(Spell4Id(250_101)),
            count: 1,
            condition: Always,
            tag: spend.always,
          )),
        ],
      ),
      kinds: [
        spell_plan.RemoveStealthEffect(RemoveStealthRow(
          effect_id: Spell4EffectsId(83_833),
          phase_flags: -1,
          condition: Always,
          tag: spend.always,
        )),
      ],
    )
  let plans = support.plans_of([stealthing(), removing, holder])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, _) = planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  let #(state, effects) =
    planted_press(plans:, state:, bag: bag_of_base_2, at: 3000)
  assert list.contains(
    trace(effects:, earlier: [], pressed: 38_783),
    "stealth off",
  )
    as "the setup: the stealth ended in that input"
  assert starts_of(spell4_id: 250_202, effects:) == 0
    as "the proc was removed by the same input's go, so it is not held when the input is matched"
  assert cast_state.stealthed(cast: state) == False
  // A go that applies a holder and enters stealth in one input.
  let applier =
    support.with_effects(
      spell: support.with_effects(
        spell: Spell(
          ..support.child(spell4_id: 38_915, base: 3),
          stealth_change: KeepsStealth,
        ),
        kinds: [
          spell_plan.StealthEffect(support.stealth_row(
            id: 95_775,
            breaks: KeptOnDamage,
          )),
        ],
      ),
      kinds: [
        spell_plan.ProcEffect(proc(
          id: 5,
          trigger: EnteredStealth,
          casts: cast_of_proc(spell4_id: 250_203),
          window_ms: 500,
          count: 1,
        )),
      ],
    )
  let plans = support.plans_of([applier])
  let #(_, entering) =
    planted_press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  assert from(
      lines: trace(effects: entering, earlier: [], pressed: 38_915),
      line: "stealth on",
    )
    == ["stealth on", "start 250203", "go 250203", "end 250203"]
    as "the proc the go applied is held when the input is matched, so its 217 fires"
}

pub fn a_procs_own_cast_ending_stealth_ends_it_but_fires_no_218_proc_test() -> Nil {
  use <- owned_test.run(10_000)
  let leaving = cast_of_proc(spell4_id: 250_202)
  let ending =
    support.with_effects(spell: cast_of_proc(spell4_id: 250_201), kinds: [
      spell_plan.RemoveStealthEffect(RemoveStealthRow(
        effect_id: Spell4EffectsId(250_901),
        phase_flags: -1,
        condition: Always,
        tag: spend.always,
      )),
    ])
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(
        id: 1,
        trigger: EnteredStealth,
        casts: ending,
        window_ms: 500,
        count: 1,
      ),
      proc(
        id: 2,
        trigger: LeftStealth,
        casts: leaving,
        window_ms: 500,
        count: 1,
      ),
    ])
  let plans = support.plans_of([stealthing(), holder])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 1000)
  let #(_, effects) =
    planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  let lines = trace(effects:, earlier: [], pressed: 38_913)
  assert from(lines:, line: "stealth on")
    == [
      "stealth on",
      "start 250201",
      "go 250201",
      "off 38913",
      "end 250201",
      "stealth off",
    ]
    as "the 217 proc's cast ends the stealth and the 0x8f5 follows, but the stealth it ended is no event: the 218 proc does not fire (a guess, `Spell4Effects.effectType.14.chaining`)"
}

// ---- death keeps the passive's procs, a camp drops them ----

pub fn death_keeps_the_passives_procs_so_the_next_stealth_entry_after_the_wake_fires_60724_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, _) = joined(caster:, at: 1000)
  let #(state, dying) = dies(state:, caster:, at: 2000)
  assert starts_of(spell4_id: 63_366, effects: dying) == 1
    as "the passive's Died proc fires in the death itself"
  let #(_, entering) = toggled(state:, caster:, at: 3000)
  assert starts_of(spell4_id: 60_724, effects: entering) == 1
    as "Class 5's passive has propertyFlags 0x100: the death leaves its nodes, procs among them, and the 217 proc fires after the wake"
}

pub fn a_camp_drops_the_procs_fires_nothing_and_the_next_passive_holds_them_with_no_history_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = stalker(in_combat: False)
  let #(state, _) = joined(caster:, at: 1000)
  let #(state, _) = toggled(state:, caster:, at: 2000)
  let #(state, left) = cast_tick.left(cast: state)
  assert support.writes(effects: left) == []
    as "a camp writes nothing, and leaving stealth is no event"
  assert list.filter(left, is_strike) == []
  let #(state, started) =
    passive_started(
      cast: state,
      caster:,
      plans: support.real_plans(),
      base: Spell4BaseId(29_131),
      now: support.at(ms: 2100),
    )
  let #(state, _) = answered(caster:, state:, effects: started, at: 2100)
  let #(_, entering) = toggled(state:, caster:, at: 3100)
  assert starts_of(spell4_id: 60_724, effects: entering) == 1
    as "the next join's passive holds the procs again, and the 217 proc fires"
}

// ---- a proc's life ----

fn pressable(
  spell4_id spell4_id: Int,
  base base: Int,
  procs procs: List(ProcRow),
) -> Spell {
  Spell(..holding(spell4_id:, procs:), spell4_base_id: Spell4BaseId(base))
}

pub fn a_proc_lasts_as_long_as_its_node_a_timed_one_ends_with_it_and_a_removal_drops_it_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.lifetime: a durationTime gives the caster's node that life.
  let timed =
    ProcRow(
      ..proc(
        id: 1,
        trigger: LeftCombat,
        casts: cast_of_proc(spell4_id: 250_201),
        window_ms: 500,
        count: 1,
      ),
      row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 3000)),
    )
  let holder = pressable(spell4_id: 250_101, base: 1, procs: [timed])
  let removing =
    support.with_effects(
      spell: Spell(
        ..support.child(spell4_id: 38_783, base: 2),
        stealth_change: KeepsStealth,
      ),
      kinds: [
        spell_plan.RemoveEffect(spell_plan.ForceRemove(
          effect_id: Spell4EffectsId(83_832),
          phase_flags: -1,
          aim: spell_plan.AimsAtCaster,
          selector: lasting.Spell(Spell4Id(250_101)),
          count: 1,
          condition: Always,
          tag: spend.always,
        )),
      ],
    )
  let plans = support.plans_of([holder, removing])
  let caster = planted_caster()
  let #(state, pressed) =
    planted_press(plans:, state: cast_state.new(), bag: bag_of_base_1, at: 0)
  let leaves = fn(state, at) {
    let #(state, effects) =
      combat_left(cast: state, caster:, now: support.at(ms: at))
    let #(state, effects) = answered(caster:, state:, effects:, at:)
    #(state, starts_of(spell4_id: 250_201, effects:))
  }
  let #(_, inside) = leaves(state, 2999)
  assert inside == 1 as "1 ms before the node's end the proc is held"
  let #(ended, timers) =
    support.run_timers(state:, effects: pressed, from_ms: 0)
  assert list.any(timers, fn(step) {
    step.0 == 3000
    && list.contains(
      trace(effects: step.1, earlier: [pressed], pressed: 250_101),
      "end 250101",
    )
  })
    as "the node ends at 3000 ms: the cast, with no other node, ends with its 0x7fe (cast.target_node_end)"
  let #(_, after) = leaves(ended, 3001)
  assert after == 0 as "after the node's end it is gone"
  let #(removed, _) = planted_press(plans:, state:, bag: bag_of_base_2, at: 500)
  let #(_, dropped) = leaves(removed, 600)
  assert dropped == 0 as "a type 80 removal of its holder drops it at once"
}

pub fn a_camp_ends_a_procs_fire_history_with_the_proc_test() -> Nil {
  use <- owned_test.run(60_000)
  let entered = cast_of_proc(spell4_id: 250_201)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(
        id: 1,
        trigger: EnteredStealth,
        casts: entered,
        window_ms: 500,
        count: 1,
      ),
    ])
  let plans = support.plans_of([stealthing(), holder])
  let caster = planted_caster()
  let #(state, _) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, first) =
    planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  assert starts_of(spell4_id: 250_201, effects: first) == 1
  let #(state, _) = cast_tick.left(cast: state)
  let #(state, started) =
    passive_started(
      cast: state,
      caster:,
      plans:,
      base: holder.spell4_base_id,
      now: support.at(ms: 2100),
    )
  let #(state, _) = answered(caster:, state:, effects: started, at: 2100)
  let #(_, again) = planted_press(plans:, state:, bag: bag_of_base_1, at: 2200)
  assert starts_of(spell4_id: 250_201, effects: again) == 1
    as "Spell4Effects.effectType.14.limits: the fire 200 ms ago left with the camp, so the 217 proc fires at once"
}

pub fn a_stealth_ended_by_a_failing_persistence_fires_the_procs_for_leaving_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Prerequisite 903 (type 28, comparison 1) holds while the caster is in combat; the
  // stealth cast holds it as its caster persistence, so it ends when combat does
  // (`Spell4.prerequisiteIdCasterPersistence`, the cast rule's `persisted`).
  let left = cast_of_proc(spell4_id: 250_202)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(id: 1, trigger: LeftStealth, casts: left, window_ms: 500, count: 1),
    ])
  let bound =
    Spell(
      ..stealthing(),
      caster_persistence: Some(
        prerequisite_support.single(id: 903, condition: #(28, 1, 0, 0)),
      ),
    )
  let plans = support.plans_of([bound, holder])
  let in_combat = cast_state.Caster(..planted_caster(), in_combat: True)
  let out = cast_state.Caster(..planted_caster(), in_combat: False)
  let #(state, joined_effects) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, pressed) =
    support.pressed_in(
      plans:,
      state:,
      caster: in_combat,
      bag_index: bag_of_base_1,
      target: 0,
      at: 2000,
    )
  assert cast_state.stealthed(cast: state)
  let #(state, effects) =
    persisted(cast: state, caster: out, now: support.at(ms: 3000))
  let #(_, effects) = answered(caster: out, state:, effects:, at: 3000)
  let lines =
    trace(effects:, earlier: [joined_effects, pressed], pressed: 38_913)
  assert from(lines:, line: "stealth off")
    == ["stealth off", "start 250202", "go 250202", "end 250202"]
    as "the persistence end drops the stealth source, and the input that did it fires the 218 proc after its 0x8f5"
}

pub fn a_died_proc_of_a_cast_that_is_not_a_standing_cast_is_not_held_and_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  // A death ends every cast but the standing casts before the procs are matched, so the
  // Died proc of any other holder could never fire.
  let died_cast = cast_of_proc(spell4_id: 250_201)
  let holder =
    pressable(spell4_id: 250_101, base: 1, procs: [
      proc(id: 1, trigger: Died, casts: died_cast, window_ms: 500, count: 1),
    ])
  let plans = support.plans_of([holder])
  let caster = planted_caster()
  let #(state, pressed) =
    planted_press(plans:, state: cast_state.new(), bag: bag_of_base_1, at: 1000)
  assert list.any(support.logs(effects: pressed), fn(line) {
    line.0 == LogDebug && string.contains(line.1, "not a standing cast")
  })
    as "the go says the proc is not held"
  let #(state, dying) =
    died(cast: state, caster: dead(caster:), now: support.at(ms: 2000))
  let #(_, effects) =
    answered(caster: dead(caster:), state:, effects: dying, at: 2000)
  assert starts_of(spell4_id: 250_201, effects:) == 0
}

// ---- the events of the holder's own casts ----

/// The spell of Spell4 250301 that lands the hits: base 2 (bag index 10), no cast time, of
/// this school (`Spell4Base.school`).
const hitter_spell4 = 250_301

fn hitter(school school: Int) -> Spell {
  Spell(..support.child(spell4_id: hitter_spell4, base: 2), school:)
}

/// A proc of this trigger that casts the planted spell `casts` at `aim`, with a limit no
/// test reaches, so what a test shows is the event.
fn firing(
  id id: Int,
  trigger trigger: spell_plan.Trigger,
  casts casts: Int,
  aim aim: spell_plan.ProcAim,
) -> ProcRow {
  ProcRow(
    ..proc(
      id:,
      trigger:,
      casts: cast_of_proc(spell4_id: casts),
      window_ms: 500,
      count: 1,
    ),
    limit: spell_plan.ForLife(count: 1000),
    aim:,
  )
}

/// A hit on the creature in its first life with these blows.
fn creature_hit(
  unit_id unit_id: Int,
  descriptions descriptions: List(hit.Description),
) -> cast_state.Struck {
  cast_state.Hit(
    unit_id:,
    unit: support.first_life,
    descriptions:,
    controls: [],
    armor_removed: 0,
    ticking: [],
  )
}

/// A hit on the creature in its first life with one plain blow: the damage a go's row lands
/// on it. A hit with no blow (a spell that only selects the unit) raises no event.
fn plain_hit(unit_id unit_id: Int) -> cast_state.Struck {
  creature_hit(unit_id:, descriptions: [
    blow(result: combat_result.Hit, killed: 0),
  ])
}

/// A blow of this combat result that killed its unit when `killed` is 1.
fn blow(
  result result: combat_result.CombatResult,
  killed killed: Int,
) -> hit.Description {
  typed_blow_killing(result:, killed:, damage_type: damage_type.Tech)
}

/// A blow of this combat result and damage type that killed nobody.
fn typed_blow(
  result result: combat_result.CombatResult,
  damage_type damage_type: damage_type.DamageType,
) -> hit.Description {
  typed_blow_killing(result:, killed: 0, damage_type:)
}

fn typed_blow_killing(
  result result: combat_result.CombatResult,
  killed killed: Int,
  damage_type damage_type: damage_type.DamageType,
) -> hit.Description {
  hit.Description(
    spell4_effects_id: 1,
    delay_ms: 0,
    damage: support.landed_damage(
      amount: 8,
      killed:,
      combat_result: result,
      damage_type:,
    ),
  )
}

/// The units the casts of this Spell4 are aimed at, one for each 0x7ff that starts one.
fn starts_at(
  spell4_id spell4_id: Int,
  effects effects: List(Effect),
) -> List(Int) {
  list.filter_map(support.started_in(effects:), fn(start) {
    case start.spell4_id == spell4_id {
      True -> Ok(start.primary_target_unit_id)
      False -> Error(Nil)
    }
  })
}

/// The time of each cast of the Spell4 that the steps start.
fn started_when(
  spell4_id spell4_id: Int,
  steps steps: List(#(Int, List(Effect))),
) -> List(Int) {
  list.flat_map(steps, fn(step) {
    list.map(starts_at(spell4_id:, effects: step.1), fn(_) { step.0 })
  })
}

/// What a go of the Spell4 strikes, and nothing else does.
fn only(
  spell4_id spell4_id: Int,
  struck struck: List(cast_state.Struck),
) -> fn(cast_state.GoAsked) -> List(cast_state.Struck) {
  fn(asked: cast_state.GoAsked) {
    case asked.spell4_id == Spell4Id(spell4_id) {
      True -> struck
      False -> []
    }
  }
}

/// A press of the bag index whose go strikes `struck`, every other go striking none.
fn striking(
  plans plans: Plans,
  state state: State,
  bag bag: Int,
  by spell4_id: Int,
  struck struck: List(cast_state.Struck),
  at ms: Int,
) -> #(State, List(Effect)) {
  striking_each(
    plans:,
    state:,
    bag:,
    struck_of: only(spell4_id:, struck:),
    at: ms,
  )
}

/// A press of the bag index whose gos, the cast's and those of the casts it starts, strike
/// what `struck_of` says of each.
fn striking_each(
  plans plans: Plans,
  state state: State,
  bag bag: Int,
  struck_of struck_of: fn(cast_state.GoAsked) -> List(cast_state.Struck),
  at ms: Int,
) -> #(State, List(Effect)) {
  let caster = planted_caster()
  let #(state, effects) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag,
      target: 0,
      at: ms,
    )
  support.answered_each(
    caster:,
    state:,
    effects:,
    at: ms,
    struck_of:,
    rolls: [],
    poses: dict.new(),
  )
}

/// A press of the hitter whose go strikes `struck`.
fn hit_with(
  plans plans: Plans,
  state state: State,
  struck struck: List(cast_state.Struck),
  at ms: Int,
) -> #(State, List(Effect)) {
  striking(
    plans:,
    state:,
    bag: bag_of_base_2,
    by: hitter_spell4,
    struck:,
    at: ms,
  )
}

/// The plans of a holder of these procs and a hitter of this school, and the holder's
/// state once its passive is started at 500.
fn holder_and_hitter(
  procs procs: List(ProcRow),
  school school: Int,
) -> #(Plans, State) {
  holder_and_spells(procs:, spells: [hitter(school:)])
}

pub fn a_kind_12_proc_fires_its_spell_on_every_hit_the_holder_lands_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.client_evaluation: the client reads no Proc row, so the
  // fire is an ordinary cast: a 0x7ff of a non-zero parent and its go, and no 0x7fd.
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        proc(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: cast_of_proc(spell4_id: 250_201),
          window_ms: 500,
          count: 1,
        ),
      ],
      school: 2,
    )
  let #(state, first) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  let lines = trace(effects: first, earlier: [], pressed: hitter_spell4)
  assert list.filter(lines, fn(line) {
      line == "start 250201" || line == "go 250201"
    })
    == ["start 250201", "go 250201"]
    as "the proc's spell starts, then goes"
  assert !list.contains(
    list.take_while(lines, fn(line) { line != "go 250301" }),
    "start 250201",
  )
    as "the fire comes after the go that hit"
  assert list.count(support.written_ids(effects: first), fn(id) { id == 0x07FD })
    == 1
    as "only the press is confirmed with a 0x7fd"
  let start = started_of(spell4_id: 250_201, effects: first)
  assert start.parent_spell4_id == 250_101 && start.root_spell4_id == 250_101
    as "opcode.0x7ff.root_parent: a cast no press made names the holder's spell as root and parent"
  let #(_, second) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 2000)
  assert starts_of(spell4_id: 250_201, effects: second) == 1
    as "1000 ms after the first fire the 500 ms window is free: every hit fires"
}

pub fn a_deflected_or_immune_unit_raises_no_hit_test() -> Nil {
  use <- owned_test.run(60_000)
  // A guess: no client code reads a Proc row, so the server takes a deflected unit and a
  // guarded one as no landed hit.
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let struck = [
    cast_state.Deflected(unit_id: 31),
    cast_state.Immune(
      unit_id: 32,
      unit: support.first_life,
      controls: [],
      armor_removed: 0,
      ticking: [],
    ),
    plain_hit(unit_id: 33),
  ]
  let #(_, effects) = hit_with(plans:, state:, struck:, at: 1000)
  assert starts_at(spell4_id: 250_201, effects:) == [33]
    as "only the creature the strike hit raises a hit"
}

pub fn a_hit_by_a_school_1_spell_raises_a_melee_hit_and_one_by_a_school_2_spell_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  // A guess (Spell4Effects.effectType.14.dataBits00.13_school): kind 13 is a hit by a
  // spell of Spell4Base.school 1, Melee (Spell.CodeEnumSchool).
  let procs = [
    firing(
      id: 1,
      trigger: spell_plan.LandsHit,
      casts: 250_201,
      aim: spell_plan.AtHolder,
    ),
    firing(
      id: 2,
      trigger: spell_plan.LandsMeleeHit,
      casts: 250_202,
      aim: spell_plan.AtHolder,
    ),
  ]
  let hit_by = fn(school) {
    let #(plans, state) = holder_and_hitter(procs:, school:)
    let #(_, effects) =
      hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
    #(
      starts_of(spell4_id: 250_201, effects:),
      starts_of(spell4_id: 250_202, effects:),
    )
  }
  assert hit_by(1) == #(1, 1)
    as "school 1 raises both the hit and the melee hit"
  assert hit_by(2) == #(1, 0) as "school 2 raises the hit alone"
}

pub fn a_go_hitting_two_creatures_raises_one_hit_each_in_selection_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let #(_, effects) =
    hit_with(
      plans:,
      state:,
      struck: [plain_hit(unit_id: 32), plain_hit(unit_id: 31)],
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects:) == [32, 31]
    as "one fire for each creature, in the order the strike round lists them"
}

pub fn each_damage_description_raises_a_hit_and_a_hit_with_none_raises_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let #(_, effects) =
    hit_with(
      plans:,
      state:,
      struck: [
        creature_hit(unit_id: 31, descriptions: [
          blow(result: combat_result.Hit, killed: 0),
          blow(result: combat_result.Hit, killed: 0),
        ]),
        creature_hit(unit_id: 32, descriptions: []),
      ],
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects:) == [31, 31]
    as "a go with two damage rows on creature 31 raises two hits, and creature 32, which the go only selects (no description, as Crush's first spell does), raises none"
}

pub fn a_critical_description_raises_a_critical_and_a_hit_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsCritical,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        ),
        firing(
          id: 2,
          trigger: spell_plan.LandsHit,
          casts: 250_202,
          aim: spell_plan.AtHolder,
        ),
      ],
      school: 2,
    )
  let hit_with_blow = fn(result) {
    let #(_, effects) =
      hit_with(
        plans:,
        state:,
        struck: [
          creature_hit(unit_id: 31, descriptions: [blow(result:, killed: 0)]),
        ],
        at: 1000,
      )
    #(
      starts_of(spell4_id: 250_201, effects:),
      starts_of(spell4_id: 250_202, effects:),
    )
  }
  assert hit_with_blow(combat_result.Critical) == #(1, 1)
    as "a blow whose combat result is a critical raises both"
  assert hit_with_blow(combat_result.Hit) == #(0, 1)
    as "a plain hit raises the hit alone"
}

pub fn a_killing_description_raises_a_kill_at_the_killed_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.Kills,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let #(_, effects) =
    hit_with(
      plans:,
      state:,
      struck: [
        creature_hit(unit_id: 31, descriptions: [
          blow(result: combat_result.Hit, killed: 0),
        ]),
        creature_hit(unit_id: 32, descriptions: [
          blow(result: combat_result.Hit, killed: 1),
        ]),
      ],
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects:) == [32]
    as "the description of killed 1 is the kill, and it is at the creature it killed"
}

// ---- ticks ----

/// Paralytic Surge's damage row ticking every 2000 ms for 6000 ms: three ticks, 2000,
/// 4000 and 6000 ms after the go.
fn periodic() -> List(spell_area.TickingDamage) {
  [
    spell_area.TickingDamage(
      damage: spell_area.DamageEffect(
        effect_id: Spell4EffectsId(96_125),
        damage_type: 3,
        delay_ms: 0,
        phase_flags: -1,
        aim: spell_plan.AimsAtArea,
        formula: damage.Formula(multiplier: 1.0, base: 0.0, parameters: [
          damage.Parameter(kind: 10, value: 8.14),
        ]),
        threat_multiplier: 1.0,
        condition: Always,
        tag: spend.always,
      ),
      schedule: ticking.Schedule(
        delay_ms: 0,
        tick_ms: 2000,
        duration_ms: 6000,
        count: ticking.Ticks(3),
      ),
    ),
  ]
}

/// The strike round of a tick: it lands 8 Magic damage of this combat result, and kills the
/// creature when `killed` is 1.
fn landed_tick(
  asked asked: cast_state.TickAsked,
  result result: combat_result.CombatResult,
  killed killed: Int,
) -> cast_state.Struck {
  support.hit_with(
    unit_id: asked.unit_id,
    unit: cast_state.HitCreature(life: asked.life),
    descriptions: [
      hit.Description(
        ..typed_blow_killing(result:, killed:, damage_type: damage_type.Magic),
        spell4_effects_id: asked.effect_id.value,
      ),
    ],
    controls: [],
    ticking: [],
  )
}

/// How the steps of a test are answered, as the connection answers them: the units each go
/// strikes, what each tick lands at the time it is due (its combat result and whether it
/// kills), the units a periodic Proxy's area holds at each tick, the goes of the spells in
/// `open` left asked (their round stays open), and the spells in `fired` (Spell4 ids), whose
/// every go and tick must leave nothing pending before the held procs are matched.
type Chain {
  Chain(
    struck_of: fn(cast_state.GoAsked) -> List(cast_state.Struck),
    tick_of: fn(Int) -> #(combat_result.CombatResult, Int),
    found_by: fn(cast_state.ProxyTickAsked) -> List(Int),
    open: List(Int),
    fired: List(Int),
  )
}

/// A chain whose goes strike as `struck_of` says, whose ticks land a plain blow that kills
/// nobody, and that finds no unit, leaves no go open and names no fired spell.
fn chain_of(
  struck_of struck_of: fn(cast_state.GoAsked) -> List(cast_state.Struck),
) -> Chain {
  Chain(
    struck_of:,
    tick_of: fn(_) { #(combat_result.Hit, 0) },
    found_by: fn(_) { [] },
    open: [],
    fired: [],
  )
}

/// The input of a cast of a spell the chain names as fired added no pending event.
fn assert_quiet(
  state state: State,
  spell4_id spell4_id: Spell4Id,
  chain chain: Chain,
) -> Nil {
  use <- bool.guard(
    when: !list.contains(chain.fired, spell4_id.value),
    return: Nil,
  )
  assert !cast_proc.has_pending(cast: state)
    as "an input of a fired cast adds no pending event"
}

/// A step answered: each go struck as the chain says, each tick strike landed as it says and
/// each periodic Proxy's ask answered with the units it finds, in the place of the ask, the
/// procs matched after each input and what they start answered the same way.
fn chained(
  caster caster: Caster,
  state state: State,
  effects effects: List(Effect),
  at ms: Int,
  chain chain: Chain,
) -> #(State, List(Effect)) {
  let now = support.at(ms:)
  let settle = fn(step: #(State, List(Effect)), spell4_id) {
    assert_quiet(state: step.0, spell4_id:, chain:)
    let #(state, round) = support.then_procs(step:, caster:, at: ms)
    chained(caster:, state:, effects: round, at: ms, chain:)
  }
  list.fold(effects, #(state, []), fn(so_far, effect) {
    let #(state, done) = so_far
    let #(state, more) = case effect {
      cast_state.Strike(asked:) ->
        case list.contains(chain.open, asked.spell4_id.value) {
          True -> #(state, [effect])
          False ->
            settle(
              support.went_of_spell(
                cast: state,
                caster:,
                now:,
                cast_id: asked.cast_id,
                phase: asked.phase,
                spell: Error(Nil),
                struck: chain.struck_of(asked),
                fired: asked.fired,
              ),
              asked.spell4_id,
            )
        }
      cast_state.TickStrike(asked:) -> {
        let #(result, killed) = chain.tick_of(ms)
        settle(
          cast.ticked(
            cast: state,
            caster:,
            now:,
            asked:,
            struck: Some(landed_tick(asked:, result:, killed:)),
          ),
          asked.spell4_id,
        )
      }
      cast_state.FindProxyTickUnits(asked:) ->
        settle(
          cast.proxy_tick_units_found(
            cast: state,
            caster:,
            now:,
            asked:,
            units: chain.found_by(asked),
            poses: dict.new(),
            indexes: dict.new(),
            first_units: dict.new(),
          ),
          asked.spell4_id,
        )
      _ -> #(state, [effect])
    }
    #(state, list.append(done, more))
  })
}

/// The steps of the timers a step started, each fired when it is due until `until` ms and
/// answered as `chained` does: the first step's effects at `ms`, then each timer's time and
/// effects, and the state at the end.
fn chain_loop(
  caster caster: Caster,
  state state: State,
  first first: List(Effect),
  at ms: Int,
  chain chain: Chain,
  until until: Int,
) -> #(State, List(#(Int, List(Effect)))) {
  let #(state, fired) =
    chain_drained(
      caster:,
      state:,
      pending: support.due_of(effects: first, now_ms: ms),
      chain:,
      until:,
    )
  #(state, [#(ms, first), ..fired])
}

/// The steps of the timers due until `until` ms, earliest first, each answered as `chained`
/// does, and the state at the end.
fn chain_drained(
  caster caster: Caster,
  state state: State,
  pending pending: List(#(Int, TimerId)),
  chain chain: Chain,
  until until: Int,
) -> #(State, List(#(Int, List(Effect)))) {
  let #(_, state, fired, _) =
    support.fire_pending(
      context: Nil,
      state:,
      pending:,
      until_ms: until,
      step: fn(_, state, due, timer) {
        let #(state, raw) =
          support.fired_raw_as(caster:, state:, timer:, at: due)
        let #(state, effects) =
          chained(caster:, state:, effects: raw, at: due, chain:)
        support.Step(context: Nil, state:, effects:, record: #(due, effects))
      },
    )
  #(state, fired)
}

pub fn a_periodic_tick_raises_a_hit_and_a_kill_by_a_tick_raises_a_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  // A guess for the hit: no source says a periodic damage tick is a hit for a Proc. The
  // go lands a hit with no blow of its own and ticks at 3000, 5000 and 7000; the last tick
  // kills.
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
        firing(
          id: 2,
          trigger: spell_plan.Kills,
          casts: 250_202,
          aim: spell_plan.AtOtherUnit,
        ),
        firing(
          id: 3,
          trigger: spell_plan.LandsMagicDamage,
          casts: 250_203,
          aim: spell_plan.AtOtherUnit,
        ),
        firing(
          id: 4,
          trigger: spell_plan.LandsTechDamage,
          casts: 250_204,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let caster = planted_caster()
  let struck = [dotted()]
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 1000,
    )
  let chain =
    Chain(
      ..chain_of(struck_of: only(spell4_id: hitter_spell4, struck:)),
      tick_of: fn(ms) {
        case ms == 7000 {
          True -> #(combat_result.Hit, 1)
          False -> #(combat_result.Hit, 0)
        }
      },
    )
  let #(state, first) = chained(caster:, state:, effects: raw, at: 1000, chain:)
  let #(_, steps) =
    chain_loop(caster:, state:, first:, at: 1000, chain:, until: 9000)
  assert started_when(spell4_id: 250_201, steps:) == [1000, 3000, 5000, 7000]
    as "the go's hit and each of the three ticks that landed"
  assert started_when(spell4_id: 250_202, steps:) == [7000]
    as "the kill is the last tick's"
  // A guess (Spell4Effects.effectType.14.dataBits00.229_230_231): a landed tick raises the
  // event of the damage type it dealt as a hit does. The ticks deal Magic and the go's own
  // blow Tech, so each event comes from the description it is raised by.
  assert started_when(spell4_id: 250_203, steps:) == [3000, 5000, 7000]
    as "each of the three ticks that landed Magic damage raises the Magic event, and the go's Tech blow does not"
  assert started_when(spell4_id: 250_204, steps:) == [1000]
    as "the go's Tech blow raises the Tech event, and no Magic tick does"
}

// ---- the damage type of a hit, and the landing of a spell ----

/// The triggers the go of a school 2 spell raises for a hit on creature 31 with these
/// descriptions, in order (`cast_proc.hit_events`).
fn hit_triggers_of(
  school school: Int,
  descriptions descriptions: List(hit.Description),
) -> List(spell_plan.Trigger) {
  cast_proc.hit_events(spell: hitter(school:), struck: [
    creature_hit(unit_id: 31, descriptions:),
  ])
  |> list.map(fn(event) { event.trigger })
}

pub fn a_hit_raises_the_event_of_its_damage_type_after_its_hit_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Effects.effectType.14.dataBits00.229_230_231: kinds 229, 230 and 231 are the
  // holder landing Physical, Tech or Magic damage, raised with the hit of the description
  // that dealt it. A heal, a fall and the other damage types deal none of the three.
  let typed = fn(damage_type) {
    typed_blow(result: combat_result.Hit, damage_type:)
  }
  let rows = [
    #(
      "a Physical description raises the hit and the Physical event",
      2,
      [typed(damage_type.Physical)],
      [spell_plan.LandsHit, spell_plan.LandsPhysicalDamage],
    ),
    #(
      "a Tech description raises the hit and the Tech event",
      2,
      [typed(damage_type.Tech)],
      [spell_plan.LandsHit, spell_plan.LandsTechDamage],
    ),
    #(
      "a Magic description raises the hit and the Magic event",
      2,
      [typed(damage_type.Magic)],
      [spell_plan.LandsHit, spell_plan.LandsMagicDamage],
    ),
    #(
      "a school 1 spell raises its melee hit between the hit and the type's event",
      1,
      [typed(damage_type.Physical)],
      [
        spell_plan.LandsHit,
        spell_plan.LandsMeleeHit,
        spell_plan.LandsPhysicalDamage,
      ],
    ),
    #(
      "a Physical and a Tech description on one creature raise their pairs in description order",
      2,
      [typed(damage_type.Physical), typed(damage_type.Tech)],
      [
        spell_plan.LandsHit,
        spell_plan.LandsPhysicalDamage,
        spell_plan.LandsHit,
        spell_plan.LandsTechDamage,
      ],
    ),
    #(
      "a critical Physical description raises the type's event after the critical's",
      2,
      [
        typed_blow(
          result: combat_result.Critical,
          damage_type: damage_type.Physical,
        ),
      ],
      [
        spell_plan.LandsHit,
        spell_plan.LandsCritical,
        spell_plan.LandsFinisherCritical,
        spell_plan.LandsPhysicalDamage,
      ],
    ),
    #(
      "a Heal description raises a hit and no type event",
      2,
      [typed(damage_type.Heal)],
      [spell_plan.LandsHit],
    ),
    #(
      "a HealShields description raises a hit and no type event",
      2,
      [typed(damage_type.HealShields)],
      [spell_plan.LandsHit],
    ),
    #(
      "a Fall description raises a hit and no type event",
      2,
      [typed(damage_type.Fall)],
      [spell_plan.LandsHit],
    ),
    #(
      "a Suffocate description raises a hit and no type event",
      2,
      [typed(damage_type.Suffocate)],
      [spell_plan.LandsHit],
    ),
    #(
      "a damage type the schema does not name raises a hit and no type event",
      2,
      [typed(damage_type.Other(9))],
      [spell_plan.LandsHit],
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, school, descriptions, expected) = row
    assert hit_triggers_of(school:, descriptions:) == expected as why
  })
}

pub fn a_damage_type_proc_on_the_all_attacks_group_fires_only_for_its_type_test() -> Nil {
  use <- owned_test.run(10_000)
  // Engineer Inlaid (Spell4 43211) holds row 98744 (kind 229, casts 43212) and row 220783
  // (kind 230, casts 83528), both on group 333, the all-attacks group, at the holder
  // (dataBits03 9): the group does not separate physical from tech, so the kind does. The
  // texts say 'Dealing direct physical or technology damage grants an Empower based on
  // damage type' (400442) and the fired spells change property 141 and 142, the Physical
  // and Tech damage dealt multipliers (`Spell4Effects.effectType.14.dataBits00.229_230_231`).
  let on_the_group = fn(row: ProcRow) {
    ProcRow(..row, filter: spell_plan.InGroup(group_id: 333))
  }
  let procs = [
    on_the_group(firing(
      id: 98_744,
      trigger: spell_plan.LandsPhysicalDamage,
      casts: 43_212,
      aim: spell_plan.AtHolder,
    )),
    on_the_group(firing(
      id: 220_783,
      trigger: spell_plan.LandsTechDamage,
      casts: 83_528,
      aim: spell_plan.AtHolder,
    )),
  ]
  let hit_by = fn(damage_type) {
    let #(plans, state) =
      holder_and_hit_by(
        procs:,
        hitter: Spell(..hitter(school: 2), groups: [333]),
      )
    let #(_, effects) =
      hit_with(
        plans:,
        state:,
        struck: [
          creature_hit(unit_id: 31, descriptions: [
            typed_blow(result: combat_result.Hit, damage_type:),
          ]),
        ],
        at: 1000,
      )
    #(
      starts_of(spell4_id: 43_212, effects:),
      starts_of(spell4_id: 83_528, effects:),
    )
  }
  assert hit_by(damage_type.Physical) == #(1, 0)
    as "a Physical hit fires the Physical Empower alone"
  assert hit_by(damage_type.Tech) == #(0, 1)
    as "a Tech hit fires the Tech Empower alone"
  assert hit_by(damage_type.Magic) == #(0, 0) as "a Magic hit fires neither"
}

/// The planted holder of these procs and a hitter spell, with the holder's state once its
/// passive is started at 500.
fn holder_and_hit_by(
  procs procs: List(ProcRow),
  hitter hitter: Spell,
) -> #(Plans, State) {
  let holder = holding(spell4_id: 250_101, procs:)
  let plans = support.plans_of([holder, hitter])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  #(plans, state)
}

/// What a go of `spell` that strikes these units raises as landings of its spell: the
/// trigger and the unit of each event, in order (`cast_proc.landed_events`).
fn landings_of(
  struck struck: List(cast_state.Struck),
) -> List(#(spell_plan.Trigger, option.Option(Int))) {
  cast_proc.landed_events(spell: hitter(school: 2), struck:)
  |> list.map(fn(event) { #(event.trigger, event.other_unit) })
}

/// A hit on a unit that is no creature, with no damage.
fn player_hit(
  unit_id unit_id: Int,
  unit unit: cast_state.HitUnit,
) -> cast_state.Struck {
  support.hit_with(unit_id:, unit:, descriptions: [], controls: [], ticking: [])
}

pub fn a_go_raises_a_landing_for_each_creature_or_player_it_hits_and_one_with_no_unit_for_a_go_that_hits_neither_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Effects.effectType.14.dataBits00.27: the holder's spell landing. A guess for each
  // row (the record's gap): one landing for each creature or player the go hit, and one with
  // no unit for a go that hit neither, so a spell of the caster alone lands as well
  // ('Medic - Add 1 Power Core' 42568 has one VitalModifier row on the caster).
  let ally = player_hit(unit_id: 41, unit: cast_state.HitOtherPlayer(heals: []))
  let caster_alone =
    player_hit(unit_id: 40, unit: cast_state.HitCaster(heals: []))
  let landing = fn(unit) { #(spell_plan.LandsSpell, unit) }
  let immune = fn(unit) {
    cast_state.Immune(
      unit_id: 32,
      unit:,
      controls: [],
      armor_removed: 0,
      ticking: [],
    )
  }
  let rows = [
    #(
      "a creature the go only selects (no description) lands the spell",
      [creature_hit(unit_id: 31, descriptions: [])],
      [landing(Some(31))],
    ),
    #(
      "two creatures land it once each, in selection order",
      [plain_hit(unit_id: 32), creature_hit(unit_id: 31, descriptions: [])],
      [landing(Some(32)), landing(Some(31))],
    ),
    #(
      "a go that strikes nobody (a spell of the caster alone) lands it with no unit",
      [],
      [landing(None)],
    ),
    #("a go that lists only the caster lands it with no unit", [caster_alone], [
      landing(None),
    ]),
    #(
      "a go that heals an ally and the caster lands it once, naming the ally",
      [ally, caster_alone],
      [landing(Some(41))],
    ),
    #(
      "a player a creature's attack struck lands it with no unit",
      [player_hit(unit_id: 42, unit: cast_state.HitPlayer)],
      [landing(None)],
    ),
    #(
      "a deflected creature lands nothing",
      [cast_state.Deflected(unit_id: 31)],
      [],
    ),
    #(
      "a deflected creature and the caster lands nothing: the go hit a unit",
      [cast_state.Deflected(unit_id: 31), caster_alone],
      [],
    ),
    #("an immune creature lands nothing", [immune(support.first_life)], []),
    #(
      "an immune other player lands nothing",
      [immune(cast_state.HitOtherPlayer(heals: []))],
      [],
    ),
    #(
      "an immune caster lands it with no unit",
      [immune(cast_state.HitCaster(heals: []))],
      [landing(None)],
    ),
    #(
      "an immune player a creature's attack struck lands it with no unit",
      [immune(cast_state.HitPlayer)],
      [landing(None)],
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, struck, expected) = row
    assert landings_of(struck:) == expected as why
  })
}

pub fn a_casts_role_decides_whether_its_go_raises_a_landing_test() -> Nil {
  use <- owned_test.run(10_000)
  // A guess for each role (the Design of the step): a press and a stage land a spell, a
  // child does (the filter groups hold Proxy children), a standing spell no press made does
  // not, and an activation or a shortcut is named by no text of kind 27.
  let ability = support.child(spell4_id: 250_301, base: 2)
  let rows = [
    #(
      "a base cast raises a landing",
      cast_state.Base(ability:, bag_spell: Spell4Id(250_301)),
      True,
    ),
    #("a stage raises a landing", cast_state.Stage(ability:, index: 1), True),
    #(
      "a child (a Proxy's, a tick's, the server's) raises a landing",
      cast_state.Child(
        counted_with: cast_state.WithNothing,
        from: None,
        named_player: None,
        named_creature: None,
        fired: False,
      ),
      True,
    ),
    #(
      "the cast a proc fire starts raises one by its role; its muting is `fired`'s",
      cast_state.Child(
        counted_with: cast_state.WithNothing,
        from: None,
        named_player: None,
        named_creature: None,
        fired: True,
      ),
      True,
    ),
    #("a standing spell raises none", cast_state.Passive(from: None), False),
    #(
      "an activation raises none",
      cast_state.Activation(
        activating: cast_state.Activating(
          spawn_id: SpawnId(1),
          unit_id: 31,
          creature_id: 1,
          checklist_index: 0,
          alive_at_press: True,
          by_item: False,
          effects: [],
          despawns: [],
          bind_point_id: None,
        ),
        interaction: cast_state.NoInteraction,
      ),
      False,
    ),
    #(
      "a shortcut raises none",
      cast_state.Shortcut(
        interaction: cast_state.NoInteraction,
        aimed: None,
        from: cast_state.QuestButton,
      ),
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, role, expected) = row
    assert cast_proc.role_lands_spell(role:) == expected as why
  })
  // The table above, through the whole rule: the holder's passive (a standing spell) goes
  // at the join and raises no landing; a press of the hitter, a base cast whose go strikes
  // nobody, raises one with no unit and fires the proc at the holder.
  let holder =
    holding(spell4_id: 250_101, procs: [
      firing(
        id: 1,
        trigger: spell_plan.LandsSpell,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let plans = support.plans_of([holder, hitter(school: 2)])
  let #(state, joined) = planted_joined(plans:, spell: holder, at: 500)
  assert starts_of(spell4_id: 250_201, effects: joined) == 0
    as "the passive's own go raises no landing"
  let #(_, pressed) = hit_with(plans:, state:, struck: [], at: 1000)
  assert starts_of(spell4_id: 250_201, effects: pressed) == 1
    as "a press whose go strikes nobody raises one landing with no unit"
  // A go answered after the client ended its cast (0x801) has no role to read: its hit
  // stands, and its spell lands nothing.
  let caster = planted_caster()
  let #(state, asked) = pressed_then_cancelled(plans:, state:, at: 2000)
  let #(_, late) =
    support.then_procs(
      step: support.went_of_spell(
        cast: state,
        caster:,
        now: support.at(ms: 2200),
        cast_id: asked.cast_id,
        phase: asked.phase,
        spell: Ok(hitter(school: 2)),
        struck: [],
        fired: False,
      ),
      caster:,
      at: 2200,
    )
  assert starts_of(spell4_id: 250_201, effects: late) == 0
    as "a go answered after the cast ended raises no landing"
}

/// How many casts of the spell 250_201 a press of the hitter starts when the holder's passive
/// holds `row` (a kind 27 row that casts 250_201 at the holder) and every go, the fired
/// spell's and a child's included, strikes the creature 31.
fn fires_of_a_row_on_a_press_of(row row: ProcRow, hitter hitter: Spell) -> Int {
  let holder = holding(spell4_id: 250_101, procs: [row])
  let plans = support.plans_of([holder, hitter])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let #(_, effects) =
    striking_each(
      plans:,
      state:,
      bag: bag_of_base_2,
      struck_of: fn(_) { [plain_hit(unit_id: 31)] },
      at: 1000,
    )
  starts_of(spell4_id: 250_201, effects:)
}

pub fn a_proc_fires_own_cast_raises_no_landing_so_a_landing_row_does_not_chain_but_a_proxy_child_still_lands_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Effects.effectType.14.dataBits00.27: a guess for each row (the record's gap): the
  // cast a Proc row starts raises no landing of the holder's spell (it is fired,
  // `Spell4Effects.effectType.14.chaining`), so a row whose own spell passes its filter does
  // not fire itself again. Row 40779 (Spell4 25342, no filter, life 60) fires 'Item - Knockdown
  // Proxy' 25072 at the other unit, whose go strikes that unit; row 222009 (Hypercharge 58946,
  // group 496, 10 in 50 ms) fires 83918, which is in group 496 itself (Spell4GroupList 1512).
  // A Proxy's child of a press still lands: row 122737 (Psi Charge, group of its child 51964)
  // needs the child's landing, and one of the cast a fire starts does not.
  let unfiltered =
    ProcRow(
      ..firing(
        id: 40_779,
        trigger: spell_plan.LandsSpell,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
      limit: spell_plan.ForLife(count: 60),
    )
  let hypercharge =
    ProcRow(
      ..unfiltered,
      effect_id: Spell4EffectsId(222_009),
      spell: Spell(..unfiltered.spell, groups: [692, 496]),
      limit: InWindow(window_ms: 50, count: 10),
      filter: spell_plan.InGroup(group_id: 496),
    )
  let in_496 = Spell(..hitter(school: 2), groups: [496])
  let child_in_333 = Spell(..cast_of_proc(spell4_id: 250_401), groups: [333])
  let to_child =
    spell_plan.Proxy(
      ability: None,
      period: None,
      effect_id: Spell4EffectsId(90_002),
      delay_ms: 0,
      phase_flags: -1,
      condition: Always,
      tag: spend.always,
      target: spell_plan.OnPrimaryTarget,
      spell: child_in_333,
      gains: [],
    )
  let with_child =
    spell_plan.with_proxies(spell: hitter(school: 2), proxies: [to_child])
  let rows = [
    #(
      "a row with no filter and life 60 fires once for the press, not once for each landing",
      unfiltered,
      hitter(school: 2),
      1,
    ),
    #(
      "Hypercharge's row, whose fired spell is in its own group 496, fires once for a press of group 496",
      hypercharge,
      in_496,
      1,
    ),
    #(
      "a press outside the group lands nothing the row passes, and the fire's own cast adds none",
      hypercharge,
      hitter(school: 2),
      0,
    ),
    #(
      "a Proxy's child in the row's group lands, and fires it once",
      ProcRow(..unfiltered, filter: spell_plan.InGroup(group_id: 333)),
      with_child,
      1,
    ),
    #(
      "a Proxy child of the fire's cast in the row's group raises no landing: the row fires once, not twice",
      ProcRow(
        ..unfiltered,
        filter: spell_plan.InGroup(group_id: 333),
        spell: spell_plan.with_proxies(spell: unfiltered.spell, proxies: [
          to_child,
        ]),
      ),
      Spell(..hitter(school: 2), groups: [333]),
      1,
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, proc_row, press, expected) = row
    assert fires_of_a_row_on_a_press_of(row: proc_row, hitter: press)
      == expected
      as why
  })
}

// ---- the landing kinds, held through the tiers of the client's abilities ----

/// The client's plans of every ability, later levels' included, with the abilities of these
/// Spell4Base ids held at the tier given (`spell_tables.plans_held`), as a player who bought the
/// tier casts them.
fn plans_with_tiers(held held: List(#(Int, Int))) -> Plans {
  spell_tables.plans_held(tables: client_tables.shared(), held:)
}

/// A caster whose bag holds the abilities of these Spell4Base ids, in this order from bag
/// index 0.
fn bag_of(bases bases: List(Int)) -> Caster {
  cast_state.Caster(
    ..support.caster(),
    abilities: list.map(bases, Spell4BaseId),
  )
}

/// A press of the bag index at `ms` whose gos strike what `struck_of` says, played out until
/// `until_ms`: every timer it starts fires on the driven clock. The state and every effect
/// of the press and of each timer, in order.
fn played(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  bag bag: Int,
  at ms: Int,
  until until_ms: Int,
  struck_of struck_of: fn(cast_state.GoAsked) -> List(cast_state.Struck),
) -> #(State, List(Effect)) {
  let #(state, pressed) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag,
      target: 0,
      at: ms,
    )
  let #(state, first) =
    support.answered_each(
      caster:,
      state:,
      effects: pressed,
      at: ms,
      struck_of:,
      rolls: [],
      poses: dict.new(),
    )
  let #(state, fired) =
    support.run_timers_finding_striking(
      caster:,
      state:,
      effects: first,
      from_ms: ms,
      until_ms:,
      units: dict.new(),
      found_by: fn(_) { [] },
      struck_by: fn(_, asked) { struck_of(asked) },
    )
  #(state, list.append(first, list.flat_map(fired, fn(step) { step.effects })))
}

/// The groups of a Spell4 in the client's tables (`Spell4.spell4GroupListId`).
fn groups_of(spell4_id spell4_id: Int) -> List(Int) {
  let assert Ok(facts) =
    spell_plan.facts_of_spell4(
      tables: client_tables.shared(),
      spell4_id: Spell4Id(spell4_id),
    )
    as "the tables hold the spell"
  facts.groups
}

/// The go of this Spell4 hits one creature for each damage type given, each with one
/// description of its type; every other go strikes nobody.
fn dealing(
  spell4_id spell4_id: Int,
  damage_types damage_types: List(damage_type.DamageType),
) -> fn(cast_state.GoAsked) -> List(cast_state.Struck) {
  only(
    spell4_id:,
    struck: list.index_map(damage_types, fn(damage_type, index) {
      creature_hit(unit_id: 31 + index, descriptions: [
        typed_blow(result: combat_result.Hit, damage_type:),
      ])
    }),
  )
}

const engineer_shock_pulse = 26_775

/// Thresher (Spell4 52133) starts its damage spell 52230 through a Proxy.
const engineer_thresher = 34_347

const thresher_damage = 52_230

const engineer_particle_ejector = 20_628

const particle_ejector = 34_658

const engineer_pulse_blast = 26_468

/// Pulse Blast (Spell4 42276) holds a Proxy to 37302 and no damage row of its own; the
/// Physical damage is 37302's.
const pulse_blast_damage = 37_302

pub fn a_thresher_hit_fires_the_229_cdr_and_a_particle_ejector_hit_the_230_cdr_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.guard(client_tables.present())
  // Spell4Effects.effectType.14.dataBits00.229_230_231: Shock Pulse's tiers 5 to 9 start
  // 69487, which holds row 228626 (kind 229, group 491, Thresher's damage spells, every
  // damage effect Physical; fires 70466 within 500 ms) and row 174297 (kind 230, group 492,
  // Particle Ejector's, every damage effect Tech; fires 70465 within 450 ms). Both
  // CDRs hold a ModifySpellCooldown of Shock Pulse's base. The proc is held by casting tier 5
  // (Spell4 55770, Proxy 228637 casts 69487); tier 7 differs (Proxy 228639 has targetFlags 4)
  // and tier 9's Thresher child raises no hit.
  let plans = plans_with_tiers(held: [#(engineer_shock_pulse, 5)])
  let caster =
    bag_of(bases: [
      engineer_shock_pulse,
      engineer_thresher,
      engineer_particle_ejector,
      engineer_pulse_blast,
    ])
  assert list.contains(groups_of(spell4_id: thresher_damage), 491)
    as "Thresher's damage spell is in group 491"
  assert list.contains(groups_of(spell4_id: particle_ejector), 492)
    as "Particle Ejector's spell is in group 492"
  assert !list.contains(groups_of(spell4_id: pulse_blast_damage), 491)
    && !list.contains(groups_of(spell4_id: pulse_blast_damage), 492)
    as "Pulse Blast's damage spell is in neither group"
  let #(held, _) =
    played(
      plans:,
      state: cast_state.new(),
      caster:,
      bag: 0,
      at: 0,
      until: 2000,
      struck_of: fn(_) { [] },
    )
  assert dict.size(held.procs) == 2
    as "casting Shock Pulse tier 5 holds the two proc rows of 69487"
  let fires = fn(state, bag, spell4_id, damage_types, at) {
    let #(state, effects) =
      played(
        plans:,
        state:,
        caster:,
        bag:,
        at:,
        until: at + 500,
        struck_of: dealing(spell4_id:, damage_types:),
      )
    #(
      state,
      #(
        starts_of(spell4_id: 70_466, effects:),
        starts_of(spell4_id: 70_465, effects:),
      ),
    )
  }
  let #(after_thresher, started) =
    fires(held, 1, thresher_damage, [damage_type.Physical], 3000)
  assert started == #(1, 0)
    as "a Thresher hit lands Physical damage: 70466 is cast and 70465 is not"
  let #(_, started) = fires(held, 2, particle_ejector, [damage_type.Tech], 3000)
  assert started == #(0, 1)
    as "a Particle Ejector hit lands Tech damage: 70465 is cast and 70466 is not"
  let #(_, started) =
    fires(held, 3, pulse_blast_damage, [damage_type.Physical], 3000)
  assert started == #(0, 0)
    as "a Physical hit of a spell outside group 491 fires neither"
  let #(_, started) =
    fires(
      held,
      1,
      thresher_damage,
      [damage_type.Physical, damage_type.Physical],
      3000,
    )
  assert started == #(1, 0)
    as "two Physical hits of one go fire 70466 once: the second is inside its 500 ms window"
  let #(_, started) =
    fires(held, 2, particle_ejector, [damage_type.Tech, damage_type.Tech], 3000)
  assert started == #(0, 1)
    as "two Tech hits of one go fire 70465 once: the second is inside its 450 ms window"
  let #(_, started) =
    fires(after_thresher, 1, thresher_damage, [damage_type.Physical], 5000)
  assert started == #(1, 0)
    as "a Thresher hit 2000 ms after the first fire is past the window and fires again"
}

const medic_barrier = 53_946

const medic_crisis_wave = 25_579

pub fn a_landing_proc_on_group_747_fires_when_crisis_wave_lands_with_or_without_an_ally_and_ends_its_buff_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.guard(client_tables.present())
  // Spell4Effects.effectType.14.dataBits00.27: Medic Barrier tier 5 (Spell4 78101, Proxy
  // 228582) casts 87437, which holds the buff 228563 (a Crisis Wave in group 747 is free for
  // 5 000 ms) and row 228564 (kind 27, group 747, at the holder: dataBits03 18, no bit 4),
  // which casts 87439, whose type 80 row 228569 removes 87437. Crisis Wave (group 747,
  // tiers 1 and 9) heals the caster and the allies in its wave.
  let plans = plans_with_tiers(held: [#(medic_barrier, 5)])
  // Barrier's cost 100 is of Focus (innateCostType1 15), which a Medic holds.
  let caster =
    cast_state.Caster(
      ..bag_of(bases: [medic_barrier, medic_crisis_wave]),
      resources: support.holding_focus(class_id: 4, focus: 1000.0),
    )
  let wave = support.ability_in(plans:, base: medic_crisis_wave)
  assert list.contains(wave.groups, 747) as "Crisis Wave is in group 747"
  let outsider = support.ability_in(plans:, base: medic_barrier)
  assert !list.contains(outsider.groups, 747)
    as "Barrier's own spell is outside group 747"
  let held =
    played(
      plans:,
      state: cast_state.new(),
      caster:,
      bag: 0,
      at: 0,
      until: 500,
      struck_of: fn(_) { [] },
    )
  assert dict.size(held.0.procs) == 1
    as "casting Barrier tier 5 holds the row 228564 of 87437"
  let ally =
    cast_state.Hit(
      unit_id: 41,
      unit: cast_state.HitOtherPlayer(heals: []),
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    )
  let caster_alone =
    cast_state.Hit(
      unit_id: 7,
      unit: cast_state.HitCaster(heals: []),
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    )
  let waves = fn(state, struck, at) {
    played(
      plans:,
      state:,
      caster:,
      bag: 1,
      at:,
      until: at + 1250,
      struck_of: only(spell4_id: wave.spell4_id.value, struck:),
    )
  }
  let free_casts = fn(effects) { starts_at(spell4_id: 87_439, effects:) }
  let #(after_alone, alone) = waves(held.0, [caster_alone], 2000)
  assert free_casts(alone) == [7]
    as "a Crisis Wave that lands on the caster alone casts 87439 once, at the holder"
  let #(_, again) = waves(after_alone, [caster_alone], 6000)
  assert free_casts(again) == []
    as "87439 removed 87437 and its proc, so a second Crisis Wave fires nothing"
  let #(_, with_ally) = waves(held.0, [ally, caster_alone], 2000)
  assert free_casts(with_ally) == [7]
    as "a Crisis Wave that heals an ally and the caster lands once, naming the ally, and casts 87439 once at the holder"
  let #(_, healing_ally_only) = waves(held.0, [ally], 2000)
  assert free_casts(healing_ally_only) == [7]
    as "a Crisis Wave that heals an ally alone lands as well"
  let #(_, outside) =
    played(
      plans:,
      state: held.0,
      caster:,
      bag: 0,
      at: 2000,
      until: 2000,
      struck_of: fn(_) { [] },
    )
  assert free_casts(outside) == [] as "a spell outside group 747 fires nothing"
}

const esper_telekinetic_strike = 19_102

pub fn psi_charge_fires_51966_once_at_the_landing_of_the_third_stacks_own_go_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.guard(client_tables.present())
  // Spell4Effects.effectType.14.dataBits00.27: Telekinetic Strike tier 9 (Spell4 52358, cast
  // time 1250 ms) starts 51963 and 51964 through Proxies 139694 and 139695, each child going
  // in its own go. 51963 holds Psi Charge's row 122737 (kind 27, no filter, 8 000 ms, once in
  // its life) behind the holder gate 22150, which passes at exactly 3 stacks of 51964
  // (`Prerequisite.prerequisiteTypeId.60`, text 469340); 51963 is in stack group 1037 (cap 1),
  // so each press holds a new row with no fires, and 51964 in group 1036 (cap 3). The row fires
  // 51966, whose type 80 rows 122747 and 122748 (delay 75 ms) end 51963 and 51964.
  let plans = plans_with_tiers(held: [#(esper_telekinetic_strike, 9)])
  let caster =
    cast_state.Caster(
      ..bag_of(bases: [esper_telekinetic_strike]),
      resources: support.holding_focus(class_id: 3, focus: 1000.0),
    )
  let press = fn(state, at) {
    played(
      plans:,
      state:,
      caster:,
      bag: 0,
      at:,
      until: at + 1250,
      struck_of: fn(_) { [] },
    )
  }
  let #(first, first_press) = press(cast_state.new(), 0)
  let #(second, second_press) = press(first, 2000)
  let #(_, third_press) = press(second, 4000)
  assert starts_of(spell4_id: 51_966, effects: first_press) == 0
    as "the first press leaves 1 stack of 51964: the gate fails"
  assert starts_of(spell4_id: 51_966, effects: second_press) == 0
    as "the second press leaves 2 stacks: the gate fails"
  assert starts_of(spell4_id: 51_966, effects: third_press) == 1
    as "the third press fires 51966 once, at the landing of 51964's own go, after the third stack is held"
}

// ---- heals ----

fn health_formula() -> damage.Formula {
  damage.Formula(multiplier: 1.0, base: 0.0, parameters: [
    damage.Parameter(kind: 13, value: 0.3281),
    damage.Parameter(kind: 10, value: 17.51),
    damage.Parameter(kind: 0, value: 0.0),
    damage.Parameter(kind: 0, value: 0.0),
  ])
}

fn heal(id id: Int, delay_ms delay_ms: Int) -> spell_plan.Heal {
  spell_plan.Heal(
    effect_id: Spell4EffectsId(id),
    vital: effect_kind.Health,
    phase_flags: -1,
    aim: spell_plan.AimsAtCaster,
    condition: Always,
    tag: spend.always,
    formula: health_formula(),
    delay_ms:,
  )
}

fn ticking_heal(id id: Int) -> spell_plan.Heal {
  spell_plan.TickingHeal(
    effect_id: Spell4EffectsId(id),
    vital: effect_kind.Health,
    phase_flags: -1,
    aim: spell_plan.AimsAtCaster,
    condition: Always,
    tag: spend.always,
    formula: health_formula(),
    schedule: ticking.Schedule(
      delay_ms: 0,
      tick_ms: 2000,
      duration_ms: 6000,
      count: ticking.Ticks(3),
    ),
  )
}

/// The caster of level 5 and 400 Support Rating with this much of its 736 health.
fn healer(health health: Int) -> Caster {
  support.healing_caster(health:)
}

/// The steps of a press at 1000 ms of a spell of these heal rows, by a holder of these
/// procs, every timer fired to its end.
fn healed_steps(
  health health: Int,
  rows rows: List(spell_plan.Heal),
  procs procs: List(ProcRow),
) -> List(#(Int, List(Effect))) {
  healed_steps_rolling(caster: healer(health:), rows:, procs:, heal_rolls: [])
}

/// The same for this caster, whose go takes these critical rolls for its heal rows.
fn healed_steps_rolling(
  caster caster: Caster,
  rows rows: List(spell_plan.Heal),
  procs procs: List(ProcRow),
  heal_rolls heal_rolls: List(Float),
) -> List(#(Int, List(Effect))) {
  let holder = holding(spell4_id: 250_101, procs:)
  let healing =
    support.with_effects(
      spell: support.child(spell4_id: 250_303, base: 3),
      kinds: list.map(rows, spell_plan.HealEffect),
    )
  let plans = support.plans_of([holder, healing])
  let #(state, started) =
    passive_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: holder.spell4_base_id,
      now: support.at(ms: 500),
    )
  let #(state, _) = answered(caster:, state:, effects: started, at: 500)
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_3,
      target: 0,
      at: 1000,
    )
  let #(state, effects) =
    support.answered_finding(
      caster:,
      state:,
      effects: raw,
      at: 1000,
      struck_of: fn(_) { [] },
      rolls: [],
      poses: dict.new(),
      units: dict.new(),
      heal_rolls:,
      found_by: None,
    )
  let #(_, later) =
    support.run_timers_each(
      caster:,
      state:,
      effects:,
      from_ms: 1000,
      struck_of: fn(_) { [] },
    )
  [#(1000, effects), ..later]
}

pub fn a_heal_at_the_go_on_a_timer_and_at_a_tick_each_raise_a_heal_at_the_holder_test() -> Nil {
  use <- owned_test.run(60_000)
  let steps =
    healed_steps(
      health: 500,
      rows: [
        heal(id: 1, delay_ms: 0),
        heal(id: 2, delay_ms: 500),
        ticking_heal(id: 3),
      ],
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsHeal,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        ),
      ],
    )
  assert started_when(spell4_id: 250_201, steps:)
    == [1000, 1500, 3000, 5000, 7000]
    as "the heal of the go, the one 500 ms on, and the three ticks of the third"
  assert list.all(
    list.flat_map(steps, fn(step) {
      starts_at(spell4_id: 250_201, effects: step.1)
    }),
    fn(unit) { unit == 7 },
  )
    as "each fire is at the holder, who is the unit healed"
}

pub fn a_heal_that_moves_nothing_still_raises_a_heal_test() -> Nil {
  use <- owned_test.run(60_000)
  // A guess: the caster is at full health, so the heal changes nothing, and the Proc
  // still sees a heal landed (the client reads no Proc row to say otherwise).
  let steps =
    healed_steps(health: 736, rows: [heal(id: 1, delay_ms: 0)], procs: [
      firing(
        id: 1,
        trigger: spell_plan.LandsHeal,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  assert started_when(spell4_id: 250_201, steps:) == [1000]
}

pub fn a_critical_heal_raises_a_critical_heal_and_a_received_critical_heal_at_the_holder_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00 147 and 148 (texts 364217 and 547393) name the
  // holder landing and receiving a critical heal. That a critical heal is also a heal of
  // the plain kinds is a guess: it is a heal, and the texts say nothing against it.
  let procs = [
    firing(
      id: 1,
      trigger: spell_plan.LandsCriticalHeal,
      casts: 250_201,
      aim: spell_plan.AtHolder,
    ),
    firing(
      id: 2,
      trigger: spell_plan.ReceivesCriticalHeal,
      casts: 250_202,
      aim: spell_plan.AtHolder,
    ),
    firing(
      id: 3,
      trigger: spell_plan.LandsHeal,
      casts: 250_203,
      aim: spell_plan.AtHolder,
    ),
    firing(
      id: 4,
      trigger: spell_plan.ReceivesHeal,
      casts: 250_204,
      aim: spell_plan.AtHolder,
    ),
  ]
  let crit_caster =
    cast_state.Caster(
      ..healer(health: 500),
      critical: rating.Critical(chance: 0.25, severity: 1.5),
    )
  let started_by = fn(heal_rolls) {
    let steps =
      healed_steps_rolling(
        caster: crit_caster,
        rows: [heal(id: 1, delay_ms: 0), heal(id: 2, delay_ms: 500)],
        procs:,
        heal_rolls:,
      )
    list.map([250_201, 250_202, 250_203, 250_204], fn(spell4_id) {
      started_when(spell4_id:, steps:)
    })
  }
  assert started_by([0.01, 0.9]) == [[1000], [1000], [1000, 1500], [1000, 1500]]
    as "the go's first heal rolled a critical: the critical kinds fire once, at its landing; the plain heal kinds fire for both heals"
  assert started_by([0.9, 0.01]) == [[1500], [1500], [1000, 1500], [1000, 1500]]
    as "the critical one is the heal 500 ms on: the critical kinds fire when it lands"
  assert started_by([0.9, 0.9]) == [[], [], [1000, 1500], [1000, 1500]]
    as "no heal rolled a critical: only the plain kinds fire"
  assert started_by([]) == [[], [], [1000, 1500], [1000, 1500]]
    as "a go that took no roll heals plain"
}

// ---- where a fire is aimed, and the creature's gate ----

pub fn a_bit_4_hit_proc_casts_at_the_struck_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // Row 208200 has dataBits03 4 (Spell4Effects.effectType.14.dataBits03): its damage is
  // cast at the creature the hit struck; a row without bit 4 casts at the holder.
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
        firing(
          id: 2,
          trigger: spell_plan.LandsHit,
          casts: 250_202,
          aim: spell_plan.AtHolder,
        ),
      ],
      school: 2,
    )
  let #(_, effects) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  assert starts_at(spell4_id: 250_201, effects:) == [31]
  assert starts_at(spell4_id: 250_202, effects:) == [7]
}

pub fn the_208200_gate_passes_only_while_the_holders_79220_holds_a_node_on_the_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Prerequisite 37038 (`Prerequisite.prerequisiteTypeId.50`): type 50, comparison 1, value
  // 79220: the creature is under the holder's cast of Spell4 79220.
  let assert [stalker_damage] =
    spell_plan.payloads(
      spell: support.real_spell(spell4_id: 79_229),
      as_kind: spell_plan.as_proc,
    )
    as "79229 holds the one Proc row 208200"
  let holder = holding(spell4_id: 250_101, procs: [stalker_damage])
  let marking =
    support.with_effects(
      spell: support.child(spell4_id: 79_220, base: 3),
      kinds: [
        spell_plan.LastingEffect(spell_plan.Lasting(
          effect_id: Spell4EffectsId(250_901),
          phase_flags: -1,
          aim: spell_plan.AimsAtArea,
          row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 8000)),
          condition: Always,
          tag: spend.always,
        )),
      ],
    )
  let striker = Spell(..hitter(school: 2), groups: [463])
  let plans = support.plans_of([holder, marking, striker])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let #(state, bare) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  assert starts_at(spell4_id: 79_221, effects: bare) == []
    as "no 79220 holds a node on the creature: the gate fails"
  let #(state, marked) =
    striking(
      plans:,
      state:,
      bag: bag_of_base_3,
      by: 79_220,
      struck: [plain_hit(unit_id: 31)],
      at: 2000,
    )
  assert starts_at(spell4_id: 79_221, effects: marked) == []
    as "79220 is not in group 463, so its own hit fires nothing"
  assert list.map(cast_state.holds_on(cast: state, unit_id: 31), fn(hold) {
      hold.spell4_id.value
    })
    == [79_220]
    as "79220's go gave its node to the creature it struck"
  let #(state, held) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 3000)
  assert starts_at(spell4_id: 79_221, effects: held) == [31]
    as "while 79220's node is on the creature the proc casts 79221 at it"
  let #(state, other) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 32)], at: 4000)
  assert starts_at(spell4_id: 79_221, effects: other) == []
    as "a creature 79220 does not hold fails"
  let #(state, _) = support.run_timers(state:, effects: marked, from_ms: 2000)
  let #(_, after) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 12_000)
  assert starts_at(spell4_id: 79_221, effects: after) == []
    as "once the node has ended (8000 ms) the gate fails again"
}

// ---- delayed fires ----

pub fn a_proc_with_delay_1000_casts_1_second_after_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let delayed =
    ProcRow(
      ..firing(
        id: 1,
        trigger: spell_plan.LandsHit,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
      delay_ms: 1000,
    )
  let #(plans, state) = holder_and_hitter(procs: [delayed], school: 2)
  let #(state, effects) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  assert starts_of(spell4_id: 250_201, effects:) == 0
    as "nothing starts at the event"
  assert list.count(support.started_timers(effects:), fn(started) {
      started.1 == 1000
    })
    == 1
    as "one timer of 1000 ms is armed"
  let #(_, later) = support.run_timers(state:, effects:, from_ms: 1000)
  assert list.map(later, fn(step) {
      #(step.0, starts_of(spell4_id: 250_201, effects: step.1))
    })
    == [#(2000, 1)]
    as "the cast starts once, 1000 ms after the event"
}

pub fn a_delayed_fire_counts_against_the_limit_at_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let delayed =
    ProcRow(
      ..proc(
        id: 1,
        trigger: spell_plan.LandsHit,
        casts: cast_of_proc(spell4_id: 250_201),
        window_ms: 3000,
        count: 1,
      ),
      delay_ms: 1000,
    )
  let #(plans, state) = holder_and_hitter(procs: [delayed], school: 2)
  let armed = fn(effects) {
    list.count(support.started_timers(effects:), fn(started) {
      started.1 == 1000
    })
  }
  let #(state, first) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  assert armed(first) == 1
  let #(state, second) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1500)
  assert armed(second) == 0
    as "the fire is counted at its event, 1000, so a hit at 1500, before it casts at 2000, is over the limit"
  let #(_, third) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 4000)
  assert armed(third) == 1 as "3000 ms after the event the window is free"
}

pub fn a_delayed_fire_is_dropped_with_its_timer_when_the_procs_node_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  // Design: a delayed fire is dropped, and its timer cancelled, when the proc's node ends,
  // as a pending heal is. The node of the timed row lasts 3000 ms.
  let timed =
    ProcRow(
      ..firing(
        id: 1,
        trigger: spell_plan.LandsHit,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
      row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 3000)),
      delay_ms: 1000,
    )
  let holder = pressable(spell4_id: 250_101, base: 1, procs: [timed])
  let plans = support.plans_of([holder, hitter(school: 2)])
  let caster = planted_caster()
  let #(state, pressed) =
    planted_press(plans:, state: cast_state.new(), bag: bag_of_base_1, at: 0)
  let #(state, hit) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 2500)
  let assert [#(fire_timer, _)] =
    list.filter(support.started_timers(effects: hit), fn(started) {
      started.1 == 1000
    })
    as "the hit arms the delayed fire, due at 3500"
  let assert Ok(#(_, node_end)) =
    list.find(support.due_of(effects: pressed, now_ms: 0), fn(due) {
      due.0 == 3000
    })
    as "the holder's node ends at 3000"
  let #(state, ended) =
    support.fired_raw_as(caster:, state:, timer: node_end, at: 3000)
  assert list.contains(support.cancelled_timers(effects: ended), fire_timer)
    as "the node's end cancels the delayed fire's timer"
  let #(_, stale) =
    support.fired_raw_as(caster:, state:, timer: fire_timer, at: 3500)
  assert starts_of(spell4_id: 250_201, effects: stale) == 0
    as "and a timer that was already on its way casts nothing"
}

pub fn a_delayed_fire_is_dropped_when_the_holder_dies_test() -> Nil {
  use <- owned_test.run(60_000)
  // A pressed holder's casts end with its death, so its delayed fire's timer is cancelled
  // with them (the innate passive's casts stay, and so do its timers).
  let delayed =
    ProcRow(
      ..firing(
        id: 1,
        trigger: spell_plan.LandsHit,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
      delay_ms: 1000,
    )
  let holder = pressable(spell4_id: 250_101, base: 1, procs: [delayed])
  let plans = support.plans_of([holder, hitter(school: 2)])
  let caster = planted_caster()
  let #(state, _) =
    planted_press(plans:, state: cast_state.new(), bag: bag_of_base_1, at: 0)
  let #(state, hit) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  let assert [#(fire_timer, _)] =
    list.filter(support.started_timers(effects: hit), fn(started) {
      started.1 == 1000
    })
    as "the hit arms the delayed fire, due at 2000"
  let #(state, death) = died(cast: state, caster:, now: support.at(ms: 1500))
  assert list.contains(support.cancelled_timers(effects: death), fire_timer)
    as "the holder's death cancels the timer"
  let #(_, stale) =
    support.fired_raw_as(
      caster: dead(caster:),
      state:,
      timer: fire_timer,
      at: 2000,
    )
  assert starts_of(spell4_id: 250_201, effects: stale) == 0
    as "a timer already on its way casts nothing"
}

pub fn a_delayed_fire_of_the_innate_passives_proc_is_dropped_when_its_holder_dies_test() -> Nil {
  use <- owned_test.run(60_000)
  // The passive's cast stays through a death with its other timers, but a fire that waits on
  // its delay is dropped: the holder is gone, so nothing is cast for its hit.
  let delayed =
    ProcRow(
      ..firing(
        id: 1,
        trigger: spell_plan.LandsHit,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
      delay_ms: 1000,
    )
  let #(plans, state) = holder_and_hitter(procs: [delayed], school: 2)
  let #(state, hit) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  let assert [#(fire_timer, _)] =
    list.filter(support.started_timers(effects: hit), fn(started) {
      started.1 == 1000
    })
    as "the hit arms the delayed fire, due at 2000"
  let caster = planted_caster()
  let #(state, death) = died(cast: state, caster:, now: support.at(ms: 1500))
  assert list.contains(support.cancelled_timers(effects: death), fire_timer)
    as "the holder's death cancels the timer"
  let #(_, stale) =
    support.fired_raw_as(
      caster: dead(caster:),
      state:,
      timer: fire_timer,
      at: 2000,
    )
  assert starts_of(spell4_id: 250_201, effects: stale) == 0
    as "a timer already on its way casts nothing"
}

pub fn a_hit_answered_after_the_client_ended_the_cast_still_fires_the_procs_the_cast_lingers_to_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  // The hitter holds a Proc until removed, so its cast lingers when the client cancels it
  // (0x801) while its second round is open; the hit then answered is the holder's hit all
  // the same, and the cast's spell is still known (`holder_of`).
  let lasting =
    support.with_effects(
      spell: Spell(
        ..hitter(school: 2),
        method: spell_plan.Multiphase,
        phase_delays_ms: [0, 500],
      ),
      kinds: [
        spell_plan.ProcEffect(firing(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        )),
      ],
    )
  let plans = support.plans_of([lasting])
  let caster = planted_caster()
  let #(state, pressed) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 1000,
    )
  let cast_id = support.pressed_id(effects: pressed)
  let #(state, first) = answered(caster:, state:, effects: pressed, at: 1000)
  let assert [#(second_go, _)] =
    list.filter(support.started_timers(effects: first), fn(started) {
      started.1 == 500
    })
    as "the first go arms the second, due at 1500"
  let #(state, asking) =
    support.fired_raw_as(caster:, state:, timer: second_go, at: 1500)
  let assert [cast_state.Strike(asked)] = list.filter(asking, is_strike)
    as "the second go asks for its targets"
  let assert Ok(#(state, _)) =
    cast.take(
      target_of: support.nothing_shown,
      cast: state,
      asked: intent_support.cancelled(body: support.cancel_body(
        cast_id:,
        reason: cast_result.SpellCancelled,
        bit: 1,
      )),
      caster:,
      plans:,
      now: support.at(ms: 1600),
    )
    as "the client ends the cast with reason 6 (opcode.0x801)"
  let #(_, late) =
    support.then_procs(
      step: support.went(
        cast: state,
        caster:,
        now: support.at(ms: 1700),
        cast_id: asked.cast_id,
        phase: asked.phase,
        struck: [plain_hit(unit_id: 31)],
      ),
      caster:,
      at: 1700,
    )
  assert starts_of(spell4_id: 250_201, effects: late) == 1
    as "the lingering cast's own proc fires for the hit it landed"
}

/// A press of the hitter at the time, whose one go asks for its targets, and the client's
/// cancel of the cast (0x801, reason 6) 100 ms later, while the go's round is open: the state
/// and the go asked.
fn pressed_then_cancelled(
  plans plans: Plans,
  state state: State,
  at ms: Int,
) -> #(State, cast_state.GoAsked) {
  let caster = planted_caster()
  let #(state, pressed) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: ms,
    )
  let assert [cast_state.Strike(asked)] = list.filter(pressed, is_strike)
    as "the press asks for the targets of its one go"
  let assert Ok(#(state, _)) =
    cast.take(
      target_of: support.nothing_shown,
      cast: state,
      asked: intent_support.cancelled(body: support.cancel_body(
        cast_id: support.pressed_id(effects: pressed),
        reason: cast_result.SpellCancelled,
        bit: 1,
      )),
      caster:,
      plans:,
      now: support.at(ms: ms + 100),
    )
    as "the client ends the cast with reason 6 (opcode.0x801)"
  #(state, asked)
}

pub fn a_hit_answered_after_the_client_ended_a_cast_that_holds_no_node_still_fires_the_holders_proc_test() -> Nil {
  use <- owned_test.run(60_000)
  // The hitter is a one-phase spell with no lasting row, so its cast is gone from the
  // rule once the client cancels it (0x801) while its round is open; the hit the round
  // then answers is still the holder's hit, and the go names its spell (`GoAsked`).
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let caster = planted_caster()
  let #(state, asked) = pressed_then_cancelled(plans:, state:, at: 1000)
  let #(_, late) =
    support.then_procs(
      step: support.went_of_spell(
        cast: state,
        caster:,
        now: support.at(ms: 1200),
        cast_id: asked.cast_id,
        phase: asked.phase,
        spell: Ok(hitter(school: 2)),
        struck: [plain_hit(unit_id: 31)],
        fired: False,
      ),
      caster:,
      at: 1200,
    )
  assert starts_at(spell4_id: 250_201, effects: late) == [31]
    as "the holder's proc fires at the creature the late hit struck"
}

// ---- no cascade, the draws, the order ----

pub fn a_fired_spells_own_hits_fire_procs_only_at_its_own_go_test() -> Nil {
  use <- owned_test.run(60_000)
  // The press's go is matched in its own input. The fire's go is a later input of a fired cast:
  // its hit adds no pending event, so a proc whose spell hits what it hit fires once, for the
  // press (`Spell4Effects.effectType.14.chaining`).
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(
        id: 1,
        trigger: spell_plan.LandsHit,
        casts: cast_of_proc(spell4_id: 250_201),
        window_ms: 1000,
        count: 2,
      ),
    ])
  let plans = support.plans_of([holder, hitter(school: 2)])
  let caster = planted_caster()
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 1000,
    )
  let assert [cast_state.Strike(asked)] = list.filter(raw, is_strike)
    as "the press asks for its go"
  let #(state, went) =
    went_hit(state:, caster:, asked:, spell: Error(Nil), at: 1000)
  assert cast_proc.has_pending(cast: state)
    as "the go's hit is waiting to be matched"
  let #(state, first) =
    support.then_procs(step: #(state, went), caster:, at: 1000)
  assert !cast_proc.has_pending(cast: state)
    as "one pass matches it and the fire raises nothing inside it"
  assert starts_of(spell4_id: 250_201, effects: first) == 1
  let assert [cast_state.Strike(own)] = list.filter(first, is_strike)
    as "the fire's go is asked, not answered inside the pass"
  let #(state, went) =
    went_hit(state:, caster:, asked: own, spell: Error(Nil), at: 1000)
  assert !cast_proc.has_pending(cast: state)
    as "the fire's own go hit the creature, and that is no pending event"
  let #(_, second) = support.then_procs(step: #(state, went), caster:, at: 1000)
  assert starts_of(spell4_id: 250_201, effects: second) == 0
    as "so the proc is not fired a second time: the row fires once, for the press"
}

pub fn proc_draws_needed_is_0_with_nothing_pending_and_counts_each_matching_proc_otherwise_test() -> Nil {
  use <- owned_test.run(60_000)
  let half = fn(id, trigger, casts) {
    ProcRow(
      ..firing(id:, trigger:, casts:, aim: spell_plan.AtHolder),
      chance: 0.5,
    )
  }
  let holder =
    holding(spell4_id: 250_101, procs: [
      half(1, spell_plan.LandsHit, 250_201),
      firing(
        id: 2,
        trigger: spell_plan.LandsHit,
        casts: 250_202,
        aim: spell_plan.AtHolder,
      ),
      half(3, spell_plan.LandsCritical, 250_203),
    ])
  let plans = support.plans_of([holder, hitter(school: 2)])
  let caster = planted_caster()
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  assert cast_proc.proc_draws_needed(cast: state) == #(0, 0)
    as "nothing is pending after the passive's own pass"
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 1000,
    )
  let assert [cast_state.Strike(asked)] = list.filter(raw, is_strike)
  let #(state, went) =
    support.went(
      cast: state,
      caster:,
      now: support.at(ms: 1000),
      cast_id: asked.cast_id,
      phase: asked.phase,
      struck: [
        creature_hit(unit_id: 31, descriptions: [
          blow(result: combat_result.Hit, killed: 0),
        ]),
        creature_hit(unit_id: 32, descriptions: [
          blow(result: combat_result.Critical, killed: 0),
        ]),
      ],
    )
  assert cast_proc.proc_draws_needed(cast: state) == #(3, 0)
    as "creature 31: a hit, the 0.5 proc takes a word and the 1.0 proc none; creature 32: a hit and a critical, a word each"
  let #(state, _) = support.then_procs(step: #(state, went), caster:, at: 1000)
  assert cast_proc.proc_draws_needed(cast: state) == #(0, 0)
    as "the pass clears what it matched"
}

pub fn the_old_triggers_keep_their_order_after_the_inputs_events_test() -> Nil {
  use <- owned_test.run(60_000)
  // An input's own events come first, then its heals, then its stealth change: a go that
  // hits and enters stealth casts the hit's proc before the stealth's.
  let entering =
    support.with_effects(
      spell: Spell(..hitter(school: 2), stealth_change: KeepsStealth),
      kinds: [
        spell_plan.StealthEffect(support.stealth_row(
          id: 250_902,
          breaks: KeptOnDamage,
        )),
      ],
    )
  let holder =
    holding(spell4_id: 250_101, procs: [
      firing(
        id: 1,
        trigger: EnteredStealth,
        casts: 250_202,
        aim: spell_plan.AtHolder,
      ),
      firing(
        id: 2,
        trigger: spell_plan.LandsHit,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let plans = support.plans_of([holder, entering])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let #(_, effects) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  let lines = trace(effects:, earlier: [], pressed: hitter_spell4)
  assert list.filter(lines, fn(line) {
      line == "start 250201" || line == "start 250202"
    })
    == ["start 250201", "start 250202"]
    as "the hit's proc is cast before the stealth's, whatever order the holder lists them in"
}

pub fn the_stalkers_178239_takes_no_effect_from_its_own_hits_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4Effects.effectType.14.dataBits00: 178239 (Spell4 38784) is kind 16, 'takes
  // damage': it fires on a blow the Stalker takes, not on a hit it lands, so the Stalker's
  // own hit casts nothing of 72838.
  let caster = stalker(in_combat: False)
  let #(state, _) = joined(caster:, at: 1000)
  let #(state, pressed) =
    support.pressed_raw_in(
      plans: support.real_plans(),
      state:,
      caster:,
      bag_index: 0,
      target: 0,
      at: 2000,
    )
  let #(state, effects) =
    support.answered_each(
      caster:,
      state:,
      effects: pressed,
      at: 2000,
      struck_of: fn(_) { [plain_hit(unit_id: 31)] },
      rolls: [],
      poses: dict.new(),
    )
  assert starts_of(spell4_id: 72_838, effects:) == 0
  assert !cast_proc.has_pending(cast: state)
}

// ---- part A of the triggers ----
//
// Every reading here is a guess: no client code reads a Proc row, so the kinds rest on the texts of
// `Spell4Effects.effectType.14.dataBits00.fairly_sure`. The tests show what the server does
// with each reading; a retail recording of the event settles it.

/// The press of the bag index, then its go answered with nothing struck: the effects of
/// both steps in order (an answer returns the effects it follows too).
fn pressed_and_answered(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  bag bag: Int,
  at ms: Int,
) -> List(Effect) {
  let #(state, pressed) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag,
      target: 0,
      at: ms,
    )
  let #(_, answer) =
    support.answered_as(
      caster:,
      state:,
      effects: pressed,
      at: ms,
      struck: [],
      rolls: [],
    )
  answer
}

/// The lines of the trace that start one of the two planted procs' spells, in order.
fn starts_in_order(effects effects: List(Effect)) -> List(String) {
  list.filter(trace(effects:, earlier: [], pressed: 0), fn(line) {
    string.starts_with(line, "start 2502")
  })
}

// ---- 10: uses an ability ----

pub fn proc_ability_used_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 10 is 'uses an ability'. A press
  // the rule accepts is a use; a press it refuses is not.
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.UsesAbility,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        ),
      ],
      school: 2,
    )
  let #(_, accepted) = hit_with(plans:, state:, struck: [], at: 1000)
  assert starts_at(spell4_id: 250_201, effects: accepted) == [7]
    as "an accepted press fires the proc once, at the holder"
  let #(_, refused) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster: dead(caster: planted_caster()),
      bag_index: bag_of_base_2,
      target: 0,
      at: 2000,
    )
  assert support.refusal_results(effects: refused) != []
    as "the hitter cannot be cast by a dead caster, so the press is refused"
  assert starts_of(spell4_id: 250_201, effects: refused) == 0
    as "a refused press fires nothing"
}

// ---- 103: spends a class resource ----

pub fn proc_resource_spent_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 103 is 'spends a class resource'
  // (texts 355762, 760074). A payment the rule takes is a spend; a gain is not.
  let holder =
    holding(spell4_id: 250_101, procs: [
      firing(
        id: 1,
        trigger: spell_plan.SpendsResource,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let spender =
    Spell(..support.child(spell4_id: 250_302, base: 1), costs: [
      spell_plan.SlotCost(slot: 1, amount: 3, result: 51),
    ])
  let gainer =
    support.with_effects(
      spell: support.child(spell4_id: 250_303, base: 3),
      kinds: [
        spell_plan.GainEffect(spell_plan.Gain(
          effect_id: Spell4EffectsId(1),
          gift: spell_plan.SlotPoints(slot: 1, points: 1),
          phase_flags: 1,
          condition: Always,
          tag: spend.always,
        )),
      ],
    )
  let plans = support.plans_of([holder, spender, gainer])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let paying =
    pressed_and_answered(
      plans:,
      state:,
      caster: planted_caster(),
      bag: bag_of_base_1,
      at: 1000,
    )
  assert support.payments(effects: paying)
    == [class_resource.Payment(slot: 1, amount: 3)]
    as "the spender pays 3 of slot 1"
  assert starts_at(spell4_id: 250_201, effects: paying) == [7]
    as "the payment fires the proc once"
  let gaining =
    pressed_and_answered(
      plans:,
      state:,
      caster: planted_caster(),
      bag: bag_of_base_3,
      at: 1000,
    )
  assert support.gains(effects: gaining) != []
    as "the gainer gives a point of slot 1"
  assert starts_at(spell4_id: 250_201, effects: gaining) == []
    as "a gain fires nothing"
}

// ---- 21: receives a heal ----

/// The effects of a press of a spell whose child, made on `target`, holds a heal aimed at
/// its primary target, by a healer holding a kind 21 proc; a unit 900 is struck.
fn healed_through_a_child(
  target target: spell_plan.ProxyTarget,
) -> List(Effect) {
  let holder =
    holding(spell4_id: 250_101, procs: [
      firing(
        id: 1,
        trigger: spell_plan.ReceivesHeal,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let child =
    support.with_effects(
      spell: support.child(spell4_id: 90_001, base: 90_001),
      kinds: [
        spell_plan.HealEffect(spell_plan.Heal(
          effect_id: Spell4EffectsId(1),
          vital: effect_kind.Health,
          phase_flags: -1,
          aim: spell_plan.AimsAtPrimaryTarget,
          condition: Always,
          tag: spend.always,
          formula: health_formula(),
          delay_ms: 0,
        )),
      ],
    )
  let parent =
    support.with_effects(
      spell: support.child(spell4_id: 250_303, base: 3),
      kinds: [
        spell_plan.ProxyEffect(
          spell_plan.Proxy(
            ability: None,
            period: None,
            effect_id: Spell4EffectsId(90_002),
            delay_ms: 0,
            phase_flags: -1,
            condition: Always,
            tag: spend.always,
            target:,
            spell: child,
            gains: [],
          ),
        ),
      ],
    )
  let plans = support.plans_of([holder, parent])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let caster = healer(health: 500)
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_3,
      target: 0,
      at: 1000,
    )
  let #(_, effects) =
    support.answered_as(
      caster:,
      state:,
      effects: raw,
      at: 1000,
      struck: support.hits([900]),
      rolls: [],
    )
  effects
}

pub fn proc_heal_received_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 21 is 'receives a heal' (text
  // 569376 'On Taking a Heal'). Only a heal the holder lands on itself counts: a heal aimed
  // at another unit lands nothing (the rule's own answer).
  let steps =
    healed_steps(health: 500, rows: [heal(id: 1, delay_ms: 0)], procs: [
      firing(
        id: 1,
        trigger: spell_plan.ReceivesHeal,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  assert started_when(spell4_id: 250_201, steps:) == [1000]
    as "a heal the holder lands on itself fires once"
  assert starts_of(
      spell4_id: 250_201,
      effects: healed_through_a_child(target: spell_plan.OnCaster),
    )
    == 1
    as "control: a child made on the caster heals the caster, and the proc fires"
  assert starts_of(
      spell4_id: 250_201,
      effects: healed_through_a_child(target: spell_plan.OnEachStruck),
    )
    == 0
    as "a heal on the struck unit 900 is another unit's: the holder receives none"
}

// ---- 52: a foe deflects ----

pub fn proc_foe_deflects_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 52 is 'a foe deflects its
  // attack' (texts 364190, 498616). Only the Deflected answer counts; the proc is aimed at
  // the foe that deflected.
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.FoeDeflects,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let struck = [
    cast_state.Deflected(unit_id: 31),
    cast_state.Immune(
      unit_id: 32,
      unit: support.first_life,
      controls: [],
      armor_removed: 0,
      ticking: [],
    ),
    plain_hit(unit_id: 33),
  ]
  let #(_, effects) = hit_with(plans:, state:, struck:, at: 1000)
  assert starts_at(spell4_id: 250_201, effects:) == [31]
    as "the deflected unit raises it; the immune and the landed ones do not"
}

// ---- 49: a finisher lands a critical ----

pub fn proc_critical_finisher_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 49 is a critical hit by a
  // Finisher or a Builder (texts 'Landing a Critical Hit with a Finisher'); the row's group
  // filter (dataBits08, `Spell4Effects.effectType.14.dataBits08`) names which. The same
  // critical also raises 145.
  let finisher = Spell(..hitter(school: 2), groups: [333])
  let other = Spell(..support.child(spell4_id: 250_303, base: 3), groups: [444])
  let holder =
    holding(spell4_id: 250_101, procs: [
      ProcRow(
        ..firing(
          id: 1,
          trigger: spell_plan.LandsFinisherCritical,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        ),
        filter: spell_plan.InGroup(group_id: 333),
      ),
    ])
  let plans = support.plans_of([holder, finisher, other])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let critical =
    creature_hit(unit_id: 31, descriptions: [
      blow(result: combat_result.Critical, killed: 0),
    ])
  let #(_, by_finisher) =
    striking(
      plans:,
      state:,
      bag: bag_of_base_2,
      by: hitter_spell4,
      struck: [critical],
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects: by_finisher) == [7]
    as "a critical of a spell in group 333 fires it"
  let #(_, plainly) =
    striking(
      plans:,
      state:,
      bag: bag_of_base_2,
      by: hitter_spell4,
      struck: [plain_hit(unit_id: 31)],
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects: plainly) == []
    as "a hit that is no critical does not"
  let #(_, by_other) =
    striking(
      plans:,
      state:,
      bag: bag_of_base_3,
      by: 250_303,
      struck: [critical],
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects: by_other) == []
    as "a critical of a spell outside group 333 does not"
}

// ---- 182: lands a taunt ----

/// A hit on the creature that puts this state on it.
fn controlling(
  unit_id unit_id: Int,
  tell tell: strike_tell.ControlTell,
) -> cast_state.Struck {
  cast_state.Hit(
    unit_id:,
    unit: support.first_life,
    descriptions: [blow(result: combat_result.Hit, killed: 0)],
    controls: [
      strike_tell.ControlLanded(
        tell:,
        ends_at_ms: lasts.EndsAtMs(ms: 6000),
        interrupted: None,
      ),
    ],
    armor_removed: 0,
    ticking: [],
  )
}

pub fn proc_taunt_landed_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 182 is 'lands a taunt' (text
  // 'Landing a Taunt'). A go whose foe answer lists a Taunt state raises it at that foe.
  let #(plans, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.LandsTaunt,
          casts: 250_201,
          aim: spell_plan.AtOtherUnit,
        ),
      ],
      school: 2,
    )
  let struck = [
    controlling(
      unit_id: 31,
      tell: crowd_control_support.holding(
        state: crowd_control_state.Taunt,
        duration_ms: 5000,
        instance_id: 1,
      ),
    ),
    controlling(
      unit_id: 32,
      tell: crowd_control_support.stagger_stun(instance_id: 2),
    ),
  ]
  let #(_, effects) = hit_with(plans:, state:, struck:, at: 1000)
  assert starts_at(spell4_id: 250_201, effects:) == [31]
    as "the taunted foe raises it; the stunned one does not"
}

// ---- 11: starts to move ----

/// The movement state of a character that has just entered, then given these state flags.
fn moving_with(
  state state: movement.State,
  flags flags: Int,
) -> movement.State {
  let assert Ok(next) =
    movement.moved(
      state:,
      moves: movement.Moves(client_clock: 0x1234, commands: [
        movement.StateFlags(flags:),
      ]),
    )
    as "the flags are within the client's 18 bits"
  next
}

/// How many times the kind 11 proc fires when the connection reports the change from one
/// movement state to the next.
fn move_fires(from from: movement.State, to to: movement.State) -> Int {
  let #(_, state) =
    holder_and_hitter(
      procs: [
        firing(
          id: 1,
          trigger: spell_plan.StartsMoving,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        ),
      ],
      school: 2,
    )
  let facts = case movement.started_moving(from:, to:) {
    True -> [cast_state.StartedMoving]
    False -> []
  }
  let #(_, effects) =
    support.then_procs(
      step: #(cast.raised(cast: state, facts:), []),
      caster: planted_caster(),
      at: 2000,
    )
  starts_of(spell4_id: 250_201, effects:)
}

pub fn proc_moving_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 11 is 'it moves' (text
  // 'Whenever the target or an enemy near the target moves'). `movement_command.kind_24`:
  // the client sends flag 0x1 when the velocity is near zero with no move asked and 0x2
  // when a move is asked and the velocity is not near zero, so 0x2 is moving; 0x100 is on
  // the ground.
  let entered = movement.entered(place: place_support.live_character_place())
  let still = moving_with(state: entered, flags: 0x1)
  let moving = moving_with(state: still, flags: 0x2)
  let moving_on_ground = moving_with(state: moving, flags: 0x102)
  let stopped = moving_with(state: moving_on_ground, flags: 0x1)
  assert move_fires(from: entered, to: still) == 0
    as "standing to still is not a start"
  assert move_fires(from: still, to: moving) == 1
    as "standing to moving fires once"
  assert move_fires(from: moving, to: moving_on_ground) == 0
    as "a second update while moving does not"
  assert move_fires(from: moving_on_ground, to: stopped) == 0
    as "a stop does not"
}

// ---- 87 and 105: the class resource ----

/// How many times a proc of this kind, gated by the Prerequisite row of one condition set,
/// fires when the connection reports the holder's slot going from `from` to `to`, with the
/// holder then at `to`. For Focus (`class_resource.focus_slot`) the change is a fall.
fn resource_fires(
  trigger trigger: spell_plan.Trigger,
  gate_id gate_id: Int,
  conditions conditions: List(#(Int, Int, Int, Int)),
  class_id class_id: Int,
  slot slot: Int,
  from from: Float,
  to to: Float,
  fired fired: Bool,
) -> Int {
  let gate =
    prerequisite_support.loaded(id: gate_id, rows: [
      prerequisite_support.row(id: gate_id, flags: 0, conditions:),
    ])
  let #(_, state) =
    holder_and_hitter(
      procs: [
        ProcRow(
          ..firing(id: 1, trigger:, casts: 250_201, aim: spell_plan.AtHolder),
          holder_gate: Some(gate),
        ),
      ],
      school: 2,
    )
  let state =
    cast.raised(cast: state, facts: [
      cast_state.ResourceMoved(slot:, from:, to:, fired:),
    ])
  let resources = case slot == class_resource.focus_slot {
    True -> support.focus_after_fall(class_id:, from:, to:)
    False -> support.holding(class_id:, value: to)
  }
  case slot == class_resource.focus_slot {
    True -> {
      assert class_resource.focus_held(resources:) == Some(to)
        as "the class holds the Focus the change ends at"
      Nil
    }
    False -> {
      assert class_resource.slot(resources:) == slot
        as "the class holds the slot the change names"
      Nil
    }
  }
  let caster = support.caster_holding(resources:)
  let #(_, effects) = support.then_procs(step: #(state, []), caster:, at: 2000)
  starts_of(spell4_id: 250_201, effects:)
}

pub fn proc_resource_crossed_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 87 is 'its class resource
  // crosses a value' (texts 'between # and # Volatility', 'While above # Kinetic Energy').
  // The row's holder gate (dataBits09) says which value: Prerequisite 22338 holds Vital 6,
  // the Warrior's Volatility (slot 1 shown as Vital 6), at least 25 percent of its maximum
  // (type 71, comparison 4) and at most 75 (comparison 6). The Warrior's maximum is 1000.
  // A change is an event whatever its direction; the gate decides on the value the change
  // ends at, so a change that stays inside the range fires too (a guess).
  let fires = fn(from, to) {
    resource_fires(
      trigger: spell_plan.ResourceCrosses,
      gate_id: 22_338,
      conditions: [#(71, 4, 6, 25), #(71, 6, 6, 75)],
      class_id: 1,
      slot: 1,
      from:,
      to:,
      fired: False,
    )
  }
  assert fires(100.0, 300.0) == 1
    as "10 percent to 30 percent crosses into the range"
  assert fires(300.0, 900.0) == 0
    as "30 percent to 90 percent leaves it: the gate fails at 90"
  assert fires(100.0, 200.0) == 0 as "10 percent to 20 percent stays below it"
}

pub fn proc_suit_power_drops_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 105 is 'its suit power drops
  // below a value' (text 530326). The Stalker's resource is slot 3, shown as Vital 8; the
  // holder gate Prerequisite 31382 is Vital 8 below 30 percent (type 71, comparison 5) of
  // its maximum, 100. Only a fall is an event.
  let drops = fn(from, to) {
    resource_fires(
      trigger: spell_plan.SuitPowerDrops,
      gate_id: 31_382,
      conditions: [#(71, 5, 8, 30)],
      class_id: 5,
      slot: 3,
      from:,
      to:,
      fired: False,
    )
  }
  assert drops(40.0, 20.0) == 1 as "a fall from 40 to 20 ends below 30 percent"
  assert drops(20.0, 40.0) == 0 as "a rise raises nothing"
  assert drops(80.0, 60.0) == 0
    as "a fall that ends above 30 percent fails the gate"
}

pub fn a_focus_move_raises_focus_drops_on_a_fall_alone_and_never_resource_crosses_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 152 is 'its focus drops below
  // a value'. Only a fall of Focus is an event and the row's gate says whether the value is
  // below the row's number (a guess, `Spell4Effects.effectType.14.dataBits00.152`, as for
  // kind 105). No gate of a kind 87 row names the Focus vital, so a move of Focus raises
  // no `ResourceCrosses`; a class slot keeps it.
  let raised_by = fn(slot, from, to, fired) {
    cast.raised(cast: cast_state.new(), facts: [
      cast_state.ResourceMoved(slot:, from:, to:, fired:),
    ]).pending
    |> list.map(fn(event) { event.trigger })
  }
  let focus = class_resource.focus_slot
  assert raised_by(focus, 500.0, 100.0, False) == [spell_plan.FocusDrops]
    as "a fall of Focus raises FocusDrops alone"
  assert raised_by(focus, 100.0, 500.0, False) == [] as "a rise raises nothing"
  assert raised_by(focus, 500.0, 500.0, False) == []
    as "a move that changes nothing raises nothing"
  assert raised_by(focus, 500.0, 100.0, True) == []
    as "a fall a fired cast makes raises nothing"
  assert raised_by(1, 500.0, 100.0, False) == [spell_plan.ResourceCrosses]
    as "a fall of the class slot (Kinetic Energy) raises ResourceCrosses and no FocusDrops"
}

// ---- the order inside one step ----

pub fn proc_events_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  // The design of the step: an input's own events come first, then its heals, then the
  // facts raised as the input ran (a use of an ability, then a payment), then the stealth
  // change. No one input holds all four groups, so two inputs show the order: a press that
  // uses an ability and pays, and a go that hits, heals and enters stealth. Each proc is
  // listed in the reverse of the expected order.
  let spender =
    Spell(..support.child(spell4_id: 250_302, base: 1), costs: [
      spell_plan.SlotCost(slot: 1, amount: 3, result: 51),
    ])
  let paying_holder =
    holding(spell4_id: 250_101, procs: [
      firing(
        id: 1,
        trigger: spell_plan.SpendsResource,
        casts: 250_202,
        aim: spell_plan.AtHolder,
      ),
      firing(
        id: 2,
        trigger: spell_plan.UsesAbility,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let plans = support.plans_of([paying_holder, spender])
  let #(state, _) = planted_joined(plans:, spell: paying_holder, at: 500)
  let #(_, pressed) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster: planted_caster(),
      bag_index: bag_of_base_1,
      target: 0,
      at: 1000,
    )
  assert starts_in_order(effects: pressed) == ["start 250201", "start 250202"]
    as "the ability is used before its cost is paid"
  let all_four =
    support.with_effects(
      spell: support.with_effects(
        spell: Spell(..hitter(school: 2), stealth_change: KeepsStealth),
        kinds: [spell_plan.HealEffect(heal(id: 1, delay_ms: 0))],
      ),
      kinds: [
        spell_plan.StealthEffect(support.stealth_row(
          id: 250_902,
          breaks: KeptOnDamage,
        )),
      ],
    )
  let acting_holder =
    holding(spell4_id: 250_101, procs: [
      firing(
        id: 1,
        trigger: EnteredStealth,
        casts: 250_204,
        aim: spell_plan.AtHolder,
      ),
      firing(
        id: 2,
        trigger: spell_plan.ReceivesHeal,
        casts: 250_203,
        aim: spell_plan.AtHolder,
      ),
      firing(
        id: 3,
        trigger: spell_plan.LandsHeal,
        casts: 250_202,
        aim: spell_plan.AtHolder,
      ),
      firing(
        id: 4,
        trigger: spell_plan.LandsHit,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let plans = support.plans_of([acting_holder, all_four])
  let #(state, _) = planted_joined(plans:, spell: acting_holder, at: 500)
  let #(_, went) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  assert starts_in_order(effects: went)
    == ["start 250201", "start 250202", "start 250203", "start 250204"]
    as "the hit, the heal it lands, the heal received, then the stealth"
}

// ---- part B of the triggers: blows taken ----
//
// Every reading here is a guess: no client code reads a Proc row, so the kinds rest on the texts of
// `Spell4Effects.effectType.14.dataBits00.fairly_sure`. A creature's blow on the holder is an event
// whose other unit is the creature and whose spell is the creature's attack spell.

/// The holder's plans, state and caster with these procs, the passive started at 500.
fn holder_of_taken(procs procs: List(ProcRow)) -> #(Plans, State, Caster) {
  let holder = holding(spell4_id: 250_101, procs:)
  let plans = support.plans_of([holder])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  #(plans, state, planted_caster())
}

/// The caster takes this blow at this time, and the procs it raises fire.
fn taking(
  state state: State,
  caster caster: Caster,
  blow blow: cast_proc.BlowTaken,
  at ms: Int,
) -> #(State, List(Effect)) {
  blow_taken(cast: state, caster:, now: support.at(ms:), blow:)
}

/// A blow of the creature `striker` by an attack spell of these groups that lowered the
/// holder's health.
fn lowering_by(
  striker striker: Int,
  groups groups: List(Int),
) -> cast_proc.BlowTaken {
  cast_proc.BlowLanded(
    striker:,
    spell: attack(groups:),
    lowered: True,
    critical: False,
    shield_depleted: False,
  )
}

/// A blow of creature 31 that the holder deflected.
fn deflected() -> cast_proc.BlowTaken {
  cast_proc.BlowDeflected(striker: 31, spell: attack(groups: []))
}

pub fn a_kind_16_proc_fires_when_the_holder_takes_damage_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00: kind 16 is 'takes damage'. 178239 of Spell4
  // 38784 (Nano Skin: Lethal) casts 72838 at the holder (dataBits03 9), chance 1.0, once
  // every 1000 ms (Spell4Effects.effectType.14.limits).
  let #(_, state, caster) =
    holder_of_taken(procs: [
      proc(
        id: 178_239,
        trigger: spell_plan.TakesDamage,
        casts: cast_of_proc(spell4_id: 72_838),
        window_ms: 1000,
        count: 1,
      ),
    ])
  let #(state, first) = taking(state:, caster:, blow: lowering(), at: 1000)
  assert starts_at(spell4_id: 72_838, effects: first) == [7]
    as "a blow that lowered the holder's health casts 72838 at the holder"
  let #(state, early) = taking(state:, caster:, blow: lowering(), at: 1500)
  assert starts_at(spell4_id: 72_838, effects: early) == []
    as "500 ms later the 1000 ms window still holds it"
  let #(state, none) =
    taking(
      state:,
      caster:,
      blow: landed(lowered: False, critical: False, shield_depleted: False),
      at: 2500,
    )
  assert starts_at(spell4_id: 72_838, effects: none) == []
    as "a landed blow that lowered nothing is no damage taken"
  let #(_, later) = taking(state:, caster:, blow: lowering(), at: 2600)
  assert starts_at(spell4_id: 72_838, effects: later) == [7]
    as "1600 ms after its fire a blow fires it again"
}

pub fn a_kind_16_proc_does_not_fire_on_a_deflect_or_on_a_critical_that_lowered_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kind 16 is 'takes damage' (`Spell4Effects.effectType.14.dataBits00`): the deflect of
  // kind 51 and the critical of kind 146 are not it unless the blow also lowered the
  // absorbs, the shield or the health.
  let #(_, state, caster) =
    holder_of_taken(procs: [
      firing(
        id: 1,
        trigger: spell_plan.TakesDamage,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let #(state, refused) = taking(state:, caster:, blow: deflected(), at: 1000)
  assert starts_at(spell4_id: 250_201, effects: refused) == []
    as "a deflected blow takes no damage"
  let #(state, absorbed) =
    taking(
      state:,
      caster:,
      blow: landed(lowered: False, critical: True, shield_depleted: False),
      at: 2000,
    )
  assert starts_at(spell4_id: 250_201, effects: absorbed) == []
    as "a critical that lowered nothing takes no damage"
  let #(_, lowered) =
    taking(
      state:,
      caster:,
      blow: landed(lowered: True, critical: True, shield_depleted: False),
      at: 3000,
    )
  assert starts_at(spell4_id: 250_201, effects: lowered) == [7]
    as "a critical that lowered something does"
}

pub fn a_kind_146_proc_fires_on_a_critical_blow_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 146 is 'suffers a critical'.
  // The blow counts even when the absorbs took all of it, which lowered nothing.
  let #(_, state, caster) =
    holder_of_taken(procs: [
      firing(
        id: 1,
        trigger: spell_plan.SuffersCritical,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let #(state, plain) = taking(state:, caster:, blow: lowering(), at: 1000)
  assert starts_at(spell4_id: 250_201, effects: plain) == []
    as "a blow that is no critical does not fire it"
  let #(state, absorbed) =
    taking(
      state:,
      caster:,
      blow: landed(lowered: False, critical: True, shield_depleted: False),
      at: 2000,
    )
  assert starts_at(spell4_id: 250_201, effects: absorbed) == [7]
    as "a critical the absorbs took all of fires it"
  let #(_, refused) = taking(state:, caster:, blow: deflected(), at: 3000)
  assert starts_at(spell4_id: 250_201, effects: refused) == []
    as "a deflected blow is no critical"
}

pub fn a_kind_51_proc_fires_on_a_deflect_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 51 is 'deflects an attack'.
  let #(_, state, caster) =
    holder_of_taken(procs: [
      firing(
        id: 1,
        trigger: spell_plan.DeflectsAttack,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let #(state, landing) = taking(state:, caster:, blow: lowering(), at: 1000)
  assert starts_at(spell4_id: 250_201, effects: landing) == []
    as "a landed blow is no deflect"
  let #(_, refused) = taking(state:, caster:, blow: deflected(), at: 2000)
  assert starts_at(spell4_id: 250_201, effects: refused) == [7]
    as "a deflected blow fires it at the holder"
}

pub fn a_kind_115_proc_fires_when_the_shield_is_depleted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 115 is 'shield depleted'.
  let #(_, state, caster) =
    holder_of_taken(procs: [
      firing(
        id: 1,
        trigger: spell_plan.ShieldDepleted,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
    ])
  let #(state, plain) = taking(state:, caster:, blow: lowering(), at: 1000)
  assert starts_at(spell4_id: 250_201, effects: plain) == []
    as "a blow that did not take the shield from above 0 to 0 does not fire it"
  let #(_, depleted) =
    taking(
      state:,
      caster:,
      blow: landed(lowered: True, critical: False, shield_depleted: True),
      at: 2000,
    )
  assert starts_at(spell4_id: 250_201, effects: depleted) == [7]
    as "a blow that took the shield to 0 fires it"
}

pub fn a_bit_4_taken_proc_casts_at_the_striking_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits03: bit 4 casts at the event's other unit, which for
  // a blow taken is the creature that struck; a row without it casts at the holder.
  let #(_, state, caster) =
    holder_of_taken(procs: [
      firing(
        id: 1,
        trigger: spell_plan.TakesDamage,
        casts: 250_201,
        aim: spell_plan.AtOtherUnit,
      ),
      firing(
        id: 2,
        trigger: spell_plan.TakesDamage,
        casts: 250_202,
        aim: spell_plan.AtHolder,
      ),
    ])
  let #(_, effects) = taking(state:, caster:, blow: lowering(), at: 1000)
  assert starts_at(spell4_id: 250_201, effects:) == [31]
  assert starts_at(spell4_id: 250_202, effects:) == [7]
}

pub fn a_taken_proc_filtered_by_group_fires_only_for_an_attack_spell_in_the_group_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits07: the filter names a spell group
  // (`0x140561d80`: groups from Spell4GroupList); the spell the filter reads is the
  // creature's attack spell.
  let #(_, state, caster) =
    holder_of_taken(procs: [
      ProcRow(
        ..firing(
          id: 1,
          trigger: spell_plan.TakesDamage,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        ),
        filter: spell_plan.InGroup(group_id: 333),
      ),
    ])
  let #(state, outside) =
    taking(
      state:,
      caster:,
      blow: lowering_by(striker: 31, groups: [444]),
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects: outside) == []
    as "an attack spell in another group does not fire it"
  let #(state, none) =
    taking(
      state:,
      caster:,
      blow: lowering_by(striker: 31, groups: []),
      at: 2000,
    )
  assert starts_at(spell4_id: 250_201, effects: none) == []
    as "an attack spell in no group does not"
  let #(_, inside) =
    taking(
      state:,
      caster:,
      blow: lowering_by(striker: 31, groups: [444, 333]),
      at: 3000,
    )
  assert starts_at(spell4_id: 250_201, effects: inside) == [7]
    as "an attack spell in group 333 does"
}

pub fn an_event_gate_on_the_striker_reads_it_as_the_casters_picture_shows_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Prerequisite 37038 (`Prerequisite.prerequisiteTypeId.50`): the unit is under the
  // holder's cast of Spell4 79220. As the event gate of a proc of blows taken it reads the
  // creature that struck, by the casts the holder holds on it.
  let gate =
    prerequisite_support.single(id: 37_038, condition: #(50, 1, 464, 79_220))
  let holder =
    holding(spell4_id: 250_101, procs: [
      ProcRow(
        ..firing(
          id: 1,
          trigger: spell_plan.TakesDamage,
          casts: 250_201,
          aim: spell_plan.AtHolder,
        ),
        event_gate: Some(gate),
      ),
    ])
  let marking =
    support.with_effects(
      spell: support.child(spell4_id: 79_220, base: 3),
      kinds: [
        spell_plan.LastingEffect(spell_plan.Lasting(
          effect_id: Spell4EffectsId(250_901),
          phase_flags: -1,
          aim: spell_plan.AimsAtArea,
          row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 8000)),
          condition: Always,
          tag: spend.always,
        )),
      ],
    )
  let plans = support.plans_of([holder, marking])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let caster = planted_caster()
  let #(state, bare) =
    taking(
      state:,
      caster:,
      blow: lowering_by(striker: 31, groups: []),
      at: 1000,
    )
  assert starts_at(spell4_id: 250_201, effects: bare) == []
    as "no 79220 holds a node on the creature: the gate fails"
  let #(state, _) =
    striking(
      plans:,
      state:,
      bag: bag_of_base_3,
      by: 79_220,
      struck: [plain_hit(unit_id: 31)],
      at: 2000,
    )
  let #(state, marked) =
    taking(
      state:,
      caster:,
      blow: lowering_by(striker: 31, groups: []),
      at: 3000,
    )
  assert starts_at(spell4_id: 250_201, effects: marked) == [7]
    as "while 79220's node is on the creature that struck, the gate passes"
  let #(_, other) =
    taking(
      state:,
      caster:,
      blow: lowering_by(striker: 32, groups: []),
      at: 4000,
    )
  assert starts_at(spell4_id: 250_201, effects: other) == []
    as "a creature 79220 does not hold fails"
}

pub fn damage_breaks_stealth_only_on_a_lowered_blow_as_before_test() -> Nil {
  use <- owned_test.run(60_000)
  // A source kept off by damage ends on a blow that lowered something, as before; a deflect
  // and a landed blow that lowered nothing leave the stealth, so no proc of leaving it fires.
  let left = cast_of_proc(spell4_id: 250_202)
  let holder =
    holding(spell4_id: 250_101, procs: [
      proc(id: 1, trigger: LeftStealth, casts: left, window_ms: 500, count: 1),
    ])
  let plans = support.plans_of([broken_by_damage_spell(), holder])
  let caster = planted_caster()
  let #(state, _) = planted_joined(plans:, spell: holder, at: 1000)
  let #(state, _) = planted_press(plans:, state:, bag: bag_of_base_1, at: 2000)
  let #(state, refused) = taking(state:, caster:, blow: deflected(), at: 2100)
  assert starts_of(spell4_id: 250_202, effects: refused) == 0
    as "a deflect does not break the stealth"
  let #(state, absorbed) =
    taking(
      state:,
      caster:,
      blow: landed(lowered: False, critical: True, shield_depleted: False),
      at: 2200,
    )
  assert starts_of(spell4_id: 250_202, effects: absorbed) == 0
    as "a landed blow that lowered nothing does not"
  let #(_, lowered) = taking(state:, caster:, blow: lowering(), at: 2300)
  assert starts_of(spell4_id: 250_202, effects: lowered) == 1
    as "a blow that lowered something ends the stealth, and the proc of leaving it fires"
}

pub fn a_proxy_aimed_at_the_primary_target_of_a_proc_cast_at_another_unit_starts_its_child_on_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  // A proc cast at the unit a hit struck has that creature as its primary target (`cast`
  // `proc_started`), but only a bag press names a player for a Proxy aimed at the primary
  // target (`spell_plan.OnPrimaryTarget`) to start its child on: the child of the proc's spell
  // starts on the holder, unit 7, as a child of a Proxy aimed at the caster does.
  let child = cast_of_proc(spell4_id: 250_202)
  let fired =
    spell_plan.with_proxies(spell: cast_of_proc(spell4_id: 250_201), proxies: [
      spell_plan.Proxy(
        ability: None,
        period: None,
        effect_id: Spell4EffectsId(90_002),
        delay_ms: 0,
        phase_flags: -1,
        condition: Always,
        tag: spend.always,
        target: spell_plan.OnPrimaryTarget,
        spell: child,
        gains: [],
      ),
    ])
  let holder =
    holding(spell4_id: 250_101, procs: [
      ProcRow(
        ..proc(
          id: 1,
          trigger: spell_plan.LandsHit,
          casts: fired,
          window_ms: 500,
          count: 1,
        ),
        aim: spell_plan.AtOtherUnit,
      ),
    ])
  let plans = support.plans_of([holder, hitter(school: 2)])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  let #(_, effects) =
    hit_with(plans:, state:, struck: [plain_hit(unit_id: 31)], at: 1000)
  assert started_of(spell4_id: 250_201, effects:).primary_target_unit_id == 31
    as "the proc's spell is cast at the creature the hit struck"
  assert started_of(spell4_id: 250_202, effects:).primary_target_unit_id == 7
    as "its Proxy aimed at the primary target starts the child on the holder, not on the creature"
}

// ---- a proc held on an ally by an item's cast ----

/// A cast pressed from an item (Item2 91747: power level 5, value 6.5) that lingers on its
/// caster, whose Proc row 86457 is held on the ally 40 (Healing Salve's allies' row, Spell4
/// 39386, casting Spell4 39127), and the caster that sees the ally.
fn item_cast_holding_a_proc_on_an_ally() -> #(State, Caster) {
  let source =
    unit_properties.Source(
      cast_id: 2_147_500_000,
      effect_id: Spell4EffectsId(86_457),
    )
  let address =
    player_address.PlayerAddress(
      address: map_support.address(number: 2),
      unit_id: 40,
    )
  let row =
    support.held_proc_row(
      id: 86_457,
      holder: spell_plan.HeldByAreaAllies,
      row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 12_000)),
    )
  let spell = support.standing_spell(39_386)
  let state =
    cast_state.State(
      ..cast_state.new(),
      lingering: dict.from_list([
        #(
          source.cast_id,
          cast_state.Lingering(
            spell:,
            root: spell.spell4_id,
            started_ms: 1000,
            primary_target: 7,
            nodes: dict.new(),
            ticking: dict.new(),
            handed_down: Some(cast_state.Item(item_level: 5, passed_in: 6.5)),
            named_creature: None,
            fired: False,
            placed: None,
          ),
        ),
      ]),
      procs: dict.from_list([
        #(
          cast_state.ProcHold(source:, holder: Some(40)),
          cast_state.HeldProc(row:, fires_ms: []),
        ),
      ]),
      on_units: dict.from_list([
        #(source.cast_id, [
          cast_state.HeldOnPlayer(
            source:,
            address:,
            sight: player_change.KeptWhenUnseen,
            spell4_id: spell.spell4_id,
            stack: row.spell.stack,
            started_ms: 1000,
          ),
        ]),
      ]),
    )
  let caster =
    cast_state.Caster(
      ..support.caster(),
      players_in_sight: dict.from_list([#(40, address)]),
    )
  #(state, caster)
}

pub fn a_proc_held_on_an_ally_by_an_items_cast_fires_a_child_that_reads_no_item_test() -> Nil {
  use <- owned_test.run(10_000)
  // The choice pinned: an entry held on an ally hands down no item. The client's tables hold no
  // such case: every Proc row in the equip spells' trees aims at the caster (targetFlags 1), and
  // the item-use Proc rows aimed at the primary target or the area allies are rows the server
  // does not read. A later change that carries the item's value to the ally's entry breaks this
  // test on purpose.
  let #(state, caster) = item_cast_holding_a_proc_on_an_ally()
  let blow =
    proc_event.Event(
      trigger: spell_plan.TakesDamage,
      other_unit: Some(31),
      spell: Some(attack(groups: [])),
      holder: None,
    )
  let state = cast.ally_events_raised(cast: state, unit_id: 40, events: [blow])
  let #(state, fired) =
    cast.procs_fire(
      cast: state,
      caster:,
      now: support.at(ms: 2000),
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.new(),
      draws: [0],
      rolls: [],
    )
  let assert [child] =
    list.filter(support.started_in(effects: fired), fn(start) {
      start.spell4_id == support.salve_proc_spell4_id
    })
    as "the entry held on the ally fires its child"
  assert child.caster_item_level == 0
    as "the child tells no item level: opcode.0x7ff.caster_item_level 0 is the client's none"
  let assert [live] = dict.values(state.casts)
  assert live.pressed == None
    as "and holds no item value, though the cast that holds the entry was pressed from an item"
}

// ---- a proc's result starts no proc ----

// Spell4Effects.effectType.14.chaining: the client reads no Proc row, so a spell a proc casts
// may or may not raise events that fire procs. The server's choice (a guess, the record's gap):
// a cast a proc fire starts, and every Proxy child, tick child and delayed child below it, is
// fired, and an input of a fired cast adds no pending event of any kind. A press's own event
// fires a row once. The shapes below are the rows of the client's that could chain: the
// triggers of rows 5407 and 5413 to 5416 (a hit, no filter), 4393 (a melee hit), the kind 145
// rows (a critical), the eight kind 1 rows (a kill), 146708 (100 in 500 ms), 208200 and 181627
// (1 in 500 ms and 1 in 1000 ms), the kind 20 rows of life 60 (a heal) and the Savior heal
// over time of rows 135358 and 135362.

const fired_spell = 250_201

/// The plans of a holder of these procs and these other spells, and the holder's state once
/// its passive is started at 500.
fn holder_and_spells(
  procs procs: List(ProcRow),
  spells spells: List(Spell),
) -> #(Plans, State) {
  let holder = holding(spell4_id: 250_101, procs:)
  let plans = support.plans_of([holder, ..spells])
  let #(state, _) = planted_joined(plans:, spell: holder, at: 500)
  #(plans, state)
}

/// A row of this trigger and limit that casts the fired spell at the other unit.
fn hit_row(
  trigger trigger: spell_plan.Trigger,
  limit limit: spell_plan.ProcLimit,
) -> ProcRow {
  ProcRow(
    ..firing(id: 1, trigger:, casts: fired_spell, aim: spell_plan.AtOtherUnit),
    limit:,
  )
}

/// A chain that names the fired spell, whose every go strikes as `struck_of` says.
fn striking_chain(
  struck_of struck_of: fn(cast_state.GoAsked) -> List(cast_state.Struck),
) -> Chain {
  Chain(..chain_of(struck_of:), fired: [fired_spell])
}

/// A press of the bag index at the time, answered as the chain says, with its timers left
/// unfired: the state and the press's effects.
fn pressed_chained(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  chain chain: Chain,
  bag bag: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag,
      target: 0,
      at: ms,
    )
  chained(caster:, state:, effects: raw, at: ms, chain:)
}

/// A press of the bag index at the time, answered as the chain says, and every timer it
/// starts fired for 10 s: the state and the steps.
fn pressed_through(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  chain chain: Chain,
  bag bag: Int,
  at ms: Int,
) -> #(State, List(#(Int, List(Effect)))) {
  let #(state, first) =
    pressed_chained(plans:, state:, caster:, chain:, bag:, at: ms)
  chain_loop(caster:, state:, first:, at: ms, chain:, until: ms + 10_000)
}

/// The steps of this many presses of the bag index, 1000 ms apart from 1000.
fn pressed_in_turn(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  chain chain: Chain,
  bag bag: Int,
  presses presses: Int,
) -> List(#(Int, List(Effect))) {
  list.index_fold(list.repeat(Nil, presses), #(state, []), fn(so_far, _, index) {
    let #(state, steps) = so_far
    let #(state, more) =
      pressed_through(
        plans:,
        state:,
        caster:,
        chain:,
        bag:,
        at: { index + 1 } * 1000,
      )
    #(state, list.append(steps, more))
  }).1
}

/// 1 for an event left pending, else 0.
fn pending_count(pending pending: Bool) -> Int {
  use <- bool.guard(when: pending, return: 1)
  0
}

/// How many casts of the Spell4 the steps start.
fn fires_in(
  spell4_id spell4_id: Int,
  steps steps: List(#(Int, List(Effect))),
) -> Int {
  list.length(started_when(spell4_id:, steps:))
}

/// How many casts of the fired spell the presses of `pressed` start when the holder holds
/// `row` and every go strikes as `struck_of` says.
fn fires_of(
  row row: ProcRow,
  pressed pressed: Spell,
  struck_of struck_of: fn(cast_state.GoAsked) -> List(cast_state.Struck),
  presses presses: Int,
) -> Int {
  fires_with(row:, pressed:, chain: striking_chain(struck_of:), presses:)
}

/// How many casts of the fired spell a press of a healing spell starts when the row of this
/// trigger casts a spell that heals the caster.
fn fires_of_a_heal(trigger trigger: spell_plan.Trigger) -> Int {
  let healing_fire =
    support.with_effects(spell: cast_of_proc(spell4_id: fired_spell), kinds: [
      spell_plan.HealEffect(heal(id: 7, delay_ms: 0)),
    ])
  let row =
    ProcRow(
      ..firing(id: 1, trigger:, casts: fired_spell, aim: spell_plan.AtHolder),
      spell: healing_fire,
      limit: spell_plan.ForLife(count: 60),
    )
  let healing =
    support.with_effects(
      spell: support.child(spell4_id: 250_303, base: 3),
      kinds: [spell_plan.HealEffect(heal(id: 1, delay_ms: 0))],
    )
  let #(plans, state) = holder_and_spells(procs: [row], spells: [healing])
  fires_in(
    spell4_id: fired_spell,
    steps: pressed_in_turn(
      plans:,
      state:,
      caster: healer(health: 100),
      chain: striking_chain(struck_of: fn(_) { [] }),
      bag: bag_of_base_3,
      presses: 1,
    ),
  )
}

/// A hit on creature 31 that arms the ticking damage of `periodic`, which the creature's
/// third life ends.
fn dotted() -> cast_state.Struck {
  cast_state.Hit(
    unit_id: 31,
    unit: cast_state.HitCreature(life: 3),
    descriptions: [blow(result: combat_result.Hit, killed: 0)],
    controls: [],
    armor_removed: 0,
    ticking: periodic(),
  )
}

/// The casts of three spells a press of the hitter starts, for a hit, a kill and a critical
/// row, when one go arms a ticking blow whose ticks land at 3000, 5000 (a critical) and
/// 7000 (a kill): the pressed hitter's, or the fired spell's, which goes twice (at 1000 and
/// 6000) and holds the ticks while live and while lingering.
fn ticks_fire(dot_is_fired dot_is_fired: Bool) -> List(Int) {
  let fired =
    Spell(
      ..cast_of_proc(spell4_id: fired_spell),
      method: spell_plan.Multiphase,
      phase_delays_ms: [0, 5000],
    )
  let rows = [
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 60),
      ),
      spell: fired,
    ),
    firing(
      id: 2,
      trigger: spell_plan.Kills,
      casts: 250_202,
      aim: spell_plan.AtOtherUnit,
    ),
    firing(
      id: 3,
      trigger: spell_plan.LandsCritical,
      casts: 250_203,
      aim: spell_plan.AtOtherUnit,
    ),
  ]
  let #(plans, state) =
    holder_and_spells(procs: rows, spells: [hitter(school: 2)])
  let struck_of = fn(asked: cast_state.GoAsked) {
    case asked.spell4_id == Spell4Id(hitter_spell4), asked.phase, dot_is_fired {
      True, _, True -> [plain_hit(unit_id: 31)]
      True, _, False -> [dotted()]
      False, 0, True -> [dotted()]
      False, 0, False -> [plain_hit(unit_id: 31)]
      False, _, _ -> []
    }
  }
  let chain =
    Chain(
      ..chain_of(struck_of:),
      tick_of: fn(ms) {
        case ms {
          5000 -> #(combat_result.Critical, 0)
          7000 -> #(combat_result.Hit, 1)
          _ -> #(combat_result.Hit, 0)
        }
      },
      fired: [fired_spell, 250_202, 250_203],
    )
  let steps =
    pressed_in_turn(
      plans:,
      state:,
      caster: planted_caster(),
      chain:,
      bag: bag_of_base_2,
      presses: 1,
    )
  [
    fires_in(spell4_id: fired_spell, steps:),
    fires_in(spell4_id: 250_202, steps:),
    fires_in(spell4_id: 250_203, steps:),
  ]
}

/// A go of the fired spell that the client's 0x801 ended while its round was open, answered
/// afterwards: the casts of the fired spell and of the spell its own held proc casts, and
/// whether the answer left an event pending. The fired spell goes twice and holds a proc, so
/// the cast lingers, or goes once and holds nothing, so the cast is gone.
fn cancelled_fire_answered(lingering lingering: Bool) -> List(Int) {
  let held_proc =
    spell_plan.ProcEffect(firing(
      id: 2,
      trigger: spell_plan.LandsHit,
      casts: 250_202,
      aim: spell_plan.AtHolder,
    ))
  let fired = case lingering {
    True ->
      support.with_effects(
        spell: Spell(
          ..cast_of_proc(spell4_id: fired_spell),
          method: spell_plan.Multiphase,
          phase_delays_ms: [0, 500],
        ),
        kinds: [held_proc],
      )
    False -> cast_of_proc(spell4_id: fired_spell)
  }
  let row =
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 60),
      ),
      spell: fired,
    )
  let #(plans, state) =
    holder_and_spells(procs: [row], spells: [hitter(school: 2)])
  let caster = planted_caster()
  let chain =
    Chain(
      ..striking_chain(struck_of: fn(_) { [plain_hit(unit_id: 31)] }),
      open: [fired_spell],
    )
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 1000,
    )
  let #(state, started) =
    chained(caster:, state:, effects: raw, at: 1000, chain:)
  let assert [cast_state.Strike(first)] = list.filter(started, is_strike)
    as "the fired cast asks for its first go"
  let cast_id =
    support.started_cast_id(effects: started, spell4_id: fired_spell)
  let #(state, asked, before) = case lingering {
    False -> #(state, first, started)
    True -> {
      let #(state, first_go) =
        went_hit(state:, caster:, asked: first, spell: Error(Nil), at: 1000)
      let #(state, answered) =
        support.then_procs(step: #(state, first_go), caster:, at: 1000)
      let assert [#(second_go, _)] =
        list.filter(support.started_timers(effects: started), fn(started) {
          started.1 == 500
        })
        as "the fire's start arms its second go, due 500 ms on"
      let #(state, asking) =
        support.fired_raw_as(caster:, state:, timer: second_go, at: 1500)
      let assert [cast_state.Strike(second)] = list.filter(asking, is_strike)
        as "the second go asks for its targets"
      #(state, second, list.append(started, list.append(answered, asking)))
    }
  }
  let assert Ok(#(state, _)) =
    cast.take(
      target_of: support.nothing_shown,
      cast: state,
      asked: intent_support.cancelled(body: support.cancel_body(
        cast_id:,
        reason: cast_result.SpellCancelled,
        bit: 1,
      )),
      caster:,
      plans:,
      now: support.at(ms: 1600),
    )
    as "the client ends the cast with reason 6 (opcode.0x801)"
  assert dict.has_key(state.lingering, cast_id) == lingering
    as "the cast lingers when it holds a proc, and is gone when it holds nothing"
  let #(state, going) =
    went_hit(state:, caster:, asked:, spell: Ok(fired), at: 1700)
  let pending = cast_proc.has_pending(cast: state)
  let #(_, late) = support.then_procs(step: #(state, going), caster:, at: 1700)
  let steps = [#(1000, before), #(1700, late)]
  [
    fires_in(spell4_id: fired_spell, steps:),
    fires_in(spell4_id: 250_202, steps:),
    pending_count(pending:),
  ]
}

/// The go asked, answered with a plain hit on creature 31 as the connection answers it: the
/// cast's flag as the go was asked and the go's spell as the areas name it (`spell`, which names
/// the hit's events when the cast is held no more), with no procs matched after it.
fn went_hit(
  state state: State,
  caster caster: Caster,
  asked asked: cast_state.GoAsked,
  spell spell: Result(Spell, Nil),
  at ms: Int,
) -> #(State, List(Effect)) {
  support.went_of_spell(
    cast: state,
    caster:,
    now: support.at(ms:),
    cast_id: asked.cast_id,
    phase: asked.phase,
    spell:,
    struck: [plain_hit(unit_id: 31)],
    fired: asked.fired,
  )
}

/// The casts of the spells other rows cast, for each event kind a fired go raises and the
/// pressed hitter's plain hit does not: a critical, a kill, magic damage, a finisher's
/// critical, a foe that deflects and a taunt landed (an immune unit's included).
fn other_kinds_of_a_fired_go() -> List(Int) {
  let taunt =
    strike_tell.ControlLanded(
      tell: crowd_control_support.holding(
        state: crowd_control_state.Taunt,
        duration_ms: 5000,
        instance_id: 1,
      ),
      ends_at_ms: lasts.EndsAtMs(ms: 6000),
      interrupted: None,
    )
  let rows = [
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 60),
      ),
      spell: Spell(..cast_of_proc(spell4_id: fired_spell), groups: [333]),
    ),
    firing(
      id: 2,
      trigger: spell_plan.LandsCritical,
      casts: 250_202,
      aim: spell_plan.AtOtherUnit,
    ),
    firing(
      id: 3,
      trigger: spell_plan.Kills,
      casts: 250_203,
      aim: spell_plan.AtOtherUnit,
    ),
    firing(
      id: 4,
      trigger: spell_plan.LandsMagicDamage,
      casts: 250_204,
      aim: spell_plan.AtOtherUnit,
    ),
    ProcRow(
      ..firing(
        id: 5,
        trigger: spell_plan.LandsFinisherCritical,
        casts: 250_205,
        aim: spell_plan.AtOtherUnit,
      ),
      filter: spell_plan.InGroup(group_id: 333),
    ),
    firing(
      id: 6,
      trigger: spell_plan.FoeDeflects,
      casts: 250_206,
      aim: spell_plan.AtOtherUnit,
    ),
    firing(
      id: 7,
      trigger: spell_plan.LandsTaunt,
      casts: 250_207,
      aim: spell_plan.AtOtherUnit,
    ),
  ]
  let strikes = [
    creature_hit(unit_id: 31, descriptions: [
      typed_blow_killing(
        result: combat_result.Critical,
        killed: 1,
        damage_type: damage_type.Magic,
      ),
    ]),
    cast_state.Deflected(unit_id: 32),
    controlling(unit_id: 33, tell: taunt.tell),
    cast_state.Immune(
      unit_id: 34,
      unit: support.first_life,
      controls: [taunt],
      armor_removed: 0,
      ticking: [],
    ),
  ]
  let #(plans, state) =
    holder_and_spells(procs: rows, spells: [hitter(school: 2)])
  let chain =
    Chain(
      ..chain_of(struck_of: fn(asked) {
        case asked.spell4_id == Spell4Id(hitter_spell4) {
          True -> [plain_hit(unit_id: 31)]
          False -> strikes
        }
      }),
      fired: [fired_spell, 250_202, 250_203, 250_204, 250_205, 250_206, 250_207],
    )
  let steps =
    pressed_in_turn(
      plans:,
      state:,
      caster: planted_caster(),
      chain:,
      bag: bag_of_base_2,
      presses: 1,
    )
  list.map(
    [
      fired_spell,
      250_202,
      250_203,
      250_204,
      250_205,
      250_206,
      250_207,
    ],
    fn(spell4_id) { fires_in(spell4_id:, steps:) },
  )
}

pub fn a_spell_a_proc_fired_raises_no_event_that_fires_a_proc_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Effects.effectType.14.chaining (a guess, the record's gap): the cast a proc fire
  // starts raises no event for any proc, its own row or another, so a press's one event
  // fires a row once. Each shape is a row of the client's (the comment above); the fired
  // spell's every go strikes what the press's does, and each of its inputs must leave nothing
  // pending before the procs are matched (`assert_quiet`).
  let hit = plain_hit(unit_id: 31)
  let hits = fn(_) { [hit] }
  let melee_fired = fn(row: ProcRow) {
    ProcRow(..row, spell: Spell(..row.spell, school: 1))
  }
  let life = fn(count) { spell_plan.ForLife(count:) }
  let critical =
    creature_hit(unit_id: 31, descriptions: [
      blow(result: combat_result.Critical, killed: 0),
    ])
  let killing =
    creature_hit(unit_id: 31, descriptions: [
      blow(result: combat_result.Hit, killed: 1),
    ])
  let child_in_333 = cast_of_proc(spell4_id: 250_401)
  let with_child =
    spell_plan.with_proxies(spell: hitter(school: 2), proxies: [
      spell_plan.Proxy(
        ability: None,
        period: None,
        effect_id: Spell4EffectsId(90_002),
        delay_ms: 0,
        phase_flags: -1,
        condition: Always,
        tag: spend.always,
        target: spell_plan.OnPrimaryTarget,
        spell: child_in_333,
        gains: [],
      ),
    ])
  let selects_only = fn(asked: cast_state.GoAsked) {
    case asked.spell4_id == Spell4Id(hitter_spell4) {
      True -> [creature_hit(unit_id: 31, descriptions: [])]
      False -> [hit]
    }
  }
  let rows = [
    #(
      "a hit, no filter, life 60 (rows 5407, 5413 to 5416)",
      fires_of(
        row: hit_row(trigger: spell_plan.LandsHit, limit: life(60)),
        pressed: hitter(school: 2),
        struck_of: hits,
        presses: 1,
      ),
      1,
    ),
    #(
      "a hit, life 1000",
      fires_of(
        row: hit_row(trigger: spell_plan.LandsHit, limit: life(1000)),
        pressed: hitter(school: 2),
        struck_of: hits,
        presses: 1,
      ),
      1,
    ),
    #(
      "a melee hit of a school 1 spell, life 60 (row 4393)",
      fires_of(
        row: melee_fired(hit_row(
          trigger: spell_plan.LandsMeleeHit,
          limit: life(60),
        )),
        pressed: hitter(school: 1),
        struck_of: hits,
        presses: 1,
      ),
      1,
    ),
    #(
      "a critical, life 60 (the kind 145 rows)",
      fires_of(
        row: hit_row(trigger: spell_plan.LandsCritical, limit: life(60)),
        pressed: hitter(school: 2),
        struck_of: fn(_) { [critical] },
        presses: 1,
      ),
      1,
    ),
    #(
      "a kill, life 6 (the eight kind 1 rows)",
      fires_of(
        row: hit_row(trigger: spell_plan.Kills, limit: life(6)),
        pressed: hitter(school: 2),
        struck_of: fn(_) { [killing] },
        presses: 1,
      ),
      1,
    ),
    #(
      "a hit, 100 in 500 ms (row 146708's limit)",
      fires_of(
        row: hit_row(
          trigger: spell_plan.LandsHit,
          limit: InWindow(window_ms: 500, count: 100),
        ),
        pressed: hitter(school: 2),
        struck_of: hits,
        presses: 1,
      ),
      1,
    ),
    #(
      "a hit, 1 in 500 ms (rows 208200 and 181627): the control, one with the rule and without it",
      fires_of(
        row: hit_row(
          trigger: spell_plan.LandsHit,
          limit: InWindow(window_ms: 500, count: 1),
        ),
        pressed: hitter(school: 2),
        struck_of: hits,
        presses: 1,
      ),
      1,
    ),
    #(
      "a heal, life 60 (14 kind 20 rows)",
      fires_of_a_heal(trigger: spell_plan.LandsHeal),
      1,
    ),
    #(
      "a heal received, life 60",
      fires_of_a_heal(trigger: spell_plan.ReceivesHeal),
      1,
    ),
    #(
      "two presses: the press's own events fire the row each time",
      fires_of(
        row: hit_row(trigger: spell_plan.LandsHit, limit: life(60)),
        pressed: hitter(school: 2),
        struck_of: hits,
        presses: 2,
      ),
      2,
    ),
    #(
      "a Proxy child of the press that strikes: the press's tree is not fired",
      fires_of(
        row: hit_row(trigger: spell_plan.LandsHit, limit: life(60)),
        pressed: with_child,
        struck_of: selects_only,
        presses: 1,
      ),
      1,
    ),
  ]
  let failures =
    list.filter(rows, fn(row) { row.1 != row.2 })
    |> list.map(fn(row) { #(row.0, row.1, row.2) })
  assert failures == []
    as "each row: its name, the casts started, the casts expected"
  // The rows that need a scene of their own: the casts each spell starts, in the order the
  // row names (the fired spell first), and for a go answered late whether an event was pending.
  let scenes = [
    #(
      "a fired spell's ticking blow, live and lingering, raises no hit, critical or kill",
      ticks_fire(dot_is_fired: True),
      [1, 0, 0],
    ),
    #(
      "the same blow armed by the press is the control: its ticks fire the hit row each time, the critical and the kill rows once",
      ticks_fire(dot_is_fired: False),
      [4, 1, 1],
    ),
    #(
      "a go of a fired cast that lingers, answered after the client's 0x801: nothing pending, nothing fired",
      cancelled_fire_answered(lingering: True),
      [1, 0, 0],
    ),
    #(
      "a go of a fired cast that is gone, answered after the client's 0x801: the same",
      cancelled_fire_answered(lingering: False),
      [1, 0, 0],
    ),
    #(
      "a fired go's critical, kill, magic damage, finisher critical, deflect and taunt (an immune unit's too) fire no row",
      other_kinds_of_a_fired_go(),
      [1, 0, 0, 0, 0, 0, 0],
    ),
    #(
      "a row that matches another row's fired spell does not fire for it",
      another_rows_fired_spell(),
      [1, 0],
    ),
    #(
      "a pressed cast of the fired spell in flight while the fired cast runs: the hitter's hit and the pressed cast's own hit each fire the row once, the fired go fires nothing",
      an_ordinary_cast_of_the_fired_spell(),
      [2],
    ),
    #(
      "a press queued behind a fired cast with a bar, started by the fired go that ends it, keeps its UsesAbility",
      press_queued_behind_a_fired_cast(ending: AtItsGo),
      [2, 0],
    ),
    #(
      "the same when the fired cast's last go ends it",
      press_queued_behind_a_fired_cast(ending: AtItsLastGo),
      [2, 0],
    ),
    #(
      "a delayed self-heal of the fired spell, its heal's timer first: it applies once, no heal event",
      delayed_heal_of_a_fired_spell(node_end_first: False),
      [1, 0, 0],
    ),
    #(
      "the same with the end of the node first",
      delayed_heal_of_a_fired_spell(node_end_first: True),
      [1, 0, 0],
    ),
    #(
      "a resource a fired cast's gain moves raises no ResourceCrosses",
      [
        resource_fires(
          trigger: spell_plan.ResourceCrosses,
          gate_id: 22_338,
          conditions: [#(71, 4, 6, 25), #(71, 6, 6, 75)],
          class_id: 1,
          slot: 1,
          from: 100.0,
          to: 300.0,
          fired: True,
        ),
      ],
      [0],
    ),
    #(
      "a fall of focus a fired cast makes raises no FocusDrops",
      [
        resource_fires(
          trigger: spell_plan.FocusDrops,
          gate_id: 39_625,
          conditions: [#(71, 6, 15, 15)],
          class_id: 7,
          slot: class_resource.focus_slot,
          from: 1000.0,
          to: 100.0,
          fired: False,
        ),
        resource_fires(
          trigger: spell_plan.FocusDrops,
          gate_id: 39_625,
          conditions: [#(71, 6, 15, 15)],
          class_id: 7,
          slot: class_resource.focus_slot,
          from: 1000.0,
          to: 100.0,
          fired: True,
        ),
      ],
      [1, 0],
    ),
    #(
      "a fall of the suit power a fired cast's gain makes raises no SuitPowerDrops",
      [
        resource_fires(
          trigger: spell_plan.SuitPowerDrops,
          gate_id: 31_382,
          conditions: [#(71, 5, 8, 30)],
          class_id: 5,
          slot: 3,
          from: 40.0,
          to: 20.0,
          fired: True,
        ),
      ],
      [0],
    ),
  ]
  let failures =
    list.filter(scenes, fn(scene) { scene.1 != scene.2 })
    |> list.map(fn(scene) { #(scene.0, scene.1, scene.2) })
  assert failures == []
    as "each scene: its name, the counts started, the counts expected"
}

/// The casts the pressed hitter's hit starts of the fired spell (a row A) and of another
/// spell (a row B, a hit of a spell in group 600, which the fired spell is in and the hitter
/// is not): B would fire for the fired spell's hit and for nothing else.
fn another_rows_fired_spell() -> List(Int) {
  let fires_fired =
    hit_row(trigger: spell_plan.LandsHit, limit: spell_plan.ForLife(count: 60))
  let fires_fired =
    ProcRow(..fires_fired, spell: Spell(..fires_fired.spell, groups: [600]))
  let matches_fired =
    ProcRow(
      ..firing(
        id: 2,
        trigger: spell_plan.LandsHit,
        casts: 250_202,
        aim: spell_plan.AtOtherUnit,
      ),
      filter: spell_plan.InGroup(group_id: 600),
    )
  let #(plans, state) =
    holder_and_spells(procs: [fires_fired, matches_fired], spells: [
      hitter(school: 2),
    ])
  let steps =
    pressed_in_turn(
      plans:,
      state:,
      caster: planted_caster(),
      chain: Chain(
        ..striking_chain(struck_of: fn(_) { [plain_hit(unit_id: 31)] }),
        fired: [fired_spell, 250_202],
      ),
      bag: bag_of_base_2,
      presses: 1,
    )
  [
    fires_in(spell4_id: fired_spell, steps:),
    fires_in(spell4_id: 250_202, steps:),
  ]
}

/// How the fired cast a press waits behind ends: at its own go, or at its last go (a
/// Multiphase spell's, whose end is `finish_or_linger`). A channel's finish timer cannot
/// start a queued press: a press over a current channel is not held.
type Ending {
  AtItsGo
  AtItsLastGo
}

/// The casts the UsesAbility row starts and 1 when the press is still queued at the end
/// (a press's own start is a 0x7fd, which no spell count tells from another), when a press
/// is made while a fired cast with a cast bar is the caster's current cast (the
/// press waits for it) and the fired cast's input ends it, which starts the press. The press
/// is the player's own: its `UsesAbility` fires the row, the fired cast's hit fires nothing.
fn press_queued_behind_a_fired_cast(ending ending: Ending) -> List(Int) {
  let barred =
    Spell(
      ..cast_of_proc(spell4_id: fired_spell),
      cast_bar: spell_plan.ShowsCastBar,
      cast_time_ms: 1000,
    )
  let fired = case ending {
    AtItsGo -> barred
    AtItsLastGo ->
      Spell(..barred, method: spell_plan.Multiphase, phase_delays_ms: [
        500,
        1000,
      ])
  }
  let rows = [
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 1),
      ),
      spell: fired,
    ),
    firing(
      id: 2,
      trigger: spell_plan.UsesAbility,
      casts: 250_202,
      aim: spell_plan.AtHolder,
    ),
  ]
  let queued = support.child(spell4_id: 250_303, base: 3)
  let #(plans, state) =
    holder_and_spells(procs: rows, spells: [hitter(school: 2), queued])
  let caster = planted_caster()
  let chain = chain_of(struck_of: fn(_) { [plain_hit(unit_id: 31)] })
  let #(state, first) =
    pressed_chained(
      plans:,
      state:,
      caster:,
      chain:,
      bag: bag_of_base_2,
      at: 1000,
    )
  let #(state, second) =
    pressed_chained(
      plans:,
      state:,
      caster:,
      chain:,
      bag: bag_of_base_3,
      at: 1700,
    )
  assert option.is_some(state.held) as "the press waits for the fired cast"
  let #(state, later) =
    chain_drained(
      caster:,
      state:,
      pending: list.append(
        support.due_of(effects: first, now_ms: 1000),
        support.due_of(effects: second, now_ms: 1700),
      ),
      chain:,
      until: 10_000,
    )
  let steps = [#(1000, first), #(1700, second), ..later]
  [
    fires_in(spell4_id: 250_202, steps:),
    pending_count(pending: option.is_some(state.held)),
  ]
}

/// The fired casts started when the player's own cast of the fired spell (shown a cast bar
/// when pressed; its own start is a 0x7fd, not counted) is in flight while the fired cast of it
/// runs: the hitter's hit fires one, the fired go at 2000 fires none, and the in-flight cast's
/// go at 2500 fires one.
fn an_ordinary_cast_of_the_fired_spell() -> List(Int) {
  let ability =
    Spell(
      ..cast_of_proc(spell4_id: fired_spell),
      spell4_base_id: Spell4BaseId(3),
      cast_bar: spell_plan.ShowsWhenPressed,
      cast_time_ms: 1000,
    )
  let row =
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 60),
      ),
      spell: ability,
    )
  let #(plans, state) =
    holder_and_spells(procs: [row], spells: [hitter(school: 2), ability])
  let caster = planted_caster()
  let chain = chain_of(struck_of: fn(_) { [plain_hit(unit_id: 31)] })
  let #(state, first) =
    pressed_chained(
      plans:,
      state:,
      caster:,
      chain:,
      bag: bag_of_base_2,
      at: 1000,
    )
  let #(state, second) =
    pressed_chained(
      plans:,
      state:,
      caster:,
      chain:,
      bag: bag_of_base_3,
      at: 1500,
    )
  let #(_, later) =
    chain_drained(
      caster:,
      state:,
      pending: list.append(
        support.due_of(effects: first, now_ms: 1000),
        support.due_of(effects: second, now_ms: 1500),
      ),
      chain:,
      until: 10_000,
    )
  let steps = [#(1000, first), #(1500, second), ..later]
  [fires_in(spell4_id: fired_spell, steps:)]
}

pub fn a_gain_a_go_makes_carries_whether_its_cast_is_fired_test() -> Nil {
  use <- owned_test.run(10_000)
  // The connection turns a `Gain` into a `ResourceMoved` with the same flag
  // (`connection/resource.gained`), so the flag is what keeps a fired cast's move from firing
  // a resource row.
  let gaining = fn(id) {
    support.with_effects(spell: cast_of_proc(spell4_id: fired_spell), kinds: [
      spell_plan.GainEffect(spell_plan.Gain(
        effect_id: Spell4EffectsId(id),
        gift: spell_plan.SlotPoints(slot: 1, points: 1),
        phase_flags: 1,
        condition: Always,
        tag: spend.always,
      )),
    ])
  }
  let row =
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 1),
      ),
      spell: gaining(1),
    )
  let pressed_gainer =
    Spell(
      ..gaining(2),
      spell4_id: Spell4Id(250_303),
      spell4_base_id: Spell4BaseId(3),
    )
  let #(plans, state) =
    holder_and_spells(procs: [row], spells: [hitter(school: 2), pressed_gainer])
  let caster = planted_caster()
  let chain = chain_of(struck_of: fn(_) { [plain_hit(unit_id: 31)] })
  let flags = fn(steps: List(#(Int, List(Effect)))) {
    list.flat_map(steps, fn(step) {
      list.filter_map(step.1, fn(effect) {
        case effect {
          cast_state.Gain(fired:, ..) -> Ok(fired)
          _ -> Error(Nil)
        }
      })
    })
  }
  let #(state, fired) =
    pressed_through(
      plans:,
      state:,
      caster:,
      chain:,
      bag: bag_of_base_2,
      at: 1000,
    )
  assert flags(fired) == [True]
    as "the gain of the cast the proc fired is fired"
  let #(_, pressed) =
    pressed_through(
      plans:,
      state:,
      caster:,
      chain:,
      bag: bag_of_base_3,
      at: 3000,
    )
  assert flags(pressed) == [False] as "the gain of a pressed cast is not"
}

/// How many casts of the fired spell the presses of `pressed` start when the holder holds
/// `row` and the steps are answered as `chain` says.
fn fires_with(
  row row: ProcRow,
  pressed pressed: Spell,
  chain chain: Chain,
  presses presses: Int,
) -> Int {
  let #(plans, state) = holder_and_spells(procs: [row], spells: [pressed])
  fires_in(
    spell4_id: fired_spell,
    steps: pressed_in_turn(
      plans:,
      state:,
      caster: planted_caster(),
      chain:,
      bag: bag_of_base_2,
      presses:,
    ),
  )
}

/// A Proxy row that casts `named` on `target`, after `delay_ms`, once or at each tick of
/// `period`.
fn proxy_of(
  named named: Spell,
  target target: spell_plan.ProxyTarget,
  delay_ms delay_ms: Int,
  period period: option.Option(spell_plan.Periodic),
) -> spell_plan.Proxy {
  spell_plan.Proxy(
    ability: None,
    period:,
    effect_id: Spell4EffectsId(90_002),
    delay_ms:,
    phase_flags: -1,
    condition: Always,
    tag: spend.always,
    target:,
    spell: named,
    gains: [],
  )
}

pub fn a_heal_over_time_a_proc_fired_does_not_refire_its_row_at_each_tick_test() -> Nil {
  use <- owned_test.run(10_000)
  // Rows 135358 and 135362 (kind 20, 1 in 1000 ms) fire a Savior heal over 4000 ms. The fired
  // spell heals the caster at the go and at each of three ticks 2000 ms apart; none of them is
  // a heal that fires the row again, so it fires for the press's heal alone, though the window
  // reopens at each tick.
  let hot =
    support.with_effects(spell: cast_of_proc(spell4_id: fired_spell), kinds: [
      spell_plan.HealEffect(ticking_heal(id: 7)),
    ])
  let row =
    ProcRow(
      ..firing(
        id: 1,
        trigger: spell_plan.LandsHeal,
        casts: fired_spell,
        aim: spell_plan.AtHolder,
      ),
      spell: hot,
      limit: InWindow(window_ms: 1000, count: 1),
    )
  let healing =
    support.with_effects(
      spell: support.child(spell4_id: 250_303, base: 3),
      kinds: [spell_plan.HealEffect(heal(id: 1, delay_ms: 0))],
    )
  let #(plans, state) = holder_and_spells(procs: [row], spells: [healing])
  let caster = healer(health: 500)
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_3,
      target: 0,
      at: 1000,
    )
  let #(state, effects) = answered(caster:, state:, effects: raw, at: 1000)
  let #(_, later) =
    support.run_timers_finding_striking(
      caster:,
      state:,
      effects:,
      from_ms: 1000,
      until_ms: 61_000,
      units: dict.new(),
      found_by: fn(_) { [] },
      struck_by: fn(_, _) { [] },
    )
  let steps = [
    #(1000, effects),
    ..list.map(later, fn(step) { #(step.at_ms, step.effects) })
  ]
  assert fires_in(spell4_id: fired_spell, steps:) == 1
    as "the fired spell starts once, for the press's heal"
  assert list.count(list.flat_map(steps, fn(step) { step.1 }), fn(effect) {
      case effect {
        cast_state.CasterChangeStarts(change: cast_state.Heal(..), ..) -> True
        _ -> False
      }
    })
    == 4
    as "the heals applied are the press's and the three ticks of the fired spell's"
}

pub fn a_proxy_child_a_tick_child_and_a_delayed_child_of_a_fired_spell_are_fired_too_test() -> Nil {
  use <- owned_test.run(10_000)
  // Rows 79096 (kind 12, life 60, fires 54223) and 106423 (100 ms, 10, fires 45575) chain only
  // through a child of the fired spell; Proxy 208248 in Spell4 70984 has a delayTime of 3,000.
  // The row is a hit with no filter and life 60, and every cast strikes: it fires once.
  let child = cast_of_proc(spell4_id: 250_401)
  let grandchild = cast_of_proc(spell4_id: 250_402)
  let two_ticks =
    ticking.Schedule(
      delay_ms: 0,
      tick_ms: 1000,
      duration_ms: 2000,
      count: ticking.Ticks(2),
    )
  let periodic_proxy = fn(target) {
    proxy_of(
      named: child,
      target:,
      delay_ms: 0,
      period: Some(
        spell_plan.Periodic(schedule: two_ticks, persistence: None, at_go: []),
      ),
    )
  }
  let delayed_below_child =
    spell_plan.with_proxies(spell: child, proxies: [
      proxy_of(
        named: grandchild,
        target: spell_plan.OnCaster,
        delay_ms: 500,
        period: None,
      ),
    ])
  let holding_proxy = fn(proxy) {
    spell_plan.with_proxies(
      spell: cast_of_proc(spell4_id: fired_spell),
      proxies: [
        proxy,
      ],
    )
  }
  let rows = [
    #(
      "a Proxy whose child strikes at once",
      holding_proxy(proxy_of(
        named: child,
        target: spell_plan.OnCaster,
        delay_ms: 0,
        period: None,
      )),
    ),
    #(
      "a Proxy delayed 500 ms: the timer carries the flag",
      holding_proxy(proxy_of(
        named: child,
        target: spell_plan.OnCaster,
        delay_ms: 500,
        period: None,
      )),
    ),
    #(
      "a periodic Proxy whose direct tick child strikes",
      holding_proxy(periodic_proxy(spell_plan.OnCaster)),
    ),
    #(
      "a periodic Proxy whose area-selected child strikes",
      holding_proxy(periodic_proxy(spell_plan.OnEachStruck)),
    ),
    #(
      "a child whose own delayed Proxy's timer fires after the child has ended",
      holding_proxy(proxy_of(
        named: delayed_below_child,
        target: spell_plan.OnCaster,
        delay_ms: 0,
        period: None,
      )),
    ),
  ]
  let chain =
    Chain(
      ..striking_chain(struck_of: fn(_) { [plain_hit(unit_id: 31)] }),
      found_by: fn(_) { [31] },
      fired: [fired_spell, 250_401, 250_402],
    )
  let failures =
    list.filter_map(rows, fn(row) {
      let fires =
        fires_with(
          row: ProcRow(
            ..hit_row(
              trigger: spell_plan.LandsHit,
              limit: spell_plan.ForLife(count: 60),
            ),
            spell: row.1,
          ),
          pressed: hitter(school: 2),
          chain:,
          presses: 1,
        )
      case fires == 1 {
        True -> Error(Nil)
        False -> Ok(#(row.0, fires))
      }
    })
  assert failures == [] as "each row fires once: its name and the casts started"
}

pub fn a_fire_with_a_delay_and_a_fire_for_an_ally_are_fired_too_test() -> Nil {
  use <- owned_test.run(10_000)
  // 27 of the 3,498 Proc rows have a delayTime (`Spell4Effects.effectType.14.lifetime`): the
  // cast starts when `ProcDue` fires, and is as fired as one that starts at the event.
  let row =
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 60),
      ),
      delay_ms: 500,
    )
  assert fires_with(
      row:,
      pressed: hitter(school: 2),
      chain: striking_chain(struck_of: fn(_) { [plain_hit(unit_id: 31)] }),
      presses: 1,
    )
    == 1
    as "the delayed fire's own hit fires nothing"
  // Rows 86457 and 139830 are held on an ally (`spell_plan_proc_test.gleam` reads them): the
  // cast the ally's own blow fires is fired. No event of that cast can reach the entry held
  // on the ally (an ally's entry matches the ally's events alone, `proc_draws_needed`), so the
  // flag, not a count, shows it.
  let #(state, caster) = item_cast_holding_a_proc_on_an_ally()
  let blow =
    proc_event.Event(
      trigger: spell_plan.TakesDamage,
      other_unit: Some(31),
      spell: Some(attack(groups: [])),
      holder: None,
    )
  let #(state, _) =
    cast.procs_fire(
      cast: cast.ally_events_raised(cast: state, unit_id: 40, events: [blow]),
      caster:,
      now: support.at(ms: 2000),
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.new(),
      draws: [0],
      rolls: [],
    )
  assert list.map(dict.values(state.casts), fn(live) { live.fired }) == [True]
    as "the one cast the ally's entry started is fired"
}

/// The heals a fired spell's delayed self-heal applies and the casts the rows for a heal
/// landed and a heal received start, when its two timers (the heal's start and the end of its
/// node, both due 500 ms after the go) are delivered in this order, and whether either timer's
/// input left an event pending. A heal whose cast is removed before it lands has no input
/// left to test: removing the cast ends its effects (`effects_ended`), which cancels the
/// heal's timer (`pending_heals_cancelled`), so no heal timer fires and no event can be raised.
fn delayed_heal_of_a_fired_spell(
  node_end_first node_end_first: Bool,
) -> List(Int) {
  let fired =
    support.with_effects(spell: cast_of_proc(spell4_id: fired_spell), kinds: [
      spell_plan.HealEffect(heal(id: 7, delay_ms: 500)),
    ])
  let rows = [
    ProcRow(
      ..hit_row(
        trigger: spell_plan.LandsHit,
        limit: spell_plan.ForLife(count: 60),
      ),
      spell: fired,
    ),
    firing(
      id: 2,
      trigger: spell_plan.LandsHeal,
      casts: 250_202,
      aim: spell_plan.AtHolder,
    ),
    firing(
      id: 3,
      trigger: spell_plan.ReceivesHeal,
      casts: 250_203,
      aim: spell_plan.AtHolder,
    ),
  ]
  let #(plans, state) =
    holder_and_spells(procs: rows, spells: [hitter(school: 2)])
  let caster = planted_caster()
  let chain =
    Chain(
      ..striking_chain(struck_of: fn(_) { [plain_hit(unit_id: 31)] }),
      fired: [fired_spell, 250_202, 250_203],
    )
  let #(state, raw) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: bag_of_base_2,
      target: 0,
      at: 1000,
    )
  let #(state, first) = chained(caster:, state:, effects: raw, at: 1000, chain:)
  let fired_cast =
    support.started_cast_id(effects: first, spell4_id: fired_spell)
  let timer_of = fn(matching) {
    let assert [timer] = support.timers_matching(state:, matching:)
      as "the fired spell's go armed one such timer"
    timer
  }
  let heal_timer =
    timer_of(fn(due) {
      case due {
        cast_state.ModifierStart(..) -> True
        _ -> False
      }
    })
  let end_timer =
    timer_of(fn(due) {
      case due {
        cast_state.NodesEnd(cast_id:) -> cast_id == fired_cast
        _ -> False
      }
    })
  let order = case node_end_first {
    True -> [end_timer, heal_timer]
    False -> [heal_timer, end_timer]
  }
  let #(_, steps, pending) =
    list.fold(order, #(state, [#(1000, first)], False), fn(so_far, timer) {
      let #(state, steps, pending) = so_far
      let #(state, effects) =
        cast.timer_fired(
          cast: state,
          timer:,
          caster:,
          now: support.at(ms: 1500),
          heal_rolls: [],
        )
      let pending = pending || cast_proc.has_pending(cast: state)
      let #(state, effects) =
        support.then_procs(step: #(state, effects), caster:, at: 1500)
      #(state, list.append(steps, [#(1500, effects)]), pending)
    })
  [
    list.count(list.flat_map(steps, fn(step) { step.1 }), fn(effect) {
      case effect {
        cast_state.CasterChangeStarts(change: cast_state.Heal(..), ..) -> True
        _ -> False
      }
    }),
    fires_in(spell4_id: 250_202, steps:) + fires_in(spell4_id: 250_203, steps:),
    pending_count(pending:),
  ]
}

/// The Proc rows of these kinds (`Spell4Effects.effectType.14.dataBits00`) that the plan holds
/// as an ability's rows, by effect id, each as the plan reads it with its fired spell's tree.
fn real_proc_rows(
  tables tables: table_store.Tables,
  kinds kinds: List(Int),
) -> List(ProcRow) {
  let sources = spell_plan.sources_of(tables:)
  spell4_effects.all(tables)
  |> list.filter(fn(effect) {
    effect.effect_type == 14 && list.contains(kinds, effect.data_bits00)
  })
  |> list.filter_map(fn(effect) {
    use spell <- result.try(result.replace_error(
      spell_plan.ability_alone(tables:, sources:, spell4_id: effect.spell_id),
      Nil,
    ))
    spell_plan.tree_started_with_alternate(spell:)
    |> list.flat_map(fn(started) {
      spell_plan.payloads(spell: started.0, as_kind: spell_plan.as_proc)
    })
    |> list.find(fn(row) { row.effect_id.value == effect.id })
  })
}

/// Whether the row has no gate and a chance of 1.0, so one event fires it for sure.
fn ungated(row row: ProcRow) -> Bool {
  row.event_gate == None && row.holder_gate == None && row.chance == 1.0
}

/// A spell the row's own filter passes, as an event names it.
fn passing_filter(
  filter filter: spell_plan.ProcFilter,
) -> proc_event.EventSpell {
  let any =
    proc_event.EventSpell(
      spell4_id: Spell4Id(hitter_spell4),
      spell4_base_id: Spell4BaseId(2),
      groups: [],
      school: 2,
    )
  case filter {
    spell_plan.AnySpell -> any
    spell_plan.InGroup(group_id:) ->
      proc_event.EventSpell(..any, groups: [group_id])
    spell_plan.OneSpell(spell4_id:) -> proc_event.EventSpell(..any, spell4_id:)
    spell_plan.OfBase(spell4_base_id:) ->
      proc_event.EventSpell(..any, spell4_base_id:)
  }
}

/// How many casts of the row's fired spell one event of the row's kind starts, when the holder
/// holds the row (its life and phases planted as the Stalker's passive holds a row) and every go
/// of the fired spell strikes a critical kill and heals the caster with every heal row of its
/// spell, and its ticks run for 60 s.
fn real_row_fires(row row: ProcRow) -> Int {
  let held =
    ProcRow(
      ..row,
      phase_flags: -1,
      row: LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
      condition: Always,
      tag: spend.always,
    )
  let #(_, state) = holder_and_spells(procs: [held], spells: [])
  let caster = planted_caster()
  let event =
    proc_event.Event(
      trigger: held.trigger,
      other_unit: Some(31),
      spell: Some(passing_filter(filter: held.filter)),
      holder: None,
    )
  let #(state, first) =
    support.then_procs(
      step: #(cast_state.State(..state, pending: [event]), []),
      caster:,
      at: 1000,
    )
  let fired = held.spell.spell4_id.value
  let heals_of = fn(spell4_id: Spell4Id) {
    spell_plan.tree_started_with_alternate(spell: held.spell)
    |> list.filter(fn(started) { started.0.spell4_id == spell4_id })
    |> list.flat_map(fn(started) {
      spell_plan.payloads(spell: started.0, as_kind: spell_plan.as_heal)
      |> list.map(fn(heal) { heal.effect_id })
    })
    |> list.unique
  }
  let chain =
    Chain(
      ..chain_of(struck_of: fn(asked) {
        let blow =
          creature_hit(unit_id: 31, descriptions: [
            blow(result: combat_result.Critical, killed: 1),
          ])
        case heals_of(asked.spell4_id) {
          [] -> [blow]
          heals -> [
            blow,
            cast_state.Hit(
              unit_id: 7,
              unit: cast_state.HitCaster(heals:),
              descriptions: [],
              controls: [],
              armor_removed: 0,
              ticking: [],
            ),
          ]
        }
      }),
      fired: [fired],
    )
  let #(state, answered) =
    chained(caster:, state:, effects: first, at: 1000, chain:)
  let #(_, steps) =
    chain_loop(
      caster:,
      state:,
      first: answered,
      at: 1000,
      chain:,
      until: 61_000,
    )
  fires_in(spell4_id: fired, steps:)
}

pub fn real_rows_of_the_six_chaining_kinds_fire_once_for_one_event_test() -> Nil {
  // deadline: 4 s measured on a quiet machine, 60 s for a loaded one: it holds every Proc row of six kinds the plan reads (several hundred), each run for 60 s of driven clock
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  // Every Proc row of kinds 12, 13, 1, 20, 145 and 147 (a hit, a melee hit, a kill, a heal, a
  // critical, a critical heal) that the plan holds as an ability's, those whose fired spell's
  // tree could chain (a damage or heal row the row's filter passes) among them, with the fired
  // spell's real tree: one event
  // of its kind, which its own filter passes, fires it once at most (a gate it fails or a chance
  // below 1.0 may stop it) and exactly once when it has no gate and a chance of 1.0, so the test
  // cannot pass by firing nothing. A fired spell raises no event for any proc
  // (`Spell4Effects.effectType.14.chaining`). Every go of the fired spell also heals the caster
  // with each heal row of its own spell (a planted `HitCaster`), so a kind 20 row whose fired
  // spell heals is one a looping `LandsHeal` or `ReceivesHeal` would fire again; a kind 20 row
  // whose fired spell holds no heal, and a ticking heal aimed at another unit, raise no heal
  // event here. Kind 147 is never raised by the fired spell's heal (`LandsCriticalHeal` is
  // raised by no go), so its rows are fired by the planted event alone.
  let tables = client_tables.shared()
  let rows = real_proc_rows(tables:, kinds: [12, 13, 1, 20, 145, 147])
  assert rows != [] as "the plan holds rows of the kinds"
  assert list.any(rows, ungated) as "some row has no gate and a chance of 1.0"
  let failures =
    list.filter_map(rows, fn(row) {
      let fires = real_row_fires(row:)
      case fires > 1 || { ungated(row:) && fires != 1 } {
        True -> Ok(#(row.effect_id.value, ungated(row:), fires))
        False -> Error(Nil)
      }
    })
  assert failures == []
    as "each row: its effect id, whether it has no gate and a chance of 1.0, the casts started"
}

/// The times a step writes a 0x247 of type 15, a drain's blow.
fn drains_logged_at(steps steps: List(#(Int, List(Effect)))) -> List(Int) {
  list.flat_map(steps, fn(step) {
    support.frames_of(message_id: combat_log.message_id, effects: step.1)
    |> list.filter_map(fn(frame) {
      case combat_log.decode(frame.body) {
        Ok(combat_log.CombatLog(entry: combat_log_entry.Transference(..))) ->
          Ok(step.0)
        _ -> Error(Nil)
      }
    })
  })
}

pub fn a_delayed_drain_raises_the_events_of_its_cast_after_the_cast_ended_test() -> Nil {
  use <- owned_test.run(60_000)
  let drain =
    spell_plan.Drain(
      effect_id: Spell4EffectsId(1),
      counts: spell_plan.HealthPart,
      restores: effect_kind.Health,
      share: 1.0,
    )
  // A heal row that answers only the heals of one spell, so the event names it.
  let heals_of = fn(spell4_id) {
    ProcRow(
      ..firing(
        id: 1,
        trigger: spell_plan.LandsHeal,
        casts: 250_201,
        aim: spell_plan.AtHolder,
      ),
      filter: spell_plan.OneSpell(spell4_id: Spell4Id(spell4_id)),
    )
  }
  let drainer =
    spell_plan.Spell(..support.child(spell4_id: 250_303, base: 3), drains: [
      drain,
    ])
  // The same drain in a cast that a use of the plain ability fires.
  let fires_a_drainer =
    ProcRow(
      ..firing(
        id: 2,
        trigger: spell_plan.UsesAbility,
        casts: 250_305,
        aim: spell_plan.AtHolder,
      ),
      spell: spell_plan.Spell(..cast_of_proc(spell4_id: 250_305), drains: [
        drain,
      ]),
    )
  let plain = support.child(spell4_id: 250_304, base: 3)
  let drained =
    support.hit_with(
      unit_id: 31,
      unit: cast_state.HitCreature(life: 3),
      descriptions: [
        hit.Description(
          ..blow(result: combat_result.Hit, killed: 0),
          spell4_effects_id: 1,
          delay_ms: 200,
        ),
      ],
      controls: [],
      ticking: [],
    )
  let chain =
    Chain(
      ..chain_of(struck_of: fn(asked: cast_state.GoAsked) {
        case asked.spell4_id.value {
          250_303 | 250_305 -> [drained]
          _ -> []
        }
      }),
      fired: [250_305],
    )
  let rows = [
    #("a pressed cast", drainer, [heals_of(250_303)], [1200]),
    #("a fired cast", plain, [heals_of(250_305), fires_a_drainer], []),
  ]
  list.each(rows, fn(case_) {
    let #(name, spell, procs, fires_at) = case_
    let #(plans, state) = holder_and_spells(procs:, spells: [spell])
    let #(_, steps) =
      pressed_through(
        plans:,
        state:,
        caster: healer(health: 500),
        chain:,
        bag: bag_of_base_3,
        at: 1000,
      )
    assert drains_logged_at(steps:) == [1200]
      as { name <> ": the drain lands after its row's delay, the cast over" }
    assert started_when(spell4_id: 250_201, steps:) == fires_at
      as {
        name
        <> ": the delayed heal raises its events with the cast's spell, and a fired cast raises none"
      }
  })
}
