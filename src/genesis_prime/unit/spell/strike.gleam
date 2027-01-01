//// A player's strikes, a feature of the game connection's rule as the cast rule
//// is: when a go asks for its targets, which units it strikes, the tell each one is
//// sent with the caster's rolls, the answers that come back and the round that
//// closes when each is in or its deadline has passed. The creature that owns a
//// struck unit decides what the strike does to it (genesis_prime/unit/creature/creature_life);
//// this rule decides who is struck and when the go is written.
////
//// ```
//// cast rule                      this rule (the caster's connection)                       creature Ci
//// go timer ─▶ Effect Strike(GoAsked k, phase, spell, primary)
////   select(asked, attacker, picture, areas) ─▶ Selection: the units, in the area row's order
////   the connection draws 12 bytes of its seed for each unit, then the gates' rolls, the
////   throws' draws, one 4-byte word for each heal row and player told, one 4-byte
////   multi-hit word for each unit, then a multi-heal word for each heal row and player
////   (`entropy_needed`)
////   begin: a round for (k, phase), its deadline now + 1 s
////     for each unit in selection order, the spell having damage, states, a gated row or a stack:
////       Strike(Ci, key, from, offence, rolls, controls, gates, stack), via the map ─────────▶ gates checked
////                                                                                        (of_creature), then
////                                                                                        the hit rule
////     StartTimer(strike timer) to the earliest open deadline, when it is not set
////   ◀── Answered(key, Landed(.., gates_passed, stack) | Immune(.., gates_passed, stack) | Deflected(gates_passed) | Refused) ◀──┘
////   answered: the unit's place in the round is filled, with the effect ids its gates passed
////   the round closes: all answered, or the deadline passed, and every earlier round of k closed
////   a heal aimed at the primary target when it is a player in sight, or at the allies a friendly
////   area selected (caster's connection C, healed T); an ally selected only to start a child on
////   (a Proxy at the area) is answered at once as a hit, with nothing told:
////     C rolls each health row's critical from its word (`heal_tell`, `hit.heal_rolled`): critical when
////       the roll is below C's chance, the amount the severity times as much, before T's multipliers;
////       its multi-heal word adds an extra heal of the size's share of the amount
////     TellPlayerStrike(T, PlayerStrike(key, C, stay, outgoing, heals: amount, critical, extra)) ──▶ T applies
////       outgoing x incoming multipliers and the split to each row, then to its extra heal
////       (`player_life.heals_taken`), answers
////   ◀── PlayerAnswered(key, HealsLanded(splits, critical copied) | PlayerDead) ◀── T
////     (`cast_heal.applied` lists a critical row with combat result 1 in the go's 0x7f4, which T's
////     client reads too; a dead T answers PlayerDead and is listed nowhere; a late answer is dropped)
////   player_answered: the player's place in the round is filled, as a creature's is
////     the timer's effects (cancel, start) first, since the go may begin a round of its own
////     Went(asked, in_area, struck, gates_passed, node_left_out, stack_lodged) ─▶ the connection
////       calls cast.went(k, phase, in_area, struck, gates_passed, node_left_out, stack_lodged)
////     Released(unit, news) for the health news held for the round's units
////   forget(unit): the client's 0x355 for a unit drops the news held for it
//// cast rule tick timer ─▶ Effect TickStrike(TickAsked k, row, unit, tick)
////   the connection draws 16 bytes of its seed for the unit, its multi-hit word last
////   begin_tick: a round of one unit for (k, row, tick), its deadline now + 1 s
////       Strike(Ci, key AtTick, from, offence, rolls), via the map ─────────────────────▶ hit rule
////   ◀──────────────────────────── Answered(key, Landed | Deflected | Refused) ◀─────────┘
////   the round closes as a go's does
////     Ticked(asked, struck) ─▶ the connection calls cast.ticked(asked, struck)
//// a tick of a periodic heal on a player in sight (8 bytes drawn: the row's critical roll, then
//// its multi-heal roll; a shield heal the second alone):
////   begin_tick: TellPlayerStrike(T, PlayerStrike(key AtTick, from, stay, outgoing, the row's heal,
////     critical and extra))
////   ◀── PlayerAnswered(key, HealsLanded | PlayerDead) ◀── T; the round closes as above
////     Released(unit, news) for the health news held for the unit
//// cast rule tick timer ─▶ Effect FindProxyTickUnits(ProxyTickAsked k, row, phase, start pose)
////   select_proxy_tick(asked, attacker, picture, areas) ─▶ the unit ids inside the area now
////   the connection answers in the same input: cast.proxy_tick_units_found(asked, units)
////   (no round, no creature asked, no timer: the cast rule starts a child cast on each unit)
//// the duel opponent, when the go strikes it (`Selection.foe`):
////     TellFoeStrike(T, Strike(key, from, offence, rolls)), via the map (only in a started duel) ─▶ T
////   ◀── FoeAnswer(key, Landed | Deflected | Refused) ◀── T; its place is filled as a creature's
//// ```
////
//// - **Selection** reads the picture of the units the client shows
////   (genesis_prime/unit/sight/shown) and the spell's area (genesis_prime/shared/spell/spell_area): the
////   phase's centre is the caster's place and facing, or, for a child cast on a struck
////   unit (Crush's 42297), that unit's shown place, and for a child cast on an ally
////   (Warden's 36660) the ally's place with no facing (`shown.strike_centre_of`); the primary target is added for an
////   effect aimed at it, and a unit is struck once for a go. A phase that selects no
////   unit has an empty round, which waits behind the cast's earlier rounds like any.
////   A cast that spent points above its base cost (`GoAsked.spent`) strikes with the
////   damage effects its points choose and selects the units those effects aim at
////   (genesis_prime/shared/spell/spend).
//// - **The duel opponent** (`Attacker.duel_opponent`) is one more hostile of a go: an area
////   that does not find allies ranks it with the creatures under the area row's own limit when
////   its valid targets take players (`spell_area.finds_players`), at the picture's last place
////   of it (a server choice, as for an area heal), and a row aimed at the primary target names
////   it (`Selection.foe`). It is told the damage rows alone, as `TellFoeStrike` to its
////   connection, on rolls after the units' own, and its answer fills its place
////   (`foe_answered`). No heal, state, periodic row, stack or gate is told to it, and an area
////   found again at a tick or for a field does not take it.
//// - **The units of a periodic Proxy aimed at the area** are found at each tick, over the
////   picture as it is then, by the same area selection as a go's (`area_selection`): the hit
////   shape and the area row around the pose the cast started at, or the pose the target
////   stood in at the go for an area fixed at its target (`ProxyTickAsked`); an area that
////   follows the caster or its target reads the pose now. The order of a Random row is a
////   server choice seeded by the cast and the tick (`proxy_tick_seed`). A spell with no area
////   row, no hit row naming the phase, or a primary target the picture lost finds nobody.
//// - **Crowd-control states** of the phase (`Selection.controls`) are told to each unit
////   their aim names, with the damage or alone: a phase with a stun and no damage still
////   tells its units and waits for their answers. Each state gets an instance id from
////   the caster's own count of the states it told (genesis_prime/shared/spell/crowd_control
////   `instance_id`), and the creature that takes the state answers with it, so the
////   go lists only the states that landed (genesis_prime/unit/creature/creature_control).
//// - **Gated rows** (`Selection.gates`, from `spell_plan.struck_gates_in_phase`): a row of
////   the phase aimed at struck units whose target apply prerequisite reads the struck
////   creature's own state is told to each unit its aim names as a `strike_tell.Gate`, with
////   the damage and states or alone, and the creature checks it against its own state
////   (genesis_prime/unit/creature/creature). A unit's place holds the effect ids it passed,
////   and `Went.gates_passed` lists them by unit, so `cast.went` applies a gated row on a unit
////   only when that unit's entry lists it: this holds for a row aimed at the primary target
////   too, which `cast.went` reaches whatever the round's outcome. A unit that deflected
////   still lists what it passed; a unit that refused, never answered by the deadline or
////   answered after the round closed has no entry and passes no gate. A round has no new
////   process, call or timer: its one deadline covers the check. Failure rows:
////   - a creature killed before the strike arrives, as one that died between the picture and
////     the strike, answers `Refused(Dead)` and reads no gate, so none of its gated rows apply;
////   - a creature restarted or stalled before it answers is dropped from the go at the
////     deadline, so none of its gated rows apply;
////   - two strikes of one cast at once are answered in turn, each checked against the
////     creature as the earlier left it;
////   - an answer that comes after the deadline is dropped with its passed gates, and the unit
////     is left out of the go as for any late answer;
////   - a gated go row aimed at the primary target applies when the creature deflected and
////     passed the gate, and does not when it refused or timed out;
////   - a gate that reads something the subject does not hold fails (`prerequisite.NotRead`).
//// - **A heal aimed at the primary target when it is a player in sight, or at the area of a
////   spell whose area finds the caster's allies** (`Selection.players`, `Selection.heals`;
////   `Spell4Effects.effectType.10` and `.118`, targetFlags bit 2 or 4, no tickTime, with a
////   delay or without) is gated once for each player its aim names, here, with the strike's own gate
////   and roll bytes taken after the states', then told in one `TellPlayerStrike` to each
////   player's connection with the rows that passed, in the plan's order, each with the amount
////   the caster's formula gives (`damage.amount_on_caster`), its delay and the caster's
////   HealingMultiplierOutgoing. A periodic heal at such an area is told at its ticks, and
////   the go selects the allies it ticks on. The healed player's connection applies them
////   (genesis_prime/unit/life/landing) and answers, and the player's place fills with
////   what it applied, listed in the go with the description of each heal (`cast_heal.healed_on`).
////   When the spell's area counts its caster (`spell_area.counts_caster`), the caster is one
////   more candidate of the area, ranked by the health its vitals miss: at
////   distance 0 with no shape test when the area is centred on it (`area.select_ordered_with_caster`),
////   and tested with the area's own shape from where it stands when the area is centred on
////   an ally a child cast was started on (`area.Centre.on_the_caster`); it is told nothing, its
////   place is answered at once with the rows that passed its gates (`cast_state.HitCaster`),
////   and the go applies them itself. A row a gate fails or
////   cannot tell is left out with a debug line; a player no row reaches has no place and no
////   tell. A target gate on such a row is read from what the caster holds of the player
////   (`gaps`).
//// - **One round for each go and for each tick.** The key of a strike is (cast,
////   occasion, unit): the occasion is the go's phase or the tick's row and number
////   (genesis_prime/shared/combat/strike_tell `Occasion`). A go's round holds a place for each
////   selected unit, filled in the order of the selection whatever order the answers
////   arrive in; the go lists them in that order. A tick's round holds its one unit.
//// - **A periodic damage row** (genesis_prime/shared/spell/spell_area `TickingDamage`) is told
////   with the go to the units its aim names, as a crowd-control state is, and a unit it
////   reaches is struck even when the phase has no other damage: a deflected unit gets
////   no ticks, so the go needs its answer. The hit that lands carries the rows
////   (`cast.Hit.ticking`), and the cast rule arms their ticks.
//// - **A stack** (`Selection.stacks`, `strike_tell.StackTell`): a unit a node-giving lasting row
////   of a stack group reaches is told the node's stack with the strike, or alone when no blow,
////   state or gate reaches it (a strike that is only lodged; it reads no rolls), and the
////   creature's ledger answers `Lodged` or `Declined(148 | 149)` with the outcome. A tick's
////   strike carries none. The place of a declined unit stays in the go with its blows and no node
////   (`Place.Answered.node_left_out`, `Went.node_left_out`), and the cast rule shows the result as a
////   0x7fc after the 0x7fd; the creature is left out whole when no effect info is left of it.
////   Failure rows:
////   - a creature that refuses a strike carrying only a stack leaves its place answered as a unit
////     no strike is told to is today, and lodges nothing;
////   - a creature that does not answer a strike that carried a stack is left out at the deadline
////     (`LeftOut.lodging_life`) and listed in `Went.stack_lodged` with the creatures that answered
////     `Lodged`; this rule decides nothing about the entry: the cast rule tells the creature
////     `CastViewEnds` for each listed creature its go holds no node of the cast on (`cast.went`), and
////     tells nothing where an earlier go's node stands;
////   - a push off of the creature (`pushed_off`) that comes while the round is open is filed here
////     first: the node is never made, nothing is shown for it, and the push goes on to the cast rule
////     whole for an earlier go's node;
////   - a push off that finds no open round, or a place of another life, changes nothing here.
//// - **A selected creature that refuses** (it died after the picture was taken) or
////   never answers is left out of the go, and the count is not refilled from the
////   candidates that were not selected.
//// - **Rounds of one cast close in the order they began**, gos and ticks alike. A round
////   waits for every earlier round of its cast, empty ones included, so a later phase is
////   never written first (Stagger's gos), nor a tick before the go that armed it.
//// - **The deadline** is 1 second for each round. One strike timer for the connection
////   is set to the earliest open deadline and set again only after it fired or the round
////   it waited for closed: the shell refuses to start a timer that is running.
//// - **An answer for a round that is closed**, or for a place already filled, is dropped,
////   a healed player's answer too (`player_answered`), and a creature's 0x937 shows its
////   health with no number: the client never saw the hit. An answer taken before the round's
////   timer is processed is listed, whatever the clock says.
//// - **The caster's 0x801 while a round is open** ends the cast; the round closes as
////   always and `cast.went` finds no live cast, so nothing is written and the hits stand.
//// - **The caster's offence** is its blows (each effect's value by the client's formula,
////   rounded), and its critical hit chance, severity and strikethrough from the rating
////   formulas at its level (1231, 1232, 1230), each on the base of a player and on the
////   rating the attacker's properties hold now: the worn gear's sum and the live
////   modifiers' change (`unit_properties.value` of 34, 47 and 32, as the client's getters
////   `0x140463700`, `0x140463e80` and `0x140462ef0` read them). A Novice wears nothing
////   that gives one, so its rating is 0 (`player.level1_gear_properties`).
//// - **The caster's rolls** come from its seeded random, 12 bytes and a multi-hit word for
////   each selected unit, so a recording replays them and the creature keeps no random
////   state.
//// - **The health news of a unit of an open round**, a creature's or the duel opponent's, is
////   held until that round's go is written, so the caster's client shows the number before
////   the death or the health bar it caused, whichever of the news and the answer comes
////   first. A news held for a unit the client then stops showing (its 0x355) is dropped,
////   since the unit may stand again under the same id (`forget`). Another watcher's
////   connection is told the news and the cast's 0x7f4 by two senders, which no order
////   holds; the live sitting checks it.

