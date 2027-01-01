//// What a striker and the unit it strikes tell each other, both ways: a player's
//// connection striking a creature, and a creature striking a player's connection,
//// with one tell type, and what a creature that fights a player tells that
//// player's connection. They sit apart from both processes' rules so the
//// connection's request type (genesis_prime/platform/client_connection) and the creature's
//// rule (genesis_prime/unit/creature/creature) share them with no import between the two.
////
//// ```
//// player's connection                                       creature
////   Tell(Map(..), TellCreature(a, unit, life, Strike(Strike(key, Unit(a), PlayerStriker(unit, place, seq, rolls), offence))))
////                                                            ─▶ hit rule ─▶ health, 0x937, 0x88c to its viewers
////   SentByTarget(Answered(key, outcome))   ◀─ Relay(to: a, Struck(Answered(key, outcome))) through the map,
////                                             which sends it to Unit(a)
////
////   SentByFoe(Threatened(unit, life))      ◀─ the creature put the player on its threat list
////   SentByFoe(Attacks(Strike(key, Creature(..), CreatureStriker(unit, spell4_id), offence)))
////                                          ◀─ the creature's own strike
////   hit rule on the player's health and shield, rolls from the player's seed; the states
////   the strike carries land on the player (its held list, a timer each, 0x87f, news to viewers)
////   before the answer goes
////   Tell(Map(..), TellCreature(a, unit, life, StrikeAnswered(Answered(key, outcome)))) ─▶ the creature's round
////   SentByFoe(Unlisted(key, instance_ids)) ◀─ the creature's round for `key` ended with no go
////                                          naming the states (deadline, leash, broken charge
////                                          or death): the player ends the states of those ids
////   SentByFoe(Released(unit))              ◀─ the creature took the player off its threat list
////   (each SentByFoe is sent to the player's Unit(a) and taken by that unit)
////
//// caster's connection C                                     healed player's connection T
////   Tell(map, TellLanding(C, T, HealStrike(PlayerStrike(key, C, outgoing, heals))))
////                                                            ─▶ the map: Relayed(Landed(..)) to Unit(T), then
////                                                               each heal row on T's life, in order
////   SentByPlayer(Answer(PlayerAnswered(key, outcome))) ◀─ the map ◀─ Tell(map, TellLanding(T, C, HealAnswer(..))),
////                                                 then T's own news
////
//// striker's connection H, in a started duel                     the duel opponent's connection T
////   Tell(map, TellLanding(H, T, FoeStrike(Strike(key, Unit(H), PlayerStriker(..), offence))))
////                                                            ─▶ the hit rule, leaving at least 1 health
////   SentByPlayer(FoeAnswer(Answered(key, outcome)))     ◀─ the map ◀─ Tell(map, TellLanding(T, H, FoeAnswer(..)))
////
//// caster's connection C                                     ally's connection T (holds C's Proc row)
////   a creature's blow lands on T, T alive, C among T's viewers
////   SentByPlayer(Event(PlayerEvent(T's unit, events))) ◀─ the map ◀─ Tell(map, TellLanding(T, C, AllyEvent(..))),
////                                                 the events C's Proc rows on T wait for, never asked
////   ─▶ C raises each event with T's unit as its holder, draws the chances from its own
////      seed, and fires the rows C holds on T: the child cast of the row's spell
//// ```
////
//// - **The key** names one strike: the cast, the occasion (a go's phase, or a tick of
////   one of its periodic rows) and the struck unit, so an answer finds its round and a
////   late one finds none.
//// - **No process waits.** The strike and the answer are tells; the striker keeps a
////   deadline for each round (genesis_prime/unit/spell/strike,
////   genesis_prime/unit/creature/creature_fight).
//// - **The answer goes to `from`**, the address of the striker, which the struck
////   unit cannot find from the key.
//// - **The struck unit's owner rolls when the striker is a creature**: a creature
////   keeps no random state, so the struck player's connection draws the rolls from
////   its own seed, and a recording of that connection replays them.
//// - **A strike carries the crowd-control states** of its phase (`ControlTell`) beside
////   its damage, or alone: a phase with a stun and no damage still tells the unit
////   (Stagger's 38780). The creature answers `Landed` with the states it took, and
////   only those are listed in the caster's go (genesis_prime/unit/creature/creature_control).
//// - **The answer marks the state that broke a cast**: the creature sets
////   `ControlLanded.interrupted` on the first landed state of the strike that broke its
////   open cast, so the striker's connection writes the combat log's interrupt line with the
////   go (genesis_prime/unit/cast/frame `states_logged`) and no message is added. A state
////   that breaks nothing, a death and a leash carry no mark
////   (genesis_prime/unit/creature/creature_control `gaps` lists what no mark covers).
//// - **A strike that carries states and no blows runs no hit rule on the player**: it
////   draws no rolls, deals nothing, and neither puts the creature on the player's fight
////   list nor changes the player's combat flag, health or shield. A refusing player (dead)
////   and a player the strike's own blows kill answer with no `controls`.
//// - **`Unlisted` ends the states no written go names.** The creature's round marks a key
////   complete at its deadline (`deadline_ms`); a state the player landed after that is left
////   out of the go the creature's caster lists. A round that ends at the leash or a broken
////   charge leaves out the strikes it still awaited the same way, and a creature that dies
////   writes no go, so none of its states is listed. For each, the creature tells the
////   player's connection to end the state, naming the instance ids it sent (a guess: no
////   client rule says the server must end them, but the client's 0x87f waits for a go that
////   lists the id, so a state the server holds and the client never shows would refuse the
////   player's casts and moves unseen). The strike and `Unlisted` travel creature, map,
////   player, each hop with one sender, so the player lands a state before it reads the
////   `Unlisted` that ends it. An id the player holds no state for is ignored. Only a
////   creature whose process crashes sends none, and the player's own timer ends the state
////   with its 0x880.
//// - **A strike carries the gates of its rows** (`Gate`): each row of the strike, damage,
////   crowd control or go, whose target apply prerequisite reads the struck creature's own
////   state, with the prerequisite as parsed. The creature checks them against its own state
////   when the strike arrives (genesis_prime/shared/quest/prerequisite `of_creature`), before the hit
////   rule, and answers the effect ids it passed (`gates_passed`) with `Landed`, `Immune` and
////   `Deflected`, so a deflect still checks its gates: a blow or state of a row that did
////   not pass is not dealt or taken, so it is in neither `descriptions` nor `controls`. A
////   gated go row applies on a unit only when that unit's answer lists its id
////   (genesis_prime/unit/cast/cast `went`): `Refused`, an answer after the round closed and no
////   answer at all pass no gate. A row with no gate is unaffected. A phase whose struck
////   units get a gated go row and nothing else still tells them a strike, with no blows and
////   no states: a go row that needs no gate sends none. No call, process or timer is added:
////   the check is the creature's own step of the strike it was told, and the round's one
////   deadline covers it. A creature's strike carries the gates of its damage rows on the struck
////   player's own movement (`creature_attack.movement_gates`), and the player checks them the
////   same way against the state flags its client last sent, as the strike lands
////   (genesis_prime/unit/life/life `struck`). A strike none of whose rows passed answers `Landed`
////   with nothing in it, and the creature leaves the player out of its go.
//// - **A strike carries the stack of a node it gives** (`StackTell`) when its cast's lasting
////   row on the struck creature belongs to a stack group: a node-giving row with no blow also
////   tells a strike, so the creature's ledger (genesis_prime/shared/unit/stack_ledger) decides
////   the stack group's verdict (`lasting.stack_verdict`) in the round's one trip. `Landed` and
////   `Immune` answer it with `stack`: `Lodged`, or `Declined` with the cast result the caster
////   shows, which leaves the creature out of the cast's go. A cast the verdict replaces is not
////   answered here: its caster is told `Pushed` through the map, after the answer.
//// - **A strike told to another player carries heals only** (`PlayerStrike`): the rows that
////   passed the caster's gates and the caster's outgoing heal multiplier, and the healed
////   player's connection applies them to its own life and answers each row's split
////   (genesis_prime/unit/life/landing). It carries no deadline, so a late one is applied.
//// - **A player's strike carries its place and move sequence number**, so a
////   creature it puts on a fight finds it, ordered with the moves its connection
////   tells (genesis_prime/unit/creature/creature_fight).

