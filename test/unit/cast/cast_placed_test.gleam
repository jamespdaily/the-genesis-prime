//// A 0x9b press casts an ability at a point placed on the ground (`genesis_prime/unit/cast/cast`,
//// `genesis_prime/unit/cast/press`), on a clock the test drives. Expected values come from
//// these places.
//// - `opcode.0x9b`: the client sends a cast id, a bag index and a point, no target, for a
////   spell of Spell4TargetMechanics targetType 4 (`CheckCastTarget` 0x14039a040 picks the
////   message by that type).
//// - `0x14053a210.held_position` and `opcode.0x7fd`: the client draws a placed cast at the
////   position its cast record holds, which the server's 0x7fd or 0x7ff gives.
//// - Spell4 39134 (Voidspring, Spell4Base 23481, tier 1) and 47600 (its Spell Surge form).
//// - Spell4Effects 85646 and TelegraphDamage 2116: Voidspring's field is a Proxy child whose
////   hit area of radius 10 sits at the position the cast holds.
//// The planted ability of base 3 (bag index 11) stands in where no client row has a case.

import connection/intent_support
import genesis_prime/data/message/cast_ability_at_point.{CastAbilityAtPoint}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_default_attack.{ClientDefaultAttack}
import genesis_prime/data/message/float32
import genesis_prime/data/message/spell_position.{type SpellPosition}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId, Spell4Id}
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_combat.{Attackable}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{type Plans, type Spell, Spell}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/spell/ticking
import genesis_prime/shared/unit/unit_news.{CastStarted}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/spell/class_attack
import genesis_prime/unit/spell/strike
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/client_tables
import support/fixture_tables
import support/place_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support
import unitest

/// The bag index of base 3, the planted ground ability.
const ground_bag = 11

/// The bag index of base 1, a planted ability cast at the caster.
const other_bag = 8

const child_spell4_id = 71_371

/// Two points within the planted ability's 35 m of where `support.caster` stands, at heights
/// unlike its own.
const spot = #(4610.5, -3.5, 495.0)

const other_spot = #(4601.5, -6.0, 501.0)

/// Where the caster walks to once it has pressed.
const walked_to = #(4606.5, -7.5, 494.5)

/// The position the client is told for these coordinates.
fn at(point: #(Float, Float, Float)) -> SpellPosition {
  let #(x, y, z) = point
  telegraph_entries.position_of(place: place_support.at(
    world_id: 3460,
    world_zone_id: 6009,
    x:,
    y:,
    z:,
  ))
}

/// Where `support.caster` stands.
fn stands() -> SpellPosition {
  telegraph_entries.position_of(place: support.caster().place)
}

fn walked() -> Caster {
  let #(x, y, z) = walked_to
  support.standing_at(caster: support.caster(), x:, y:, z:)
}

/// A planted ability placed on the ground.
fn ground(spell4_id spell4_id: Int, base base: Int) -> Spell {
  Spell(
    ..support.child(spell4_id:, base:),
    targeting: target_mechanic.Targeting(
      kind: target_mechanic.Ground,
      mechanics_flags: 0,
      valid_targets: 0,
    ),
  )
}

fn planted() -> Spell {
  ground(spell4_id: 90_100, base: 3)
}

fn child() -> Spell {
  support.child(spell4_id: child_spell4_id, base: child_spell4_id)
}

/// The 0x9b of these values.
fn asked(
  cast_id cast_id: Int,
  bag bag: Int,
  point point: #(Float, Float, Float),
) -> intent_unit.Cast {
  let #(x, y, z) = point
  intent_unit.PressedAtPoint(press: CastAbilityAtPoint(
    client_cast_id: cast_id,
    bag_index: bag,
    x: float32.to_bits(x),
    y: float32.to_bits(y),
    z: float32.to_bits(z),
  ))
}

/// A cast message taken at the time, with the procs it fires, its goes not yet answered.
fn taken(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  asked asked: intent_unit.Cast,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  case
    cast.take(
      target_of: support.creature_in_sight,
      cast: state,
      asked:,
      caster:,
      plans:,
      now: support.at(ms:),
    )
  {
    Ok(step) -> Ok(support.then_procs(step:, caster:, at: ms))
    Error(refusal) -> Error(refusal)
  }
}

