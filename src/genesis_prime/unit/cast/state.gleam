//// What the cast rule keeps and how it names things: its types, its constants, the ids of casts and timers, and the helpers every other part of the rule shares.
////
//// - **The cast id** is 2^31 + unit id x 2^11 + n mod 2^11, skipping an id a live
////   cast of the caster holds: unique among the live casts of every unit, since
////   the client keeps one table of casts (`0x140561c30`) and unit ids are below
////   2^20, and never 0. The client's own counter makes no collision: its
////   pending casts live apart (`cast.pending_table`). A child takes the next id.
//// - **Timers** are the connection's: this rule starts them with ids from
////   `first_timer`, one for each go, finish, child, held press, threshold window
////   and charge level waiting, and owns the ids from there up (`owns`).
////

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/recall_action.{type RecallAction}
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription,
}
import genesis_prime/data/table/id.{
  type Item2Id, type Spell4BaseId, type Spell4EffectsId, type Spell4Id,
  Spell4EffectsId,
}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel, type TimerId, TimerId}
import genesis_prime/platform/store/item_gives.{type ItemGives}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/cooldown
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/heal_parts
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/item/look
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/quest/objective_advance
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/class_resource.{type Payment, type Resources}
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan.{
  type Limits, type Proxy, type Spell,
}
import genesis_prime/shared/spell/summon
import genesis_prime/shared/spell/ticking
import genesis_prime/shared/spell/unit_state
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/life/heal_split
import genesis_prime/unit/sight/player_address.{type PlayerAddress}
import genesis_prime/unit/sight/player_state.{type PlayerState}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/class_attack
import genesis_prime/unit/spell/shortcut_spell
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The Vital id of Health and of Shield Capacity in `Caster.life_vitals`
/// (`Prerequisite.prerequisiteTypeId.71`: Vital.tbl ids 1 and 3).
pub const health_vital = prerequisite.health_vital

pub const shield_vital = prerequisite.shield_vital

/// The player that casts, as the connection holds it when it takes an input.
pub type Caster {
  Caster(
    unit_id: Int,
    /// Where the player stands now.
    place: Place,
    /// The abilities the player holds, as Spell4Base ids in bag order
    /// (genesis_prime/shared/item/loadout).
    abilities: List(Spell4BaseId),
    /// The ability book as the client holds it once its 0x1a0 is read: the bag, then the
    /// alternate each bag ability names (`spell_plan.book`). A swap under Spell Surge needs
    /// the alternate's base in it (`GetAbilityBookSpell`, `0x1403bad30`).
    book: List(Spell4BaseId),
    /// The bag abilities an AMP gates whose AMP the active set does not hold
    /// (`ability_book.locked`): a press of one is refused as an unknown spell.
    locked: List(Spell4BaseId),
    /// Spell Surge's spell, GameFormula 913's dataint0 (`spell_surge.spell`): a node of it on
    /// the player's unit is the surge (`IsSpellSurgeActive`, `0x1405e7d10`).
    surge_spell: Spell4Id,
    /// The item in the equipped slot 16, when there is one.
    weapon: Option(Item2Id),
    /// The attack the client's auto-attack press casts: the player's class's primary one
    /// with an item in slot 16, else its unarmed one (genesis_prime/unit/spell/class_attack);
    /// none for a class the tables hold no attacks of, which refuses the press.
    attack: Option(class_attack.Attack),
    /// The unit id the client's last set-target message named, none for no target
    /// (genesis_prime/unit/sight/held_target), which an auto-attack press casts at.
    held_target: Option(Int),
    /// The other players in the player's sight, by unit id, with what a tell to each is
    /// addressed by (genesis_prime/unit/sight/player_address): the units a press can name as
    /// its target.
    players_in_sight: Dict(Int, PlayerAddress),
    /// What a press judges of each of those players, by unit id, as the player's client
    /// was told of it (genesis_prime/unit/sight/player_state).
    other_players: Dict(Int, PlayerState),
    /// Whether each creature the caster's picture holds is dead, by unit id
    /// (genesis_prime/unit/sight/shown `dead_creatures_of`): the flag a gate of type 12
    /// reads of a creature a press or a strike reaches. A unit the picture holds no
    /// creature for has no entry.
    creatures_dead: Dict(Int, Bool),
    /// The health of each creature the caster's picture holds, by unit id
    /// (genesis_prime/unit/sight/shown `Healths`): what a TargetCast reads of the creature a
    /// press names.
    creatures_health: shown.Healths,
    /// The crowd-control state numbers each creature the caster's picture holds is in, by unit
    /// id (genesis_prime/unit/sight/shown `held_creatures_of`): what a gate of type 56 or 77
    /// reads of a creature a press or a strike reaches. A unit the picture holds no creature
    /// for has no entry.
    creatures_held: Dict(Int, List(Int)),
    /// The player's hit radius, the Race row's (`hit_radius.of_playing`), which the range
    /// to another unit is measured from the edge of.
    hit_radius: Float,
    /// Whether the player is PvP flagged: bit 0 of its 0x262's flags (`IsUnitPvpFlagged`,
    /// `0x1403b48b0`).
    pvp_flagged: Bool,
    /// The player's group id, the 0x262's, 0 for none.
    group_id: Int,
    /// The unit id of the player's duel opponent from the start to the end of the duel.
    duel_opponent: Option(Int),
    /// Whether the player is dead (genesis_prime/unit/life/player_life), which the
    /// client checks a press against (`cast.dead_player`).
    dead: Bool,
    /// The crowd-control states other units' strikes hold on the player
    /// (genesis_prime/unit/life/player_control `states`), which a press's caster conditions
    /// are checked against beside `State.restrictions`, the states the player's own casts
    /// hold (`cast_cost.restricted`). A cast in progress is not read here: the client ends
    /// none when a state takes hold (`cast.cc_state_lands`).
    held: List(CrowdControlState),
    /// The player's class resource (genesis_prime/shared/spell/class_resource), which a
    /// press's costs and requirements are checked against and paid from, and whose
    /// slots are the vitals 5 to 11 of a prerequisite.
    resources: Resources,
    /// Whether a creature holds the player on its threat list
    /// (genesis_prime/unit/life/player_life), which a type 28 prerequisite reads.
    in_combat: Bool,
    /// The player's health (Vital 1) and shield (Vital 3), by Vital id, which a
    /// type 71 or 73 prerequisite reads beside the class resource's slots.
    life_vitals: Dict(Int, prerequisite.Vital),
    /// The player's faction and base faction, the two faction fields of its 0x262, which
    /// the type 4 and 250 prerequisites read.
    factions: prerequisite.Factions,
    /// What a damage or heal formula reads of the player: its level and its Assault
    /// and Support Rating (genesis_prime/shared/combat/damage).
    stats: damage.Attacker,
    /// The player's health and shield with their maxima, which a heal's formula reads
    /// (genesis_prime/shared/combat/damage `value_on_caster`).
    vitals: damage.Vitals,
    /// The two heal multipliers and the shield conversion a heal of the player's own
    /// vital reads of it, with which the go works out the amount and overheal it tells
    /// the client (genesis_prime/unit/life/heal_split).
    heal_scaling: heal_split.Scaling,
    /// The chance of a critical heal and its severity, from the player's critical
    /// properties (genesis_prime/shared/combat/rating `critical_of`).
    critical: rating.Critical,
    /// The chance of a multi-heal and the size of the extra heal, from the player's
    /// multi-hit properties (genesis_prime/shared/combat/rating `multi_hit_of`).
    multi_hit: rating.MultiHit,
    /// A snapshot of the player's quest log, which the quest conditions of a prerequisite
    /// (types 6, 68, 43 and 22 to 36) read: the client reads the checking player's own log.
    quests: QuestView,
    /// The recipes the player holds (TradeskillSchematic2 ids), which an item that teaches
    /// only recipes it holds is refused against.
    schematics: Set(Int),
    /// The mounts, vanity pets and riding licences the player has collected: a press of a bag
    /// index from 256 names a mount or a pet.
    collected: List(ability_book.Collected),
    /// The player's race, class, path, gender, level, World and zones, which the
    /// prerequisite types on the player (1, 2, 3, 10, 26, 39, 52 and 109) read.
    player: prerequisite.Player,
    /// What the player holds of its own, which the prerequisite types on the player's
    /// items (13, 14 and 246), ability book (214) and world difficulty (143) read.
    checker: prerequisite.Checker,
    /// Whether the player holds a bind point: the Recall frame shows its button, and the
    /// client sends a press of the Recall Ability item, only then (`lua.RecallFrame`).
    bind_held: Bool,
    /// The word of movement state flags the player's client last sent (the last kind 24 of its
    /// movement frames), which the caster's subject holds for types 86 and 87.
    state_flags: Int,
    /// The charge data of the Spell4 row an ability base is held at, which the row's
    /// columns abilityChargeCount, abilityRechargeTime and abilityRechargeCount give (none
    /// for a row with none and a base with no row): the tier the player holds decides it, as
    /// it does for the client (`ability_charges.at_tier`).
    charges_of: fn(Spell4BaseId) -> Option(ability_charges.Charges),
    /// The goals of the public events the player is told of, which the prerequisite types 118
    /// and 119 read.
    goals: goals.Goals,
    /// Where the player stands and the units its client holds, which a prerequisite of type
    /// 31 reads: held for a press, `None` for every other caster, whose conditions of the
    /// type are not read.
    surroundings: Option(prerequisite.Surroundings),
  )
}

/// What a caster's spell changes on the caster itself, which starts after the effect's
/// delay: the payload of `CasterChangeStarts` and `Due.ModifierStart`. A change that ends
/// has its end tied to its source alone (`CasterChangeEnds`, `Due.ModifierEnd`), which
/// each owner of a change takes by its source and ignores when it holds none; a shield
/// heal has no end.
pub type CasterChange {
  /// A property modifier (a UnitPropertyModifier or UnitPropertyConversion effect) or an
  /// absorb pool (an Absorption effect): the connection applies it to the player's
  /// properties (genesis_prime/shared/unit/unit_properties `apply`) or gives the player's life
  /// a pool of `amount` that takes the damage types of `mask` (bit 1 Physical, 2 Tech, 4
  /// Magic) before its shield and health (genesis_prime/unit/life/player_life
  /// `absorb_started`). A pool's amount is worked out at the go from the caster's stats,
  /// as a heal's is, and it lasts until its end or it is used up
  /// (`Spell4Effects.effectType.29`). The same two changes are what a caster tells
  /// another player (genesis_prime/unit/sight/held_changes `PlayerChangeStarts`).
  HeldChange(change: player_change.Change)
  /// A disguise (a DisguiseOutfit effect): the connection starts it on the player's look,
  /// writes the slots that changed to the player's client and tells its viewers
  /// (genesis_prime/shared/item/look `start`). It ends with the modifiers' own end,
  /// `CasterChangeEnds`.
  Look(disguise: look.Disguise)
  /// A heal (a Heal or HealShields effect, or what a Transference effect pays back): the
  /// connection raises the player's `vital` by `amount`, the formula's value worked out at the
  /// go or a drain's share of the damage dealt, and the life applies the heal multipliers and
  /// the shield conversion to it and caps each vital at its maximum
  /// (genesis_prime/unit/life/player_life `healed`); the go's 0x7f4, or a drain's 0x247, shows
  /// the result of the same split (genesis_prime/unit/life/heal_split). `critical` is whether the heal rolled
  /// a critical, whose severity `amount` already holds. `multi` is the extra heal of a
  /// multi-heal, which the life raises with it.
  Heal(
    vital: effect_kind.Vital,
    amount: Int,
    critical: Bool,
    multi: Option(MultiHeal),
  )
}

/// How the damage or healing of a spell came to its unit: by a go of the spell, or by a
/// tick of one of its periodic rows.
pub type Application {
  Direct
  Periodic
}

/// The extra heal of a multi-heal: the formula's `amount` of it, before the heal
/// multipliers, and how the heal it comes with was applied.
pub type MultiHeal {
  MultiHeal(amount: Int, application: Application)
}

