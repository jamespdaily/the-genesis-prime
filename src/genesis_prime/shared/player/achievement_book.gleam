//// The list of a character's achievement entries that a play sends the client (0x00AE), the
//// view of the entries the client holds after it, and the update a completion sends of the
//// entries it changed (0x00AF).
////
//// The client sets each listed entry by id and only for an id that has an Achievement row
//// (SetAchievementEntry 0x140643f00, `opcode.0xae`), so a stored row whose id the table does
//// not hold is not sent. A row whose flags have bit 4 is a guild's achievement, whose points the
//// client adds to the guild's and not the player's (`Achievement.flags.4`), so it is not sent
//// either. The client does not read the entries' order; the server sends them in ascending id
//// order, which keeps the list the same from one login to the next.

import genesis_prime/data/gap
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/achievement_list.{
  type AchievementList, AchievementList,
}
import genesis_prime/data/message/achievement_update.{AchievementUpdate}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/table/achievement
import genesis_prime/data/table/id.{AchievementId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldAchievement}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// Whether the client holds an entry of this Achievement row: a guild's row (flags bit 4) is
/// not sent, since the client adds its points to the guild's and not the player's
/// (`Achievement.flags.4`). The list and the view are decided by it alike.
pub fn is_listed(row row: achievement.Achievement) -> Bool {
  int.bitwise_and(row.flags, guild_flag) == 0
}