/// The same for a message that must be taken, each go answered as a round that struck nobody.
fn answered(
  plans plans: Plans,
  state state: State,
  caster caster: Caster,
  asked asked: intent_unit.Cast,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(#(state, effects)) =
    taken(plans:, state:, caster:, asked:, at: ms)
    as "the message is taken"
  support.answered_as(caster:, state:, effects:, at: ms, struck: [], rolls: [])
}

/// Every effect of the timers the step started, fired up to the time.
fn fired_after(
  caster caster: Caster,
  state state: State,
  effects effects: List(Effect),
  from from: Int,
  until until: Int,
) -> #(State, List(Effect)) {
  let #(state, fired) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: from,
      until_ms: until,
    )
  #(state, list.flat_map(fired, fn(step) { step.1 }))
}

fn confirmed_at(effects: List(Effect)) -> List(SpellPosition) {
  list.map(support.confirmed_in(effects:), fn(confirmed) { confirmed.position })
}

/// Where each 0x7ff of this spell puts it.
fn starts_at(
  effects: List(Effect),
  spell4_id spell4_id: Int,
) -> List(SpellPosition) {
  list.filter_map(support.started_in(effects:), fn(started) {
    case started.spell4_id == spell4_id {
      True -> Ok(started.position)
      False -> Error(Nil)
    }
  })
}

/// The spell and position each observer is told a press started.
fn told_started(effects: List(Effect)) -> List(#(Int, SpellPosition)) {
  list.filter_map(support.tells(effects:), fn(news) {
    case news {
      CastStarted(start:) -> Ok(#(start.spell4_id, start.position))
      _ -> Error(Nil)
    }
  })
}

fn destinations(effects: List(Effect)) -> List(SpellPosition) {
  list.map(support.goes_in(effects:), fn(go) { go.destination })
}

// ---- the press ----

pub fn a_placed_press_casts_at_its_point_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, effects) =
    answered(
      plans: support.plans_of([planted()]),
      state: cast_state.new(),
      caster: support.caster(),
      asked: asked(cast_id: 5, bag: ground_bag, point: spot),
      at: 1000,
    )
  assert confirmed_at(effects) == [at(spot)]
    as "the caster's 0x7fd gives the point, height and all"
  assert told_started(effects) == [#(90_100, at(spot))]
    as "the observers' 0x7ff gives the point"
  assert destinations(effects) == [at(spot)] as "the go's destination is it"
  let #(_, unplaced) =
    support.press_as(
      plans: support.plans_of([support.child(spell4_id: 90_100, base: 3)]),
      state: cast_state.new(),
      caster: support.caster(),
      bag: ground_bag,
      at: 1000,
    )
  assert list.map(support.confirmed_in(effects:), fn(c) { c.yaw })
    == list.map(support.confirmed_in(effects: unplaced), fn(c) { c.yaw })
    as "the yaw stays the caster's"
  surge_form_casts_at_its_point()
}

