//// What a scripted client presses in a fight, chosen from the abilities its bag holds and the
//// client's rows: a killer that strikes a creature and an interrupter that crowd-controls
//// one, each with the time before its go, the time before the next press and the distances
//// it is pressed from. The rule is pure, and the server's own plans and areas answer
//// every question about reach, so the bot and the server cannot disagree about it.
////
//// ```
//// loadout (bag index ─▶ Spell4Base) + plans + areas + aggro range ─▶ plan ─▶ Plan(killer, interrupter)
//// ```
////
//// - **The killer** is the first bag slot, in slot order, whose spell costs nothing, has no
////   recharge of its own and strikes with a damage effect somewhere in its tree: its stages
////   and the Proxy children it starts (`Spell4Effects` type 8). A RapidTap ability's first tap
////   strikes with the Damage 1 spell its base proxies (`Spell4Effects` 177146 and 83776).
//// - **The interrupter** is the first slot whose tree puts a crowd-control state on a unit past
////   the caster (`Spell4Effects` type 4), at no cost; a turret's charge is broken by any state
////   that lands in it (`creature_fight`).
//// - **When a press has struck** is the time of its last go plus each Proxy delay down its tree
////   (`Spell4Effects.delayTime` of a Proxy) and the damage's own delay: the clock runs that long
////   before the press is read.
//// - **The wait** after a press is what the server holds the next press back for: the cast's
////   life, the states it puts on a unit (`Spell4Effects.durationTime`), and the spell's own
////   recharge from the strike (`Spell4.spellCoolDown`), never less than the global cooldown
////   (`SpellCoolDown` of `spellCoolDownIdGlobal`).
//// - **The stand distance** is a distance from the creature at which the press strikes it, by
////   the area the server strikes with (`area.select_ordered`), with a step of slack either side so
////   a creature's small move does not lose it. It is the one nearest to just outside the
////   creatures' aggro ring, so a creature that cannot be struck from outside the ring is fought
////   from the farthest distance inside it.
////
//// Where the rows cannot say, the rule says so: a bag that holds no killer or no interrupter
//// is `NoKiller` or `NoInterrupter` with the bag's contents, and a base the plans do not hold
//// is `UnknownBase`, a failure of the run's rows and no limit of the script, unless the
//// caller plans from `planned`, the bases they hold.

import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{type Spell}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}

/// What the rule reads: the server's plans and areas of the abilities, and the ring of the
/// creatures' aggro (`GameNumbers.aggro_range`).
pub type Rows {
  Rows(
    plans: spell_plan.Plans,
    areas: spell_area.Areas,
    aggro_range_metres: Float,
  )
}

/// One ability pressed in a fight.
pub type Press {
  Press(
    /// The bag index the press names.
    bag_index: Int,
    spell4_base_id: Int,
    /// How long the clock runs before the first go of the cast.
    cast_ms: Int,
    /// How long after the press the last of its strikes lands: the clock runs that long before
    /// the press can be read for what it struck.
    lands_ms: Int,
    /// How long the cast lasts after the strike lands: the rest of its life, and the states it
    /// puts on a unit.
    linger_ms: Int,
    /// The spell's own recharge (`Spell4.spellCoolDown`).
    recharge_ms: Int,
    /// How long after the press the next press may be made.
    wait_ms: Int,
    /// The distance from the creature the press is made from.
    stand_metres: Float,
    /// The nearest and the farthest distance at which the press strikes a creature.
    reach_metres: #(Float, Float),
    /// Whether a damage effect sits in the press's tree that strikes by the area, so a press
    /// with no primary target strikes with it: a creature that is immune answers it with the
    /// 'Immune' log (0x247 type 18).
    strikes_damage: Bool,
    /// The most units one go of the press strikes (its area's target count,
    /// Spell4AoeTargetConstraints), 0 for a press with none.
    strikes_most: Int,
  )
}

/// The two presses a fight needs.
pub type Plan {
  Plan(killer: Press, interrupter: Press)
}

