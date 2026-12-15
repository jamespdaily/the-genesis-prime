//// A healer's Focus on the game connection (`genesis_prime/unit/life/resource`):
//// held from entry, paid at each go of a Focus spell, recovered on the connection's own
//// timer, kept current when worn items move its maximum, and stopped by death and leaving.
//// Expected values come from these places:
//// - The client: `opcode.0x935` (a 32-bit unit, a 5-bit stat, a float) and `ApplyUnitStat`
////   0x1403d9a60 case 1 (stat 1 is Focus, the unit's +0x218); `opcode.0x93a` (a property's
////   base and value); `GetMaxFocus` 0x14064a810 (the maximum is property 5's value).
//// - The client's rows (`table_rows -- Spell4 58841`): Emission, a Medic's channel, costs 15
////   of type 15 (Focus) with a channel of delay 410, maximum 1250 and pulse 410: 3 gos;
////   (`table_rows -- UnitProperty2 108`, `-- GameFormula 88`): a recovery share of 0.011
////   each 500 ms, so a pool of 1000 recovers 1000 x 0.011 x 0.5 = 5.5 a tick.
//// - The server's choice: the pool is a flat 1000 plus what worn items add, full at
////   entry and when coming back (migration 0048).
//// - `table_rows -- ItemStat 12`, `-- ItemBudget 3`, `-- Item2 11671`: boots whose one
////   budget share of 1.0 is property 5 (valuePerPoint 1.5) at power level 8.

import character/world_entry_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_place
import genesis_prime/data/message/unit_float_stat_changed.{
  type UnitFloatStatChanged, UnitFloatStatChanged,
}
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/message/unit_property.{type UnitProperty}
import genesis_prime/data/message/unit_stat.{UnitStat}
import genesis_prime/data/message/unit_stat_float.{UnitStatFloat}
import genesis_prime/data/message/unit_stat_value
import genesis_prime/data/table/id.{ClassId, Item2Id}
import genesis_prime/platform/step/step.{type ConnectionStep, Now}
import genesis_prime/platform/store/store.{type HeldItem, Character, HeldItem}
import genesis_prime/root/server
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None}
import gleam/result
import support/character_tables
import support/fixture_tables
import support/game_connection_support
import support/resource_frames_support as resources
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support

/// Emission's base: an ability a Medic is granted at level 6 (SpellLevel row 1221).
const emission_base = 38_210

/// The level at which a Medic first holds a Focus spell: its level grants that cost Focus
/// start at 6 (`table_rows -- SpellLevel`).
const first_level = 6

/// The Focus pool and its Spell4 cost, from the rows and the decision above.
const pool = 1000.0

/// 1000 x 0.011 x 0.5 (UnitProperty2 108 defaults, GameFormula 88).
const tick = 5.5

fn bits(points: Float) -> Int {
  float32.to_bits(points)
}

fn focus_changed(
  unit_id unit_id: Int,
  to points: Float,
) -> UnitFloatStatChanged {
  UnitFloatStatChanged(unit_id:, stat_id: 1, value: bits(points))
}

