//// A bot's or the Geist's blow, from the owner's unit to the creature it fights: the owner
//// presses the summon's button on the client's rows, holds a creature that fights them, and the unit's
//// timers run. The attacks are Spell4 34521 (Artillerybot, row 68333), 49983 (Repairbot, row
//// 119023, its shield 70622's row 179675), 34429 (Diminisherbot, row 68022) and 35503
//// (Bruiserbot, whose child 49907 holds row 118531).

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/table/id.{
  EldanAugmentationId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionStep, type TimerId, CancelTimer, CreatureStart, OwnEffect,
  OwnEvent, StartTimer, Started, TimerId, Told,
}
import genesis_prime/shared/combat/kill_share.{Hit, Member}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/creature/creature_kind.{Kind}
import genesis_prime/shared/creature/first_hit
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/creature/creature.{Settings}
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/player/copies
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/sight/player_state.{PlayerState}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import shared/creature/spawn_support
import support/character_tables
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import support/map_spawn_support
import support/player_state_support
import support/shown_creature_support
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support

const artillery = #(27_002, 68_333)

const repair = #(26_998, 119_023)

const diminisher = #(27_021, 68_022)

const bruiser = #(27_082, 118_531)

/// The AMP that unlocks the Repairbot's ability.
const repair_amp = 552

/// The creature the Engineer holds and that fights them: its unit id and life.
const foe_unit = 40

const foe_life = 4

/// An Engineer of `level` that holds the creature which fights them, with the timers of
/// the press of the bot of `base` run to 8 s: the owner's unit id and every step.
type Fight {
  Fight(owner: Int, steps: List(ConnectionStep(Request)))
}

/// A run of the unit's timers: the connection, the timers that run and when each is due, and
/// every step so far.
type Run {
  Run(
    state: game_connection.State,
    due: Dict(TimerId, Int),
    steps: List(ConnectionStep(Request)),
  )
}

fn fight(
  level level: Int,
  base base: Int,
  prepare prepare: fn(unit_state.State) -> unit_state.State,
) -> Fight {
  let #(owner, run) = summoned(level:, base:, prepare:)
  Fight(owner:, steps: firing(run:, until_ms: 8000).steps)
}

/// Another creature of the owner's picture, `ahead` metres along x from where the owner
/// stands, and whether it fights the owner.
type Other {
  Other(unit_id: Int, ahead: Float, fights: Bool)
}

/// The press of the bot of `base` at 1 s, taken: the owner's unit id and the run it starts.
fn summoned(
  level level: Int,
  base base: Int,
  prepare prepare: fn(unit_state.State) -> unit_state.State,
) -> #(Int, Run) {
  let #(owner, _, run) =
    summoned_among(class_id: 2, level:, base:, prepare:, others: [])
  #(owner, run)
}

/// `summoned` with other creatures about, and the bag index of the bot's ability.
fn summoned_among(
  class_id class_id: Int,
  level level: Int,
  base base: Int,
  prepare prepare: fn(unit_state.State) -> unit_state.State,
  others others: List(Other),
) -> #(Int, Int, Run) {
  let #(entered, _, owner, bag_index) =
    connection_support.entered_burst_with_spell_trees(
      class_id:,
      level:,
      ability: base,
    )
  let assert Some(unit) = unit_driver.unit_of(entered)
  let at = movement.place(state: unit.movement)
  let creature_at = fn(place) {
    let assert shown.ShownCreature(..) as plain =
      shown_creature_support.a_creature(at: place, face: None, faced_yaw: None)
    shown.ShownCreature(
      ..plain,
      hostile_to: Hostile(exile: True, dominion: True),
    )
  }
  let creatures = [
    #(foe_unit, creature_at(at)),
    ..list.map(others, fn(other) {
      let place =
        start_place.moved(
          place: at,
          x: start_place.x(at) +. other.ahead,
          y: start_place.y(at),
          z: start_place.z(at),
        )
      #(other.unit_id, creature_at(place))
    })
  ]
  // The Repairbot's ability is locked until its AMP is held (SpellLevel 1231,
  // Prerequisite 24298).
  let seeing =
    unit_driver.with_unit(state: entered, change: fn(unit) {
      let bars =
        copy.Bars(..unit.copies.bars, held_amps: [
          EldanAugmentationId(repair_amp),
        ])
      prepare(
        unit_state.State(
          ..unit,
          copies: copies.Copies(..unit.copies, bars:),
          shown: dict.from_list(creatures),
        ),
      )
    })
  let #(state, _) =
    connection_support.read(
      state: seeing,
      bytes: connection_support.keyed_world_message(message_id: 0x0185, body: <<
        foe_unit:32-little,
      >>),
    )
  let state =
    [foe_unit, ..list.filter_map(others, fighting_id)]
    |> list.fold(state, fn(state, unit_id) {
      let #(state, _) =
        connection_support.feed(
          state:,
          event: connection_support.foe(strike_tell.Threatened(
            unit_id:,
            life: foe_life,
          )),
        )
      state
    })
  let #(state, pressed) =
    connection_support.pressed_at(
      state:,
      bag_index:,
      client_cast_id: 1,
      target: 0,
      ms: 1000,
    )
  #(
    owner,
    bag_index,
    Run(state:, due: armed(dict.new(), pressed, 1000), steps: [pressed]),
  )
}