/// What the rule asks the connection to do, in order.
pub type Effect {
  /// Write a message to the caster's client.
  Send(frame: Frame)
  /// Write a 0x247 combat log entry of this kind about this unit to the caster's client, unless
  /// the caster's combat log options hide it (genesis_prime/unit/combat_log_options).
  SendLogged(frame: Frame, kind: Int, unit_id: Int)
  /// Tell the news of a cast to the map once, which relays it to each player whose relation
  /// with the caster relays (`map_message.PlayerBroadcast`).
  Broadcast(news: News)
  StartTimer(timer: TimerId, after_ms: Int)
  CancelTimer(timer: TimerId)
  Log(level: LogLevel, text: String)
  /// A go is asked: the connection selects its targets, strikes them
  /// (genesis_prime/unit/spell/strike) and, when the round closes, answers with `cast.went`.
  /// The go's 0x7f4 waits for that answer.
  Strike(asked: GoAsked)
  /// A tick of a periodic damage row is due on a unit: the connection strikes it
  /// (genesis_prime/unit/spell/strike `begin_tick`) and, when the round closes, answers with
  /// `cast.ticked`. The tick's 0x7f8 waits for that answer.
  TickStrike(asked: TickAsked)
  /// A tick of a periodic Proxy aimed at the area is due: the connection selects the units
  /// inside the area as the picture shows them now (genesis_prime/unit/spell/strike
  /// `select_proxy_tick`) and answers in the same input with `cast.proxy_tick_units_found`,
  /// which starts the child on each. Nothing waits for a creature, so the answer is the
  /// effect's own result.
  FindProxyTickUnits(asked: ProxyTickAsked)
  /// A field is looked at again: the connection selects the units inside its area as the
  /// picture shows them now (genesis_prime/unit/spell/strike `select_field`) and answers in
  /// the same input with `cast.field_looked`.
  FindFieldUnits(asked: FieldAsked)
  /// A cast's costs are taken from the caster's class resource, at its first go, or
  /// at the accept of a spell that goes at once (genesis_prime/shared/spell/class_resource
  /// `pay`).
  Pay(payments: List(Payment))
  /// A go's resource gains are given to the caster's class resource
  /// (genesis_prime/shared/spell/class_resource `gain`). `fired` says the cast belongs to a proc's
  /// result (`Live.fired`), so the move of the resource raises no event
  /// (`ResourceMoved.fired`).
  Gain(gains: List(class_resource.Gain), fired: Bool)
  /// A change of the caster's spell on the caster itself starts: the connection applies a
  /// property modifier to the player's properties and tells its client and its viewers
  /// the entries that changed (genesis_prime/shared/unit/unit_properties `apply`), and raises
  /// the health or shield for a heal (genesis_prime/unit/life/player_life `healed`) and gives
  /// the life an absorb pool for an `Absorb` (genesis_prime/unit/life/player_life `absorb_started`).
  CasterChangeStarts(source: unit_properties.Source, change: CasterChange)
  /// A change of the caster's spell ends, or is told ended for a source the connection may
  /// hold nothing for: it is told by source alone to each owner of a caster change, the
  /// properties (`unit_properties.remove`), the look (`look.end`) and the life
  /// (`player_life.absorb_ended`), and an owner that holds nothing for the source changes
  /// nothing. A source names one cast and one Spell4Effects row, so at most one owner holds it.
  CasterChangeEnds(source: unit_properties.Source)
  /// An absorb pool or a property modifier of the caster's spell starts on another player
  /// the press named, at the go: the connection tells that player's connection for the
  /// stay `address` names (genesis_prime/unit/sight/held_changes `PlayerChangeStarts`), which
  /// applies it as its own cast's change of that kind is applied and holds it for the
  /// caster. `sight` says whether it outlives the caster's sight. `spell4_id` is the spell
  /// of the cast that holds the change and `effect` the row's effect as a create lists it
  /// (its start is the go's own monotonic time), so the player can list the cast to a
  /// viewer that comes into its sight.
  OtherPlayerChangeStarts(
    address: PlayerAddress,
    source: unit_properties.Source,
    change: player_change.Told,
    sight: player_change.Sight,
    spell4_id: Spell4Id,
    effect: unit_casts.HeldEffect,
  )
  /// The change of `source` the caster's spell put on another player ends: the node's end,
  /// a removal of the cast, its push off, the caster's death or its leaving. The connection
  /// tells that player's connection for the stay `address` names
  /// (genesis_prime/unit/sight/held_changes `PlayerChangeEnds`), which takes it off when it holds
  /// the source for the caster.
  OtherPlayerChangeEnds(address: PlayerAddress, source: unit_properties.Source)
  /// The go of the cast `cast_id` has told the player at `address` each change it lands on
  /// that player (`OtherPlayerChangeStarts`), one tell per cast and player after the last:
  /// the connection tells that player's connection for the stay `address` names
  /// (genesis_prime/unit/sight/held_changes `PlayerCastWent`), which holds the cast in its ledger
  /// and tells its viewers that it holds it, each of which writes the start only when its
  /// own ledger holds the cast in no state.
  OtherPlayerCastWent(address: PlayerAddress, cast_id: Int)
  /// A property modifier of the caster's spell starts on the creature `unit_id` whose
  /// life the go struck (`HitCreature`): the connection tells the creature through its map
  /// (genesis_prime/map/relay `ModifierStarts`), which applies it to its own
  /// properties and tells its viewers the entries that changed. A creature of another
  /// life drops it (the map or the registry finds none at that address), and so does one
  /// that lies dead.
  TargetChangeStarts(
    unit_id: Int,
    life: Int,
    source: unit_properties.Source,
    modifier: unit_properties.Modifier,
  )
  /// The ForcedMove row of the caster's spell throws the creature `unit_id` whose life the
  /// go struck (`HitCreature`): the connection draws the two fractions of `forced_move.Draws`
  /// from its seed, takes the player's place now and race radius as the
  /// `forced_move.Reference` and tells the creature through its map (genesis_prime/map/relay
  /// `Thrown`). A creature of another life drops it, and so does one that lies dead.
  ForcedMoveStarts(unit_id: Int, life: Int, move: forced_move.Move)
  /// The DespawnUnit row of the caster's spell removes the creature `unit_id` whose life the
  /// go struck (`HitCreature`), `delay_ms` after `went_at_ms`, the monotonic time of the go.
  /// The connection tells the creature through its map
  /// (genesis_prime/map/relay `Despawn`), which owns the delay, so the caster's
  /// leaving or dying changes nothing. A creature of another life drops it, and so does one
  /// that lies dead or is already gone.
  CreatureDespawns(unit_id: Int, life: Int, went_at_ms: Int, delay_ms: Int)
  /// A row of an activate spell ends the unit the cast used, `delay_ms` after `went_at_ms`,
  /// the monotonic time of the cast's last go: a DespawnUnit row removes it, a damage row that
  /// takes all its health kills it (`end`). The connection tells the creature through its map
  /// when its picture shows the unit a living creature, since the activate cast strikes no unit
  /// that names its life.
  UsedUnitDespawns(
    unit_id: Int,
    went_at_ms: Int,
    delay_ms: Int,
    end: activate.UsedUnitEnd,
  )
  /// The UnitStateSet rows of the caster's spell hold their states on the creature `unit_id`
  /// whose life the go struck, each from `went_at_ms`, the monotonic time of the go, plus its
  /// delay for its duration (`HitCreature`). `rows` are the go's rows for
  /// the creature in row order. The connection tells the creature through its map
  /// (genesis_prime/map/relay `UnitStates`), which owns the end of each state, so
  /// the caster's leaving or dying changes nothing. A creature of another life drops it, and
  /// so does one that lies dead or is already gone.
  CreatureHoldsUnitStates(
    unit_id: Int,
    life: Int,
    went_at_ms: Int,
    rows: List(unit_state.Row),
  )
  /// A property modifier the caster's spell started on the creature `unit_id` ends: the
  /// node's end, a removal of the cast, its push off or the caster's death. A creature
  /// that holds nothing for the source changes nothing.
  TargetChangeEnds(unit_id: Int, life: Int, source: unit_properties.Source)
  /// The cast `cast_id` no longer holds a node on the creature `unit_id` of `life` that
  /// holds the crowd-control states its strike landed: the node was pushed off by a later
  /// cast of the same stack. The connection tells the creature, which ends each state of
  /// that cast and caster with its 0x880 (`cc_state.end`: only a 0x880 ends a state).
  CreatureControlsEnd(unit_id: Int, life: Int, cast_id: Int)
  /// The caster entered or left stealth, the last effect of the input that moved it:
  /// the connection writes 0x8f5 to the caster's client and tells each viewer
  /// (`opcode.0x8f5`, genesis_prime/platform/client_connection `Stealth`).
  StealthChanged(stealthed: Bool)
  /// The last go of an activate cast: the player activated the creature or static object
  /// `unit_id`, of the Creature2 row `creature_id`, which lived when the press started the
  /// cast or did not (`alive_at_press`). The cast is an item's when `by_item`, the
  /// creature's own activate cast otherwise; `cast_id` is that cast, none for the use of a unit
  /// with no activate spell, which casts nothing. An item's cast of a spell with no Activate row
  /// raises none: the Activate effect is what makes a use.
  Activated(
    unit_id: Int,
    creature_id: Int,
    alive_at_press: Bool,
    by_item: Bool,
    cast_id: Option(Int),
  )
  /// The last go of a bind cast (`cast.bind`): the player answered the Transmat Terminal's
  /// prompt yes (`opcode.0x805`), so the bind point `bind_point_id` is to be the character's
  /// own. The connection asks the character rule to save it, which tells the client
  /// (`opcode.0x16d`).
  Bound(bind_point_id: Int)
  /// The last go of a cast a press started that the character carries out
  /// (`spell/casting.completed`): a recall (`opcode.0x831`, the Recall frame's button), whose
  /// time out moves the player where its action says; a craft (`opcode.0x852`), whose time out
  /// takes the materials and gives the item; or a rapid transport (`opcode.0x141`), whose time
  /// out takes the fare and moves the player to the node. A craft that ends before its last go
  /// raises none and tells the client the result 0x853 with pass 0 itself. The connection turns
  /// `from` into the character's message (`spell/casting`).
  Completed(from: PressedFrom)
  /// What happened to the grid finish cast, for the character.
  FinishTold(cast: craft_spell.FinishCast)
  /// The first go of a cast of a quest button's spell (`cast.shortcut`), by its Spell4 id, and
  /// the unit the press aimed it at: none for a spell that takes the caster.
  ShortcutCast(spell4_id: Int, target: Option(PressedAt))
  /// The QuestAdvanceObjective rows of the caster's spell applied: the connection advances the
  /// player's quest objectives (genesis_prime/character/quest/quest_advance), skipping each one the cast's
  /// own use or cast (`with`) counts, which is raised before this effect in the same go.
  QuestAdvanced(advances: List(objective_advance.Advance), with: AdvanceWith)
  /// A summon of the caster is out (genesis_prime/shared/spell/summon).
  SummonMade(summon: summon.Summon)
  /// A summon of the caster is over.
  SummonGone(summon: summon.Summon)
  /// The caster's ride is on (genesis_prime/shared/spell/ride).
  RideBoarded(ride: ride.Ride)
  /// The caster's ride is over.
  RideLeft(ride: ride.Ride)
}

/// The use or cast a QuestAdvanceObjective row was applied with, which counts the objectives
/// it names itself (genesis_prime/character/quest/quest_advance): the activate cast of the unit, as
/// `Activated` raises it, or the quest button's cast, as `ShortcutCast` raises it, or none for
/// a cast that raises neither.
pub type AdvanceWith {
  WithUse(
    unit_id: Int,
    creature_id: Int,
    spawn_id: SpawnId,
    /// The unit's bit in a checklist objective of the player's quest (`Spawn.checklist_index`),
    /// read when the press was taken, or -1 for a unit that holds none.
    checklist_index: Int,
    alive_at_press: Bool,
    by_item: Bool,
  )
  WithCast(spell4_id: Int, target: Option(PressedAt))
  WithNothing
}

/// The unit a press of a quest button's spell aimed it at (`opcode.0x9d`).
pub type PressedAt {
  PressedAt(
    unit_id: Int,
    /// Whether the unit lived when the press started the cast. The client cancels the cast
    /// only when its target dies during it (`SetUnitDeathState` 0x14045e740), so a cast at
    /// a unit that died is not counted.
    alive_at_press: Bool,
  )
}

/// A go of a live cast that waits for its targets: which cast and phase, the spell,
/// the cast's primary target, which a child cast on a struck unit holds as that
/// unit and any other cast as its caster, and the points the cast spent above its
/// base cost, which choose the effects the go strikes with
/// (genesis_prime/shared/spell/spend); none for a cast that spends no more than its cost; and the
/// pose the cast started at, which a row the client holds at the start is struck at
/// (genesis_prime/shared/combat/area `centre_of`), and whether the cast is fired (`Live.fired`), so a go
/// answered after the client ended the cast is muted as its cast was.
pub type GoAsked {
  GoAsked(
    cast_id: Int,
    phase: Int,
    spell4_id: Spell4Id,
    primary_target: Int,
    spent: Option(Int),
    started_at: area.Pose,
    fired: Bool,
  )
}

/// A tick of a periodic damage or heal row that waits for its unit's answer: which cast,
/// spell and row, the unit (a creature in the life the go struck, or a player, whose life is
/// 0), which go of the cast on the unit started the schedule (counted from 1: a later go
/// starts it again), which tick of that schedule, and what the tick asks of the unit.
pub type TickAsked {
  TickAsked(
    cast_id: Int,
    spell4_id: Spell4Id,
    effect_id: Spell4EffectsId,
    unit_id: Int,
    life: Int,
    go: Int,
    tick: Int,
    what: TickAsk,
  )
}

/// What a tick asks of the unit it lands on: a creature is struck with the row's blow
/// alone, and a player is told the heal row, whose amount the caster's connection works out
/// when it asks (genesis_prime/unit/spell/strike `begin_tick`).
pub type TickAsk {
  StrikeWithBlow(blow: spell_area.DamageEffect)
  TellHeal(
    vital: effect_kind.Vital,
    formula: damage.Formula,
    passed_in: Option(Float),
  )
}

/// A look of a field that waits for the units inside its area: which cast and spell, the
/// phase of its go, its primary target, the pose it started at and the pose the target stood
/// in at the go, as a `ProxyTickAsked` has them.
pub type FieldAsked {
  FieldAsked(
    cast_id: Int,
    spell4_id: Spell4Id,
    phase: Int,
    primary_target: Int,
    started_at: area.Pose,
    primary_pose: Option(area.Pose),
  )
}

/// A tick of a periodic Proxy aimed at the area that waits for the units inside the area:
/// which cast, which holder spell and row, the phase of the go that armed the row, the unit
/// the row ticks on (the primary target whose node ends it), the pose the cast started at
/// and the pose that unit stood in at the go (none for the caster, or a unit the picture did
/// not show), which go of the cast on the unit armed the row (counted from 1) and which tick of
/// its schedule.
pub type ProxyTickAsked {
  ProxyTickAsked(
    cast_id: Int,
    spell4_id: Spell4Id,
    effect_id: Spell4EffectsId,
    phase: Int,
    primary_target: Int,
    started_at: area.Pose,
    primary_pose: Option(area.Pose),
    go: Int,
    tick: Int,
  )
}