pub fn a_medics_emission_pays_15_focus_at_each_of_its_3_gos_as_0x935_of_stat_1_and_the_pool_recovers_5_5_each_500_ms_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, burst, unit_id, bag_index) =
    game_connection_support.entered_burst_with_spell_trees(
      class_id: 4,
      level: first_level,
      ability: emission_base,
    )
  let own = game_connection_support.player_in(burst)
  assert list.filter(own.tail.stats, fn(stat) { stat.stat_id == 1 })
    == [
      UnitStat(
        stat_id: 1,
        value: unit_stat_value.Float(UnitStatFloat(value: bits(pool))),
      ),
    ]
    as "the player's own 0x262 carries stat 1 in the float form at the pool"
  assert list.map(
      list.filter(own.tail.properties, fn(property) {
        property.property_id == 5
      }),
      fn(property) { #(property.base, property.value) },
    )
    == [#(bits(pool), bits(pool))]
    as "and property 5, the maximum, at the pool"
  let state = game_connection_support.watched_by(state:, viewers: [2, 3])
  let #(state, steps) =
    game_connection_support.pressed_until(
      state:,
      bag_index:,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 2300,
    )
  let assert [pressed, ..gos] = steps as "the press is the first step"
  assert game_connection_support.refusal_results(pressed) == []
    as "Emission is accepted: the Medic holds 1000 Focus of the 15 (0x1403b3320 case 0xe)"
  assert resources.changes_written(pressed) == []
    as "nothing is paid at the press: the first go pays (Spell4.innateCost0.timing)"
  assert list.flat_map(gos, resources.changes_written)
    == [
      focus_changed(unit_id:, to: 985.0),
      focus_changed(unit_id:, to: 970.0),
      focus_changed(unit_id:, to: 955.0),
    ]
    as "the gos at 410, 820 and 1230 ms pay 15 each, one 0x935 of stat 1 each, in that order"
  assert list.flat_map([pressed, ..steps], resources.resource_timers_started)
    == [#(class_resource.focus_timer, 500)]
    as "the first payment below the pool starts the Focus timer at GameFormula 88's 500 ms, and no later go starts a second"
  let #(state, first_tick) =
    game_connection_support.fired_at(
      state:,
      timer: class_resource.focus_timer,
      ms: 2730,
    )
  assert resources.changes_written(first_tick)
    == [focus_changed(unit_id:, to: 955.0 +. tick)]
    as "955 + 5.5: one 0x935 of stat 1"
  assert game_connection_support.tells_to_players_but_moves(first_tick) == []
    as "to the player's own client only: a Focus change is told to no viewer (two are watching)"
  assert resources.resource_timers_started(first_tick)
    == [#(class_resource.focus_timer, 500)]
    as "the pool is still below its maximum: the timer starts again"
  let #(state, ticks) = ticked_until_full(state:, from_ms: 3230, written: [])
  assert list.last(ticks) == Ok(focus_changed(unit_id:, to: pool))
    as "the last tick clamps at the pool"
  let #(_, full) =
    game_connection_support.fired_at(
      state:,
      timer: class_resource.focus_timer,
      ms: 20_000,
    )
  assert resources.changes_written(full) == []
    && resources.resource_timers_started(full) == []
    as "a timer fed at the full pool writes nothing and starts none"
}

/// The Focus timer fed each 500 ms until a tick starts none, with every 0x935 written.
fn ticked_until_full(
  state state: game_connection.State,
  from_ms ms: Int,
  written written: List(UnitFloatStatChanged),
) -> #(game_connection.State, List(UnitFloatStatChanged)) {
  let #(state, taken) =
    game_connection_support.fired_at(
      state:,
      timer: class_resource.focus_timer,
      ms:,
    )
  let written = list.append(written, resources.changes_written(taken))
  case resources.resource_timers_started(taken) {
    [] -> #(state, written)
    [_, ..] -> ticked_until_full(state:, from_ms: ms + 500, written:)
  }
}

/// Item2 11671 (boots, ItemStat 12, ItemBudget 3, the feet slot: bag index 4, ItemSlot 5's
/// flags 16), its guid 9.
fn boots(location location: Int, bag_index bag_index: Int) -> HeldItem {
  HeldItem(
    item_guid: 9,
    item2_id: Item2Id(fixture_tables.root(table: "Item2", id: 11_671)),
    location:,
    bag_index:,
    stack_count: 1,
    words: store.ItemWords(
      random_stats: 0,
      charges: 0,
      item_flags: 0,
      expires_at_unix_ms: None,
      refund: None,
    ),
  )
}

fn medic_holding(items items: List(HeldItem)) -> game_connection.State {
  game_connection_support.entered_with_items(
    character: Character(
      ..game_connection_support.world_character(),
      class_id: ClassId(4),
    ),
    saved_experience: None,
    items:,
  )
}

/// The entries of the 0x93a the step writes.
fn properties_written(
  taken taken: ConnectionStep(Request),
) -> List(UnitProperty) {
  list.flat_map(
    game_connection_support.decoded(
      game_connection_support.written(taken),
      0x093A,
      unit_properties_changed.decode,
    ),
    fn(message) { message.properties },
  )
}

fn moved(
  state state: game_connection.State,
  from from: item_place.ItemPlace,
  to to: item_place.ItemPlace,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  game_connection_support.item_change_saved(
    state:,
    ms:,
    message: game_connection_support.item_moved_message(from:, to:),
  )
}

pub fn wearing_a_focus_pool_item_raises_property_5_by_0x93a_and_starts_the_timer_that_fills_it_and_taking_it_off_clamps_the_value_with_one_0x935_test() -> Nil {
  use <- owned_test.run(60_000)
  let bag = item_place.ItemPlace(location: 1, bag_index: 0)
  let worn = item_place.ItemPlace(location: 0, bag_index: 4)
  let state = medic_holding(items: [boots(location: 1, bag_index: 0)])
  let #(state, equipped) = moved(state:, from: bag, to: worn, ms: 1000)
  let assert [pool_entry] =
    list.filter(properties_written(taken: equipped), fn(property) {
      property.property_id == 5
    })
    as "0x93a carries property 5, the maximum"
  assert pool_entry.base == pool_entry.value && pool_entry.value > bits(pool)
    as "the boots raise the maximum above the base pool of 1000"
  let maximum = float32_of(bits: pool_entry.value)
  assert maximum >. pool
  assert resources.changes_written(equipped) == []
    as "a raised maximum moves no value: no 0x935"
  assert resources.resource_timers_started(equipped)
    == [#(class_resource.focus_timer, 500)]
    as "the pool is below its new maximum, so the timer that fills it starts"
  let #(state, ticked) =
    game_connection_support.fired_at(
      state:,
      timer: class_resource.focus_timer,
      ms: 1500,
    )
  let assert [tick_written] = resources.changes_written(ticked)
    as "one tick, one 0x935"
  assert tick_written.stat_id == 1
    && near(
      float32_of(bits: tick_written.value),
      pool +. 0.011 *. maximum *. 0.5,
    )
    as "1000 + 0.011 x the new maximum x 0.5 (UnitProperty2 108, GameFormula 88)"
  let #(_, off) = moved(state:, from: worn, to: bag, ms: 2000)
  let assert [lowered] = resources.changes_written(off)
    as "taking the boots off lowers the maximum below the value held: one 0x935"
  assert lowered.stat_id == 1 && lowered.value == bits(pool)
    as "at the new maximum, the base pool"
  assert resources.resource_timers_started(off) == []
    as "the pool is full again: no timer starts"
  assert resources.resource_timers_cancelled(off)
    == [class_resource.focus_timer]
    as "the timer that was filling the pool is cancelled, since the pool is full"
}

fn float32_of(bits bits: Int) -> Float {
  let assert Ok(number) =
    float32.bits(number: bits) |> result.try(float32.value)
    as "the server writes finite 32-bit floats"
  number
}

fn near(first: Float, second: Float) -> Bool {
  first >. second -. 0.001 && first <. second +. 0.001
}

/// The Medic of Emission pressed at 1000 ms, taken to the first go's payment (985 held)
/// at 1500, with a foe that can kill it.
fn medic_below_its_pool() -> #(game_connection.State, Int) {
  let #(state, _, unit_id, bag_index) =
    game_connection_support.entered_burst_with_spell_trees(
      class_id: 4,
      level: first_level,
      ability: emission_base,
    )
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
    )
  let #(state, steps) =
    game_connection_support.pressed_until(
      state:,
      bag_index:,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 1500,
    )
  assert list.flat_map(steps, resources.changes_written)
    == [focus_changed(unit_id:, to: 985.0)]
    as "the first go has paid 15, and the Focus timer runs"
  #(state, unit_id)
}

pub fn a_dead_healers_timer_is_cancelled_a_late_fire_or_one_after_leaving_writes_nothing_and_coming_back_writes_one_0x935_at_the_pool_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit_id) = medic_below_its_pool()
  let #(state, killed) =
    game_connection_support.feed(
      state,
      game_connection_support.a_killing_strike(),
    )
  assert list.contains(
    resources.resource_timers_cancelled(killed),
    class_resource.focus_timer,
  )
    as "death cancels every running timer, the Focus timer among them"
  assert resources.changes_written(killed) == []
    as "death writes no Focus change"
  let #(state, late) =
    game_connection_support.fired_at(
      state:,
      timer: class_resource.focus_timer,
      ms: 2000,
    )
  assert resources.changes_written(late) == []
    && resources.resource_timers_started(late) == []
    as "a tick that fires after the cancel writes nothing"
  let #(_, back) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.wake_here(),
    )
  assert resources.changes_written(back) == [focus_changed(unit_id:, to: pool)]
    as "coming back refills the pool: one 0x935 at the maximum, as health comes back full"
  let #(state, _) = medic_below_its_pool()
  let #(state, camp) = game_connection_support.camp_steps(state:)
  assert list.contains(
    list.flat_map(camp, resources.resource_timers_cancelled),
    class_resource.focus_timer,
  )
    as "leaving the stay cancels the running timer"
  assert list.flat_map(camp, resources.changes_written) == []
    as "and writes nothing"
  let #(_, after) =
    game_connection_support.fired_at(
      state:,
      timer: class_resource.focus_timer,
      ms: 40_000,
    )
  assert resources.changes_written(after) == []
    && resources.resource_timers_started(after) == []
    as "a tick after leaving writes nothing"
}