import genesis_prime/data/message/cast_result.{type CastResult}
import genesis_prime/data/table/id.{type Spell4EffectsId, type Spell4Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{type Address}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/heal_parts
import genesis_prime/shared/combat/hit.{
  type Description, type Offence, type Rolls,
}
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_casts
import gleam/list
import gleam/option.{type Option}

/// How long a round waits for its answers, in milliseconds. A creature's respawn time
/// is never below it (genesis_prime/shared/creature/creature_kind), so a unit does not stand
/// again while a round it was struck in is open.
pub const deadline_ms = 1000

/// One strike: the cast, the occasion and the struck unit.
pub type Key {
  Key(cast_id: Int, occasion: Occasion, unit_id: Int)
}

/// What a strike of a cast is for: a go of the phase `phase` (for a creature's cast the go's
/// index in its gos, since two of its gos may have one phase), a bot's blow, or the tick `tick` of the
/// periodic damage row `effect_id` in the schedule its `go`th go on the unit started
/// (genesis_prime/shared/spell/ticking): a later go starts the schedule again, and a round of
/// the earlier schedule may still be open with the same tick number.
pub type Occasion {
  AtGo(phase: Int)
  AtTick(effect_id: Spell4EffectsId, go: Int, tick: Int)
  /// The one blow of a bot's cast. Each blow of a bot is a cast of its own, so the cast id
  /// of the key names it.
  AtBot
}

/// What a striker tells the unit it strikes: the strike's key, the striker's
/// address, which the answer goes to, who the striker is, its offence, the
/// crowd-control states its phase puts on the unit, the gates of its rows
/// that the unit checks against its own state, and the stack of the node the cast gives
/// the unit (none when it gives none that belongs to a stack group).
pub type Tell {
  Strike(
    key: Key,
    from: Address,
    striker: Striker,
    offence: Offence,
    controls: List(ControlTell),
    gates: List(Gate),
    stack: Option(StackTell),
  )
}

/// The node a cast gives a creature, as the creature's ledger reads it
/// (genesis_prime/shared/unit/stack_ledger): the cast with its stack and start
/// (`lasting.StackedCast`), whether the cast stays when its caster leaves
/// (`outlives_caster`, Spell4 propertyFlags 0x100: the client keeps such a cast when the
/// caster's unit is removed, `cast.target_node_end`), and when the node ends, on the clock the
/// creature and the caster's connection share. The caster is the strike's `PlayerStriker`:
/// only a player's strike carries a stack, and the ledger keeps the caster's unit address
/// (`from`), which a push-off is told to. `effect_id` is the Spell4Effects id of the node-giving
/// row, which names that row's gate among the strike's `gates`: the creature lodges only when the
/// row has no gate or its gate is passed, since a row whose gate failed gives no node.
/// `groups` are the spell groups of the cast's spell (Spell4GroupList), which a type 129
/// prerequisite on the creature reads.
///
/// A strike that carries only a stack (no blows, no states, no gates: the 417 spells whose
/// node-giving lasting row has no strike row) is only lodged, a guess of this server: the
/// creature answers `Landed` with no descriptions, no states and the verdict, rolls no
/// deflect, takes no part in the fight and is not struck at; a creature that refuses it
/// (dead, despawned, walking home) is answered as a unit no strike is told to is today and
/// lodges nothing. A strike with blows, states or gates carries its stack besides them.
pub type StackTell {
  StackTell(
    cast: lasting.StackedCast,
    outlives_caster: Bool,
    ends: unit_casts.EffectEnd,
    effect_id: Int,
    groups: List(Int),
  )
}

/// What the creature's ledger decided of a `StackTell`, told in the answer. The creature
/// lodges before it applies the strike's states (`creature` header): a `Declined` cast answers
/// `controls: []` and no state is applied, whatever the strike asked. A creature whose node-row
/// gate failed lodges nothing and answers no stack (`None`).
pub type StackAnswer {
  /// The ledger holds the cast, in a group with room or by replacing the oldest casts of the
  /// group, whose casters are told `Pushed`.
  Lodged
  /// A cast of higher `Spell4.stackPriority` stays: the cast's blows still land, but the cast
  /// gives the creature no node and no state, and the caster shows this result, 148 (the
  /// target's cast is stronger) or 149 (the caster's own is), as a 0x7fc after the go's 0x7fd
  /// (`opcode.0x7fc.timing`). The caster keeps the creature in the go with its blows (a
  /// creature left with no effect info is left out whole, since a node with none still makes a
  /// buff, `opcode.0x7f4.first_start`): see `NodeLeftOut`.
  Declined(result: CastResult)
}

/// Why a creature's node of a go is not made, as the strike round carries it to the cast rule
/// (genesis_prime/unit/spell/strike `Place.Answered`, `Went`).
pub type NodeLeftOut {
  /// The creature's ledger declined the cast: the go lists the creature with its blows and no
  /// node, and shows this result after the 0x7fd.
  StackRefused(result: CastResult)
  /// A creature's push off came while the round was open (`Pushed`): the node is never made and
  /// nothing is shown. The creature ended the states of the cast it had applied when its ledger
  /// replaced the cast (`Pushed`'s table), so the go lists the unit with its blows only.
  PushedBeforeClose
}

/// What a creature tells the caster of casts its ledger replaced: the creature's unit id and
/// life and the ids of the caster's casts whose node on it is over, which the caster ends with
/// 0x811 and the states the node held (`opcode.0x811`). Told through the map to the caster's
/// unit, once for each caster, after the answer of the strike that replaced them. The creature
/// itself ends the states of each replaced cast that its caster's strike applied, when its ledger
/// replaces the cast (as `ControlsEnd` ends them), whether the caster ever made the node or not.
///
/// | If | Then |
/// |---|---|
/// | the tell is in flight when the creature or the map ends | dropped: the caster keeps a node the creature no longer counts, and it ends by its own time (a server choice) |
/// | a round of the cast is open with the creature answered | the strike rule files it first (`strike.pushed_off`): the node is never made (`PushedBeforeClose`); the states the strike applied ended with the replace, so no `ControlsEnd` is needed |
/// | the ledger replaces a cast whose node the caster made | the creature ends the cast's states at the replace; the caster's own `ControlsEnd` then finds none and changes nothing |
/// | the caster holds none of the casts, or a node of another life | it changes nothing |
/// | the same cast is told twice | the second finds no node and changes nothing |
/// | no reply is awaited | no deadline: the creature sends and goes on |
/// | the caster's unit left or ended | the map drops the tell (a unit of this run); the creature already dropped the entry |
pub type Pushed {
  Pushed(unit_id: Int, life: Int, cast_ids: List(Int))
}

/// The target apply prerequisite of one row of a strike, which the struck creature
/// checks against its own state (`Spell4Effects.prerequisiteIdTargetApply`): the row's
/// Spell4Effects id, which a blow (`hit.Blow.spell4_effects_id`) or a state
/// (`ControlTell.effect_id`) of the row carries too, and the prerequisite as the load
/// parsed it, so the creature needs no table.
pub type Gate {
  Gate(effect_id: Int, prerequisite: Prerequisite)
}

/// The strike without the blows (`hit.Blow.spell4_effects_id`) and states
/// (`ControlTell.effect_id`) of the rows whose gate `subject`, the struck unit, does not pass,
/// and the effect ids of the gates it passed, in the strike's order. A gate that reads something
/// the subject does not hold (`prerequisite.NotRead`) does not pass.
pub fn gated(
  tell tell: Tell,
  subject subject: prerequisite.Subject,
) -> #(Tell, List(Int)) {
  let #(passing, failing) =
    list.partition(tell.gates, fn(gate) {
      case prerequisite.check(prerequisite: gate.prerequisite, subject:) {
        prerequisite.Passes -> True
        prerequisite.Fails | prerequisite.NotRead(..) -> False
      }
    })
  let failed = list.map(failing, fn(gate) { gate.effect_id })
  let offence =
    hit.Offence(
      ..tell.offence,
      blows: list.filter(tell.offence.blows, fn(blow) {
        !list.contains(failed, blow.spell4_effects_id)
      }),
    )
  let controls =
    list.filter(tell.controls, fn(control) {
      !list.contains(failed, control.effect_id)
    })
  #(
    Strike(..tell, offence:, controls:),
    list.map(passing, fn(gate) { gate.effect_id }),
  )
}