/// Spell Surge (Spell4Base 31213) held and then Voidspring (23481) placed: the Surge form
/// 47600 is cast at the point.
fn surge_form_casts_at_its_point() -> Nil {
  use <- unitest.guard(client_tables.present())
  let plans = spell_plan.plans_with_later(tables: client_tables.shared())
  let assert Ok(voidspring) =
    spell_plan.in_plans(plans:, base: Spell4BaseId(23_481))
    as "the plans hold Voidspring"
  let assert Some(surged) = voidspring.alternate
    as "Voidspring has a Spell Surge form"
  let base_caster =
    support.caster_holding(resources: support.holding(class_id: 7, value: 100.0))
  let caster =
    cast_state.Caster(
      ..base_caster,
      abilities: [Spell4BaseId(31_213), Spell4BaseId(23_481)],
      book: [
        Spell4BaseId(31_213),
        Spell4BaseId(23_481),
        surged.spell4_base_id,
      ],
      player: prerequisite.Player(
        ..base_caster.player,
        class_id: 7,
        level: 50,
        true_level: 50,
      ),
    )
  let #(state, _) =
    support.press_as(plans:, state: cast_state.new(), caster:, bag: 0, at: 1000)
  let #(_, effects) =
    answered(
      plans:,
      state:,
      caster:,
      asked: asked(cast_id: 2, bag: 1, point: spot),
      at: 3000,
    )
  assert told_started(effects) == [#(47_600, at(spot)), #(39_265, at(spot))]
    as "the Surge form is the spell cast, and its child starts at the same point"
  assert confirmed_at(effects) == [at(spot)] as "and the 0x7fd gives it"
}

// ---- refusals ----

/// The planted ground ability at bag 11, at bag 8 an ability cast at the caster, and at bag
/// 20 an ability of base 4, which these plans leave out.
fn refusal_plans() -> Plans {
  support.plans_of([planted(), support.child(spell4_id: 90_101, base: 1)])
  |> dict.delete(4)
}

/// A refused press writes its refusal alone, and the next placed press casts.
fn assert_only_refused(
  state state: State,
  effects effects: List(Effect),
  refusals refusals: List(cast_result.CastResult),
  why why: String,
) -> Nil {
  assert support.refusals(effects:) == refusals as why
  assert list.length(support.writes(effects:)) == list.length(refusals) as why
  assert support.tells(effects:) == [] as why
  assert support.payments(effects:) == [] as why
  assert support.started_timers(effects:) == [] as why
  assert support.goes_asked(effects:) == [] as why
  let #(_, next) =
    answered(
      plans: refusal_plans(),
      state:,
      caster: support.caster(),
      asked: asked(cast_id: 77, bag: ground_bag, point: spot),
      at: 1100,
    )
  assert confirmed_at(next) == [at(spot)] as why
}

pub fn a_refused_placed_press_writes_only_its_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  let plans = refusal_plans()
  let caster = support.caster()
  let press = fn(message) {
    let assert Ok(step) =
      taken(plans:, state: cast_state.new(), caster:, asked: message, at: 1000)
      as "the message is taken"
    step
  }
  assert taken(
      plans:,
      state: cast_state.new(),
      caster:,
      asked: asked(cast_id: 0, bag: ground_bag, point: spot),
      at: 1000,
    )
    == Error(cast_state.NoClientCastId)
    as "cast id 0 is refused as a 0x9a's is"
  let as_0x9a = fn(bag) {
    let #(_, effects) =
      press(
        intent_support.pressed(body: support.press_body(
          client_cast_id: 5,
          bag_index: bag,
          target: 0,
          press: 1,
        )),
      )
    support.refusals(effects:)
  }
  let unknown = [cast_result.SpellUnknown]
  // The not-a-number and the two infinities, as the client's 32 bits.
  let raw = fn(x, y, z) {
    intent_unit.PressedAtPoint(press: CastAbilityAtPoint(
      client_cast_id: 5,
      bag_index: ground_bag,
      x:,
      y:,
      z:,
    ))
  }
  let #(x, y, z) = #(
    float32.to_bits(spot.0),
    float32.to_bits(spot.1),
    float32.to_bits(spot.2),
  )
  list.each(
    [
      #("an empty bag slot", asked(cast_id: 5, bag: 99, point: spot), unknown),
      #(
        "an ability the plans leave out",
        asked(cast_id: 5, bag: support.unbuilt_bag_index, point: spot),
        as_0x9a(support.unbuilt_bag_index),
      ),
      #(
        "a point out of range",
        asked(cast_id: 5, bag: ground_bag, point: #(4660.5, -7.5, 495.0)),
        [cast_result.TargetRangeMax],
      ),
      #("x not a number", raw(0x7FC00000, y, z), unknown),
      #("y infinite", raw(x, 0x7F800000, z), unknown),
      #("z minus infinity", raw(x, y, 0xFF800000), unknown),
      #(
        "0x9b for an ability not placed on the ground",
        asked(cast_id: 5, bag: other_bag, point: spot),
        unknown,
      ),
      #(
        "0x9a for a ground ability",
        intent_support.pressed(body: support.press_body(
          client_cast_id: 5,
          bag_index: ground_bag,
          target: 0,
          press: 1,
        )),
        unknown,
      ),
      #(
        "0x4db for a ground ability",
        intent_support.held(body: support.hold_body(
          bag_index: ground_bag,
          target: 0,
          held: 1,
        )),
        unknown,
      ),
    ],
    fn(row) {
      let #(why, message, refusals) = row
      let #(state, effects) = press(message)
      assert_only_refused(state:, effects:, refusals:, why:)
    },
  )
  // 0xE3, the class's attack being a ground spell.
  let attacking =
    cast_state.Caster(
      ..caster,
      attack: Some(class_attack.Attack(
        spell4_id: Spell4Id(90_100),
        plan: Ok(planted()),
      )),
    )
  let assert Ok(#(state, effects)) =
    taken(
      plans:,
      state: cast_state.new(),
      caster: attacking,
      asked: intent_unit.DefaultAttack(attack: ClientDefaultAttack(
        button_pressed: 1,
      )),
      at: 1000,
    )
    as "a 0xE3 is taken whatever it comes to"
  assert_only_refused(
    state:,
    effects:,
    refusals: unknown,
    why: "0xE3 for a ground attack",
  )
}