/// Recharge's base: an ability a Medic is granted at level 14 (SpellLevel row 1224, Spell4
/// 42596).
const recharge_base = 26_786

/// What a viewer is told about a cast: its start, goes, ticks and end.
fn is_cast_news(news: unit_news.News) -> Bool {
  case news {
    unit_news.CastStarted(..)
    | unit_news.CastWent(..)
    | unit_news.CastMissed(..)
    | unit_news.CastTicked(..)
    | unit_news.CastTargetsRemoved(..)
    | unit_news.CastStackRemoved(..)
    | unit_news.CastFinished(..)
    | unit_news.CastInterrupted(..) -> True
    _ -> False
  }
}

pub fn a_medics_recharge_sends_the_pool_back_its_focus_and_the_actuators_to_0_as_0x935_to_the_player_only_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 42596 (Recharge, castTime 2000): its Focus share for 4 Actuators is 0.20 of the
  // maximum (200 of 1000), and its -4 of vital 18 empties the Medic's slot 1 (stat 3). After
  // Emission's three payments the pool is 955, so 955 + 200 clamps at 1000: the wire shows
  // the clamp, which is what the player's client holds.
  let #(state, _, unit_id, emission_index) =
    game_connection_support.entered_burst_with_spell_trees(
      class_id: 4,
      level: 14,
      ability: emission_base,
    )
  let recharge_index =
    game_connection_support.bag_index_of(
      tables: character_tables.shared(),
      class_id: 4,
      level: 14,
      ability: recharge_base,
    )
  let state = game_connection_support.watched_by(state:, viewers: [2, 3])
  let #(state, emission) =
    game_connection_support.pressed_until(
      state:,
      bag_index: emission_index,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 2300,
    )
  assert list.last(list.flat_map(emission, resources.changes_written))
    == Ok(focus_changed(unit_id:, to: 955.0))
    as "Emission's three gos leave 955 of 1000"
  let #(_, steps) =
    game_connection_support.pressed_until(
      state:,
      bag_index: recharge_index,
      client_cast_id: 2,
      ms: 3000,
      until_ms: 5100,
    )
  let assert [pressed, ..gos] = steps as "the press is the first step"
  assert game_connection_support.refusal_results(pressed) == []
    as "Recharge is accepted with 4 Actuators held (prerequisite 24152 needs 1)"
  assert list.flat_map(steps, resources.changes_written)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 3, value: bits(0.0)),
      focus_changed(unit_id:, to: pool),
    ]
    as "its go at 5000 ms writes the Actuators to 0 (stat 3) and Focus to the full pool (stat 1), one 0x935 each, the class slot first"
  assert list.flat_map(gos, resources.resource_timers_cancelled)
    == [class_resource.focus_timer]
    as "the pool is full again, so the Focus timer Emission started is cancelled"
  assert list.all(
    list.flat_map(steps, game_connection_support.news_broadcast),
    is_cast_news,
  )
    as "the map is told the cast to relay to the two viewers watching and nothing of the player's resources"
}

