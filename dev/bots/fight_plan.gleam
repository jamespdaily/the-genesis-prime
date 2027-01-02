//// What a scripted client presses in a fight, chosen from the abilities its bag holds and the
//// client's rows: a killer that strikes a creature and an interrupter that crowd-controls
//// one, each with the time before its go, the time before the next press and the distances
//// it is pressed from. The rule is pure, and the server's own plans and areas answer
//// every question about reach, so the bot and the server cannot disagree about it.
////
//// ```
//// loadout (bag index ─▶ Spell4Base) + plans + areas + aggro range ─▶ plan ─▶ Plan(killer, interrupter)
//// bag + the class's loadout + open slots ─▶ bar ─▶ the abilities a route saves
//// bar + level ─▶ tiers_of_bar, amps_of_level ─▶ the tiers and AMPs saved with it
//// bar + health, resources, ready times, distance ─▶ turn ─▶ the ability to press, or a wait
//// a slay's creatures + their rows ─▶ weakest_first ─▶ the groups looked for in order
//// a group found empty ─▶ emptied ─▶ standing_groups ─▶ the groups still looked for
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
//// - **A tap ability's recharge** (RapidTap) starts when its tap window closes, the spell's
////   `thresholdTime` after the press (`opcode.0x816`), so the window is counted with it.
//// - **The price of a fight** is the health of every unit the fight brings, times what the
////   bot has taken for each point it dealt, and never under a tenth of that health: the
////   prey, each hostile unit whose aggro ring holds the stand, and each the killer's own area
////   takes from it, in the area row's order and no more than its target count. The side of the
////   prey with the lowest price is stood on. A unit with no told health makes the price
////   unknown, which is never paid. The area row's range is taken to a unit's edge, a guess:
////   the server takes it to its centre, but a strike with no area row takes any body its
////   shape touches, and the Medic's bar holds one of the same cone (Spell4 70975). The other
////   abilities of a fight, whose shapes differ, are not priced, and a unit is priced where it
////   was last told to stand, so one that walks can be missed.
//// - **The prey** of a quest is the one whose fight costs least; of a hunt, which is for
////   experience, the one with the lowest price for each point of its Creature2Difficulty
////   weight, which the server's kill experience multiplies by.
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

import bots/game_client
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{
  type ClassId, type EldanAugmentationId, type Spell4BaseId, Creature2Id,
  EldanAugmentationId, Spell4BaseId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/combatant
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/spell/spell_tier
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/pair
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
    /// The spell's own recharge (`Spell4.spellCoolDown`), with a tap ability's window.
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
    /// The area the server strikes with at this press.
    area: spell_area.SpellArea,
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

/// Whether the walker waits on for a fight to end before it saves its bar.
pub type Calm {
  Calm
  CalmOn
  /// Something still strikes it, or the wait has gone on for long enough: it fights on with
  /// the bar it has.
  NoCalm
}

/// What the walker does before a save: `before` is its health when the wait began and
/// `tries` the waits it has left. The server refuses a save in a fight, and a fight stays on
/// the walker for a while after its last blow.
pub fn calm(
  in_combat in_combat: Bool,
  health health: Int,
  before before: Int,
  tries tries: Int,
) -> Calm {
  use <- bool.guard(when: !in_combat, return: Calm)
  use <- bool.guard(when: health < before || tries <= 0, return: NoCalm)
  CalmOn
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

/// The damage the bot's casts did and the damage done on it, by which it prices a fight.
pub type Exchange {
  Exchange(dealt: Int, taken: Int)
}

/// A unit a fight may bring: where it stands, its body and the health last told of it.
pub type Hostile {
  Hostile(
    unit_id: Int,
    at: #(Float, Float, Float),
    hit_radius: Float,
    health: Option(Int),
    /// The experience weight of its Creature2Difficulty row
    /// (`clusterContributionValueDifficulty`), 0 for a creature with no such row.
    weight: Float,
  )
}

/// A fight the bot can pay: the prey, where it stands, where the bot stands and the price.
pub type Engagement {
  Engagement(
    unit_id: Int,
    unit: #(Float, Float, Float),
    stand: #(Float, Float, Float),
    price: Int,
  )
}

/// The fight chosen of the prey in sight, and the prey judged too dear.
pub type Choice {
  Choice(fight: Option(Engagement), dear: List(Int))
}

/// The damage the bot must have dealt before it prices by what it measured, and until then
/// one taken for two dealt: guesses.
const measured_past_dealt = 100_000

/// The least the bot counts it takes, one for this many dealt: a guess, so that a run with
/// no damage taken does not make every fight free.
const least_taken_one_in = 10

/// The most of its own health the bot pays for one fight, in percent: a guess.
const paid_percent = 70

/// The most prey one look prices, the nearest ones: a bound of this bot's own, a guess.
const prey_priced_most = 12

/// The most other hostile units within a strike of a prey before its fight is too dear uncounted:
/// a bound of this bot's own, a guess. With it one look tests at most `prey_priced_most` x 8
/// sides x this many units against each shape of the strike.
const units_priced_most = 32

/// What a fight with all of these units costs the bot in health, none when the health of one
/// was not told.
pub fn price_of(
  units units: List(Hostile),
  exchange exchange: Exchange,
) -> Option(Int) {
  list.try_map(units, fn(unit) { option.to_result(unit.health, Nil) })
  |> result.map(fn(healths) {
    let health = int.sum(healths)
    case exchange.dealt > measured_past_dealt {
      True ->
        int.max(
          health * exchange.taken / exchange.dealt,
          health / least_taken_one_in,
        )
      False -> health / 2
    }
  })
  |> option.from_result
}

/// Whether the bot, whose health at most is `most_health`, pays this price.
pub fn pays(price price: Option(Int), most_health most_health: Int) -> Bool {
  case price {
    Some(price) -> price * 100 <= most_health * paid_percent
    None -> False
  }
}

/// The health the fight of `prey` from `stand` costs the bot: that of the prey, of each
/// hostile unit whose aggro ring holds the stand and of each the press takes from it, facing
/// the prey. None where it cannot say.
pub fn price(
  prey prey: Hostile,
  stand stand: #(Float, Float, Float),
  hostiles hostiles: List(Hostile),
  press press: Press,
  ring_metres ring_metres: Float,
  exchange exchange: Exchange,
) -> Option(Int) {
  let centre =
    area.Pose(
      at: area.Point(x: stand.0, z: stand.2),
      yaw: game_client.yaw_toward(from: #(stand.0, stand.2), target: #(
        prey.at.0,
        prey.at.2,
      )),
    )
  let others =
    list.filter(hostiles, fn(other) { other.unit_id != prey.unit_id })
  let taken =
    struck(
      found: press.area,
      centre:,
      bodies: list.map([prey, ..others], body_of),
    )
  let woken =
    list.filter(others, fn(other) {
      creature_route.distance(stand, other.at) <=. ring_metres
      || list.contains(taken, other.unit_id)
    })
  price_of(units: [prey, ..woken], exchange:)
}

/// The eight directions around a unit a stand is tried in, on the ground's two axes, the
/// first the one of `stand_place`.
const directions = [
  #(1.0, 0.0),
  #(0.707, 0.707),
  #(0.0, 1.0),
  #(-0.707, 0.707),
  #(-1.0, 0.0),
  #(-0.707, -0.707),
  #(0.0, -1.0),
  #(0.707, -0.707),
]

/// The places `metres` from the unit in each of the eight directions.
pub fn around(
  unit unit: #(Float, Float, Float),
  metres metres: Float,
) -> List(#(Float, Float, Float)) {
  list.map(directions, fn(direction) {
    #(unit.0 +. direction.0 *. metres, unit.1, unit.2 +. direction.1 *. metres)
  })
}

/// The first of the places with the fewest of `units` within `ring_metres` of it.
pub fn emptiest(
  places places: List(#(Float, Float, Float)),
  units units: List(#(Float, Float, Float)),
  ring_metres ring_metres: Float,
) -> Result(#(Float, Float, Float), Nil) {
  list.map(places, fn(place) {
    let crowd =
      list.count(units, fn(unit) {
        creature_route.distance(place, unit) <=. ring_metres
      })
    #(crowd, place)
  })
  |> list.sort(fn(left, right) { int.compare(left.0, right.0) })
  |> list.first
  |> result.map(fn(held) { held.1 })
}

/// The side of the prey whose fight costs least, the nearest to `from` of equal ones, and its
/// price.
pub fn cheapest(
  prey prey: Hostile,
  hostiles hostiles: List(Hostile),
  press press: Press,
  ring_metres ring_metres: Float,
  exchange exchange: Exchange,
  from from: #(Float, Float, Float),
) -> #(#(Float, Float, Float), Option(Int)) {
  // What no side's ring or strike reaches is left out before any area is tried.
  let range = strike_range(press.area)
  let reached =
    list.filter(hostiles, fn(other) {
      other.unit_id != prey.unit_id
      && creature_route.distance(prey.at, other.at)
      <=. press.stand_metres
      +. float.max(ring_metres, range +. other.hit_radius)
    })
  let sides =
    around(unit: prey.at, metres: press.stand_metres)
    |> list.sort(fn(left, right) {
      float.compare(
        creature_route.distance(from, left),
        creature_route.distance(from, right),
      )
    })
  let crowded = list.length(reached) > units_priced_most
  list.map(sides, fn(stand) {
    case crowded {
      True -> #(stand, None)
      False -> #(
        stand,
        price(prey:, stand:, hostiles: reached, press:, ring_metres:, exchange:),
      )
    }
  })
  |> list.sort(fn(left, right) { none_last(left.1, right.1, int.compare) })
  |> list.first
  |> result.unwrap(#(
    stand_place(unit: prey.at, stand_metres: press.stand_metres),
    None,
  ))
}