/// The list a play sends for the entries the store holds: the ones the Achievement table
/// has a row for that is not a guild's, in ascending id order.
pub fn list(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> AchievementList {
  let known =
    list.filter(held, fn(entry) {
      achievement.get(tables:, id: AchievementId(entry.achievement_id))
      |> result.map(fn(row) { is_listed(row:) })
      |> result.unwrap(False)
    })
  AchievementList(
    entries: list.sort(known, fn(a, b) {
      int.compare(a.achievement_id, b.achievement_id)
    })
    |> list.map(entry_of),
  )
}

/// The entries the client holds after the play's list, by Achievement id: the ones `list` sends.
/// Prerequisite types 7 and 201 read these (`0x14049f770`, `0x14049f810`), and an id not in them
/// measures 0.
pub fn view(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> Dict(Int, AchievementEntry) {
  list(tables:, held:).entries
  |> list.map(fn(entry) { #(entry.achievement_id, entry) })
  |> dict.from_list
}

/// The view with an Achievement counted as earned, at a completion time that is not 0: the
/// words it holds stay. The server's choice for the rule of an achievement's own
/// `Achievement.prerequisiteId`, which can ask for the achievement itself (rows 5421 and 5422
/// do), so that the entry that completes it can be written.
pub fn counting_as_earned(
  view view: Dict(Int, AchievementEntry),
  achievement_id achievement_id: Int,
  completed_filetime completed_filetime: Int,
) -> Dict(Int, AchievementEntry) {
  let entry =
    result.unwrap(
      dict.get(view, achievement_id),
      AchievementEntry(
        achievement_id:,
        word_a: 0,
        word_b: 0,
        completed_filetime: 0,
      ),
    )
  dict.insert(
    view,
    achievement_id,
    AchievementEntry(
      ..entry,
      completed_filetime: case entry.completed_filetime {
        0 -> completed_filetime
        held -> held
      },
    ),
  )
}

/// The frames that tell the client the entries a completion changed (0x00AF, `opcode.0xaf`):
/// one frame holding each change with its whole new words and the remove bit 0, in the order
/// given, or none when nothing changed. The client raises AchievementGranted for a time that is
/// not 0 and adds the points again, so only an entry that changed is sent.
pub fn update_frames(changes changes: List(HeldAchievement)) -> List(Frame) {
  case changes {
    [] -> []
    _ -> [
      Frame(
        message_id: achievement_update.message_id,
        body: bit_stream.must(
          AchievementUpdate(remove: 0, entries: list.map(changes, entry_of)),
          achievement_update.encode,
        ),
      ),
    ]
  }
}

/// The entry of the message that carries a held achievement's whole words.
fn entry_of(entry: HeldAchievement) -> AchievementEntry {
  AchievementEntry(
    achievement_id: entry.achievement_id,
    word_a: entry.word_a,
    word_b: entry.word_b,
    completed_filetime: entry.completed_filetime,
  )
}

/// The save of the entries `changes` in a line, by their achievement ids in the order of the
/// changes.
pub fn save_named(changes changes: List(HeldAchievement)) -> String {
  "the save of the achievements "
  <> string.join(
    list.map(changes, fn(entry) { int.to_string(entry.achievement_id) }),
    ", ",
  )
}

/// The Achievement flags bit of a guild's achievement (`Achievement.flags.4`).
const guild_flag = 4

/// What the achievement list does not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Achievements",
      missing: "achievement progress of every type but 1 (a counter of kills, completed by the one kill of a creature), 2 (a counter of creatures a TargetGroup holds, killed), 3 (a counter of the quests completed that cannot be taken again), 5 (a checklist of creatures, ticked by a kill), 6 (a checklist of quests), 7 (a checklist of achievements, ticked by one of them completing in the same batch), 8 (a checklist of zones, ticked by a report of the zone or of a zone inside it), 9 (a checklist of items, ticked by the character gaining one), 15 (a counter of the uses of a creature), 16 (a checklist of creatures, ticked by the player's own use of one, a click), 35 (a counter of crafts that made an item), 37 (a tradeskill tier that an active tradeskill holds), 40 (a checklist of items, ticked by the character crafting one), 42 (the character's reputation level with a faction), 44 (a checklist of recipes, ticked by the character learning one), 45 (a counter of the quests of a list that are completed), 54 (the character's level), 57 (a public event won, by the rows that ask for no medal or bronze, and a dungeon won with the medal a row asks for or a better one), 62 (a counter of the completed path missions of the character's path), 63 (a counter of the completed path missions of one mission type), 72 (a counter of challenges completed), 76 (a counter of crafts that made one of a list's items), 80 (a checklist of items, ticked by the character consuming one), 82 (a counter of the uses of a creature), 101 (a checklist of taxi nodes, ticked by one the client shows open), 104 (a checklist of emotes used at creatures), 106 (a guild joined), 107 (a group joined), 108 (a friend added), 109 (a neighbour gained), 113 (a counter of decor bought), 130 (a counter of contracts of one level), 131 (a counter of PvE or PvP contracts) and 133 (a counter of contracts): of type 12 only 1296 and 1730 are earned, by the kill of a start zone's last boss (marked guesses), no rule earns or saves an entry of any other type, and every other row of a player's 0xAE list stays as the store holds it; type 75 (credits earned) is not earned, as no single event counts it",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 2 progress of the 2 rows that name no TargetGroup: Achievements 1457 and 2676 have objectId 0, so no kill or use ticks them",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 2 progress of a zone entered: a TargetGroup of type 1, 3, 9, 10, 11 or 12 holds a creature, so no TargetGroup holds a zone, and a zone entered ticks no type 2 row",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 2 progress in play: 76 of the 292 type 2 rows that name a TargetGroup (the 292 listed ones with objectId over 0) have no spawn row in the world data the server imported whose unit the group holds (measured on the play database's 11,889 distinct creature and faction pairs of its spawn rows, read as units of creature set 0), so no kill in play completes them; 4 of the 76 hold no Creature2 row at all",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 2 progress of a creature used: a use counts no type 2 row (a marked guess: all 90 retail texts of type 2 rows read Kill, Defeat or Destroy, and bezgelor maps type 2 to kills only), so a type 2 row whose text names a use is never completed",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 42 progress of a standing that fell below the row's level before the server counted it: a row completes at a reputation gain or at a play that finds the character at the level, so a level reached and lost with its save lost or refused is not made up",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 37 progress of an inactive tradeskill: it is not judged, since the client shows a tier only for an active tradeskill; the experience it keeps is judged when the skill is learned again",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 57 progress of a medal: the 24 rows of objectIdAlt 2 or 3 are not earned, as no medal of an event is counted; a row of objectIdAlt 0 or 1 is met by any win, a guess",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 57 progress of a dungeon: the rows of an event of publicEventTypeEnum 1 are not earned, since nothing tells the character that a dungeon ended, and the 2 rows that name PublicEvent 591 (Achievements 3583 and 5758), which the table lacks, are not earned",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 57 progress in play: a row whose PublicEvent the server does not run is never earned, since the server starts no such event, though the rules count the row",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 57 progress of the 13 rows behind Prerequisite 39296 (Achievements 1438, 3530, 3559, 3571, 3791, 3942, 3950, 4191, 5754, 5755, 5756, 5757 and 5759): it asks a unit level less than 1, which no character meets, so no win completes them",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 62 and type 63 progress in play: the server completes path missions of types 4, 5, 6, 7 and 17 alone, so a Settler or a Scientist completes none (6 of the 12 type 62 rows are theirs), and the type 63 rows of every mission type but 4, 5 and 7 never rise; of the missions it completes, the world data the server imported places targets for 84 of an Exile Soldier's, 76 of a Dominion Soldier's, 5 of an Exile Explorer's and 7 of a Dominion Explorer's, so a row that asks for more never completes",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 63 progress of Achievements 2904 and 2905: their prerequisites 18624 and 18641 ask condition type 67 (a completed path mission), which the server does not read, so no mission completes them",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 104 progress in play: 8 of the 12 achievements (4788, 5384, 5385, 5386, 6094, 6229, 6230 and 6231) name a creature with no spawn row in the world data the server imported, so an emote at it cannot happen in play",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 106 progress of a circle: Achievement 4884 is not earned, as circles are not built",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "types 130, 131 and 133 count a contract that a stand-in finishes, as its turn-in pays: nine contracts have an objective with no real rule (3 PvE of level 2, 5 PvE of level 3 and 1 PvP of level 2), so 6072 and 6075 count only contracts finished that way",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 35 progress of the 25 rows that name no item: their objectId is 0, so no craft counts for them",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 75 progress of the 3 rows (Achievements 4260, 4276 and 4277, \"Earn N platinum\", counted in copper): there is no single event of credits earned, so no rule counts them",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 44 progress of the 24 rows (of the 56 type 44 rows that count a slot) whose prerequisite is 1048, the tradeskill tier condition (tradeskill 2, tier 1): the row ticks only while the held tier of the tradeskill is exactly 1, so a character at a higher tier ticks none of them",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 44 progress of a recipe nothing gives (18 of the recipes the slots name): hidden variants (TradeskillSchematic2 flags bit 1) whose base recipe has no row, which no item teaches and no achievement reward names, so no grid craft finds them; the 4 achievements whose slots name them (2544, 2546, 2547 and 3301) have no other slot and never complete",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 54 progress of Achievement 7157: its prerequisite 44322 asks condition type 293, which the server does not read, so the level never completes it",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "the reward recipes 3502 (TradeskillAchievementReward row 2096, Achievement 5724) and 3510 (row 2097, Achievement 5746): no TradeskillSchematic2 row holds either, so no character is taught them",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 1, type 2 and type 5 progress of a kill owed for quests only: a member of a dungeon copy who did not hit the creature and is dead or far from the kill gets nothing, a server guess",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 8 and type 16 progress of a group: a zone entry and a use are the character's own, so a group member who did not enter the zone or click the creature gets nothing",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "progress of types 1, 2, 5, 7, 8, 9, 15, 16, 35, 37, 40, 42, 44, 54, 72, 76, 80, 82, 104 and 113 that a crash or a lost answer loses: the creatures a kill owes (types 1, 2 and 5), the levels a rise and the standings a reputation gain owe (types 54 and 42), the zones a report owes, the creatures a use owes (types 16, 15 and 82), the crafts of an item (types 35, 40 and 76), the tiers a tradeskill reaches (type 37), the items a gain and a use owe, the slots a learn or a spend of a recipe owes, what a challenge, a bought decor and an emote owe (types 72, 113 and 104) and the metas an achievement completing owes wait for the end of the input, a save the store refuses is not tried again, and a save of events whose answer is not seen ends the connection with the write possibly committed, so the end save holds no achievements and repeats nothing; the save of a judging with no answer ends nothing, and what events have owed by then is dropped; the next play judges again what the saved state still proves (completed quests, the level, learned recipes, completed achievements, completed path missions and, while they still hold, a reputation standing, a held item, an active tradeskill's tier, a friend and an open taxi node), and a guild or a group is judged again when its service tells it; a count of kills, uses, crafts, challenges, decor or emotes lost this way stays lost",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 5 progress of the 5 rows behind the world prime level (Achievements 7181, 7182, 7183, 7184 and 7186, Prerequisite 44587: type 290 equal to 1): the server tells every player a world prime level of 0, so they never tick; the 5 rows behind Prerequisite 44676 (type 290, at most the level, value 0; Achievements 4738, 4739, 4740, 4741 and 4743) tick; the 32 rows behind an or of type 193 and another condition, which the client never passes (an empty check), tick only while the other condition holds, and a prerequisite the gate cannot read is logged once as unread",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "effect 92 (Spell4Effects effectType 92, named AchievementAdvance in the client's enum of effect types at 0x140c34140): no client code reads it and no cast plays it, so the server advances no achievement by a spell",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 7 progress of the 41 checklist rows of 5 achievements that list a guild achievement (Achievements 4144, 4146, 5860, 7028 and 7194): the earn rule refuses a guild achievement, so a slot that lists one never ticks; 4 of the 5 are guild rows themselves, and the fifth, Achievement 7194, is a listed meta that lists 6 guild achievements, so it can never complete",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 7 progress of the 2 checklist rows of objectId 0 (Achievements 1813 and 1814, bit 1): the client drops a row of objectId 0, so they are no slots and each of the two achievements needs one slot less",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 9 progress of the 1 row that names no Item2 row (Achievement 3375, bit 0): no item event names it, so it never ticks",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 80 progress of the 4 rows of objectId 0 (Achievements 2619 and 6958: bits 0, 1 and 2 of the first, bit 0 of the second): the client drops a row of objectId 0, so they are no slots and each of the two achievements needs fewer slots",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 80 progress of an item given away, sold or deleted: a slot ticks only when the character uses the item up (a spend of its charge or a generic unlock), and the pairing of a use with consuming is a marked guess, as no retail record pairs a message with the type",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 9 progress of an item gained and gone before the server counted it: a play judges only the items the character then holds; a gain is any step that raises an item's held stacks, a marked guess as no retail record pairs a message with the type",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 1 progress in play: 86 of the 95 creatures the type 1 rows name have no spawn row in the world data the server imported (the 95 are those of the rows that can complete), so a kill of them cannot happen in play",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 5 progress in play: 246 of the 428 creatures the type 5 slots name have no spawn row in the world data the server imported (340 of the 539 slots), so a kill of them cannot happen in play",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 16 progress in play: a type 16 slot that names a creature that offers no spell click (datacubes, journals and creatures only a path unlocks, whose use the server does not read for achievements) or that has no spawn row in the world data the server imported is never ticked, and a type 16 achievement all of whose slots are such creatures never completes",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 16 progress of Achievement 2618: its prerequisite 6232 is a unit level less than 1, which no character meets, so no use of its creatures ticks it",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 1 progress of Achievement 2606: its prerequisite 6232 is a unit level less than 1, which no character meets, so no kill of its creature ticks it",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "the zone the client reports for a type 8 tick: the server trusts it, because it has no zone for a point of the ground, so a modified client can report any listed zone and complete any type 8 achievement",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 8 progress of zones 1301 and 1327: their WorldZone rows have allowAccess false and have no WorldLocation2 row, and no client reader of allowAccess is found, so whether a character can report them in play is open",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 9 and type 80 slots that the client's item cache leaves out: the client counts a slot only when its item cache (filled by the loader at 0x1404422f0) holds the item, and this server names a slot by its Item2 row alone, so it may need more slots than the client counts for the 358 checklist rows that name an Item2 row (183 of type 9, 175 of type 80); which Item2 rows the loader refuses is not read",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "type 6 progress of the development command `!quest N done`: it saves the quest without the store's turn-in, so it ticks no slot until the next play (a quest the server completes ticks through the normal turn-in)",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "the prerequisite a type 6 slot names in its AchievementChecklist row: the rule holds the slot back until it holds, but no client reader of the column is found, so whether the client does the same is open",
    ),
    gap.Entry(
      area: "Achievements",
      missing: "the 296 guild achievements (Achievement rows whose flags have the 4 bit set, 28 of them type 5 rows): the earn rule refuses them and the list leaves them out, since the client adds their points to the guild's and not the player's, and the server holds no guild's list",
    ),
  ]
}