/// The cast of a unit that also stands under a spell holding one ungated FocusDrops row on
/// the caster, which casts `cast_support.salve_proc_spell4_id` at each fall of Focus it is
/// told of.
fn with_focus_drops_row(cast cast: cast_state.State) -> cast_state.State {
  let row =
    spell_plan.ProcRow(
      ..cast_support.held_proc_row(
        id: 90_001,
        holder: spell_plan.HeldByCaster,
        row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
      ),
      trigger: spell_plan.FocusDrops,
      limit: spell_plan.ForLife(count: 1000),
    )
  let holder =
    cast_support.with_effects(
      spell: cast_support.child(spell4_id: 250_101, base: 250_101),
      kinds: [spell_plan.ProcEffect(row)],
    )
  let caster = cast_support.caster()
  let #(standing, started) =
    cast_support.standing_started(
      cast:,
      caster:,
      plans: cast_support.plans_of([holder]),
      base: holder.spell4_base_id,
      now: cast_support.at(ms: 500),
    )
  let #(held, _) =
    cast_support.answered_as(
      caster:,
      state: standing,
      effects: started,
      at: 500,
      struck: [],
      rolls: [],
    )
  held
}

fn holding_a_focus_drops_row(
  state state: game_connection.State,
) -> game_connection.State {
  unit_driver.with_unit(state:, change: fn(unit) {
    unit_state.State(..unit, cast: with_focus_drops_row(cast: unit.cast))
  })
}

