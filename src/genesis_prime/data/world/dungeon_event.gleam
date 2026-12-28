//// What no client row gives of the public event of a dungeon or a built expedition: the
//// order of its steps, when each goal beside them opens, which creature completes a script
//// goal, the time of its timer bonus, the points of its medals and what opens each door. The
//// map's event rule (genesis_prime/map/public_event) runs a record with the event's own rows.
////
//// ```
//// DungeonEvent ─▶ steps: [goals open at once] ─▶ next step when all are done
////             ├─▶ bonus: goals beside the steps, each with what opens it; no step waits
////             ├─▶ held: goals whose stored units appear only when the goal opens
////             └─▶ doors: creature (and prop) ─▶ the goals, or the use, that open it
//// ```
////
//// - **Records:** Kel Voreth's (PublicEvent 161), Stormtalon's Lair's (145), the
////   Sanctuary of the Swordmaiden's (166), Skullcano's (148), Infestation's (95) and
////   Fragment Zero's (680).
//// - **Fragment Zero's** order of steps is bezgelor's guess. That 4421 and 4420 are done at
////   Jo's and Syrus's own spots (WorldLocation2 48716 and 48726), not at their rows' places,
////   and which airlock door opens after which goal are this project's guesses. 4641 and 4642
////   are talks, done as uses of the unit. The friendly Skeech (Creature2 67991) stands for the
////   event though no goal names it.
//// - **Fragment Zero's walks** go by the client's splines (`World.3180.escort_splines`):
////   Captain Hugo from his cell to the airlock (21838, 21841, then straight by WorldLocation2
////   48672 and 48529 to 49299), back to the ship (21842, 21920), and the friendly Skeech
////   (21412). No spline goes through the airlock: the one straight line from 21841's end to
////   49299 passes through the wall beside the second door, worked out from the client's
////   models, where the way by those two rows crosses only the two doors. He stops at the
////   nodes of 21842 whose eventId is 1, 2 and 3.
////   The client leaves what completes 4655 and 4447 to the server
////   (`PublicEventObjective.type_25`). That 4655 ends with his pause at his door, 4641 waits
////   for him at the airlock and 4447 ends as he reaches the ship is this project's reading of
////   the goals' texts; that 4655 comes right after he is found is worked out from the place
////   its direction points to (`QuestDirection.2352`). Which Creature2 stands when
////   (`Creature2.68860` has their descriptions), and which Skeech lie in wait where, are
////   guesses.
//// - **The areas** of 4430, 4443 (Fragment Zero) and 1005 (Infestation) are another server's
////   (bezgelor), and those of 4426, 4427 and 4429 (Fragment Zero's airlocks) this project's,
////   all guesses: the client gives each a marker of radius 1 and no area, and a group can
////   pass a marker by or wait away from it at a shut door.
//// - **The orders** are retail guides' and another server's (bezgelor). No row gives one:
////   no objective has a parent or a display order. The goals' texts agree: 445 says the
////   Blood Pit is fought through first, 313 "gain access to the summoning area".
//// - **The Sanctuary's second step** is its three wings' bosses, in any order (bezgelor).
//// - **Skullcano's** steps are 322 (Thunderfoot), 323 (Octog) and 324 (Mordechai, Creature2
////   24489 or 24895 by name), in bezgelor's order.
//// - **445**'s row names TargetGroup 3972, a group of races (184 and 278) that holds the
////   three bosses too. The server counts bezgelor's four pit creatures instead (a guess,
////   bezgelor's), since the row's own text says "You must fight your way through the Blood
////   Pit before you can progress": counted by the group, the bosses' deaths would finish it.
//// - **Infestation's** steps are 1005 (reach the deck), 228 (close 3 vents), 1007 (seal 6
////   breaches), 1438 (find the Medical Bay), 230 (medical supplies) and then 229 (kill 6
////   parasites) with 1500 (the boss): bezgelor's order, a guess, made simpler. bezgelor
////   opens the breaches when a player goes down into the Cargo Bay. 1438's row names no
////   place; its circle is WorldLocation2 32902's, that the row gives it this use a guess.
////   The breaches and the parasites are held until their step (guesses, bezgelor's).
//// - **449** and **314** are script objectives. Creature2 32531 and 32533 are described
////   "e449 - Forgemaster Trogun - Normal / Veteran", so the death of either completes 449.
////   The death of Stormtalon (17163) completes 314.
//// - **3202, 3201, 3204 and 3203** read "within 40 minutes", "within 40 minutes", the
////   Sanctuary's 60 and Skullcano's 45; Infestation's 4703 is 18 minutes by its row's
////   failure time. That the limit itself is too late is a guess; bezgelor still gives the
////   bonus at exactly the limit.
//// - **A row with a count of -1** (1695, 1692, 1700, 1989) never completes, so it is in no
////   list.
//// - **Fragment Zero's bonus goals** (`PublicEvent.680.optional_rows`): the Skeech hunt is
////   open from the start and the eggs and recordings from Jo, the crates from the Biomatics
////   airlock and the panels from the chamber behind it (bezgelor's). The tiers of 50, 100 and
////   200 Skeech open one after the other (this project's guess: their TargetGroup holds only
////   the level 6 Skeech). Goals 4454 and 4455 open at the moment 4448 does, whose recordings they
////   name (a guess). A cargo crate (`Creature2.67965`) is spent by its use and a recording
////   (`Creature2.68856`, clicked as `0x140c48c00` says) stays for the other players. The eggs
////   (`Creature2.68811`) die to count, and the panels (`Creature2.68856`) are used.
//// - **The rows not run** stay out of the tracker, so it shows no goal that cannot be
////   finished: a guess of what a player should see.
//// - **The doors** are stored units (migrations 0107, 0127, 0129 and 0139), each claiming a
////   prop of the dungeon's area files. Which creature stands at which prop and which step
////   opens it are bezgelor's in Kel Voreth. Stormtalon's Lair's four stone walls take the
////   client's names of their Creature2 rows ("e312 - Stone wall - Blade-Wind Door"). The
////   Sanctuary's temple door, and what stands open in the Lair and the Sanctuary, are this
////   project's guesses. So is which creature each of Skullcano's doors is and when it opens:
////   the branch doors are Creature2 32942, a cave door by its name, and the iris door 32943,
////   "Mordechai Door". A door that no step opens stands open. Infestation's three doors are
////   all Creature2 22494, so each rule names its prop, a guess by the creature's name: the
////   airlock opens
////   after 228 (bezgelor, from a retail tester), the hallway's after 1007 (bezgelor's
////   guess), and the Medical Bay's at the use of the panel 22662, which the client offers
////   every player (prerequisite 1050).
//// - **The medals' points** are bezgelor's guess. With none, the client shows each medal
////   as reached (DungeonMedals.lua, `nPoints >= nBronze`). Infestation's rows give no
////   medal points.