// ---- the queue ----

pub fn a_queued_placed_press_casts_at_its_own_point_test() -> Nil {
  use <- owned_test.run(60_000)
  released_by_cooldown_end()
  released_by_the_current_cast_ending()
}

/// A placed press 400 ms before the 5 s cooldown of the first ends is queued. Released with
/// the caster walked a little, it casts at its own point; with the caster gone past the
/// range, it is refused 105.
fn released_by_cooldown_end() -> Nil {
  let plans = support.plans_of([Spell(..planted(), cooldown_ms: 5000)])
  let #(state, _) =
    answered(
      plans:,
      state: cast_state.new(),
      caster: support.caster(),
      asked: asked(cast_id: 1, bag: ground_bag, point: other_spot),
      at: 1000,
    )
  let #(state, queued) =
    answered(
      plans:,
      state:,
      caster: support.caster(),
      asked: asked(cast_id: 2, bag: ground_bag, point: spot),
      at: 5600,
    )
  assert confirmed_at(queued) == [] && support.refusals(effects: queued) == []
    as "the press is held for the cooldown's end"
  let #(_, released) =
    fired_after(
      caster: walked(),
      state:,
      effects: queued,
      from: 5600,
      until: 7000,
    )
  assert confirmed_at(released) == [at(spot)]
    as "the queued press keeps its own point"
  let #(_, out_of_range) =
    fired_after(
      caster: support.standing_at(
        caster: support.caster(),
        x: 4680.5,
        y: -7.5,
        z: 495.0,
      ),
      state:,
      effects: queued,
      from: 5600,
      until: 7000,
    )
  assert support.refusals(effects: out_of_range) == [cast_result.TargetRangeMax]
    && confirmed_at(out_of_range) == []
    as "the point is judged again where the caster stands at the release"
}

/// A placed press while an ability with a 1 s cast is under way is queued behind it.
fn released_by_the_current_cast_ending() -> Nil {
  let plans =
    support.plans_of([
      planted(),
      // A cast bar, so that the next press waits for this cast.
      Spell(
        ..support.child(spell4_id: 90_101, base: 1),
        cast_time_ms: 1000,
        cast_bar: spell_plan.ShowsCastBar,
      ),
    ])
  let #(state, casting) =
    support.press_as(
      plans:,
      state: cast_state.new(),
      caster: support.caster(),
      bag: other_bag,
      at: 1000,
    )
  let #(state, queued) =
    answered(
      plans:,
      state:,
      caster: support.caster(),
      asked: asked(cast_id: 2, bag: ground_bag, point: spot),
      at: 1600,
    )
  assert confirmed_at(queued) == [] && support.refusals(effects: queued) == []
    as "the press is held for the cast under way"
  let #(_, released) =
    fired_after(
      caster: support.caster(),
      state:,
      effects: casting,
      from: 1000,
      until: 5000,
    )
  assert confirmed_at(released) == [at(spot)]
    as "released at the cast's end, at its own point"
}