/// The casts of the row's spell that these steps write.
fn row_fires(steps steps: List(ConnectionStep(Request))) -> Int {
  list.flat_map(steps, fn(taken) {
    game_connection_support.started_spells(
      frames: game_connection_support.written(taken),
    )
  })
  |> list.count(fn(spell4_id) { spell4_id == cast_support.salve_proc_spell4_id })
}

pub fn a_focus_payment_or_a_pool_cut_raises_focus_drops_and_a_refill_tick_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.effectType.14.dataBits00.fairly_sure: kind 152 is 'its focus drops below
  // a value', raised at each fall of the Focus a player holds (a guess: the row's gate says
  // whether the value is below the row's number, `Spell4Effects.effectType.14.dataBits00.152`,
  // as for kinds 87 and 105). A Medic holds an ungated row that casts Spell4 39127, so the
  // starts of 39127 are the row's fires. Emission pays 15 at each of its 3 gos.
  let #(state, _, _, bag_index) =
    game_connection_support.entered_burst_with_spell_trees(
      class_id: 4,
      level: first_level,
      ability: emission_base,
    )
  let #(state, paid) =
    game_connection_support.pressed_until(
      state: holding_a_focus_drops_row(state),
      bag_index:,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 2300,
    )
  assert row_fires(steps: paid) == 3
    as "each payment of 15 Focus is a fall: the row fires at each of the 3 gos"
  let #(_, refilled) =
    game_connection_support.fired_at(
      state:,
      timer: class_resource.focus_timer,
      ms: 2730,
    )
  assert resources.changes_written(refilled) != []
    as "the refill tick moves the Focus"
  assert row_fires(steps: [refilled]) == 0 as "a rise is no event"
  // Boots that add to the Focus pool: wearing them raises the maximum and a tick fills the
  // pool above the base; taking them off clamps the value to the base, one fall. A gear
  // change ends the standing spell the row sits on, so each step is given its own.
  let bag = item_place.ItemPlace(location: 1, bag_index: 0)
  let worn = item_place.ItemPlace(location: 0, bag_index: 4)
  let state = medic_holding(items: [boots(location: 1, bag_index: 0)])
  let #(state, equipped) =
    moved(
      state: holding_a_focus_drops_row(state),
      from: bag,
      to: worn,
      ms: 1000,
    )
  let #(state, ticked) =
    game_connection_support.fired_at(
      state: holding_a_focus_drops_row(state),
      timer: class_resource.focus_timer,
      ms: 1500,
    )
  assert resources.changes_written(ticked) != []
    as "the tick fills the pool the boots raised"
  assert row_fires(steps: [equipped, ticked]) == 0
    as "wearing the boots raises the maximum and the tick fills toward it: no fall"
  let #(_, off) =
    moved(
      state: holding_a_focus_drops_row(state),
      from: worn,
      to: bag,
      ms: 2000,
    )
  assert list.length(resources.changes_written(off)) == 1
    as "taking the boots off clamps the Focus: one 0x935"
  assert row_fires(steps: [off]) == 1
    as "the clamp is a fall of Focus, so the row fires in the step that took the boots off"
  // A Warrior holds no Focus: paying Kinetic Energy moves its class slot, which is no fall
  // of Focus.
  let #(_, entered) = world_entry_support.entering(class_id: 1, level: 1)
  let unit_settings =
    server.unit_settings_of(settings: game_connection_support.settings())
  let now = Now(monotonic_ms: 1000, filetime: 0)
  let #(gained, _) =
    casting.cast_effects(
      entered: unit_state.State(
        ..entered,
        cast: with_focus_drops_row(cast: entered.cast),
      ),
      unit_settings:,
      now:,
      effects: [
        cast_state.Gain(
          gains: [class_resource.Gain(slot: 1, amount: 180)],
          fired: False,
        ),
      ],
    )
  let #(spent, outs) =
    casting.cast_effects(entered: gained, unit_settings:, now:, effects: [
      cast_state.Pay(payments: [
        class_resource.Payment(slot: 1, amount: 100),
      ]),
    ])
  assert class_resource.value(resources: spent.resources, slot: 1) == 80.0
    as "the Warrior's payment moved its Kinetic Energy from 180 to 80"
  assert game_connection_support.started_spells(frames: unit_out.frames(outs:))
    == []
    as "no row fires: a payment of the class slot is no fall of Focus"
}