/// What the walker does with a press and the unit it means it for.
pub type Approach {
  Strike
  Wait
  StandAt(place: #(Float, Float, Float))
}

/// What the walker does before a press at a unit at `unit`, standing at `from`: it waits for
/// one that walks home, stands again at the press's distance from one the press does not
/// reach, and else strikes. The distances allow the hundredth of a metre a float32 place
/// rounds by.
pub fn approach(
  press press: Press,
  from from: #(Float, Float, Float),
  unit unit: #(Float, Float, Float),
  walking_home walking_home: Bool,
) -> Approach {
  use <- bool.guard(when: walking_home, return: Wait)
  let metres = creature_route.distance(from, unit)
  let #(nearest, farthest) = press.reach_metres
  case metres >=. nearest -. 0.01 && metres <=. farthest +. 0.01 {
    True -> Strike
    False ->
      StandAt(place: stand_place(unit:, stand_metres: press.stand_metres))
  }
}

/// Where the walker stands to press a unit: `stand_metres` from it along x.
pub fn stand_place(
  unit unit: #(Float, Float, Float),
  stand_metres stand_metres: Float,
) -> #(Float, Float, Float) {
  #(unit.0 +. stand_metres, unit.1, unit.2)
}

/// Whether the walker rests before its next fight.
pub type Rest {
  Rested
  RestOn
  FightingNow
  HealthStopped(health: Int, most: Int)
}

/// What the walker does with its health `health` of `most`, `before` the health it last
/// read while resting.
pub fn rest(
  health health: Int,
  most most: Int,
  before before: Option(Int),
  in_combat in_combat: Bool,
) -> Rest {
  use <- bool.guard(when: health >= most, return: Rested)
  use <- bool.guard(when: in_combat, return: FightingNow)
  case before {
    Some(last) if health <= last -> HealthStopped(health:, most:)
    Some(_) | None -> RestOn
  }
}