fn fighting_id(other: Other) -> Result(Int, Nil) {
  case other.fights {
    True -> Ok(other.unit_id)
    False -> Error(Nil)
  }
}

fn unchanged(unit: unit_state.State) -> unit_state.State {
  unit
}

/// The timers that run after a step at `ms`. The service shell ends the unit's process when a
/// rule starts a timer that runs, so a bot's is cancelled before it starts again.
fn armed(
  due: Dict(TimerId, Int),
  taken: ConnectionStep(Request),
  ms: Int,
) -> Dict(TimerId, Int) {
  list.fold(support.effects_of(taken), due, fn(due, effect) {
    case effect {
      OwnEffect(StartTimer(timer:, after_ms:)) ->
        case timer {
          TimerId(50) | TimerId(51) | TimerId(53) -> {
            assert !dict.has_key(due, timer)
              as "a bot's timer is started while it runs, which ends the unit's process"
            dict.insert(due, timer, ms + after_ms)
          }
          TimerId(3) -> dict.insert(due, timer, ms + after_ms)
          _ ->
            case cast_state.owns(timer:) {
              True -> dict.insert(due, timer, ms + after_ms)
              False -> due
            }
        }
      OwnEffect(CancelTimer(timer:)) -> dict.delete(due, timer)
      _ -> due
    }
  })
}

/// The unit's strike, bot and cast timers fired in time order up to `until_ms`.
fn firing(run run: Run, until_ms until_ms: Int) -> Run {
  let next =
    dict.to_list(run.due)
    |> list.sort(fn(first, second) { int.compare(first.1, second.1) })
    |> list.first
  case next {
    Ok(#(timer, ms)) if ms <= until_ms -> {
      let #(state, taken) =
        connection_support.fired_at(state: run.state, timer:, ms:)
      let due = dict.delete(run.due, timer)
      firing(run: stepped(Run(..run, due:), state, taken, ms), until_ms:)
    }
    _ -> run
  }
}

/// The run after a step at `ms`.
fn stepped(
  run: Run,
  state: game_connection.State,
  taken: ConnectionStep(Request),
  ms: Int,
) -> Run {
  Run(
    state:,
    due: armed(run.due, taken, ms),
    steps: list.append(run.steps, [taken]),
  )
}

/// The owner's client says at `ms` that it stands at `x`.
fn moves(run run: Run, x x: Float, ms ms: Int) -> Run {
  let run = firing(run:, until_ms: ms)
  let #(state, taken) =
    connection_support.at(
      state: run.state,
      ms:,
      event: OwnEvent(step.Read(connection_support.a_move(x))),
    )
  stepped(run, state, taken, ms)
}

/// The strikes of the bot's blows, in order.
fn blows(
  steps: List(ConnectionStep(Request)),
) -> List(#(Int, strike_tell.Tell)) {
  list.flat_map(steps, connection_support.strikes_of)
  |> list.filter(fn(strike) { { strike.1 }.key.occasion == strike_tell.AtBot })
}

