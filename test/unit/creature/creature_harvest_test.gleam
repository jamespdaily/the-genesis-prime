//// A player's strikes on a harvest node (`genesis_prime/unit/creature/creature_harvest`), run
//// through the creature's pure rule (`creature.step`). Expected values come from these places.
//// - The node is Creature2 18563, an Iron Node of faction 876, at level 10 with 7700 health;
////   the tree is Creature2 24861 of faction 995 (`table_rows -- Creature2`).
//// - A pickaxe's pulse is Spell4Effects 96298, a damage row of spell 42389: 0.15 of the
////   struck unit's maximum health (parameter type 7), behind target apply prerequisite 29471,
////   which holds for faction 876.
//// - The order a break is told: the answer and health, the death (0x88c), the breaker's
////   `Gathered`, then the removal (0x355), so the client plays the death and then the gather.
//// - A node takes health only: it rolls no deflect and no critical hit (a marked guess:
////   the client holds no rule for what a node rolls) and holds no state and no node of a
////   cast (text 222406: a node is gathered, not fought).
//// - The time away is drawn for each life (`harvest_node.kind_of_life`).
//// - A plant (Creature2 38681, TradeskillHarvestingInfo 158) is struck as a destructible is:
////   it strikes nobody and its kill holds everyone who hit it, the first hitter first. A
////   viewer is told the first hitter's tag (0x93e) at the first strike. No player gathers
////   it.

import genesis_prime/data/message/spell_hit_entry.{
  type SpellHitEntry, SpellHitEntry,
}
import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId, Spell4Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, ConnectionId, CreatureStart, OwnEffect, OwnEvent, Reply,
  Send, StartCreature, StartServiceTimer, Started, Stop, TimerId,
}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit.{Blow, Offence, Rolls, Worked}
import genesis_prime/shared/combat/strike_tell.{
  Answered, Despawned, Key, Landed, Refused, Strike,
}
import genesis_prime/shared/creature/creature_kind.{Kind}
import genesis_prime/shared/creature/creature_spawn.{type Spawn, Spawn}
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/unit/unit_casts.{EndsAt}
import genesis_prime/shared/unit/unit_news.{PeerNews, Removed}
import genesis_prime/unit/creature/creature.{type State, Settings}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import map/map_support
import shared/creature/spawn_support
import shared/spell/crowd_control_support
import support/attacker_support
import support/connection_rule_support as support
import support/creature_news_support
import support/fixture_tables
import support/place_support
import support/spell_tables
import support/strike_record_support
import tools/owned_test

const iron_node = 18_563

const tree = 24_861

const corpse_timer = TimerId(1)

/// The draw of the node's time away, so it is 185 000 ms.
const return_draw = 5000

fn node_spawn(creature_id creature_id: Int, faction faction: Int) -> Spawn {
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  Spawn(
    ..beast,
    creature_id: Creature2Id(creature_id),
    level: 10,
    health: 7700,
    max_health: 7700,
    faction_id: faction,
    base_faction_id: faction,
    unit_type: creature_unit_type.Harvest,
    combat: harvest_node.combat(combat: beast.combat),
  )
}

/// The node, unit 7 of life 3, started for the viewers 2 and 5.
fn watched(spawn spawn: Spawn) -> State {
  let kind =
    harvest_node.kind_of_life(
      unit_type: spawn.unit_type,
      kind: Kind(
        respawn_ms: 60_000,
        attack_spell4_id: Spell4Id(5649),
        alternate_spell4_ids: [],
        attack_interval_ms: 1500,
        guard: None,
        specials: [],
      ),
      draw: return_draw,
    )
  let state =
    creature.new(Settings(
      creature: CreatureStart(
        map: MapId(world_id: 3460, instance: 0),
        incarnation: 1,
        unit_id: 7,
        life: 3,
        spawn: spawn_source.Stored(id: SpawnId(1)),
        clock_origin_ms: 5000,
        viewers: list.map([2, 5], fn(number) {
          #(map_support.address(number:), generation.first())
        }),
        ring: [],
      ),
      spawn:,
      kind:,
      numbers: spawn_support.numbers,
      route: None,
      ground: None,
    ))
  feed(state:, at_ms: 5000, event: OwnEvent(Started)).0
}

fn iron() -> State {
  watched(spawn: node_spawn(creature_id: iron_node, faction: 876))
}