// ---- Proxy children ----

/// The planted ground ability holding one Proxy on the child.
fn with_proxy(
  holder holder: Spell,
  delay_ms delay_ms: Int,
  target target: spell_plan.ProxyTarget,
  period period: option.Option(spell_plan.Periodic),
) -> Spell {
  spell_plan.with_proxies(spell: holder, proxies: [
    spell_plan.Proxy(
      period:,
      effect_id: Spell4EffectsId(90_002),
      delay_ms:,
      phase_flags: -1,
      condition: spell_plan.Always,
      tag: spend.always,
      target:,
      spell: child(),
      ability: None,
      gains: [],
    ),
  ])
}

/// Two ticks, 500 and 1000 ms after the go.
fn two_ticks() -> option.Option(spell_plan.Periodic) {
  Some(spell_plan.Periodic(
    schedule: ticking.Schedule(
      delay_ms: 500,
      tick_ms: 500,
      duration_ms: 1000,
      count: ticking.Ticks(2),
    ),
    persistence: None,
  ))
}

/// The holder placed at `spot` at 1000 ms, then the caster walked: where each child started,
/// the unit `found` being the one a tick on the area finds.
fn children_of(
  holder holder: Spell,
  found found: List(Int),
) -> List(SpellPosition) {
  let #(state, effects) =
    answered(
      plans: support.plans_of([holder]),
      state: cast_state.new(),
      caster: support.caster(),
      asked: asked(cast_id: 1, bag: ground_bag, point: spot),
      at: 1000,
    )
  let #(_, fired) =
    support.run_timers_finding(
      caster: walked(),
      state:,
      effects:,
      from_ms: 1000,
      until_ms: 3000,
      units: dict.new(),
      found_by: fn(_) { found },
    )
  list.append(
    starts_at(effects, spell4_id: child_spell4_id),
    starts_at(
      list.flat_map(fired, fn(step) { step.effects }),
      spell4_id: child_spell4_id,
    ),
  )
}

pub fn a_proxy_child_of_a_placed_cast_starts_at_its_point_test() -> Nil {
  use <- owned_test.run(60_000)
  assert children_of(
      holder: with_proxy(
        holder: planted(),
        delay_ms: 0,
        target: spell_plan.OnCaster,
        period: None,
      ),
      found: [],
    )
    == [at(spot)]
    as "a child at the go"
  assert children_of(
      holder: with_proxy(
        holder: planted(),
        delay_ms: 1000,
        target: spell_plan.OnCaster,
        period: None,
      ),
      found: [],
    )
    == [at(spot)]
    as "a delayed child, after the caster walked and the parent ended"
  assert children_of(
      holder: with_proxy(
        holder: planted(),
        delay_ms: 0,
        target: spell_plan.OnCaster,
        period: two_ticks(),
      ),
      found: [],
    )
    == [at(spot), at(spot)]
    as "each tick on the caster"
  assert children_of(
      holder: with_proxy(
        holder: planted(),
        delay_ms: 0,
        target: spell_plan.OnEachStruck,
        period: two_ticks(),
      ),
      found: [support.creature_in_sight_unit_id],
    )
    == [at(spot), at(spot)]
    as "each tick on a unit the area selects"
  assert children_of(
      holder: with_proxy(
        holder: Spell(..planted(), aura_ms: Some(5000)),
        delay_ms: 0,
        target: spell_plan.OnCaster,
        period: Some(spell_plan.Periodic(
          schedule: support.open_schedule(delay_ms: 500, tick_ms: 500),
          persistence: None,
        )),
      ),
      found: [],
    )
    |> list.take(3)
    == [at(spot), at(spot), at(spot)]
    as "each tick of a lingering cast"
  a_second_placed_cast_leaves_the_first_children()
}