/// A state the unit took: the effect as it was told, and when the creature's hold ends
/// (`lasts.Ends`): at a monotonic time in milliseconds (its arrival plus delay plus
/// duration, on the clock the creature and the caster's connection share), or when the
/// caster's node for it is removed, so the node lives exactly as long as the state does. `interrupted` names the
/// cast this state broke: the creature marks the first state that landed of the strike
/// that broke an open charge or special, and no other, so the caster's combat log shows
/// the interrupt once (`opcode.0x247.interrupted`).
pub type ControlLanded {
  ControlLanded(
    tell: ControlTell,
    ends_at_ms: lasts.Ends,
    interrupted: Option(Interrupted),
  )
}

/// The cast of the creature that a state broke: the Spell4 of the charge or special, which
/// the combat log line names as the spell interrupted.
pub type Interrupted {
  Interrupted(spell4_id: Spell4Id)
}

/// One CCStateSet effect a strike puts on the unit: its Spell4Effects id, the instance
/// id the caster gave it for the go, and its row (genesis_prime/shared/spell/crowd_control
/// `Row`: the state, the delay before and the duration of the effect in milliseconds,
/// and the Interrupt Armor it removes). The cast id is the strike's key's. The creature
/// holds the state from the tell until the delay and duration have passed and sends the
/// state's 0x87f and 0x880 with this instance id (`cc_state.instance_id`). A Knockback,
/// Pushback or Pull state carries the `throw` its helper spell names
/// (`spell_plan.CrowdControl.move`), which the creature that takes the state is thrown by;
/// its reference is the striker's place and hit radius when the strike was told.
pub type ControlTell {
  ControlTell(
    effect_id: Int,
    instance_id: Int,
    row: crowd_control.Row,
    /// The row's dataBits02 has flag 2: the client gives the state its full durationTime,
    /// whatever the struck unit's level, CC Resilience or CC Duration Modifier
    /// (`CCStateSetEffectLifetime`). The row's other state is read the same way either way.
    /// A strike a player casts leaves it False: its states land on creatures, whose rules
    /// read no resilience.
    keeps_full_length: Bool,
    throw: Option(forced_move.Throw),
  )
}