/// A unit a go names, from the round that closed (genesis_prime/unit/spell/strike).
pub type Struck {
  /// The unit is named in the 0x7f4 with the damage that landed on it, which is
  /// none for a spell that only selects it (Crush's first spell), and the
  /// crowd-control states it took, each listed as an effect of the go with the
  /// instance id its tell gave (genesis_prime/shared/combat/strike_tell `Landed`).
  Hit(
    unit_id: Int,
    unit: HitUnit,
    descriptions: List(hit.Description),
    controls: List(strike_tell.ControlLanded),
    /// The interrupt armor the strike took off the unit, which the go's combat log
    /// shows (genesis_prime/shared/combat/strike_tell `Landed`).
    armor_removed: Int,
    /// The periodic damage rows of the go whose aim reaches the unit: the go lists each
    /// with a bit result, and each ticks on the unit (`cast.ticked`).
    ticking: List(spell_area.TickingDamage),
  )
  /// The unit deflected the strike: an entry of the 0x7fb, no description and no
  /// child (`opcode.0x7fb`).
  Deflected(unit_id: Int)
  /// The creature took no damage from the strike's blows because it is guarded
  /// (genesis_prime/unit/creature/creature_guard): named in the 0x7f4 as a `Hit` with no
  /// description, with the states it took, and followed by a combat log entry of type 18
  /// for the striker (`opcode.0x247.immunity`).
  Immune(
    unit_id: Int,
    unit: HitUnit,
    controls: List(strike_tell.ControlLanded),
    armor_removed: Int,
    /// The periodic damage rows of the go whose aim reaches the unit, as on a `Hit`:
    /// an immune unit is still ticked, since the guard may end.
    ticking: List(spell_area.TickingDamage),
  )
}

/// What kind of unit a `Hit` names.
pub type HitUnit {
  /// A creature a player's go struck, in the life the go aimed at
  /// (genesis_prime/unit/spell/strike `Aimed`): a property modifier the go starts on it is told
  /// for that life (`TargetChangeStarts`), and its view is told to that life
  /// (`lasting.StruckCreature`).
  HitCreature(life: Int)
  /// A player, or a unit a Soldier event defends, that a creature's attack struck
  /// (genesis_prime/unit/creature/creature_fight), or the
  /// caster's duel opponent that its go struck (genesis_prime/unit/spell/strike
  /// `foe_answered`): no ally, so no change of the cast, no proc and no drain reaches it.
  HitPlayer
  /// A player another player's cast healed (genesis_prime/unit/spell/strike `player_answered`):
  /// the heal rows it applied itself, each with the split of its amount (`HealLanded`).
  HitOtherPlayer(heals: List(strike_tell.HealLanded))
  /// The caster itself, counted by the go's area (genesis_prime/shared/spell/spell_area
  /// `counts_caster`) or newly holding a field (genesis_prime/unit/cast/cast `field_given`): the
  /// heal rows the area alone reaches it by, none for a field, which the strike let through past
  /// the caster gates and the caster's own target gates. The go works out and applies each
  /// itself (genesis_prime/unit/cast/heal `healed_on`) and gates none of them again.
  HitCaster(heals: List(Spell4EffectsId))
}

/// A property modifier a cast started on a creature: the creature's unit, the life
/// the go struck, and the modifier's source. Each end of the cast's node on that unit
/// tells it ended (`TargetChangeEnds`).
pub type OnCreature {
  OnCreature(unit_id: Int, life: Int, source: unit_properties.Source)
}

/// A change a cast holds on a unit other than its caster, kept until an end of the cast's
/// node on that unit (`State.on_units`): a creature's property modifier, or an absorb pool
/// or property modifier on another player. A change on a player keeps the address the go
/// told it by, which its end is told by whether or not the caster still sees the player,
/// and the spell, stack and time of the go, which a later cast of the same stack that finds
/// no node of this one to push off ends it by (`lasting.own_pushed_off`).
pub type OnUnit {
  HeldOnCreature(creature: OnCreature)
  HeldOnPlayer(
    source: unit_properties.Source,
    address: PlayerAddress,
    sight: player_change.Sight,
    spell4_id: Spell4Id,
    stack: lasting.Stack,
    started_ms: Int,
  )
}

/// The unit a held change is on.
pub fn held_unit_id(on on: OnUnit) -> Int {
  case on {
    HeldOnCreature(creature:) -> creature.unit_id
    HeldOnPlayer(address:, ..) -> address.unit_id
  }
}

/// The spell of the change the cast of `source` holds on the player `unit_id` for `source`:
/// the record the end timer and the end paths keep in step with the cast's entry for that
/// player, and it is there when the cast is neither live nor lingering. `Error` when no such
/// change is held.
pub fn held_spell_on_player(
  cast cast: State,
  source source: unit_properties.Source,
  unit_id unit_id: Int,
) -> Result(Spell4Id, Nil) {
  result.try(dict.get(cast.on_units, source.cast_id), fn(held) {
    list.find_map(held, fn(on) {
      case on {
        HeldOnPlayer(source: held_source, address:, spell4_id:, ..)
          if held_source == source && address.unit_id == unit_id
        -> Ok(spell4_id)
        _ -> Error(Nil)
      }
    })
  })
}

/// Whether a cast holds a change of the spell `spell4_id` on the player `unit_id`.
pub fn holds_spell_on_player(
  cast cast: State,
  unit_id unit_id: Int,
  spell4_id spell4_id: Spell4Id,
) -> Bool {
  list.any(dict.values(cast.on_units), fn(held) {
    list.any(held, fn(on) {
      case on {
        HeldOnPlayer(address:, spell4_id: held_spell, ..) ->
          address.unit_id == unit_id && held_spell == spell4_id
        HeldOnCreature(..) -> False
      }
    })
  })
}

/// The source of a held change.
pub fn held_source(on on: OnUnit) -> unit_properties.Source {
  case on {
    HeldOnCreature(creature:) -> creature.source
    HeldOnPlayer(source:, ..) -> source
  }
}

/// What ends a held change: `TargetChangeEnds` for a creature's, `OtherPlayerChangeEnds`
/// for a player's. Every end of a node, and the caster's leaving, maps its entries through
/// this one function.
pub fn unit_end_told(on on: OnUnit) -> Effect {
  case on {
    HeldOnCreature(creature:) ->
      TargetChangeEnds(
        unit_id: creature.unit_id,
        life: creature.life,
        source: creature.source,
      )
    HeldOnPlayer(source:, address:, ..) ->
      OtherPlayerChangeEnds(address:, source:)
  }
}

/// Why the client's message is refused: it ends the connection, because the
/// client's own code never sends it.
pub type Refusal {
  /// A 0x9a, 0x97 or 0x9d with the client's cast id 0, which its counter never gives
  /// (`opcode.0x9a`, `opcode.0x97`, `opcode.0x9d`).
  NoClientCastId
  /// A 0x831 whose action is none of the 1, 2 and 3 the client sends (`opcode.0x831`).
  UnknownRecallAction(action: Int)
  /// A 0x801 whose reason and bit are none the client sends together
  /// (`opcode.0x801`).
  UnknownCancel(reason: Int, bit: Int)
  /// A 0x805 whose result is none of the 0, 1, 2 and 3 the client sends
  /// (`opcode.0x805.fields`).
  UnknownAnswer(result: Int)
  /// A 0x805 for a live cast that is not waiting for an interaction's answer: not an
  /// activate cast of castMethod 5, or one already answered (`opcode.0x805.fields`,
  /// `csi.ends`).
  NoInteractionWaits(cast_id: Int)
  /// A 0x805 whose third field is not the waiting cast's Spell4Base id plus 1
  /// (`opcode.0x805.fields`).
  WrongAnswerSpell(cast_id: Int, sent: Int, expected: Int)
  /// A 0x943 for an item that has no spell: the client answers such a use itself and
  /// sends nothing (UseItem `0x1403998e0`).
  NoItemSpell
  /// A 0x943 whose second item is not the one the client sends for the item's spell
  /// (StartItemUseCast `0x140398cc0`).
  NotSentByClient
  /// A 0x141 whose node has no TaxiNode row or no WorldLocation2 row, which the client's
  /// node list never holds (`opcode.0x141`).
  UnknownTransportNode(node_id: Int)
}

/// A blow of a Transference row that landed: the unit it struck, the row's delay, what its
/// description says and the row's `Drain`.
pub type Dealt {
  Dealt(
    unit_id: Int,
    delay_ms: Int,
    damage: SpellDamageDescription,
    drain: spell_plan.Drain,
  )
}

/// What a timer of the rule is for, which `State` keeps by the timer's id.
pub type Due {
  /// The drains of a go of the cast `cast_id` whose rows wait for their delay: what was dealt,
  /// whether the cast was fired and the spell the heal's events name, since the cast can be gone.
  /// Neither the cast's end, the struck unit's death nor the caster's cancels it.
  DrainDue(
    cast_id: Int,
    spell: proc_event.EventSpell,
    dealt: List(Dealt),
    fired: Bool,
  )
  /// The go of phase `phase` of the live cast `cast_id`.
  Go(cast_id: Int, phase: Int)
  /// The live channel `cast_id`'s finish timer: the channel ends at the later of
  /// this timer and the close of its last go's strike round, since the client
  /// expects all of a channel's gos before its 0x7fe (`cast.channel_sequence`).
  Finish(cast_id: Int)
  /// The child cast of `proxy` starts: with the pressed spell as its root and the
  /// spell whose Proxy fired as its parent, which need not be live.
  StartChild(
    root: Spell4Id,
    parent: Spell4Id,
    primary_target: Int,
    named_player: Option(Int),
    named_creature: Option(Int),
    proxy: Proxy,
    counted_with: AdvanceWith,
    from: Option(PressedFrom),
    fired: Bool,
    placed: Option(Place),
  )
  /// The earliest node of the lingering cast `cast_id` ends: its units' 0x811, or
  /// the finish when no node is left.
  NodesEnd(cast_id: Int)
  /// The lingering field `cast_id` is looked at again, or ends.
  FieldLook(cast_id: Int)
  /// The crowd-control state `state` the cast `spell4_id` put on the unit `unit_id`
  /// ends on the creature: the caster's combat log gets its end entry.
  StateEnd(spell4_id: Spell4Id, unit_id: Int, state: CrowdControlState)
  /// The change of the caster `source` names starts, after its delay.
  ModifierStart(source: unit_properties.Source, change: CasterChange)
  /// The property modifier `on` names starts on its creature, after its delay.
  TargetModifierStart(on: OnCreature, modifier: unit_properties.Modifier)
  /// The ForcedMove row `on` names throws its creature, after its delay: it becomes
  /// `ForcedMoveStarts`. The end of the cast's node on the creature cancels it.
  ForcedMoveStart(on: OnCreature, move: forced_move.Move)
  /// The property modifier `source` ends, after its duration.
  ModifierEnd(source: unit_properties.Source)
  /// The change of `source` the cast holds on the other player `unit_id` ends, after its
  /// delay and duration: a change that outlives the caster's sight has no node of the cast
  /// to end it once the caster has lost sight of the player.
  PlayerChangeEnd(unit_id: Int, source: unit_properties.Source)
  /// The crowd-control state the caster holds on itself from the effect `source` names
  /// ends, after its delay and duration: the client never ends a state itself, so the
  /// server sends the 0x880 (`cast_control.restriction_ended`).
  RestrictionEnd(source: unit_properties.Source)
  /// The cooldown effect `source` takes effect, after its delay: it changes the
  /// running cooldowns and, when `kept`, the ones that start while it lasts.
  CooldownModifierStarts(
    source: unit_properties.Source,
    modifier: cooldown.Modifier,
    kept: Bool,
  )
  /// The cooldown effect `source` is no longer kept, after its lifetime.
  CooldownModifierEnds(source: unit_properties.Source)
  /// The Proc row `row`, held by `source`, fired for an event of its holder `delay_ms`
  /// ago (`proc.Fires`): its spell is cast at the unit `at`. The fire was counted at the
  /// event. The end of the holder's node cancels it.
  ProcDue(source: unit_properties.Source, row: spell_plan.ProcRow, at: Int)
  /// The QuestAdvanceObjective rows of the go `advances` name apply, after their delay, with the
  /// use or cast of their cast: it becomes `QuestAdvanced`. Neither the cast's end nor the
  /// caster's death cancels it.
  QuestAdvanceDue(advances: List(objective_advance.Advance), with: AdvanceWith)
  /// The held press starts.
  StartHeld
  /// The ability the player holds down casts again: its cooldowns have ended.
  RepeatHeld
  /// The time of the RapidTap threshold of the ability `spell4_id` runs out.
  WindowEnd(spell4_id: Int)
  /// The ChargeRelease threshold of the ability `spell4_id` reaches the charge
  /// level `level`.
  ChargeLevel(spell4_id: Int, level: Int)
  /// A recharge step of the ability base `base` ends (`ability_charges.step_ended`), under the
  /// row of the tier held when it ends: the charges it gives back are told. It is the player's,
  /// not a cast's, so the caster's death leaves it running.
  ChargeStep(base: Spell4BaseId)
  /// Tick `tick` of the periodic row `effect_id` of the cast `cast_id` on the unit
  /// `unit_id` lands (genesis_prime/shared/spell/ticking `tick_at_ms`); only the next tick of a
  /// row on a unit is armed.
  Tick(cast_id: Int, effect_id: Spell4EffectsId, unit_id: Int, tick: Int)
}

