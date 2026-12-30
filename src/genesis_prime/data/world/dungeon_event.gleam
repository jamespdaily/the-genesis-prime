//// What no client row gives of the public event of a dungeon or a built expedition: the
//// order of its steps, when each goal beside them opens, which creature completes a script
//// goal, the time of its timer bonus, the points of its medals and what opens each door. The
//// map's event rule (genesis_prime/map/public_event) runs a record with the event's own rows.
////
//// The records are the rows of the dungeon tables (migrations 0158 and 0161), which hold each value's
//// evidence; the content load puts them (genesis_prime/root/content/dungeon).
////
//// ```
//// DungeonEvent ─▶ steps: [goals open at once] ─▶ next step when all are done
////             ├─▶ bonus: goals beside the steps, each with what opens it; no step waits
////             ├─▶ held: goals whose stored units appear only when the goal opens
////             └─▶ doors: creature (and prop) ─▶ the goals, or the use, that open it
//// ```
////
//// - **A row with a count of -1** never completes, so it is in no record.
//// - **The rows not run** stay out of the tracker, so it shows no goal that cannot be
////   finished: a guess of what a player should see.
//// - **A door with no record** stands open.

import genesis_prime/data/gap
import genesis_prime/data/table/id.{
  type Creature2Id, type PublicEventId, type PublicEventObjectiveId,
  type Spell4Id, type WorldLocation2Id, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/public_event.{type Circle} as _
import genesis_prime/data/world/target_group
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// `publicEventObjectiveTypeEnum` 4, ActivateTargetGroupChecklist: a goal of uses whose
/// tracker reads a mask of the used units' checklist indexes (`0x14007b2d0`).
pub const activate_checklist = 4

/// A creature whose death counts for a goal that names it, and what one death counts for.
pub type Weighed {
  Weighed(creature: Creature2Id, weight: Int)
}

/// Each of these creatures, one death of it counting 1.
pub fn each_once(creatures: List(Creature2Id)) -> List(Weighed) {
  list.map(creatures, Weighed(_, weight: 1))
}

/// One goal of a step of the event.
pub type Goal {
  /// Its row counts the kills of its TargetGroup, but a squad's
  /// (`genesis_prime/map/public_event`, `is_squad`) is done when all of it is dead.
  Counted(objective: PublicEventObjectiveId)
  /// The deaths of these creatures count for it, each by its weight: it needs its row's
  /// count, and one where the row has none.
  Named(objective: PublicEventObjectiveId, creatures: List(Weighed))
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
  /// A challenge: a blow of one of `spells` on a player in the run loses it, and it is won
  /// when the goal `boss`, which it opens with or after, has succeeded with none.
  Unhit(
    objective: PublicEventObjectiveId,
    spells: List(Spell4Id),
    boss: PublicEventObjectiveId,
  )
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
  /// When a player stands within `radius` of the spot, on the ground.
  AtPlace(spot: Spot, radius: Float)
}

/// The middle of the circle that opens a goal.
pub type Spot {
  /// The place of a WorldLocation2 row.
  AtLocation(place: WorldLocation2Id)
  /// A place no row holds.
  AtGround(x: Float, z: Float)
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
    event_id: PublicEventId,
    /// In order: each step opens when every one before it has succeeded, and all of its
    /// goals open at once.
    steps: List(List(Goal)),
    /// In the order they are judged, so one that waits for another comes after it.
    bonus: List(Bonus),
    /// `None` for an event with no goal of time.
    timer: Option(TimerBonus),
    /// `None` for an event whose rows give no medal points.
    medals: Option(Medals),
    /// The goals whose stored units are held back until the goal opens.
    held: List(PublicEventObjectiveId),
    /// A door with no record here is never sent a stand state.
    doors: List(Door),
    walks: List(Walk),
    windows: List(Window),
    waits: List(Wait),
  )
}

/// The prop the rule claims, `None` for a rule of every unit of its creature.
pub fn prop_of(door: Door) -> Option(Int) {
  case door {
    Door(..) -> None
    PropDoor(prop:, ..) -> Some(prop)
  }
}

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

/// The events of these records.
pub fn indexed(records records: List(DungeonEvent)) -> Events {
  Events(
    records:,
    by_event: records
      |> list.map(fn(record) { #(record.event_id, record) })
      |> dict.from_list,
  )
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

/// The objective rows the run holds: the goals, and the timer bonus where there is one.
pub fn objectives_run(record: DungeonEvent) -> List(PublicEventObjectiveId) {
  let goals = list.map(goals(record), fn(goal) { goal.objective })
  case record.timer {
    Some(timer) -> [timer.objective, ..goals]
    None -> goals
  }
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
    Named(creatures:, ..) -> list.map(creatures, fn(one) { one.creature.value })
    Counted(..) -> target_group.listed_creatures(tables:, group: row.object_id)
    UsedOf(..) | Used(..) | Arrived(..) | Walked(..) | Unhit(..) -> []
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
          Counted(..) | Named(..) | Arrived(..) | Walked(..) | Unhit(..) -> []
        }
      })
    list.append(used, list.map(walk_creatures(record), fn(id) { id.value }))
  })
  |> set.from_list
}