fn feed(
  state state: State,
  at_ms at_ms: Int,
  event event: step.Event(step.ServiceEvent(creature.Message, step.NoAnswer)),
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  let #(state, taken) =
    creature.step(state, support.input_at_ms(ms: at_ms, event:))
  #(state, creature_news_support.at_each_player(state:, taken:))
}

fn told(
  state state: State,
  at_ms at_ms: Int,
  message message: creature.Message,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  feed(state:, at_ms:, event: OwnEvent(step.Told(message)))
}

/// A strike of a player's connection 2 on the node, with these blows, and rolls and a
/// critical chance that would deflect and crit anything that rolled either.
fn strike(
  cast_id cast_id: Int,
  blows blows: List(hit.Blow),
) -> strike_tell.Tell {
  Strike(
    key: Key(cast_id:, occasion: strike_tell.AtGo(phase: 0), unit_id: 7),
    from: step.Unit(map_support.address(number: 2)),
    offence: Offence(..strike_record_support.offence, blows:, crit_chance: 1.0),
    striker: strike_tell.PlayerStriker(
      unit_id: 1,
      group_id: 0,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
      seq: 1,
      hit_radius: place_support.player_hit_radius,
      dead: False,
      rolls: strike_record_support.every_roll(0.0),
    ),
    controls: [],
    gates: [],
    stack: None,
  )
}

fn blow(damage_type damage_type: Int, damage damage: Int) -> hit.Blow {
  Blow(
    spell4_effects_id: 1,
    damage_type:,
    damage: Worked(damage),
    delay_ms: 0,
    threat_multiplier: 1.0,
  )
}

/// One pulse of the pickaxe's damage row as the tables hold it, behind its target gate.
fn pickaxe_pulse(cast_id cast_id: Int) -> creature.Message {
  let tables = fixture_tables.shared()
  let assert Ok(spell_area.Once(effect:)) =
    spell_area.damage_row_of(
      tables:,
      spell4_id: 42_389,
      effect: spell_tables.effect_row_in(tables:, id: 96_298),
    )
    as "the area reads the client's damage row 96298"
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(29_471),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the row's target apply prerequisite loads"
  creature.Strike(
    tell: Strike(
      ..strike(cast_id:, blows: [
        Blow(
          spell4_effects_id: 96_298,
          damage_type: effect.damage_type,
          damage: hit.ByTarget(damage.partial(
            formula: effect.formula,
            caster: attacker_support.novice_on_itself(),
          )),
          delay_ms: effect.delay_ms,
          threat_multiplier: effect.threat_multiplier,
        ),
      ]),
      gates: [strike_tell.Gate(effect_id: 96_298, prerequisite: gate)],
    ),
  )
}

/// What the step sends, one entry for each send in order, the player's number last.
fn kinds_of(taken: QuietServiceStep(creature.Outgoing)) -> List(String) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(Send(to: step.Connection(ConnectionId(number)), message:)) ->
        Ok(kind_of(message) <> " to " <> int.to_string(number))
      _ -> Error(Nil)
    }
  })
}

fn kind_of(message: creature.Outgoing) -> String {
  case message {
    creature.Relay(
      payload: map_message.Struck(answered: Answered(outcome: Landed(..), ..)),
      ..,
    ) -> "answer"
    creature.Relay(payload: map_message.Struck(..), ..) -> "refusal"
    creature.Relay(payload: map_message.Gathered(..), ..) -> "gathered"
    creature.Relay(payload: map_message.KillCredit(..), ..) -> "credit"
    creature.Broadcast(news: PeerNews(news: unit_news.Health(..), ..), ..) ->
      "health"
    creature.Broadcast(news: PeerNews(news: unit_news.Died, ..), ..) -> "death"
    creature.Broadcast(news: PeerNews(news: Removed, ..), ..) -> "removal"
    creature.Broadcast(
      news: PeerNews(news: unit_news.Tagged(tagger_unit_id:, ..), ..),
      ..,
    ) -> "tag of unit " <> int.to_string(tagger_unit_id)
    _ -> "other"
  }
}

/// The health each step told connection 2.
fn health_told(taken: QuietServiceStep(creature.Outgoing)) -> List(Int) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(Send(
        to: step.Connection(ConnectionId(2)),
        message: creature.Broadcast(
          news: PeerNews(news: unit_news.Health(health:, ..), ..),
          ..,
        ),
      )) -> Ok(health)
      _ -> Error(Nil)
    }
  })
}

fn timers_started(
  taken: QuietServiceStep(creature.Outgoing),
) -> List(#(step.TimerId, Int)) {
  support.service_timers_started(taken)
}