/// Who strikes, with what the struck unit's owner needs of it.
pub type Striker {
  /// A player: its unit, the group it is in (0 for none), the place it struck from and the move
  /// sequence number of that place (genesis_prime/connection/connection), its hit radius (its race's Race row,
  /// genesis_prime/shared/combat/hit_radius), whether it is dead as it tells the strike (a `Died`
  /// proc's cast, a standing spell's tick) and its rolls, from its connection's seed.
  PlayerStriker(
    unit_id: Int,
    group_id: Int,
    place: Place,
    seq: Int,
    hit_radius: Float,
    dead: Bool,
    rolls: Rolls,
  )
  /// A creature, which keeps no random state: the struck player's connection
  /// draws the rolls. It names its unit and the Spell4 of the attack, the spell a
  /// player's procs of blows taken match their group filter against.
  CreatureStriker(unit_id: Int, spell4_id: Spell4Id)
}

/// The unit address a strike names as its sender: a player's strike told from that
/// player's own unit. A creature's strike, or one that names another address as its
/// sender, names none.
pub fn player_sender(tell tell: Tell) -> Result(UnitAddress, Nil) {
  case tell.from, tell.striker {
    step.Unit(address:), PlayerStriker(..) -> Ok(address)
    _, _ -> Error(Nil)
  }
}