import genesis_prime/data/gap
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, type PublicEventId, type PublicEventObjectiveId,
  type WorldLocation2Id, Creature2Id, PublicEventId, PublicEventObjectiveId,
  WorldLocation2Id, WorldZoneId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/public_event.{type Circle, Circle} as _
import genesis_prime/data/world/target_group
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// `publicEventObjectiveTypeEnum` 4, ActivateTargetGroupChecklist: a goal of uses whose
/// tracker reads a mask of the used units' checklist indexes (`0x14007b2d0`).
pub const activate_checklist = 4

/// One goal of a step of the event.
pub type Goal {
  /// Its row counts the kills of its TargetGroup.
  Counted(objective: PublicEventObjectiveId)
  /// The deaths of these creatures count for it: it needs as many as its row's count, and
  /// one where the row has none.
  Named(objective: PublicEventObjectiveId, creatures: List(Creature2Id))
  /// Uses of the units of these creatures count for it, each unit once; a `spent` unit
  /// leaves every player's sight once it is counted, until the copy is new.
  UsedOf(
    objective: PublicEventObjectiveId,
    creatures: List(Creature2Id),
    spent: Bool,
  )
  /// Uses of the units its row's TargetGroup lists count for it.
  Used(objective: PublicEventObjectiveId)
  /// The players who stand at its row's WorldLocation2, or in `further`, count for it;
  /// `place` is where a row that names none is held.
  Arrived(
    objective: PublicEventObjectiveId,
    place: Option(WorldLocation2Id),
    further: Option(ArrivalArea(Int)),
  )
  /// It is done when the walk of `creature` has reached `mark`.
  Walked(objective: PublicEventObjectiveId, creature: Creature2Id, mark: Mark)
}

/// Where an arrival goal counts a player. A record names a zone by its WorldZone id; the
/// map's run holds the ids of that zone and of those inside it.
pub type ArrivalArea(zone) {
  /// Within the circle on the ground.
  InCircle(circle: Circle)
  /// In the zone, or in one inside it.
  InZone(zone: zone)
}

/// A point of a creature's walk that a goal reads.
pub type Mark {
  /// A pause of the walk has passed.
  AtPause
  /// The walk is over.
  AtEnd
}

/// Whether a walker stops when no living player is close to it.
pub type Company {
  WithTheGroup
  Alone
}

/// One part of a walk, in order.
pub type Part {
  /// The client's Spline2 `id` from its second node to its second-last, reached by a straight
  /// way, and held after the node of each ambush's eventId.
  Spline(id: Int, ambushes: List(Ambush))
  /// A straight way to the WorldLocation2 row.
  Straight(to: WorldLocation2Id)
  Pause(ms: Int)
}

/// The walker stops at the node with `event_id` until the stored spawns of `creatures` are
/// all dead, at most `at_most_ms`. Those creatures stand only from its arrival there.
pub type Ambush {
  Ambush(event_id: Int, creatures: List(Creature2Id), at_most_ms: Int)
}

/// A walk that `creature` makes once in a run, from when the goal `opens` is open.
pub type Walk {
  Walk(
    creature: Creature2Id,
    opens: PublicEventObjectiveId,
    company: Company,
    parts: List(Part),
  )
}

/// The creature stands from when the goal `from` is open, or from the event's start, until the
/// goal `until` is open, or for good. A window that has closed stays closed after the event's
/// end, until the copy is new.
pub type Window {
  Window(
    creature: Creature2Id,
    from: Option(PublicEventObjectiveId),
    until: Option(PublicEventObjectiveId),
  )
}

/// The goal `objective` opens only once the walk of `creature` has reached `mark`.
pub type Wait {
  Wait(objective: PublicEventObjectiveId, creature: Creature2Id, mark: Mark)
}

/// A goal beside the steps: no step waits for it, and it ends with the event.
pub type Bonus {
  Bonus(goal: Goal, opens: BonusOpening)
}

/// When a bonus goal opens.
pub type BonusOpening {
  /// From the event's start.
  WithEvent
  /// When this goal opens.
  WithGoal(PublicEventObjectiveId)
  /// When this goal has succeeded.
  AfterGoal(PublicEventObjectiveId)
}

/// An objective that succeeds when the event ends in less than `within_ms`.
pub type TimerBonus {
  TimerBonus(objective: PublicEventObjectiveId, within_ms: Int)
}

/// The points at which the client's window shows each medal.
pub type Medals {
  Medals(bronze: Int, silver: Int, gold: Int)
}

/// A door of the dungeon that its event opens and shuts, stored units of a creature, each
/// of which claims a prop of the dungeon's area files.
pub type Door {
  /// Every unit of the creature.
  Door(
    creature: Creature2Id,
    /// The goals of the step whose success opens it, every one of them; none for a door
    /// that stands open from the start.
    opened_by: List(PublicEventObjectiveId),
  )
  /// The unit of the creature that claims the prop `prop`.
  PropDoor(creature: Creature2Id, prop: Int, opens: Opening)
}

/// What opens a door that claims one prop.
pub type Opening {
  /// The success of every one of these goals.
  AfterGoals(List(PublicEventObjectiveId))
  /// A use of a unit of the creature.
  AfterUse(used: Creature2Id)
}

/// One dungeon's event.
pub type DungeonEvent {
  DungeonEvent(
    /// The dungeon or expedition, as the gaps name it.
    name: String,
    event_id: PublicEventId,
    /// In order: each step opens when every one before it has succeeded, and all of its
    /// goals open at once.
    steps: List(List(Goal)),
    /// In the order they are judged, so one that waits for another comes after it.
    bonus: List(Bonus),
    timer: TimerBonus,
    /// `None` for an event whose rows give no medal points.
    medals: Option(Medals),
    /// The goals whose stored units are held back until the goal opens.
    held: List(PublicEventObjectiveId),
    /// The rows that are not run.
    unrun: List(PublicEventObjectiveId),
    /// A door with no record here is never sent a stand state.
    doors: List(Door),
    walks: List(Walk),
    windows: List(Window),
    waits: List(Wait),
    /// What this dungeon's event does not do, beside what every record lacks (`gaps`).
    gaps: List(String),
  )
}