/// The node struck to nothing at 6000.
fn broken() -> #(State, QuietServiceStep(creature.Outgoing)) {
  told(
    state: iron(),
    at_ms: 6000,
    message: creature.Strike(
      tell: strike(cast_id: 1, blows: [blow(damage_type: 1, damage: 7700)]),
    ),
  )
}

/// The strike of a second player's connection 5, unit 2.
fn strike_of_five(
  cast_id cast_id: Int,
  blows blows: List(hit.Blow),
) -> strike_tell.Tell {
  let first = strike(cast_id:, blows:)
  let assert strike_tell.PlayerStriker(..) as striker = first.striker
  Strike(
    ..first,
    from: step.Unit(map_support.address(number: 5)),
    striker: strike_tell.PlayerStriker(..striker, unit_id: 2),
  )
}

/// A strike whose rolls deflect nothing.
fn undeflected(tell: strike_tell.Tell) -> creature.Message {
  let assert strike_tell.PlayerStriker(..) as striker = tell.striker
  creature.Strike(
    tell: Strike(
      ..tell,
      striker: strike_tell.PlayerStriker(
        ..striker,
        rolls: strike_record_support.every_roll(0.99),
      ),
    ),
  )
}

pub fn a_struck_plant_dies_and_shares_its_kill_with_both_hitters_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    watched(spawn: spawn_support.loaded(creature_id: 38_681, level: 15))
  let #(state, first) =
    told(
      state:,
      at_ms: 6000,
      message: undeflected(
        strike(cast_id: 1, blows: [blow(damage_type: 1, damage: 10)]),
      ),
    )
  assert timers_started(first) == [] as "a plant strikes nobody back"
  assert list.contains(kinds_of(first), "tag of unit 1 to 5")
    as "the second player is shown at once that the plant is the first hitter's"
  let #(_, killed) =
    told(
      state:,
      at_ms: 7000,
      message: undeflected(
        strike_of_five(cast_id: 2, blows: [
          blow(damage_type: 1, damage: 1_000_000),
        ]),
      ),
    )
  let assert [creature.KillShared(credit:, hits:, fights: False, ..)] =
    creature_news_support.kills_shared(killed)
    as "one kill is shared, as that of a creature that does not fight"
  assert credit.creature_id == Creature2Id(38_681)
  assert list.map(hits, fn(hit) { hit.address })
    == [map_support.address(number: 2), map_support.address(number: 5)]
    as "both who hit it are on the kill"
  assert !list.any(list.append(kinds_of(first), kinds_of(killed)), fn(sent) {
    string.starts_with(sent, "gathered")
  })
    as "nobody is told of a gather"
  assert timers_started(killed) == [#(corpse_timer, 185_000)]
    as "it lies for a node's 3 to 5 minutes, 180 000 ms and the draw"
}