/// Why a unit does not take a strike.
pub type Refusal {
  /// The unit is dead: it was killed after the striker's picture showed it
  /// alive (`Spell4ValidTargets.targetBitmask`: no area strikes a dead unit).
  Dead
  /// The creature gave up its fight and walks home, taking no strike until it
  /// is there.
  Returning
  /// The creature was removed from the field by a DespawnUnit effect and takes no strike
  /// until its next life; `Dead` would name a death that did not happen.
  Despawned
  /// A player takes no blow of the striker: the two are in no duel, or the player has
  /// yielded it.
  NotDueling
  /// The unit is one a Soldier event's players defend, which takes no strike of a player.
  Defended
}

/// What a creature answers a strike with.
pub type Outcome {
  /// The blows landed: a description for each (genesis_prime/shared/combat/hit), and the
  /// states the unit took of the strike's `controls` (a unit that takes none
  /// answers `[]`), and the interrupt armor the strike took off it (`armor_removed`, 0
  /// when none), which the striker's connection shows as a ModifyInterruptArmor line.
  /// `gates_passed` is the effect ids of the strike's `gates` the unit passed (`[]` when
  /// it has none): the blows and states of a gated row that is not listed are in none of the
  /// rest. `stack` is the ledger's answer when the strike carried a stack (`None` when it
  /// carried none, or when the creature lodged nothing because the node row's gate failed); a
  /// strike that carried only a stack answers `Landed` with no description (`StackTell`).
  Landed(
    descriptions: List(Description),
    controls: List(ControlLanded),
    armor_removed: Int,
    gates_passed: List(Int),
    stack: Option(StackAnswer),
  )
  /// A guarded creature (genesis_prime/unit/creature/creature_guard) took no damage from a
  /// strike that had blows: it keeps its health, the states it took of the strike's
  /// `controls` still land, and the striker's connection shows the immunity
  /// (`opcode.0x247.immunity`). Its states can still wear down the creature's interrupt armor, so
  /// it carries `armor_removed`, `gates_passed` and `stack` as `Landed` does.
  Immune(
    controls: List(ControlLanded),
    armor_removed: Int,
    gates_passed: List(Int),
    stack: Option(StackAnswer),
  )
  /// The creature deflected the whole strike. It still checked the strike's gates and
  /// carries the ids it passed as `Landed` does; whether the deflect itself stops a go row
  /// stays as the cast rule has it (genesis_prime/unit/cast/cast `went`).
  Deflected(gates_passed: List(Int))
  /// The creature took no strike.
  Refused(why: Refusal)
}