/// The middle of the Incubation's airlock, whose doors stand 15.7 to each side of it
/// (`0148_fragment_zero_doors.sql`): this project's guess.
const incubation_airlock =
  Some(InCircle(Circle(x: 9680.8, z: -6098.5, radius: 16.0)))

/// The middle of the Biomatics' airlock, whose doors stand 15.2 to each side of it: this
/// project's guess.
const biomatics_airlock =
  Some(InCircle(Circle(x: 10_117.7, z: -6117.8, radius: 16.0)))

/// The Life-Overseer's Creche, WorldZone 4623, which holds the markers of the two goals on
/// the way to Captain Hugo: another server's (bezgelor), a guess.
const life_overseers_creche = Some(InZone(4623))

/// Round the hall of Infestation's first goal, 26 units wide, its middle 16.6 from the
/// goal's marker: another server's (bezgelor), a guess.
const infestation_first_hall =
  Some(InCircle(Circle(x: 0.03, z: 71.0, radius: 50.0)))

const kel_voreth =
  DungeonEvent(
    name: "Kel Voreth",
    event_id: PublicEventId(161),
    steps: [
      [
        Named(
          PublicEventObjectiveId(445),
          creatures: [
            Creature2Id(51_068),
            Creature2Id(51_069),
            Creature2Id(50_991),
            Creature2Id(50_992),
          ],
        ),
      ],
      [Counted(PublicEventObjectiveId(444))],
      [Counted(PublicEventObjectiveId(446))],
      [
        Named(
          PublicEventObjectiveId(449),
          creatures: [Creature2Id(32_531), Creature2Id(32_533)],
        ),
      ],
    ],
    bonus: [],
    timer: TimerBonus(PublicEventObjectiveId(3202), within_ms: 2_400_000),
    medals: Some(Medals(bronze: 4250, silver: 6750, gold: 8350)),
    held: [],
    doors: [
      Door(Creature2Id(32_778), opened_by: [PublicEventObjectiveId(445)]),
      Door(Creature2Id(32_779), opened_by: [PublicEventObjectiveId(444)]),
      Door(Creature2Id(54_221), opened_by: [PublicEventObjectiveId(446)]),
      Door(Creature2Id(34_155), opened_by: []),
    ],
    unrun: [
      PublicEventObjectiveId(447),
      PublicEventObjectiveId(448),
      PublicEventObjectiveId(450),
      PublicEventObjectiveId(451),
      PublicEventObjectiveId(453),
      PublicEventObjectiveId(456),
      PublicEventObjectiveId(457),
      PublicEventObjectiveId(459),
      PublicEventObjectiveId(461),
      PublicEventObjectiveId(845),
      PublicEventObjectiveId(846),
      PublicEventObjectiveId(847),
      PublicEventObjectiveId(869),
      PublicEventObjectiveId(975),
      PublicEventObjectiveId(976),
      PublicEventObjectiveId(977),
      PublicEventObjectiveId(5178),
      PublicEventObjectiveId(5344),
    ],
    walks: [],
    windows: [],
    waits: [],
    gaps: [
      "nothing holds Kel Voreth's Grond until the Blood Pit is done, so he can be killed first, and his kill then counts when his step opens",
      "the walls around Drokk and Trogun (Creature2 34155) stand open in their fights, since a boss fight casts spells and shuts no door",
      "which of Kel Voreth's two further Osun doors its second gate is, and which step opens each of its doors, are another server's",
      "that a closed door stops the player's own movement is not seen on a live client",
      "four quests of Kel Voreth cannot be finished, since they count a level 50 Veteran boss and only the Normal ones stand: Quest2 9340, 9845 and 9846 count Trogun's, and 9360 counts Drokk's",
      "Kel Voreth's Blood Pit Gate (Creature2 32777) is not placed, since no prop of it is known",
    ],
  )

/// Why the records' doors cannot be run.
pub type DoorRefusal {
  /// The creature has two rules for one prop, or two that name none: a unit would stand
  /// by one of them and not the other.
  TwoDoorRules(creature: Creature2Id)
  /// The creature has a rule that claims a prop beside one that claims none: the unit of
  /// that prop would stand by either.
  PropBesideNone(creature: Creature2Id)
}

/// Whether no unit of the records' door creatures has two rules.
pub fn door_refusal(records: List(DungeonEvent)) -> Result(Nil, DoorRefusal) {
  // A creature stands in more than one dungeon under one rule, as the boss walls do.
  let rules =
    list.flat_map(records, fn(record) { record.doors })
    |> list.unique
  list.try_each(rules, fn(rule) {
    let others =
      list.filter(rules, fn(other) {
        other != rule && other.creature == rule.creature
      })
    let twice = list.any(others, fn(other) { prop_of(other) == prop_of(rule) })
    let beside_none =
      prop_of(rule) != None
      && list.any(others, fn(other) { prop_of(other) == None })
    case twice, beside_none {
      True, _ -> Error(TwoDoorRules(creature: rule.creature))
      False, True -> Error(PropBesideNone(creature: rule.creature))
      False, False -> Ok(Nil)
    }
  })
}

/// The prop the rule claims, `None` for a rule of every unit of its creature.
pub fn prop_of(door: Door) -> Option(Int) {
  case door {
    Door(..) -> None
    PropDoor(prop:, ..) -> Some(prop)
  }
}

/// The key under which the load notes the records' doors as checked; nothing reads it.
const doors_key: table_store.DerivedKey(Nil) =
  table_store.DerivedKey("DungeonDoorRules")

/// Fails the load for records whose door rules `door_refusal` refuses.
pub fn derivation() -> table_store.Derivation {
  use _tables <- table_store.derivation(key: doors_key)
  door_refusal(records())
  |> result.map_error(fn(refusal) {
    case refusal {
      TwoDoorRules(creature:) ->
        "Creature2 " <> int.to_string(creature.value) <> " has two door rules"
      PropBesideNone(creature:) ->
        "Creature2 "
        <> int.to_string(creature.value)
        <> " has a door rule with a prop beside one without"
    }
  })
}