/// A periodic row of a cast on one unit: the unit, and the Spell4Effects row.
pub opaque type TickKey {
  TickKey(unit_id: Int, effect_id: Spell4EffectsId)
}

/// The key of the periodic row `effect_id` on the unit `unit_id`.
pub fn tick_key(
  unit_id unit_id: Int,
  effect_id effect_id: Spell4EffectsId,
) -> TickKey {
  TickKey(unit_id:, effect_id:)
}

/// The unit the keyed row ticks on.
pub fn key_unit(key key: TickKey) -> Int {
  key.unit_id
}

/// The Spell4Effects row the key names.
pub fn key_effect(key key: TickKey) -> Spell4EffectsId {
  key.effect_id
}

/// The ticks of a periodic row on one unit: what each tick does, the row's schedule,
/// which go of the cast started it (counted from 1) and the monotonic time of that go,
/// which the schedule counts from, the last tick that fired (0 before the first), how
/// many tick rounds of the row on the unit are open (a damage tick's strike, or a Proxy
/// tick's search for the units inside its area), an earlier schedule's included, and the life
/// of the unit the go struck. A node whose unit has an open round is held past its end, so
/// the cast's 0x811 or 0x7fe follows the tick's 0x7f8 or its children.
pub opaque type Ticking {
  Ticking(
    kind: TickKind,
    schedule: ticking.Schedule,
    go: Int,
    from_ms: Int,
    tick: Int,
    open: Int,
    life: Int,
  )
}

/// The ticks of a row a go starts: no tick has fired, and `open` rounds of an earlier
/// schedule of the row on the unit are still open.
pub fn ticking_started(
  kind kind: TickKind,
  schedule schedule: ticking.Schedule,
  go go: Int,
  from_ms from_ms: Int,
  open open: Int,
  life life: Int,
) -> Ticking {
  Ticking(kind:, schedule:, go:, from_ms:, tick: 0, open:, life:)
}

/// What each tick of the row does.
pub fn ticking_kind(row row: Ticking) -> TickKind {
  row.kind
}

/// The row's schedule.
pub fn ticking_schedule(row row: Ticking) -> ticking.Schedule {
  row.schedule
}

/// Which go of the cast started the row, counted from 1.
pub fn ticking_go(row row: Ticking) -> Int {
  row.go
}

/// The monotonic time of the go the schedule counts from.
pub fn ticking_from_ms(row row: Ticking) -> Int {
  row.from_ms
}

/// The last tick that fired, 0 before the first.
pub fn ticking_tick(row row: Ticking) -> Int {
  row.tick
}

/// How many tick rounds of the row on the unit are open.
pub fn ticking_open(row row: Ticking) -> Int {
  row.open
}

/// The life of the unit the go struck.
pub fn ticking_life(row row: Ticking) -> Int {
  row.life
}

/// The row with tick `tick` fired.
pub fn with_tick(row row: Ticking, tick tick: Int) -> Ticking {
  Ticking(..row, tick:)
}

/// The row with tick `tick` fired and a tick round opened for it.
pub fn round_opened(row row: Ticking, tick tick: Int) -> Ticking {
  Ticking(..row, tick:, open: row.open + 1)
}

/// The row with a tick round closed; the count stays at 0 when none is open.
pub fn round_closed(row row: Ticking) -> Ticking {
  Ticking(..row, open: int.max(0, row.open - 1))
}

/// What a tick does: a damage row strikes its unit with its blow; a heal row heals the
/// caster's vital by its formula, read for the caster at the tick; a gain row gives the caster
/// its points of a resource slot; a Proxy row aimed at the
/// caster starts its spell as a child cast of the holder on the caster, and one aimed at the
/// area starts it on each unit inside the area at the tick, found around the pose the cast
/// started at (`started_at`) or, for an area fixed at its target, the pose the target stood
/// in at the go (`primary_pose`), in the area of the go's `phase`.
pub opaque type TickKind {
  DamageTick(blow: spell_area.DamageEffect)
  HealTick(
    vital: effect_kind.Vital,
    formula: damage.Formula,
    passed_in: Option(Float),
  )
  GainTick(gift: class_resource.Gain)
  ProxyTick(
    proxy: Proxy,
    phase: Int,
    started_at: area.Pose,
    primary_pose: Option(area.Pose),
  )
}

/// A tick that strikes its unit with `blow`.
pub fn damage_tick(blow blow: spell_area.DamageEffect) -> TickKind {
  DamageTick(blow:)
}

/// A tick that heals the caster's `vital` by `formula`, reading the passed-in value of the
/// item that started the cast when there is one.
pub fn heal_tick(
  vital vital: effect_kind.Vital,
  formula formula: damage.Formula,
  passed_in passed_in: Option(Float),
) -> TickKind {
  HealTick(vital:, formula:, passed_in:)
}

/// A tick that gives the caster `gift`, the points of a resource slot (`Gain`).
pub fn gain_tick(gift gift: class_resource.Gain) -> TickKind {
  GainTick(gift:)
}

/// A tick that starts the child cast of `proxy`: on the caster, or on each unit inside the
/// area, which is found around `started_at` or `primary_pose` in the area of `phase`.
pub fn proxy_tick(
  proxy proxy: Proxy,
  phase phase: Int,
  started_at started_at: area.Pose,
  primary_pose primary_pose: Option(area.Pose),
) -> TickKind {
  ProxyTick(proxy:, phase:, started_at:, primary_pose:)
}

/// What a tick of `kind` does: `damage` gets the blow, `heal` the vital, formula and
/// passed-in value, `gain` the gift and `proxy` the Proxy with the phase, start pose and primary target's
/// pose of its go. The one match over the kinds, so a new kind adds an
/// argument here and names each fold.
pub fn on_tick_kind(
  kind kind: TickKind,
  damage damage: fn(spell_area.DamageEffect) -> result,
  heal heal: fn(effect_kind.Vital, damage.Formula, Option(Float)) -> result,
  gain gain: fn(class_resource.Gain) -> result,
  proxy proxy: fn(Proxy, Int, area.Pose, Option(area.Pose)) -> result,
) -> result {
  case kind {
    DamageTick(blow:) -> damage(blow)
    HealTick(vital:, formula:, passed_in:) -> heal(vital, formula, passed_in)
    GainTick(gift:) -> gain(gift)
    ProxyTick(proxy: row, phase:, started_at:, primary_pose:) ->
      proxy(row, phase, started_at, primary_pose)
  }
}

/// A periodic row a go starts ticking on one unit: the unit and the life the go struck
/// (0 for the caster), the row, its schedule and what each tick does.
pub type TickingOn {
  TickingOn(
    unit_id: Int,
    life: Int,
    effect_id: Spell4EffectsId,
    schedule: ticking.Schedule,
    kind: TickKind,
  )
}

/// What a press resolved to when it came: the spell it casts, the ability that
/// was pressed, the bag ability the key names (the second spell of the 0x816 a first
/// press opens), which stage of the ability's open threshold it casts (none for the
/// ability's own spell), whether the spell is a Proxy of a press that has no threshold
/// time (cast as the press itself, so its own threshold opens), the unit the press names
/// as the cast's primary target, and the debug lines the resolve gave.
pub type Resolution {
  Resolution(
    spell: Spell,
    ability: Spell,
    bag_spell: Spell4Id,
    stage: Option(Int),
    proxied: Bool,
    primary_target: PressTarget,
    /// The point a 0x9b placed, judged and placed where the caster stands when the press
    /// is taken: at once, or at its release. None for every other press.
    point: Option(PlacedPoint),
    logs: List(Effect),
  )
}

/// The primary target of the cast a bag press starts, as its spell's targeting kind
/// judged the unit the press named (genesis_prime/unit/cast/press `at_a_unit`): the
/// caster, another player in the caster's sight (`Caster.players_in_sight`), or a creature
/// the picture shows. A cast placed on the ground (0x9b) is on the caster, a guess of this
/// project: the message names no unit.
pub type PressTarget {
  OnCaster
  OnPlayer(unit_id: Int)
  /// A creature the picture shows, as the press saw it: what the target checks of the
  /// client's `0x1403b2240` read of it. A press held, queued or released later is judged by
  /// this sight of it, not a new one.
  OnNamedCreature(unit_id: Int, seen: CreatureSeen)
}

/// The point a 0x9b press placed on the ground, as the client sent it.
pub type PlacedPoint {
  PlacedPoint(x: Float, y: Float, z: Float)
}

/// What the caster's picture showed of a creature when a press named it: whether it lives,
/// the crowd-control states it held and where it stood.
pub type CreatureSeen {
  CreatureSeen(
    alive: Bool,
    held: List(CrowdControlState),
    body: activate.Body,
    /// A harvest node the caster may not gather.
    barred: Bool,
  )
}

/// Why a press is refused before it starts a cast: the unit it names, or the spell.
pub type PressRefusal {
  /// The client's own refusal (`opcode.0x9d.target_checks`).
  PressRefused(result: cast_result.CastResult)
  /// The press is one the server does not build: refused, and logged once for the spell.
  PressNotBuilt(result: cast_result.CastResult, why: String)
}

/// What a cast is to its ability's threshold.
pub type Role {
  /// A child a Proxy, a proc fire or a periodic Proxy's tick started, or a cast the server
  /// starts of its own for no press (the level-up fanfare): no threshold is touched. It counts
  /// its QuestAdvanceObjective rows with the use or cast of the cast that started it,
  /// `counted_with` (none for a child a proc fire, a tick or the server started), and reads an
  /// item's passed-in value as the item's cast does: `from` is the item that pressed the cast
  /// that started it, its use or its worn spell (`handed_down`), none otherwise.
  /// `named_player` is the player the child is truly started on (`Live.named_player`), none for a
  /// child on a struck unit or on the caster as a stand-in. `named_creature` is the creature the
  /// child was started on when a bag press named that creature (`Live.named_creature`). `fired`
  /// says the cast belongs to a proc's result: the cast a proc fire starts and every Proxy child,
  /// tick child and delayed child below it. A fired cast raises no event for any proc (`cast_proc`
  /// module doc, the reading `Spell4Effects.effectType.14.chaining`).
  Child(
    counted_with: AdvanceWith,
    from: Option(PressedFrom),
    named_player: Option(Int),
    named_creature: Option(Int),
    fired: Bool,
  )
  /// The ability's own spell, which opens a threshold when its method has one.
  Base(ability: Spell, bag_spell: Spell4Id)
  /// The stage at `index` of the ability's open threshold.
  Stage(ability: Spell, index: Int)
  /// A standing spell (genesis_prime/unit/cast/cast `standing_changed`), which no press made: no
  /// threshold is touched, no global cooldown starts and it is never the current cast. `from`
  /// is the worn item whose equip spell it is, none for the innate passive, for the spell of
  /// a held AMP and for a level-scaled item (`Standing`).
  Passive(from: Option(PressedFrom))
  /// The activate cast of a unit the player right-clicked: no threshold is touched.
  Activation(activating: Activating, interaction: Interaction)
  /// The cast of a spell on its caster, from a quest button (`opcode.0x9d`) or an item's use
  /// (`opcode.0x943`): no threshold is touched. A quest button's first go counts the
  /// objective that holds the button, with the unit the press aimed it at when it takes one.
  Shortcut(
    interaction: Interaction,
    aimed: Option(PressedAt),
    from: PressedFrom,
  )
}

/// A spell the player's standing casts should hold, and what gives it.
pub type Standing {
  /// `from` holds the level the cast tells and the passed-in value its children read: of the
  /// worn item whose equip spell it is, of the rune or of the rune set; none for the innate
  /// passive, an AMP's spell and a level-scaled item, whose curve level the client builds from
  /// the wearer's.
  Standing(spell: Spell, from: Option(PressedFrom))
}

/// What identifies one standing cast: its spell and what it is pressed from, so the same
/// spell at another level is another cast, which tells its own level.
pub type StandingKey {
  StandingKey(spell4_id: Int, from: Option(PressedFrom))
}

/// What pressed a cast of a spell on its caster.
pub type PressedFrom {
  /// The button of a cast-a-spell objective: its first go raises `ShortcutCast`.
  QuestButton
  /// An item's use, which counts no objective. `item_level` is Item2.powerLevel, the level
  /// the cast's start tells (`opcode.0x7ff.caster_item_level`); `passed_in` is the
  /// passed-in value at that level (genesis_prime/unit/spell/passed_in_value), which the cast's
  /// heals and absorbs read in place of the player's own.
  Item(item_level: Int, passed_in: Float)
  /// A press of one of the Stuck window's recall buttons (`opcode.0x831`), or of the Recall
  /// frame's button, which presses the Recall Ability item's bag slot and recalls to the bind
  /// point (`RecallBind`): its last go raises `Completed` with the action, and the cast counts
  /// no objective.
  Recall(action: RecallAction)
  /// The pet bar's Go To, placed at `spot`: its last go raises `Completed`, which sends the
  /// bots there, and the cast counts no objective.
  GoTo(spot: Place)
  /// A press of the Escape House button, which presses the Escape House item's bag slot
  /// (`0x14077faa0`): its last go raises `Completed`, which places the player at its plot's
  /// arrival place, and the cast counts no objective.
  Escape
  /// A press of Craft at a station (`opcode.0x852`): its last go raises `Completed` with the
  /// station, the recipe and the count, and the cast counts no objective. A cast that ends
  /// before its last go tells the client the result 0x853 with pass 0. A circuit craft's start
  /// has no cast and raises the same `Completed` at once.
  Craft(station_unit_id: Int, schematic_id: Int, count: Int)
  /// A finish of a grid craft (`opcode.0x850`) or of a circuit craft (`opcode.0x84f`): the
  /// cast's events are told to the character, which holds the craft.
  GridFinish(client_cast_id: Int, station_unit_id: Int)
  /// A press of a rapid transport to a taxi node (`opcode.0x141`): its last go raises
  /// `Completed` with the ride, and the cast counts no objective. `client_cast_id` and
  /// `spell4_id` name the cast, so a last go the player cannot pay is refused to the client
  /// by the cast it numbered.
  RapidTransport(
    ride: rapid_transport.Ride,
    client_cast_id: Int,
    spell4_id: Int,
  )
}