/// The order of two things that may be unknown, an unknown one after every known one.
fn none_last(
  left: Option(a),
  right: Option(a),
  compare: fn(a, a) -> order.Order,
) -> order.Order {
  case left, right {
    Some(left), Some(right) -> compare(left, right)
    Some(_), None -> order.Lt
    None, Some(_) -> order.Gt
    None, None -> order.Eq
  }
}

/// The prey to fight, the side of it to stand on and the prey judged too dear: of the
/// `prey_priced_most` nearest to `from` that the bot pays, for a quest the one whose fight
/// costs least, and for a hunt the one whose fight costs least for its experience weight, the
/// nearest of equal ones.
pub fn safest(
  prey prey: List(Hostile),
  hostiles hostiles: List(Hostile),
  press press: Press,
  ring_metres ring_metres: Float,
  exchange exchange: Exchange,
  most_health most_health: Int,
  from from: #(Float, Float, Float),
  slaying slaying: Slaying,
) -> Choice {
  let judged =
    list.sort(prey, fn(left, right) {
      float.compare(
        creature_route.distance(from, left.at),
        creature_route.distance(from, right.at),
      )
      |> order.break_tie(int.compare(left.unit_id, right.unit_id))
    })
    |> list.take(prey_priced_most)
    |> list.map(fn(one) {
      let #(stand, price) =
        cheapest(prey: one, hostiles:, press:, ring_metres:, exchange:, from:)
      case price, pays(price:, most_health:) {
        Some(price), True ->
          Ok(#(
            one.weight,
            Engagement(unit_id: one.unit_id, unit: one.at, stand:, price:),
          ))
        _, _ -> Error(one.unit_id)
      }
    })
  let #(paid, dear) = result.partition(judged)
  // `partition` gives each list in reverse.
  let fight =
    list.reverse(paid)
    |> list.sort(fn(left, right) {
      let #(left_weight, left) = left
      let #(right_weight, right) = right
      case slaying {
        ForQuest -> int.compare(left.price, right.price)
        ForHunt ->
          none_last(
            price_by_weight(left.price, left_weight),
            price_by_weight(right.price, right_weight),
            float.compare,
          )
      }
    })
    |> list.first
    |> result.map(pair.second)
    |> option.from_result
  Choice(fight:, dear: list.reverse(dear))
}