const stormtalons_lair =
  DungeonEvent(
    name: "Stormtalon's Lair",
    event_id: PublicEventId(145),
    steps: [
      [Counted(PublicEventObjectiveId(312))],
      [Counted(PublicEventObjectiveId(313))],
      [Named(PublicEventObjectiveId(314), creatures: [Creature2Id(17_163)])],
    ],
    bonus: [],
    timer: TimerBonus(PublicEventObjectiveId(3201), within_ms: 2_400_000),
    medals: Some(Medals(bronze: 1500, silver: 6000, gold: 7600)),
    held: [],
    doors: [
      Door(Creature2Id(35_180), opened_by: [PublicEventObjectiveId(312)]),
      Door(Creature2Id(40_735), opened_by: []),
      Door(Creature2Id(36_078), opened_by: [PublicEventObjectiveId(313)]),
      Door(Creature2Id(36_079), opened_by: []),
    ],
    unrun: [
      PublicEventObjectiveId(464),
      PublicEventObjectiveId(539),
      PublicEventObjectiveId(540),
      PublicEventObjectiveId(554),
      PublicEventObjectiveId(555),
      PublicEventObjectiveId(556),
      PublicEventObjectiveId(557),
      PublicEventObjectiveId(558),
      PublicEventObjectiveId(559),
      PublicEventObjectiveId(561),
      PublicEventObjectiveId(562),
      PublicEventObjectiveId(828),
      PublicEventObjectiveId(842),
      PublicEventObjectiveId(843),
      PublicEventObjectiveId(844),
      PublicEventObjectiveId(2380),
      PublicEventObjectiveId(2381),
      PublicEventObjectiveId(2382),
      PublicEventObjectiveId(2487),
      PublicEventObjectiveId(4867),
      PublicEventObjectiveId(5177),
      PublicEventObjectiveId(5343),
    ],
    walks: [],
    windows: [],
    waits: [],
    gaps: [
      "Stormtalon's Lair places no Overseer Drift-Catcher, who stands behind the Launch Pads where no walk reaches, and of its other minibosses only Arcanist Breeze-Binder",
      "4 of the 31 places of Stormtalon's Lair where retail players saw creatures hold none, since the walk that placed them, on a grid of 2 m, found no floor there",
      "a quest of Stormtalon's Lair, Quest2 9362, cannot be finished, since it counts the level 50 Veteran Aethros and only the Normal one stands",
      "which stone wall of Stormtalon's Lair stands at which place is read from the client's names of their rows, and no row says it",
    ],
  )

const swordmaiden =
  DungeonEvent(
    name: "the Sanctuary of the Swordmaiden",
    event_id: PublicEventId(166),
    steps: [
      [Counted(PublicEventObjectiveId(479))],
      [
        Counted(PublicEventObjectiveId(480)),
        Counted(PublicEventObjectiveId(483)),
        Counted(PublicEventObjectiveId(486)),
      ],
      [Counted(PublicEventObjectiveId(492))],
    ],
    bonus: [],
    timer: TimerBonus(PublicEventObjectiveId(3204), within_ms: 3_600_000),
    medals: Some(Medals(bronze: 9400, silver: 11_600, gold: 14_300)),
    held: [],
    doors: [
      // A guess that this is the temple's door: its name, "Sanctum Door", and the map's one
      // boss door.
      Door(
        Creature2Id(29_894),
        opened_by: [
          PublicEventObjectiveId(480),
          PublicEventObjectiveId(483),
          PublicEventObjectiveId(486),
        ],
      ),
      // A guess that these are the vine doors: the name "Torine Route Door" and their model.
      Door(Creature2Id(39_856), opened_by: []),
      // A guess that these are the boss walls: the name "Generic Boss Door" and their model.
      Door(Creature2Id(44_332), opened_by: []),
    ],
    unrun: [
      PublicEventObjectiveId(481),
      PublicEventObjectiveId(482),
      PublicEventObjectiveId(493),
      PublicEventObjectiveId(494),
      PublicEventObjectiveId(495),
      PublicEventObjectiveId(496),
      PublicEventObjectiveId(497),
      PublicEventObjectiveId(499),
      PublicEventObjectiveId(500),
      PublicEventObjectiveId(501),
      PublicEventObjectiveId(502),
      PublicEventObjectiveId(503),
      PublicEventObjectiveId(504),
      PublicEventObjectiveId(505),
      PublicEventObjectiveId(613),
      PublicEventObjectiveId(614),
      PublicEventObjectiveId(615),
      PublicEventObjectiveId(627),
      PublicEventObjectiveId(628),
      PublicEventObjectiveId(629),
      PublicEventObjectiveId(630),
      PublicEventObjectiveId(639),
      PublicEventObjectiveId(641),
      PublicEventObjectiveId(655),
      PublicEventObjectiveId(661),
      PublicEventObjectiveId(662),
      PublicEventObjectiveId(1366),
      PublicEventObjectiveId(1468),
      PublicEventObjectiveId(1469),
      PublicEventObjectiveId(1470),
      PublicEventObjectiveId(1503),
      PublicEventObjectiveId(1504),
      PublicEventObjectiveId(1506),
      PublicEventObjectiveId(2211),
      PublicEventObjectiveId(2212),
      PublicEventObjectiveId(2383),
      PublicEventObjectiveId(2384),
      PublicEventObjectiveId(2385),
      PublicEventObjectiveId(2386),
      PublicEventObjectiveId(2387),
      PublicEventObjectiveId(5180),
      PublicEventObjectiveId(5346),
    ],
    walks: [],
    windows: [],
    waits: [],
    gaps: [
      "the Torine Spirit-Relics and Selene's ritual are not built in the Sanctuary of the Swordmaiden, so she stands ready from the start behind the temple's shut door",
      "the client's files give no walk from the Sanctuary's wings to its temple, so three teleport pads, this project's guess, carry a player there, and there is no pad back: a player who left a wing unfinished has to jump into the pit, which leads to the start",
      "23 of the 139 places of the Sanctuary where retail players saw creatures are on a hub platform or on no floor that a walk reaches, so no creature stands there",
      "four quests of the Sanctuary cannot be finished, since they count a level 50 Veteran boss and only the Normal ones stand: Quest2 9346, 9849 and 9850 count Selene's, and 9366 counts Skash's",
      "a player who left its group inside the Sanctuary gets its 30 seconds anew each time a pad or the pit moves it, so it can put off its removal",
      "where a player starts in the Sanctuary of the Swordmaiden is this project's guess",
      "that the exit portals of Stormtalon's Lair and the Sanctuary stand at the client's places WorldLocation2 51099 and 51100 is this project's guess: a retail record puts the Sanctuary's exit 48 units away",
      "Elder Moldwood Ravager, Flame-Crazed Demon and Lifeweaver Guardian are not placed in the Sanctuary of the Swordmaiden",
      "which creature the Sanctuary's vine doors, boss walls and temple door are, and that the vine doors and boss walls stand open from the start and in the boss fights, are this project's guesses",
    ],
  )