import genesis_prime/data/gap
import genesis_prime/data/table/id.{type Spell4EffectsId, type Spell4Id}
import genesis_prime/data/world/start_place
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/random
import genesis_prime/platform/step/step.{
  type LogLevel, type Now, type TimerId, TimerId,
}
import genesis_prime/shared/combat/area.{type Pose}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/rating.{type Formulas}
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type NodeLeftOut, type PlayerAnswered, type Pushed, type Tell,
}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/spell_area.{type Areas}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/shared/unit/unit_properties.{type Properties}
import genesis_prime/unit/cast/gate as cast_gate
import genesis_prime/unit/cast/state.{
  type FieldAsked, type GoAsked, type ProxyTickAsked, type Struck,
  type TickAsked,
} as cast_state
import genesis_prime/unit/life/heal_split
import genesis_prime/unit/sight/player_address.{
  type PlayerAddress, PlayerAddress,
}
import genesis_prime/unit/sight/player_state
import genesis_prime/unit/sight/shown.{type Picture}
import gleam/bit_array
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The one strike timer of a connection: the connection's own timers are below the
/// cast rule's, which start at 1000 (genesis_prime/unit/cast/state `first_timer`).
pub const strike_timer = TimerId(3)

/// The seed bytes a strike takes for each selected unit: 4 for each of the three
/// rolls (genesis_prime/shared/combat/hit `rolls_of`).
const bytes_per_unit = hit.roll_bytes

/// The seed bytes a tick's or a bot's one blow takes: the 12 of one unit's rolls and its
/// 4-byte multi-hit word.
const one_blow_bytes = 16

/// The caster as a selection and a strike take it: who it is, where it stands and
/// faces, its place with the move sequence number, its unit address, which its heals
/// (genesis_prime/shared/combat/strike_tell `PlayerStrike`) and its
/// strikes on a creature name as their sender (`PlayerStriker`), its hit radius and
/// player faction, what its damage formulas read (`stats`), its health and shield when
/// the go or the tick is asked (`vitals`), its properties, whose BaseCritChance,
/// CriticalHitSeverityMultiplier and BaseAvoidReduceChance values, a modifier's
/// included, are the bases of its hit chances (`offence_of`), and the players in its
/// sight by unit id (genesis_prime/unit/sight/player_address), which a heal is told to.
pub type Attacker {
  Attacker(
    unit_id: Int,
    address: UnitAddress,
    pose: Pose,
    place: start_place.Place,
    move_seq: Int,
    hit_radius: Float,
    faction: PlayerFaction,
    stats: damage.Attacker,
    vitals: damage.Vitals,
    properties: Properties,
    players_in_sight: Dict(Int, PlayerAddress),
    /// Whether the unit is in the TargetGroup row of the id given (`shown.in_group` over the
    /// picture the strike selects from).
    in_group: fn(Int, Int) -> Bool,
    /// The group the unit is in, 0 for none.
    group_id: Int,
    /// The unit id of the caster's duel opponent from the start to the end of the duel.
    duel_opponent: Option(Int),
  )
}

/// A unit a go selected: its id and the life its address needs.
pub type Aimed {
  Aimed(unit_id: Int, life: Int)
}