/// The outcome of a strike that landed, met the immunity or was deflected, naming the effect
/// ids of the gates the creature passed. A refusal passes none.
pub fn with_gates_passed(
  outcome outcome: Outcome,
  gates_passed gates_passed: List(Int),
) -> Outcome {
  case outcome {
    Landed(descriptions:, controls:, armor_removed:, stack:, ..) ->
      Landed(descriptions:, controls:, armor_removed:, gates_passed:, stack:)
    Immune(controls:, armor_removed:, stack:, ..) ->
      Immune(controls:, armor_removed:, gates_passed:, stack:)
    Deflected(..) -> Deflected(gates_passed:)
    Refused(..) -> outcome
  }
}

/// The struck unit's answer to the strike of `key`.
pub type Answered {
  Answered(key: Key, outcome: Outcome)
}

/// One heal row a caster tells another player: the row's Spell4Effects id, the vital it
/// heals, whether the caster's critical roll made it a critical heal, and the amount: the
/// formula's amount from the caster's stats, times the caster's critical severity when
/// `critical`, before the outgoing and incoming multipliers and the split of the vitals
/// (a marked guess shared with the caster's own heals, `hit.heal_rolled`). `extra` is the
/// amount of the extra heal of a multi-heal, which the caster's multi-heal roll adds, before
/// the same multipliers and split. `delay_ms` is
/// the row's delay after its go, which the healed player's connection waits before it
/// raises its vital.
pub type HealTell {
  HealTell(
    effect_id: Spell4EffectsId,
    vital: effect_kind.Vital,
    amount: Int,
    critical: Bool,
    delay_ms: Int,
    extra: Option(Int),
  )
}