const skullcano =
  DungeonEvent(
    name: "Skullcano",
    event_id: PublicEventId(148),
    steps: [
      [Counted(PublicEventObjectiveId(322))],
      [Counted(PublicEventObjectiveId(323))],
      [
        Named(
          PublicEventObjectiveId(324),
          creatures: [Creature2Id(24_489), Creature2Id(24_895)],
        ),
      ],
    ],
    bonus: [],
    timer: TimerBonus(PublicEventObjectiveId(3203), within_ms: 2_700_000),
    medals: Some(Medals(bronze: 6300, silver: 8800, gold: 10_600)),
    held: [],
    doors: [
      Door(Creature2Id(32_942), opened_by: [PublicEventObjectiveId(322)]),
      // The wall by Octog, a guess that it stands open.
      Door(Creature2Id(44_332), opened_by: []),
      Door(Creature2Id(32_943), opened_by: [PublicEventObjectiveId(323)]),
    ],
    unrun: [
      PublicEventObjectiveId(321),
      PublicEventObjectiveId(328),
      PublicEventObjectiveId(329),
      PublicEventObjectiveId(333),
      PublicEventObjectiveId(334),
      PublicEventObjectiveId(335),
      PublicEventObjectiveId(336),
      PublicEventObjectiveId(337),
      PublicEventObjectiveId(338),
      PublicEventObjectiveId(339),
      PublicEventObjectiveId(340),
      PublicEventObjectiveId(362),
      PublicEventObjectiveId(364),
      PublicEventObjectiveId(365),
      PublicEventObjectiveId(372),
      PublicEventObjectiveId(376),
      PublicEventObjectiveId(440),
      PublicEventObjectiveId(820),
      PublicEventObjectiveId(838),
      PublicEventObjectiveId(839),
      PublicEventObjectiveId(840),
      PublicEventObjectiveId(841),
      PublicEventObjectiveId(941),
      PublicEventObjectiveId(942),
      PublicEventObjectiveId(943),
      PublicEventObjectiveId(944),
      PublicEventObjectiveId(5179),
      PublicEventObjectiveId(5345),
    ],
    walks: [],
    windows: [],
    waits: [],
    gaps: [
      "the ride of Skullcano's lift (Creature2 25365) is not shown, and there is no way down from the upper part",
      "where the console of Skullcano's lift stands is this project's guess, as is that it moves its user only after Octog's death",
      "which creature each door of Skullcano is, and when it opens, are this project's guesses",
      "1 of the 80 places of Skullcano where retail players saw creatures, a Redmoon Gold Hoarder's, is on no floor that a walk reaches, so no creature stands there",
      "where Skullcano's lift sets a player down is this project's guess, so the Redmoon Furyspitter retail players saw beside that place is not placed",
      "four quests of Skullcano cannot be finished, since they count a level 50 Veteran boss and only the Normal ones stand: Quest2 9344, 9847 and 9848 count Mordechai's, and 9364 counts Octog's",
      "the client's message 0x07EA of kind 36, sent when the dialog of Skullcano's boat opens, is logged and left unanswered",
      "that Skullcano's exit stands at WorldLocation2 51101 and returns a player to WorldLocation2 45623 is this project's guess",
      "one placeholder door that Skullcano's area files name has no model in the client, so it bars nothing",
    ],
  )

const infestation =
  DungeonEvent(
    name: "Infestation",
    event_id: PublicEventId(95),
    steps: [
      [
        Arrived(
          PublicEventObjectiveId(1005),
          place: None,
          further: infestation_first_hall,
        ),
      ],
      [Used(PublicEventObjectiveId(228))],
      [Used(PublicEventObjectiveId(1007))],
      [
        Arrived(
          PublicEventObjectiveId(1438),
          place: Some(WorldLocation2Id(32_902)),
          further: None,
        ),
      ],
      [Used(PublicEventObjectiveId(230))],
      [
        Named(PublicEventObjectiveId(229), creatures: [Creature2Id(22_669)]),
        Named(PublicEventObjectiveId(1500), creatures: [Creature2Id(26_833)]),
      ],
    ],
    bonus: [],
    timer: TimerBonus(PublicEventObjectiveId(4703), within_ms: 1_080_000),
    medals: None,
    held: [
      PublicEventObjectiveId(1007),
      PublicEventObjectiveId(229),
      PublicEventObjectiveId(1500),
    ],
    doors: [
      PropDoor(
        Creature2Id(22_494),
        prop: 1_070_889,
        opens: AfterGoals([PublicEventObjectiveId(228)]),
      ),
      PropDoor(
        Creature2Id(22_494),
        prop: 2_209_465,
        opens: AfterGoals([PublicEventObjectiveId(1007)]),
      ),
      PropDoor(
        Creature2Id(22_494),
        prop: 1_070_904,
        opens: AfterUse(used: Creature2Id(22_662)),
      ),
    ],
    unrun: [
      PublicEventObjectiveId(231),
      PublicEventObjectiveId(1006),
      PublicEventObjectiveId(4699),
      PublicEventObjectiveId(4698),
    ],
    walks: [],
    windows: [],
    waits: [],
    gaps: [
      "Infestation's optional goals to heal the shiphands (231), rescue them (1006) and tag the cargo (4699), and its Veteran goal (4698), are not run",
      "the fumes of Infestation's vents, its quake, its dark, the lines spoken and the vent that lets a creature out are not shown, and a vent looks the same before and after it is closed",
      "Infestation's six breaches all open at once, where retail players saw them open one after the other",
      "the last door of Infestation does not shut behind the group",
      "Infestation's boss strikes with the creatures' guessed attack",
      "one player who stands still elsewhere holds up Infestation's Medical Bay goal for the whole group",
      "the circle of an arrival goal of Infestation ignores height",
      "that Infestation's first goal also counts within 50 of (0.03, 71), a circle whose middle is 16.6 from its marker, is another server's guess",
      "the parasites of Infestation's last step (goals 229 and 1500) are not marked as targets",
      "that a player can walk Infestation from its start to its exit is checked by this project's own fill of the client's triangles, not by the client's movement",
    ],
  )