/// What a go strikes: the units, in the area row's order (Closest, Furthest or Random by the
/// cast id) with the primary target after the area's, which of them the area selected, the
/// damage each is struck with, the periodic damage rows each is reached by and the
/// crowd-control states each is told,
/// both by the aim of their row, and the gates of its rows that the struck creature
/// checks (`gates`: damage, state and go rows alike, each told to the units its aim
/// names). A spell with no damage effect, no state and no gate in the phase selects units
/// and tells none of them. The players the heal rows are told to (`players`) are the primary
/// target when it is a player in sight and a heal row told at the go aims at it, then the
/// allies a friendly area selected when a row aims at the area (`heals`, the phase's rows
/// when `players` is not empty, else none): a player is not among the units, since the
/// picture gives it no life a creature's strike is told for, and the allies are among
/// `area`.
/// `foe` is the caster's duel opponent when the go strikes it (`struck_foe`): it is told the
/// damage as a unit is, and nothing else of the phase.
pub type Selection {
  Selection(
    asked: GoAsked,
    units: List(Aimed),
    area: List(Int),
    blows: List(spell_area.DamageEffect),
    ticking: List(spell_area.TickingDamage),
    controls: List(spell_plan.CrowdControl),
    gates: List(spell_plan.StruckGate),
    players: List(PlayerAddress),
    heals: List(spell_area.GoHeal),
    /// The stack of the node the cast gives each creature of `units` that a node-giving lasting
    /// row of the phase reaches and that belongs to a stack group, by unit id (`strike_tell.StackTell`):
    /// the cast, its stack and its start, whether it outlives its caster and when the node ends,
    /// the end from the function the node itself is made with (`lasting.row_life`, through
    /// `unit_casts`), so the ledger's end time is not a second copy of the node's life. A unit with
    /// no entry is told no stack. A tick's strike (`begin_tick`) carries none.
    stacks: List(#(Int, strike_tell.StackTell)),
    /// Whether the phase acts on each ally the area selected, by a child cast started on each
    /// (a Proxy aimed at the area) or a property change of each (a modifier aimed at the area),
    /// so each ally the area selected is a hit of the go whatever rows reach it.
    acts_on_each_unit: Bool,
    /// Whether the area search of the go left its primary target out
    /// (`spell_area.PhaseStrike.leaves_out_primary`), so a blow reaches only the units its
    /// aim names: the others are selected for a Proxy that bounces to them.
    leaves_out_primary: Bool,
    foe: Option(PlayerAddress),
  )
}

/// What a round strikes for: a go of the cast, or one tick of a periodic row on one
/// unit.
pub type Asked {
  ForGo(asked: GoAsked)
  ForTick(asked: TickAsked)
  /// `area_effects` are the area rows of the blow's spell (`spell_plan.area_effects`), for
  /// its go.
  ForBot(asked: BotAsked, area_effects: Set(Int))
}

/// The one blow of a bot's cast: the cast, the bot that made it, where it stood and the
/// creature it strikes.
pub type BotAsked {
  BotAsked(
    cast_id: Int,
    bot_unit_id: Int,
    place: start_place.Place,
    unit_id: Int,
    life: Int,
  )
}

/// What the rule asks the connection to do, in order.
pub type Effect {
  /// Tell the creature the strike, through the caster's map (genesis_prime/map/map
  /// `TellCreature`): the connection names the creature by the unit and life here.
  TellStrike(unit_id: Int, life: Int, tell: Tell)
  /// Tell the heal rows to the player's unit its notice named
  /// (genesis_prime/shared/combat/strike_tell `PlayerStrike`); the answer comes back to this
  /// connection (`player_answered`).
  TellPlayerStrike(address: PlayerAddress, strike: strike_tell.PlayerStrike)
  /// Tell the duel opponent's unit a blow; the answer comes back to this connection
  /// (`foe_answered`).
  TellFoeStrike(address: PlayerAddress, tell: Tell)
  StartTimer(timer: TimerId, after_ms: Int)
  CancelTimer(timer: TimerId)
  /// A round closed: the connection answers the cast rule with `cast.went`.
  /// `gates_passed` is, by unit id, the effect ids of the gates a struck unit passed
  /// (`strike_tell.Landed`, `Immune` and `Deflected` carry them), for the units that passed
  /// any: the go applies a gated row on a unit only when its entry lists the row, and a unit
  /// that refused, never answered or passed none has no entry. `in_area` is the units the
  /// go's area selected (`Selection.area`), which the go marks.
  ///
  /// `node_left_out` is, by unit id, why a creature's node of the go is not made, for the units
  /// listed in `struck` whose node the creature's ledger declined (`StackRefused`) or a push off
  /// took while the round was open (`PushedBeforeClose`): the go lists such a unit with its blows
  /// and the states it took, makes no node there (a unit left with no effect info is left out
  /// whole), and shows each `StackRefused` result as a 0x7fc after the 0x7fd. A `Declined` cast
  /// applied no state, and a push off ended the states the creature had applied.
  ///
  /// `stack_lodged` is, as unit id and life, each creature that was told a stack and whose ledger
  /// may hold the cast's entry: one that answered `Lodged`, and one that did not answer by the
  /// deadline (its late lodging may have made one). A creature that declined, whose push off took
  /// the entry, that refused or deflected, or whose node-row gate failed holds none and is not
  /// listed. The cast rule decides from it whether a node of the cast exists on each unit
  /// (`cast.went`); this rule decides nothing about the entry.
  Went(
    asked: GoAsked,
    in_area: List(Int),
    struck: List(Struck),
    gates_passed: Dict(Int, List(Int)),
    node_left_out: Dict(Int, NodeLeftOut),
    stack_lodged: List(#(Int, Int)),
  )
  /// A tick's round closed: the connection answers the cast rule with `cast.ticked`.
  /// `None` when the unit refused or never answered.
  Ticked(asked: TickAsked, struck: Option(Struck))
  /// A bot's round closed: the connection writes the go of its cast and the cast's end.
  /// `None` when the creature refused or never answered.
  BotWent(asked: BotAsked, area_effects: Set(Int), struck: Option(Struck))
  /// A news of a unit of a round that closed, held until now: the connection takes it
  /// as it would have when it came.
  Released(unit_id: Int, news: News)
  Log(level: LogLevel, text: String)
}

/// The rounds of a player's strikes that are open, in the order they began, the
/// monotonic time the strike timer is set to, the health news held for units of
/// open rounds, and how many crowd-control states the player has told, which the
/// instance ids are made from (genesis_prime/shared/spell/crowd_control `instance_id`).
pub opaque type State {
  State(
    rounds: List(Round),
    armed_for_ms: Option(Int),
    held: List(#(Int, News)),
    controls_told: Int,
  )
}

/// One open round: the go or the tick it strikes for, the units a go's area selected (none
/// for a tick or a bot's blow), a place for each selected unit in the order of the selection
/// and the time its deadline passes.
pub type Round {
  Round(asked: Asked, in_area: List(Int), places: List(Place), deadline_ms: Int)
}

/// A selected unit's place in a round.
pub type Place {
  /// The unit has not answered the strike it was told.
  Waiting(unit_id: Int, awaits: Awaited)
  /// The creature answered, or the unit needed no strike: the strike's outcome as a hit,
  /// the effect ids of the gates the creature passed (`[]` when none), why its node is not
  /// made (`None` when it is): the creature's ledger declined the cast (`Landed` or `Immune`
  /// with `stack: Some(Declined(result))`), or a push off came while the round was open
  /// (`pushed_off`), and whether the creature's ledger holds the cast's entry (`lodged`: it
  /// answered `Lodged` and no push off took the entry).
  Answered(
    struck: Struck,
    gates_passed: List(Int),
    node_left_out: Option(NodeLeftOut),
    lodged: Bool,
  )
  /// The creature refused, or the deadline passed: the unit is left out of the go.
  /// `lodging_life` is the life of a creature that was told a stack and did not answer, whose late
  /// lodging may have made an entry (`Went.stack_lodged`); `None` for any other unit.
  LeftOut(unit_id: Int, lodging_life: Option(Int))
}

/// Whether a strike told a creature a stack (`strike_tell.StackTell`), and with what.
pub type Told {
  /// No stack: the strike is as it was before ledgers.
  NoStack
  /// The stack rides a strike with blows, states or gates. At the deadline the creature is
  /// left out with its life in `LeftOut.lodging_life`.
  StackWithStrike
  /// A strike that carries only a stack (`StackTell`): the creature lodges it and answers
  /// `Landed` with no description. A creature that refuses it (`Refused`) leaves the unit
  /// answered as a unit no strike is told to is, and one that never answers is left out with its
  /// life in `LeftOut.lodging_life`.
  StackAlone
}

/// What a waiting place waits for: the answer of a creature or of a player.
pub type Awaited {
  /// A creature in its life `life`; a hit that lands carries the periodic rows that reach it
  /// (`ticking`). `stack` says whether the strike told it a stack.
  AwaitedCreature(
    life: Int,
    ticking: List(spell_area.TickingDamage),
    stack: Told,
  )
  /// A player a heal was told to, which has no life and no rows here.
  AwaitedPlayer
}

/// A player that has struck nothing.
pub fn new() -> State {
  State(rounds: [], armed_for_ms: None, held: [], controls_told: 0)
}

/// Whether the timer is the strike timer.
pub fn owns(timer timer: TimerId) -> Bool {
  timer == strike_timer
}

/// The units a go strikes: the spell's phase from the areas, the candidates from the
/// picture, the centre by the primary target. A spell or a phase with no area strikes
/// nobody, and so does a child cast on a unit the client no longer shows.
pub fn select(
  asked asked: GoAsked,
  attacker attacker: Attacker,
  picture picture: Picture,
  areas areas: Areas,
  now_ms now_ms: Int,
) -> Selection {
  let empty =
    Selection(
      asked:,
      units: [],
      area: [],
      blows: [],
      ticking: [],
      controls: [],
      gates: [],
      players: [],
      heals: [],
      stacks: [],
      acts_on_each_unit: False,
      leaves_out_primary: False,
      foe: None,
    )
  case
    spell_area.of_spell(areas:, spell4_id: asked.spell4_id)
    |> result.try(fn(area) {
      spell_area.phase(spell: area, phase: asked.phase, spent: asked.spent)
      |> result.map(fn(phase) { #(area, phase) })
    })
  {
    Error(Nil) -> empty
    Ok(#(spell_area_found, phase)) -> {
      let centre =
        centre_of_cast(
          anchor: spell_area_found.anchor,
          attacker:,
          picture:,
          primary_target: asked.primary_target,
          started_at: asked.started_at,
          primary_pose: None,
          now_ms:,
        )
      let from_area = case phase.selects_area, spell_area_found.row, centre {
        True, Some(row), Ok(centre) ->
          area_selection(
            attacker:,
            picture:,
            area: spell_area_found,
            phase: asked.phase,
            row:,
            centre:,
            seed: asked.cast_id,
            caster_candidate: caster_candidate_of(
              attacker:,
              area: spell_area_found,
            ),
            left_out: case phase.leaves_out_primary {
              True -> Some(asked.primary_target)
              False -> None
            },
            foe_candidate: foe_candidate_of(attacker:, picture:),
            now_ms:,
          )
        _, _, _ -> []
      }
      let with_primary = case
        phase.strikes_primary_target
        && asked.primary_target != attacker.unit_id
        && !list.contains(from_area, asked.primary_target)
      {
        True -> list.append(from_area, [asked.primary_target])
        False -> from_area
      }
      let players =
        players_of_the_phase(
          attacker:,
          picture:,
          asked:,
          heals: phase.heals,
          acts_on_each_unit: phase.acts_on_each_unit,
          allies: case spell_area_found.finds_allies {
            True -> from_area
            False -> []
          },
        )
      let units =
        list.filter_map(with_primary, fn(unit_id) {
          shown.life_of(picture:, unit_id:)
          |> result.map(fn(life) { Aimed(unit_id:, life:) })
        })
      Selection(
        asked:,
        units:,
        area: from_area,
        blows: phase.damage,
        ticking: phase.ticking,
        controls: phase.controls,
        gates: phase.gates,
        players:,
        heals: case players {
          [] -> []
          [_, ..] -> phase.heals
        },
        stacks: stacks_of(
          spell: spell_area_found.spell,
          nodes: phase.nodes,
          units: list.map(units, fn(aimed) { aimed.unit_id }),
          from_area:,
          asked:,
          now_ms:,
        ),
        acts_on_each_unit: phase.acts_on_each_unit,
        leaves_out_primary: phase.leaves_out_primary,
        foe: struck_foe(
          attacker:,
          asked:,
          strikes_primary_target: phase.strikes_primary_target,
          from_area:,
        ),
      )
    }
  }
}

/// The caster's duel opponent as a candidate of an area that strikes: at the place the
/// picture holds it, its last position command's, while it is alive there and in the
/// caster's sight.
fn foe_candidate_of(
  attacker attacker: Attacker,
  picture picture: Picture,
) -> Option(area.Candidate) {
  use unit_id <- option.then(attacker.duel_opponent)
  case
    dict.has_key(attacker.players_in_sight, unit_id),
    dict.get(picture, unit_id)
  {
    True,
      Ok(shown.ShownPlayer(
        state: player_state.PlayerState(alive: True, place: Some(place), ..) as state,
      ))
    ->
      Some(area.Candidate(
        unit_id:,
        at: area.point_of(place),
        hit_radius: state.hit_radius,
        health: 0,
        missing_health: 0,
      ))
    _, _ -> None
  }
}

/// The duel opponent the go strikes: the one its area selected, or its primary target where a
/// row of the phase aims there.
fn struck_foe(
  attacker attacker: Attacker,
  asked asked: GoAsked,
  strikes_primary_target strikes_primary_target: Bool,
  from_area from_area: List(Int),
) -> Option(PlayerAddress) {
  use unit_id <- option.then(attacker.duel_opponent)
  use <- bool.guard(
    when: !list.contains(from_area, unit_id)
      && !{ strikes_primary_target && asked.primary_target == unit_id },
    return: None,
  )
  dict.get(attacker.players_in_sight, unit_id) |> option.from_result
}

/// The stack each selected unit is told: the go's cast, with the end of the longest-lived
/// node row that reaches the unit (a row aimed at the area reaches the units the area
/// selected, one aimed at the primary target reaches it). A cast counts from the go's
/// time: the go does not carry the cast's start, so `started_ms` is a guess that orders
/// two casts of one go's time as the ledger orders any two. A row gated on the caster is
/// counted whatever the caster holds, a guess the Stacking gap of the plan lists. A unit no
/// node reaches, or whose rows have no life, is told nothing.
fn stacks_of(
  spell spell: spell_plan.Spell,
  nodes nodes: List(spell_area.StackNode),
  units units: List(Int),
  from_area from_area: List(Int),
  asked asked: GoAsked,
  now_ms now_ms: Int,
) -> List(#(Int, strike_tell.StackTell)) {
  let aura_ends_ms = spell_plan.aura_ends_ms(spell:, started_ms: now_ms)
  list.filter_map(units, fn(unit_id) {
    let reaching =
      list.filter(nodes, fn(node) {
        {
          spell_plan.reaches_area(aim: node.aim)
          && list.contains(from_area, unit_id)
        }
        || {
          spell_plan.reaches_primary_target(aim: node.aim)
          && unit_id == asked.primary_target
        }
      })
    let ended =
      list.filter_map(reaching, fn(node) {
        case
          lasting.row_life(
            row: node.row,
            longer_of_delay_and_duration: spell.longer_of_delay_and_duration,
            aura_ends_ms:,
            go_ms: now_ms,
          )
        {
          lasting.NoLife -> Error(Nil)
          lasting.EndsAt(ms:) -> Ok(#(node.effect_id, unit_casts.EndsAt(ms:)))
          lasting.UntilRemoved -> Ok(#(node.effect_id, unit_casts.UntilRemoved))
        }
      })
    let latest = fn(
      held: #(Int, unit_casts.EffectEnd),
      next: #(Int, unit_casts.EffectEnd),
    ) {
      case held.1, next.1 {
        unit_casts.UntilRemoved, _ -> held
        _, unit_casts.UntilRemoved -> next
        unit_casts.EndsAt(ms: held_ms), unit_casts.EndsAt(ms: next_ms) ->
          case next_ms > held_ms {
            True -> next
            False -> held
          }
      }
    }
    case ended {
      [] -> Error(Nil)
      [first, ..rest] -> {
        let #(effect_id, ends) = list.fold(rest, first, latest)
        Ok(#(
          unit_id,
          strike_tell.StackTell(
            cast: lasting.StackedCast(
              cast_id: asked.cast_id,
              spell4_id: asked.spell4_id,
              stack: spell.stack,
              started_ms: now_ms,
            ),
            outlives_caster: spell.outlives_caster,
            ends:,
            effect_id:,
            groups: spell.groups,
          ),
        ))
      }
    }
  })
}

/// The players a go tells its heal rows to or starts a child on, with the player the cast
/// names first: the primary target when it is a player in sight and a row aims at it, and the
/// allies the area selected (`allies`, in selection order) when a row aims at the area or the
/// phase acts on each ally of the area (`acts_on_each_unit`), each once. A player the
/// caster has no address for is left out; none when the phase has neither. A primary target
/// the cast may put no row on (`player_state.takes_no_row`) is told no heal; the area's allies
/// are Friendly already (`shown.ally_candidates`).
fn players_of_the_phase(
  attacker attacker: Attacker,
  picture picture: Picture,
  asked asked: GoAsked,
  heals heals: List(spell_area.GoHeal),
  acts_on_each_unit acts_on_each_unit: Bool,
  allies allies: List(Int),
) -> List(PlayerAddress) {
  let primary = case
    list.any(heals, fn(heal) {
      spell_plan.reaches_primary_target(aim: heal.aim)
    }),
    dict.get(attacker.players_in_sight, asked.primary_target),
    player_state.takes_no_row(
      unit_id: asked.primary_target,
      player: shown.player_of(picture:, unit_id: asked.primary_target),
      group_id: attacker.group_id,
      duel_opponent: attacker.duel_opponent,
    )
  {
    True, Ok(address), False -> [address]
    True, Ok(_), True | True, Error(Nil), _ | False, _, _ -> []
  }
  let in_the_area = case
    acts_on_each_unit
    || list.any(heals, fn(heal) { spell_plan.reaches_area(aim: heal.aim) })
  {
    True ->
      list.filter_map(allies, fn(unit_id) {
        case unit_id == attacker.unit_id {
          True -> Ok(PlayerAddress(address: attacker.address, unit_id:))
          False -> dict.get(attacker.players_in_sight, unit_id)
        }
      })
    False -> []
  }
  case primary {
    [] -> in_the_area
    [_, ..] ->
      list.append(
        primary,
        list.filter(in_the_area, fn(address) {
          address.unit_id != asked.primary_target
        }),
      )
  }
}

/// Where a cast's area is centred (`area.centre_of`): on the pose the cast started at, the
/// caster now, or the primary target, which is the caster or another unit the picture shows,
/// at the place and facing the picture gives it (`shown.strike_centre_of`: a player's place
/// has no facing). An area fixed at its target stays at `primary_pose`, the pose, facing
/// included, the target stood in when the cast went, when there is one. A primary target the
/// picture does not show gives no centre. The area is centred on the caster for an anchor on
/// the caster and for a primary target that is the caster (`area.Centre.on_the_caster`).
fn centre_of_cast(
  anchor anchor: area.Anchor,
  attacker attacker: Attacker,
  picture picture: Picture,
  primary_target primary_target: Int,
  started_at started_at: Pose,
  primary_pose primary_pose: Option(Pose),
  now_ms now_ms: Int,
) -> Result(area.Centre, Nil) {
  use primary <- result.map(case primary_target == attacker.unit_id {
    True -> Ok(area.TheCaster)
    False ->
      shown.strike_centre_of(
        picture:,
        unit_id: primary_target,
        now_ms:,
        viewer: shown.Viewer(unit_id: attacker.unit_id, place: attacker.place),
      )
      |> result.map(fn(pose) { area.AnotherUnit(pose:) })
  })
  area.centre_of(
    anchor:,
    caster: attacker.pose,
    started_at:,
    primary:,
    stood_at: primary_pose,
  )
}

/// The units inside the area of a periodic Proxy's tick as the picture shows them now, in
/// the area row's order, as many as the row holds (`around_a_held_cast`). Nobody for a spell
/// with no area row, a phase no hit row names or a primary target the picture lost. It strikes
/// no blow and rolls nothing.
pub fn select_proxy_tick(
  asked asked: ProxyTickAsked,
  attacker attacker: Attacker,
  picture picture: Picture,
  areas areas: Areas,
  now_ms now_ms: Int,
) -> List(Int) {
  around_a_held_cast(
    spell4_id: asked.spell4_id,
    phase: asked.phase,
    primary_target: asked.primary_target,
    started_at: asked.started_at,
    primary_pose: asked.primary_pose,
    seed: proxy_tick_seed(asked:),
    attacker:,
    picture:,
    areas:,
    now_ms:,
  )
  |> result.map(fn(found) { list.take(found.0, found.1) })
  |> result.unwrap([])
}

/// Every unit inside the area of a field's look, in the area row's order, and how many places
/// the area row holds (`around_a_held_cast`): the field gives each free place to the next of
/// them (`cast.field_looked`). Nobody for a spell that finds no ally or names no area row, or a
/// primary target the picture lost.
pub fn select_field(
  asked asked: FieldAsked,
  attacker attacker: Attacker,
  picture picture: Picture,
  areas areas: Areas,
  now_ms now_ms: Int,
) -> #(List(Int), Int) {
  let finds_allies =
    spell_area.of_spell(areas:, spell4_id: asked.spell4_id)
    |> result.map(fn(found) { found.finds_allies })
  use <- bool.guard(when: finds_allies != Ok(True), return: #([], 0))
  around_a_held_cast(
    spell4_id: asked.spell4_id,
    phase: asked.phase,
    primary_target: asked.primary_target,
    started_at: asked.started_at,
    primary_pose: asked.primary_pose,
    seed: asked.cast_id,
    attacker:,
    picture:,
    areas:,
    now_ms:,
  )
  |> result.unwrap(#([], 0))
}

/// The units inside the area of a cast that is held after its go, in the area row's order, and
/// how many the row takes: the spell's area around the pose the cast started at, or the pose
/// the target stood in at the go for an area fixed at its target, in the area of the go's phase.
fn around_a_held_cast(
  spell4_id spell4_id: Spell4Id,
  phase phase: Int,
  primary_target primary_target: Int,
  started_at started_at: Pose,
  primary_pose primary_pose: Option(Pose),
  seed seed: Int,
  attacker attacker: Attacker,
  picture picture: Picture,
  areas areas: Areas,
  now_ms now_ms: Int,
) -> Result(#(List(Int), Int), Nil) {
  use found <- result.try(spell_area.of_spell(areas:, spell4_id:))
  use row <- result.try(option.to_result(found.row, Nil))
  use centre <- result.map(centre_of_cast(
    anchor: found.anchor,
    attacker:,
    picture:,
    primary_target:,
    started_at:,
    primary_pose:,
    now_ms:,
  ))
  #(
    area_selection(
      attacker:,
      picture:,
      area: found,
      phase:,
      // Room for every unit the picture shows and the caster, so none is cut.
      row: area.Row(..row, target_count: dict.size(picture) + 1),
      centre:,
      seed:,
      caster_candidate: caster_candidate_of(attacker:, area: found),
      left_out: None,
      // An area found again while it is held, at a tick or for a field, does not take the
      // duel opponent: only damage that lands once reaches it.
      foe_candidate: None,
      now_ms:,
    ),
    row.target_count,
  )
}

/// The seed of a tick's random order: the cast and the tick mixed, not added, so one cast's
/// tick 2 and the next cast's tick 1 do not share it. A server choice: the client names the
/// Random order and ranks nothing.
fn proxy_tick_seed(asked asked: ProxyTickAsked) -> Int {
  asked.cast_id * 0x10000 + asked.tick
}

/// The units of the area at go `phase`, none for a go whose phase no hit row names
/// (`spell_area.inside`). An area that finds the caster's allies selects the players the
/// caster has an address for, which its valid targets allow (`spell_area.finds_players`, and
/// only the caster's group for a party-only spell, `of_the_party`); any
/// other area selects creatures, which they allow (`spell_area.strikes_creatures`).
fn area_selection(
  attacker attacker: Attacker,
  picture picture: Picture,
  area area: spell_area.SpellArea,
  phase phase: Int,
  row row: area.Row,
  centre centre: area.Centre,
  seed seed: Int,
  caster_candidate caster_candidate: Option(area.Candidate),
  left_out left_out: Option(Int),
  foe_candidate foe_candidate: Option(area.Candidate),
  now_ms now_ms: Int,
) -> List(Int) {
  let valid_targets = area.spell.targeting.valid_targets
  let candidates = case area.finds_allies {
    True ->
      case spell_area.finds_players(valid_targets:) {
        True ->
          list.filter(
            shown.ally_candidates(
              picture:,
              caster_unit_id: attacker.unit_id,
              group_id: attacker.group_id,
            ),
            fn(candidate) {
              dict.has_key(attacker.players_in_sight, candidate.unit_id)
              && of_the_party(
                attacker:,
                picture:,
                valid_targets:,
                unit_id: candidate.unit_id,
              )
            },
          )
        False -> []
      }
    False -> {
      let creatures = case spell_area.strikes_creatures(valid_targets:) {
        True ->
          shown.candidates(
            picture:,
            faction: attacker.faction,
            caster_unit_id: attacker.unit_id,
            now_ms:,
          )
        False -> []
      }
      // The duel opponent is one more hostile: an area finds it by its player bit.
      case foe_candidate {
        Some(foe) ->
          case
            spell_area.finds_players(valid_targets:)
            && of_the_party(
              attacker:,
              picture:,
              valid_targets:,
              unit_id: foe.unit_id,
            )
          {
            True -> list.append(creatures, [foe])
            False -> creatures
          }
        None -> creatures
      }
    }
  }
  // A spell whose Spell4Base names an AoE TargetGroup finds only that group's units (a guess,
  // marked on `spell_area.SpellArea.aoe_group`): the caster counts like any other candidate.
  let in_group = fn(candidate: area.Candidate) {
    case area.aoe_group {
      Some(group) -> attacker.in_group(group, candidate.unit_id)
      None -> True
    }
  }
  let candidates =
    list.filter(candidates, fn(candidate) {
      in_group(candidate) && Some(candidate.unit_id) != left_out
    })
  let caster_candidate =
    option.then(caster_candidate, fn(caster) {
      case in_group(caster) {
        True -> Some(caster)
        False -> None
      }
    })
  case spell_area.inside(spell: area, phase:), caster_candidate {
    None, _ -> []
    Some(inside), None ->
      area.select_ordered(
        candidates:,
        centre: centre.pose,
        row:,
        inside:,
        seed:,
      )
    Some(inside), Some(caster) ->
      case centre.on_the_caster {
        True ->
          area.select_ordered_with_caster(
            candidates:,
            caster:,
            centre: centre.pose,
            row:,
            inside:,
            seed:,
          )
        False ->
          area.select_ordered(
            candidates: [caster, ..candidates],
            centre: centre.pose,
            row:,
            inside:,
            seed:,
          )
      }
  }
}

/// Whether the valid targets allow the player `unit_id` of the picture by its group
/// (`player_state.allows_group`).
fn of_the_party(
  attacker attacker: Attacker,
  picture picture: Picture,
  valid_targets valid_targets: Int,
  unit_id unit_id: Int,
) -> Bool {
  case dict.get(picture, unit_id) {
    Ok(shown.ShownPlayer(state:)) ->
      player_state.allows_group(
        valid_targets:,
        group_id: attacker.group_id,
        state:,
      )
    Ok(shown.ShownCreature(..))
    | Ok(shown.ShownObject(..))
    | Ok(shown.ShownPet(..))
    | Error(Nil) -> False
  }
}

/// The caster as a candidate of the area, when the area counts it
/// (`spell_area.counts_caster`): it is chosen as the allies are, by the area's order, and takes
/// one of its places.
fn caster_candidate_of(
  attacker attacker: Attacker,
  area area: spell_area.SpellArea,
) -> Option(area.Candidate) {
  use <- bool.guard(when: !spell_area.counts_caster(area:), return: None)
  Some(area.Candidate(
    unit_id: attacker.unit_id,
    at: attacker.pose.at,
    hit_radius: attacker.hit_radius,
    health: attacker.vitals.health,
    missing_health: int.max(
      attacker.vitals.max_health - attacker.vitals.health,
      0,
    ),
  ))
}

/// The seed bytes the selection's strikes take: 12 for each unit, then 4 for each roll
/// the gates of its rows may take (`cast_gate.strike_rolls_needed`), counted for every selected
/// unit a row may reach, then 8 for each draw of a throw (`forced_move.draw_bytes`): one
/// for each state row that throws its creature (`CrowdControl.move`) and each selected
/// unit, whether or not the row reaches the unit (the number of units the aim names is
/// known only after the gates, so the bytes are a bound that does not depend on them), then
/// `heal_roll_bytes_needed` for the critical rolls of the heal rows told to players, then
/// `multi_roll_bytes_in` for the multi-hit words, then a multi-heal word for each heal row
/// and player told (`multi_heal_slots_of`), each added last, so the offsets of the draws
/// before it do not move. A
/// gate the creature checks (`Selection.gates`) takes no roll but still tells its unit a
/// strike, so a phase of such gates alone takes the 12 bytes and the word.
pub fn entropy_needed(
  selection selection: Selection,
  caster caster: Int,
) -> Int {
  let Selection(
    asked: _,
    units: _,
    area: _,
    blows:,
    ticking:,
    controls:,
    gates:,
    players: _,
    heals:,
    stacks: _,
    acts_on_each_unit: _,
    leaves_out_primary: _,
    foe: _,
  ) = selection
  case blows, ticking, controls, gates, heals {
    [], [], [], [], [] -> 0
    _, _, _, _, _ -> {
      multi_heal_slots_of(selection:, caster:).first_byte
      + multi_heal_roll_bytes_in(selection:, caster:)
    }
  }
}

/// Where the seed holds the multi-hit words: right after the critical rolls of the heal
/// rows told to players.
fn first_multi_byte(selection selection: Selection, caster caster: Int) -> Int {
  let slots = heal_slots_of(selection:, caster:)
  slots.first_byte + heal_roll_bytes_in(slots:)
}

/// The seed bytes of the multi-hit rolls of a go: one 4-byte word for each rolled unit, each
/// creature in `Selection.units` order and then the duel opponent. A selection that takes no
/// seed (`entropy_needed`) has none.
pub fn multi_roll_bytes_in(selection selection: Selection) -> Int {
  rolled_units(selection:) * prerequisite.roll_bytes
}

/// The seed bytes of the multi-heal rolls of a go: one 4-byte word for each heal row, a
/// shield heal's included, and each player told (`multi_heal_slots_of`).
pub fn multi_heal_roll_bytes_in(
  selection selection: Selection,
  caster caster: Int,
) -> Int {
  heal_roll_bytes_in(slots: multi_heal_slots_of(selection:, caster:))
}

/// The seed bytes of the critical rolls of the heal rows a go tells players: one 4-byte word
/// (`prerequisite.roll_bytes`) for each heal row that takes a roll (`takes_critical_roll`: not a
/// shield heal) and each selected player but the caster
/// (`HealSlots`), whether or not the row reaches the player (a bound, as the throws' is).
/// The caster takes none: the rows that reach it are its own heals, which the cast rule
/// rolls from its own draw (`cast_heal.heal_rolls_needed`) and the strike tells nothing.
/// A selected player is a player, never a unit of `Selection.units`, so no strike roll
/// exists for it. One word for each row, not one for the player, is the guess of the caster's
/// own heals.
pub fn heal_roll_bytes_needed(
  selection selection: Selection,
  caster caster: Int,
) -> Int {
  heal_roll_bytes_in(slots: heal_slots_of(selection:, caster:))
}

fn heal_roll_bytes_in(slots slots: HealSlots) -> Int {
  list.length(slots.rows) * list.length(slots.players) * prerequisite.roll_bytes
}

/// Where the seed holds the critical rolls of the heal rows told to players: the byte of
/// the first slot, right after the throws' draws (`ThrowSlots`), so the offsets of the
/// blows, gates and throws do not move; the heal rows in the plan's order; and the players
/// told, in `Selection.players` order, the caster left out. The word of a row and a player
/// is at `first_byte + (row_index * players + player_index) * 4`.
type HealSlots {
  HealSlots(first_byte: Int, rows: List(Spell4EffectsId), players: List(Int))
}

fn heal_slots_of(
  selection selection: Selection,
  caster caster: Int,
) -> HealSlots {
  let throws = throw_slots_of(selection:)
  HealSlots(
    first_byte: throws.first_byte
      + list.length(throws.rows)
      * throws.units
      * forced_move.draw_bytes,
    rows: list.filter_map(selection.heals, fn(row) {
      case takes_critical_roll(vital: row.vital) {
        True -> Ok(row.effect_id)
        False -> Error(Nil)
      }
    }),
    players: list.filter_map(selection.players, fn(address) {
      case address.unit_id == caster {
        True -> Error(Nil)
        False -> Ok(address.unit_id)
      }
    }),
  )
}

/// Where the seed holds the multi-heal words: after the multi-hit words, one for each heal
/// row, a shield heal's included, and each player told, placed as the critical words are.
fn multi_heal_slots_of(
  selection selection: Selection,
  caster caster: Int,
) -> HealSlots {
  HealSlots(
    first_byte: first_multi_byte(selection:, caster:)
      + multi_roll_bytes_in(selection:),
    rows: list.map(selection.heals, fn(row) { row.effect_id }),
    players: heal_slots_of(selection:, caster:).players,
  )
}

/// The draws of the heal row `effect_id` of the vital `vital` told to the player `unit_id` at
/// a go: its critical roll (`HealSlots`), none for a row that takes none
/// (`takes_critical_roll`), and its multi-heal roll (`multi_heal_slots_of`). The connection
/// draws `entropy_needed` bytes, so a seed without a slot, a row the go does not hold or a
/// player it does not tell is a fault of its caller and ends the strike's process, as for a
/// throw (`throw_of`).
fn heal_draw_of(
  selection selection: Selection,
  entropy entropy: BitArray,
  caster caster: Int,
  effect_id effect_id: Spell4EffectsId,
  vital vital: effect_kind.Vital,
  unit_id unit_id: Int,
) -> hit.HealDraw {
  let word_of = fn(slots: HealSlots) {
    let slot =
      position_in(slots.rows, effect_id)
      * list.length(slots.players)
      + position_in(slots.players, unit_id)
    word_roll(entropy:, at: slots.first_byte + slot * prerequisite.roll_bytes)
  }
  hit.HealDraw(
    critical: case takes_critical_roll(vital:) {
      True -> Some(word_of(heal_slots_of(selection:, caster:)))
      False -> None
    },
    multi: Some(word_of(multi_heal_slots_of(selection:, caster:))),
  )
}

/// Whether a heal row told to a player takes a critical roll: a health heal does, a shield
/// heal does not, so it is never critical and draws no critical word. A marked guess: the client's
/// heal path is not traced, and bezgelor's heal formula for a shield heal has no critical.
fn takes_critical_roll(vital vital: effect_kind.Vital) -> Bool {
  case vital {
    effect_kind.Health -> True
    effect_kind.Shield -> False
  }
}

/// The place of `wanted` among `items`; the length of `items` when it is not there.
fn position_in(items items: List(a), wanted wanted: a) -> Int {
  list.length(list.take_while(items, fn(item) { item != wanted }))
}

/// The draws of the heal row of the vital `vital` a tick tells its player, from the tick's
/// seed (`tick_entropy_needed`): its critical roll from the first word, none for a row that
/// takes none (`takes_critical_roll`), and its multi-heal roll from the word after it.
fn tick_heal_draw(
  entropy entropy: BitArray,
  vital vital: effect_kind.Vital,
) -> hit.HealDraw {
  hit.HealDraw(
    critical: case takes_critical_roll(vital:) {
      True -> Some(word_roll(entropy:, at: 0))
      False -> None
    },
    multi: Some(word_roll(entropy:, at: critical_bytes(vital:))),
  )
}

/// The seed bytes of the critical roll of one heal row of the vital.
fn critical_bytes(vital vital: effect_kind.Vital) -> Int {
  case takes_critical_roll(vital:) {
    True -> prerequisite.roll_bytes
    False -> 0
  }
}

/// The fraction of 2^32 the 4-byte word of the seed at byte `at` gives, a roll as the hit
/// rule's are (`hit.rolls_of`).
fn word_roll(entropy entropy: BitArray, at at: Int) -> Float {
  seed_bytes(entropy:, at:, count: prerequisite.roll_bytes) |> fraction_of
}

/// The 4-byte word `word` as a fraction of 2^32.
fn fraction_of(word: BitArray) -> Float {
  word
  |> random.words
  |> list.fold(from: 0.0, with: fn(_, word) { random.fraction(word) })
}

/// The `count` bytes of the seed from byte `at`. The connection draws `entropy_needed` and
/// `tick_entropy_needed` bytes, so a seed without them is a fault of its caller and ends the
/// strike's process.
fn seed_bytes(
  entropy entropy: BitArray,
  at at: Int,
  count count: Int,
) -> BitArray {
  let assert Ok(bytes) = bit_array.slice(entropy, at, count)
    as "the connection draws entropy_needed and tick_entropy_needed bytes"
  bytes
}

/// The rolls the gates of the selection's rows may take, counted for every selected unit
/// a row may reach, and for the player the heal rows are told to
/// (`cast_gate.strike_rolls_needed`).
fn rolls_needed(selection selection: Selection) -> Int {
  let conditions =
    list.flatten([
      list.map(selection.blows, fn(row) { row.condition }),
      list.map(selection.ticking, fn(row) { row.damage.condition }),
      list.map(selection.controls, fn(row) { row.condition }),
    ])
  let units = rolled_units(selection:)
  let players = list.length(selection.players)
  int.sum(list.append(
    list.map(conditions, fn(condition) {
      cast_gate.strike_rolls_needed(condition:, units:)
    }),
    list.map(selection.heals, fn(row) {
      cast_gate.strike_rolls_needed(condition: row.condition, units: players)
    }),
  ))
}

/// The state rows of the selection that throw their creature, in row order.
fn throwing_rows(
  selection selection: Selection,
) -> List(spell_plan.CrowdControl) {
  list.filter(selection.controls, fn(row) { option.is_some(row.move) })
}

/// The seed bytes a tick takes: one unit's rolls and its multi-hit word for a blow; for a
/// heal told to a player the critical roll of the row, 4 bytes (none for a shield heal,
/// `takes_critical_roll`), then its multi-heal roll, 4 bytes (`tick_heal_draw`), as the
/// caster's own heal tick takes both (`cast_tick.heal_rolls_needed`). A periodic heal row has
/// no chance gate, so it takes no other roll.
pub fn tick_entropy_needed(asked asked: TickAsked) -> Int {
  case asked.what {
    cast_state.StrikeWithBlow(..) -> one_blow_bytes
    cast_state.TellHeal(vital:, ..) ->
      critical_bytes(vital:) + prerequisite.roll_bytes
  }
}

/// A selection begins its round: the rows of the phase that reach each unit past their
/// apply prerequisites (`gate`), a strike told to each unit one of them reaches with
/// `entropy`'s rolls, the strike timer set to the earliest deadline when it is not set,
/// and the round closed at once when nothing waits for it and no earlier round of its
/// cast is open. A unit no row reaches is a place of the round already answered.
pub fn begin(
  strike strike: State,
  selection selection: Selection,
  attacker attacker: Attacker,
  formulas formulas: Formulas,
  entropy entropy: BitArray,
  gate gate: cast_state.StrikeGate,
  now now: Now,
) -> #(State, List(Effect)) {
  let reach = reach_of(selection:, attacker:, entropy:, gate:)
  let #(strike, told) =
    controls_told(
      strike:,
      selection:,
      attacker:,
      entropy:,
      reached: reach.controls,
    )
  let gates = gates_told(selection:, attacker:)
  let multi_from = first_multi_byte(selection:, caster: attacker.unit_id)
  let chances = chances_of(attacker:, formulas:)
  let #(places, tells) =
    list.index_fold(selection.units, #([], []), fn(so_far, aimed, index) {
      let #(places, tells) = so_far
      let unit_id = aimed.unit_id
      let blows = rows_reaching_unit(rows: reach.blows, unit_id:)
      let ticking = rows_reaching_unit(rows: reach.ticking, unit_id:)
      let controls = list.key_find(told, unit_id) |> result.unwrap([])
      let unit_gates = list.key_find(gates, unit_id) |> result.unwrap([])
      let stack = list.key_find(selection.stacks, unit_id)
      case blows, ticking, controls, unit_gates, stack {
        [], [], [], [], Error(Nil) -> #(
          [
            unstruck(unit_id:, unit: cast_state.HitCreature(life: aimed.life)),
            ..places
          ],
          tells,
        )
        // A stack alone is told as a strike with neutral rolls, since a creature that lodges
        // only a cast reads none and `entropy_needed` counts no bytes for it.
        _, _, _, _, _ -> {
          let alone = case blows, ticking, controls, unit_gates, stack {
            [], [], [], [], Ok(_) -> True
            _, _, _, _, _ -> False
          }
          case
            case alone {
              True -> Ok(no_rolls)
              False ->
                rolls_at(
                  entropy:,
                  index:,
                  multi_at: multi_from + index * prerequisite.roll_bytes,
                )
            }
          {
            Ok(rolls) -> #(
              [
                Waiting(
                  unit_id:,
                  awaits: AwaitedCreature(
                    life: aimed.life,
                    ticking:,
                    stack: case stack, alone {
                      Ok(_), True -> StackAlone
                      Ok(_), False -> StackWithStrike
                      Error(Nil), _ -> NoStack
                    },
                  ),
                ),
                ..places
              ],
              [
                TellStrike(
                  unit_id:,
                  life: aimed.life,
                  tell: tell_of(
                    key: strike_tell.Key(
                      cast_id: selection.asked.cast_id,
                      occasion: strike_tell.AtGo(phase: selection.asked.phase),
                      unit_id:,
                    ),
                    attacker:,
                    rolls:,
                    offence: offence_of(blows:, attacker:, formulas:, chances:),
                    controls:,
                    gates: unit_gates,
                    stack: option.from_result(stack),
                  ),
                ),
                ..tells
              ],
            )
            Error(Nil) -> #([LeftOut(unit_id:, lodging_life: None), ..places], [
              no_seed_bytes,
              ..tells
            ])
          }
        }
      }
    })
  let #(player_places, player_tells) =
    players_told(selection:, attacker:, chances:, entropy:, reach:)
  let #(foe_places, foe_tells) =
    foe_told(
      selection:,
      attacker:,
      formulas:,
      chances:,
      entropy:,
      reach:,
      multi_from:,
    )
  opened(
    strike:,
    asked: ForGo(asked: selection.asked),
    in_area: selection.area,
    places: list.flatten([list.reverse(places), player_places, foe_places]),
    tells: list.flatten([
      reach.logs,
      list.reverse(tells),
      player_tells,
      foe_tells,
    ]),
    now:,
  )
}