/// The wanted creature with the fewest other hostile units inside the aggro ring of the
/// place the walker would stand at, the nearest of those with equal counts.
pub fn loneliest(
  wanted wanted: List(#(Int, #(Float, Float, Float))),
  hostiles hostiles: List(#(Int, #(Float, Float, Float))),
  stand_metres stand_metres: Float,
  ring_metres ring_metres: Float,
  from from: #(Float, Float, Float),
) -> Result(#(Int, #(Float, Float, Float)), Nil) {
  list.map(wanted, fn(unit) {
    let stand = stand_place(unit: unit.1, stand_metres:)
    let crowd =
      list.count(hostiles, fn(other) {
        other.0 != unit.0
        && creature_route.distance(stand, other.1) <=. ring_metres
      })
    #(crowd, creature_route.distance(from, unit.1), unit)
  })
  |> list.sort(fn(left, right) {
    int.compare(left.0, right.0)
    |> order.break_tie(float.compare(left.1, right.1))
    |> order.break_tie(int.compare(left.2.0, right.2.0))
  })
  |> list.first
  |> result.map(fn(best) { best.2 })
}

/// How many players a creature's difficulty row is made for.
pub type Strength {
  Solo
  Group(players: Int)
}

/// The strength of a creature of this Creature2Difficulty row: its `group_value` is the
/// players the row is made for, 0 for a creature of one player's strength (the client's
/// Creature2Difficulty table).
pub fn strength_of(
  difficulty difficulty: creature2_difficulty.Creature2Difficulty,
) -> Strength {
  case difficulty.group_value {
    0 -> Solo
    players -> Group(players:)
  }
}

/// Why no plan is made.
pub type PlanError {
  /// No slot holds an ability that strikes at no cost and no recharge: the bag, as
  /// (bag index, Spell4Base).
  NoKiller(bag: List(#(Int, Int)))
  /// No slot holds an ability that crowd-controls a unit it strikes.
  NoInterrupter(bag: List(#(Int, Int)))
  /// The bag holds a base the plans do not.
  UnknownBase(bag_index: Int, spell4_base_id: Int)
}

/// The words a refusal is recorded in.
pub fn describe(error error: PlanError) -> String {
  case error {
    NoKiller(bag:) ->
      "no ability of " <> bag_words(bag) <> " strikes at no cost"
    NoInterrupter(bag:) ->
      "no ability of " <> bag_words(bag) <> " crowd-controls a unit it strikes"
    UnknownBase(bag_index:, spell4_base_id:) ->
      "slot "
      <> int.to_string(bag_index)
      <> " holds Spell4Base "
      <> int.to_string(spell4_base_id)
      <> ", which the plans do not hold"
  }
}

fn bag_words(bag: List(#(Int, Int))) -> String {
  "the slots ["
  <> list.map(bag, fn(held) {
    int.to_string(held.0) <> ": Spell4Base " <> int.to_string(held.1)
  })
  |> list.intersperse(", ")
  |> list.fold("", fn(joined, part) { joined <> part })
  <> "]"
}

/// The grid the distances are tried on, in metres.
const step_metres = 0.25

/// How far out the grid goes.
const farthest_metres = 40.0

/// How far beyond the aggro ring the bot prefers to stand.
const beyond_the_ring_metres = 0.5

/// The plan for the bag (bag index, Spell4Base), or why there is none. The Recall Ability item
/// (Spell4Base 7575), the House item (22919) and the Escape House item (25520) are left out of
/// the choice and of the bag a refusal names: a press of any is no fight.
pub fn plan(
  bag bag: List(#(Int, Int)),
  rows rows: Rows,
) -> Result(Plan, PlanError) {
  use #(ordered, held) <- result.try(held_in(bag:, rows:))
  use killer <- result.try(killer_of(ordered:, held:, rows:))
  use interrupter <- result.map(
    first_press(held, rows, strike: control_delay_ms, free_of_recharge: False)
    |> result.replace_error(NoInterrupter(bag: ordered)),
  )
  Plan(killer:, interrupter:)
}

/// The killer alone, for a bot that strikes and crowd-controls nothing: the press `plan` would
/// choose as its killer among the bases the plans hold (`planned`), or why those hold none.
pub fn killer(
  bag bag: List(#(Int, Int)),
  rows rows: Rows,
) -> Result(Press, PlanError) {
  use #(ordered, held) <- result.try(held_in(bag: planned(bag:, rows:), rows:))
  killer_of(ordered:, held:, rows:)
}

/// The bag entries whose base the plans hold. A bot whose bag may hold more than the level-1
/// abilities the plans cover plans its fight from these, and a refusal then names these alone.
pub fn planned(
  bag bag: List(#(Int, Int)),
  rows rows: Rows,
) -> List(#(Int, Int)) {
  list.filter(bag, fn(entry) {
    spell_plan.in_plans(rows.plans, Spell4BaseId(entry.1)) |> result.is_ok
  })
}

/// The bag in slot order without the Recall Ability, House and Escape House items, and the plan
/// of each slot's spell.
fn held_in(
  bag bag: List(#(Int, Int)),
  rows rows: Rows,
) -> Result(#(List(#(Int, Int)), List(#(#(Int, Int), Spell))), PlanError) {
  // The three items are in the bag for buttons; none is a combat ability.
  let ordered =
    list.filter(bag, fn(entry) {
      !list.contains(recall_spells.item_bases, entry.1)
    })
    |> list.sort(fn(left, right) { int.compare(left.0, right.0) })
  list.try_map(ordered, fn(entry) {
    case spell_plan.in_plans(rows.plans, Spell4BaseId(entry.1)) {
      Ok(spell) -> Ok(#(entry, spell))
      Error(Nil) ->
        Error(UnknownBase(bag_index: entry.0, spell4_base_id: entry.1))
    }
  })
  |> result.map(fn(held) { #(ordered, held) })
}

fn killer_of(
  ordered ordered: List(#(Int, Int)),
  held held: List(#(#(Int, Int), Spell)),
  rows rows: Rows,
) -> Result(Press, PlanError) {
  first_press(held, rows, strike: damage_delay_ms, free_of_recharge: True)
  |> result.replace_error(NoKiller(bag: ordered))
}

/// The distance nearest to `metres` at which the press strikes a creature.
pub fn nearest_reach(press press: Press, metres metres: Float) -> Float {
  float.min(float.max(metres, press.reach_metres.0), press.reach_metres.1)
}

fn first_press(
  held: List(#(#(Int, Int), Spell)),
  rows: Rows,
  strike strike: fn(Spell, spell_area.Areas) -> Option(Int),
  free_of_recharge free_of_recharge: Bool,
) -> Result(Press, Nil) {
  list.find_map(held, fn(entry) {
    let #(#(bag_index, base), spell) = entry
    let free =
      spell.costs == [] && { !free_of_recharge || spell.cooldown_ms == 0 }
    let strikes_damage =
      lands_ms(
        spell:,
        strike: area_damage_delay_ms,
        areas: rows.areas,
        from_ms: 0,
      )
      |> option.is_some
    case free, lands_ms(spell:, strike:, areas: rows.areas, from_ms: 0) {
      True, Some(lands_ms) ->
        press_of(bag_index:, base:, spell:, lands_ms:, strikes_damage:, rows:)
      True, None | False, _ -> Error(Nil)
    }
  })
}

/// The time of a spell's first go: its cast time, or the first go of its channel or phases.
fn first_go_ms(spell spell: Spell) -> Int {
  case spell_plan.go_times_ms(spell:) {
    [first, ..] -> int.max(first, spell.cast_time_ms)
    [] -> spell.cast_time_ms
  }
}

/// The time of a spell's last go: the last pulse of its channel or phase, never before its
/// cast time.
fn last_go_ms(spell spell: Spell) -> Int {
  case list.last(spell_plan.go_times_ms(spell:)) {
    Ok(last) -> int.max(last, spell.cast_time_ms)
    Error(Nil) -> spell.cast_time_ms
  }
}

/// The delay of the damage a spell's own effects strike with, after its go: the shortest of
/// its damage rows' delays.
fn damage_delay_ms(spell: Spell, areas: spell_area.Areas) -> Option(Int) {
  damage_delay_where(spell:, areas:, keep: fn(_) { True })
}

/// The same for the damage rows that strike a unit the press names no primary target for, by
/// the area (`Spell4Effects.targetFlags` of the area); a row aimed at the primary target alone
/// strikes nothing from a press with none.
fn area_damage_delay_ms(spell: Spell, areas: spell_area.Areas) -> Option(Int) {
  damage_delay_where(spell:, areas:, keep: fn(damage) {
    spell_plan.reaches_area(aim: damage.aim)
  })
}

fn damage_delay_where(
  spell spell: Spell,
  areas areas: spell_area.Areas,
  keep keep: fn(spell_area.DamageEffect) -> Bool,
) -> Option(Int) {
  case spell_area.of_spell(areas:, spell4_id: spell.spell4_id) {
    Ok(found) ->
      list.append(
        list.filter(found.damage, keep),
        list.map(found.ticking, fn(ticking) { ticking.damage })
          |> list.filter(keep),
      )
      |> list.map(fn(damage) { damage.delay_ms })
      |> list.reduce(int.min)
      |> option.from_result
    Error(Nil) -> None
  }
}

/// The delay of the crowd-control state a spell's own effects put on a unit past the caster,
/// after its go: the shortest of its rows' delays.
fn control_delay_ms(spell: Spell, _areas: spell_area.Areas) -> Option(Int) {
  spell_plan.payloads(spell:, as_kind: spell_plan.as_control)
  |> list.filter(fn(control) {
    spell_plan.reaches_past_caster(aim: control.aim)
  })
  |> list.map(fn(control) { control.row.delay_ms })
  |> list.reduce(int.min)
  |> option.from_result
}

/// The time from a press until the last of its strikes lands, after the last go of the spell,
/// the stages it casts and the Proxy children each starts a delay after its go (`Spell4Effects.delayTime`
/// of a Proxy row); `None` for a spell none of whose tree strikes. `from_ms` is the time the
/// spell is cast at.
fn lands_ms(
  spell spell: Spell,
  strike strike: fn(Spell, spell_area.Areas) -> Option(Int),
  areas areas: spell_area.Areas,
  from_ms from_ms: Int,
) -> Option(Int) {
  let go_ms = from_ms + last_go_ms(spell:)
  let own =
    strike(spell, areas)
    |> option.map(fn(delay_ms) { go_ms + delay_ms })
  let through_proxies =
    spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
    |> list.map(fn(proxy) {
      lands_ms(
        spell: proxy.spell,
        strike:,
        areas:,
        from_ms: go_ms + proxy.delay_ms,
      )
    })
  let through_stages =
    list.map(spell.stages, fn(stage) {
      lands_ms(spell: stage.spell, strike:, areas:, from_ms: go_ms)
    })
  [[own], through_proxies, through_stages]
  |> list.flatten
  |> option.values
  |> list.reduce(int.max)
  |> option.from_result
}

fn press_of(
  bag_index bag_index: Int,
  base base: Int,
  spell spell: Spell,
  lands_ms lands_ms: Int,
  strikes_damage strikes_damage: Bool,
  rows rows: Rows,
) -> Result(Press, Nil) {
  let cast_ms = first_go_ms(spell:)
  let alive_ms =
    int.max(
      spell.cast_time_ms,
      option.unwrap(spell_plan.duration_ms(spell:), 0),
    )
  let global_ms = option.unwrap(spell.global_cooldown.starts_for_ms, 0)
  let states_ms =
    spell_plan.tree(spell:, started: fn(_) { True })
    |> list.flat_map(fn(member) {
      spell_plan.payloads(spell: member, as_kind: spell_plan.as_control)
    })
    |> list.map(fn(control) {
      case control.row.lasts {
        lasts.For(duration_ms:) -> control.row.delay_ms + duration_ms
        lasts.UntilRemoved -> control.row.delay_ms
      }
    })
    |> list.fold(0, int.max)
  let ends_ms = list.fold([alive_ms, cast_ms + states_ms], lands_ms, int.max)
  let linger_ms = ends_ms - lands_ms
  let wait_ms =
    int.max(global_ms, int.max(ends_ms, lands_ms + spell.cooldown_ms))
  use reach <- result.try(reach_of(spell:, rows:))
  use stand_metres <- result.map(stand_of(
    reach:,
    aggro_range_metres: rows.aggro_range_metres,
  ))
  Press(
    bag_index:,
    spell4_base_id: base,
    cast_ms:,
    lands_ms:,
    linger_ms:,
    recharge_ms: spell.cooldown_ms,
    wait_ms:,
    stand_metres:,
    reach_metres: #(reach.0, reach.1),
    strikes_damage:,
    strikes_most: strikes_most(spell:, areas: rows.areas),
  )
}

/// The distances on the grid at which a creature facing the caster is struck, with a step of
/// slack either side: the nearest and the farthest, and the distances between.
fn reach_of(
  spell spell: Spell,
  rows rows: Rows,
) -> Result(#(Float, Float, List(Float)), Nil) {
  use found <- result.try(spell_area.of_spell(
    areas: rows.areas,
    spell4_id: spell.spell4_id,
  ))
  let striking = fn(metres) { strikes_at(found:, metres:) }
  let steps = float.truncate(farthest_metres /. step_metres)
  let held =
    list.repeat(Nil, steps)
    |> list.index_map(fn(_, index) { int.to_float(index + 1) *. step_metres })
    |> list.filter(fn(metres) {
      striking(metres)
      && striking(metres -. step_metres)
      && striking(metres +. step_metres)
    })
  case list.first(held), list.last(held) {
    Ok(nearest), Ok(farthest) -> Ok(#(nearest, farthest, held))
    _, _ -> Error(Nil)
  }
}

/// The most units one go of the press strikes: the largest target count among the areas of
/// the damage in its tree, the Proxy children among it (a RapidTap's damage goes are a
/// child's, with the child's area), 0 where none holds a count.
fn strikes_most(spell spell: Spell, areas areas: spell_area.Areas) -> Int {
  spell_plan.tree(spell:, started: fn(_) { True })
  |> list.filter(fn(member) {
    option.is_some(area_damage_delay_ms(member, areas))
  })
  |> list.filter_map(fn(member) {
    spell_area.of_spell(areas:, spell4_id: member.spell4_id)
  })
  |> list.filter_map(fn(found) { option.to_result(found.row, Nil) })
  |> list.fold(0, fn(most, row) { int.max(most, row.target_count) })
}

fn stand_of(
  reach reach: #(Float, Float, List(Float)),
  aggro_range_metres aggro_range_metres: Float,
) -> Result(Float, Nil) {
  let preferred = aggro_range_metres +. beyond_the_ring_metres
  list.sort(reach.2, fn(left, right) {
    float.compare(
      float.absolute_value(left -. preferred),
      float.absolute_value(right -. preferred),
    )
  })
  |> list.first
}

/// Whether a creature `metres` ahead of the caster, as a point, is struck by any go of the
/// spell's area.
fn strikes_at(found found: spell_area.SpellArea, metres metres: Float) -> Bool {
  let row = case found.row {
    Some(row) -> row
    None ->
      area.Row(
        min_range: 0.0,
        max_range: farthest_metres *. 2.0,
        degrees: 360.0,
        target_count: 1000,
        order: area.Nearest,
      )
  }
  let candidate =
    area.Candidate(
      unit_id: 1,
      at: area.Point(x: 0.0, z: float.negate(metres)),
      hit_radius: 0.0,
      health: 0,
      missing_health: 0,
    )
  let centre = area.Pose(at: area.Point(x: 0.0, z: 0.0), yaw: 0.0)
  list.index_map(found.inside_by_go, fn(inside, _) { inside })
  |> list.any(fn(inside) {
    case inside {
      None -> False
      Some(inside) ->
        area.select_ordered(
          candidates: [candidate],
          centre:,
          row:,
          inside:,
          seed: 0,
        )
        != []
    }
  })
}

/// An ability on the bot's bar, with what the turn rule reads of it.
pub type Slotted {
  Slotted(
    bag_index: Int,
    spell4_base_id: Int,
    /// Whether a heal of its tree reaches the caster.
    heals_caster: Bool,
    /// Whether a crowd-control state of its tree reaches a unit past the caster.
    stuns: Bool,
    /// The nearest and the farthest distance at which a damage of its tree strikes a
    /// creature, none for an ability that strikes none.
    reach_metres: Option(#(Float, Float)),
    /// The most units one go of it strikes, 0 where none holds a count.
    strikes_most: Int,
    costs: List(spell_plan.Cost),
    method: spell_plan.CastMethod,
    /// How long after the press its answer can be read.
    lands_ms: Int,
    /// How long after the press the next press may be made.
    free_ms: Int,
    /// Its own recharge (`Spell4.spellCoolDown`).
    recharge_ms: Int,
  )
}

/// What the bot read of its own unit's resources: the value of each resource slot, the vital
/// each slot names (`Class.vitalEnumResource00` to `07`) and its Focus, 0 with none.
pub type Pools {
  Pools(slots: Dict(Int, Float), vitals: List(Int), focus: Float)
}

/// What the turn rule reads of the fight at one press.
pub type Seen {
  Seen(
    health: Int,
    most: Int,
    pools: Pools,
    now_ms: Int,
    /// When each Spell4Base of the bar is ready again, by the bot's own presses.
    ready_ms: Dict(Int, Int),
    /// The distance to the creature.
    metres: Float,
  )
}

/// What a slay is for: a quest's counts may be met by the weakest creature that counts, a
/// hunt's by the creatures its route chose.
pub type Slaying {
  ForQuest
  ForHunt
}

/// The abilities the bar of `open` slots holds, in slot order.
pub fn bar(
  bag _bag: List(#(Int, Int)),
  loadout _loadout: Loadout,
  open _open: Int,
  rows _rows: Rows,
) -> List(Slotted) {
  []
}

/// The ability of the bar to press now, or none to wait.
pub fn turn(bar _bar: List(Slotted), seen _seen: Seen) -> Option(Slotted) {
  None
}

/// The creatures of a slay in the order they are looked for, each group together.
pub fn weakest_first(
  tables _tables: table_store.Tables,
  creatures _creatures: List(Int),
  spawned _spawned: Option(Set(Int)),
  slaying _slaying: Slaying,
) -> List(List(Int)) {
  []
}