const fragment_zero =
  DungeonEvent(
    name: "Fragment Zero",
    event_id: PublicEventId(680),
    steps: [
      [Arrived(PublicEventObjectiveId(4397), place: None, further: None)],
      [Arrived(PublicEventObjectiveId(4422), place: None, further: None)],
      [
        Named(
          PublicEventObjectiveId(4425),
          creatures: [Creature2Id(67_999), Creature2Id(68_000)],
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4426),
          place: None,
          further: incubation_airlock,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4421),
          place: Some(WorldLocation2Id(48_716)),
          further: None,
        ),
      ],
      [
        Counted(PublicEventObjectiveId(4423)),
        Counted(PublicEventObjectiveId(4449)),
        Counted(PublicEventObjectiveId(4450)),
        Used(PublicEventObjectiveId(4424)),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4427),
          place: None,
          further: incubation_airlock,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4429),
          place: None,
          further: biomatics_airlock,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4420),
          place: Some(WorldLocation2Id(48_726)),
          further: None,
        ),
      ],
      [
        Counted(PublicEventObjectiveId(4417)),
        Used(PublicEventObjectiveId(4432)),
      ],
      [Arrived(PublicEventObjectiveId(4418), place: None, further: None)],
      [
        Arrived(
          PublicEventObjectiveId(4430),
          place: None,
          further: life_overseers_creche,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4443),
          place: None,
          further: life_overseers_creche,
        ),
      ],
      [Counted(PublicEventObjectiveId(4444))],
      [Used(PublicEventObjectiveId(4445))],
      [
        Walked(
          PublicEventObjectiveId(4655),
          creature: Creature2Id(68_886),
          mark: AtPause,
        ),
      ],
      [Arrived(PublicEventObjectiveId(4446), place: None, further: None)],
      [Used(PublicEventObjectiveId(4641))],
      [
        Walked(
          PublicEventObjectiveId(4447),
          creature: Creature2Id(68_860),
          mark: AtEnd,
        ),
      ],
      [Used(PublicEventObjectiveId(4642))],
    ],
    bonus: [
      Bonus(Counted(PublicEventObjectiveId(4416)), WithEvent),
      Bonus(
        Counted(PublicEventObjectiveId(4584)),
        AfterGoal(PublicEventObjectiveId(4416)),
      ),
      Bonus(
        Counted(PublicEventObjectiveId(4585)),
        AfterGoal(PublicEventObjectiveId(4584)),
      ),
      Bonus(
        Counted(PublicEventObjectiveId(4586)),
        AfterGoal(PublicEventObjectiveId(4585)),
      ),
      Bonus(
        UsedOf(
          PublicEventObjectiveId(4448),
          creatures: [Creature2Id(67_967), Creature2Id(67_968)],
          spent: False,
        ),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(4454)),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(4455)),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        Named(
          PublicEventObjectiveId(4632),
          creatures: [Creature2Id(68_811), Creature2Id(68_812)],
        ),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        UsedOf(
          PublicEventObjectiveId(4431),
          creatures: [Creature2Id(67_965)],
          spent: True,
        ),
        WithGoal(PublicEventObjectiveId(4429)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(4635)),
        WithGoal(PublicEventObjectiveId(4420)),
      ),
    ],
    timer: TimerBonus(PublicEventObjectiveId(4690), within_ms: 1_800_000),
    medals: None,
    held: [PublicEventObjectiveId(4425)],
    doors: [
      PropDoor(
        Creature2Id(65_769),
        prop: 16_071_773_869_041,
        opens: AfterGoals([PublicEventObjectiveId(4425)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 16_316_587_004_913,
        opens: AfterGoals([PublicEventObjectiveId(4426)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 52_694_960_002_010,
        opens: AfterGoals([PublicEventObjectiveId(4427)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 52_798_039_217_114,
        opens: AfterGoals([PublicEventObjectiveId(4429)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 46_372_768_142_324,
        opens: AfterGoals([PublicEventObjectiveId(4418)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 46_269_688_927_220,
        opens: AfterGoals([PublicEventObjectiveId(4430)]),
      ),
    ],
    unrun: [
      PublicEventObjectiveId(4684),
      PublicEventObjectiveId(4686),
      PublicEventObjectiveId(4693),
    ],
    walks: [
      // Captain Hugo goes from his cell to his room's door, stops, and runs to the airlock.
      Walk(
        creature: Creature2Id(68_886),
        opens: PublicEventObjectiveId(4655),
        company: Alone,
        parts: [
          Spline(21_838, ambushes: []),
          Pause(5000),
          Spline(21_841, ambushes: []),
          Straight(WorldLocation2Id(48_672)),
          Straight(WorldLocation2Id(48_529)),
          Straight(WorldLocation2Id(49_299)),
        ],
      ),
      // His way back to the ship, with the group and through three ambushes.
      Walk(
        creature: Creature2Id(68_860),
        opens: PublicEventObjectiveId(4447),
        company: WithTheGroup,
        parts: [
          Spline(
            21_842,
            ambushes: [
              Ambush(1, [Creature2Id(69_062)], at_most_ms: 90_000),
              Ambush(2, [Creature2Id(69_063)], at_most_ms: 90_000),
              Ambush(
                3,
                [Creature2Id(69_064), Creature2Id(69_065)],
                at_most_ms: 90_000,
              ),
            ],
          ),
          Spline(21_920, ambushes: []),
        ],
      ),
      // The friendly Skeech.
      Walk(
        creature: Creature2Id(67_991),
        opens: PublicEventObjectiveId(4422),
        company: Alone,
        parts: [Spline(21_412, ambushes: [])],
      ),
    ],
    windows: [
      Window(
        Creature2Id(67_961),
        from: None,
        until: Some(PublicEventObjectiveId(4655)),
      ),
      Window(
        Creature2Id(68_886),
        from: Some(PublicEventObjectiveId(4655)),
        until: Some(PublicEventObjectiveId(4447)),
      ),
      Window(
        Creature2Id(68_860),
        from: Some(PublicEventObjectiveId(4447)),
        until: Some(PublicEventObjectiveId(4642)),
      ),
      Window(
        Creature2Id(68_854),
        from: Some(PublicEventObjectiveId(4642)),
        until: None,
      ),
    ],
    waits: [
      Wait(
        PublicEventObjectiveId(4641),
        creature: Creature2Id(68_886),
        mark: AtEnd,
      ),
    ],
    gaps: [
      "Captain Hugo cannot be hurt and his way back cannot fail, and the Skeech that lie in wait for him attack only players",
      "Captain Hugo does not run on into the ship after his last talk (spline 21963), says none of his lines and casts no Life-Overseer's Boon, and the Veteran version's runner (Creature2 69695) is not used",
      "the 45 units beyond which Captain Hugo waits and the ambushes' 90 s are another server's; that he runs his way at his creature's own run speed (15 units a second out, 10 on the way back) is this project's guess, as the client takes a path's speed from the server; his pause of 5 s, where the Skeech lie in wait and which of them do are this project's guesses or that server's",
      "Fragment Zero's goals of 100 cargo crates (4684) and of 250 Skeech (4686) are not run: 100 crates do not stand, and whether they belong to the Veteran version is not known",
      "Fragment Zero's goal of the ship's Black Box (4693) is not run: no unit of it was found among the Creature2 rows its \"Black Box\" texts name, ids 69764 to 69860 and 70380 to 70420, and the loot tables of item 1190",
      "a recording of Fragment Zero does not enter the lore collection",
      "a recording of Fragment Zero used before Jo is found counts nothing: the player can use it again once she is",
      "the Xenobite eggs that hatch (Creature2 69132 and 69133) are not placed",
      "a knockback can slide a Xenobite egg",
      "that Fragment Zero's tiers of 50, 100 and 200 Skeech open one after the other, and that all its cargo crates stand at once, are guesses",
      "Fragment Zero has no low gravity, space helmet, bone trap, security beam, hologram or objective ring",
      "Fragment Zero's five bosses strike with the creatures' guessed attack, and nothing scales with the group's size",
      "the ambushers of Fragment Zero are not marked as targets",
      "Quest2 10126, the expedition's quest, does not complete at the event's success",
      "a player above level 9 enters Fragment Zero at its own level, where the client's documentation says retail scaled it down",
      "no Ambusher or Trapper of Fragment Zero stands anywhere but at the ambush",
      "the arrival circles of Fragment Zero ignore height, so a player on a floor above or below a circle counts",
      "that any room of the Life-Overseer's Creche counts for the two goals on the way to Captain Hugo is another server's guess, and so the second (4443) is done together with the first (4430) and never shows as open",
      "that goals 4426, 4427 and 4429 also count within 16 of the middle of their airlock is this project's guess",
      "the first step of Fragment Zero shows no number of players waited for, since the client reads no needed count for its type",
      "one player who stands still elsewhere holds up each goal of Fragment Zero that waits for all",
      "the creatures of Fragment Zero's wings chase in straight lines",
      "that a player can walk Fragment Zero from its start to its exit is checked by this project's own fill of the client's triangles, not by the client's movement",
      "a player of Fragment Zero whose kept return place a house recall replaced is returned to its faction's first transport",
    ],
  )

/// The events of the built dungeons and expeditions as the content load puts them
/// (genesis_prime/root/content/dungeon), which every reader takes from the tables.
pub opaque type Events {
  Events(
    records: List(DungeonEvent),
    by_event: Dict(PublicEventId, DungeonEvent),
  )
}

/// The content table of the value.
pub const content_table = "dungeon_event"

/// The events of the dungeons and expeditions the server runs, which the content load puts.
pub fn built() -> Events {
  Events(
    records: records(),
    by_event: records()
      |> list.map(fn(record) { #(record.event_id, record) })
      |> dict.from_list,
  )
}

/// The records in code, which `built` and the table load's checks read.
fn records() -> List(DungeonEvent) {
  [
    kel_voreth,
    stormtalons_lair,
    swordmaiden,
    skullcano,
    infestation,
    fragment_zero,
  ]
}

/// The events of the load the tables are read with.
fn read(tables: table_store.Tables) -> Events {
  table_store.content_of(tables:, table: content_table, id: 0)
}

/// The events of the dungeons and expeditions the server runs.
pub fn all(tables tables: table_store.Tables) -> List(DungeonEvent) {
  read(tables).records
}

/// The record of the event, `Error(Nil)` for an event that has none.
pub fn of_event(
  tables tables: table_store.Tables,
  event_id event_id: PublicEventId,
) -> Result(DungeonEvent, Nil) {
  dict.get(read(tables).by_event, event_id)
}

/// The points of the event's medals, each 0 for an event with no record or no points.
pub fn medals(
  tables tables: table_store.Tables,
  event_id event_id: PublicEventId,
) -> Medals {
  of_event(tables:, event_id:)
  |> result.map(fn(record) { record.medals })
  |> result.unwrap(None)
  |> option.unwrap(Medals(bronze: 0, silver: 0, gold: 0))
}

/// The WorldLocation2 row of an arrival goal's circle: the record's `place`, else its
/// objective row's, and row 0, which no table holds, for a goal with neither.
pub fn arrival_location(
  row row: public_event_objective.PublicEventObjective,
  place place: Option(WorldLocation2Id),
) -> WorldLocation2Id {
  option.unwrap(place, WorldLocation2Id(row.world_location2_id))
}

/// The creatures of the record's walks: each walker, each window's and each ambusher.
fn walk_creatures(record: DungeonEvent) -> List(Creature2Id) {
  list.flatten([
    list.map(record.walks, fn(walk) { walk.creature }),
    list.map(record.windows, fn(window) { window.creature }),
    list.flat_map(record.walks, fn(walk) {
      use part <- list.flat_map(walk.parts)
      case part {
        Spline(ambushes:, ..) ->
          list.flat_map(ambushes, fn(ambush) { ambush.creatures })
        Straight(..) | Pause(..) -> []
      }
    }),
  ])
}

/// The WorldLocation2 rows of the record's arrival circles, 0 for a goal with none.
fn arrival_locations(
  tables tables: table_store.Tables,
  record record: DungeonEvent,
) -> List(WorldLocation2Id) {
  use goal <- list.filter_map(goals(record))
  case goal {
    Arrived(objective:, place:, ..) ->
      public_event_objective.get(tables:, id: objective)
      |> result.map(arrival_location(row: _, place:))
    _ -> Error(Nil)
  }
}

/// The WorldLocation2 rows the record's walks go straight to.
fn walk_locations(record: DungeonEvent) -> List(WorldLocation2Id) {
  use walk <- list.flat_map(record.walks)
  use part <- list.filter_map(walk.parts)
  case part {
    Straight(to:) -> Ok(to)
    Spline(..) | Pause(..) -> Error(Nil)
  }
}

/// Each row a record names must be an objective of its event, each creature of a named
/// goal, a door or a walk, and of the use that opens a door, must be in the tables, and so must
/// each arrival goal's circle and each place a walk goes straight to.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "dungeon events",
      column: "Creature2 id of a goal, a door or a walk",
      to_table: "Creature2",
      missing: fn(tables) {
        list.flat_map(records(), creatures_named)
        |> list.filter(fn(id) { result.is_error(creature2.get(tables:, id:)) })
        |> list.map(fn(id) { id.value })
      },
    ),
    table_store.Requirement(
      from_table: "dungeon events",
      column: "PublicEventObjective id of the event",
      to_table: "PublicEventObjective",
      missing: fn(tables) {
        use record <- list.flat_map(records())
        named(record)
        |> list.filter(fn(id) {
          case public_event_objective.get(tables:, id:) {
            Ok(row) -> row.public_event_id != record.event_id.value
            Error(Nil) -> True
          }
        })
        |> list.map(fn(id) { id.value })
      },
    ),
    table_store.Requirement(
      from_table: "dungeon events",
      column: "WorldLocation2 id of an arrival goal or a walk",
      to_table: "WorldLocation2",
      missing: fn(tables) {
        list.flat_map(records(), arrival_locations(tables:, record: _))
        |> list.append(list.flat_map(records(), walk_locations))
        |> list.filter(fn(id) {
          result.is_error(world_location2.get(tables:, id:))
        })
        |> list.map(fn(id) { id.value })
      },
    ),
    table_store.Requirement(
      from_table: "dungeon events",
      column: "WorldZone id of an arrival goal's area",
      to_table: "WorldZone",
      missing: fn(tables) {
        use record <- list.flat_map(records())
        use goal <- list.filter_map(goals(record))
        case goal {
          Arrived(further: Some(InZone(id)), ..) ->
            case world_zone.get(tables:, id: WorldZoneId(id)) {
              Ok(_) -> Error(Nil)
              Error(Nil) -> Ok(id)
            }
          _ -> Error(Nil)
        }
      },
    ),
  ]
}

/// The goals of the record: its steps' in the steps' order, then its bonus goals.
pub fn goals(record: DungeonEvent) -> List(Goal) {
  list.append(
    list.flatten(record.steps),
    list.map(record.bonus, fn(beside) { beside.goal }),
  )
}

/// The creatures that count for each goal of the dungeons' events, with the World of the
/// goal's event: a named goal's creatures, or those its row's TargetGroup lists.
pub fn goal_creatures(
  tables tables: table_store.Tables,
) -> List(#(Int, List(Int))) {
  use record <- list.flat_map(all(tables:))
  use goal <- list.filter_map(goals(record))
  use event <- result.try(public_event.get(tables:, id: record.event_id))
  use row <- result.map(public_event_objective.get(tables:, id: goal.objective))
  #(event.world_id, case goal {
    Named(creatures:, ..) -> list.map(creatures, fn(id) { id.value })
    Counted(..) -> target_group.listed_creatures(tables:, group: row.object_id)
    UsedOf(..) | Used(..) | Arrived(..) | Walked(..) -> []
  })
}

/// The Creature2 ids the records need to stand whatever their own rows give: those their
/// goals of uses and talks name or whose TargetGroups list them, and the creatures of their
/// walks.
pub fn standing_creatures(tables tables: table_store.Tables) -> Set(Int) {
  list.flat_map(all(tables:), fn(record) {
    let used =
      list.flat_map(goals(record), fn(goal) {
        case goal {
          Used(objective:) ->
            public_event_objective.get(tables:, id: objective)
            |> result.map(fn(row) {
              target_group.listed_creatures(tables:, group: row.object_id)
            })
            |> result.unwrap([])
          UsedOf(creatures:, ..) -> list.map(creatures, fn(id) { id.value })
          Counted(..) | Named(..) | Arrived(..) | Walked(..) -> []
        }
      })
    list.append(used, list.map(walk_creatures(record), fn(id) { id.value }))
  })
  |> set.from_list
}

/// The creatures the record's goals, doors and walks name.
fn creatures_named(record: DungeonEvent) -> List(Creature2Id) {
  list.flatten([
    list.flat_map(goals(record), fn(goal) {
      case goal {
        Named(creatures:, ..) | UsedOf(creatures:, ..) -> creatures
        Counted(..) | Used(..) | Arrived(..) | Walked(..) -> []
      }
    }),
    list.flat_map(record.doors, fn(door) {
      case door {
        PropDoor(creature:, opens: AfterUse(used:), ..) -> [creature, used]
        PropDoor(creature:, opens: AfterGoals(_), ..) | Door(creature:, ..) -> [
          creature,
        ]
      }
    }),
    walk_creatures(record),
  ])
}

/// Every row the record names: its goals', its timer bonus's and those that are not run.
fn named(record: DungeonEvent) -> List(PublicEventObjectiveId) {
  list.flatten([
    list.map(goals(record), fn(goal) { goal.objective }),
    [record.timer.objective],
    record.unrun,
    list.map(record.walks, fn(walk) { walk.opens }),
    list.map(record.waits, fn(wait) { wait.objective }),
    option.values(
      list.flat_map(record.windows, fn(window) { [window.from, window.until] }),
    ),
  ])
}

/// What the dungeons' events do not do.
pub fn gaps() -> List(gap.Entry) {
  list.flat_map(records(), fn(record) {
    let medals = case record.medals {
      None -> []
      Some(_) -> [
        "the points of "
          <> record.name
          <> "'s medals are another server's guess",
        // Read from the client's Lua (PublicEventStats.lua, `BuildDungeonMedalScreen`),
        // not seen in the client.
        "the medals button of the end window of "
          <> record.name
          <> "'s event opens a list with no goals, because the goals it lists are among those not run",
      ]
    }
    list.flatten([
      [
        int.to_string(list.length(record.unrun))
        <> " goals of "
        <> record.name
        <> "'s event are not run, so its tracker shows none of them, which is a guess of what a player should see",
      ],
      medals,
      record.gaps,
    ])
  })
  |> list.map(fn(missing) { gap.Entry(area: "Dungeons", missing:) })
}
