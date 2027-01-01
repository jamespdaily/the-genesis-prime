//// Which creatures take part in combat. A creature the client draws as a lying body is no
//// target of a player's area and fights no one; one a player cannot target, or that gives or
//// receives a quest, and has no attack row of its own fights no one either, though an area may
//// still pick it. A kill objective that names a creature keeps it in both. The load asks it
//// once for each shared combat (`spawn`), and the answers are
//// `creature_combat.Combat.area_pickable` and `creature_combat.Combat.fights`.
////
//// ```
//// the tables' kill objectives,
//// and the accepted kill table ─▶ kill_named    ─▶ the creature ids they name
//// Creature2 row, that set     ─▶ area_pickable ─▶ False: no area picks it (shown)
//// Creature2 row, that set,
//// whether the kinds hold
//// a row of its own for it,
//// and whether it gives or
//// receives a quest            ─▶ fights        ─▶ False: aggroes no one (map ring), no strike or approach
////                                                        starts a fight (creature_fight)
//// ```
////
//// - A creature whose uiFlags has bit 0x4000 (`refused_as_target`) fights no one, unless a
////   Soldier event brings it as an attacker (`attacker_fights`), whatever else
////   names it or gives it a row; the rule reads this first.
//// - A creature whose uiFlags has bit 8 is created dead-posed at health 0, whatever health
////   its 0x262 carries, and no health write changes it (`Creature2.uiFlags.bit8`,
////   `0x140456960`, `0x1404602e0`). The server keeps such a creature standing, so the client
////   draws what the data says: a body that does nothing, which no area picks and which fights
////   no one.
//// - A creature whose flags have bit 0 is one a player cannot target: only its own activate
////   spell, or a spell whose cast group names it, reaches it (`Creature2.flags.bit0`,
////   `0x1403b44b0`). The client holds no attack for any creature, so without a row of its
////   own in `creature_kind`, `creature_auto_attack` or `creature_special` (the retail record;
////   the default row 0 is no creature's own) such a creature fights no one: a server choice.
////   The area picks of a player's spell stay as the lying-body rule has them, so a spell whose
////   target group names such a creature still reaches it.
//// - A creature that gives or receives a quest (a Creature2 column questIdGiven00 to 24 or
////   questIdReceive00 to 24 that is not 0) and has no attack row of its own fights no one
////   either, as the client holds no attack for any creature (approved 2026-12-06: a quest giver
////   never starts a fight on sight). Its faction is the client's whatever it holds, so a
////   giver Hostile to a player faction (Commander Durek, Creature2 11061, Hostile to the
////   Dominion) stays Hostile and attackable to it and the client reads that for a click.
////   A giver with an attack row of its own, or one a kill objective names, keeps fighting.
//// - A creature a kill objective names keeps fighting and stays pickable. Which creatures an
////   objective names is the mapping the objective's creatures are placed by
////   (`target_group.kill_targets`, `target_group.placed_creatures`): the creature of a type 2
////   objective, the creatures its type 8 or 16 TargetGroup lists, and the creatures of the
////   reward pane of an objective the load accepted from the kill table (type 5), which the
////   client counts for the objective whatever its type (`0x140550c50`).
//// - A body that only a faction or race group, a reward pane other than the kill table's or
////   a kill script names stays out of combat: the client draws it lying dead, so a player cannot
////   attack it as one of a group's members. The bodies of the "[CORPSE] Nursery" quest objective (QuestObjective
////   18873, Creature2 54312 to 54314, 58 spawns) and of quest giver 11067 (QuestObjective
////   18988) are such bodies.
//// - A prop, Jabbit or Splorg with no guess and no attack row never strikes
////   (`creature_attack_guess`): `fights` is false for it even when a kill objective names it,
////   while the area still picks it and a player's strike still kills it.
//// - The creature's faction is not touched, and `hostile_to` and `attackable` stay the
////   faction's, so a click, a quest offer and a refusal code read what they read for any
////   creature, but for the creatures that fight on sight (`fights_on_sight`): a creature a
////   kill objective names, which a player can target, of Friendly To All (219), with no chosen
////   faction and no activate spell. Its `hostile_to` and `attackable` are true for both
////   player factions, so the map aggroes it and an area picks it, while its 0x262 keeps
////   faction 219.