/// The player a go tells its heal rows to: a place that waits for its answer and the tell
/// of the rows that reach it, in the plan's order, each with the amount its formula gives
/// for the caster as it is now. A player no row reaches past its gates has no place and no
/// tell, and is not in the go, unless the phase acts on each ally the area selected
/// (`Selection.acts_on_each_unit`): such an ally is a hit of the go, answered at once with
/// nothing landed (`cast_state.HitOtherPlayer`), so the go starts the child on it or changes
/// it. The caster, when the area counts it, is told nothing: its place is already answered,
/// with the heal rows the area alone reaches it by, and the go applies them itself
/// (`cast_state.HitCaster`).
fn players_told(
  selection selection: Selection,
  attacker attacker: Attacker,
  chances chances: Chances,
  entropy entropy: BitArray,
  reach reach: Reach,
) -> #(List(Place), List(Effect)) {
  let told =
    list.filter_map(selection.players, fn(address) {
      let unit_id = address.unit_id
      let selected_for_the_phase =
        selection.acts_on_each_unit && list.contains(selection.area, unit_id)
      // A place that needs no answer: the player's own connection is told nothing.
      let answered_at_once = fn(unit) { Ok(#(unstruck(unit_id:, unit:), None)) }
      case rows_reaching_unit(rows: reach.heals, unit_id:) {
        rows if unit_id == attacker.unit_id ->
          answered_at_once(
            cast_state.HitCaster(heals: left_to_the_area(
              rows:,
              primary_target: selection.asked.primary_target,
              caster: unit_id,
            )),
          )
        [] if selected_for_the_phase ->
          answered_at_once(cast_state.HitOtherPlayer(heals: []))
        [] -> Error(Nil)
        rows ->
          Ok(#(
            Waiting(unit_id:, awaits: AwaitedPlayer),
            Some(TellPlayerStrike(
              address:,
              strike: strike_tell.PlayerStrike(
                key: strike_tell.Key(
                  cast_id: selection.asked.cast_id,
                  occasion: strike_tell.AtGo(phase: selection.asked.phase),
                  unit_id:,
                ),
                from: attacker.address,
                outgoing: heal_split.scaling_of(properties: attacker.properties).outgoing,
                heals: list.map(rows, fn(row) {
                  heal_tell(
                    effect_id: row.effect_id,
                    vital: row.vital,
                    formula: row.formula,
                    delay_ms: row.delay_ms,
                    passed_in: None,
                    attacker:,
                    chances:,
                    draw: heal_draw_of(
                      selection:,
                      entropy:,
                      caster: attacker.unit_id,
                      effect_id: row.effect_id,
                      vital: row.vital,
                      unit_id:,
                    ),
                  )
                }),
              ),
            )),
          ))
      }
    })
  #(
    list.map(told, fn(entry) { entry.0 }),
    list.filter_map(told, fn(entry) { option.to_result(entry.1, Nil) }),
  )
}