fn first_blow(fight: Fight) -> strike_tell.Tell {
  let assert [#(unit_id, tell), ..] = blows(fight.steps) as "the bot strikes"
  assert unit_id == foe_unit
  tell
}

/// The frames the steps wrote.
fn frames(steps: List(ConnectionStep(Request))) -> List(Frame) {
  list.flat_map(steps, fn(taken) { connection_support.written(taken:) })
}

fn bot_unit(fight: Fight) -> Int {
  unit_id_range.bot_unit_id(owner: fight.owner, count: 0)
}

/// The unit with 10,000 more Assault Rating.
fn armed_more(unit: unit_state.State) -> unit_state.State {
  let #(properties, _) =
    unit_properties.apply(
      properties: unit.properties,
      source: unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(1)),
      modifier: unit_properties.Change(
        property: unit_properties.assault_rating,
        mode: 0,
        multiplier: 1.0,
        flat: 10_000.0,
        per_level: 0.0,
      ),
    )
  unit_state.State(..unit, properties:)
}

pub fn a_bots_blow_does_its_rows_damage_with_its_owners_level_and_power_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([artillery, repair, diminisher], fn(row) {
    let #(base, effect) = row
    let damage = fn(fought) {
      let tell = first_blow(fought)
      let assert [blow] = tell.offence.blows as "the attack's one damage row"
      assert blow.spell4_effects_id == effect
      blow.damage
    }
    let high = damage(fight(level: 50, base:, prepare: unchanged))
    // Level 25: the Diminisherbot's button unlocks at 22.
    let low = damage(fight(level: 25, base:, prepare: unchanged))
    assert high != low as "the owner's level"
    let strong = damage(fight(level: 50, base:, prepare: armed_more))
    assert strong != high as "the owner's Assault Power"
  })
}

pub fn the_blow_is_shown_as_the_bots_and_its_threat_is_the_owners_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each bot's attack as the client is shown it, and the threat of its damage row: the
  // Bruiserbot's row 118531 has threatMultiplier 3.0.
  list.each([#(artillery, 34_521, 1.0), #(bruiser, 49_907, 3.0)], fn(row) {
    let #(#(base, _), spell4_id, threat) = row
    shown_as_the_bots(base:, spell4_id:, threat:)
  })
}

fn shown_as_the_bots(
  base base: Int,
  spell4_id spell4_id: Int,
  threat threat: Float,
) -> Nil {
  let fought = fight(level: 50, base:, prepare: unchanged)
  let tell = first_blow(fought)
  let assert [blow] = tell.offence.blows
  assert blow.threat_multiplier == threat
  let assert strike_tell.PlayerStriker(unit_id: striker, ..) = tell.striker
    as "the owner strikes, so the threat and the credit are theirs"
  assert striker == fought.owner
  let started =
    list.filter(connection_support.starts_in(frames(fought.steps)), fn(cast) {
      cast.spell4_id == spell4_id
    })
  let assert [cast, ..] = started as "the attack's 0x7ff"
  assert cast.caster_unit_id == bot_unit(fought)
  assert cast.primary_target_unit_id == foe_unit
  assert list.any(connection_support.gos_in(frames(fought.steps)), fn(go) {
    go.cast_id == cast.cast_id
  })
    as "its 0x7f4 is of the bot's cast"
}

/// The Battle Beast of the map as unit 7, started.
fn beast() -> creature.State {
  let settled =
    creature.new(Settings(
      creature: CreatureStart(
        map: MapId(world_id: 3460, instance: 0),
        incarnation: 1,
        unit_id: 7,
        life: 3,
        spawn: spawn_source.Stored(id: SpawnId(1)),
        clock_origin_ms: 5000,
        viewers: [],
        ring: [],
      ),
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      kind: Kind(
        respawn_ms: 60_000,
        attack_spell4_id: Spell4Id(5649),
        alternate_spell4_ids: [],
        attack_interval_ms: 1500,
        guard: None,
        specials: [],
      ),
      numbers: spawn_support.numbers,
      route: None,
      ground: None,
    ))
  creature_step(settled, OwnEvent(Started)).0
}

fn creature_step(
  state: creature.State,
  event: step.Event(step.ServiceEvent(creature.Message, step.NoAnswer)),
) -> #(creature.State, step.QuietServiceStep(creature.Outgoing)) {
  creature.step(
    state,
    step.Input(now: step.Now(monotonic_ms: 6000, filetime: 0), event:),
  )
}