pub fn a_plant_keeps_a_hit_only_of_a_living_player_it_shows_test() -> Nil {
  use <- owned_test.run(60_000)
  let plant =
    watched(spawn: spawn_support.loaded(creature_id: 38_681, level: 15))
  let graze = strike(cast_id: 1, blows: [blow(damage_type: 1, damage: 10)])
  let assert strike_tell.PlayerStriker(..) as striker = graze.striker
    as "a player's strike"
  let of_the_dead =
    Strike(..graze, striker: strike_tell.PlayerStriker(..striker, dead: True))
  let #(after_the_dead, taken) =
    told(state: plant, at_ms: 6000, message: undeflected(of_the_dead))
  assert health_told(taken) != [] as "the setup: the dead player's strike lands"
  assert !list.any(kinds_of(taken), string.starts_with(_, "tag of"))
    as "and tags nothing"
  assert hits_at_the_kill(after_the_dead) == [#(5, False)]
    as "so the next hitter is the first"

  let #(hit, _) = told(state: plant, at_ms: 6000, message: undeflected(graze))
  let #(left, _) =
    told(
      state: hit,
      at_ms: 6100,
      message: creature.Unseen(
        by: map_support.address(number: 2),
        generation: generation.first(),
      ),
    )
  let #(late, _) =
    told(
      state: left,
      at_ms: 6200,
      message: undeflected(
        strike(cast_id: 2, blows: [blow(damage_type: 1, damage: 10)]),
      ),
    )
  assert hits_at_the_kill(late) == [#(2, True), #(5, False)]
    as "a strike told after the plant left the first hitter's sight leaves them away"
}

/// Who is on the kill when player 5 breaks the plant, in order, and whether each is away.
fn hits_at_the_kill(state: State) -> List(#(Int, Bool)) {
  let #(_, killed) =
    told(
      state:,
      at_ms: 7000,
      message: undeflected(
        strike_of_five(cast_id: 9, blows: [
          blow(damage_type: 1, damage: 1_000_000),
        ]),
      ),
    )
  let assert [creature.KillShared(hits:, ..)] =
    creature_news_support.kills_shared(killed)
    as "one kill is shared"
  list.flat_map([2, 5], fn(number) {
    list.filter(hits, fn(hit) { hit.address == map_support.address(number:) })
    |> list.map(fn(hit) { #(number, hit.away) })
  })
}

pub fn each_pickaxe_pulse_takes_the_rows_share_until_the_node_breaks_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0.15 of 7700 is 1155, so six pulses leave 770 and the seventh breaks the node.
  let #(_, pulses) =
    list.map_fold(
      over: [1, 2, 3, 4, 5, 6, 7],
      from: iron(),
      with: fn(state, pulse) {
        told(
          state:,
          at_ms: 5000 + pulse * 1000,
          message: pickaxe_pulse(cast_id: pulse),
        )
      },
    )
  assert list.flat_map(pulses, health_told)
    == [6545, 5390, 4235, 3080, 1925, 770, 0]
    as "each pulse takes the row's share of the maximum, with no critical hit and no deflect"
  assert list.index_map(pulses, fn(taken, index) {
      #(index + 1, list.contains(kinds_of(taken), "death to 2"))
    })
    |> list.filter(fn(pulse) { pulse.1 })
    == [#(7, True)]
    as "the node breaks on the seventh pulse"
  let #(_, on_tree) =
    told(
      state: watched(spawn: node_spawn(creature_id: tree, faction: 995)),
      at_ms: 6000,
      message: pickaxe_pulse(cast_id: 1),
    )
  assert kinds_of(on_tree) == ["answer to 2"]
    as "Prerequisite 29471 asks for faction 876, so a pickaxe takes nothing from a tree"
}

pub fn an_attack_by_a_player_who_may_gather_damages_the_node_test() -> Nil {
  use <- owned_test.run(10_000)
  let landed = ["answer to 2", "health to 2", "health to 5"]
  let stunned =
    Strike(
      ..strike(cast_id: 3, blows: [blow(damage_type: 3, damage: 100)]),
      controls: [
        crowd_control_support.stagger_stun(instance_id: 28_673),
      ],
    )
  let modified =
    Strike(
      ..strike(cast_id: 4, blows: [blow(damage_type: 3, damage: 100)]),
      stack: Some(
        strike_tell.StackTell(
          cast: lasting.StackedCast(
            cast_id: 4,
            spell4_id: Spell4Id(41_886),
            stack: lasting.Stack(
              group_id: 0,
              cap: 1,
              kind: lasting.SharedByCasters,
              priority: 100,
            ),
            started_ms: 6000,
          ),
          outlives_caster: False,
          ends: EndsAt(ms: 26_000),
          effect_id: 83_827,
          groups: [],
        ),
      ),
    )
  list.each(
    [
      #(
        "a weapon attack",
        strike(cast_id: 1, blows: [blow(damage_type: 1, damage: 100)]),
      ),
      #(
        "an ability",
        strike(cast_id: 2, blows: [blow(damage_type: 3, damage: 100)]),
      ),
      #("an ability that stuns", stunned),
      #("an ability that lays a modifier", modified),
    ],
    fn(row) {
      let #(_, taken) =
        told(state: iron(), at_ms: 6000, message: creature.Strike(tell: row.1))
      assert kinds_of(taken) == landed as row.0
      assert health_told(taken) == [7600] as row.0
      assert timers_started(taken) == []
        as { row.0 <> ": no state and no cast's node is held, so no timer" }
    },
  )
  let by_creature =
    Strike(
      ..strike(cast_id: 5, blows: [blow(damage_type: 3, damage: 100)]),
      striker: strike_tell.CreatureStriker(
        unit_id: 9,
        spell4_id: Spell4Id(5649),
      ),
    )
  let #(_, taken) =
    told(
      state: iron(),
      at_ms: 6000,
      message: creature.Strike(tell: by_creature),
    )
  assert support.effects_of(taken) == []
    as "a pet or a creature gathers nothing: its strike does nothing"
}

pub fn a_broken_node_tells_death_then_gather_then_removal_and_gives_no_kill_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = broken()
  assert kinds_of(taken)
    == [
      "answer to 2",
      "health to 2",
      "health to 5",
      "death to 2",
      "death to 5",
      "gathered to 2",
      "removal to 2",
      "removal to 5",
    ]
    as "no kill credit, and the breaker is told of the gather between the death and the removal"
  let #(_, again) =
    told(
      state:,
      at_ms: 6500,
      message: creature.Strike(
        tell: strike(cast_id: 2, blows: [blow(damage_type: 1, damage: 7700)]),
      ),
    )
  assert kinds_of(again) == ["refusal to 2"]
    as "a second lethal strike is refused: no news and no second gather"
  let assert [
    OwnEffect(Send(
      message: creature.Relay(
        payload: map_message.Struck(answered: Answered(outcome:, ..)),
        ..,
      ),
      ..,
    )),
  ] = support.effects_of(again)
  assert outcome == Refused(why: Despawned)
}

pub fn a_broken_node_comes_back_after_its_drawn_time_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = broken()
  assert timers_started(taken) == [#(corpse_timer, 185_000)]
    as "the time drawn for this life, not the kind's 60 000 ms"
  let #(_, fired) =
    feed(
      state:,
      at_ms: 191_000,
      event: OwnEvent(step.ServiceTimerFired(corpse_timer)),
    )
  assert list.flat_map(support.effects_of(fired), fn(effect) {
      case effect {
        OwnEffect(Send(to: step.Map(..), ..)) ->
          creature_news_support.said_to_the_map(step.Effects([effect]))
        Stop -> ["stop"]
        OwnEffect(Send(..))
        | OwnEffect(Reply(..))
        | OwnEffect(StartCreature(..))
        | OwnEffect(step.StartUnit(..))
        | OwnEffect(StartServiceTimer(..))
        | OwnEffect(step.CancelServiceTimer(..))
        | step.Watch(..)
        | step.Unwatch(..)
        | step.Log(..) -> ["other"]
      }
    })
    == ["expired 7 of life 3", "stop"]
    as "the timer's firing tells the map, which starts the node's next life"
}

/// A strike of one Magic blow of 100 with an extra hit of 0.3 on every roll below one
/// half, on rolls no target deflects.
fn multiplying_strike() -> creature.Message {
  let tell = strike(cast_id: 1, blows: [])
  let assert strike_tell.PlayerStriker(..) as striker = tell.striker
    as "a player's strike"
  creature.Strike(
    tell: Strike(
      ..tell,
      offence: Offence(
        ..strike_record_support.offence,
        blows: [blow(damage_type: 3, damage: 100)],
        multi_chance: 0.5,
        multi_size: 0.3,
      ),
      striker: strike_tell.PlayerStriker(
        ..striker,
        rolls: Rolls(..strike_record_support.every_roll(0.0), deflect: 0.9),
      ),
    ),
  )
}

/// What the creature answered the striker: each blow's health damage and extra hits.
fn answered_damage(
  taken: QuietServiceStep(creature.Outgoing),
) -> List(#(Int, List(SpellHitEntry))) {
  list.flat_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(Send(
        message: creature.Relay(
          payload: map_message.Struck(answered: Answered(
            outcome: Landed(descriptions:, ..),
            ..,
          )),
          ..,
        ),
        ..,
      )) ->
        list.map(descriptions, fn(description) {
          #(
            description.damage.health_damage_with_overkill,
            description.damage.hits,
          )
        })
      _ -> []
    }
  })
}

pub fn a_harvest_node_takes_no_extra_hit_test() -> Nil {
  use <- owned_test.run(10_000)
  // A node's strikes are never critical and never multi-hit, a server choice: its blow
  // takes what the blow itself does.
  let #(_, on_node) =
    told(state: iron(), at_ms: 6000, message: multiplying_strike())
  assert answered_damage(on_node) == [#(100, [])] as "the blow alone"
  // A creature with the node's health, which the blow does not kill.
  let beast =
    Spawn(
      ..spawn_support.battle_beast(number: 1, x: 0.0),
      health: 7700,
      max_health: 7700,
    )
  let #(_, on_beast) =
    told(
      state: watched(spawn: beast),
      at_ms: 6000,
      message: multiplying_strike(),
    )
  assert answered_damage(on_beast)
    == [
      #(100, [
        SpellHitEntry(
          raw_damage: 30,
          amount: 30,
          overheal: 0,
          absorption: 0,
          shield: 0,
          glance: 0,
          overkill: 0,
          kind: 2,
        ),
      ]),
    ]
    as "the same strike on a creature takes its extra hit of 30 too"
}