import genesis_prime/data/gap
import genesis_prime/data/table/creature2.{type Creature2, Creature2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string

/// The Creature2 uiFlags bit the client draws a lying body by (`Creature2.uiFlags.bit8`).
const drawn_dead_flag = 0x100

/// The Creature2 uiFlags bit that makes the client refuse a player's target at the unit
/// (`SetPlayerTarget`, `0x14055b0e0`; the refusal is stated in the clause of record
/// `0x14039d4a0.faction`, on the uiFlags `SetUnitCreature`, `0x140458a40`, copies from the row).
/// A creature of a Friendly faction (219) shows Hostile only while it holds a threat entry
/// (`GetUnitDispositionTo`, `0x14045a950`): scenery or a script actor.
const untargetable_ui_flag = 0x4000

/// The Creature2 flags bit that lets only a creature's own activate spell, or a spell whose
/// cast group names it, target it (`Creature2.flags.bit0`, `0x1403b44b0`).
const untargetable_flag = 0x1

/// The Creature2 ids the kill objectives of the tables name, for `fights`, read once for a
/// load. `kills` holds the QuestObjective ids the load accepted from the kill table.
pub fn kill_named(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
) -> Set(Int) {
  target_group.kill_targets(tables:, kills:)
  |> list.flat_map(fn(target) {
    target_group.placed_creatures(tables:, placed: target.1)
  })
  |> set.from_list
}

/// Whether a player's area may pick the creature of the Creature2 row: a creature the client
/// draws as a lying body is no pick unless a kill objective names it (`kill_named`), and one of
/// `passed_by` is none at all.
pub fn area_pickable(
  kill_named kill_named: Set(Int),
  creature creature: Creature2,
) -> Bool {
  !list.contains(passed_by, creature.id)
  && { !drawn_dead(creature:) || set.contains(kill_named, creature.id) }
}

/// The Ultraform Reapers (Creature2 58265 and 58281), which no area picks: a server choice.
/// The client refuses each as a target (uiFlags bit 0x4000) and the server cannot bring one down
/// to fight, so a kill by an area would pay for no fight. Every kill objective that counts one
/// counts other creatures of its group too (TargetGroup 9097 and 9096).
const passed_by = [58_265, 58_281]

/// Whether the client draws the creature of the Creature2 row as a lying body (its uiFlags have
/// bit 8).
pub fn drawn_dead(creature creature: Creature2) -> Bool {
  int.bitwise_and(creature.ui_flags, drawn_dead_flag) != 0
}

/// Whether a player cannot target the creature of the Creature2 row (its flags have bit 0).
pub fn untargetable(creature creature: Creature2) -> Bool {
  int.bitwise_and(creature.flags, untargetable_flag) != 0
}

/// Whether the client refuses a player's target at the creature of the Creature2 row (its uiFlags
/// have bit 0x4000).
pub fn refused_as_target(creature creature: Creature2) -> Bool {
  int.bitwise_and(creature.ui_flags, untargetable_ui_flag) != 0
}

/// Whether the creature of the Creature2 row takes part in combat. Never when
/// `refused_as_target`, whatever names it or holds a row for it. A creature a kill
/// objective names does (`kill_named`). Any other does not when the client draws it as a lying body, or
/// when it has no attack row of its own (`has_attack_row`, `creature_kind.has_row`) and either
/// its flags have bit 0 (a player cannot target it) or it gives or receives a quest
/// (`gives_or_receives_quest`, `creature_quest.gives_or_receives_quest`): the client holds no
/// attack for a creature, so only a retail record gives one. A creature that never strikes
/// (`no_strike`: a prop, Jabbit or Splorg that `creature_attack_guess` judged no guess and no
/// retail page gives an attack) does not, whether or not a kill objective names it, so it
/// starts no fight; a player may still attack and kill it, which the area pick and the
/// strike's own checks decide.
pub fn fights(
  kill_named kill_named: Set(Int),
  has_attack_row has_attack_row: Bool,
  no_strike no_strike: Bool,
  gives_or_receives_quest gives_or_receives_quest: Bool,
  creature creature: Creature2,
) -> Bool {
  let unarmed_bystander =
    !has_attack_row && { untargetable(creature:) || gives_or_receives_quest }
  !refused_as_target(creature:)
  && !no_strike
  && area_pickable(kill_named:, creature:)
  && { set.contains(kill_named, creature.id) || !unarmed_bystander }
}

/// Whether an attacker that a Soldier event brings takes part in combat: as `fights`, but
/// uiFlags bit 0x4000 (`refused_as_target`) does not keep it out. Every other reason does. The
/// client makes an attacker Hostile by its threat entry whatever its faction says
/// (`0x14045a950.threat_entry`), and no player can target one with that bit, so an area is what
/// strikes it. That such a creature attacks is a guess of this server.
pub fn attacker_fights(
  kill_named kill_named: Set(Int),
  has_attack_row has_attack_row: Bool,
  no_strike no_strike: Bool,
  gives_or_receives_quest gives_or_receives_quest: Bool,
  creature creature: Creature2,
) -> Bool {
  fights(
    kill_named:,
    has_attack_row:,
    no_strike:,
    gives_or_receives_quest:,
    creature: Creature2(
      ..creature,
      ui_flags: int.bitwise_and(
        creature.ui_flags,
        int.bitwise_not(untargetable_ui_flag),
      ),
    ),
  )
}

/// The faction "Friendly To All": Friendly to both player factions, so the client refuses a
/// player's damage spell at a unit of it (`0x1403ad540`).
const friendly_to_all_faction = 219

/// Whether the creature of the Creature2 row has an activate spell (`spell4IdActivate00` to
/// `03`).
fn has_activate_spell(creature: Creature2) -> Bool {
  list.any(
    [
      creature.spell4_id_activate00,
      creature.spell4_id_activate01,
      creature.spell4_id_activate02,
      creature.spell4_id_activate03,
    ],
    fn(spell) { spell != 0 },
  )
}

/// Whether the creature is a targetable, kill-named creature of Friendly To All with no chosen
/// faction (`has_override`, a `creature_faction` row): the creatures made Hostile and attackable
/// but for the activate-spell guess. It does not read `refused_as_target`: a creature with
/// uiFlags bit 0x4000 in the class stays Hostile and attackable, and fights only when a
/// Soldier event brings it (`attacker_fights`).
fn friendly_kill_target(
  kill_named kill_named: Set(Int),
  has_override has_override: Bool,
  creature creature: Creature2,
) -> Bool {
  creature.faction_id == friendly_to_all_faction
  && set.contains(kill_named, creature.id)
  && !untargetable(creature:)
  && !has_override
}

/// Whether the creature of the Creature2 row is Hostile and attackable whatever its faction
/// says (`fights` decides whether it fights: one with uiFlags bit 0x4000 does not). A
/// kill objective names the creature and a player can target it, yet its faction is
/// Friendly To All, so it is neither Hostile (the map sends it no `Approached`) nor attackable
/// (no area pick reaches it) and no player could fight it. A creature with a chosen faction
/// keeps that faction's reach. A creature with an activate spell stays out: a server guess,
/// since the client's data does not say what such a creature does with the spell, so the
/// creature may be a quest giver or an object (`class_of` counts them). That such a creature
/// strikes a player unprovoked is a server choice (approved 2026-12-03): no recording shows a
/// player attack on one, so the retail behaviour is not known.
pub fn fights_on_sight(
  kill_named kill_named: Set(Int),
  has_override has_override: Bool,
  creature creature: Creature2,
) -> Bool {
  friendly_kill_target(kill_named:, has_override:, creature:)
  && !has_activate_spell(creature)
}

/// The creatures that fight on sight in the client's tables, and the kill-named, targetable
/// creatures of Friendly To All that the activate-spell guess leaves out, each by Creature2 id.
pub type Class {
  Class(fighting: List(Int), left_out_by_activate_spell: List(Int))
}

/// The class over the tables; `has_override` says whether a creature has a `creature_faction`
/// row.
pub fn class_of(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  has_override has_override: fn(Int) -> Bool,
) -> Class {
  let kill_named = kill_named(tables:, kills:)
  let candidates =
    creature2.all(tables)
    |> list.filter(fn(creature) {
      friendly_kill_target(
        kill_named:,
        has_override: has_override(creature.id),
        creature:,
      )
    })
  let #(left_out, fighting) = list.partition(candidates, has_activate_spell)
  Class(
    fighting: list.map(fighting, fn(creature) { creature.id }),
    left_out_by_activate_spell: list.map(left_out, fn(creature) { creature.id }),
  )
}

/// The coverage lines for the class: how many creatures fight on sight and how many are left
/// out by the activate-spell guess, each with how many have a spawn row in the world database
/// (`spawned` holds the Creature2 ids of its spawn rows).
pub fn class_report(
  class class: Class,
  spawned spawned: Set(Int),
) -> List(String) {
  let counted = fn(ids: List(Int)) {
    "creatures "
    <> int.to_string(list.length(ids))
    <> ", with spawns "
    <> int.to_string(list.count(ids, set.contains(spawned, _)))
  }
  [
    "Kill-named creatures of Friendly To All that fight on sight: "
      <> counted(class.fighting),
    "Kill-named creatures of Friendly To All left out by the activate spell guess: "
      <> counted(class.left_out_by_activate_spell)
      <> ", Creature2 ids "
      <> string.join(
      list.map(class.left_out_by_activate_spell, int.to_string),
      ", ",
    ),
  ]
}

/// What the rule leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Creatures that cannot be attacked and strike",
      missing: "a creature whose Creature2 flags have bit 0 and that has no attack row of its own (kind, auto-attack or special) never aggroes, approaches, strikes or casts, since the client holds no creature attack and a player cannot target it. The retail record (database genesis_929r) gives a row to such creatures that are hostile to a player and spawned in the world database; the coverage run counts them, with those a kill objective names, which fight whatever the rows (unless a prop, Jabbit or Splorg, which never strikes), and the test over them lists them by Creature2 id; in a database without the retail rows the others strike no one. A hazard, mine or security beam with no retail row has no known strike: its source is an open question",
    ),
    gap.Entry(
      area: "Creatures that give or receive a quest and strike",
      missing: "a creature that gives or receives a quest, has no attack row of its own (kind, auto-attack or special) and is not named by a kill objective never aggroes, approaches, strikes or casts, whatever its faction: an approved server choice (2026-12-06), since the client holds no creature attack. A quest giver with an attack row of its own (the retail record's) keeps fighting",
    ),
    gap.Entry(
      area: "Creatures that fight on sight",
      missing: "a kill-named, targetable creature of Friendly To All with an activate spell (Creature2 33030, 38780, 42140 and 48517) does not fight on sight and is not attackable, a guess: the client's data does not say what such a creature does with its spell, so it may be a quest giver or an object; the coverage measure counts them",
    ),
    gap.Entry(
      area: "Creatures that fight on sight",
      missing: "that a creature of faction 219 that a kill objective names fights a player unprovoked is a server choice, a guess: no recording shows a player attack on one and the client's data holds no such rule",
    ),
    gap.Entry(
      area: "Creatures that fight on sight",
      missing: "only a creature of faction 219 is made Hostile and attackable on sight (one with uiFlags bit 0x4000 fights only when a Soldier event brings it); a kill-named, targetable creature of another faction Friendly to both player factions (Creature2 7537, faction 539, and 30896, faction 342) is still not Hostile and not attackable, so no player fights it",
    ),
    gap.Entry(
      area: "Creatures the client refuses as a target",
      missing: "a creature whose Creature2 uiFlags have bit 0x4000 never aggroes, strikes or holds a threat entry unless a Soldier event brings it, but its area pick (`area_pickable`) and its `attackable` are as for any other creature: no client rule removes it from an area hit, and no recording shows a player hit one. Of the five kill-named ones with spawns, an area spell reaches the Skeledroid Scrappers 26326, 26327 and 26630 (faction 219, kept Hostile and Attackable through `friendly_kill_target`, a server choice) though no stored spawn of one fights, and passes the Ultraform Reapers 58265 and 58281 (faction 198) by, a server choice: the retail record gives a Reaper attacks, and the server never sends the message that changes a unit's flags (0x889), so none comes down to fight",
    ),
    gap.Entry(
      area: "Creatures drawn dead",
      missing: "a creature drawn as a lying body is still struck by a single-target strike: it takes damage, dies, pays kill credit and is thrown, because only the area pick (shown) reads `area_pickable` and only the fight's start reads `fights`; the client refuses a player's cast at a unit whose Creature2 flags have bit 0 (0x1403b44b0), so only a creature's own process or a crafted client reaches one",
    ),
  ]
}