pub fn a_kill_by_a_bot_counts_for_its_owner_and_their_party_test() -> Nil {
  use <- owned_test.run(60_000)
  let fought = fight(level: 50, base: artillery.0, prepare: unchanged)
  let tell = first_blow(fought)
  let lethal =
    strike_tell.Strike(
      ..tell,
      key: strike_tell.Key(..tell.key, unit_id: 7),
      offence: spawn_support.dealing(offence: tell.offence, damage: 100_000),
    )
  let #(_, taken) =
    creature_step(beast(), OwnEvent(Told(creature.Strike(lethal))))
  let assert [hits] =
    list.filter_map(support.effects_of(taken), fn(effect) {
      case effect {
        OwnEffect(step.Send(message: creature.KillShared(hits:, ..), ..)) ->
          Ok(hits)
        _ -> Error(Nil)
      }
    })
    as "the Beast dies and shares its kill"
  let assert [kill_share.Hit(address: owner, unit_id:, ..)] = hits
  assert unit_id == fought.owner as "the bot's blow is a hit of its owner"
  let place = map_spawn_support.at(0.0)
  let member = fn(address) {
    Member(address:, place:, alive: True, group_id: 9)
  }
  let friend = map_support.address(number: 2)
  let owed =
    kill_share.recipients(
      hits: [Hit(address: owner, unit_id:, group_id: 9, away: False)],
      members: [member(owner), member(friend)],
      corpse: place,
      rule: first_hit.OpenToAll,
      dungeon: False,
    )
  assert list.map(owed, fn(one) { one.0 }) == [owner, friend]
}

pub fn a_blow_with_no_answer_closes_and_the_next_attack_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  let fought = fight(level: 50, base: artillery.0, prepare: unchanged)
  let casts =
    list.map(blows(fought.steps), fn(strike) { { strike.1 }.key.cast_id })
  assert list.length(list.unique(casts)) >= 2
    as "no answer comes, and the bot's next cast starts at its period"
  let gone =
    list.map(connection_support.gos_in(frames(fought.steps)), fn(go) {
      go.cast_id
    })
  let assert [first, ..] = casts
  assert list.contains(gone, first)
    as "the round closes at its deadline and the go is written"
}

pub fn an_attack_timer_of_a_bot_that_is_gone_does_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, pressed) = summoned(level: 50, base: artillery.0, prepare: unchanged)
  let out = firing(run: pressed, until_ms: 3000)
  assert dict.has_key(out.due, TimerId(50)) as "the bot waits on its timer"
  let #(state, killing) =
    connection_support.at(
      state: out.state,
      ms: 3000,
      event: connection_support.a_killing_strike(),
    )
  let gone = stepped(out, state, killing, 3000)
  assert !dict.has_key(gone.due, TimerId(50))
    as "the bot is gone with its owner"
  // The timer's firing was on its way when it was cancelled.
  let #(_, late) =
    connection_support.fired_at(state: gone.state, timer: TimerId(50), ms: 3001)
  assert connection_support.written(taken: late) == []
  assert list.filter(support.effects_of(late), fn(effect) {
      case effect {
        OwnEffect(StartTimer(..)) -> True
        _ -> False
      }
    })
    == []
}

pub fn a_bots_timer_that_runs_is_cancelled_before_it_starts_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let sent_on = fn(run: Run) {
    list.filter(run.steps, fn(taken) {
      list.any(support.effects_of(taken), fn(effect) {
        case effect {
          OwnEffect(StartTimer(timer: TimerId(50), ..)) -> True
          _ -> False
        }
      })
    })
    |> list.length
  }
  // The owner moves on while the bot still runs to where they were: `armed` holds that no
  // running timer is started.
  let #(_, following) =
    summoned(level: 50, base: artillery.0, prepare: unfought)
  let followed =
    list.fold(
      [#(8.0, 4000), #(16.0, 4100), #(24.0, 4200)],
      following,
      fn(run, move) { moves(run:, x: move.0, ms: move.1) },
    )
  assert sent_on(followed) >= 2 as "the bot is sent on before it arrives"
  // The owner steps about while the bot casts.
  let #(_, fighting) =
    summoned(level: 50, base: artillery.0, prepare: unchanged)
  let fought =
    list.fold(
      [#(0.1, 4000), #(0.2, 4050), #(0.3, 4100)],
      fighting,
      fn(run, move) { moves(run:, x: move.0, ms: move.1) },
    )
  assert sent_on(fought) >= 2 as "the bot waits again at the owner's inputs"
}

/// The unit that sees no creature, so its bot has nothing to fight.
fn unfought(unit: unit_state.State) -> unit_state.State {
  unit_state.State(..unit, shown: dict.new())
}

/// The channels of the Bruiserbot's attack (Spell4 35503) that started among the frames.
fn channels(frames: List(Frame)) -> List(Int) {
  list.filter_map(connection_support.starts_in(frames), fn(start) {
    case start.spell4_id == 35_503 {
      True -> Ok(start.cast_id)
      False -> Error(Nil)
    }
  })
}

/// The gos of one cast: each as its phase and the units it names with how many effects.
fn gos_of(
  frames: List(Frame),
  cast_id: Int,
) -> List(#(Int, List(#(Int, Int)))) {
  list.filter_map(connection_support.gos_in(frames), fn(go) {
    case go.cast_id == cast_id {
      True ->
        Ok(#(
          go.phase,
          list.map(go.targets, fn(target) {
            #(target.unit_id, list.length(target.effects))
          }),
        ))
      False -> Error(Nil)
    }
  })
}