fn a_second_placed_cast_leaves_the_first_children() -> Nil {
  let plans =
    support.plans_of([
      with_proxy(
        holder: planted(),
        delay_ms: 1000,
        target: spell_plan.OnCaster,
        period: None,
      ),
    ])
  let press = fn(state, cast_id, point, ms) {
    answered(
      plans:,
      state:,
      caster: support.caster(),
      asked: asked(cast_id:, bag: ground_bag, point:),
      at: ms,
    )
  }
  let #(state, first) = press(cast_state.new(), 1, spot, 1000)
  let #(state, second) = press(state, 2, other_spot, 1100)
  let #(state, of_first) =
    fired_after(
      caster: support.caster(),
      state:,
      effects: first,
      from: 1000,
      until: 3000,
    )
  let #(_, of_second) =
    fired_after(
      caster: support.caster(),
      state:,
      effects: second,
      from: 1100,
      until: 3000,
    )
  assert starts_at(of_first, spell4_id: child_spell4_id) == [at(spot)]
    as "the first cast's child is at the first point"
  assert starts_at(of_second, spell4_id: child_spell4_id) == [at(other_spot)]
    as "the second's at the second"
}

// ---- Proc children ----

const proc_spell4_id = 80_001

/// The planted ground ability holding a Proc row that casts a spell at its holder each time
/// the holder uses an ability, once in 500 ms.
fn with_proc(delay_ms delay_ms: Int) -> Spell {
  let cast_of_proc =
    Spell(
      ..support.child(spell4_id: proc_spell4_id, base: proc_spell4_id),
      caster_death: spell_plan.AliveOrDead,
      target_death: spell_plan.AliveOrDead,
    )
  support.with_effects(spell: planted(), kinds: [
    spell_plan.ProcEffect(spell_plan.ProcRow(
      effect_id: Spell4EffectsId(90_003),
      phase_flags: -1,
      holder: spell_plan.HeldByCaster,
      trigger: spell_plan.UsesAbility,
      spell: cast_of_proc,
      chance: 1.0,
      limit: spell_plan.InWindow(window_ms: 500, count: 1),
      filter: spell_plan.AnySpell,
      aim: spell_plan.AtHolder,
      event_gate: None,
      holder_gate: None,
      delay_ms:,
      row: LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
      condition: spell_plan.Always,
      tag: spend.always,
    )),
  ])
}

/// The proc's holder placed at `spot`, then the caster walks and uses another ability: where
/// the placed press's own proc casts started and where the later one did.
fn proc_children(
  delay_ms delay_ms: Int,
) -> #(List(SpellPosition), List(SpellPosition)) {
  let plans =
    support.plans_of([
      with_proc(delay_ms:),
      support.child(spell4_id: 90_101, base: 1),
    ])
  let #(state, placed) =
    answered(
      plans:,
      state: cast_state.new(),
      caster: support.caster(),
      asked: asked(cast_id: 1, bag: ground_bag, point: spot),
      at: 1000,
    )
  let #(state, placed_later) =
    fired_after(
      caster: support.caster(),
      state:,
      effects: placed,
      from: 1000,
      until: 2000,
    )
  let #(state, used) =
    support.press_as(plans:, state:, caster: walked(), bag: other_bag, at: 3000)
  let #(_, used_later) =
    fired_after(
      caster: walked(),
      state:,
      effects: used,
      from: 3000,
      until: 4000,
    )
  #(
    starts_at(list.append(placed, placed_later), spell4_id: proc_spell4_id),
    starts_at(list.append(used, used_later), spell4_id: proc_spell4_id),
  )
}

pub fn a_proc_child_of_a_placed_cast_starts_at_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#("immediate", 0), #("delayed", 500)], fn(row) {
    let #(why, delay_ms) = row
    let #(own, later) = proc_children(delay_ms:)
    assert list.all(own, fn(position) { position == stands() }) as why
    assert later == [telegraph_entries.position_of(place: walked().place)]
      as why
  })
}

// ---- the strike ----