/// The duel opponent the go strikes: a place that waits for its answer and the tell of the
/// damage rows that reach it, on the rolls after the units' own. It is told no state, no
/// periodic row, no stack and no gate, and a damage row behind a gate the struck unit checks
/// leaves it out, since a player checks none. An opponent no damage reaches is in the go only
/// when the phase acts on each unit its area selected (`Selection.acts_on_each_unit`), as a
/// hit with nothing landed, so the go starts the child on it.
fn foe_told(
  selection selection: Selection,
  attacker attacker: Attacker,
  formulas formulas: Formulas,
  chances chances: Chances,
  entropy entropy: BitArray,
  reach reach: Reach,
  multi_from multi_from: Int,
) -> #(List(Place), List(Effect)) {
  case selection.foe {
    None -> #([], [])
    Some(address) -> {
      let unit_id = address.unit_id
      let gated = list.map(selection.gates, fn(gate) { gate.effect_id })
      let blows =
        list.filter(
          rows_reaching_unit(rows: reach.blows, unit_id:),
          fn(row: spell_area.DamageEffect) {
            !list.contains(gated, row.effect_id)
          },
        )
      let acted_on =
        selection.acts_on_each_unit && list.contains(selection.area, unit_id)
      case blows {
        [] if acted_on -> #([unstruck(unit_id:, unit: cast_state.HitPlayer)], [])
        [] -> #([], [])
        _ -> {
          let index = list.length(selection.units)
          let multi_at = multi_from + index * prerequisite.roll_bytes
          case rolls_at(entropy:, index:, multi_at:) {
            Ok(rolls) -> #([Waiting(unit_id:, awaits: AwaitedPlayer)], [
              TellFoeStrike(
                address:,
                tell: tell_of(
                  key: strike_tell.Key(
                    cast_id: selection.asked.cast_id,
                    occasion: strike_tell.AtGo(phase: selection.asked.phase),
                    unit_id:,
                  ),
                  attacker:,
                  rolls:,
                  offence: offence_of(blows:, attacker:, formulas:, chances:),
                  controls: [],
                  gates: [],
                  stack: None,
                ),
              ),
            ])
            Error(Nil) -> #([LeftOut(unit_id:, lodging_life: None)], [
              no_seed_bytes,
            ])
          }
        }
      }
    }
  }
}

/// The heal rows among `rows` that reach the caster by the area alone: a row that names the
/// caster, or names the primary target of a cast on the caster, reaches it by that name, so
/// the go applies it once that way.
fn left_to_the_area(
  rows rows: List(spell_area.GoHeal),
  primary_target primary_target: Int,
  caster caster: Int,
) -> List(Spell4EffectsId) {
  list.filter_map(rows, fn(row) {
    let by_name =
      spell_plan.units_aimed_at(
        aim: row.aim,
        caster:,
        primary_target:,
        area: [],
      )
    case list.contains(by_name, caster) {
      True -> Error(Nil)
      False -> Ok(row.effect_id)
    }
  })
}

/// The tell of one heal row: the row, its vital and the amount its formula gives for the
/// caster as it is now, with the item's passed-in value when the cast has one, rolled for a
/// critical and a multi-heal (`hit.heal_rolled`) with the caster's `chances` on `draw`, the
/// words the go or the tick drew for the row (no critical word for a row that takes no such
/// roll, which is plain): the amount told is the severity's when critical, and the extra
/// heal's is the size's share of the amount before it, each before the player's multipliers
/// and split. No deflect of the player lowers the chance. The go and each tick tell their
/// rows by this one function.
fn heal_tell(
  effect_id effect_id: Spell4EffectsId,
  vital vital: effect_kind.Vital,
  formula formula: damage.Formula,
  delay_ms delay_ms: Int,
  passed_in passed_in: Option(Float),
  attacker attacker: Attacker,
  chances chances: Chances,
  draw draw: hit.HealDraw,
) -> strike_tell.HealTell {
  let rolled =
    hit.heal_rolled(
      draw:,
      critical: chances.critical,
      multi: chances.multi,
      amount: damage.amount_on_caster(
        formula:,
        caster: damage.on_caster_with(
          stats: attacker.stats,
          vitals: attacker.vitals,
          passed_in:,
        ),
      ),
    )
  strike_tell.HealTell(
    effect_id:,
    vital:,
    amount: rolled.amount,
    critical: rolled.critical,
    delay_ms:,
    extra: rolled.extra,
  )
}