/// The price for each point of the prey's experience weight, none for prey that pays none.
fn price_by_weight(price: Int, weight: Float) -> Option(Float) {
  use <- bool.guard(when: weight <=. 0.0, return: None)
  Some(int.to_float(price) /. weight)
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

/// The bag entries whose base the plans hold. A bot whose bag may hold an ability the plans
/// do not plans its fight from these, and a refusal then names these alone.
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
  let alive_ms = alive_ms(spell:)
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
  let recharge_ms = recharge_ms(spell:)
  let wait_ms = int.max(global_ms, int.max(ends_ms, lands_ms + recharge_ms))
  use found <- result.try(spell_area.of_spell(
    areas: rows.areas,
    spell4_id: spell.spell4_id,
  ))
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
    recharge_ms:,
    wait_ms:,
    stand_metres:,
    reach_metres: #(reach.0, reach.1),
    strikes_damage:,
    area: found,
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
  let ahead =
    area.Candidate(
      unit_id: 1,
      at: area.Point(x: 0.0, z: float.negate(metres)),
      hit_radius: 0.0,
      health: 0,
      missing_health: 0,
    )
  struck(
    found:,
    centre: area.Pose(at: area.Point(x: 0.0, z: 0.0), yaw: 0.0),
    bodies: [ahead],
  )
  != []
}

/// The area row of a strike, or, for a spell with none, one that only the shapes bound.
fn row_of(found found: spell_area.SpellArea) -> area.Row {
  option.unwrap(
    found.row,
    area.Row(
      min_range: 0.0,
      max_range: farthest_metres *. 2.0,
      degrees: 360.0,
      target_count: 1000,
      order: area.Nearest,
    ),
  )
}

/// How far from its centre the strike takes a unit's centre at most: the area row's range,
/// and no farther than its farthest shape of any go (`area.farthest_of`).
fn strike_range(found: spell_area.SpellArea) -> Float {
  let row = row_of(found:)
  found.inside_by_go
  |> option.values
  |> list.try_map(fn(inside) {
    option.to_result(area.farthest_of(inside:), Nil)
  })
  |> result.try(list.reduce(_, float.max))
  |> result.map(float.min(row.max_range, _))
  |> result.unwrap(row.max_range)
}

/// A hostile unit as the server's area takes it. Its missing health is not told, so an order
/// by it takes the units as at full health: a guess.
fn body_of(unit: Hostile) -> area.Candidate {
  area.Candidate(
    unit_id: unit.unit_id,
    at: area.Point(x: unit.at.0, z: unit.at.2),
    hit_radius: unit.hit_radius,
    health: option.unwrap(unit.health, 0),
    missing_health: 0,
  )
}

/// Past any distance a strike is judged at, in metres.
const any_metres = 1.0e9