/// What a caster's connection tells the connection of another player its cast heals:
/// the strike's key and the caster's unit, which the answer is
/// told to, the caster's HealingMultiplierOutgoing (162) and the heal rows that passed
/// the caster's gates, in the plan's rank order, each already rolled for a critical. It
/// carries heals only, so no blow, state or gate can reach a player.
///
/// The sequence of a told heal is drawn in the module diagram of `unit/spell/strike`.
///
/// No deadline is added: the caster's round closes 1000 ms after the strike
/// (`deadline_ms`) and drops a late answer. A player that is dead answers `PlayerDead`,
/// and its place is left out of the go. A player that never answers is left out when the
/// round closes. A `PlayerStrike` that arrives after the round closed is still applied by
/// T; its answer is dropped, and the caster's roll is already spent.
pub type PlayerStrike {
  PlayerStrike(
    key: Key,
    from: UnitAddress,
    outgoing: Float,
    heals: List(HealTell),
  )
}

/// What an ally's connection tells the caster's connection of a blow on the ally: the
/// ally's unit and the events of the blow that the caster waits for, as the ally's own
/// rule made them (`holder` none). The caster's connection takes the unit as the holder of
/// each event and fires the Proc rows it holds on that unit; the tell names no sender, as
/// the other tells between players do not.
pub type PlayerEvent {
  PlayerEvent(unit_id: Int, events: List(proc_event.Event))
}

/// One heal row as the healed player applied it: the row, the vital, the split of the
/// amount the player's own multipliers and room gave, whether the row told was
/// critical (copied from the `HealTell`, never rolled by the player), and the split of the
/// row's extra heal, in the room the main heal left.
pub type HealLanded {
  HealLanded(
    effect_id: Spell4EffectsId,
    vital: effect_kind.Vital,
    split: heal_parts.Split,
    critical: Bool,
    extra: Option(heal_parts.Split),
  )
}

/// What a player answers a `PlayerStrike` with.
pub type PlayerOutcome {
  /// Every heal row was applied in the order told, each on the life the one before
  /// left; the list is the rows in that order.
  HealsLanded(heals: List(HealLanded))
  /// The player is dead and took no row.
  PlayerDead
}

/// The healed player's answer to the strike of `key`.
pub type PlayerAnswered {
  PlayerAnswered(key: Key, outcome: PlayerOutcome)
}

/// What a creature that fights a player tells the player's connection, sent to the
/// player's `Unit`.
pub type Fight {
  /// The creature `unit_id` of life `life` put the player on its threat list.
  Threatened(unit_id: Int, life: Int)
  /// The creature `unit_id` took the player off its threat list: it leashed or
  /// died, or the player died.
  Released(unit_id: Int)
  /// The creature strikes the player.
  Attacks(tell: Tell)
  /// The creature's round of the strike `key` ended with no go that names the instance ids
  /// `instance_ids` of its states in that strike (the deadline passed with no answer from
  /// this player, or the creature left, broke its charge or died): the states the player
  /// holds under those ids end now (0x880), and an id with no held state is ignored.
  Unlisted(key: Key, instance_ids: List(Int))
}