/// The rows of a go that reach units, each with the units that pass its apply
/// prerequisites, and a debug line for each check the server cannot tell.
type Reach {
  Reach(
    blows: List(#(spell_area.DamageEffect, List(Int))),
    ticking: List(#(spell_area.TickingDamage, List(Int))),
    controls: List(#(spell_plan.CrowdControl, List(Int))),
    heals: List(#(spell_area.GoHeal, List(Int))),
    logs: List(Effect),
  )
}

/// The units each row of the go reaches past its gates, checked row by row (the damage
/// rows, the periodic rows, the states, then the heals) and for each row its caster side once, then
/// each unit its aim names in selection order; each check takes the rolls of its type 37
/// conditions in turn from the seed bytes after the units' own (`cast_gate.strike_rolls_needed`).
/// A damage row names the units its blow is told to (`blow_units`); a periodic row and a
/// state name the units their aim names; a heal row names the player the go tells it to.
fn reach_of(
  selection selection: Selection,
  attacker attacker: Attacker,
  entropy entropy: BitArray,
  gate gate: cast_state.StrikeGate,
) -> Reach {
  let own = rolled_units(selection:) * bytes_per_unit
  let rolls =
    bit_array.slice(
      entropy,
      own,
      int.min(
        bit_array.byte_size(entropy) - own,
        rolls_needed(selection:) * prerequisite.roll_bytes,
      ),
    )
    |> result.map(fn(bytes) { prerequisite.rolls_of(bytes:) })
    |> result.unwrap([])
  let aimed_at = fn(aim) { selected_aimed_at(selection:, attacker:, aim:) }
  let #(blows, blow_logs, rolls) =
    gated(
      rows: selection.blows,
      condition: fn(row: spell_area.DamageEffect) { row.condition },
      what: fn(row: spell_area.DamageEffect) {
        "damage effect " <> int.to_string(row.effect_id.value)
      },
      units: fn(row: spell_area.DamageEffect) {
        blow_units(selection:, attacker:, aim: row.aim)
      },
      gate:,
      rolls:,
    )
  let #(ticking, ticking_logs, rolls) =
    gated(
      rows: selection.ticking,
      condition: fn(row: spell_area.TickingDamage) { row.damage.condition },
      what: fn(row: spell_area.TickingDamage) {
        "periodic damage effect " <> int.to_string(row.damage.effect_id.value)
      },
      units: fn(row: spell_area.TickingDamage) { aimed_at(row.damage.aim) },
      gate:,
      rolls:,
    )
  let #(controls, control_logs, rolls) =
    gated(
      rows: selection.controls,
      condition: fn(row: spell_plan.CrowdControl) { row.condition },
      what: fn(row: spell_plan.CrowdControl) {
        "crowd-control effect " <> int.to_string(row.effect_id.value)
      },
      units: fn(row: spell_plan.CrowdControl) { aimed_at(row.aim) },
      gate:,
      rolls:,
    )
  let players = list.map(selection.players, fn(address) { address.unit_id })
  let #(heals, heal_logs, _) =
    gated(
      rows: selection.heals,
      condition: fn(row: spell_area.GoHeal) { row.condition },
      what: fn(row: spell_area.GoHeal) {
        "heal effect " <> int.to_string(row.effect_id.value)
      },
      units: fn(row: spell_area.GoHeal) {
        let named =
          spell_plan.units_aimed_at(
            aim: row.aim,
            caster: attacker.unit_id,
            primary_target: selection.asked.primary_target,
            area: selection.area,
          )
        list.filter(players, fn(unit_id) { list.contains(named, unit_id) })
      },
      gate:,
      rolls:,
    )
  Reach(
    blows:,
    ticking:,
    controls:,
    heals:,
    logs: list.flatten([blow_logs, ticking_logs, control_logs, heal_logs]),
  )
}

/// Each row with the units of its candidates that pass its gates, the debug lines of the
/// checks the server cannot tell, and the rolls left. A row whose caster side fails or
/// cannot be told reaches none of them. Not `cast_gate.gated`: a strike draws the rolls of the
/// caster, then of each unit, row by row, where a cast draws every caster gate first.
fn gated(
  rows rows: List(row),
  condition condition: fn(row) -> spell_plan.Condition,
  what what: fn(row) -> String,
  units units: fn(row) -> List(Int),
  gate gate: cast_state.StrikeGate,
  rolls rolls: List(Int),
) -> #(List(#(row, List(Int))), List(Effect), List(Int)) {
  let #(reached, logs, rolls) =
    list.fold(rows, #([], [], rolls), fn(so_far, row) {
      let #(reached, logs, rolls) = so_far
      let condition = condition(row)
      let what = what(row)
      let #(caster_side, rolls) =
        gate(condition, cast_state.CasterSide, what, rolls)
      case caster_side {
        cast_state.Starts -> {
          let #(passing, unit_logs, rolls) =
            passing_units(units: units(row), condition:, what:, gate:, rolls:)
          #(
            [#(row, passing), ..reached],
            list.append(list.reverse(unit_logs), logs),
            rolls,
          )
        }
        cast_state.GateFails -> #([#(row, []), ..reached], logs, rolls)
        cast_state.CannotTell(why:) -> #(
          [#(row, []), ..reached],
          [debug(why), ..logs],
          rolls,
        )
      }
    })
  #(list.reverse(reached), list.reverse(logs), rolls)
}

/// The units of a row that pass its target gate, in order, a debug line for each the server
/// cannot tell, and the rolls left. Not `cast_gate.reaching`, for the same roll order as `gated`.
fn passing_units(
  units units: List(Int),
  condition condition: spell_plan.Condition,
  what what: String,
  gate gate: cast_state.StrikeGate,
  rolls rolls: List(Int),
) -> #(List(Int), List(Effect), List(Int)) {
  let #(passing, logs, rolls) =
    list.fold(units, #([], [], rolls), fn(so_far, unit_id) {
      let #(passing, logs, rolls) = so_far
      let #(verdict, rolls) =
        gate(condition, cast_state.UnitSide(unit_id:), what, rolls)
      case verdict {
        cast_state.Starts -> #([unit_id, ..passing], logs, rolls)
        cast_state.GateFails -> #(passing, logs, rolls)
        cast_state.CannotTell(why:) -> #(passing, [debug(why), ..logs], rolls)
      }
    })
  #(list.reverse(passing), list.reverse(logs), rolls)
}

fn debug(text: String) -> Effect {
  Log(level: step.LogDebug, text:)
}

/// The rows that reach a unit, in the rows' order.
fn rows_reaching_unit(
  rows rows: List(#(row, List(Int))),
  unit_id unit_id: Int,
) -> List(row) {
  list.filter_map(rows, fn(entry) {
    case list.contains(entry.1, unit_id) {
      True -> Ok(entry.0)
      False -> Error(Nil)
    }
  })
}

/// The log of a unit left out for want of seed bytes, which the connection always draws.
const no_seed_bytes =
  Log(
    level: step.LogError,
    text: "a strike had no seed bytes for its unit, which is left out",
  )

/// A round begins after the cast's open rounds, its deadline 1 second on, and every
/// round that is ready closes.
fn opened(
  strike strike: State,
  asked asked: Asked,
  in_area in_area: List(Int),
  places places: List(Place),
  tells tells: List(Effect),
  now now: Now,
) -> #(State, List(Effect)) {
  let round =
    Round(
      asked:,
      in_area:,
      places:,
      deadline_ms: now.monotonic_ms + strike_tell.deadline_ms,
    )
  let state = State(..strike, rounds: list.append(strike.rounds, [round]))
  let #(state, settled) = settle(state:, now:)
  #(state, list.append(tells, settled))
}

/// The strike the player tells a unit: answered to the player's connection, from where it
/// stands, with its rolls, its offence, the states it tells and the gates the unit checks.
fn tell_of(
  key key: strike_tell.Key,
  attacker attacker: Attacker,
  rolls rolls: hit.Rolls,
  offence offence: hit.Offence,
  controls controls: List(strike_tell.ControlTell),
  gates gates: List(strike_tell.Gate),
  stack stack: Option(strike_tell.StackTell),
) -> Tell {
  strike_tell.Strike(
    key:,
    from: step.Unit(attacker.address),
    striker: strike_tell.PlayerStriker(
      unit_id: attacker.unit_id,
      group_id: attacker.group_id,
      place: attacker.place,
      seq: attacker.move_seq,
      hit_radius: attacker.hit_radius,
      dead: attacker.vitals.health == 0,
      rolls:,
    ),
    offence:,
    controls:,
    gates:,
    stack:,
  )
}

/// The place of a unit the go names that no strike is told to: answered at once as a hit with
/// nothing landed, so its node and the rows aimed at it apply.
fn unstruck(unit_id unit_id: Int, unit unit: cast_state.HitUnit) -> Place {
  Answered(
    struck: cast_state.Hit(
      unit_id:,
      unit:,
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    ),
    gates_passed: [],
    node_left_out: None,
    lodged: False,
  )
}

/// How many units of the selection a strike's rolls are drawn for: the creatures and the
/// duel opponent.
fn rolled_units(selection selection: Selection) -> Int {
  list.length(selection.units) + list.length(foe_unit_ids(selection:))
}

/// The unit id of the duel opponent the selection strikes, or none.
pub fn foe_unit_ids(selection selection: Selection) -> List(Int) {
  option.values([option.map(selection.foe, fn(address) { address.unit_id })])
}

/// The units a damage row aimed by `aim` strikes at the go, the selected ones and the duel
/// opponent: every one, or, where the area search left the primary target out, those its
/// aim names.
fn blow_units(
  selection selection: Selection,
  attacker attacker: Attacker,
  aim aim: spell_plan.Aim,
) -> List(Int) {
  let struck =
    list.append(
      list.map(selection.units, fn(aimed) { aimed.unit_id }),
      foe_unit_ids(selection:),
    )
  case selection.leaves_out_primary {
    True -> {
      let named = named_by(selection:, attacker:, aim:)
      list.filter(struck, list.contains(named, _))
    }
    False -> struck
  }
}

/// The units the aim `aim` names of a go (`spell_plan.units_aimed_at`).
fn named_by(
  selection selection: Selection,
  attacker attacker: Attacker,
  aim aim: spell_plan.Aim,
) -> List(Int) {
  spell_plan.units_aimed_at(
    aim:,
    caster: attacker.unit_id,
    primary_target: selection.asked.primary_target,
    area: selection.area,
  )
}

/// The selected units an effect aimed by `aim` names, in selection order
/// (`spell_plan.units_aimed_at`).
fn selected_aimed_at(
  selection selection: Selection,
  attacker attacker: Attacker,
  aim aim: spell_plan.Aim,
) -> List(Int) {
  let named = named_by(selection:, attacker:, aim:)
  list.filter_map(selection.units, fn(aimed) {
    case list.contains(named, aimed.unit_id) {
      True -> Ok(aimed.unit_id)
      False -> Error(Nil)
    }
  })
}

/// The gates each selected unit is told: for each unit, the gates of the selection that
/// name it, as the prerequisite parsed and the row's effect id, in the selection's order; a
/// unit no gate names has none. A gate names the units its row's aim names
/// (`spell_plan.units_aimed_at`), but a gate of a damage row names the units its blow is
/// told to (`blow_units`). A gate takes no roll: the creature's subject holds none. A
/// selection with no gate tells none.
fn gates_told(
  selection selection: Selection,
  attacker attacker: Attacker,
) -> List(#(Int, List(strike_tell.Gate))) {
  let named =
    list.map(selection.gates, fn(gate) {
      let blow = fn(row: spell_area.DamageEffect) {
        row.effect_id == gate.effect_id
      }
      let units = case list.any(selection.blows, blow) {
        True -> blow_units(selection:, attacker:, aim: gate.aim)
        False -> selected_aimed_at(selection:, attacker:, aim: gate.aim)
      }
      #(gate, units)
    })
  list.filter_map(selection.units, fn(aimed) {
    let told =
      list.filter_map(named, fn(entry) {
        case list.contains(entry.1, aimed.unit_id) {
          True ->
            Ok(strike_tell.Gate(
              effect_id: { entry.0 }.effect_id.value,
              prerequisite: { entry.0 }.prerequisite,
            ))
          False -> Error(Nil)
        }
      })
    case told {
      [] -> Error(Nil)
      [_, ..] -> Ok(#(aimed.unit_id, told))
    }
  })
}

/// The one creature of a round struck by one blow alone, as a tick's and a bot's are: its
/// place in the round, which awaits its answer, and the strike it is told, with the first
/// unit's rolls of `entropy`.
fn one_blow_told(
  key key: strike_tell.Key,
  unit_id unit_id: Int,
  life life: Int,
  blow blow: spell_area.DamageEffect,
  attacker attacker: Attacker,
  formulas formulas: Formulas,
  entropy entropy: BitArray,
) -> #(Place, List(Effect)) {
  case rolls_at(entropy:, index: 0, multi_at: bytes_per_unit) {
    Ok(rolls) -> #(
      Waiting(
        unit_id:,
        awaits: AwaitedCreature(life:, ticking: [], stack: NoStack),
      ),
      [
        TellStrike(
          unit_id:,
          life:,
          tell: tell_of(
            key:,
            attacker:,
            rolls:,
            offence: offence_of(
              blows: [blow],
              attacker:,
              formulas:,
              chances: chances_of(attacker:, formulas:),
            ),
            controls: [],
            gates: [],
            stack: None,
          ),
        ),
      ],
    )
    Error(Nil) -> #(LeftOut(unit_id:, lodging_life: None), [no_seed_bytes])
  }
}

/// A tick of a periodic row begins its round of one unit, keyed by the tick and the go whose
/// schedule it is (`strike_tell.AtTick`), its deadline 1 second on, and closed in order with
/// the cast's other rounds as a go's is. A damage row strikes the creature with `entropy`'s
/// rolls and the row's damage alone. A heal row is told to the player's connection with the
/// amount of the formula for the caster as it is now and its outgoing multiplier now, which
/// applies it and answers (`player_answered`); a player no longer in the caster's sight is
/// told nothing and its place is empty at once, so its ticks end (`cast_tick.tick_outcome`).
pub fn begin_tick(
  strike strike: State,
  asked asked: TickAsked,
  attacker attacker: Attacker,
  formulas formulas: Formulas,
  entropy entropy: BitArray,
  now now: Now,
) -> #(State, List(Effect)) {
  let key =
    strike_tell.Key(
      cast_id: asked.cast_id,
      occasion: strike_tell.AtTick(
        effect_id: asked.effect_id,
        go: asked.go,
        tick: asked.tick,
      ),
      unit_id: asked.unit_id,
    )
  let #(place, tells) = case asked.what {
    cast_state.StrikeWithBlow(blow:) ->
      one_blow_told(
        key:,
        unit_id: asked.unit_id,
        life: asked.life,
        blow:,
        attacker:,
        formulas:,
        entropy:,
      )
    cast_state.TellHeal(vital:, formula:, passed_in:) ->
      case dict.get(attacker.players_in_sight, asked.unit_id) {
        Ok(address) -> #(
          Waiting(unit_id: asked.unit_id, awaits: AwaitedPlayer),
          [
            TellPlayerStrike(
              address:,
              strike: strike_tell.PlayerStrike(
                key:,
                from: attacker.address,
                outgoing: heal_split.scaling_of(properties: attacker.properties).outgoing,
                heals: [
                  heal_tell(
                    effect_id: asked.effect_id,
                    vital:,
                    formula:,
                    delay_ms: 0,
                    passed_in:,
                    attacker:,
                    chances: chances_of(attacker:, formulas:),
                    draw: tick_heal_draw(entropy:, vital:),
                  ),
                ],
              ),
            ),
          ],
        )
        Error(Nil) -> #(LeftOut(unit_id: asked.unit_id, lodging_life: None), [
          debug(
            "the heal tick "
            <> int.to_string(asked.tick)
            <> " of the effect "
            <> int.to_string(asked.effect_id.value)
            <> " is aimed at the unit "
            <> int.to_string(asked.unit_id)
            <> ", which is no longer a player in the caster's sight, so it is told nothing and the unit's ticks end",
          ),
        ])
      }
  }
  opened(
    strike:,
    asked: ForTick(asked:),
    in_area: [],
    places: [place],
    tells:,
    now:,
  )
}

/// A bot's cast begins its round of one creature, keyed by the bot's own cast id
/// (`strike_tell.AtBot`): the strike is the owner's, with the owner's level and ratings in
/// the offence, so its threat, its kill and its damage are the owner's. It closes as a
/// tick's does, its deadline 1 second on.
pub fn begin_bot(
  strike strike: State,
  asked asked: BotAsked,
  blow blow: spell_area.DamageEffect,
  area_effects area_effects: Set(Int),
  attacker attacker: Attacker,
  formulas formulas: Formulas,
  entropy entropy: BitArray,
  now now: Now,
) -> #(State, List(Effect)) {
  let key =
    strike_tell.Key(
      cast_id: asked.cast_id,
      occasion: strike_tell.AtBot,
      unit_id: asked.unit_id,
    )
  let #(place, tells) =
    one_blow_told(
      key:,
      unit_id: asked.unit_id,
      life: asked.life,
      blow:,
      attacker:,
      formulas:,
      entropy:,
    )
  opened(
    strike:,
    asked: ForBot(asked:, area_effects:),
    in_area: [],
    places: [place],
    tells:,
    now:,
  )
}

