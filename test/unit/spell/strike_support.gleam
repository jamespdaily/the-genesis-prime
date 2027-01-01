//// The player striker the strike rule's tests and the cast rule's tests that compose it
//// begin a round with.

import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{type LogLevel, type TimerId}
import genesis_prime/shared/combat/area.{type Pose, Point, Pose}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_combat.{
  type Attackable, Attackable, Hostile,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_area.{DamageEffect}
import genesis_prime/shared/spell/spell_plan.{AimsAtArea}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/unit/player_faction.{Exile}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/sight/shown.{ShownCreature}
import genesis_prime/unit/spell/strike.{
  type Attacker, type Selection, Aimed, Attacker, Selection,
}
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import map/map_support
import support/attacker_support
import support/place_support
import support/properties_support

/// The unit id of the caster of `attacker`.
pub const caster_unit_id = 7

/// Player 7 on connection 2, a level 1 Exile at the origin of world 3460.
pub fn attacker() -> Attacker {
  Attacker(
    unit_id: caster_unit_id,
    address: map_support.address(number: 2),
    pose: Pose(at: Point(x: 0.0, z: 0.0), yaw: 0.0),
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    ),
    move_seq: 1,
    hit_radius: place_support.player_hit_radius,
    faction: Exile,
    stats: attacker_support.fresh(),
    vitals: attacker_support.novice_vitals(),
    properties: properties_support.fresh(level: 1),
    players_in_sight: dict.new(),
    in_group: fn(_, _) { False },
    group_id: 0,
    duel_opponent: option.None,
  )
}