pub fn a_channel_blow_lands_at_each_pulse_and_the_cast_ends_with_its_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(owner, _, pressed) =
    summoned_among(
      class_id: 2,
      level: 50,
      base: bruiser.0,
      prepare: unchanged,
      others: [
        Other(unit_id: 41, ahead: 1.0, fights: True),
      ],
    )
  let bot = unit_id_range.bot_unit_id(owner:, count: 0)
  let open = firing(run: pressed, until_ms: 2499)
  let assert [channel] = channels(frames(open.steps))
  assert !list.contains(
    connection_support.finishes_in(frames(open.steps)),
    channel,
  )
    as "open until its channel's 1,500 ms are over"
  let over = firing(run: open, until_ms: 2500)
  let frames = frames(over.steps)
  assert list.count(connection_support.finishes_in(frames), fn(id) {
      id == channel
    })
    == 1
  // The summon's own 0x7ff is the owner's.
  let assert [parent, ..children] =
    list.filter(connection_support.starts_in(frames), fn(start) {
      start.caster_unit_id == bot
    })
  assert #(parent.cast_id, parent.caster_unit_id, parent.parent_spell4_id)
    == #(channel, bot, 0)
  assert parent.primary_target_unit_id == bot
    as "Spell4TargetMechanics 6 casts it at its caster"
  assert gos_of(frames, channel)
    == [#(0, [#(40, 0), #(41, 0)]), #(1, [#(40, 0), #(41, 0)])]
    as "a go at each pulse names the creatures picked, with no effect info"
  assert list.map(children, fn(child) {
      #(
        child.spell4_id,
        child.root_spell4_id,
        child.parent_spell4_id,
        child.caster_unit_id,
        child.primary_target_unit_id,
      )
    })
    == [
      #(49_907, 35_503, 35_503, bot, 40),
      #(49_907, 35_503, 35_503, bot, 41),
      #(49_907, 35_503, 35_503, bot, 40),
      #(49_907, 35_503, 35_503, bot, 41),
    ]
    as "one child cast for each creature at each pulse, naming its parent"
  assert list.length(list.unique(list.map(children, fn(one) { one.cast_id })))
    == 4
  assert list.map(blows(over.steps), fn(blow) { blow.0 }) == [40, 41, 40, 41]
}