/// The entropy `begin_bot` reads: one creature's rolls and multi-hit word.
pub const bot_entropy_needed = one_blow_bytes

/// The crowd-control states each selected unit is told: each row of the phase to the
/// units that pass its gates and its aim names (`reached`: the primary target, the units
/// the area selected, or both: a primary target outside the area is told only by a row
/// aimed at it), each with the next instance id of the caster's own count
/// (genesis_prime/shared/spell/crowd_control `instance_id`, `controls_told`), the delay,
/// duration and armor of its row, the state, and for a row that throws its creature
/// (`CrowdControl.move`) the throw: the move, the draws of the 8 seed bytes the row and
/// the unit own (`throw_slot`) and the striker's place and hit radius as they are now. A
/// phase with no state tells none.
fn controls_told(
  strike strike: State,
  selection selection: Selection,
  attacker attacker: Attacker,
  entropy entropy: BitArray,
  reached reached: List(#(spell_plan.CrowdControl, List(Int))),
) -> #(State, List(#(Int, List(strike_tell.ControlTell)))) {
  let slots = throw_slots_of(selection:)
  let #(strike, told) =
    list.index_map(selection.units, fn(aimed, unit_index) {
      #(aimed, unit_index)
    })
    |> list.map_fold(from: strike, with: fn(strike, entry) {
      let #(aimed, unit_index) = entry
      let rows = rows_reaching_unit(rows: reached, unit_id: aimed.unit_id)
      let #(strike, controls) =
        list.map_fold(over: rows, from: strike, with: fn(strike, row) {
          let count = strike.controls_told + 1
          #(
            State(..strike, controls_told: count),
            strike_tell.ControlTell(
              keeps_full_length: False,
              effect_id: row.effect_id.value,
              instance_id: crowd_control.instance_id(
                caster_unit_id: attacker.unit_id,
                count:,
              ),
              row: row.row,
              throw: throw_of(slots:, attacker:, entropy:, row:, unit_index:),
            ),
          )
        })
      #(strike, #(aimed.unit_id, controls))
    })
  #(strike, list.filter(told, fn(entry) { entry.1 != [] }))
}

/// Where the seed holds the draws of a selection's throws: the byte of the first slot,
/// the rows that throw (in row order) and the number of selected units, each of which
/// has a slot for each row.
type ThrowSlots {
  ThrowSlots(first_byte: Int, rows: List(spell_plan.CrowdControl), units: Int)
}

/// The slots of the selection's throws: after the units' 12 bytes and the gates' rolls
/// (`entropy_needed`), one for each throwing row and each selected unit.
fn throw_slots_of(selection selection: Selection) -> ThrowSlots {
  let units = list.length(selection.units)
  ThrowSlots(
    first_byte: rolled_units(selection:)
      * bytes_per_unit
      + rolls_needed(selection:)
      * prerequisite.roll_bytes,
    rows: throwing_rows(selection:),
    units:,
  )
}

/// The throw a state row gives the unit at `unit_index` of the selection: none for a row
/// with no move, else its move, the draws of the row's 8 seed bytes for that unit
/// (`throw_slot`, `forced_move.draws_of`) and the striker's place and hit radius.
fn throw_of(
  slots slots: ThrowSlots,
  attacker attacker: Attacker,
  entropy entropy: BitArray,
  row row: spell_plan.CrowdControl,
  unit_index unit_index: Int,
) -> Option(forced_move.Throw) {
  use move <- option.map(row.move)
  let bytes =
    seed_bytes(
      entropy:,
      at: throw_slot(slots:, row:, unit_index:),
      count: forced_move.draw_bytes,
    )
  forced_move.Throw(
    move:,
    draws: forced_move.draws_of(bytes:),
    reference: forced_move.Reference(
      place: attacker.place,
      radius: attacker.hit_radius,
    ),
  )
}

/// Where the 8 draw bytes of a throwing row and a unit start in the seed: the slot of
/// the row's place among the throwing rows and the unit's place among the units.
fn throw_slot(
  slots slots: ThrowSlots,
  row row: spell_plan.CrowdControl,
  unit_index unit_index: Int,
) -> Int {
  let row_index =
    slots.rows
    |> list.take_while(fn(other) { other.effect_id != row.effect_id })
    |> list.length
  slots.first_byte
  + { row_index * slots.units + unit_index }
  * forced_move.draw_bytes
}

/// The player's chances of a critical and of a multi-hit or multi-heal, worked out once for
/// a go or a tick and read by its strikes and its heals.
type Chances {
  Chances(critical: rating.Critical, multi: rating.MultiHit)
}

fn chances_of(
  attacker attacker: Attacker,
  formulas formulas: Formulas,
) -> Chances {
  let level = attacker.stats.level
  let properties = attacker.properties
  Chances(
    critical: rating.critical_of(formulas:, level:, properties:),
    multi: rating.multi_hit_of(formulas:, level:, properties:),
  )
}

/// The player's offence with these blows, each worked out from the player as it is now,
/// or as far as the player's side goes when its formula names a kind of the target's.
fn offence_of(
  blows blows: List(spell_area.DamageEffect),
  attacker attacker: Attacker,
  formulas formulas: Formulas,
  chances chances: Chances,
) -> hit.Offence {
  let level = attacker.stats.level
  let Chances(critical:, multi:) = chances
  let caster =
    damage.OnCaster(attacker: attacker.stats, vitals: attacker.vitals)
  hit.Offence(
    blows: list.map(blows, fn(effect) {
      hit.Blow(
        spell4_effects_id: effect.effect_id.value,
        damage_type: effect.damage_type,
        damage: case damage.names_target_kind(formula: effect.formula) {
          True -> hit.ByTarget(damage.partial(formula: effect.formula, caster:))
          // No kind of the target's: the caster's own vitals at the go are all it reads
          // (0x140566ad0 cases 8, 14, 16, 23, 25 and 26 of param_1).
          False ->
            hit.Worked(
              float.round(damage.value_on_caster(
                formula: effect.formula,
                caster:,
              )),
            )
        },
        delay_ms: effect.delay_ms,
        threat_multiplier: effect.threat_multiplier,
      )
    }),
    crit_chance: critical.chance,
    crit_severity: critical.severity,
    strikethrough: rating.to_fraction(
      formula: formulas.strikethrough,
      level:,
      base: unit_properties.value(
        properties: attacker.properties,
        property: unit_properties.base_avoid_reduce_chance,
      ),
      rating: unit_properties.value(
        properties: attacker.properties,
        property: unit_properties.strikethrough_rating,
      ),
    ),
    multi_chance: multi.chance,
    multi_size: multi.size,
  )
}

/// The rolls of a strike that is only a stack: none triggers, as a roll of 1.0 never does.
const no_rolls = hit.Rolls(crit: 1.0, deflect: 1.0, glance: 1.0, multi: 1.0)

/// The rolls of the rolled unit at `index`: its 12 bytes of `entropy` and the multi-hit
/// word at the byte `multi_at`.
fn rolls_at(
  entropy entropy: BitArray,
  index index: Int,
  multi_at multi_at: Int,
) -> Result(hit.Rolls, Nil) {
  use rolls <- result.try(
    bit_array.slice(entropy, index * bytes_per_unit, bytes_per_unit)
    |> result.try(fn(bytes) { hit.rolls_of(bytes:) }),
  )
  use word <- result.map(bit_array.slice(
    entropy,
    multi_at,
    prerequisite.roll_bytes,
  ))
  hit.Rolls(..rolls, multi: fraction_of(word))
}

/// A creature's answer: the unit's place in its round is filled; an answer for a
/// round that is closed is dropped. A round that has every answer closes.
pub fn answered(
  strike strike: State,
  answer answer: Answered,
  now now: Now,
) -> #(State, List(Effect)) {
  filed(
    strike:,
    key: answer.key,
    now:,
    answering: ByCreature(place_of: fn(unit_id, life, ticking, stack) {
      filled(
        unit_id:,
        unit: cast_state.HitCreature(life:),
        ticking:,
        stack:,
        outcome: answer.outcome,
      )
    }),
  )
}

/// The duel opponent's answer to the blow of its key.
pub fn foe_answered(
  strike strike: State,
  answer answer: Answered,
  now now: Now,
) -> #(State, List(Effect)) {
  filed(
    strike:,
    key: answer.key,
    now:,
    answering: ByPlayer(place_of: fn(unit_id) {
      filled(
        unit_id:,
        unit: cast_state.HitPlayer,
        ticking: [],
        stack: NoStack,
        outcome: answer.outcome,
      )
    }),
  )
}

/// A healed player's answer to the heal strike of its key: the player's place in its round
/// is filled with the rows it applied, or left out when the player was dead; an answer for a
/// round that is closed or a place that is filled is dropped, as a creature's is, and the
/// round closes only when its timer is processed or every place is in, so an answer taken
/// before the timer is listed whatever the clock says. The answer fills only a place that
/// waits for a player, so it cannot fill a creature's.
pub fn player_answered(
  strike strike: State,
  answer answer: PlayerAnswered,
  now now: Now,
) -> #(State, List(Effect)) {
  filed(
    strike:,
    key: answer.key,
    now:,
    answering: ByPlayer(place_of: fn(unit_id) {
      case answer.outcome {
        strike_tell.HealsLanded(heals:) ->
          Answered(
            struck: cast_state.Hit(
              unit_id:,
              unit: cast_state.HitOtherPlayer(heals:),
              descriptions: [],
              controls: [],
              armor_removed: 0,
              ticking: [],
            ),
            gates_passed: [],
            node_left_out: None,
            lodged: False,
          )
        strike_tell.PlayerDead -> LeftOut(unit_id:, lodging_life: None)
      }
    }),
  )
}

/// Who answers a strike, and the place its answer makes of the waiting place it fills.
type Answering {
  /// A creature: the place from its unit id, life, periodic rows and whether the strike told it
  /// a stack.
  ByCreature(
    place_of: fn(Int, Int, List(spell_area.TickingDamage), Told) -> Place,
  )
  /// A player a heal was told to: the place from its unit id.
  ByPlayer(place_of: fn(Int) -> Place)
}

/// The answer of the strike of `key` filed in its round: the waiting place of the key's
/// unit, when it waits for this kind of answer, becomes the place `answering` makes of it,
/// and the round closes when it is complete. A key whose round is closed or whose place is
/// not waiting for this kind of answer is dropped.
fn filed(
  strike strike: State,
  key key: strike_tell.Key,
  now now: Now,
  answering answering: Answering,
) -> #(State, List(Effect)) {
  let found =
    list.any(strike.rounds, fn(round) {
      is_round_of(round:, key:)
      && list.any(round.places, is_waiting(
        place: _,
        unit_id: key.unit_id,
        answering:,
      ))
    })
  use <- bool.guard(when: !found, return: #(strike, []))
  let rounds =
    list.map(strike.rounds, fn(round) {
      use <- bool.guard(when: !is_round_of(round:, key:), return: round)
      Round(
        ..round,
        places: list.map(round.places, fn(place) {
          fill(place:, unit_id: key.unit_id, answering:)
        }),
      )
    })
  settle(state: State(..strike, rounds:), now:)
}

/// Whether the round is the go or the tick the strike's key names.
fn is_round_of(round round: Round, key key: strike_tell.Key) -> Bool {
  cast_id_of(round.asked) == key.cast_id
  && case round.asked, key.occasion {
    ForGo(asked:), strike_tell.AtGo(phase:) -> asked.phase == phase
    ForTick(asked:), strike_tell.AtTick(effect_id:, go:, tick:) ->
      asked.effect_id == effect_id
      && asked.go == go
      && asked.tick == tick
      && asked.unit_id == key.unit_id
    ForBot(..), strike_tell.AtBot -> True
    ForGo(..), strike_tell.AtTick(..)
    | ForTick(..), strike_tell.AtGo(..)
    | ForGo(..), strike_tell.AtBot
    | ForTick(..), strike_tell.AtBot
    | ForBot(..), strike_tell.AtGo(..)
    | ForBot(..), strike_tell.AtTick(..)
    -> False
  }
}

/// The cast a round strikes for.
fn cast_id_of(asked: Asked) -> Int {
  case asked {
    ForGo(asked:) -> asked.cast_id
    ForTick(asked:) -> asked.cast_id
    ForBot(asked:, ..) -> asked.cast_id
  }
}

/// Whether the place waits for this unit's answer of this kind.
fn is_waiting(
  place place: Place,
  unit_id unit_id: Int,
  answering answering: Answering,
) -> Bool {
  case place, answering {
    Waiting(unit_id: waiting, awaits: AwaitedCreature(..)), ByCreature(..)
    | Waiting(unit_id: waiting, awaits: AwaitedPlayer), ByPlayer(..)
    -> waiting == unit_id
    Waiting(..), ByCreature(..)
    | Waiting(..), ByPlayer(..)
    | Answered(..), ByCreature(..)
    | Answered(..), ByPlayer(..)
    | LeftOut(..), ByCreature(..)
    | LeftOut(..), ByPlayer(..)
    -> False
  }
}

/// The place, filled as `answering` fills it when it is the one waiting for this unit's
/// answer of this kind.
fn fill(
  place place: Place,
  unit_id unit_id: Int,
  answering answering: Answering,
) -> Place {
  case place, answering {
    Waiting(unit_id: waiting, awaits: AwaitedCreature(life:, ticking:, stack:)),
      ByCreature(place_of:)
      if waiting == unit_id
    -> place_of(unit_id, life, ticking, stack)
    Waiting(unit_id: waiting, awaits: AwaitedPlayer), ByPlayer(place_of:)
      if waiting == unit_id
    -> place_of(unit_id)
    Waiting(..), ByCreature(..)
    | Waiting(..), ByPlayer(..)
    | Answered(..), ByCreature(..)
    | Answered(..), ByPlayer(..)
    | LeftOut(..), ByCreature(..)
    | LeftOut(..), ByPlayer(..)
    -> place
  }
}