/// The area of the planted ability: everything within 10 m of the point its cast holds, with
/// the punch's damage row 43221.
fn field_area() -> spell_area.SpellArea {
  let tables = fixture_tables.shared()
  let assert Ok(spell_area.Once(effect:)) =
    spell_area.damage_row_of(
      tables:,
      spell4_id: 26_434,
      effect: spell_tables.effect_row_in(tables:, id: 43_221),
    )
    as "the area reads the punch's damage row 43221"
  spell_area.SpellArea(
    ..spell_tables.area_alone(26_434),
    spell4_id: Spell4Id(90_100),
    row: Some(area.Row(
      min_range: 0.0,
      max_range: 10.0,
      degrees: 360.0,
      target_count: 10,
      order: area.Nearest,
    )),
    anchor: area.FixedAtCaster,
    // The punch's row aims at the primary target, which a placed cast has as the caster.
    damage: [spell_area.DamageEffect(..effect, aim: spell_plan.AimsAtArea)],
  )
}

pub fn a_placed_cast_strikes_round_its_point_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster =
    support.standing_at(caster: support.caster(), x: 0.0, y: 0.0, z: 0.0)
  let assert Ok(#(_, effects)) =
    taken(
      plans: support.plans_of([planted()]),
      state: cast_state.new(),
      caster:,
      asked: asked(cast_id: 1, bag: ground_bag, point: #(20.0, 0.0, 0.0)),
      at: 1000,
    )
    as "the press is taken"
  let assert [go] = support.goes_asked(effects:)
    as "the placed press asks for its go"
  let creature = fn(x) {
    strike_support.creature_at(
      x:,
      z: 0.0,
      alive: True,
      attackable: Attackable(exile: True, dominion: True),
    )
  }
  let selection =
    strike.select(
      asked: go,
      attacker: strike_support.attacker(),
      picture: dict.from_list([#(1000, creature(20.0)), #(1001, creature(1.0))]),
      areas: dict.from_list([#(90_100, field_area())]),
      now_ms: 1000,
    )
  assert list.map(selection.units, fn(aimed) { aimed.unit_id }) == [1000]
    as "the unit at the point is struck and the one by the caster is not"
}

// ---- unplaced casts ----

pub fn an_unplaced_cast_starts_where_the_caster_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  // A cooldown, so that the held key of the 0x4db row does not cast again in the same step.
  let spell =
    Spell(..support.child(spell4_id: 90_100, base: 3), cooldown_ms: 1000)
  let plans = support.plans_of([spell])
  let attacking =
    cast_state.Caster(
      ..walked(),
      attack: Some(class_attack.Attack(
        spell4_id: Spell4Id(90_100),
        plan: Ok(spell),
      )),
    )
  let walked_at = telegraph_entries.position_of(place: walked().place)
  list.each(
    [
      #(
        "0x9a",
        walked(),
        intent_support.pressed(body: support.press_body(
          client_cast_id: 5,
          bag_index: ground_bag,
          target: 0,
          press: 1,
        )),
      ),
      #(
        "0x4db",
        walked(),
        intent_support.held(body: support.hold_body(
          bag_index: ground_bag,
          target: 0,
          held: 1,
        )),
      ),
      #(
        "0xE3",
        attacking,
        intent_unit.DefaultAttack(attack: ClientDefaultAttack(button_pressed: 1)),
      ),
    ],
    fn(row) {
      let #(why, caster, message) = row
      let #(_, effects) =
        answered(
          plans:,
          state: cast_state.new(),
          caster:,
          asked: message,
          at: 1000,
        )
      assert support.refusals(effects:) == [] as why
      assert destinations(effects) == [walked_at] as why
    },
  )
  // A delayed child and a go after the caster walked.
  let delayed =
    Spell(
      ..with_proxy(
        holder: spell,
        delay_ms: 1000,
        target: spell_plan.OnCaster,
        period: None,
      ),
      cast_time_ms: 1000,
    )
  let #(state, effects) =
    support.press_as(
      plans: support.plans_of([delayed]),
      state: cast_state.new(),
      caster: support.caster(),
      bag: ground_bag,
      at: 1000,
    )
  let #(_, later) =
    fired_after(caster: walked(), state:, effects:, from: 1000, until: 4000)
  assert destinations(later) |> list.first == Ok(walked_at)
    as "a go names the caster's place at the go"
  assert starts_at(later, spell4_id: child_spell4_id) == [walked_at]
    as "a delayed child starts where the caster stands then"
}