/// Each go of the casts the frames write, in order, as each unit it names with its target
/// flags.
fn flags_of(
  frames frames: List(Frame),
  cast_ids cast_ids: List(Int),
) -> List(List(#(Int, Int))) {
  list.filter_map(connection_support.gos_in(frames), fn(go) {
    case list.contains(cast_ids, go.cast_id) {
      True -> Ok(cast_support.go_flags(go))
      False -> Error(Nil)
    }
  })
}

/// The run after each blow it has struck is answered at `ms` with `effect` landing.
fn landing(run run: Run, effect effect: Int, ms ms: Int) -> Run {
  list.fold(blows(run.steps), run, fn(run, blow) {
    let #(state, taken) =
      connection_support.at(
        state: run.state,
        ms:,
        event: connection_support.answered(
          key: { blow.1 }.key,
          outcome: strike_tell.Landed(
            descriptions: [cast_support.landed_blow(effect)],
            controls: [],
            armor_removed: 0,
            gates_passed: [],
            stack: None,
          ),
        ),
      )
    stepped(run, state, taken, ms)
  })
}

pub fn a_bots_go_marks_the_foes_its_area_chose_and_none_at_its_target_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Bruiserbot: the pulse's one area row is a Proxy (Spell4 35503), so its go lists no
  // effect on the foes it chose; the damage row of its child (49907) and of the
  // Artillerybot's shot (34521) is at the target alone (targetFlags 2).
  let #(owner, _, pressed) =
    summoned_among(
      class_id: 2,
      level: 50,
      base: bruiser.0,
      prepare: unchanged,
      others: [
        Other(unit_id: 41, ahead: 1.0, fights: True),
      ],
    )
  let pulsed =
    landing(
      run: firing(run: pressed, until_ms: 1250),
      effect: bruiser.1,
      ms: 1250,
    )
  let written = frames(pulsed.steps)
  let assert [channel] = channels(written)
  assert flags_of(frames: written, cast_ids: [channel])
    == [[#(40, 4), #(41, 4)]]
    as "the pulse's go marks the foes its area chose"
  let bot = unit_id_range.bot_unit_id(owner:, count: 0)
  let children =
    list.filter_map(connection_support.starts_in(written), fn(start) {
      case start.caster_unit_id == bot && start.cast_id != channel {
        True -> Ok(start.cast_id)
        False -> Error(Nil)
      }
    })
  assert flags_of(frames: written, cast_ids: children)
    == [[#(40, 0)], [#(41, 0)]]
    as "each child's go strikes its one target alone"
  let #(_, pressed) = summoned(level: 50, base: artillery.0, prepare: unchanged)
  let shot =
    landing(
      run: firing(run: pressed, until_ms: 1500),
      effect: artillery.1,
      ms: 1500,
    )
  let written = frames(shot.steps)
  let assert [cast] =
    list.filter_map(connection_support.starts_in(written), fn(start) {
      case start.spell4_id == 34_521 {
        True -> Ok(start.cast_id)
        False -> Error(Nil)
      }
    })
    as "one shot by 1,500 ms"
  assert flags_of(frames: written, cast_ids: [cast]) == [[#(40, 0)]]
    as "a shot's row is at its target alone"
}

pub fn a_blow_strikes_the_five_nearest_foes_within_three_metres_of_the_bot_test() -> Nil {
  use <- owned_test.run(60_000)
  let near = fn(unit_id, ahead) { Other(unit_id:, ahead:, fights: True) }
  list.each(
    [
      #(
        "more than five near",
        [
          near(41, 2.5),
          near(42, 0.5),
          near(43, 1.0),
          near(44, 1.5),
          near(45, 2.0),
        ],
        [40, 42, 43, 44, 45],
      ),
      #("one out of reach", [near(41, 3.5), near(42, 2.9)], [40, 42]),
      #(
        "one that does not fight the owner yet",
        [Other(unit_id: 41, ahead: 0.2, fights: False)],
        [40, 41],
      ),
    ],
    fn(row) {
      let #(name, others, struck) = row
      let #(_, _, pressed) =
        summoned_among(
          class_id: 2,
          level: 50,
          base: bruiser.0,
          prepare: unchanged,
          others:,
        )
      // The first pulse is 250 ms after the channel starts.
      let pulsed = firing(run: pressed, until_ms: 1250)
      assert list.map(blows(pulsed.steps), fn(blow) { blow.0 }) == struck
        as name
    },
  )
}

/// Whether the step tells a player a blow of the owner's duel.
fn tells_the_opponent(taken: ConnectionStep(Request)) -> Bool {
  list.any(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellMap(told: map_message.TellLanding(
          landing: map_message.FoeStrike(..),
          ..,
        ))),
        ..,
      )) -> True
      _ -> False
    }
  })
}

pub fn a_bots_blow_never_strikes_the_owners_duel_opponent_test() -> Nil {
  use <- owned_test.run(60_000)
  let opponent = connection_support.viewer_unit_id(1)
  // The owner is in a duel with a player in sight who stands where the owner does, inside
  // the Bruiserbot's area of 3 m: its pulse strikes the creature alone.
  let duelling = fn(unit: unit_state.State) {
    unit_state.State(
      ..unit,
      duel_opponent: Some(opponent),
      viewers: dict.from_list([
        #(
          connection_support.viewer_address(1),
          player_address.Viewer(
            unit_id: opponent,
            generation: connection_support.viewer_sight(1),
          ),
        ),
      ]),
      shown: dict.insert(
        unit.shown,
        opponent,
        shown.ShownPlayer(
          state: PlayerState(
            ..player_state_support.a_player(),
            dueling: True,
            place: Some(movement.place(state: unit.movement)),
          ),
        ),
      ),
    )
  }
  let #(_, _, pressed) =
    summoned_among(
      class_id: 2,
      level: 50,
      base: bruiser.0,
      prepare: duelling,
      others: [],
    )
  let pulsed = firing(run: pressed, until_ms: 1250)
  assert list.map(blows(pulsed.steps), fn(blow) { blow.0 }) == [foe_unit]
  assert !list.any(pulsed.steps, tells_the_opponent)
}