/// What the dungeons' events do not do, beside the rows each does not run, which the coverage
/// measure counts from the stored rows.
pub fn gaps() -> List(gap.Entry) {
  [
    "the limits of the medals of the dungeons' events are the server's choice, worked out from the goals that run",
    "that goals 554, 555 and 556 of Stormtalon's Lair open with their event, and Skullcano's 338 once Thunderfoot is dead, are this project's guesses",
    "goals 461, 464, 496, 499, 504, 629, 639, 333 and 365 of the open dungeons have no unit to spare, so a group that misses one of those units cannot get Gold in that run",
    "Stormtalon's Lair's goal of the Storm Totems (562) is not run: it needs eight, and two of the eight that retail players saw stand where only the Launch Pads lead",
    "that a player can reach each of Kel Voreth's six Forges, which their goal needs all of, and ten of its 12 Data Storages is checked by this project's own walk over the client's triangles only, and two Data Storages, at (463, 859) and (490, 940), are not shown to be reachable",
    "that all the units of an optional goal stand at once is a guess, as is where two of the Sanctuary's Totems of Flame and its Guardian stand",
    "the prisoners freed from a cage of Stormtalon's Lair and the Lopp freed from a sack in Skullcano do not run away, and a burnt War Supply looks the same afterwards",
    "the Totems of Flame of the Sanctuary burn nobody, so goal 1503 is not run",
    "19 challenge goals of the four open dungeons are not run, since a part of a fight they need is not built (blasters, cages, fire spheres, tornadoes, Channelers, Gusts, totem fire, relics, the ritual, Effigies, Laveka, the heat, the overload, three boss attacks that no stored kit holds and counted stacks), nor are the 4 \"Guide the rookie\" goals, whose rule is not known",
    "that a wipe leaves a challenge's time running, and that a failed challenge stays failed until the dungeon is made new, are this project's guesses",
    "the circles that open the challenge goals 846 and 1504, when goals 841, 942, 2382 and 2385 open, and that a hit is a strike that landed with a blow, are guesses",
    "the circle that opens a challenge goal ignores height",
    "no challenge goal's time or count rises or falls with the group's size",
    "nothing holds Skullcano's Mordechai until Octog is dead, so a group that kills him first cannot win goal 841",
    "no dungeon's \"Kill Enemies\" goal is run, since which creatures count for it is not known",
    "a player above or below a dungeon's level range earns none of its medal achievements, since the other way to them is a prerequisite (type 193) that always fails",
    "no guild achievement is earned for a dungeon's medal by a group of one guild",
    "the end window of a dungeon's event gives every player the award for the fewest deaths, first place with 0 deaths, since no deaths and no other participants are sent",
    "a dungeon has no lockout, so it can be made new and won for pay without limit",
    // Read from the client's Lua (PublicEventStats.lua, `BuildDungeonMedalScreen`), not seen
    // in the client.
    "that the medals button of the end window of a dungeon's event lists its optional goals is not seen on a live client",
    "nothing holds Kel Voreth's Grond until the Blood Pit is done, so he can be killed first, and his kill then counts when his step opens",
    "the walls around Drokk and Trogun (Creature2 34155) stand open in their fights, since a boss fight casts spells and shuts no door",
    "which of Kel Voreth's two further Osun doors its second gate is, and which step opens each of its doors, are another server's",
    "after a dungeon's map crashes its run starts again at its first goal, but a player comes back where it stood, so one that a goal had moved stands in a part that no way leads out of",
    "that a closed door stops the player's own movement is not seen on a live client",
    "four quests of Kel Voreth cannot be finished, since they count a level 50 Veteran boss and only the Normal ones stand: Quest2 9340, 9845 and 9846 count Trogun's, and 9360 counts Drokk's",
    "Kel Voreth's Blood Pit Gate (Creature2 32777) is not placed, since no prop of it is known",
    "Stormtalon's Lair places no Overseer Drift-Catcher, who stands behind the Launch Pads where no walk reaches, and of its other minibosses only Arcanist Breeze-Binder",
    "4 of the 31 places of Stormtalon's Lair where retail players saw creatures hold none, since the walk that placed them, on a grid of 2 m, found no floor there",
    "a quest of Stormtalon's Lair, Quest2 9362, cannot be finished, since it counts the level 50 Veteran Aethros and only the Normal one stands",
    "which stone wall of Stormtalon's Lair stands at which place is read from the client's names of their rows, and no row says it",
    "the Torine Spirit-Relics and Selene's ritual are not built in the Sanctuary of the Swordmaiden, so she stands ready from the start behind the temple's shut door",
    "the client's files give no walk from the Sanctuary's wings to its temple, so three teleport pads, this project's guess, carry a player there, and there is no pad back: a player who left a wing unfinished has to jump into the pit, which leads to the start",
    "23 of the 139 places of the Sanctuary where retail players saw creatures are on a hub platform or on no floor that a walk reaches, so no creature stands there",
    "four quests of the Sanctuary cannot be finished, since they count a level 50 Veteran boss and only the Normal ones stand: Quest2 9346, 9849 and 9850 count Selene's, and 9366 counts Skash's",
    "a player who left its group inside the Sanctuary gets its 30 seconds anew each time a pad or the pit moves it, so it can put off its removal",
    "where a player starts in the Sanctuary of the Swordmaiden is this project's guess",
    "five optional goals of the Sanctuary (501, 502, 503, 630 and 641) count each creature killed, though their type counts groups of them, so they are probably easier than retail's",
    "that the exit portals of Stormtalon's Lair and the Sanctuary stand at the client's places WorldLocation2 51099 and 51100 is this project's guess: a retail record puts the Sanctuary's exit 48 units away",
    "which creature the Sanctuary's vine doors, boss walls and temple door are, and that the vine doors and boss walls stand open from the start and in the boss fights, are this project's guesses",
    "the ride of Skullcano's lift (Creature2 25365) is not shown, and there is no way down from the upper part",
    "where the console of Skullcano's lift stands is this project's guess, as is that it moves its user only after Octog's death",
    "which creature each door of Skullcano is, and when it opens, are this project's guesses",
    "1 of the 80 places of Skullcano where retail players saw creatures, a Redmoon Gold Hoarder's, is on no floor that a walk reaches, so no creature stands there",
    "where Skullcano's lift sets a player down is this project's guess, so the Redmoon Furyspitter retail players saw beside that place is not placed",
    "four quests of Skullcano cannot be finished, since they count a level 50 Veteran boss and only the Normal ones stand: Quest2 9344, 9847 and 9848 count Mordechai's, and 9364 counts Octog's",
    "the client's message 0x07EA of kind 36, sent when the dialog of Skullcano's boat opens, is logged and left unanswered",
    "that Skullcano's exit stands at WorldLocation2 51101 and returns a player to WorldLocation2 45623 is this project's guess",
    "one placeholder door that Skullcano's area files name has no model in the client, so it bars nothing",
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
    "Outpost M-13's marauders steal nothing, and its goal to stop the theft (252) is not run",
    "no asteroid falls in Outpost M-13, no embryo wakes at a dead miner or stands in the hall, and a broken Hive Pod frees nobody",
    "Outpost M-13 has no space helmet, low gravity or cinematic, and its two parked ships are claimed by no unit",
    "Outpost M-13's Exit Panel moves the player who uses it and not the group",
    "Outpost M-13's Exit Panel is closed once its event is over, so a player still on the ship then leaves by a recall",
    "a player of level 50 is not scaled down in Outpost M-13",
    "the Hive Queen of Outpost M-13 has the creature formula's health, where a retail record gives 10,489",
    "3 of the 7 special abilities of Outpost M-13's two bosses are left out: Spell4 49350, 53868 and 53424",
    "one player who stands still elsewhere holds up Outpost M-13's goal of the cargo hold for the whole group",
    "that 12 marauders stand in Outpost M-13's cargo hold, and where, is read from retail sightings, a guess",
    "The Gauntlet runs the same fights every time: the Bash Brothers, The Handler, the Charnel Chamber with its three bosses, Pyro and Maniac, and Showtime never come",
    "The Gauntlet has no Golden Skulls, tokens, score, Splorg or dance-off, and saving a contestant counts nothing",
    "The Gauntlet has no electric beams, announcer, cameras, penalty boxes or flight cinematic",
    "The Gauntlet's Swarm Pit has no waves: its 15 creatures stand at once, and its goal ends with three named ones",
    "all gates of The Gauntlet are open from the start, as which step opened which is in neither the client nor the retail record",
    "both teams of The Gauntlet are seen, where retail showed only the opposing one",
    "there is no way out of The Gauntlet before its end, and a second exit that retail players saw in the shuttle is not placed",
    "one player who stands still holds up The Gauntlet's goals 1818, 1842, 1977, 1857 and 1858 for the whole group",
    "10 of the 35 specials of The Gauntlet's creatures are left out, so Jakra, Zynri and the Darkspur Bandits have only the guessed attack, and Shock King has the creature formula's health where retail pages give 82,094",
    "The Gauntlet is not in the group finder, has no Veteran version or medals and does not scale a level 50 player down, its timer runs from the event's start, and where its teams, most of its arena creatures and the heights of its products stand are guesses",
  ]
  |> list.map(fn(missing) { gap.Entry(area: "Dungeons", missing:) })
}