/// The passed-in value the cast's heals and absorbs read in place of the caster's own: an
/// item's, for the item's cast and the children of it.
pub fn passed_in_of(live live: Live) -> Option(Float) {
  case live.pressed {
    Some(Item(passed_in:, ..)) -> Some(passed_in)
    _ -> None
  }
}

/// The unit a Proxy aimed at the primary target starts its child on: the player the press named,
/// else the creature it named, else the caster when it named neither.
pub fn named_unit(
  caster caster: Int,
  player player: Option(Int),
  creature creature: Option(Int),
) -> Int {
  option.or(player, creature) |> option.unwrap(caster)
}

/// What a child of this cast takes from what pressed it: an item's use, so the child's
/// heals read the item's value too; never a quest button, whose objective only the cast
/// itself counts, nor a recall or an escape, which holds no value for a child to read.
pub fn handed_down(live live: Live) -> Option(PressedFrom) {
  case live.pressed {
    Some(Item(..) as from) -> Some(from)
    _ -> None
  }
}

/// The unit an activate cast activates and what its go names on it.
pub type Activating {
  Activating(
    unit_id: Int,
    /// The Creature2 row of the unit.
    creature_id: Int,
    /// The spawn the unit stands at, which a quest objective remembers a use of it by.
    spawn_id: SpawnId,
    /// The unit's bit in a checklist objective of the player's quest (`Spawn.checklist_index`),
    /// read when the press was taken, or -1 for a unit that holds none.
    checklist_index: Int,
    /// Whether the unit lived at the press. The client cancels the cast only when its
    /// target dies during it (`SetUnitDeathState` 0x14045e740), not when the target was
    /// dead at the press.
    alive_at_press: Bool,
    /// Whether the cast is an item's (`cast.use_item`) and not the creature's own activate cast.
    by_item: Bool,
    /// The spell's Activate rows, which the go lists on the unit.
    effects: List(activate.ActivateEffect),
    /// The spell's DespawnUnit rows that remove the unit, which the last go tells.
    despawns: List(activate.UsedUnitDespawn),
    /// The BindPoint id the cast's last go binds the player at: the bind cast of a Transmat
    /// Terminal (`cast.bind`) names its own, any other activate cast none.
    bind_point_id: Option(Int),
  )
}

/// Where the client's interaction of an activate or shortcut cast stands: the go of a
/// castMethod 5 spell waits for the client's answer 1 (`opcode.0x805.fields`), which
/// sends it at once, and for the answer after the cast time when that has run first.
pub type Interaction {
  /// The spell is not of castMethod 5: its go waits for the cast time alone.
  NoInteraction
  /// The client's interaction has not answered 1 yet.
  AwaitingAnswer
  /// The client answered 1.
  AnswerSucceeded
}