pub fn a_bot_replaced_during_its_channel_strikes_no_more_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, bag_index, pressed) =
    summoned_among(
      class_id: 2,
      level: 50,
      base: bruiser.0,
      prepare: unchanged,
      others: [],
    )
  // The second channel starts at 3,000 ms, so 3,300 ms is between its two pulses.
  let open = firing(run: pressed, until_ms: 3300)
  let assert [_, channel] = channels(frames(open.steps))
  let replaced = pressed_again(run: open, bag_index:, ms: 3300)
  let since = list.length(open.steps)
  assert list.contains(
    connection_support.finishes_in(frames(list.drop(replaced.steps, since))),
    channel,
  )
    as "the replaced bot's cast is finished"
  let over = firing(run: replaced, until_ms: 5000)
  assert gos_of(frames(over.steps), channel) == [#(0, [#(40, 0)])]
    as "no second pulse"
  let assert [new_channel, ..] = channels(frames(list.drop(over.steps, since)))
  assert new_channel != channel
  assert list.length(blows(list.drop(over.steps, since))) == 2
    as "the new bot's own two pulses and none of the replaced one's"
}

pub fn two_bots_that_fight_at_once_keep_their_own_timers_and_cast_ids_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(owner, _, pressed) =
    summoned_among(
      class_id: 2,
      level: 50,
      base: bruiser.0,
      prepare: unchanged,
      others: [
        Other(unit_id: 41, ahead: 1.0, fights: True),
      ],
    )
  let repairbot =
    connection_support.bag_index_of(
      tables: character_tables.shared(),
      class_id: 2,
      level: 50,
      ability: repair.0,
    )
  let alone = firing(run: pressed, until_ms: 2600)
  let both =
    firing(
      run: pressed_again(run: alone, bag_index: repairbot, ms: 2600),
      until_ms: 9000,
    )
  assert dict.has_key(both.due, TimerId(50))
    && dict.has_key(both.due, TimerId(51))
    as "each bot waits on its own timer"
  let casts =
    connection_support.starts_in(frames(both.steps))
    |> list.filter(fn(start) { start.caster_unit_id != owner })
  let of = fn(count) {
    let bot = unit_id_range.bot_unit_id(owner:, count:)
    list.filter(casts, fn(start) { start.caster_unit_id == bot })
    |> list.map(fn(start) { start.spell4_id })
    |> list.unique
  }
  assert of(0) == [35_503, 49_907]
  assert of(1) == [49_983, 70_622]
  let ids = list.map(casts, fn(start) { start.cast_id })
  assert list.unique(ids) == ids
}

/// The run after the second press of a bot's button, at `ms`: the same bot's replaces it.
fn pressed_again(run run: Run, bag_index bag_index: Int, ms ms: Int) -> Run {
  let #(state, taken) =
    connection_support.pressed_at(
      state: run.state,
      bag_index:,
      client_cast_id: 2,
      target: 0,
      ms:,
    )
  stepped(run, state, taken, ms)
}

/// The run after a creature's blow of `damage` lands on the owner at `ms`.
fn hurt(run: Run, damage damage: Int, ms ms: Int) -> Run {
  let #(state, taken) =
    connection_support.at(
      state: run.state,
      ms:,
      event: connection_support.a_strike_dealing(damage:),
    )
  stepped(run, state, taken, ms)
}

fn shield(run: Run) -> Int {
  let assert Some(unit) = unit_driver.unit_of(run.state)
  player_life.shield(life: unit.life)
}