/// The answer of a creature or of the duel opponent as the unit's place: a landed strike is a
/// hit on the unit, on the life a creature's strike was told to, with the periodic rows that
/// reach it. An answer whose stack was
/// `Declined(result)` makes the place with `node_left_out: Some(StackRefused(result))`, and
/// a `Refused` answer to a strike that carried only a stack (`StackAlone`) leaves the unit
/// answered as a unit no strike is told to is.
fn filled(
  unit_id unit_id: Int,
  unit unit: cast_state.HitUnit,
  ticking ticking: List(spell_area.TickingDamage),
  stack stack: Told,
  outcome outcome: strike_tell.Outcome,
) -> Place {
  case outcome {
    strike_tell.Landed(
      descriptions:,
      controls:,
      armor_removed:,
      gates_passed:,
      stack: answer,
    ) ->
      Answered(
        struck: cast_state.Hit(
          unit_id:,
          unit:,
          descriptions:,
          controls:,
          armor_removed:,
          ticking:,
        ),
        gates_passed:,
        node_left_out: left_out_by(answer:),
        lodged: answer == Some(strike_tell.Lodged),
      )
    strike_tell.Immune(controls:, armor_removed:, gates_passed:, stack: answer) ->
      Answered(
        struck: cast_state.Immune(
          unit_id:,
          unit:,
          controls:,
          armor_removed:,
          ticking:,
        ),
        gates_passed:,
        node_left_out: left_out_by(answer:),
        lodged: answer == Some(strike_tell.Lodged),
      )
    strike_tell.Deflected(gates_passed:) ->
      Answered(
        struck: cast_state.Deflected(unit_id:),
        gates_passed:,
        node_left_out: None,
        lodged: False,
      )
    strike_tell.Refused(..) ->
      case stack {
        StackAlone -> unstruck(unit_id:, unit:)
        NoStack | StackWithStrike -> LeftOut(unit_id:, lodging_life: None)
      }
  }
}

/// Why the creature's ledger left the cast's node out, from its answer to the strike's stack.
fn left_out_by(
  answer answer: Option(strike_tell.StackAnswer),
) -> Option(NodeLeftOut) {
  case answer {
    Some(strike_tell.Declined(result:)) ->
      Some(strike_tell.StackRefused(result:))
    Some(strike_tell.Lodged) | None -> None
  }
}

/// The strike timer fired: each round whose deadline has passed closes with the
/// units that answered, and the timer is set to the next open deadline. A creature that was told
/// a stack (`Told`) and did not answer is left out with its life in `LeftOut.lodging_life`, so the
/// round's `Went.stack_lodged` lists it and the cast rule drops the entry its late lodging may
/// have made when the go holds no node of the cast there.
pub fn timer_fired(
  strike strike: State,
  now now: Now,
) -> #(State, List(Effect)) {
  let rounds =
    list.map(strike.rounds, fn(round) {
      case round.deadline_ms <= now.monotonic_ms {
        False -> round
        True ->
          Round(
            ..round,
            places: list.map(round.places, fn(place) {
              case place {
                Waiting(
                  unit_id:,
                  awaits: AwaitedCreature(life:, stack: StackWithStrike, ..),
                )
                | Waiting(
                    unit_id:,
                    awaits: AwaitedCreature(life:, stack: StackAlone, ..),
                  ) -> LeftOut(unit_id:, lodging_life: Some(life))
                Waiting(unit_id:, ..) -> LeftOut(unit_id:, lodging_life: None)
                Answered(..) | LeftOut(..) -> place
              }
            }),
          )
      }
    })
  settle(state: State(..strike, rounds:, armed_for_ms: None), now:)
}

/// The player left the world with rounds open: the timer is cancelled and nothing is
/// written; the creatures keep what the strikes did.
pub fn left(strike strike: State) -> #(State, List(Effect)) {
  #(new(), case strike.armed_for_ms {
    Some(_) -> [CancelTimer(timer: strike_timer)]
    None -> []
  })
}

/// Whether a unit is in a round that is open: its health news waits for the round's
/// go.
pub fn holds(strike strike: State, unit_id unit_id: Int) -> Bool {
  list.any(strike.rounds, fn(round) { in_round(round:, unit_id:) })
}

fn in_round(round round: Round, unit_id unit_id: Int) -> Bool {
  list.any(round.places, fn(place) {
    case place {
      Waiting(unit_id: held, ..) | LeftOut(unit_id: held, ..) -> held == unit_id
      Answered(struck:, ..) -> unit_of(struck) == unit_id
    }
  })
}

fn unit_of(struck: Struck) -> Int {
  case struck {
    cast_state.Hit(unit_id:, ..)
    | cast_state.Immune(unit_id:, ..)
    | cast_state.Deflected(unit_id:) -> unit_id
  }
}

/// Drops the news held for a unit the client no longer shows (its 0x355): the unit may
/// stand again under the same id, and a death or health meant for the unit that was
/// removed is not its news.
pub fn forget(strike strike: State, unit_id unit_id: Int) -> State {
  State(
    ..strike,
    held: list.filter(strike.held, fn(held) { held.0 != unit_id }),
  )
}

/// A creature's push off (`strike_tell.Pushed`) filed in the rounds still open, before the cast
/// rule takes it: in each open round of a named cast with an `Answered` place on `pushed.unit_id`
/// in the life `pushed.life`, that place takes `node_left_out: Some(PushedBeforeClose)` and
/// `lodged: False` (the push took the entry), so the go never makes the node and shows nothing
/// for it; the creature ended the states it had applied when it replaced the cast
/// (`strike_tell.Pushed`). The creature answers before it pushes and the map keeps their order, so
/// a push caused after c0's strike was lodged finds its place answered. A `Waiting` place means
/// the push named an earlier go's entry: the strike of the later go reaches the creature after the
/// push and lodges afresh, so the place is left as it is. The push is still handed on whole
/// (`cast.pushed_off`), since an earlier go of the same cast may have made a node that the
/// creature's one entry for the cast covered. A cast with no open round, a unit in another life
/// and a place that is not answered change nothing.
pub fn pushed_off(strike strike: State, pushed pushed: Pushed) -> State {
  State(
    ..strike,
    rounds: list.map(strike.rounds, fn(round) {
      case list.contains(pushed.cast_ids, cast_id_of(round.asked)) {
        False -> round
        True ->
          Round(
            ..round,
            places: list.map(round.places, fn(place) {
              case place {
                Answered(struck:, lodged: True, gates_passed:, ..) ->
                  case
                    unit_of(struck) == pushed.unit_id
                    && cast_gate.creature_hit(
                      struck: [struck],
                      unit_id: pushed.unit_id,
                    )
                    == Ok(pushed.life)
                  {
                    True ->
                      Answered(
                        struck:,
                        gates_passed:,
                        node_left_out: Some(strike_tell.PushedBeforeClose),
                        lodged: False,
                      )
                    False -> place
                  }
                Answered(lodged: False, ..) | Waiting(..) | LeftOut(..) -> place
              }
            }),
          )
      }
    }),
  )
}

/// Holds a news of a unit of an open round until the round's go is written.
pub fn hold(
  strike strike: State,
  unit_id unit_id: Int,
  news news: News,
) -> State {
  State(..strike, held: list.append(strike.held, [#(unit_id, news)]))
}

/// Closes every round that is complete and has no earlier round of its cast open,
/// in the order they began, releases the news held for the units of a closed round
/// that no open round holds, and sets the strike timer to the earliest deadline of
/// a round still waiting for an answer. The timer's effects come first: a closed
/// round's go may begin a round of its own, whose timer would otherwise be set before
/// the cancel that follows it.
fn settle(state state: State, now now: Now) -> #(State, List(Effect)) {
  let #(open, closed) = close_ready(rounds: state.rounds, open: [], closed: [])
  let state = State(..state, rounds: open)
  let went = list.map(closed, round_closed)
  let units =
    list.flat_map(closed, fn(round) {
      list.map(round.places, fn(place) {
        case place {
          Waiting(unit_id:, ..) | LeftOut(unit_id:, ..) -> unit_id
          Answered(struck:, ..) -> unit_of(struck)
        }
      })
    })
  let #(released, kept) =
    list.partition(state.held, fn(held) {
      list.contains(units, held.0) && !holds(strike: state, unit_id: held.0)
    })
  let state = State(..state, held: kept)
  let #(state, timers) = timer_effects(state:, now:)
  #(
    state,
    list.flatten([
      timers,
      went,
      list.map(released, fn(held) { Released(unit_id: held.0, news: held.1) }),
    ]),
  )
}

/// What a closed round tells the connection, from one walk of its places: the go's `Went`
/// (the struck units, the effect ids of the gates each passed, why a node is not made, and the
/// creatures whose ledger may hold the cast) or the tick's `Ticked` (the first struck unit).
/// A waiting place or a left-out one with no life to lodge names nothing.
pub fn round_closed(round round: Round) -> Effect {
  let #(struck, gates_passed, node_left_out, stack_lodged) =
    list.fold_right(round.places, #([], [], [], []), fn(news, place) {
      let #(struck, gates_passed, node_left_out, stack_lodged) = news
      case place {
        Answered(
          struck: hit,
          gates_passed: passed,
          node_left_out: left_out,
          lodged:,
        ) -> {
          let unit_id = unit_of(hit)
          let gates_passed = case passed {
            [_, ..] -> [#(unit_id, passed), ..gates_passed]
            [] -> gates_passed
          }
          let node_left_out = case left_out {
            Some(why) -> [#(unit_id, why), ..node_left_out]
            None -> node_left_out
          }
          let life = case lodged {
            True -> cast_gate.creature_hit(struck: [hit], unit_id:)
            False -> Error(Nil)
          }
          let stack_lodged = case life {
            Ok(life) -> [#(unit_id, life), ..stack_lodged]
            Error(Nil) -> stack_lodged
          }
          #([hit, ..struck], gates_passed, node_left_out, stack_lodged)
        }
        LeftOut(unit_id:, lodging_life: Some(life)) -> #(
          struck,
          gates_passed,
          node_left_out,
          [#(unit_id, life), ..stack_lodged],
        )
        Waiting(..) | LeftOut(..) -> news
      }
    })
  case round.asked {
    ForGo(asked:) ->
      Went(
        asked:,
        in_area: round.in_area,
        struck:,
        gates_passed: dict.from_list(gates_passed),
        node_left_out: dict.from_list(node_left_out),
        stack_lodged:,
      )
    ForTick(asked:) ->
      Ticked(asked:, struck: list.first(struck) |> option.from_result)
    ForBot(asked:, area_effects:) ->
      BotWent(
        asked:,
        area_effects:,
        struck: list.first(struck) |> option.from_result,
      )
  }
}

fn close_ready(
  rounds rounds: List(Round),
  open open: List(Round),
  closed closed: List(Round),
) -> #(List(Round), List(Round)) {
  case rounds {
    [] -> #(list.reverse(open), list.reverse(closed))
    [round, ..rest] -> {
      let complete =
        list.all(round.places, fn(place) {
          case place {
            Waiting(..) -> False
            Answered(..) | LeftOut(..) -> True
          }
        })
      let earlier_open =
        list.any(open, fn(other) {
          cast_id_of(other.asked) == cast_id_of(round.asked)
        })
      case complete && !earlier_open {
        True -> close_ready(rounds: rest, open:, closed: [round, ..closed])
        False -> close_ready(rounds: rest, open: [round, ..open], closed:)
      }
    }
  }
}

/// The strike timer's effects: set when a round waits and none is set, moved when
/// the round it waited for closed, cancelled when none waits.
fn timer_effects(state state: State, now now: Now) -> #(State, List(Effect)) {
  let earliest =
    list.filter(state.rounds, fn(round) {
      list.any(round.places, fn(place) {
        case place {
          Waiting(..) -> True
          Answered(..) | LeftOut(..) -> False
        }
      })
    })
    |> list.map(fn(round) { round.deadline_ms })
    |> list.reduce(int.min)
    |> option.from_result
  case state.armed_for_ms, earliest {
    None, None -> #(state, [])
    None, Some(deadline) -> #(State(..state, armed_for_ms: earliest), [
      StartTimer(
        timer: strike_timer,
        after_ms: int.max(1, deadline - now.monotonic_ms),
      ),
    ])
    Some(_), None -> #(State(..state, armed_for_ms: None), [
      CancelTimer(timer: strike_timer),
    ])
    Some(armed), Some(deadline) if armed == deadline -> #(state, [])
    Some(_), Some(deadline) -> #(State(..state, armed_for_ms: earliest), [
      CancelTimer(timer: strike_timer),
      StartTimer(
        timer: strike_timer,
        after_ms: int.max(1, deadline - now.monotonic_ms),
      ),
    ])
  }
}

/// What a strike does not do that the client's does, in the areas its entries fall in:
/// the order of news at a watcher's connection and the ratings a player's strike does not
/// read (Strikes), and the heal a go lists for a player and the gates a heal told to a
/// player reads (Casting).
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Strikes",
      missing: "the order, at another watcher's connection, between a creature's health news and the cast's damage message: two senders tell them, and no order holds between them",
    ),
    gap.Entry(
      area: "Strikes",
      missing: "the order of the units a tick of a periodic Proxy aimed at the area finds when its area row picks at random: the client names the order and ranks nothing, so the server seeds it by the cast and the tick; the units of such a tick are those inside the area over the picture at the tick, since the client runs no Proxy",
    ),
    gap.Entry(
      area: "Strikes",
      missing: "a player's strike reads only five offence ratings (critical hit chance 34, critical hit severity 47, strikethrough 32 and the multi-hit chance 29 and size 60); the other ratings the client's getters read are not read: critical mitigation (37, formula 1242), armor pierce (59, which the strikethrough surplus does not feed), lifesteal (25), vigor (57), intensity (56), heal critical hit, crowd control resilience (64), reflect (62, 63) and the PvP rating of an item flagged 0x8000",
    ),
    gap.Entry(
      area: "Strikes",
      missing: "a spell's property modifier row whose amount takes a passed-in (ItemBudget) parameter is left out of the plan, so it never reaches the rating the strike reads; the client adds its amount to the property",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A periodic heal on another player ends at the first tick with no answer, a dead player or a player gone from the caster's picture, and does not resume; a heal applied after its round closed still lands, unlisted.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A target gate on a heal row told to another player is read from what the caster holds of that player; a condition about the player's own state is not read, and the row is left out of the tell with a debug line.",
    ),
  ]
}