/// A cast of the caster that has started and not finished.
pub type Live {
  Live(
    spell: Spell,
    /// The points the cast spent above its base cost, fixed at its accept; none for a
    /// spell with no spend and for a child a Proxy started.
    spent: Option(Int),
    /// The costs the accept checked and the cast's first go pays: empty once paid,
    /// for a cast whose accept paid them (`cast_cost.pays_at_accept`) and for a child.
    /// A channel's later gos pay its costs again without reserving them
    /// (`cast_cost.pulse_costs`).
    reserved: List(Payment),
    /// The spell the player pressed, the root of every child.
    root: Spell4Id,
    /// The spell whose Proxy started this one; none for the pressed spell.
    parent: Option(Spell4Id),
    primary_target: Int,
    /// The player named as the cast's primary target: another player a bag press named, or
    /// for a child the player it is truly started on, which a Proxy aimed at the caster, a
    /// tick of it, a proc aimed at its holder and a Proxy of a cast on the caster make the
    /// caster. A Proxy aimed at the primary target starts its child on this player, and a row
    /// of the cast aimed there lands on it (`cast_gate.modifier_applies`). None for a press at
    /// oneself, at a creature or on the ground, for a stage of a threshold, for a cast no bag
    /// press made (a quest button, an activation, a passive) and for a child that borrows the
    /// caster as a stand-in or starts on a struck unit.
    named_player: Option(Int),
    /// The creature a bag press named as the cast's primary target, and that a child started on
    /// that creature carries on: a Proxy aimed at the primary target starts its child on this
    /// creature. None unless a Targeted press named a creature the picture shows, and for a
    /// child started on the caster, on a player or on a struck unit.
    named_creature: Option(Int),
    /// The caster's pose when the cast started, or its placed point with the caster's yaw,
    /// which its 0x7fd or 0x7ff carries and the client stores once
    /// (`0x14053a210.held_position`).
    started_at: area.Pose,
    /// Where a cast placed on the ground is: the placed point, with the caster's world and
    /// yaw as they were when it started. A child of its Proxy takes it; a proc's cast does
    /// not. None for a cast that starts where its caster stands.
    placed: Option(Place),
    /// How many of its gos have been sent.
    gone: Int,
    /// How many of its gos have been asked: the pulse a channel's cost is paid at is
    /// decided when the go is asked, while `gone` moves when a round closes.
    goes_asked: Int,
    /// The monotonic time the cast started at, which its time left is counted from.
    started_ms: Int,
    /// The ability whose open threshold this cast is a stage of.
    stage_of: Option(Spell),
    /// Whether this cast's finish closes the ability's threshold: a release, and the
    /// last tap.
    closes_threshold: Bool,
    /// The nodes the cast's gos left on units, by unit id: a later go on the same
    /// unit sets its node again (`opcode.0x7f4.instance_count`).
    nodes: Dict(Int, lasting.Node),
    /// The unit the cast activates, for an activate cast.
    activation: Option(Activating),
    /// What the client's interaction has answered, for a spell of castMethod 5 that an
    /// activate or shortcut cast casts.
    interaction: Interaction,
    /// What pressed the cast, for a cast of a spell on its caster and for a child of an item's
    /// cast: a quest button's first go counts its objective, and an item's value is what the
    /// heals and absorbs read in place of the caster's own (`passed_in_of`).
    pressed: Option(PressedFrom),
    /// The unit a quest button's cast was aimed at, when it takes one.
    aimed: Option(PressedAt),
    /// The use or cast the cast's QuestAdvanceObjective rows count with: its own for an activate
    /// or quest button cast, the cast's that started it for a child.
    counted_with: AdvanceWith,
    /// The QuestAdvanceObjective and ModifyAbilityCharges rows an earlier go of the cast
    /// applied: such a row applies once per cast, at the first go that reaches it.
    rows_applied_once: Set(Spell4EffectsId),
    /// The units each Proxy that acts once on each ally (`spell_plan.acts_once_on_each_ally`)
    /// has started its child on, by the Proxy's row: a later go of the cast starts none on
    /// them again.
    allies_started: Set(#(Spell4EffectsId, Int)),
    /// Whether a channel's finish timer fired while a go's strike round was still open:
    /// the cast ends when its last go is written, which a round's deadline bounds
    /// (`opcode.0x7f4`: the client counts the gos before its 0x7fe, `cast.channel_sequence`).
    finish_due: Bool,
    /// Whether the cast's gos raise a landing of its spell for the holder's procs, by the role
    /// the cast started with (`cast_proc.role_lands_spell`).
    lands_spell: Bool,
    /// Whether the cast belongs to a proc's result (`Child.fired`): no input of it adds a
    /// pending event.
    fired: Bool,
    /// The periodic rows the cast's gos armed, by unit and row: each lasts while its
    /// unit's node does (`cast_tick.ticks_dropped`).
    ticking: Dict(TickKey, Ticking),
  )
}

/// A cast whose last go has gone and whose nodes still have life left: only its
/// 0x7fe waits until the last node ends, because the client ends no buff on time
/// (`cast.target_node_end`); every other step of its finish has run. `State` keeps it by cast id until a `NodesEnd` timer
/// ends its nodes, a removal takes them off, or the caster dies.
pub type Lingering {
  Lingering(
    spell: Spell,
    /// The spell the player pressed, as on its `Live` cast: the root of the children its
    /// periodic Proxies start.
    root: Spell4Id,
    /// The monotonic time the cast started at: a removal takes the oldest cast
    /// first, and the cast id wraps, so the age is this.
    started_ms: Int,
    /// The unit the cast was aimed at when it started, which its persistence reads.
    primary_target: Int,
    nodes: Dict(Int, lasting.Node),
    /// The periodic rows still ticking, as on its `Live` cast.
    ticking: Dict(TickKey, Ticking),
    /// What the children of the cast take from the item that pressed it (`handed_down` of its
    /// `Live` cast), so a quest button's is never kept.
    handed_down: Option(PressedFrom),
    /// The creature the cast's press named, as on its `Live` cast.
    named_creature: Option(Int),
    /// Whether the cast belongs to a proc's result, as on its `Live` cast.
    fired: Bool,
    /// Where the cast was placed, as on its `Live` cast.
    placed: Option(Place),
  )
}

/// A field the caster holds (genesis_prime/unit/cast/field), kept by its cast id until its
/// aura, if it has an end, or the cast ends, whether the cast is live or lingering.
pub type Field {
  Field(
    /// The cast as it went: what a unit that comes in later is given its rows from.
    live: Live,
    /// The phase of its go.
    phase: Int,
    /// The pose the primary target stood in at the go, none for the caster or for a unit the
    /// picture did not show: an area fixed at its target stays there.
    primary_pose: Option(area.Pose),
    /// The monotonic time the aura ends; none for a cast that never runs out.
    ends_ms: Option(Int),
    /// Whether the caster holds the followed rows now.
    holds_caster: Bool,
  )
}

/// An open threshold of one ability: the stage or charge level the next press
/// casts, the bag ability whose press opened it (the second spell of its 0x816, which a
/// press is matched against first), and the id of the base cast, which the client sends
/// back in a 0x801 (`opcode.0x816`).
pub type Threshold {
  Threshold(ability: Spell, bag_spell: Spell4Id, index: Int, cast_id: Int)
}

/// Where a press of a bag spell comes from: the client's 0x9a, which names its own cast id; a
/// held key's 0x4DB, which the server repeats until the key comes up; or the client's auto
/// attack (0xE3), which casts once. The last two carry no client cast id: the server mints the
/// cast id, no 0x7fd is written and a refusal carries the client cast id 0.
pub type PressOrigin {
  ClientCast(client_cast_id: Int)
  HeldKey
  AutoAttack
}

/// A press the client queued within 500 ms of a cooldown's end, or the server
/// queues within 500 ms of the end of the current cast.
pub type Held {
  Held(origin: PressOrigin, resolution: Resolution, until: HeldUntil)
}

/// The client cast id of the press, none for a held key's or the auto attack's.
pub fn client_cast_id_of(origin origin: PressOrigin) -> Option(Int) {
  case origin {
    ClientCast(client_cast_id:) -> Some(client_cast_id)
    _ -> None
  }
}

/// The client cast id a refusal of the press carries: the client's own, else 0.
pub fn refusal_cast_id(origin origin: PressOrigin) -> Int {
  option.unwrap(client_cast_id_of(origin:), 0)
}

/// The ability whose key the player holds down: it casts when the key goes down
/// and again each time its cast has ended and its cooldowns allow, until the key
/// comes up (`cast.hold_repeat`).
pub type Holding {
  Holding(
    ability: Spell,
    /// The primary target the key's down named, which each repeat presses at.
    target: PressTarget,
    /// The timer that waits for the cooldowns to end, when one runs.
    repeat_timer: Option(TimerId),
    /// The cast the hold started last, once it has started one: until that cast is
    /// over the ability is not cast again, and from then on a cooldown is waited
    /// for and no longer refused.
    last_cast: Option(Int),
    /// The time until which the first cast waits for the caster to stand, once a press was
    /// refused for a moving caster.
    standing_due_ms: Option(Int),
  )
}

/// What a held press waits for.
pub type HeldUntil {
  /// The cooldown's end, from a timer.
  CooldownEnds
  /// The go or finish that clears the caster's current cast.
  CastClears
}

/// Which unit holds a Proc row a cast keeps: the row's source and the player that holds it,
/// `None` for the caster itself. A cast holds one source once for each ally its row is held
/// by, beside the caster's own row.
pub type ProcHold {
  ProcHold(source: unit_properties.Source, holder: Option(Int))
}

/// A Proc row a cast holds, on the caster or on an ally (`ProcHold`), with the monotonic
/// times of its fires, which its limit counts (`proc.counted`).
pub type HeldProc {
  HeldProc(row: spell_plan.ProcRow, fires_ms: List(Int))
}

/// The press of an item that started a cast: the client's id of the cast (the 0x943's
/// first field, `opcode.0x943`), the Spell4 the item casts, the place of the item the
/// press named and what the use gives (`shortcut_spell.PlayedOnUser`). The connection finds
/// the held item at `place` to spend its charge.
pub type ItemPress {
  ItemPress(
    client_cast_id: Int,
    spell4_id: Int,
    place: ItemPlace,
    gives: ItemGives,
  )
}

/// What an item's press whose checks passed keeps for the start of its cast
/// (`cast.item_started`): the client's id of the cast, the caster as it was checked, the
/// spell with its cast time, the role the cast has and its primary target, the rows an
/// activation drops and the costs the checks found paid. Nothing here is a time: the start
/// stamps the cast with the time it is made at.
pub type ActivationStart {
  ActivationStart(
    client_cast_id: Int,
    caster: Caster,
    spell: Spell,
    role: Role,
    primary_target: Int,
    dropped: activate.Dropped,
    paid: Paid,
  )
}

/// What the rule makes of the caster's 0x943 (`cast.use_item`).
pub type Used {
  /// The press ends here: a refusal's frame, or a press whose id the caster already used.
  /// `cast` and `effects` are applied at once.
  Frames(cast: State, effects: List(Effect))
  /// The press passed its checks and starts a cast, which the rule has not made: the
  /// caster's state is as it was, and the cast is made by `cast.item_started` at the press,
  /// before the store has saved the spend of the item's charge
  /// (genesis_prime/unit/spell/item_spend `pressed`, which then tells the character the
  /// spend). A spend the store does not save leaves the cast standing and the item
  /// uncharged (genesis_prime/shared/item/item_charge).
  Started(press: ItemPress, start: ActivationStart)
}

/// The item the caster holds at the place a 0x943 names: its Item2 and the charges it has
/// left, which the late use checks read (`item_use.late_check`).
pub type ItemAtPlace {
  ItemAtPlace(item2_id: Item2Id, charges: Int)
}

/// What the rule keeps for one player: its cooldowns, its live casts, its open
/// thresholds and what waits on a timer, and the counters its cast ids and timer
/// ids are made from.
pub type State {
  State(
    /// The monotonic time the global cooldown ends at, once one has started. The
    /// monotonic clock can be negative, so 0 never means none.
    global_cooldown_ends_ms: Option(Int),
    /// The running cooldowns of the caster's spells and the cooldown effects kept for
    /// the ones that start later (genesis_prime/shared/combat/cooldown). The global cooldown is
    /// the field above: no cooldown effect changes it.
    cooldowns: cooldown.Book,
    casts: Dict(Int, Live),
    /// The casts whose last go has gone and whose nodes still have life left, by
    /// cast id.
    lingering: Dict(Int, Lingering),
    /// The caster's current cast, which a press is refused against (13).
    current: Option(Int),
    /// The open thresholds, by the Spell4 id of the ability.
    thresholds: Dict(Int, Threshold),
    timers: Dict(TimerId, Due),
    held: Option(Held),
    holding: Option(Holding),
    /// How many casts the player has started, which the cast ids are made from.
    presses: Int,
    /// How many timers the rule has started, which the timer ids are made from.
    timers_started: Int,
    /// What the rule has already logged as unbuilt on this connection.
    logged: Set(Unbuilt),
    /// The Stealth rows the caster's casts hold on it, by cast id and effect id, each
    /// with whether damage ends it; the caster is stealthed while this is not empty.
    stealth: Dict(unit_properties.Source, spell_plan.Breaks),
    /// The Proc rows the caster's casts hold, by cast id, effect id and the holder (the caster,
    /// or an ally the cast put the row on), each with the monotonic times of its fires; the
    /// caster's own leave where a stealth source does (`cast_proc.procs_dropped`) and an ally's
    /// where the change on that ally ends (`cast_control.ended_where`).
    procs: Dict(ProcHold, HeldProc),
    /// The events of the caster that no proc has been matched against yet, in the order
    /// they happened: each input records its own (`cast.settled`), and the connection draws what
    /// they need (`cast_proc.proc_draws_needed`) and has them matched (`cast.procs_fire`).
    pending: List(proc_event.Event),
    /// The casts of the player's standing spells, by cast id, each with its key (the Spell4 id
    /// of its spell and what it is pressed from: the level and value of the worn item, the
    /// rune or the rune set it comes from, none for the other sources), once
    /// `cast.standing_changed` has started them. A death leaves them, and the children of
    /// their trees that no time ends.
    standing: Dict(Int, StandingKey),
    /// The persistence columns already logged as not read or not checked on this
    /// connection, by Spell4 id and result (282 or 283): one debug line for each.
    persistence_logged: Set(#(Int, Int)),
    /// The changes the caster's casts hold on creatures and on other players and have
    /// not ended, by cast id, in the order they started: the node's end by time
    /// (`NodesEnd`), a type 80 removal, a push off by the stack rule, the caster's
    /// death and its leaving each tell the end of those of the cast and unit they end
    /// (`unit_end_told`).
    on_units: Dict(Int, List(OnUnit)),
    /// The fields by cast id.
    fields: Dict(Int, Field),
    /// The crowd-control states the caster's casts hold on the caster itself (a CCStateSet
    /// row aimed at the caster, `spell_plan.restrictions_in_phase`), by cast id and effect
    /// id: a press of a spell whose caster conditions mask a held state is refused
    /// (`cast_cost.restricted`), and the state ends with its row (`RestrictionEnd`) or with its
    /// cast's node (`cast_proc.effects_ended`), whichever comes first.
    restrictions: Dict(unit_properties.Source, HeldRestriction),
    /// How many such states the caster has told, which their instance ids are made from
    /// (genesis_prime/shared/spell/crowd_control `instance_id`).
    restrictions_told: Int,
    /// The highest client cast id of the item and bind presses the caster's state took, once
    /// one has been. The client's id of a cast is its counter's next value, which rises with
    /// every cast and never resets (`0x140c1e71c`), and a connection cannot press the 2^32
    /// times that would wrap it, so a press whose id is not above this one is a repeat
    /// and starts and spends nothing.
    press_watermark: Option(Int),
    /// What the caster last told each creature of a cast's node on it, by cast id and
    /// unit id: the creature's life and the round told for, and the target
    /// (`creature_view.compared`). It outlives the casts it names, so a node that left the
    /// state is told ended.
    creature_told: Dict(#(Int, Int), Told),
    /// The charges the player holds of its abilities that use them, and the recharge steps
    /// that run (genesis_prime/shared/combat/ability_charges). Held charges are not saved:
    /// a player who enters holds the most of each.
    charges: ability_charges.Book,
    /// The units the caster's casts summoned that are out.
    summons: summon.State,
    /// The mount the caster rides (genesis_prime/shared/spell/ride).
    ride: ride.State,
    /// The spells a later press is judged to find each creature under, by unit id, though no
    /// node of a cast holds it there (`cast_tick.kept_after_go`).
    kept_under: Dict(Int, List(lasting.Held)),
  )
}

/// What the caster last told a creature of one cast's node on it: the life it was told
/// for and the target (count, effects with absolute starts and ends).
pub type Told {
  Told(life: Int, target: unit_casts.ViewTarget)
}

/// A crowd-control state the caster holds on itself: the state and the instance id the 0x87f
/// named it by, which its end names.
pub type HeldRestriction {
  HeldRestriction(state: CrowdControlState, instance_id: Int)
}

/// The timer id the rule's first timer takes; the connection's own are below it.
const first_timer = 1000

/// The queue window: a press with this much of a cooldown left or less is sent
/// by the client and held by the server (`player.abilityQueueMax`, `0x1403b14c0`).
pub const queue_window_ms = 500

/// The cast ids start here: 2^31, above where a client counter can reach.
const first_cast_id = 2_147_483_648

/// Each unit has this many cast ids: 2^11.
const ids_per_unit = 2048

/// A player that has cast nothing.
pub fn new() -> State {
  State(
    global_cooldown_ends_ms: None,
    cooldowns: cooldown.new(),
    casts: dict.new(),
    lingering: dict.new(),
    current: None,
    thresholds: dict.new(),
    timers: dict.new(),
    held: None,
    holding: None,
    presses: 0,
    timers_started: 0,
    logged: set.new(),
    stealth: dict.new(),
    procs: dict.new(),
    pending: [],
    standing: dict.new(),
    persistence_logged: set.new(),
    on_units: dict.new(),
    fields: dict.new(),
    restrictions: dict.new(),
    restrictions_told: 0,
    press_watermark: None,
    creature_told: dict.new(),
    charges: ability_charges.new(),
    summons: summon.new(),
    ride: ride.new(),
    kept_under: dict.new(),
  )
}

/// What `log` writes, the first time `key` is asked for on this state; the state records
/// the key, so the same key asked again writes nothing and a state from `new` writes again.
/// A press the server does not build, a drop of effects it does not carry out and a standing
/// spell the plans leave out each name their case with a key, so each is told once.
pub fn logged_once(
  cast cast: State,
  key key: Unbuilt,
  log log: fn() -> Effect,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: set.contains(cast.logged, key), return: #(cast, []))
  #(State(..cast, logged: set.insert(cast.logged, key)), [log()])
}

/// Whether an item or bind press with this client cast id is a repeat: its id is not above
/// the highest the caster's state took.
pub fn press_refused(
  cast cast: State,
  client_cast_id client_cast_id: Int,
) -> Bool {
  case cast.press_watermark {
    Some(watermark) -> client_cast_id <= watermark
    None -> False
  }
}

/// The state with the press's client cast id taken: the watermark rises to it.
pub fn press_recorded(
  cast cast: State,
  client_cast_id client_cast_id: Int,
) -> State {
  State(..cast, press_watermark: Some(client_cast_id))
}

/// Whether the caster is stealthed: some Stealth row of its casts holds. The client
/// is told by 0x8f5 and 0x262's create flag 16, and a type 116 prerequisite reads it.
pub fn stealthed(cast cast: State) -> Bool {
  !dict.is_empty(cast.stealth)
}

/// The units the caster's casts summoned that are out.
pub fn summons(cast cast: State) -> summon.State {
  cast.summons
}

/// Whether the timer is one of this rule's, for the connection to hand it to
/// `cast.timer_fired`.
pub fn owns(timer timer: TimerId) -> Bool {
  let TimerId(number) = timer
  number >= first_timer
}

/// The id of the `number`th cast of the unit `unit_id`: 2^31 + unit id x 2^11 +
/// number mod 2^11.
pub fn cast_id(unit_id unit_id: Int, number number: Int) -> Int {
  first_cast_id + unit_id * ids_per_unit + number % ids_per_unit
}

/// The number mod 2^11 a cast id was made from: the number after it is the next
/// one a unit's rule offers `mint`, so a rule advances past the id it got, not past
/// the one it asked for.
pub fn number_of(cast_id cast_id: Int) -> Int {
  { cast_id - first_cast_id } % ids_per_unit
}

/// The unit a cast id was made for, which is how a viewer finds the casts of a
/// unit it stops showing.
pub fn caster_of(cast_id cast_id: Int) -> Int {
  { cast_id - first_cast_id } / ids_per_unit
}

/// The first id from the `number`th of the unit `unit_id` that none of the live
/// casts `live` holds: the id the rule gives the next cast. A unit holds at most
/// 2^11 ids, and a caster's live casts are far fewer.
pub fn mint(
  unit_id unit_id: Int,
  number number: Int,
  live live: List(Int),
) -> Int {
  mint_from(unit_id:, number:, live:, tried: 0)
}

fn mint_from(
  unit_id unit_id: Int,
  number number: Int,
  live live: List(Int),
  tried tried: Int,
) -> Int {
  let id = cast_id(unit_id:, number:)
  case list.contains(live, id) && tried < ids_per_unit {
    True -> mint_from(unit_id:, number: number + 1, live:, tried: tried + 1)
    False -> id
  }
}

/// What an aimed press carries through the client's checks.
pub type AimedPress {
  AimedPress(
    cast: State,
    caster: Caster,
    caster_radius: Float,
    now_ms: Int,
    client_cast_id: Int,
    unit_id: Int,
    spell: Spell,
    aim: shortcut_spell.Aim,
    activations: activate.Activations,
    in_cast_group: fn(Int, Int) -> Bool,
    held: List(CrowdControlState),
    /// The unit states the target creature is shown to hold, by number
    /// (genesis_prime/shared/spell/unit_state).
    unit_states: List(Int),
  )
}

/// A unit the caster's 0xb3 names, as the caster's connection knows it.
pub type UsedUnit {
  UsedUnit(
    /// The id of the unit's Creature2 row.
    creature_id: Int,
    /// What the row says of its activate cast.
    creature: activate.Creature,
    /// The checklist index its 0x262 carried, the bit a type 94 condition of its activate
    /// pick reads.
    checklist_index: Int,
    /// Whether the caster's quest log opens the creature's link to an objective.
    link: activate.Link,
    /// Where the unit stands and its hit radius.
    body: activate.Body,
    /// Whether the unit lives: a creature the caster's client shows dead is not offered its
    /// interaction (`0x140c48c48`: the interaction kind 39 entry's dead-unit flag is clear).
    /// A static object has no death and is alive.
    alive: Bool,
    /// Whether the server offers the unit's use now: an open objective counts it and its
    /// bit is clear (`objective.use_targets`), a path mission of the character's path
    /// offers it (`path_target.offers`), or it is an exit that is a portal with no spell
    /// (`zone_exit.offers_press`). The client sends 0xb3 only for a unit whose interaction
    /// it offers.
    offered: Bool,
    /// How far the client takes the press (`zone_exit.press_limits`).
    limits: Limits,
  )
}

/// What a log of a cast the server does not build is kept once for.
pub type Unbuilt {
  /// A spell, by Spell4 id.
  UnbuiltSpell(spell4_id: Int)
  /// A prerequisite type the server does not read.
  UnreadPrerequisite(prerequisite_type: Int)
  /// A prerequisite type the server does not read, in the prerequisite of a creature's
  /// link to an objective.
  UnreadLinkPrerequisite(prerequisite_type: Int)
  /// The RavelSignal effects an activate cast drops, by the Spell4 id.
  DroppedSignals(spell4_id: Int)
  /// The DespawnUnit effects an activate cast drops, by the Spell4 id.
  DroppedDespawns(spell4_id: Int)
  /// The UnitStateSet effects an activate cast drops, by the Spell4 id.
  DroppedUnitStates(spell4_id: Int)
  /// The rows an activate cast leaves out, those of `activate.left_out_rows` and those on the
  /// used unit it cannot apply, by the Spell4 id.
  DroppedLeftOut(spell4_id: Int)
  /// The crowd-control effects the plan drops from a spell, by the Spell4 id.
  DroppedControls(spell4_id: Int)
  /// A quest button's spell, by Spell4 id.
  UnbuiltShortcut(spell4_id: Int)
  /// A quest button's cast at a creature whose activate pick rests on a prerequisite
  /// type the server does not read, by that type.
  UnreadShortcutPick(prerequisite_type: Int)
  /// A quest button's cast of a spell, by Spell4 id, at another player or at the caster
  /// itself, whose checks (the player faction test `0x1403b4560`, a player's life and
  /// combat, a cast group's test of a player) the server does not build.
  UnbuiltPlayerTarget(spell4_id: Int)
  /// The spell of an item that is used, by Spell4 id.
  UnbuiltItemSpell(spell4_id: Int)
  /// A prerequisite type the server does not read, in the prerequisite of an item.
  UnreadItemPrerequisite(prerequisite_type: Int)
  /// A standing spell the plans leave out, by Spell4 id.
  UnbuiltStandingSpell(spell4_id: Int)
}

/// A fact about the holder the connection saw outside a cast: it started to move, or a class
/// resource slot changed from one value to another; `fired` says a fired cast's payment or gain
/// moved it, which raises no event.
pub type Fact {
  StartedMoving
  ResourceMoved(slot: Int, from: Float, to: Float, fired: Bool)
}

/// The slot of the Stalker's class resource, suit power: 3 of the class's eight slots
/// (genesis_prime/shared/spell/class_resource, `LocalizedEnum.CRB_StalkerResource`).
pub const suit_power_slot = 3

/// Spell4CastResult 58, Caster_MustBeDead: a living caster's press of a spell
/// whose caster row asks for a dead one (`Spell4.spell4ConditionsIdCaster`).
pub const caster_must_be_dead = 58

/// What the client's checks make of a press, in its order: the caster's death, a
/// press held already and the method, then CheckCastCaster's own in its order
/// (`0x1403afb10.order`): the current cast, the cooldowns (a press within the queue
/// window passing as the client's 317 does), the caster requirements (waived by the
/// spell's waiver), the innate costs, the weapon and, last, the spell's own cast conditions
/// (`0x1403ace00`).
pub type Verdict {
  /// The press is accepted, and its cast pays these costs at its first go (at the
  /// accept when it goes at once).
  Accept(paid: Paid)
  Refuse(result: cast_result.CastResult)
  /// The press is within the queue window of a cooldown's end; its costs are
  /// checked again and paid when it starts.
  Hold(wait_ms: Int)
  /// The caster's current cast has 500 ms or less left: the press waits for the go
  /// or finish that clears it, which is the server's choice (`cast.press_queue`).
  HoldForCast
  /// The server does not build the spell: its method is not built, its cost needs a
  /// vital the server does not hold, or a cast condition or waiver is of a type the
  /// server does not read. It is refused, and logged once.
  NotBuilt(result: cast_result.CastResult, why: String)
}

/// Why a press's costs are not paid.
pub type CostRefusal {
  /// The caster's slot holds too little: refused with the cost's result.
  Unpaid(result: Int)
  /// The cost is in a vital the server does not hold.
  Unheld(result: Int)
  /// The cost's EMM id is one the server does not read (genesis_prime/shared/spell/spend).
  UnreadSpend(result: Int, emm_id: Int)
}

/// What an accepted press pays and the points it spent above its base cost, which are
/// the cast's n; none when no cost of the spell spends every point held.
pub type Paid {
  Paid(payments: List(Payment), spent: Option(Int))
}

/// Every timer whose purpose `matching` accepts is forgotten and cancelled.
pub fn cancel_timers(
  cast cast: State,
  matching matching: fn(Due) -> Bool,
) -> #(State, List(Effect)) {
  let waiting = dict.filter(cast.timers, fn(_, due) { matching(due) })
  #(
    State(..cast, timers: dict.drop(cast.timers, dict.keys(waiting))),
    list.map(dict.keys(waiting), fn(timer) { CancelTimer(timer:) }),
  )
}

/// A cast that holds nodes, live or lingering, as the rules of lasting effects read
/// it.
pub type Holder {
  Holder(
    spell: Spell,
    /// The spell the player pressed, which the children of a periodic Proxy take as their
    /// root.
    root: Spell4Id,
    started_ms: Int,
    primary_target: Int,
    nodes: Dict(Int, lasting.Node),
    /// The periodic rows the cast's gos armed, whose open rounds hold their nodes.
    ticking: Dict(TickKey, Ticking),
    /// Where the cast is in its gos.
    phase: HolderPhase,
    /// What the children of the cast take from the item that pressed it (`handed_down`).
    handed_down: Option(PressedFrom),
    /// The creature the cast's press named (`Live.named_creature`), which the children of its
    /// periodic Proxy aimed at the primary target start on.
    named_creature: Option(Int),
    /// Whether the cast belongs to a proc's result (`Live.fired`), which its children and
    /// the events of its ticks follow.
    fired: Bool,
    /// Where the cast was placed (`Live.placed`), which the children of its ticks take.
    placed: Option(Place),
  )
}

/// Where a holder of nodes is in its gos: a live cast before its first go
/// (`Live.gone` is 0), a live cast that has gone at least once (a node is made in the
/// step that counts the go), or a cast that has gone for the last time and waits for its
/// nodes to end (a lingering cast). A lingering cast has gone, so it is never before its
/// first go.
pub type HolderPhase {
  BeforeFirstGo
  AfterFirstGo
  LastGoGone
}

/// The cast `cast_id` as a holder of nodes, live or lingering.
pub fn holder_of(
  cast cast: State,
  cast_id cast_id: Int,
) -> Result(Holder, Nil) {
  case dict.get(cast.casts, cast_id), dict.get(cast.lingering, cast_id) {
    Ok(live), _ ->
      Ok(Holder(
        spell: live.spell,
        root: live.root,
        started_ms: live.started_ms,
        primary_target: live.primary_target,
        nodes: live.nodes,
        ticking: live.ticking,
        phase: case live.gone > 0 {
          True -> AfterFirstGo
          False -> BeforeFirstGo
        },
        handed_down: handed_down(live:),
        named_creature: live.named_creature,
        fired: live.fired,
        placed: live.placed,
      ))
    Error(Nil), Ok(lingering) ->
      Ok(Holder(
        spell: lingering.spell,
        root: lingering.root,
        started_ms: lingering.started_ms,
        primary_target: lingering.primary_target,
        nodes: lingering.nodes,
        ticking: lingering.ticking,
        phase: LastGoGone,
        handed_down: lingering.handed_down,
        named_creature: lingering.named_creature,
        fired: lingering.fired,
        placed: lingering.placed,
      ))
    Error(Nil), Error(Nil) -> Error(Nil)
  }
}

/// Every cast that holds nodes, live or lingering, in cast id order.
pub fn holders(cast cast: State) -> List(#(Int, Holder)) {
  list.append(dict.keys(cast.casts), dict.keys(cast.lingering))
  |> list.sort(int.compare)
  |> list.filter_map(fn(cast_id) {
    holder_of(cast:, cast_id:)
    |> result.map(fn(holder) { #(cast_id, holder) })
  })
}

/// What the live and lingering casts hold on the unit `unit_id`, as removals, stacking and
/// prerequisites read it: one hold for each cast with a node on that unit, in cast id order.
pub fn holds_on(cast cast: State, unit_id unit_id: Int) -> List(lasting.Hold) {
  list.filter_map(holders(cast:), fn(entry) {
    let #(cast_id, holder) = entry
    dict.get(holder.nodes, unit_id)
    |> result.map(fn(node) {
      lasting.Hold(
        cast_id:,
        spell4_id: holder.spell.spell4_id,
        base: holder.spell.spell4_base_id,
        groups: holder.spell.groups,
        stack: holder.spell.stack,
        started_ms: holder.started_ms,
        node:,
      )
    })
  })
}

/// Every cast of the unit `caster_unit_id`, live or lingering, as a unit create sees it:
/// the cast bar when it is the current cast and the units it holds a node on, in unit id
/// order, with the effects of each node that a create lists. `unit_casts.listed` picks the
/// ones a create tells.
pub fn views(
  cast cast: State,
  caster_unit_id caster_unit_id: Int,
) -> List(unit_casts.CastView) {
  list.map(holders(cast:), fn(entry) {
    let #(cast_id, holder) = entry
    unit_casts.CastView(
      caster_unit_id:,
      cast_id:,
      spell4_id: holder.spell.spell4_id,
      primary_target: holder.primary_target,
      gone: holder.phase != BeforeFirstGo,
      current: holder.phase != LastGoGone && cast.current == Some(cast_id),
      targets: dict.to_list(holder.nodes)
        |> list.sort(fn(left, right) { int.compare(left.0, right.0) })
        |> list.filter_map(fn(node) {
          unit_casts.target_of(
            node: node.1,
            longer_of_delay_and_duration: holder.spell.longer_of_delay_and_duration,
          )
        }),
    )
  })
}

/// Each node of the unit `caster_unit_id`'s casts that a round struck as a creature and
/// that `views` lists as a target, with the creature's life, that creature's view of the cast
/// (the cast with the creature's target alone and no cast in progress: a creature shows no
/// player's cast bar) and the target. In cast id order, then unit id order.
pub fn creature_views(
  cast cast: State,
  caster_unit_id caster_unit_id: Int,
) -> List(#(lasting.StruckCreature, unit_casts.CastView, unit_casts.ViewTarget)) {
  list.flat_map(views(cast:, caster_unit_id:), fn(view) {
    case holder_of(cast:, cast_id: view.cast_id) {
      Error(Nil) -> []
      Ok(holder) ->
        list.filter_map(view.targets, fn(target) {
          use node <- result.try(dict.get(holder.nodes, target.unit_id))
          use struck <- result.map(option.to_result(node.struck, Nil))
          #(
            struck,
            unit_casts.CastView(..view, current: False, targets: [target]),
            target,
          )
        })
    }
  })
}

/// The id of the current cast when it is a live cast, else 0: the cast bar a unit
/// create shows (`SetUnitCast 0x1404697a0` looks the id up in the create's list).
pub fn current_cast_id(cast cast: State) -> Int {
  case cast.current {
    Some(cast_id) ->
      case dict.has_key(cast.casts, cast_id) {
        True -> cast_id
        False -> 0
      }
    None -> 0
  }
}

/// Whether the cast `cast_id` is one of the player's standing spells' casts.
pub fn is_standing(cast cast: State, cast_id cast_id: Int) -> Bool {
  dict.has_key(cast.standing, cast_id)
}

/// The unit ids of nodes, in unit id order.
pub fn sorted_units(nodes: List(#(Int, lasting.Node))) -> List(Int) {
  list.map(nodes, fn(entry) { entry.0 }) |> list.sort(int.compare)
}

/// What a death leaves of one cast, a standing spell's or one of its tree that no time ends:
/// the live or lingering cast, the timers that belong to it, the stealth sources and the procs
/// it holds, its changes on other units and its field.
pub type Aside {
  Aside(
    id: Int,
    /// The standing spell's key; none for a child, which is put back as no standing cast.
    key: Option(StandingKey),
    cast: SetAsideCast,
    timers: List(#(TimerId, Due)),
    stealth: List(#(unit_properties.Source, spell_plan.Breaks)),
    procs: List(#(ProcHold, HeldProc)),
    on_units: List(OnUnit),
    field: Option(Field),
  )
}

/// The cast a death set aside: it was live or lingering, never both (a cast leaves
/// `casts` for `lingering` in one step, `cast.finish_or_linger`).
pub type SetAsideCast {
  WasLive(live: Live)
  WasLingering(lingering: Lingering)
}

/// The timers the rule waits on with what each is for, in the order they were started.
pub fn timers_in_order(cast cast: State) -> List(#(TimerId, Due)) {
  dict.to_list(cast.timers)
  |> list.sort(fn(first, second) {
    let TimerId(first_number) = first.0
    let TimerId(second_number) = second.0
    int.compare(first_number, second_number)
  })
}

/// The id the caster's next cast takes: the id of its next press that no live or
/// lingering cast holds (the client keeps a lingering cast until its 0x7fe). `cast.start` and the hold that records the cast it starts both ask this, so
/// they name the same cast.
pub fn next_cast_id(cast cast: State, caster caster: Caster) -> Int {
  mint(
    unit_id: caster.unit_id,
    number: cast.presses,
    live: list.append(dict.keys(cast.casts), dict.keys(cast.lingering)),
  )
}

/// The effects of a go that apply once their gates against the caster have passed: the
/// Fluff, SpellForceRemove, property modifier, forced move, struck move, cooldown, Stealth,
/// RemoveStealth, Proc, heal and crowd-control effects (a Proxy's and a gain's gates are
/// `cast_gate.proxy_gates` and `cast_gate.gains_given`), in the plan's rank order
/// (`spell_plan.kind_rank`), which is the order their gates were checked in.
pub type Applied {
  Applied(passed: List(spell_effect.PlannedEffect(spell_plan.Kind)))
}

/// The rows of one kind among the effects a go let pass, in rank order (`as_kind` is the
/// kind's projection, such as `spell_plan.as_proc`).
pub fn passed_of(
  applied applied: Applied,
  as_kind as_kind: fn(spell_plan.Kind) -> Result(payload, Nil),
) -> List(payload) {
  list.filter_map(applied.passed, fn(planned) { as_kind(planned.kind) })
}

/// What a go lists on one unit beside the damage it struck: the effect, its delay
/// and, for a crowd-control state, the instance id its tell gave (the other effects
/// are numbered by their place in the list, `cast_frame.target_info`) and, for a heal, the
/// damage description that shows it.
pub type Listed {
  Listed(
    effect_id: Spell4EffectsId,
    delay_ms: Int,
    /// Whether the row's flags have bit 2: the effect lasts until removed, which the
    /// delay its info tells depends on (`target_info.told_delay_ms`).
    until_removed: Bool,
    instance_id: Option(Int),
    /// The description a heal carries, in place of the plain bit of the other effects.
    damage: Option(SpellDamageDescription),
  )
}

/// The `Listed` effect of a row with the columns that give a node its life: its delay and
/// whether it lasts until removed, with no instance id of its own and no description.
pub fn listed_by_row(
  effect_id effect_id: Spell4EffectsId,
  row row: lasting.LastingRow,
) -> Listed {
  Listed(
    effect_id:,
    delay_ms: row.delay_ms,
    until_removed: lasts.is_until_removed(row.lasts),
    instance_id: None,
    damage: None,
  )
}

/// The `Listed` effect of a row with no life of its own: its delay and, for a heal, the
/// description that shows it.
pub fn listed_without_row(
  effect_id effect_id: Spell4EffectsId,
  delay_ms delay_ms: Int,
  damage damage: Option(SpellDamageDescription),
) -> Listed {
  Listed(
    effect_id:,
    delay_ms:,
    until_removed: False,
    instance_id: None,
    damage:,
  )
}

/// The `Listed` effect of a crowd-control state a strike carried: its row's delay and whether
/// it lasts until removed, and the instance id its tell gave, which the client names the state
/// by in its 0x87f (`opcode.0x87f`).
pub fn listed_by_control(tell tell: strike_tell.ControlTell) -> Listed {
  Listed(
    effect_id: Spell4EffectsId(tell.effect_id),
    delay_ms: tell.row.delay_ms,
    until_removed: lasts.is_until_removed(tell.row.lasts),
    instance_id: Some(tell.instance_id),
    damage: None,
  )
}

/// The units a go's applied effects aim at: each Fluff and type 80 row with the unit
/// it aims at, each crowd-control state a unit took with that unit, and the effects
/// listed on each unit in the order the units are listed.
pub type Aimed {
  Aimed(
    units: List(#(Int, List(Listed))),
    /// The effects the go reaches in the plan's rank order, each once for each unit it
    /// reaches (`Reached`): every stage of the go that arms an effect walks this one list.
    reached: List(Reached),
    reach_logs: List(Effect),
    controls: List(#(strike_tell.ControlLanded, Int)),
    restrictions: List(#(Restricting, Int)),
    ticking: List(TickingOn),
    /// The rolls the units' target gates left.
    rolls_left: List(Int),
  )
}

/// One effect of a go that reaches a unit: the planned effect, the unit it stands on (the
/// caster's for a row that stands on the caster alone) and what the reach stage made of it.
pub type Reached {
  Reached(
    effect: spell_effect.PlannedEffect(spell_plan.Kind),
    unit_id: Int,
    product: Product,
  )
}

/// The rows of one kind among the effects a go reached, each with the entry that reached it,
/// in the order they were reached (`as_kind` is the kind's projection, such as
/// `spell_plan.as_modifier`). Every effect of a go that arms or tells something per row
/// starts from this list.
pub fn rows_reached(
  reached reached: List(Reached),
  as_kind as_kind: fn(spell_plan.Kind) -> Result(payload, Nil),
) -> List(#(Reached, payload)) {
  list.filter_map(reached, fn(entry) {
    result.map(as_kind(entry.effect.kind), fn(row) { #(entry, row) })
  })
}

/// What the reach stage made of an effect beside its unit.
pub type Product {
  /// Nothing: the effect stands on its unit as it is.
  Plain
  /// A heal that lands on the caster, worked out at the go.
  Healing(healed: Healed)
  /// A heal another player applied to itself, which the go lists with its description and
  /// never arms (`cast_heal.healed_on`).
  Described(healed: Healed)
  /// Whether a cooldown row is kept for the cooldowns that start after it takes effect
  /// (`cast_control.cooldown_kept`).
  CooldownKept(kept: Bool)
}

/// A CCStateSet row of a go aimed at the caster with the instance id its effect holds;
/// `fresh` when this go gave the state, not a later go of a cast that holds it already.
/// The plan refuses a row with an apply prerequisite (`spell_plan.control_of`), so the
/// go gates none.
pub type Restricting {
  Restricting(row: spell_plan.CrowdControl, instance_id: Int, fresh: Bool)
}

/// A heal a go applies: its row, the vital it restores, its delay, the formula's `amount`
/// worked out at the go from the caster as it stood before the go's own effects
/// (genesis_prime/shared/combat/damage `amount_on_caster`), which the change carries, and the
/// `split` of it the go tells the client: the amount after the heal multipliers and the
/// shield conversion, and the part the vitals had no room for
/// (genesis_prime/unit/life/heal_split). `extra` is the multi-heal's extra heal.
pub type Healed {
  Healed(
    effect_id: Spell4EffectsId,
    vital: effect_kind.Vital,
    delay_ms: Int,
    amount: Int,
    split: heal_parts.Split,
    critical: Bool,
    extra: Option(Extra),
  )
}

/// The extra heal of a go's or a tick's heal: the formula's `amount` of it and the split of
/// it, measured from the room the main heal left.
pub type Extra {
  Extra(amount: Int, split: heal_parts.Split)
}

/// What a target apply prerequisite gives for a unit a row reaches: the check of the
/// prerequisite with that unit first and the caster second, in the caster's picture, with
/// the rolls its type 37 conditions take off the front of the rolls given, and the rolls
/// left (`cast_gate.checked`).
pub type TargetVerdict =
  fn(prerequisite.Prerequisite, Int, List(Int)) ->
    #(prerequisite.Verdict, List(Int))

/// Which gate of a row's condition a strike checks: the caster apply prerequisites, with
/// the caster as both units, or the target apply prerequisite for one unit the row reaches.
pub type Side {
  CasterSide
  UnitSide(unit_id: Int)
}

/// The decision of one side of a row's condition at a strike: the condition, the side,
/// what names the row in a debug line and the rolls its type 37 conditions take off the
/// front; the decision and the rolls left follow (`cast_tick.strike_gate`).
pub type StrikeGate =
  fn(spell_plan.Condition, Side, String, List(Int)) ->
    #(GateDecision, List(Int))

/// The source an effect timer is for: a property modifier's, a shield heal's (a start is
/// the only timer a heal has), a cooldown effect's or a state the caster holds. Effect
/// ids are unique, so a source names one row. The end timer of a change on another player
/// is not one of these: an absorb aimed at the caster and the primary target gives the
/// caster's change and the player's the same source.
pub fn source_of(due due: Due) -> Option(unit_properties.Source) {
  case due {
    ModifierStart(source:, ..)
    | ModifierEnd(source:)
    | RestrictionEnd(source:)
    | CooldownModifierStarts(source:, ..)
    | CooldownModifierEnds(source:) -> Some(source)
    TargetModifierStart(on:, ..) | ForcedMoveStart(on:, ..) -> Some(on.source)
    PlayerChangeEnd(..)
    | DrainDue(..)
    | Go(..)
    | Finish(..)
    | StartChild(..)
    | NodesEnd(..)
    | FieldLook(..)
    | StateEnd(..)
    | ProcDue(..)
    | QuestAdvanceDue(..)
    | StartHeld
    | RepeatHeld
    | WindowEnd(..)
    | ChargeStep(..)
    | ChargeLevel(..)
    | Tick(..) -> None
  }
}

/// The effects without the cancels of the timers in `kept`.
pub fn without_cancels(
  effects effects: List(Effect),
  of kept: Dict(TimerId, Due),
) -> List(Effect) {
  list.filter(effects, fn(effect) {
    case effect {
      CancelTimer(timer:) -> !dict.has_key(kept, timer)
      Send(..)
      | SendLogged(..)
      | Broadcast(..)
      | StartTimer(..)
      | Log(..)
      | Strike(..)
      | TickStrike(..)
      | FindProxyTickUnits(..)
      | FindFieldUnits(..)
      | Pay(..)
      | Gain(..)
      | CasterChangeStarts(..)
      | CasterChangeEnds(..)
      | OtherPlayerChangeStarts(..)
      | OtherPlayerChangeEnds(..)
      | OtherPlayerCastWent(..)
      | TargetChangeStarts(..)
      | ForcedMoveStarts(..)
      | CreatureDespawns(..)
      | UsedUnitDespawns(..)
      | CreatureHoldsUnitStates(..)
      | TargetChangeEnds(..)
      | CreatureControlsEnd(..)
      | StealthChanged(..)
      | Activated(..)
      | Bound(..)
      | Completed(..)
      | FinishTold(..)
      | ShortcutCast(..)
      | QuestAdvanced(..)
      | SummonMade(..)
      | SummonGone(..)
      | RideBoarded(..)
      | RideLeft(..) -> True
    }
  })
}

/// Whether the timer outlives the caster's death: a timer that holds QuestAdvanceObjective
/// rows back for their delay (`cast.died`), a recharge step of an ability, which is the
/// player's and no cast's, and a drain that waits for its delay, since its hit was dealt and
/// is still to be shown.
pub fn survives_death(due due: Due) -> Bool {
  case due {
    QuestAdvanceDue(..) | ChargeStep(..) | DrainDue(..) -> True
    Go(..)
    | Finish(..)
    | StartChild(..)
    | NodesEnd(..)
    | FieldLook(..)
    | StateEnd(..)
    | ModifierStart(..)
    | TargetModifierStart(..)
    | ForcedMoveStart(..)
    | PlayerChangeEnd(..)
    | ModifierEnd(..)
    | RestrictionEnd(..)
    | CooldownModifierStarts(..)
    | CooldownModifierEnds(..)
    | ProcDue(..)
    | StartHeld
    | RepeatHeld
    | WindowEnd(..)
    | ChargeLevel(..)
    | Tick(..) -> False
  }
}

/// Whether the timer waits for the start or the end of the caster's own change `source`: a
/// delayed start of a creature's change under the same source belongs to the creature's node
/// of the cast, which the caster's node ending does not end.
pub fn waits_for_caster_change(
  due due: Due,
  source source: unit_properties.Source,
) -> Bool {
  case due {
    ModifierStart(source: waited, ..) | ModifierEnd(source: waited) ->
      waited == source
    TargetModifierStart(..)
    | ForcedMoveStart(..)
    | RestrictionEnd(..)
    | CooldownModifierStarts(..)
    | CooldownModifierEnds(..)
    | PlayerChangeEnd(..)
    | DrainDue(..)
    | Go(..)
    | Finish(..)
    | StartChild(..)
    | NodesEnd(..)
    | FieldLook(..)
    | StateEnd(..)
    | ProcDue(..)
    | QuestAdvanceDue(..)
    | StartHeld
    | RepeatHeld
    | WindowEnd(..)
    | ChargeStep(..)
    | ChargeLevel(..)
    | Tick(..) -> False
  }
}

/// The timers of the effect `source` cancelled.
pub fn cancel_source_timers(
  cast cast: State,
  source source: unit_properties.Source,
) -> #(State, List(Effect)) {
  cancel_timers(cast:, matching: fn(due) { source_of(due:) == Some(source) })
}

/// A row of a spell that ends with its node on the caster: a property modifier, which
/// is told ended, or a cooldown effect, which is dropped from the kept list.
pub type Ending {
  CasterChangeEnding(source: unit_properties.Source, until_removed: Bool)
  CooldownEnding(source: unit_properties.Source)
}

/// What a gate gives at a go: a Proxy's, or a row's.
pub type GateDecision {
  /// Its child starts.
  Starts
  /// A gate fails: the client's answer, nothing to say.
  GateFails
  /// The server cannot tell, and `why` says so in a debug line.
  CannotTell(why: String)
}

/// What becomes of one gain of a go.
pub type GainVerdict {
  Given(gain: class_resource.Gain)
  /// Its prerequisite fails.
  Withheld
  /// It cannot be given, and `why` says so in a debug line: a ticking gain, or a
  /// prerequisite of a type not read.
  NotApplied(why: String)
}

/// The next timer's id, and the state counting it.
/// The timer of `due` started to fire after `after_ms`: the state that keeps it, its id
/// and the effect that starts it.
pub fn armed(
  cast cast: State,
  due due: Due,
  after_ms after_ms: Int,
) -> #(State, TimerId, Effect) {
  let #(cast, timer) = new_timer(cast:)
  #(
    State(..cast, timers: dict.insert(cast.timers, timer, due)),
    timer,
    StartTimer(timer:, after_ms:),
  )
}

fn new_timer(cast cast: State) -> #(State, TimerId) {
  #(
    State(..cast, timers_started: cast.timers_started + 1),
    TimerId(first_timer + cast.timers_started),
  )
}

pub fn yaw_of(place place: Place) -> Int {
  float32.to_bits(start_place.facing(place).yaw)
}

/// An effect a creature's cast puts on a unit: its Spell4Effects row, the instance id the
/// client keeps it by and how long it lasts in milliseconds (0 for one that never ends).
pub type CreatureEffect {
  CreatureEffect(effect_id: Int, instance_id: Int, lifetime_ms: Int)
}