pub fn the_repairbots_shield_reaches_its_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(owner, pressed) =
    summoned(level: 50, base: repair.0, prepare: unchanged)
  let bot = unit_id_range.bot_unit_id(owner:, count: 0)
  // The shot goes at 1,500 ms and the shield 250 ms after it.
  let before = firing(run: hurt(pressed, damage: 300, ms: 1100), until_ms: 1749)
  let low = shield(before)
  let since = list.length(before.steps)
  let after = firing(run: before, until_ms: 1750)
  assert shield(after) > low
  let frames = frames(list.drop(after.steps, since))
  let assert [child] = connection_support.starts_in(frames)
  assert #(
      child.spell4_id,
      child.parent_spell4_id,
      child.caster_unit_id,
      child.primary_target_unit_id,
    )
    == #(70_622, 49_983, bot, bot)
    as "Spell4TargetMechanics 7 casts it at its caster"
  let assert [go] = connection_support.gos_in(frames)
  assert go.cast_id == child.cast_id
  let assert [target] = go.targets
  assert target.unit_id == owner
  assert target.flags == 4
    as "Spell4Effects 179675 has targetFlags 4: the area of the shield's spell"
  let assert [effect] = target.effects
  assert effect.spell4_effects_id == 179_675
  let assert spell_effect_result.Damage(shown) = effect.result
  let description = shown.description
  assert description.damage_type == damage_type.HealShields
  assert description.health_damage_with_overkill - description.overkill
    == shield(after) - low
    as "the go shows what the shield took"
  assert connection_support.finishes_in(frames) == [child.cast_id]
}

pub fn a_shield_due_after_the_bot_is_gone_restores_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, bag_index, pressed) =
    summoned_among(
      class_id: 2,
      level: 50,
      base: repair.0,
      prepare: unchanged,
      others: [],
    )
  // Shots go at 1,500 and 4,500 ms, and each one's shield 250 ms later.
  let hurt_once = hurt(pressed, damage: 3000, ms: 1100)
  let first = firing(run: hurt_once, until_ms: 1749)
  let low = shield(first)
  let landed = firing(run: first, until_ms: 1750)
  assert shield(landed) > low as "with the bot out, its shield lands"
  let shot = firing(run: landed, until_ms: 4600)
  let held = shield(shot)
  // The new bot's own shot goes at 5,100 ms, so its shield is not due before 5,350 ms.
  let after =
    firing(run: pressed_again(run: shot, bag_index:, ms: 4600), until_ms: 5349)
  assert shield(after) == held as "the replaced bot's shield went with it"
}

/// The Geist's summon, Spell4Base 21743, and its attack at tier 1.
const geist_base = 21_743

const geist_attack = 36_174

pub fn the_geist_strikes_what_its_owner_fights_and_the_blow_is_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(owner, _, run) =
    summoned_among(
      class_id: 3,
      level: 50,
      base: geist_base,
      prepare: unchanged,
      others: [],
    )
  let steps = firing(run:, until_ms: 5000).steps
  let geist = unit_id_range.bot_unit_id(owner:, count: 0)
  let assert [cast, ..] =
    list.filter(connection_support.starts_in(frames(steps)), fn(cast) {
      cast.spell4_id == geist_attack
    })
    as "the Geist's attack's 0x7ff"
  assert #(cast.caster_unit_id, cast.primary_target_unit_id)
    == #(geist, foe_unit)
  assert list.any(connection_support.gos_in(frames(steps)), fn(go) {
    go.cast_id == cast.cast_id
  })
    as "the owner is written the go"
  assert list.contains(
    connection_support.finishes_in(frames(steps)),
    cast.cast_id,
  )
    as "and the end"
  let told = owned_news(steps, geist)
  assert list.any(told, fn(news) {
    case news {
      unit_news.CastWent(go:) -> go.cast_id == cast.cast_id
      _ -> False
    }
  })
    as "the map is told the go"
  assert list.contains(told, unit_news.CastFinished(cast_id: cast.cast_id))
    as "and the end"
  let assert [#(struck, tell), ..] = blows(steps) as "the Geist strikes"
  assert struck == foe_unit
  let assert strike_tell.PlayerStriker(unit_id: striker, ..) = tell.striker
    as "the owner strikes, so the threat is theirs"
  assert striker == owner
}

/// The news of the unit `unit_id` the steps tell the map, in order.
fn owned_news(
  steps: List(ConnectionStep(Request)),
  unit_id: Int,
) -> List(unit_news.News) {
  list.flat_map(steps, support.effects_of)
  |> list.filter_map(fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellMap(told: map_message.OwnedNews(
          news: unit_news.PeerNews(unit_id: of, news:),
          ..,
        ))),
        ..,
      ))
        if of == unit_id
      -> Ok(news)
      _ -> Error(Nil)
    }
  })
}