/// The units of these the spell's area takes, struck from `centre`: at each go those inside
/// it, the row's range taken to a unit's edge, in the row's order and as many as its target
/// count. A random order is drawn with seed 0: a guess.
fn struck(
  found found: spell_area.SpellArea,
  centre centre: area.Pose,
  bodies bodies: List(area.Candidate),
) -> List(Int) {
  let row = row_of(found:)
  // The units inside are left only the row's order and count.
  let taking =
    area.Row(..row, min_range: 0.0, max_range: any_metres, degrees: 360.0)
  found.inside_by_go
  |> option.values
  |> list.unique
  |> list.flat_map(fn(inside) {
    let held =
      list.filter(bodies, fn(body) {
        let row = area.Row(..row, max_range: row.max_range +. body.hit_radius)
        area.select_ordered(candidates: [body], centre:, row:, inside:, seed: 0)
        != []
      })
    area.select_ordered(
      candidates: held,
      centre:,
      row: taking,
      inside: area.InsideRow,
      seed: 0,
    )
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
    reach_metres: Option(List(#(Float, Float))),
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
    /// The crowd-control states that keep the caster from it (`Spell4.casterCCConditions`),
    /// one bit each.
    cc_mask: Int,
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
    /// The crowd-control states the caster holds.
    held: List(CrowdControlState),
    /// The Spell4Bases left alone for the rest of this fight.
    barred: Set(Int),
  )
}

/// What a slay is for: a quest's counts may be met by the weakest creature that counts, a
/// hunt's by the creatures its route chose.
pub type Slaying {
  ForQuest
  ForHunt
}

/// The abilities the bar of `open` slots holds, in slot order: the level-1 abilities, the
/// first later ability that heals the caster, the later abilities that strike on a recharge,
/// the other healing ones, then the other striking ones, each by the level that gives it.
/// The abilities are those of the bag the class learns at no AMP's pick whose plan the server
/// holds.
pub fn bar(
  bag bag: List(#(Int, Int)),
  loadout loadout: Loadout,
  open open: Int,
  rows rows: Rows,
) -> List(Slotted) {
  let #(first, later) =
    list.filter_map(bag, fn(entry) {
      let #(bag_index, base) = entry
      use level <- result.try(gained_at(loadout:, base:))
      use held <- result.map(slotted(bag_index:, base:, rows:))
      #(level, held)
    })
    |> list.sort(fn(left, right) {
      int.compare(left.0, right.0)
      |> order.break_tie(int.compare(
        { left.1 }.bag_index,
        { right.1 }.bag_index,
      ))
    })
    |> list.partition(fn(held) { held.0 == 1 })
    |> fn(parts) {
      #(list.map(parts.0, pair.second), list.map(parts.1, pair.second))
    }
  let heals = list.filter(later, fn(held) { held.heals_caster })
  let strikes =
    list.filter(later, fn(held) { option.is_some(held.reach_metres) })
  [
    first,
    list.take(heals, 1),
    list.filter(strikes, fn(held) { held.recharge_ms > 0 }),
    heals,
    strikes,
  ]
  |> list.flatten
  |> list.unique
  |> list.take(open)
}

/// The level the loadout gives the ability at, none for one it gives only by an AMP or not at
/// all.
fn gained_at(loadout loadout: Loadout, base base: Int) -> Result(Int, Nil) {
  let base = Spell4BaseId(base)
  use <- bool.guard(when: list.contains(loadout.abilities, base), return: Ok(1))
  list.find_map(loadout.later, fn(unlock) {
    case unlock.base == base, unlock.gate {
      True, None -> Ok(unlock.level)
      _, _ -> Error(Nil)
    }
  })
}

/// What the turn rule reads of the ability in a bag slot, none for one the plans do not hold.
/// A heal of its tree reaches the caster when it is aimed at it, or at the primary target of a
/// spell a Proxy casts on the caster. Its strikes are reached from where the caster stands: by
/// the areas of the spells of its tree the press casts or a Proxy starts on the caster, each
/// with its own span of distances.
pub fn slotted(
  bag_index bag_index: Int,
  base base: Int,
  rows rows: Rows,
) -> Result(Slotted, Nil) {
  use spell <- result.map(spell_plan.in_plans(rows.plans, Spell4BaseId(base)))
  let tree = spell_plan.tree_started(spell:, started: fn(_) { True })
  let heals_caster =
    list.any(tree, fn(member) {
      list.any(
        spell_plan.payloads(spell: member.0, as_kind: spell_plan.as_heal),
        fn(heal) {
          spell_plan.reaches_caster(aim: heal.aim)
          || member.1 == spell_plan.Proxied(target: spell_plan.OnCaster)
          && spell_plan.reaches_primary_target(aim: heal.aim)
        },
      )
    })
  let stuns =
    list.any(tree, fn(member) {
      option.is_some(control_delay_ms(member.0, rows.areas))
    })
  let strike_ms =
    lands_ms(
      spell:,
      strike: area_damage_delay_ms,
      areas: rows.areas,
      from_ms: 0,
    )
  let reaches =
    list.filter_map(tree, fn(member) {
      let from_caster = case member.1 {
        spell_plan.Pressed -> True
        spell_plan.Proxied(target:) -> target == spell_plan.OnCaster
        spell_plan.FromProc(..) -> False
      }
      case
        from_caster
        && option.is_some(area_damage_delay_ms(member.0, rows.areas))
      {
        True -> reach_of(spell: member.0, rows:)
        False -> Error(Nil)
      }
    })
  // With no such area the pressed spell's own gives the reach.
  let reaches = case reaches {
    [] -> result.values([reach_of(spell:, rows:)])
    _ -> reaches
  }
  let reach_metres = case strike_ms, reaches {
    Some(_), [_, ..] ->
      Some(list.map(reaches, fn(reach) { #(reach.0, reach.1) }))
    _, _ -> None
  }
  Slotted(
    bag_index:,
    spell4_base_id: base,
    heals_caster:,
    stuns:,
    reach_metres:,
    strikes_most: strikes_most(spell:, areas: rows.areas),
    costs: spell.costs,
    method: spell.method,
    lands_ms: option.unwrap(strike_ms, last_go_ms(spell:)),
    free_ms: free_ms(spell:),
    recharge_ms: recharge_ms(spell:),
    cc_mask: spell.caster_cc_mask,
  )
}

/// How long the spell's own recharge holds the next press back, counted as `Spell4.spellCoolDown`
/// is from the strike, plus a tap ability's window, which passes before its recharge starts.
fn recharge_ms(spell spell: Spell) -> Int {
  case spell.method, spell.cooldown_ms {
    spell_plan.RapidTap, cooldown_ms if cooldown_ms > 0 ->
      spell.threshold_ms + cooldown_ms
    _, cooldown_ms -> cooldown_ms
  }
}

/// The life of a cast: its cast time or its duration, whichever is longer.
fn alive_ms(spell spell: Spell) -> Int {
  int.max(spell.cast_time_ms, option.unwrap(spell_plan.duration_ms(spell:), 0))
}

/// How long after a press the server takes the next one: its global cooldown, the life of its
/// cast and the last of its gos.
fn free_ms(spell spell: Spell) -> Int {
  list.fold(
    [alive_ms(spell:), last_go_ms(spell:)],
    option.unwrap(spell.global_cooldown.starts_for_ms, 0),
    int.max,
  )
}

/// How long a press that was refused is left alone.
pub const refused_wait_ms = 3000

/// How many free strikes in a row are refused before the fight is given up: a stun passes in
/// less, a guess.
pub const strikes_refused_most = 5

/// Whether a refused press ends the fight, with the free strikes refused in a row so far:
/// `Ok` with their new number while it goes on. Only the free strike's refusals count, as
/// nothing is left to press without it.
pub fn refused(
  ability ability: Slotted,
  before before: Int,
) -> Result(Int, Nil) {
  let free =
    ability.costs == []
    && ability.recharge_ms == 0
    && option.is_some(ability.reach_metres)
  case free {
    False -> Ok(before)
    True if before + 1 >= strikes_refused_most -> Error(Nil)
    True -> Ok(before + 1)
  }
}

/// The ability of the bar to press now, or none to wait. Below half health it heals, else
/// stuns; then it strikes with a recharge, then with a cost, then for free. Each is ready,
/// paid for, masked by no state held on the walker and not barred, and a strike reaches the
/// creature. An ability a second press lets go of
/// (ChargeRelease, PressHold) is never pressed.
pub fn turn(bar bar: List(Slotted), seen seen: Seen) -> Option(Slotted) {
  let usable =
    list.filter(bar, fn(held) {
      held.method != spell_plan.ChargeRelease
      && held.method != spell_plan.PressHold
      && case dict.get(seen.ready_ms, held.spell4_base_id) {
        Ok(ready_ms) -> ready_ms <= seen.now_ms
        Error(Nil) -> True
      }
      && result.is_error(crowd_control.first_masked(
        mask: held.cc_mask,
        held: seen.held,
      ))
      && !set.contains(seen.barred, held.spell4_base_id)
      && list.all(held.costs, paid(_, seen.pools))
      && case held.reach_metres {
        Some(spans) ->
          list.any(spans, fn(span) {
            seen.metres >=. span.0 -. 0.01 && seen.metres <=. span.1 +. 0.01
          })
        None -> True
      }
    })
  let low = seen.health * 2 < seen.most
  let strikes = fn(held: Slotted) { option.is_some(held.reach_metres) }
  [
    fn(held: Slotted) { low && held.heals_caster },
    fn(held: Slotted) { low && held.stuns },
    fn(held: Slotted) { strikes(held) && held.recharge_ms > 0 },
    fn(held: Slotted) { strikes(held) && held.costs != [] },
    fn(held: Slotted) { strikes(held) },
  ]
  |> list.find_map(list.find(usable, _))
  |> option.from_result
}

/// Whether the bot holds what the cost takes, as the server checks it (`unit/cast/cost`): the
/// whole points of a slot, of a slot that names the class vital (a class with none pays
/// nothing), or of Focus. A cost no rule of the server holds is never paid.
fn paid(cost: spell_plan.Cost, pools: Pools) -> Bool {
  let holds = fn(slot, amount) {
    float.truncate(result.unwrap(dict.get(pools.slots, slot), 0.0))
    >= int.absolute_value(amount)
  }
  let holds_focus = fn(amount) { float.truncate(pools.focus) >= amount }
  let holds_vital = fn(vital, amount) {
    let slots =
      list.index_map(pools.vitals, fn(named, slot) { #(named, slot) })
      |> list.key_filter(vital)
    slots == [] || list.any(slots, holds(_, amount))
  }
  case cost {
    spell_plan.SlotCost(slot:, amount:, ..)
    | spell_plan.SpendAllCost(slot:, amount:, ..) -> holds(slot, amount)
    spell_plan.ClassVitalCost(vital:, amount:) -> holds_vital(vital, amount)
    spell_plan.RowClassCost(vital:, amount:) ->
      case vital == class_resource.focus_vital {
        True -> holds_focus(amount)
        False -> holds_vital(vital, amount)
      }
    spell_plan.FocusCost(amount:) -> holds_focus(amount)
    spell_plan.UnheldCost(..) | spell_plan.UnreadSpendCost(..) -> False
  }
}

/// The 12 slots of an action set's Save (0x00B1) with the bar in its open slots, 0 for an empty
/// one (`opcode.0xb1`).
pub fn action_set(
  bar bar: List(Slotted),
  open_slots open_slots: List(Int),
) -> List(Int) {
  let held =
    list.zip(open_slots, list.map(bar, fn(held) { held.spell4_base_id }))
    |> dict.from_list
  list.repeat(Nil, 12)
  |> list.index_map(fn(_, slot) { result.unwrap(dict.get(held, slot), 0) })
}

/// What a Save (0x00B1) spends besides the bar: each ability's tier above 1, by Spell4Base id,
/// and the AMPs the set holds, by EldanAugmentation id.
pub type Kit {
  Kit(tiers: List(#(Int, Int)), amps: List(Int))
}

/// The tiers a bar's abilities are raised to at the level: the strikes first in bar order,
/// then the others, each to the highest tier that the level opens and the points left pay for
/// (`spell_tier`). An ability that stays at tier 1 is not listed. The order of the picks is the
/// bot's own guess.
pub fn tiers_of_bar(
  bar bar: List(Slotted),
  tiers tiers: spell_tier.SpellTiers,
  points points: Int,
  level level: Int,
) -> List(#(Int, Int)) {
  let #(strikes, others) =
    list.partition(bar, fn(held) { option.is_some(held.reach_metres) })
  list.append(strikes, others)
  |> list.fold(#(points, []), fn(spent, held) {
    let #(left, raised) = spent
    let base = Spell4BaseId(held.spell4_base_id)
    case highest_bought(tiers:, base:, points: left, level:) {
      Ok(#(tier, cost)) -> #(left - cost, [
        #(held.spell4_base_id, tier),
        ..raised
      ])
      Error(Nil) -> spent
    }
  })
  |> pair.second
  |> list.reverse
}

/// The highest tier above 1 of the base that the level opens and the points pay for, with its
/// cost from tier 1.
fn highest_bought(
  tiers tiers: spell_tier.SpellTiers,
  base base: Spell4BaseId,
  points points: Int,
  level level: Int,
) -> Result(#(Int, Int), Nil) {
  spell_tier.tiers_above_1(tiers:, base:)
  |> list.filter_map(fn(row) {
    let tier = row.0
    use needed <- result.try(spell_tier.level_needed(tiers:, tier:))
    use cost <- result.try(spell_tier.change_cost(
      tiers:,
      base:,
      from: 1,
      to: tier,
    ))
    case needed <= level && cost <= points {
      True -> Ok(#(tier, cost))
      False -> Error(Nil)
    }
  })
  |> list.last
}

/// The tier edits that turn the held tiers into the wanted ones, as the builder sends only
/// what differs (`opcode.0xb1`): each wanted tier not held, and tier 1 for each held ability
/// that wants none, since the server keeps and counts an unnamed ability's tier. A held
/// alternate is left out: its tier is its ability's, and the server refuses an edit of it (18).
pub fn tier_changes(
  wanted wanted: List(#(Int, Int)),
  held held: List(#(Int, Int)),
  tiers tiers: spell_tier.SpellTiers,
) -> List(#(Int, Int)) {
  let alternates =
    list.filter_map(held, fn(pick) {
      spell_tier.alternate_of(tiers:, base: Spell4BaseId(pick.0))
    })
  let given_back =
    list.filter_map(held, fn(pick) {
      let base = pick.0
      case
        list.contains(alternates, Spell4BaseId(base))
        || result.is_ok(list.key_find(wanted, base))
      {
        True -> Error(Nil)
        False -> Ok(#(base, 1))
      }
    })
  list.filter(wanted, fn(pick) { !list.contains(held, pick) })
  |> list.append(given_back)
}

/// The AMPs a set holds after a save at the level: the held ones, which the server does not
/// let a save leave out (43), then by category and tier each of the class's AMPs that the
/// client's check lets the list take (`amp_spec.check`, `0x1403d02a0`), until none fits. The
/// order of the picks is the bot's own guess: it weighs no AMP's effect.
pub fn amps_of_level(
  tables tables: table_store.Tables,
  class_id class_id: ClassId,
  level level: Int,
  held held: List(Int),
) -> List(Int) {
  let rows =
    eldan_augmentation.all(tables)
    |> list.filter(fn(row) { row.class_id == class_id.value })
    |> list.sort(fn(left, right) {
      int.compare(
        left.eldan_augmentation_category_id,
        right.eldan_augmentation_category_id,
      )
      |> order.break_tie(int.compare(left.category_tier, right.category_tier))
      |> order.break_tie(int.compare(left.id, right.id))
    })
    |> list.map(fn(row) { EldanAugmentationId(row.id) })
  let fits = amp_spec.check(
    specs: amp_spec.specs(tables:),
    class_id:,
    level:,
    held: list.map(held, EldanAugmentationId),
    picks: _,
  )
  widened(rows:, held: list.map(held, EldanAugmentationId), picks: [], fits:)
  |> list.map(fn(id) { id.value })
}

/// The held AMPs and the picks, with each further row that still `fits`, one pass after
/// another until a pass adds none: a row may fit only once a later one is in.
fn widened(
  rows rows: List(EldanAugmentationId),
  held held: List(EldanAugmentationId),
  picks picks: List(EldanAugmentationId),
  fits fits: fn(List(EldanAugmentationId)) -> Result(Nil, amp_spec.Refusal),
) -> List(EldanAugmentationId) {
  let wider =
    list.fold(rows, picks, fn(picks, id) {
      use <- bool.guard(
        when: list.contains(held, id) || list.contains(picks, id),
        return: picks,
      )
      let more = list.append(picks, [id])
      case fits(more) {
        Ok(Nil) -> more
        Error(_) -> picks
      }
    })
  case wider == picks {
    True -> list.append(held, picks)
    False -> widened(rows:, held:, picks: wider, fits:)
  }
}

/// The creatures known to stand nowhere, each until the time its respawn is due, with those
/// of a group that was just looked for and not found.
pub fn emptied(
  empty empty: Dict(Int, Int),
  group group: List(Int),
  until_ms until_ms: Int,
) -> Dict(Int, Int) {
  list.fold(group, empty, fn(empty, creature) {
    dict.insert(empty, creature, until_ms)
  })
}

/// The groups of a slay still to look for: one whose creatures are all known to stand nowhere
/// is left out, save the last, which is always looked for.
pub fn standing_groups(
  groups groups: List(List(Int)),
  empty empty: Dict(Int, Int),
  now_ms now_ms: Int,
) -> List(List(Int)) {
  case groups {
    [group, next, ..rest] -> {
      let later = standing_groups(groups: [next, ..rest], empty:, now_ms:)
      let stands_nowhere =
        list.all(group, fn(creature) {
          case dict.get(empty, creature) {
            Ok(until_ms) -> now_ms < until_ms
            Error(Nil) -> False
          }
        })
      case stands_nowhere {
        True -> later
        False -> [group, ..later]
      }
    }
    _ -> groups
  }
}

/// The creatures of a slay in the order they are looked for, each group together. A hunt looks
/// for all at once. A quest's counts are met by any that counts, so it looks for the weakest
/// first: the lowest `Creature2Difficulty.rankValue`, then the lowest `Creature2.minLevel`, a
/// creature with neither row last. A group is one rank over a band of levels (`group_levels`),
/// so that the walker still picks the loneliest of creatures much alike. Those with no loaded
/// spawn are left out, unless none has one.
pub fn weakest_first(
  tables tables: table_store.Tables,
  creatures creatures: List(Int),
  spawned spawned: Option(Set(Int)),
  slaying slaying: Slaying,
) -> List(List(Int)) {
  case slaying {
    ForHunt -> [creatures]
    ForQuest -> {
      let standing = case spawned {
        Some(spawned) -> list.filter(creatures, set.contains(spawned, _))
        None -> creatures
      }
      case standing {
        [] -> [creatures]
        _ ->
          list.map(standing, fn(creature) {
            #(weakness(tables:, creature:), creature)
          })
          |> list.sort(fn(left, right) { compare_weakness(left.0, right.0) })
          |> banded
      }
    }
  }
}

/// How many levels one group of a slay spans, from its weakest creature's: a guess, the width
/// of the band a hunt takes its prey from.
const group_levels = 4

/// The creatures, weakest first, cut into groups of one rank and one band of levels.
fn banded(sorted: List(#(Option(#(Int, Int)), Int))) -> List(List(Int)) {
  case sorted {
    [] -> []
    [#(weakest, creature), ..rest] -> {
      let #(alike, stronger) =
        list.split_while(rest, fn(other) { in_one_band(weakest, other.0) })
      [[creature, ..list.map(alike, pair.second)], ..banded(stronger)]
    }
  }
}

fn in_one_band(
  weakest: Option(#(Int, Int)),
  other: Option(#(Int, Int)),
) -> Bool {
  case weakest, other {
    Some(#(rank, level)), Some(#(other_rank, other_level)) ->
      rank == other_rank && other_level < level + group_levels
    None, None -> True
    Some(_), None | None, Some(_) -> False
  }
}

/// The rank and level a creature's rows give it, none without them.
fn weakness(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Option(#(Int, Int)) {
  creature_rows(tables:, creature:)
  |> result.map(fn(rows) { #({ rows.1 }.rank_value, { rows.0 }.min_level) })
  |> option.from_result
}

/// The rows of a creature and of its difficulty, `Error(Nil)` without both.
pub fn creature_rows(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Result(
  #(creature2.Creature2, creature2_difficulty.Creature2Difficulty),
  Nil,
) {
  use row <- result.try(
    creature2.get(tables:, id: Creature2Id(creature))
    |> result.replace_error(Nil),
  )
  creature2_difficulty.get(tables:, id: creature2.creature2_difficulty_id(row))
  |> result.map(fn(difficulty) { #(row, difficulty) })
  |> result.replace_error(Nil)
}

fn compare_weakness(
  left: Option(#(Int, Int)),
  right: Option(#(Int, Int)),
) -> order.Order {
  use left, right <- none_last(left, right)
  int.compare(left.0, right.0)
  |> order.break_tie(int.compare(left.1, right.1))
}

/// Why the walker leaves a creature out of its fights.
pub type LeftOut {
  /// The client's `SetPlayerTarget` refuses it (`0x14055b0e0`).
  NotTargetable
  /// It is drawn as a lying body (`Creature2.uiFlags` 0x100).
  LyingBody
  /// Its health takes longer than `kill_ms_most` at the walker's damage a second.
  OutOfReach
  /// A fight on one of its units was given up (`Unended`, or a unit the walker could not
  /// reach).
  FightGivenUp
  /// It struck the bot before a death in a hunt of it.
  KilledTheBot
}

/// What is said of a creature left out, before "it" or after the creature's name.
pub fn left_words(why why: LeftOut) -> String {
  case why {
    NotTargetable -> "no player can target"
    LyingBody -> "no player can strike"
    OutOfReach -> "the bot cannot kill"
    FightGivenUp -> "the bot gave up a fight on"
    KilledTheBot -> "the bot was killed by"
  }
}

/// The damage a second the walker is taken to do before it has measured its own: a guess.
pub const damage_a_second_guess = 300

/// The longest the walker takes over one kill: a guess.
pub const kill_ms_most = 300_000

/// Whether the walker may fight the creature: one the client lets a player target, does not
/// draw as a lying body, and whose `health`, when told, the walker takes in `kill_ms_most`.
pub fn may_be_fought(
  creature creature: creature2.Creature2,
  health health: Option(Int),
  damage_a_second damage_a_second: Int,
) -> Result(Nil, LeftOut) {
  use <- bool.guard(
    when: combatant.drawn_dead(creature:),
    return: Error(LyingBody),
  )
  use <- bool.guard(
    when: combatant.refused_as_target(creature:),
    return: Error(NotTargetable),
  )
  case health {
    Some(health) ->
      case health * 1000 / int.max(damage_a_second, 1) > kill_ms_most {
        True -> Error(OutOfReach)
        False -> Ok(Nil)
      }
    None -> Ok(Nil)
  }
}

/// The creatures of a slay the walker leaves out by their rows, with why. A creature with
/// no row is not left out.
pub fn left_out(
  tables tables: table_store.Tables,
  creatures creatures: List(Int),
) -> List(#(Int, LeftOut)) {
  use creature <- list.filter_map(creatures)
  let judged =
    creature2.get(tables:, id: Creature2Id(creature))
    |> result.map(may_be_fought(
      creature: _,
      health: None,
      damage_a_second: damage_a_second_guess,
    ))
    |> result.unwrap(Ok(Nil))
  case judged {
    Error(why) -> Ok(#(creature, why))
    Ok(Nil) -> Error(Nil)
  }
}

/// The creatures of a slay the walker may fight (`left_out`), or why it may fight none.
pub fn fightable(
  tables tables: table_store.Tables,
  creatures creatures: List(Int),
) -> Result(List(Int), List(#(Int, LeftOut))) {
  let left = left_out(tables:, creatures:)
  let kept =
    list.filter(creatures, fn(creature) {
      list.key_find(left, creature) == Error(Nil)
    })
  case kept, left {
    [], [_, ..] -> Error(left)
    _, _ -> Ok(kept)
  }
}

/// What the walker heard of its fights, kept between reads.
pub type Foes {
  Foes(
    /// The last health told of each unit, by its creation and each 0x937.
    health: Dict(Int, Int),
    /// The last maximum health told of each unit, by its creation and each 0x93a.
    max_health: Dict(Int, Int),
    /// The caster of each cast a 0x7ff started.
    casters: Dict(Int, Int),
    /// The damage each unit's casts did on the walker in its fight, and when the first did.
    struck: Dict(Int, #(Int, Int)),
    /// The units that hold a threat toward the walker (0x908, 0x90a).
    threats: Set(Int),
    /// The units the walker gave up: it could not reach or kill them.
    given_up: Set(Int),
    /// The units a fight was given up on since the last hunt began: those of `given_up`, kept
    /// when their own fight ends, and the unit a slay stopped at because it would not die.
    gave_up_on: Set(Int),
    /// The units that did damage on the walker since it was last alone and rested.
    strikers: Set(Int),
    /// The crowd-control states that stand on the walker, by instance (0x87f, 0x880).
    held: Dict(Int, CrowdControlState),
    /// The abilities (Spell4Base) left alone until the walker's fight ends.
    barred: Set(Int),
    /// The damage the walker's casts did, and the time it spent in the turns of its fights.
    dealt: Int,
    fought_ms: Int,
    /// The damage the casts of others did on the walker.
    taken: Int,
  )
}

pub fn no_foes() -> Foes {
  Foes(
    health: dict.new(),
    max_health: dict.new(),
    casters: dict.new(),
    struck: dict.new(),
    threats: set.new(),
    given_up: set.new(),
    gave_up_on: set.new(),
    strikers: set.new(),
    held: dict.new(),
    barred: set.new(),
    dealt: 0,
    fought_ms: 0,
    taken: 0,
  )
}

/// What the walker `own` holds of its fights after these fight events, read at `now_ms`.
pub fn heard(
  foes foes: Foes,
  events events: List(game_client.FightEvent),
  own own: Int,
  now_ms now_ms: Int,
) -> Foes {
  use foes, event <- list.fold(events, foes)
  case event {
    game_client.Started(cast_id:, caster_unit_id:, ..) ->
      Foes(..foes, casters: dict.insert(foes.casters, cast_id, caster_unit_id))
    game_client.Went(cast_id:, targets:) ->
      case dict.get(foes.casters, cast_id) {
        Ok(caster) if caster == own ->
          Foes(
            ..foes,
            dealt: foes.dealt
              + damage_of(
                list.filter(targets, fn(target) { target.0 != own })
                |> list.flat_map(pair.second),
              ),
          )
        Ok(caster) ->
          case damage_of(list.flatten(list.key_filter(targets, own))) {
            0 -> foes
            damage ->
              Foes(
                ..foes,
                taken: foes.taken + damage,
                strikers: set.insert(foes.strikers, caster),
                struck: dict.upsert(foes.struck, caster, fn(held) {
                  case held {
                    Some(#(sum, first_ms)) -> #(sum + damage, first_ms)
                    None -> #(damage, now_ms)
                  }
                }),
              )
          }
        Error(Nil) -> foes
      }
    game_client.HealthIs(unit_id:, health:) ->
      Foes(..foes, health: dict.insert(foes.health, unit_id, health))
    game_client.Targeted(unit_id:, target_unit_id:, threat:)
      if target_unit_id == own
    -> threatened(foes, unit_id:, threat:)
    game_client.Threatens(unit_id:, other_unit_id:, threat:)
      if other_unit_id == own
    -> threatened(foes, unit_id:, threat:)
    game_client.InCombat(unit_id:, in_combat: False) ->
      Foes(
        ..foes,
        struck: dict.delete(foes.struck, unit_id),
        threats: set.delete(foes.threats, unit_id),
        given_up: set.delete(foes.given_up, unit_id),
        barred: case unit_id == own {
          True -> set.new()
          False -> foes.barred
        },
      )
    _ -> foes
  }
}

fn damage_of(blows: List(game_client.Blow)) -> Int {
  list.fold(blows, 0, fn(sum, blow) {
    sum + blow.health_damage + blow.shield_absorbed
  })
}

fn threatened(foes: Foes, unit_id unit_id: Int, threat threat: Int) -> Foes {
  let threats = case threat {
    0 -> set.delete(foes.threats, unit_id)
    _ -> set.insert(foes.threats, unit_id)
  }
  Foes(..foes, threats:)
}

/// The shortest time of striking the walker's own damage is judged from: a guess.
const measured_after_ms = 10_000

/// The walker's damage a second in the turns of its fights, the guess until it has enough.
pub fn damage_a_second(foes foes: Foes) -> Int {
  case foes.fought_ms >= measured_after_ms && foes.dealt > 0 {
    True -> int.max(foes.dealt * 1000 / foes.fought_ms, 1)
    False -> damage_a_second_guess
  }
}

/// A unit that fights the walker: what its casts have cost the walker a second, and the
/// health it has left.
pub type Attacker {
  Attacker(unit_id: Int, damage_a_second: Int, health: Int)
}

/// The shortest time a unit's damage is spread over: one strike alone is no rate. A guess.
const rate_over_ms = 3000

/// The units in a fight that struck the walker or hold a threat toward it, of those it still
/// holds alive and has not given up.
pub fn attackers(
  foes foes: Foes,
  fighting fighting: Set(Int),
  living living: fn(Int) -> Bool,
  now_ms now_ms: Int,
) -> List(Attacker) {
  set.union(set.from_list(dict.keys(foes.struck)), foes.threats)
  |> set.to_list
  |> list.filter(fn(unit_id) {
    set.contains(fighting, unit_id)
    && !set.contains(foes.given_up, unit_id)
    && living(unit_id)
  })
  |> list.map(fn(unit_id) {
    let damage_a_second = case dict.get(foes.struck, unit_id) {
      Ok(#(damage, first_ms)) ->
        damage * 1000 / int.max(now_ms - first_ms, rate_over_ms)
      Error(Nil) -> 0
    }
    Attacker(
      unit_id:,
      damage_a_second:,
      health: result.unwrap(dict.get(foes.health, unit_id), 1),
    )
  })
}

/// The attacker to strike: the one with the most damage a second for its health left, whose
/// death takes the most from what strikes the walker for the least striking.
pub fn next_struck(attackers attackers: List(Attacker)) -> Option(Int) {
  list.sort(attackers, fn(left, right) {
    int.compare(
      right.damage_a_second * int.max(left.health, 1),
      left.damage_a_second * int.max(right.health, 1),
    )
    |> order.break_tie(int.compare(left.health, right.health))
    |> order.break_tie(int.compare(left.unit_id, right.unit_id))
  })
  |> list.first
  |> option.from_result
  |> option.map(fn(attacker) { attacker.unit_id })
}

/// The unit to draw out before the walker fights `counted` from `stand`: of the `others`
/// whose aggro ring holds that place, the one farthest from the counted unit, which leaves
/// the rest where they stand.
pub fn drawn_first(
  counted counted: #(Int, #(Float, Float, Float)),
  others others: List(#(Int, #(Float, Float, Float))),
  stand stand: #(Float, Float, Float),
  ring_metres ring_metres: Float,
) -> Option(#(Int, #(Float, Float, Float))) {
  list.filter(others, fn(other) {
    other.0 != counted.0
    && creature_route.distance(stand, other.1) <=. ring_metres
  })
  |> list.sort(fn(left, right) {
    float.compare(
      creature_route.distance(counted.1, right.1),
      creature_route.distance(counted.1, left.1),
    )
    |> order.break_tie(int.compare(left.0, right.0))
  })
  |> list.first
  |> option.from_result
}

/// How a fight goes on one unit: its health when the walker first struck it and at its
/// lowest, how long that lowest has stood, and how long the walker has struck it.
pub type Progress {
  Progress(first: Int, lowest: Int, still_ms: Int, struck_ms: Int)
}

/// What one turn of a fight spent: the unit's health after it and its time, or a press the
/// server refused, which is no turn.
pub type Turned {
  Struck(health: Int, ms: Int)
  Refused
}

/// Why a fight on a unit is given up.
pub type Unended {
  /// Its lowest health did not fall for `still_ms_most`.
  HealthStood
  /// At the rate its health falls, its death takes longer than `kill_ms_most`.
  TooSlow
}

/// How long a unit's lowest health may stand before the fight on it is given up: a guess,
/// longer than any wait for a recharge or a stun.
const still_ms_most = 30_000

/// The start of a fight on a unit of this health.
pub fn progress_from(health health: Int) -> Progress {
  Progress(first: health, lowest: health, still_ms: 0, struck_ms: 0)
}

/// The fight after the turn, or why it ends. The rate is judged once `measured_after_ms` of
/// the fight have passed.
pub fn progressed(
  held held: Progress,
  turned turned: Turned,
) -> Result(Progress, Unended) {
  case turned {
    Refused -> Ok(held)
    Struck(health:, ms:) -> {
      let #(lowest, still_ms) = case health < held.lowest {
        True -> #(health, 0)
        False -> #(held.lowest, held.still_ms + ms)
      }
      let struck_ms = held.struck_ms + ms
      let lost = held.first - lowest
      use <- bool.guard(
        when: still_ms >= still_ms_most,
        return: Error(HealthStood),
      )
      use <- bool.guard(
        when: struck_ms >= measured_after_ms
          && lost > 0
          && struck_ms + lowest * struck_ms / lost > kill_ms_most,
        return: Error(TooSlow),
      )
      Ok(Progress(..held, lowest:, still_ms:, struck_ms:))
    }
  }
}