/// The heal strike of the caster's unit `from` on the unit `unit_id`, for the cast
/// `cast_id`'s first phase: the caster's unit (which the answer is told to), the
/// caster's HealingMultiplierOutgoing `outgoing` and the heal rows `heals` in order, each
/// healing the vital by the amount before any multiplier. The row `index` is
/// Spell4Effects 62019 + `index`, which the answer echoes.
pub fn heal_strike(
  from from: UnitAddress,
  cast_id cast_id: Int,
  unit_id unit_id: Int,
  outgoing outgoing: Float,
  heals heals: List(#(effect_kind.Vital, Int)),
) -> strike_tell.PlayerStrike {
  heal_strike_of_rows(
    from:,
    cast_id:,
    unit_id:,
    outgoing:,
    heals: list.index_map(heals, fn(heal, index) {
      strike_tell.HealTell(
        effect_id: Spell4EffectsId(62_019 + index),
        vital: heal.0,
        amount: heal.1,
        critical: False,
        delay_ms: 0,
        extra: None,
      )
    }),
  )
}

/// The same strike with the heal rows `heals` as they are, each its own id and critical.
pub fn heal_strike_of_rows(
  from from: UnitAddress,
  cast_id cast_id: Int,
  unit_id unit_id: Int,
  outgoing outgoing: Float,
  heals heals: List(strike_tell.HealTell),
) -> strike_tell.PlayerStrike {
  strike_tell.PlayerStrike(
    key: strike_tell.Key(
      cast_id:,
      occasion: strike_tell.AtGo(phase: 0),
      unit_id:,
    ),
    from:,
    outgoing:,
    heals:,
  )
}

/// The word of a roll that is below no chance: 2^32 - 1, a roll of 0.9999999998.
pub const missing_word = 0xFFFFFFFF

/// The seed a go of `selection` by the caster `attacker` takes (`strike.entropy_needed`):
/// zeros for the strike rolls, the gates' and the throws' bytes, and `missing_word` for each
/// word of the heal rows told to players, critical and multi-heal, and each multi-hit word.
pub fn seed_for(selection selection: strike.Selection) -> BitArray {
  with_heal_words(seed: <<>>, selection:)
}

/// `seed`, the bytes before the heal words, padded with zeros up to the first heal word and
/// followed by `missing_word` for each word of the heal rows told to players and for each
/// multi-hit word, so no told heal is critical or multi-heals and no strike multi-hits.
pub fn with_heal_words(
  seed seed: BitArray,
  selection selection: strike.Selection,
) -> BitArray {
  let total = strike.entropy_needed(selection:, caster: caster_unit_id)
  let heals =
    strike.heal_roll_bytes_needed(selection:, caster: caster_unit_id)
    + strike.multi_heal_roll_bytes_in(selection:, caster: caster_unit_id)
  let multis = case total {
    0 -> 0
    _ -> strike.multi_roll_bytes_in(selection:)
  }
  let padding = { total - heals - multis } * 8 - bit_array.bit_size(seed)
  list.fold(
    list.repeat(Nil, { heals + multis } / 4),
    <<seed:bits, 0:size(padding)>>,
    fn(seed, _) { <<seed:bits, missing_word:size(32)>> },
  )
}

/// `seed` followed by `missing_word` words up to the bytes a go of `selection` takes, so a
/// seed written up to its multi-hit words holds words that land no multi-hit.
pub fn filled(
  seed seed: BitArray,
  selection selection: strike.Selection,
) -> BitArray {
  let needed = strike.entropy_needed(selection:, caster: caster_unit_id)
  list.fold(
    list.repeat(Nil, int.max(0, needed - bit_array.byte_size(seed)) / 4),
    seed,
    fn(seed, _) { <<seed:bits, missing_word:size(32)>> },
  )
}

/// The pose a go's cast started at when a test is not about the start: the attacker's own.
pub fn start_pose() -> Pose {
  attacker().pose
}

/// A damage effect on every phase that aims at the area, which makes a round wait for the
/// answers of the units it strikes.
pub fn damage_effect() -> spell_area.DamageEffect {
  DamageEffect(
    effect_id: Spell4EffectsId(1),
    damage_type: 1,
    delay_ms: 166,
    phase_flags: -1,
    aim: AimsAtArea,
    formula: damage.Formula(multiplier: 1.0, base: 0.0, parameters: []),
    threat_multiplier: 1.0,
    condition: spell_plan.Always,
    tag: spend.always,
  )
}

/// The strike of one go on these units, each a creature in its third life: with
/// `damaging`, it holds one blow, so the round waits for their answers.
pub fn selection(
  asked asked: cast_state.GoAsked,
  units units: List(Int),
  damaging damaging: Bool,
) -> Selection {
  Selection(
    asked:,
    units: list.map(units, fn(unit_id) { Aimed(unit_id:, life: 3) }),
    area: units,
    blows: case damaging {
      True -> [damage_effect()]
      False -> []
    },
    controls: [],
    ticking: [],
    gates: [],
    players: [],
    acts_on_each_unit: False,
    leaves_out_primary: False,
    heals: [],
    stacks: [],
    foe: option.None,
  )
}

/// A gate that lets every row start for every unit and takes no roll: the rows of the
/// tests that are behind no apply prerequisite.
pub fn passes_all() -> cast_state.StrikeGate {
  fn(_, _, _, rolls) { #(cast_state.Starts, rolls) }
}

/// A standing creature of Creature2 73464 at `x`, `z` in world 3460, a foe of nobody or
/// both factions by `attackable`.
pub fn creature_at(
  x x: Float,
  z z: Float,
  alive alive: Bool,
  attackable attackable: Attackable,
) -> shown.Shown {
  creature_facing(x:, z:, alive:, attackable:, faced_yaw: option.None)
}

/// A standing, living creature at `x`, `z` that both factions may attack.
pub fn foe_at(x x: Float, z z: Float) -> shown.Shown {
  creature_at(
    x:,
    z:,
    alive: True,
    attackable: Attackable(exile: True, dominion: True),
  )
}

/// The same creature held to the yaw `faced_yaw` by its owner's news, or facing as its place
/// does with none.
pub fn creature_facing(
  x x: Float,
  z z: Float,
  alive alive: Bool,
  attackable attackable: Attackable,
  faced_yaw faced_yaw: Option(Float),
) -> shown.Shown {
  ShownCreature(
    spawn_id: SpawnId(1),
    creature_id: Creature2Id(73_464),
    faction_id: 0,
    checklist_index: 0,
    path: creature_path.Standing(at: place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x:,
      y: 0.0,
      z:,
    )),
    life: 4,
    alive:,
    hit_radius: 3.0,
    attackable:,
    hostile_to: Hostile(exile: False, dominion: False),
    in_combat: False,
    held: [],
    unit_states: [],
    face: option.None,
    faced_yaw:,
    area_pickable: True,
  )
}

// ---- reading what a strike gave ----

/// What one effect of a strike is.
pub type Kind {
  CreatureTold
  PlayerTold
  TimerStarted
  TimerCancelled
  RoundClosed
  TickClosed
  BotClosed
  NewsReleased
  LineLogged
}

/// The kind of an effect: the one match over every variant of `strike.Effect` the tests
/// read, so a variant added to it is added here and nowhere else.
pub fn kind_of(effect effect: strike.Effect) -> Kind {
  case effect {
    strike.TellStrike(..) -> CreatureTold
    strike.TellPlayerStrike(..) | strike.TellFoeStrike(..) -> PlayerTold
    strike.StartTimer(..) -> TimerStarted
    strike.CancelTimer(..) -> TimerCancelled
    strike.Went(..) -> RoundClosed
    strike.Ticked(..) -> TickClosed
    strike.BotWent(..) -> BotClosed
    strike.Released(..) -> NewsReleased
    strike.Log(..) -> LineLogged
  }
}

/// The effects of one of these kinds, in order.
pub fn only(
  effects effects: List(strike.Effect),
  kinds kinds: List(Kind),
) -> List(strike.Effect) {
  list.filter(effects, fn(effect) { list.contains(kinds, kind_of(effect:)) })
}

/// The creature strikes told, each as its unit, its life and the tell.
pub fn creatures_told(
  effects effects: List(strike.Effect),
) -> List(#(Int, Int, strike_tell.Tell)) {
  list.map(only(effects:, kinds: [CreatureTold]), fn(effect) {
    let assert strike.TellStrike(unit_id:, life:, tell:) = effect
      as "only the creature strikes were kept"
    #(unit_id, life, tell)
  })
}

/// The heal strikes told to players, each as the player's address and the tell.
pub fn players_told(
  effects effects: List(strike.Effect),
) -> List(#(player_address.PlayerAddress, strike_tell.PlayerStrike)) {
  list.map(only(effects:, kinds: [PlayerTold]), fn(effect) {
    let assert strike.TellPlayerStrike(address:, strike:) = effect
      as "only the player strikes were kept"
    #(address, strike)
  })
}

/// The timers started, each as its id and its delay.
pub fn timers_started(
  effects effects: List(strike.Effect),
) -> List(#(TimerId, Int)) {
  list.map(only(effects:, kinds: [TimerStarted]), fn(effect) {
    let assert strike.StartTimer(timer:, after_ms:) = effect
      as "only the started timers were kept"
    #(timer, after_ms)
  })
}

/// The ids of the timers cancelled.
pub fn timers_cancelled(effects effects: List(strike.Effect)) -> List(TimerId) {
  list.map(only(effects:, kinds: [TimerCancelled]), fn(effect) {
    let assert strike.CancelTimer(timer:) = effect
      as "only the cancelled timers were kept"
    timer
  })
}

/// The rounds that closed with a go, each as the go asked, the units it struck and the
/// gates they passed.
pub fn rounds_closed(
  effects effects: List(strike.Effect),
) -> List(
  #(cast_state.GoAsked, List(cast_state.Struck), dict.Dict(Int, List(Int))),
) {
  list.map(only(effects:, kinds: [RoundClosed]), fn(effect) {
    let assert strike.Went(asked:, struck:, gates_passed:, ..) = effect
      as "only the closed rounds were kept"
    #(asked, struck, gates_passed)
  })
}

/// The rounds that closed with a go, each as the creatures whose node the go does not make
/// (`Went.node_left_out`, by unit id) and the creatures whose entry the creature may hold
/// (`Went.stack_lodged`, as unit id and life).
pub fn rounds_closed_stacks(
  effects effects: List(strike.Effect),
) -> List(#(dict.Dict(Int, strike_tell.NodeLeftOut), List(#(Int, Int)))) {
  list.map(only(effects:, kinds: [RoundClosed]), fn(effect) {
    let assert strike.Went(node_left_out:, stack_lodged:, ..) = effect
      as "only the closed rounds were kept"
    #(node_left_out, stack_lodged)
  })
}

/// The rounds that closed with a tick, each as the tick asked and the unit it struck.
pub fn ticks_closed(
  effects effects: List(strike.Effect),
) -> List(#(cast_state.TickAsked, Option(cast_state.Struck))) {
  list.map(only(effects:, kinds: [TickClosed]), fn(effect) {
    let assert strike.Ticked(asked:, struck:) = effect
      as "only the closed ticks were kept"
    #(asked, struck)
  })
}

/// The lines logged, each as its level and text.
pub fn lines_logged(
  effects effects: List(strike.Effect),
) -> List(#(LogLevel, String)) {
  list.map(only(effects:, kinds: [LineLogged]), fn(effect) {
    let assert strike.Log(level:, text:) = effect as "only the lines were kept"
    #(level, text)
  })
}

/// The timers the effects start or cancel.
pub fn timers(effects effects: List(strike.Effect)) -> List(strike.Effect) {
  only(effects:, kinds: [TimerStarted, TimerCancelled])
}
