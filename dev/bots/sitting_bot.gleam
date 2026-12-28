//// The sitting bot: a second player for a live sitting, played against a server
//// that is already running, so the person at the real client sees another
//// character appear in the same map, move, talk and leave.
////
//// ```
//// gleam run -m bots/sitting_bot -- --near "<character name>" | --place WORLD,ZONE,X,Y,Z [--minutes N] [--walk follow|circle|stand] [--as "<bot character name>"] [--press "<ability name or Spell4Base id>" --at "<character name>" [--press-every SECONDS]] [--faction ID] [--level N] [--trainer] [--equip] [--drop CREATURE2_ID] [--hunt CREATURE2_ID [--loot]] [--weapons-of "<character name>"] [--equip-answers FILE] [--ports STS,AUTH,GAME] [--prepare | --prepared]
//// ```
////
//// ```
////  the play database ◀── seat ── this tool ── TCP, as a client ──▶ the play server
////  (the named character's        │  sit: log in, enter, walk (follow the named
////   place, the bot's own)        │  character's moves or a circle), a chat line
////                                │  every 10 s, a whisper every 30 s, read what
////                                ▼  the server writes, print one line each
////                          stdout, and a summary when it leaves
////
////  --press: the faction of --at ─▶ ability.resolve ─▶ ability.equip (class, level,
////  faction, Novice set) ─▶ every --press-every s, 0x009A at --at's unit while in sight
//// ```
////
//// The database is the one the server uses, from PGHOST, PGPORT, PGUSER,
//// PGPASSWORD and PGDATABASE (so the play server's `genesis_play`); the server
//// is on this machine at the client's own ports, 6600 (STS), 23115 (auth) and
//// 24000 (game), which is where the play server listens whatever address it
//// hands the client (GENESIS_PLAY_ADDRESS, GENESIS_GAME_ADDRESS); `--ports STS,AUTH,GAME`
//// names three other ports (the soak run's own server). The tool is
//// refused when the named character does not exist or has no saved place.
//// - `--place WORLD,ZONE,X,Y,Z` takes the place of `--near`: the bot is seated at
////   that world, zone and position (`bots/sitting_bot/seat_rule`), with x, y and z whole
////   numbers or decimals, and facing 0, and there is no character to follow or to
////   whisper to. The run is refused, before any row is written, when the client's
////   tables hold no such World row or WorldZone row, or when a position is outside the
////   box `!go` keeps (x and z to 32768, y to 2048, either sign, the edge accepted). The
////   tables are read from `GENESIS_TABLE_DIR` (about 7 s). `--place` is for the full
////   run: with `--near`, `--prepare`, `--prepared` or `--press` it is refused. Its walk
////   is `stand` unless `--walk circle` is given, and `--walk follow` is refused.
//// - `--faction ID` and `--level N`, each given once, make the bot's character that
////   faction and that level with no `--press`. The faction is the Faction2 id of a
////   CharacterCreation row (166, the Dominion, or 167, the Exiles), no word names it;
////   a faction change does not change the items, so the bot keeps the set it has. The
////   level is from 1 to the highest the client's tables give (50) and needs its
////   XpPerLevel row; it is written with no saved experience and no saved health, so the
////   bot enters with the least experience of that level and full health. A number the
////   client's tables do not allow (`bots/sitting_bot/seat_rule`) refuses the run before
////   anything is written, and both are written in one transaction after the bot is
////   seated, each guarded by the login name. The tables are read from `GENESIS_TABLE_DIR`
////   (about 7 s). They are for the full run, with `--near` or `--place`: with `--prepare`,
////   `--prepared` or `--press` they are refused. The arguments' form is the tool's own
////   choice, not the client's.
//// - `--trainer` adds the trainer check to the run: once the bot is told it is level 10 or
////   more (`--level 10` or more gives it, and its own 0x0262 at entry tells it) and has been shown one of the eight tradeskill
////   trainers that is not Hostile to its faction (`bots/sitting_bot/trainer_checks`), it
////   sends the click (0x07EA, kind 43) and then a learn (0x0857) of the first tradeskill
////   that trainer lists and it does not hold (naming a held trade to drop when it holds the
////   most), and the report's last line says PASS when the
////   server answered with a 0x0860 for it, FAIL when none came in 5 s, and NOT SEEN when no
////   click or learn was made. The bot must stand within 9 units of the trainer: the server
////   holds no window farther, and the bot does not measure the distance. It takes `--near`
////   or `--place`, `--walk`, `--minutes`, `--as`, `--faction`, `--level` and `--ports`
////   (`--faction` and `--level` are how a bot gets the level and the side), and is refused
////   with `--prepare`, `--prepared`, `--press` and `--at`, as `--place` is. The tables are
////   read from `GENESIS_TABLE_DIR` (about 7 s).
//// - `--equip` adds the equip check to the run: each second the bot sends the next move of one of
////   the seven pieces of its worn Novice set (`bots/sitting_bot/equip_checks`: chest, legs,
////   shoulder, feet, hands, shield, weapon), off to the first empty slot of its bag (0x0182),
////   waits for the answer and then moves it back. The report has one line for each piece:
////   PASS when the 0x0569 for the item came, with the 0x0933 of the bot's own unit that empties
////   the piece's slot (display 0) after the move off and shows it (a display that is not 0) after
////   the move back, and the 0x093A that names one of the piece's properties, in either order,
////   FAIL when one is missing after 5 s, the move was refused (0x056A) or the server swapped
////   the item (0x0568), and NOT SEEN when no move was sent. It takes `--near` or `--place`, `--walk`, `--minutes`, `--as`, `--prepared`,
////   `--faction`, `--level` and `--ports`, and is refused with `--prepare`, `--press`, `--at`
////   and `--trainer`.
//// - `--drop <Creature2 id>` adds the drop check to the run (`bots/sitting_bot/drop_checks`): each
////   second the bot presses the first ability of its bag that strikes at no cost and no recharge
////   (`fight_plan.killer`) at the lowest-numbered unit of that creature it has seen and not been told dead, until `kills_wanted`
////   (10, a marked guess) have died. The report's last line says PASS when a quest-start item
////   was granted by a 0x0111 of the reason 15 (loot) and the item's quest is for the bot's own
////   faction alone (Quest2 `questPlayerFactionEnum`, the client's check 0x1405529c0), FAIL when
////   the item's quest withholds it from the bot's faction, and NOT SEEN when no such item was
////   granted. The bot does not walk to the creature: it must be seated within the press's
////   reach. It takes `--near` or `--place`, `--walk`, `--minutes`, `--as`, `--trainer`,
////   `--faction`, `--level` and `--ports`, and is refused with `--prepare`, `--prepared`,
////   `--press`, `--at` and `--equip`. The tables are read from `GENESIS_TABLE_DIR` (about 7 s).
//// - `--hunt <Creature2 id>` adds the hunt and its five checks (`bots/sitting_bot/hunt`,
////   `bots/sitting_bot/hunt_checks`): when the bot is shown a creature of that id it draws its
////   weapons (0x0177), targets the lowest-numbered living unit of the id (0x0185), presses the
////   default attack (0x00E3, kind 3 like the others) each second until the creature is dead
////   (0x088C), then clears the target (0x0185 with id 0) and sheathes the weapons. The lines are
////   `hunt target`, `hunt weapons`, `hunt auto-attack`, `hunt stop` and `hunt kill`, each PASS,
////   FAIL or NOT SEEN; the weapons line says NOT SEEN for the hunter's own weapons, which the
////   server tells to other players only. The sitting goes on after the hunt until its minutes
////   are up. The bot must be seated within the press's reach. The creature must be a Creature2 row
////   the client allows as a target, else the run is refused before the bot is touched. It takes
////   what `--drop` takes, and is refused with `--prepare`, `--prepared`, `--press`, `--at`,
////   `--equip`, `--drop`, `--trainer` and `--equip-answers`.
//// - `--loot`, given with `--hunt`, makes the hunt kill twice and adds the loot and its five
////   checks (`bots/sitting_bot/loot`, `bots/sitting_bot/loot_checks`): after the first kill
////   the bot waits for the loot notice (0x07F2) and its pickup units (0x0262 of type 18), walks
////   onto the first drop's pickup unit when it is further than the click's range, takes it
////   (0x014F), then kills the second creature and vacuums (0x01AD) the drops in range. The
////   lines are `loot notify`, `loot pickup units`, `loot take`, `loot vacuum` and `loot bag
////   message`, each PASS, FAIL or NOT SEEN; a take the server answers with nothing says NOT SEEN
////   (a full bag). It needs `--hunt`, and no person has to be at a client.
//// - `--weapons-of "<character name>"` makes the bot a witness: it reads the weapons state (the stat
////   15 of 0x0938) the server tells it of that player, and its one line, `hunt weapons`, says
////   PASS when the weapons were drawn and then sheathed. It is for the hunter's run beside it.
//// - `--equip-answers FILE` adds the equip probes to the run (`bots/sitting_bot/probe_picks`,
////   `bots/sitting_bot/probe_checks`). FILE is the `report.json` of a saved sweep of the client's
////   own answer for each item (`strAnswers`, one character per id from `nFirstId`: 3 the client
////   allows the equip, 2 it is equippable but a requirement fails, 0 it is not equippable). The
////   file's profile (race, class, faction, level) must be the bot's, read after `--faction` and
////   `--level` are written, else the run is refused before the bag is touched, as it is for a file
////   that cannot be read. The bot's bag is then emptied and given the lowest-numbered item of each
////   kind the sweep has and the client's tables let the bot judge (the not-equippable one is a
////   proxy row), and each second the bot sends one 0x0182 for the next, one at a time, at the slot
////   the client's AutoEquip (0x140399de0) picks: the first empty slot of the item's slot flags,
////   else the first of them. The report has one line for each kind: an allowed item PASSes on a
////   0x0569 or 0x0568 for it and FAILs on a 0x056A; a requirement-refused item PASSes on a 0x056A
////   with a code that is not 0 and FAILs on a 0x0569 or 0x0568; a not-equippable item PASSes on
////   a 0x056A of the code 31 (client check 0x1403b11b0). A kind with no reply in 5 s says FAIL,
////   and one with no item to send says NOT SEEN with the reason, as does a requirement-refused
////   item answered with code 2 (PlayerBusy). A 0x0567 for a probe item is counted on a line of
////   its own. It takes `--near` or `--place`, `--walk`,
////   `--minutes`, `--as`, `--faction`, `--level` and `--ports`, and is refused with `--prepare`,
////   `--prepared`, `--press`, `--at`, `--equip`, `--drop` and `--trainer`. The tables are read from
////   `GENESIS_TABLE_DIR` (about 7 s).
////
//// - The bot is the account `sitting-bot` with its character `Sitting Bot`, made
////   on the first run and used again after it, in one transaction that leaves one
////   of each however many runs begin together (`tools/add_account`'s
////   credentials; race 1, sex 1, class 1 and faction 167 of CharacterCreation
////   row 466). Before it logs in, its saved place is put at
////   the named character's own, in the same world and zone. Only a character of
////   the account `sitting-bot` is taken for the bot's or moved: a character of
////   that name that another account has refuses the run. `--as` gives the bot
////   another character name and so another account (`sitting-bot-` and the name
////   in lower case with hyphens), which is how a second bot runs beside the first.
//// - It logs in and enters the world as the load player does
////   (`load/load_player`), reports the zone it stands in (0xF2) as the
////   client does when its terrain loads, and walks. `--walk follow` (the
////   default beside a character, refused at a place) replays the named
////   character's own movement commands 2 s later, on the same path
////   (`bots/sitting_bot/follow`), so the bot walks on the
////   ground the real client walked, animated by the commands that client sent,
////   and stands still while the character does. `--walk circle` walks a
////   circle of 3 units through its place, a move (0x0637) every 125 ms, the
////   client's own send interval (opcode.0xf1), for when no one is there to
////   follow. `--walk stand` (the default at a place) sends no move, as a
////   player standing still sends none (opcode.0x637).
//// - Every 10 s it sends one chat line in turn on Say, Yell, Emote and Zone, each
////   text naming the channel and the number of the line ("bot say 1"), and every
////   30 s a whisper to the named character ("bot whisper 1"). Its chat message
////   ids count from 1, as the client's do (0x140405cb0).
//// - It prints a line with the time for each unit it is shown (0x0262), the
////   first move of another unit and every 20th after it (0x0638), each removal
////   (0x0355), each chat line it reads (0x01C8), each answer to its own lines
////   (0x01C2, 0x01D3, 0x01D9), and each line that shows no sender name, where the
////   client would send 0x0597 to ask for it (chat.name_lookup); the bot does not send it, and the
////   server answers it with 0x0599 (genesis_prime/character/info/info).
//// - It books each creature a 0x0262 shows, by unit id and with its Creature2 id
////   (`bots/sitting_bot/creature_book`), and prints a line for it ("creature unit
////   N is Creature2 K"). A creature shown again under an id the book holds prints
////   a line naming both ids and keeps the first, as the client keeps its first unit
////   (0x1403d9760); a unit's removal (0x0355) takes it out of the book. The
////   summary's count of units seen is of players' units and does not count them.
////   Gaps: the book is of creatures only, so an id a player, ghost or object holds
////   is not in it; an id with no Creature2 row, which the client refuses, is
////   booked; a change of world is not modelled.
//// - It prints a line for each cast message it is told, from its entry on (0x07FC, 0x07FD, 0x07FF,
////   0x07FE), each go (0x07F4) and tick (0x07F8) with the heal or hit of each
////   effect (its amount, overheal, absorbed and shield absorbed), each unit
////   taken off a cast (0x0811), its own health (0x092F), each stat that
////   changes (0x0938: level, shield, interrupt armor, absorption) and each
////   property change (0x093A), which is how a buff sets and restores them. A line
////   names the spell and caster as the cast's own 0x07FF gave them
////   (`bots/sitting_bot/effects`). Without `--press` the bot presses
////   nothing and stays as its last run left its class, level and faction, unless
////   `--faction` or `--level` gives them (a new bot is class 1, faction 167), so a
////   person presses at it; a spell refused
////   between factions (99) never reaches it.
//// - It judges the walks of creatures it is told for check 1 of the combat sitting
////   (`bots/sitting_bot/creature_watch`): a 0x0638 of a unit the bot holds as
////   Creature2 25828 (the Explosives Expert) that carries a kind 5 is compared with
////   the unit's last kind 5 at the new one's Time, and the new walk must start within
////   0.5 units of where the old one stood (an entry pair has no other 0x0638 of the
////   unit between its two kind 5s, a return pair has one). Its line comes first, PASS,
////   FAIL or NOT SEEN. The Spline2 and Spline2Node files of `GENESIS_TABLE_DIR` are
////   read once when the run starts, for the splines of the Explosives Expert and of
////   the Scrab Striker only.
//// - It judges the laps and trips of creatures for checks 3 and 4 (same module): each
////   distinct route a kind 5 of a unit the bot holds as Creature2 24054 (the Scrab
////   Striker) makes is scanned every 100 ms of its own time over one period. Check 3
////   judges the kind 5s of mode 2 or 5 (loops): no step may be over what the unit
////   travels in 100 ms plus 0.5 units, the step over the lap's end included. Check 4
////   judges those of mode 1 (back and forth): that holds, and the outward pass and the
////   return pass retrace each other to within 0.5 units. Their lines come after check
////   1's, each PASS, FAIL or NOT SEEN.
//// - It judges two creatures that walk together for checks 10 and 12b (same module): a
////   unit the bot holds as Creature2 25676 (the hound) with one held as Creature2 25677
////   (the houndmaster) for check 10, and one held as Creature2 11945 (the Bruiser) with
////   one held as Creature2 51912 (the crash survivor) on spline 2810 for the walk half of
////   check 12b. The last kind 5 of each such unit is its walker; a walker pairs with
////   the walker of the other creature on the same spline and walk mode, and the pair is
////   read at equal server times every 100 ms over one period. It passes when its gap
////   stays within 0.5 units of the gap the check expects and no step of either walker
////   is over what it travels in 100 ms plus 0.5 units. Their lines come after check 4's,
////   each PASS, FAIL or NOT SEEN.
//// - It judges the fight frames, tags and casts it is told for checks 7, 13 and 14 of
////   the combat sitting (`bots/sitting_bot/fight_checks`: a Battlebot strikes a
////   standing Dominion bot, Commander Durek stays quiet beside it, and Grim is tagged
////   for other players after another unit strikes it first) and prints their three
////   lines after check 12b's, each PASS, FAIL or NOT SEEN: an Exile bot or one that
////   walks says NOT SEEN for checks 7 and 13, and a FAIL of check 7 names the faction the
////   Battlebot was shown with. Check 14 passes when the server sent a tag by another
////   unit for Grim, in a 0x093E or in the tail of Grim's 0x0262, and fails when the
////   first strike by another unit on Grim was read 5 s before the report with none.
//// - It judges the casts it is told for checks 16, 17, 21 and 23 of the combat
////   sitting (`bots/sitting_bot/cast_checks`) and prints one line for each, in that
////   order, after those three when the run ends and before the summary: PASS, FAIL
////   or NOT SEEN. A check that saw no case never says PASS, and its line says for
////   each creature it names whether the bot was shown it (the creature book's
////   first sighting). The
////   line of check 16 says its cast table is the server's own guess and that range
////   is not judged. A spell's name is read from the Spell4 and Spell4Base tables and
////   the language file: a run with no `--press`, `--at`, `--faction` or `--level`
////   reads those alone, and one that loaded the server's tables for another reason
////   reads the language file only.
//// - `--press` and `--at` come together. Before the bot is seated, the faction of
////   the `--at` character is read, and the ability is found among what each class
////   holds at that faction (`bots/sitting_bot/ability`: a name in en-US.bin
////   in any case, or a Spell4Base id; a name two classes or bases hold is refused
////   with the choices listed). The bot's character is then made that class at the
////   level that gives the ability, in that faction, with that class's Novice set
////   and no saved bar, and it enters the world reading the bag index the server
////   gives the ability (the 0x0111 messages of the entry, opcode.0x9a). The tables
////   and the language file are read from `GENESIS_TABLE_DIR` and
////   `GENESIS_CLIENT_FILES_DIR` (about 7 s). `--at` naming the bot is refused.
//// - Every `--press-every` seconds (20 when not given) after the start, while the
////   `--at` character's unit is in sight (shown by 0x0262, not yet removed by
////   0x0355), it sends a press (0x009A) naming that unit, with its own cast ids
////   from 2 counting up (0x140c1e71c), and prints "sent press"; a press due while
////   the character is not in sight prints "press skipped" and sends nothing. What
////   the server answers prints as the cast lines above (a refusal 0x07FC with its
////   result number). Gap: the bot sends no facing, so a Targeted spell with an arc
////   of less than 360 degrees is refused 101 when it stands on its target's point.
//// - `--prepare` makes the bot ready and connects nothing: it creates, seats and
////   equips the character as above, so a sitting that records can save its rows
////   (genesis_prime/root/sitting, `GENESIS_RECORD_ACCOUNTS`) before the bot
////   logs in. `--prepared` is the run after it: it makes, seats and equips
////   nothing, so no row of the bot's character changes before login, and the bot
////   logs in at the place it was prepared at, whatever place the `--near`
////   character has since; a bot nothing prepared is refused.
//// - It ends after `--minutes` (30 when not given), on SIGTERM, or when the
////   server closes its connection. It prints the node's process id when it starts
////   (`stop with: kill <pid>`): SIGTERM must go to that pid, since `gleam run`
////   does not pass a signal on to the node it starts. When it ends it prints the
////   ten check lines, closes its own connection, so the player sees its unit go,
////   and prints how many lines
////   it sent, answers it got, lines it heard, units it was shown, effects it was
////   told and presses it sent. The Erlang runtime cannot catch Ctrl-C (SIGINT) as
////   a signal: it opens the VM's break menu, whose `a` ends the node with the
////   connection closed by the operating system, so the player sees the bot
////   leave, and no summary is printed.

import argv
import bots/bot_frames
import bots/fight_plan
import bots/game_client.{type Chatter, type Game, type HeardLine}
import bots/item_bot
import bots/login_client.{type Ports, Ports}
import bots/row_data
import bots/sitting_bot/ability
import bots/sitting_bot/cast_checks
import bots/sitting_bot/cast_tracker
import bots/sitting_bot/creature_book
import bots/sitting_bot/creature_watch
import bots/sitting_bot/drop_checks
import bots/sitting_bot/effects.{type Book, type Effect}
import bots/sitting_bot/equip_checks
import bots/sitting_bot/fight_checks
import bots/sitting_bot/follow.{type Following}
import bots/sitting_bot/hunt
import bots/sitting_bot/hunt_checks
import bots/sitting_bot/loot
import bots/sitting_bot/loot_checks
import bots/sitting_bot/probe_checks
import bots/sitting_bot/probe_picks
import bots/sitting_bot/seat_rule.{type Place, Place}
import bots/sitting_bot/sql
import bots/sitting_bot/trainer_checks
import genesis_prime/character/interaction
import genesis_prime/character/quest/quest_start_item
import genesis_prime/data/gap
import genesis_prime/data/message/chat_channel_result
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/chat_result
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/movement_command.{type MovementCommand}
import genesis_prime/data/message/profession_entry.{type ProfessionEntry}
import genesis_prime/data/message/professions_list
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/tradeskill_learn.{TradeskillLearn}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/whisper_failed
import genesis_prime/data/table/id.{ClassId, Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/store
import genesis_prime/platform/store/worker
import genesis_prime/shared/chat/chat_channel.{type ChannelType}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/player/character_creation
import genesis_prime/shared/unit/unit_fields
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Pid}
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/pair
import gleam/result
import gleam/string
import gleam/time/calendar
import gleam/time/timestamp
import gleam_community/maths
import load/load_player.{type Account, Account}
import mug
import pog
import simplifile
import tools/add_account
import tools/dev_database
import tools/table_folder

// ---- what the bot is run with ----

/// What the tool is given: where to sit, how long to sit, how to walk, the bot's
/// own character name, the ability to press at a named player with how often,
/// the faction and the level to give the bot, and the ports of the server to play
/// on.
pub type Options {
  Options(
    where: Where,
    minutes: Int,
    walk: Walk,
    bot_name: String,
    press: Option(PressOptions),
    stage: Stage,
    faction: Option(Int),
    level: Option(Int),
    trainer: Bool,
    equip: Bool,
    drop: Option(Int),
    hunt: Option(Int),
    loot: Bool,
    weapons_of: Option(String),
    equip_answers: Option(String),
    ports: Ports,
  )
}

/// Where the bot sits: beside the character `--near` names, or at the place
/// `--place` gives.
pub type Where {
  Beside(name: String)
  At(place: Place)
}

/// How much of a run the tool does: all of it, only the preparation of the
/// bot's character (`--prepare`), or the sitting of a bot that a preparation
/// made (`--prepared`).
pub type Stage {
  PrepareAndSit
  PrepareOnly
  SitPrepared
}

/// `--press` and `--at`: the ability's name or Spell4Base id, the player it is
/// pressed at, and the seconds between presses.
pub type PressOptions {
  PressOptions(ability: String, at: String, every_s: Int)
}

/// How the bot walks.
pub type Walk {
  /// Replay the named character's movement commands, delayed by `delay_ms`
  /// after the server stamped them.
  Follow(delay_ms: Int)
  /// A circle through the bot's place, a move every `move_every_ms`.
  Circle(move_every_ms: Int)
  /// No move: a standing player sends none (opcode.0x637).
  Stand
}

/// The follow walk's own delay: 2 s.
const client_follow = Follow(delay_ms: 2000)

/// The circle walk's own interval: the client's movement send interval, 125 ms
/// (opcode.0xf1).
pub const client_circle = Circle(move_every_ms: 125)

/// Why the arguments are not a run.
pub type Usage {
  MissingNear
  NotMinutes(text: String)
  NotAWalk(text: String)
  NotSeconds(text: String)
  MissingValue(flag: String)
  PressNeedsAt
  AtNeedsPress
  AtIsTheBot(name: String)
  PrepareAndPrepared
  NotAPlace(text: String)
  PlaceTwice
  NearAndPlace
  FollowNeedsNear
  PlaceIsForTheFullRun
  NotAFaction(text: String)
  NotALevel(text: String)
  FactionTwice
  LevelTwice
  FactionAndLevelAreForTheFullRun
  TrainerIsForTheFullRun
  EquipTakesNoPrepareOrPressOrTrainer
  NotACreature(text: String)
  DropTwice
  DropIsForTheFullRun
  NotAHunt(text: String)
  HuntTwice
  /// `--loot` takes the loot of the creatures `--hunt` kills, so it is given with it.
  LootNeedsHunt
  /// `--loot` judges each drop's range from the place the bot stands at, which a following or
  /// circling bot leaves, so it is given with `--walk stand`.
  LootNeedsStand
  WeaponsOfTwice
  /// `--hunt` or `--weapons-of`, named with its dashes, is for the full run.
  HuntIsForTheFullRun(flag: String)
  EquipAnswersTwice
  EquipAnswersIsForTheFullRun
  /// Two flags the run does not take together, each named with its dashes.
  FlagsExclude(first: String, second: String)
  NotPorts(text: String)
  PortsTwice
  UnknownArgument(text: String)
}

/// How long the bot sits when it is not told, in minutes.
const default_minutes = 30

/// How long the bot waits between presses when it is not told, in seconds.
const default_press_every_s = 20

/// The arguments read so far.
type Raw {
  Raw(
    near: Option(String),
    place: Option(Place),
    minutes: Int,
    walk: Option(Walk),
    bot_name: String,
    ability: Option(String),
    at: Option(String),
    press_every_s: Int,
    stage: Option(Stage),
    faction: Option(Int),
    level: Option(Int),
    trainer: Bool,
    equip: Bool,
    drop: Option(Int),
    hunt: Option(Int),
    loot: Bool,
    weapons_of: Option(String),
    equip_answers: Option(String),
    ports: Option(Ports),
  )
}

/// The options the arguments make: `--near <name>` or `--place <world,zone,x,y,z>`
/// and, optionally, `--minutes <N>` for N of 1 or more, `--walk follow`, `--walk
/// circle` or `--walk stand` (follow beside a character and stand at a place when
/// not given; follow at a place is refused), `--as <character name>` for the bot's
/// own character, and `--press <ability>` with `--at <name>`, which come together, and
/// `--press-every <N>` seconds for N of 1 or more. `--place` is refused with
/// `--near`, `--prepare`, `--prepared` and `--press`.
pub fn parse_arguments(arguments: List(String)) -> Result(Options, Usage) {
  parse(
    arguments:,
    raw: Raw(
      near: None,
      place: None,
      minutes: default_minutes,
      walk: None,
      bot_name: default_character_name,
      ability: None,
      at: None,
      press_every_s: default_press_every_s,
      stage: None,
      faction: None,
      level: None,
      trainer: False,
      equip: False,
      drop: None,
      hunt: None,
      loot: False,
      weapons_of: None,
      equip_answers: None,
      ports: None,
    ),
  )
}

fn parse(
  arguments arguments: List(String),
  raw raw: Raw,
) -> Result(Options, Usage) {
  case arguments {
    [] -> finished(raw:)
    ["--near", name, ..rest] if name != "" ->
      parse(arguments: rest, raw: Raw(..raw, near: Some(name)))
    ["--near", ..] -> Error(MissingNear)
    ["--place", text, ..rest] -> {
      use place <- result.try(read_once(
        given: raw.place,
        text:,
        read: seat_rule.read_place,
        twice: PlaceTwice,
        not_read: NotAPlace,
      ))
      parse(arguments: rest, raw: Raw(..raw, place: Some(place)))
    }
    ["--place"] -> Error(MissingValue(flag: "--place"))
    ["--minutes", text, ..rest] ->
      case int.parse(text) {
        Ok(minutes) if minutes >= 1 ->
          parse(arguments: rest, raw: Raw(..raw, minutes:))
        Ok(_) | Error(Nil) -> Error(NotMinutes(text:))
      }
    ["--minutes"] -> Error(NotMinutes(text: ""))
    ["--walk", "follow", ..rest] ->
      parse(arguments: rest, raw: Raw(..raw, walk: Some(client_follow)))
    ["--walk", "circle", ..rest] ->
      parse(arguments: rest, raw: Raw(..raw, walk: Some(client_circle)))
    ["--walk", "stand", ..rest] ->
      parse(arguments: rest, raw: Raw(..raw, walk: Some(Stand)))
    ["--walk", text, ..] -> Error(NotAWalk(text:))
    ["--walk"] -> Error(NotAWalk(text: ""))
    ["--as", name, ..rest] if name != "" ->
      parse(arguments: rest, raw: Raw(..raw, bot_name: name))
    ["--as", ..] -> Error(MissingValue(flag: "--as"))
    ["--press", ability, ..rest] if ability != "" ->
      parse(arguments: rest, raw: Raw(..raw, ability: Some(ability)))
    ["--press", ..] -> Error(MissingValue(flag: "--press"))
    ["--at", name, ..rest] if name != "" ->
      parse(arguments: rest, raw: Raw(..raw, at: Some(name)))
    ["--at", ..] -> Error(MissingValue(flag: "--at"))
    ["--press-every", text, ..rest] ->
      case int.parse(text) {
        Ok(press_every_s) if press_every_s >= 1 ->
          parse(arguments: rest, raw: Raw(..raw, press_every_s:))
        Ok(_) | Error(Nil) -> Error(NotSeconds(text:))
      }
    ["--press-every"] -> Error(NotSeconds(text: ""))
    ["--faction", text, ..rest] -> {
      use faction_id <- result.try(read_once(
        given: raw.faction,
        text:,
        read: seat_rule.read_whole,
        twice: FactionTwice,
        not_read: NotAFaction,
      ))
      parse(arguments: rest, raw: Raw(..raw, faction: Some(faction_id)))
    }
    ["--faction"] -> Error(MissingValue(flag: "--faction"))
    ["--level", text, ..rest] -> {
      use level <- result.try(read_once(
        given: raw.level,
        text:,
        read: seat_rule.read_whole,
        twice: LevelTwice,
        not_read: NotALevel,
      ))
      parse(arguments: rest, raw: Raw(..raw, level: Some(level)))
    }
    ["--level"] -> Error(MissingValue(flag: "--level"))
    ["--trainer", ..rest] ->
      parse(arguments: rest, raw: Raw(..raw, trainer: True))
    ["--equip", ..rest] -> parse(arguments: rest, raw: Raw(..raw, equip: True))
    ["--drop", text, ..rest] -> {
      use creature_id <- result.try(read_once(
        given: raw.drop,
        text:,
        read: seat_rule.read_whole,
        twice: DropTwice,
        not_read: NotACreature,
      ))
      parse(arguments: rest, raw: Raw(..raw, drop: Some(creature_id)))
    }
    ["--drop"] -> Error(MissingValue(flag: "--drop"))
    ["--hunt", text, ..rest] -> {
      use creature_id <- result.try(read_once(
        given: raw.hunt,
        text:,
        read: seat_rule.read_whole,
        twice: HuntTwice,
        not_read: NotAHunt,
      ))
      parse(arguments: rest, raw: Raw(..raw, hunt: Some(creature_id)))
    }
    ["--hunt"] -> Error(MissingValue(flag: "--hunt"))
    ["--loot", ..rest] -> parse(arguments: rest, raw: Raw(..raw, loot: True))
    ["--weapons-of", name, ..rest] if name != "" ->
      case raw.weapons_of {
        Some(_) -> Error(WeaponsOfTwice)
        None -> parse(arguments: rest, raw: Raw(..raw, weapons_of: Some(name)))
      }
    ["--weapons-of", ..] -> Error(MissingValue(flag: "--weapons-of"))
    ["--equip-answers", file, ..rest] if file != "" ->
      case raw.equip_answers {
        Some(_) -> Error(EquipAnswersTwice)
        None ->
          parse(arguments: rest, raw: Raw(..raw, equip_answers: Some(file)))
      }
    ["--equip-answers", ..] -> Error(MissingValue(flag: "--equip-answers"))
    ["--ports", text, ..rest] -> {
      use ports <- result.try(read_once(
        given: raw.ports,
        text:,
        read: login_client.read_ports,
        twice: PortsTwice,
        not_read: NotPorts,
      ))
      parse(arguments: rest, raw: Raw(..raw, ports: Some(ports)))
    }
    ["--ports"] -> Error(MissingValue(flag: "--ports"))
    ["--prepare", ..rest] -> staged(rest:, raw:, stage: PrepareOnly)
    ["--prepared", ..rest] -> staged(rest:, raw:, stage: SitPrepared)
    [other, ..] -> Error(UnknownArgument(text: other))
  }
}

/// The value of a flag that is given once: `twice` when the flag was `given` already,
/// `not_read` with the text when `read` cannot read it. Which values the client's tables
/// allow is for `seat_rule`'s checks, not the arguments'.
fn read_once(
  given given: Option(value),
  text text: String,
  read read: fn(String) -> Result(value, Nil),
  twice twice: Usage,
  not_read not_read: fn(String) -> Usage,
) -> Result(value, Usage) {
  case given, read(text) {
    Some(_), _ -> Error(twice)
    None, Ok(value) -> Ok(value)
    None, Error(Nil) -> Error(not_read(text))
  }
}

/// Reads on after `--prepare` or `--prepared`, which are refused together.
fn staged(
  rest rest: List(String),
  raw raw: Raw,
  stage stage: Stage,
) -> Result(Options, Usage) {
  case raw.stage {
    Some(other) if other != stage -> Error(PrepareAndPrepared)
    Some(_) | None ->
      parse(arguments: rest, raw: Raw(..raw, stage: Some(stage)))
  }
}

/// The options the arguments read make, or what is wrong with them.
fn finished(raw raw: Raw) -> Result(Options, Usage) {
  use where <- result.try(case raw.near, raw.place {
    Some(name), None -> Ok(Beside(name:))
    None, Some(place) -> Ok(At(place:))
    Some(_), Some(_) -> Error(NearAndPlace)
    None, None -> Error(MissingNear)
  })
  use walk <- result.try(case where, raw.walk {
    At(..), Some(Follow(..)) -> Error(FollowNeedsNear)
    Beside(..), None -> Ok(client_follow)
    At(..), None -> Ok(Stand)
    Beside(..), Some(walk) | At(..), Some(walk) -> Ok(walk)
  })
  use Nil <- result.try(case where, raw.stage, raw.ability, raw.at {
    At(..), Some(_), _, _ | At(..), _, Some(_), _ | At(..), _, _, Some(_) ->
      Error(PlaceIsForTheFullRun)
    At(..), None, None, None | Beside(..), _, _, _ -> Ok(Nil)
  })
  let partial =
    option.is_some(raw.stage)
    || option.is_some(raw.ability)
    || option.is_some(raw.at)
  use <- bool.guard(
    partial && { option.is_some(raw.faction) || option.is_some(raw.level) },
    Error(FactionAndLevelAreForTheFullRun),
  )
  use <- bool.guard(partial && raw.trainer, Error(TrainerIsForTheFullRun))
  use <- bool.guard(
    raw.equip
      && {
      raw.stage == Some(PrepareOnly)
      || option.is_some(raw.ability)
      || option.is_some(raw.at)
      || raw.trainer
    },
    Error(EquipTakesNoPrepareOrPressOrTrainer),
  )
  use <- bool.guard(
    option.is_some(raw.drop) && partial,
    Error(DropIsForTheFullRun),
  )
  use <- bool.guard(
    option.is_some(raw.drop) && raw.equip,
    Error(FlagsExclude(first: "--drop", second: "--equip")),
  )
  let answers = option.is_some(raw.equip_answers)
  use <- bool.guard(answers && partial, Error(EquipAnswersIsForTheFullRun))
  use <- bool.guard(
    answers && raw.equip,
    Error(FlagsExclude(first: "--equip-answers", second: "--equip")),
  )
  use <- bool.guard(
    answers && option.is_some(raw.drop),
    Error(FlagsExclude(first: "--equip-answers", second: "--drop")),
  )
  use <- bool.guard(
    answers && raw.trainer,
    Error(FlagsExclude(first: "--equip-answers", second: "--trainer")),
  )
  use <- bool.guard(
    option.is_some(raw.hunt) && partial,
    Error(HuntIsForTheFullRun(flag: "--hunt")),
  )
  use <- bool.guard(
    option.is_some(raw.weapons_of) && partial,
    Error(HuntIsForTheFullRun(flag: "--weapons-of")),
  )
  use <- bool.guard(
    option.is_some(raw.hunt)
      && { option.is_some(raw.drop) || raw.trainer || raw.equip || answers },
    Error(
      FlagsExclude(first: "--hunt", second: case raw {
        Raw(drop: Some(_), ..) -> "--drop"
        Raw(trainer: True, ..) -> "--trainer"
        Raw(equip: True, ..) -> "--equip"
        _ -> "--equip-answers"
      }),
    ),
  )
  use <- bool.guard(raw.loot && option.is_none(raw.hunt), Error(LootNeedsHunt))
  use <- bool.guard(raw.loot && walk != Stand, Error(LootNeedsStand))
  use press <- result.map(case raw.ability, raw.at {
    None, None -> Ok(None)
    Some(_), None -> Error(PressNeedsAt)
    None, Some(_) -> Error(AtNeedsPress)
    Some(ability), Some(at) ->
      case string.lowercase(at) == string.lowercase(raw.bot_name) {
        True -> Error(AtIsTheBot(name: at))
        False ->
          Ok(Some(PressOptions(ability:, at:, every_s: raw.press_every_s)))
      }
  })
  Options(
    where:,
    minutes: raw.minutes,
    walk:,
    bot_name: raw.bot_name,
    press:,
    stage: option.unwrap(raw.stage, PrepareAndSit),
    faction: raw.faction,
    level: raw.level,
    trainer: raw.trainer,
    equip: raw.equip,
    drop: raw.drop,
    hunt: raw.hunt,
    loot: raw.loot,
    weapons_of: raw.weapons_of,
    equip_answers: raw.equip_answers,
    ports: option.unwrap(raw.ports, local_ports()),
  )
}

pub fn describe_usage(usage: Usage) -> String {
  let how =
    "usage: gleam run -m bots/sitting_bot -- --near \"<character name>\" | --place WORLD,ZONE,X,Y,Z [--minutes N] [--walk follow|circle|stand] [--as \"<bot character name>\"] [--press \"<ability name or Spell4Base id>\" --at \"<character name>\" [--press-every SECONDS]] [--faction ID] [--level N] [--trainer] [--equip] [--drop CREATURE2_ID] [--hunt CREATURE2_ID [--loot]] [--weapons-of \"<character name>\"] [--equip-answers FILE] [--ports STS,AUTH,GAME] [--prepare | --prepared]"
  case usage {
    MissingNear -> "no character to sit near is named\n" <> how
    NotMinutes(text:) ->
      "--minutes takes a whole number of 1 or more, not \""
      <> text
      <> "\"\n"
      <> how
    NotAWalk(text:) ->
      "--walk takes follow, circle or stand, not \"" <> text <> "\"\n" <> how
    NotSeconds(text:) ->
      "--press-every takes a whole number of seconds of 1 or more, not \""
      <> text
      <> "\"\n"
      <> how
    MissingValue(flag:) -> flag <> " takes a value\n" <> how
    PressNeedsAt ->
      "--press takes --at, the character it is pressed at\n" <> how
    AtNeedsPress -> "--at takes --press, the ability pressed at it\n" <> how
    AtIsTheBot(name:) ->
      "--at names the bot's own character, " <> name <> "\n" <> how
    PrepareAndPrepared ->
      "--prepare and --prepared are two runs, not one\n" <> how
    NotAPlace(text:) ->
      "--place takes a world, a zone and three coordinates, such as 1387,1100,1.5,2.5,3.5, not \""
      <> text
      <> "\"\n"
      <> how
    PlaceTwice -> "--place is given once\n" <> how
    NearAndPlace ->
      "--near and --place are two ways to seat the bot, not one\n" <> how
    FollowNeedsNear ->
      "--walk follow replays the character --near names, and a bot at a place has none\n"
      <> how
    PlaceIsForTheFullRun ->
      "--place is for the full run: it takes none of --prepare, --prepared, --press and --at\n"
      <> how
    NotAFaction(text:) ->
      "--faction takes the Faction2 id, a whole number, not \""
      <> text
      <> "\"\n"
      <> how
    NotALevel(text:) ->
      "--level takes a whole number, not \"" <> text <> "\"\n" <> how
    FactionTwice -> "--faction is given once\n" <> how
    LevelTwice -> "--level is given once\n" <> how
    FactionAndLevelAreForTheFullRun ->
      "--faction and --level are for the full run: they take none of --prepare, --prepared, --press and --at\n"
      <> how
    TrainerIsForTheFullRun ->
      "--trainer is for the full run: it takes none of --prepare, --prepared, --press and --at\n"
      <> how
    EquipTakesNoPrepareOrPressOrTrainer ->
      "--equip takes none of --prepare, --press, --at and --trainer\n" <> how
    NotACreature(text:) ->
      "--drop takes the Creature2 id of the creature to kill, a whole number, not \""
      <> text
      <> "\"\n"
      <> how
    DropTwice -> "--drop is given once\n" <> how
    NotAHunt(text:) ->
      "--hunt takes the Creature2 id of the creature to kill, a whole number, not \""
      <> text
      <> "\"\n"
      <> how
    HuntTwice -> "--hunt is given once\n" <> how
    LootNeedsHunt ->
      "--loot takes the loot of what --hunt kills, so --hunt is given with it\n"
      <> how
    LootNeedsStand ->
      "--loot judges each drop's range from the place the bot stands at, so it is given with --walk stand\n"
      <> how
    WeaponsOfTwice -> "--weapons-of is given once\n" <> how
    HuntIsForTheFullRun(flag:) ->
      flag
      <> " is for the full run: it takes none of --prepare, --prepared, --press and --at\n"
      <> how
    DropIsForTheFullRun ->
      "--drop is for the full run: it takes none of --prepare, --prepared, --press and --at\n"
      <> how
    EquipAnswersTwice -> "--equip-answers is given once\n" <> how
    EquipAnswersIsForTheFullRun ->
      "--equip-answers is for the full run: it takes none of --prepare, --prepared, --press and --at\n"
      <> how
    FlagsExclude(first:, second:) ->
      first <> " and " <> second <> " are two runs, not one\n" <> how
    NotPorts(text:) ->
      "--ports takes three port numbers from 1 to 65535, such as 16600,33115,34000, not \""
      <> text
      <> "\"\n"
      <> how
    PortsTwice -> "--ports is given once\n" <> how
    UnknownArgument(text:) ->
      "not an argument of the tool: " <> text <> "\n" <> how
  }
}

// ---- where the bot is seated ----

/// The bot's character, the account it logs in with and the place it was put at.
pub type Seat {
  Seat(character_id: Int, account: Account, place: Place)
}

/// Why the bot was not seated.
pub type SeatFailure {
  /// No character has the name.
  NoSuchCharacter(name: String)
  /// The character is saved in no world (world 0 is no place), so there is no
  /// world to put the bot in.
  NoSavedPlace(name: String)
  /// The client's tables do not hold the place `--place` names.
  PlaceRefused(refusal: seat_rule.Refusal)
  Database(failure: dev_database.Failure)
}

/// Why a bot was not seated, as its tool tells it.
pub fn describe_seat_failure(failure: SeatFailure) -> String {
  case failure {
    NoSuchCharacter(name:) ->
      "no character is named "
      <> name
      <> ": the bot sits near a character that exists"
    NoSavedPlace(name:) ->
      name <> " has no saved place: play it into the world once, so it has one"
    PlaceRefused(refusal:) -> seat_rule.describe(refusal:)
    Database(failure:) ->
      dev_database.describe(failure:, change: "seat the bot")
  }
}

/// The bot's character's name when `--as` gives none, which names no other:
/// character names are unique.
const default_character_name = "Sitting Bot"

/// The account of the bot's character with the name: `sitting-bot` for the
/// default name, else `sitting-bot-` and the name in lower case with its spaces
/// as hyphens, so a second bot is a second account. The password is kept in the
/// open: the account exists only in a developer's database, and the tool is no
/// way to anything else.
fn account_of(character_name character_name: String) -> Account {
  let login_name = case character_name == default_character_name {
    True -> "sitting-bot"
    False ->
      "sitting-bot-"
      <> string.replace(string.lowercase(character_name), " ", "-")
  }
  Account(login_name:, password: "sitting-bot", seed: 1, character_name:)
}

/// Puts the bot's character at the named character's saved place, in its world
/// and zone, and gives the bot's character and the place. The bot's account and
/// character are made when the database has none, and used when it has; a name
/// that no character has, a character with no saved place, or a "Sitting Bot"
/// that another account has, is refused and changes nothing.
pub fn seat(
  pool pool: pog.Connection,
  near name: String,
) -> Result(Seat, SeatFailure) {
  seat_as(pool:, near: name, character_name: default_character_name)
}

/// `seat` for the bot whose character has this name (`--as`), on the account
/// that name gives.
pub fn seat_as(
  pool pool: pog.Connection,
  near name: String,
  character_name character_name: String,
) -> Result(Seat, SeatFailure) {
  use place <- result.try(place_of(pool:, name:))
  seated_at(pool:, place:, character_name:)
}

/// Puts the bot's character at the place, which the client's tables must hold
/// (`seat_rule.check`), and gives the bot's character and the place. The bot's
/// account and character are made when the database has none, and used when it
/// has, and its facing is 0. A place the tables do not hold, or a "Sitting Bot"
/// that another account has, is refused and changes nothing.
pub fn seat_at(
  pool pool: pog.Connection,
  place place: Place,
  tables tables: table_store.Tables,
  character_name character_name: String,
) -> Result(Seat, SeatFailure) {
  use Nil <- result.try(
    seat_rule.check(tables:, place:) |> result.map_error(PlaceRefused),
  )
  seated_at(pool:, place:, character_name:)
}

/// The bot's character, made when it is not there, put at the place.
fn seated_at(
  pool pool: pog.Connection,
  place place: Place,
  character_name character_name: String,
) -> Result(Seat, SeatFailure) {
  let bot = account_of(character_name:)
  use character_id <- result.try(bot_character(pool:, bot:))
  use Nil <- result.try(
    one_row(sql.seat_character(
      pool,
      character_id,
      place.world_id,
      place.world_zone_id,
      place.x,
      place.y,
      place.z,
      bot.login_name,
    ))
    |> result.map_error(fn(failure) { Database(failure:) }),
  )
  Ok(Seat(character_id:, account: bot, place:))
}

/// Gives the bot's character the faction and the level, each only when it is given, in
/// one transaction, so a failure of the second leaves the first unwritten. The faction is
/// written alone: the bot's class, items and action sets stay. The level is written with
/// no saved experience and no saved health, so the bot enters with the least experience
/// of its level and full health. A character that is not a character of the bot's account
/// has no row to write and is refused.
pub fn change_faction_and_level(
  pool pool: pog.Connection,
  seat seat: Seat,
  faction_id faction_id: Option(Int),
  level level: Option(Int),
) -> Result(Nil, dev_database.Failure) {
  case faction_id, level {
    None, None -> Ok(Nil)
    _, _ ->
      dev_database.transaction(
        db: pool,
        deadline_ms: dev_database.default_timeout_ms,
        work: fn(connection) {
          use Nil <- result.try(case faction_id {
            Some(faction_id) ->
              one_row(sql.set_bot_faction(
                connection,
                seat.character_id,
                faction_id,
                seat.account.login_name,
              ))
            None -> Ok(Nil)
          })
          case level {
            Some(level) ->
              one_row(sql.set_bot_level(
                connection,
                seat.character_id,
                level,
                seat.account.login_name,
              ))
            None -> Ok(Nil)
          }
        },
      )
      |> result.map_error(
        dev_database.error_of(_, wrap: fn(failure) { failure }),
      )
  }
}

/// The one row a query returned, else the failure the database gave or the failure of a
/// character that is not the bot's.
fn single_row(
  returned: Result(pog.Returned(row), pog.QueryError),
) -> Result(row, dev_database.Failure) {
  use returned <- result.try(
    result.map_error(returned, dev_database.failure_of(error: _)),
  )
  case returned.rows {
    [row] -> Ok(row)
    [] | [_, _, ..] ->
      Error(dev_database.NotChanged("the bot's character has no row"))
  }
}

/// `Ok` when the update wrote the one row it names, and else the failure the database
/// gave or the failure of a character that is not the bot's.
fn one_row(
  written: Result(pog.Returned(row), pog.QueryError),
) -> Result(Nil, dev_database.Failure) {
  single_row(written) |> result.replace(Nil)
}

fn database(error: pog.QueryError) -> SeatFailure {
  Database(failure: dev_database.failure_of(error:))
}

/// Where the character with the name is saved.
fn place_of(
  pool pool: pog.Connection,
  name name: String,
) -> Result(Place, SeatFailure) {
  use rows <- result.try(
    sql.character_place(pool, name) |> result.map_error(database),
  )
  case rows.rows {
    [] -> Error(NoSuchCharacter(name:))
    [row, ..] if row.world_id == 0 -> Error(NoSavedPlace(name:))
    [row, ..] ->
      Ok(Place(
        world_id: row.world_id,
        world_zone_id: row.world_zone_id,
        x: row.position_x,
        y: row.position_y,
        z: row.position_z,
      ))
  }
}

/// The id of the bot's character. One transaction makes the bot's account unless
/// it is there (`on conflict do nothing`), takes the account's row lock, makes the
/// character unless the account has it, gives a character that holds nothing
/// its Novice set, and reads it, so a run that begins beside
/// another waits at the lock and finds the character the other made. A
/// "Sitting Bot" that another account holds breaks the name's unique index, the
/// transaction is undone and nothing is made.
fn bot_character(
  pool pool: pog.Connection,
  bot bot: Account,
) -> Result(Int, SeatFailure) {
  let character_name = bot.character_name
  let add_account.Credentials(salt:, verifier:, game_account_id:) =
    add_account.credentials(login_name: bot.login_name, password: bot.password)
  let read =
    pog.transaction(pool, fn(connection) {
      use _ <- result.try(sql.insert_bot_account(
        connection,
        bot.login_name,
        salt,
        verifier,
        game_account_id,
      ))
      use _ <- result.try(sql.lock_bot_account(connection, bot.login_name))
      use _ <- result.try(sql.insert_bot_character(
        connection,
        bot.login_name,
        character_name,
      ))
      use _ <- result.try(sql.insert_bot_items(
        connection,
        bot.login_name,
        character_name,
      ))
      sql.account_character(connection, bot.login_name, character_name)
    })
    |> result.map_error(fn(error) {
      case error {
        pog.TransactionQueryError(error) | pog.TransactionRolledBack(error) ->
          database(error)
      }
    })
  use rows <- result.try(read)
  case rows.rows {
    [row, ..] -> Ok(row.character_id)
    [] ->
      Error(
        Database(failure: dev_database.NotChanged(
          "the bot's character has no row",
        )),
      )
  }
}

/// The race, class, faction and level of the bot's character, as the client's equip answers
/// depend on them.
pub fn bot_profile(
  pool pool: pog.Connection,
  seat seat: Seat,
) -> Result(probe_picks.Profile, dev_database.Failure) {
  use row <- result.map(
    single_row(sql.bot_profile(pool, seat.character_id, seat.account.login_name)),
  )
  probe_picks.Profile(
    race_id: row.race_id,
    class_id: row.class_id,
    faction_id: row.faction_id,
    level: row.level,
  )
}

/// Gives the bot's character the Novice set of its class and faction worn and the items with
/// these Item2 ids in its bag, at slots 0 up, in one transaction: every item it held, worn or in
/// the bag, is taken first, so a run after another finds the same bag. The profile is the bot's
/// own, read by `bot_profile`; only the items of a character of the bot's account are taken.
pub fn seat_probes(
  pool pool: pog.Connection,
  seat seat: Seat,
  tables tables: table_store.Tables,
  profile profile: probe_picks.Profile,
  item2_ids item2_ids: List(Int),
) -> Result(Nil, dev_database.Failure) {
  use probes <- result.try(
    list.index_map(item2_ids, fn(item2_id, bag_index) {
      item_property.max_charges(tables:, item2_id:)
      |> result.map(fn(charges) {
        store.NewItem(
          item2_id: Item2Id(item2_id),
          location: equip_checks.bag_location,
          bag_index:,
          stack_count: 1,
          charges:,
        )
      })
      |> result.map_error(fn(error) {
        dev_database.NotChanged(item_property.describe(error:))
      })
    })
    |> result.all,
  )
  let items =
    list.append(
      character_creation.novice_items(
        tables:,
        class_id: ClassId(profile.class_id),
        faction_id: profile.faction_id,
      ),
      probes,
    )
  let query_failed = dev_database.failure_of(error: _)
  dev_database.transaction(
    db: pool,
    deadline_ms: dev_database.default_timeout_ms,
    work: fn(connection) {
      use _ <- result.try(
        sql.delete_bot_items(
          connection,
          seat.character_id,
          seat.account.login_name,
        )
        |> result.map_error(query_failed),
      )
      worker.store_items(connection:, character_id: seat.character_id, items:)
      |> result.map_error(query_failed)
    },
  )
  |> result.map_error(dev_database.error_of(_, wrap: fn(failure) { failure }))
}

// ---- what the bot sends, and when ----

/// How the bot walks and how often it does each other duty, in milliseconds,
/// the whisper it makes and the press, if any, and the checks the flags asked for, in the order
/// the sitting runs them (`--trainer` with `--drop` are two of them).
pub type Schedule {
  Schedule(
    walk: Walk,
    chat_every_ms: Int,
    whisper: Option(Whispering),
    press: Option(Press),
    checks: List(CheckDuty),
  )
}

/// A check asked for by a flag. `EquipCheck` holds how often the bot looks for its next equip
/// move, in milliseconds; each other check holds its own duty.
pub type CheckDuty {
  TrainerCheck(TrainerDuty)
  EquipCheck(every_ms: Int)
  DropCheck(DropDuty)
  ProbeCheck(ProbeDuty)
  HuntCheck(HuntDuty)
}

/// How often the bot looks for the check's next step, in milliseconds.
fn check_every_ms(check check: CheckDuty) -> Int {
  case check {
    TrainerCheck(duty) -> duty.every_ms
    EquipCheck(every_ms:) -> every_ms
    DropCheck(duty) -> duty.every_ms
    ProbeCheck(duty) -> duty.every_ms
    HuntCheck(duty) -> duty.every_ms
  }
}

/// The equip probes, asked for with `--equip-answers`: for each kind the item the picker chose
/// from the saved sweep or the reason it chose none, and how often the bot looks for its next
/// move, in milliseconds.
pub type ProbeDuty {
  ProbeDuty(
    picks: List(Result(probe_picks.Pick, probe_checks.Missing)),
    every_ms: Int,
  )
}

/// The hunt, asked for with `--hunt` (the Creature2 id of the creature to kill) and the player
/// whose weapons the bot watches, asked for with `--weapons-of`, and how often the bot looks for
/// its next step, in milliseconds. `clock` reads the monotonic time in milliseconds the hunt and
/// its checks are timed by: a run reads the node's, a test gives the clock it drives.
pub type HuntDuty {
  HuntDuty(
    creature_id: Option(Int),
    weapons_of: Option(String),
    loot: Bool,
    every_ms: Int,
    clock: fn() -> Int,
  )
}

/// The quest-item drop check, asked for with `--drop`: the Creature2 id of the creature the bot
/// kills, the Quest2 `questPlayerFactionEnum` of each quest-start item (Item2 id to enum), the
/// rows the killer is chosen from and how often the bot looks for its next press, in
/// milliseconds.
pub type DropDuty {
  DropDuty(
    creature_id: Int,
    quest_items: Dict(Int, Int),
    rows: fight_plan.Rows,
    every_ms: Int,
  )
}

/// The trainer check, asked for with `--trainer`: the trainers' rows from the client's tables,
/// and how often the bot looks for its next step, in milliseconds.
pub type TrainerDuty {
  TrainerDuty(rows: trainer_checks.Rows, every_ms: Int)
}

/// A whisper to the player named `to`, every `every_ms`.
pub type Whispering {
  Whispering(to: String, every_ms: Int)
}

/// An ability the bot presses at a named player, every `every_ms` while that
/// player is in sight: the Spell4Base id of the ability the bot holds and the
/// player's name.
pub type Press {
  Press(spell4_base_id: Int, at: String, every_ms: Int)
}

/// The walk, a chat line every 10 s, a whisper every 30 s to the character the
/// bot sits beside (none for a bot at a place) and no press.
pub fn client_schedule(walk walk: Walk, where where: Where) -> Schedule {
  Schedule(
    walk:,
    chat_every_ms: 10_000,
    whisper: case where {
      Beside(name:) -> Some(Whispering(to: name, every_ms: 30_000))
      At(..) -> None
    },
    press: None,
    checks: [],
  )
}

/// What the sitting bot's schedule leaves undone.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Sitting bot loot",
      missing: "the drawn spot of a pickup unit: the client tosses the pickup along an arc, so its drawn spot is 7 to 12 units from the server position the bot reads from the 0x0262 and walks onto, and the bot has no drawn spot, so whether the client's own click range (5.0) holds at the drawn spot is judged by the person",
    ),
    gap.Entry(
      area: "Sitting bot loot",
      missing: "the one-item bit of the take: the bot always sends it clear, so a take with the bit set, which the server refuses, is not tried",
    ),
    gap.Entry(
      area: "Sitting bot loot",
      missing: "a cash drop and the loot spells: the vacuum names a cash drop at any range as the client's check does, but the sitting never ran a creature that drops cash, and the bot does not take a drop by walking over it (that takes only cash and loot spells)",
    ),
    gap.Entry(
      area: "Sitting bot loot",
      missing: "the expiry of a drop: a take the server answers with nothing (a full bag) says NOT SEEN, and the bot does not wait the 60 s after the kill that the live server took before it sent the removal 0x08A1",
    ),
    gap.Entry(
      area: "Sitting bot place",
      missing: "a quiet bot at a place: it sends one chat line every 10 s, on Say, Yell, Emote and Zone in turn, as a bot beside a character does, and no option turns the lines off",
    ),
    gap.Entry(
      area: "Sitting bot casts",
      missing: "the range of check 16: a Farmhand or a Reaper is judged by the spell it starts alone, so a rifle shot fired from close by passes, where the sitting list says the Farmhand shows its rifle at range",
    ),
    gap.Entry(
      area: "Sitting bot fights",
      missing: "check 7 for an Exile bot: the sitting bot judges check 7 for a Dominion bot only, so an Exile bot says NOT SEEN",
    ),
    gap.Entry(
      area: "Sitting bot fights",
      missing: "check 13 for a bot that walks: the sitting bot judges check 13 for a bot that stands still only, so a bot that walks says NOT SEEN",
    ),
    gap.Entry(
      area: "Sitting bot fights",
      missing: "what counts as a strike of the Battlebot or a sign of Commander Durek: a target entry for the bot in the go of their cast counts whatever it holds, so a heal counts, and so does an entry whose rows the bot cannot read",
    ),
    gap.Entry(
      area: "Sitting bot fights",
      missing: "the creatures the entry's burst shows: the burst books none, so a Battlebot, Commander Durek or Grim shown there says NOT SEEN for check 7, 13 or 14, and a tag in the tail of a 0x0262 of the burst is not read",
    ),
    gap.Entry(
      area: "Sitting bot fights",
      missing: "the nameplate of check 14: the bot reads that the server sent a tag by another unit for Grim, not what the client draws for it, so whether the nameplate turns grey is judged by the person, as is a FAIL after a strike the server does not tag: one that kills Grim, is deflected or refused, is told after its striker died or by a unit that does not see Grim, or is made while Grim walks home",
    ),
    gap.Entry(
      area: "Sitting bot trainers",
      missing: "the bot's distance from the trainer: it is not measured, and a learn the server refuses is answered with no 0x0860 as a learn with no window is, so a trainer check that says FAIL may be a bot more than 9 units from the trainer (the server holds no window) or a learn the server refused (a tradeskill it does not teach)",
    ),
    gap.Entry(
      area: "Sitting bot trainers",
      missing: "the choice of tradeskill is the first the trainer lists that the server's learn rule lets the bot learn, so a bot that holds every tradeskill they list says NOT SEEN, since the server then has nothing to teach it, and a bot at the most tradeskills sends the learn as a swap naming a held trade to drop, as the trainer window does (the server drops it, so a reused character loses a trade for each run); the window the client draws for the trainer is not judged",
    ),
    gap.Entry(
      area: "Sitting bot equip",
      missing: "`--equip` moves only the seven worn Novice pieces, off to the first empty bag slot and back, and judges what the client draws for a piece that comes back only as a 0x0933 display that is not 0 at the piece's slot, not as the piece's own display",
    ),
    gap.Entry(
      area: "Sitting bot equip",
      missing: "`--equip-answers` judges a refused requirement only as a 0x056A with a code that is not 0, not as the exact code the client's check gives (the codes come from several requirements, and the saved sweep holds only whether the client allows), so a server that refuses for another reason than the client's passes; a not-equippable item is judged as the exact code 31, at worn slot 0, the bot's own choice since the item has no slot of its own",
    ),
    gap.Entry(
      area: "Sitting bot equip",
      missing: "`--equip-answers` does not judge the look and the stats an equipped probe gives (the 0x0933 and the 0x093A), and it skips an item with a prerequisite, a bind-on-equip item, a unique-equipped item and bags, each counted in the NOT SEEN reason of its class, since the client's answer for them depends on more than the sweep holds; it also empties the bot's bag at each run, so the bag it had is gone",
    ),
    gap.Entry(
      area: "Sitting bot drops",
      missing: "the bot does not walk to the creature it kills: it presses at the lowest-numbered unit of the creature it has seen and not been told dead (the book holds no positions), so when that unit is beyond the press's reach it is pressed at every second for the whole sitting, no reachable unit of the creature is tried, and the check says NOT SEEN",
    ),
    gap.Entry(
      area: "Sitting bot drops",
      missing: "a loot grant that grows a stack the bot already holds: the server writes it as a 0x017F of the reason 15, which the drop check does not read, and a `--drop` run does not clear the bag, so a stackable quest-start item left by an earlier run shows as NOT SEEN, which hides a FAIL for a withheld item (item 6954 stacks to 1, so the Xenobreeder run is not affected)",
    ),
    gap.Entry(
      area: "Sitting bot drops",
      missing: "the number of kills: the bot stops pressing after `drop_checks.kills_wanted` (10) kills, this tooling's marked guess, since the client gives no count and the drop's chance is the server's own; a quest whose Quest2 `questPlayerFactionEnum` is 2 (both factions) is no evidence, so its item never passes, and no creature that drops a Dominion-only quest item is named",
    ),
    gap.Entry(
      area: "Sitting bot hunt",
      missing: "the bot's walk to the creature: it does not approach, it targets and presses at the lowest-numbered living unit of the Creature2 id it has been shown (the book holds no positions), so a creature out of the press's reach is pressed at every second until the 120 s deadline and the kill check says FAIL; the client sends nothing out of range (its check of the target's range, result 105, refuses before the send) and the bot does not measure the range, so each such press is one the client would not send",
    ),
    gap.Entry(
      area: "Sitting bot hunt",
      missing: "the cadence of the press and the deadline: one press each second and 120 s for the kill are this tooling's marked guesses; the client gives neither",
    ),
    gap.Entry(
      area: "Sitting bot hunt",
      missing: "the hunt of a creature named by its Creature2 id only: a creature the bot is shown for that id is the one hunted, whatever its faction or level, and a kill is judged by the first creature of the id that dies after a cast of the bot's at it",
    ),
    gap.Entry(
      area: "Sitting bot hunt",
      missing: "the target judged only by the cast it brings: the bot reads no answer to its 0x0185, so a target the server took is told by the cast start at that unit and a target it refused by the refusal 91, and a bot with no cast ability (a class whose default attack the server has not built, refused 285 until the plan for the Warrior and the Stalker merges) cannot pass it",
    ),
    gap.Entry(
      area: "Sitting bot hunt",
      missing: "the weapons check of the bot's own unit: the server tells the stat of a unit's drawn weapons to the other players only, so a hunter's weapons are judged by a second bot (`--weapons-of`), and the combat log option, which the bot does not send, is not read",
    ),
    gap.Entry(
      area: "Sitting bot replies",
      missing: "the wait for the server's answer to a message the bot sent is 5 s, this tooling's marked guess (`cast_checks.reply_window_ms`): the trainer's 0x0860, check 14's tag after a first strike, the equip's 0x0569, 0x0933 and 0x093A and the equip probe's 0x0569, 0x0568 or 0x056A each use it, and the client gives no time",
    ),
    gap.Entry(
      area: "Sitting bot fights",
      missing: "the bot's distance from the Battlebot or from Commander Durek: it is not measured, and a creature that has left still counts as first shown, so a creature far from the bot or gone counts as in the window of check 7 or check 13",
    ),
  ]
  |> list.append(creature_watch.gaps())
}

/// How many of each duty the bot has done.
type Done {
  Done(moves: Int, lines: Int, whispers: Int, presses: Int, checks: List(Int))
}

/// A chat line to send: its channel and its text.
type Line {
  Line(channel: ChannelType, text: String)
}

/// One thing the bot does at its time.
type Duty {
  /// The bot's `number`th move, counting from 0.
  Move(number: Int)
  /// A chat line.
  Chat(line: Line)
  /// The bot's `number`th whisper, counting from 1, to the player `to`.
  Whisper(number: Int, to: String)
  /// The bot's `number`th press, counting from 1.
  PressAt(number: Int)
  /// The bot's look for the next step of the check at `index` in its schedule's checks.
  CheckStep(index: Int)
}

/// The channels the chat lines go on, in turn.
const chat_turns = [
  chat_channel.Say,
  chat_channel.Yell,
  chat_channel.Emote,
  chat_channel.Zone,
]

/// The `number`th chat line, counting from 1: the channels in turn, and a text
/// that names the channel and counts the lines.
fn chat_line(number: Int) -> Line {
  let assert Ok(channel) =
    list.drop(chat_turns, { number - 1 } % list.length(chat_turns))
    |> list.first
    as "the turns are not empty"
  Line(
    channel:,
    text: "bot " <> channel_name(channel) <> " " <> int.to_string(number),
  )
}

/// The next duty and the time it is due, in milliseconds from the start: the
/// first move of a circle is due at 0, the first chat line, the first whisper and
/// the first press and the first step of each check after one of their own intervals. Duties due
/// together go chat, whisper, press, the checks' steps in the order of the schedule's checks, move.
/// A follow walk has no move duty: its moves are replays (`follow`). A standing
/// bot has none either.
fn next_duty(schedule schedule: Schedule, done done: Done) -> #(Int, Duty) {
  let line = done.lines + 1
  let whisper = done.whispers + 1
  let presses = done.presses + 1
  let whispers = case schedule.whisper {
    Some(whispering) -> [
      #(
        whisper * whispering.every_ms,
        Whisper(number: whisper, to: whispering.to),
      ),
    ]
    None -> []
  }
  let press_due =
    periodic(
      option.map(schedule.press, fn(press) { press.every_ms }),
      presses,
      PressAt,
    )
  let check_due =
    list.zip(schedule.checks, done.checks)
    |> list.index_map(fn(asked, index) {
      #({ asked.1 + 1 } * check_every_ms(asked.0), CheckStep(index:))
    })
  let talks =
    list.flatten([
      [#(line * schedule.chat_every_ms, Chat(line: chat_line(line)))],
      whispers,
      press_due,
      check_due,
    ])
  let candidates = case schedule.walk {
    Circle(move_every_ms:) ->
      list.append(talks, [
        #(done.moves * move_every_ms, Move(number: done.moves)),
      ])
    Follow(..) | Stand -> talks
  }
  let assert [first, ..rest] = candidates as "there are duties"
  list.fold(rest, first, fn(earliest, candidate) {
    case candidate.0 < earliest.0 {
      True -> candidate
      False -> earliest
    }
  })
}

/// The `number`th time a duty is due, as the list `next_duty` takes: one entry at `number`
/// intervals when the duty has an interval, none when it has not.
fn periodic(
  every_ms: Option(Int),
  number: Int,
  duty: fn(Int) -> Duty,
) -> List(#(Int, Duty)) {
  case every_ms {
    Some(every_ms) -> [#(number * every_ms, duty(number))]
    None -> []
  }
}

/// What the bot has done after one more duty.
fn after(done done: Done, duty duty: Duty) -> Done {
  case duty {
    Move(..) -> Done(..done, moves: done.moves + 1)
    Chat(..) -> Done(..done, lines: done.lines + 1)
    Whisper(..) -> Done(..done, whispers: done.whispers + 1)
    PressAt(..) -> Done(..done, presses: done.presses + 1)
    CheckStep(index:) ->
      Done(
        ..done,
        checks: changed_at(done.checks, index:, change: fn(steps) { steps + 1 }),
      )
  }
}

/// How many moves the circle has, so a turn takes 8 s at one move every 125 ms.
const circle_steps = 64

/// The circle's radius in units.
const circle_radius = 3.0

/// The bot's position at its `step`th move: a circle in the ground's plane (x
/// and z; y is up) whose first step is `start` and whose centre is one radius
/// along -x from it, `circle_steps` moves to a turn.
fn circle_position(
  start start: Place,
  step step: Int,
) -> #(Float, Float, Float) {
  let angle =
    maths.tau()
    *. int.to_float(step % circle_steps)
    /. int.to_float(circle_steps)
  #(
    start.x -. circle_radius +. circle_radius *. maths.cos(angle),
    start.y,
    start.z +. circle_radius *. maths.sin(angle),
  )
}

// ---- what the bot reads, prints and sums ----

/// One thing the bot found worth a line: something it sent or read.
pub type Event {
  /// A line the bot sent: the channel's name, its chat message id and its text.
  LineSent(channel: String, chat_message_id: Int, text: String)
  /// 0x0262: a unit shown to the bot.
  UnitShown(unit_id: Int, name: String)
  /// 0x0262: a creature shown to the bot, with its Creature2 id (0 when it has
  /// none).
  CreatureShown(unit_id: Int, creature_id: Int)
  /// 0x0262 for a creature the bot already holds: the client keeps the first
  /// unit (0x1403d9760), so the book keeps its Creature2 id too.
  CreatureRepeated(unit_id: Int, creature_id: Int, kept: Int)
  /// 0x0638: a unit moved.
  UnitMoved(
    unit_id: Int,
    server_time: Int,
    commands: List(relayed_movement.RelayedMovement),
  )
  /// 0x0355: a unit removed.
  UnitRemoved(unit_id: Int)
  /// 0x01C8: a line another player said.
  LineHeard(line: HeardLine)
  /// 0x0597 would be sent: a line with no sender name. The bot does not send it.
  NameLookupNeeded(line: HeardLine)
  /// 0x01C2: the answer to a line the bot sent.
  LineAccepted(chat_message_id: Int, name: String)
  /// 0x01D3: the refusal of a line the bot sent, with the result's number.
  LineRefused(chat_message_id: Int, channel_type: Int, result: Int)
  /// 0x01D9: the answer to a whisper that found no one.
  WhisperFailed(chat_message_id: Int, target: String)
  /// A cast, heal, absorb, buff or vital of the bot's the server told
  /// (`bots/sitting_bot/effects`).
  EffectReceived(effect: Effect)
  /// A press the bot sent: its cast id, the bag index and Spell4Base id of the
  /// ability, and the unit it names.
  PressSent(
    client_cast_id: Int,
    bag_index: Int,
    spell4_base_id: Int,
    target_unit_id: Int,
    target_name: String,
  )
  /// A press that was due and sent nothing, since the player is not in sight.
  PressSkipped(target_name: String)
  /// A click on a trainer the bot sent (0x07EA, kind 43).
  TrainerClicked(unit_id: Int, creature_id: Int)
  /// A learn the bot sent (0x0857).
  LearnSent(tradeskill_id: Int)
  /// The first 0x0860 for the tradeskill the bot's learn named.
  LearnAnswered(tradeskill_id: Int)
  /// A move of a worn piece or a probe item the bot sent (0x0182): what it moves and the places
  /// it leaves and goes to, as location and bag index.
  EquipMoveSent(of: MoveOf, item_guid: Int, from: ItemPlace, to: ItemPlace)
  /// A message of the hunt the bot sent: a target, a press of the default attack or a weapon
  /// toggle.
  HuntSent(send: hunt.Send)
  /// A message of the loot the bot sent: a walk onto a pickup, a take or the vacuum.
  LootSent(send: loot.Send)
  /// A 0x08A5 the bot read: the server granted this drop of a corpse to a looter.
  LootTaken(owner_unit_id: Int, looter_unit_id: Int, loot_id: Int, item_id: Int)
  /// The server ended the connection.
  ServerEnded(reason: String)
  /// A line the bot ends with for one check of the combat sitting: PASS, FAIL or
  /// NOT SEEN (`bots/sitting_bot/fight_checks`, `bots/sitting_bot/cast_checks`).
  Checked(line: String)
}

/// What a move of the bot's (0x0182) moves: a piece of its worn set, or the item of a probe.
pub type MoveOf {
  OfPiece(name: String)
  OfProbe(kind: probe_checks.Kind, item2_id: Int)
}

/// What an event says about one unit, for the readers that follow a unit's
/// showing, moving and removal (`booked`, `walk_watched`, `pressed_at`,
/// `followed`). Each lists the few kinds it acts on; `note` and `describe` keep
/// the full list of events, as they act on every one.
type OfUnit {
  Shown(unit_id: Int, name: String)
  ShownCreature(unit_id: Int, creature_id: Int)
  Moved(
    unit_id: Int,
    server_time: Int,
    commands: List(relayed_movement.RelayedMovement),
  )
  Removed(unit_id: Int)
  Other
}

/// The one place that lists every event to tell the kinds of `OfUnit` apart.
fn of_unit(event: Event) -> OfUnit {
  case event {
    UnitShown(unit_id:, name:) -> Shown(unit_id:, name:)
    CreatureShown(unit_id:, creature_id:) ->
      ShownCreature(unit_id:, creature_id:)
    UnitMoved(unit_id:, server_time:, commands:) ->
      Moved(unit_id:, server_time:, commands:)
    UnitRemoved(unit_id:) -> Removed(unit_id:)
    CreatureRepeated(..)
    | LineSent(..)
    | LineHeard(..)
    | NameLookupNeeded(..)
    | LineAccepted(..)
    | LineRefused(..)
    | WhisperFailed(..)
    | EffectReceived(..)
    | PressSent(..)
    | PressSkipped(..)
    | TrainerClicked(..)
    | LearnSent(..)
    | LearnAnswered(..)
    | EquipMoveSent(..)
    | HuntSent(..)
    | LootSent(..)
    | LootTaken(..)
    | ServerEnded(..)
    | Checked(..) -> Other
  }
}

/// What the bot counts for its summary.
pub type Tally {
  Tally(
    lines_sent: Int,
    answers_got: Int,
    lines_heard: Int,
    units_seen: Int,
    moves_seen: Int,
    effects_seen: Int,
    presses_sent: Int,
  )
}

/// A tally of nothing yet.
fn nothing_yet() -> Tally {
  Tally(
    lines_sent: 0,
    answers_got: 0,
    lines_heard: 0,
    units_seen: 0,
    moves_seen: 0,
    effects_seen: 0,
    presses_sent: 0,
  )
}

/// The tally after the event, and whether the event gets a line. Every event
/// does, but a unit's move: the first and every 20th are shown, so the log is
/// readable.
fn note(tally tally: Tally, event event: Event) -> #(Tally, Bool) {
  case event {
    LineSent(..) -> #(Tally(..tally, lines_sent: tally.lines_sent + 1), True)
    LineAccepted(..) | LineRefused(..) | WhisperFailed(..) -> #(
      Tally(..tally, answers_got: tally.answers_got + 1),
      True,
    )
    LineHeard(..) -> #(Tally(..tally, lines_heard: tally.lines_heard + 1), True)
    UnitShown(..) -> #(Tally(..tally, units_seen: tally.units_seen + 1), True)
    UnitMoved(..) -> {
      let moves_seen = tally.moves_seen + 1
      #(Tally(..tally, moves_seen:), moves_seen == 1 || moves_seen % 20 == 0)
    }
    EffectReceived(..) -> #(
      Tally(..tally, effects_seen: tally.effects_seen + 1),
      True,
    )
    PressSent(..) -> #(
      Tally(..tally, presses_sent: tally.presses_sent + 1),
      True,
    )
    UnitRemoved(..)
    | CreatureShown(..)
    | CreatureRepeated(..)
    | NameLookupNeeded(..)
    | PressSkipped(..)
    | TrainerClicked(..)
    | LearnSent(..)
    | LearnAnswered(..)
    | EquipMoveSent(..)
    | HuntSent(..)
    | LootSent(..)
    | LootTaken(..)
    | ServerEnded(..)
    | Checked(..) -> #(tally, True)
  }
}

/// The line a person reads for the event.
fn describe(event: Event) -> String {
  case event {
    LineSent(channel:, chat_message_id:, text:) ->
      "sent "
      <> channel
      <> " (id "
      <> int.to_string(chat_message_id)
      <> "): "
      <> text
    UnitShown(unit_id:, name:) ->
      "shown unit " <> int.to_string(unit_id) <> " " <> name
    CreatureShown(unit_id:, creature_id:) ->
      creature_book.line(unit_id:, creature_id:, shown: creature_book.Added)
    CreatureRepeated(unit_id:, creature_id:, kept:) ->
      creature_book.line(
        unit_id:,
        creature_id:,
        shown: creature_book.Repeated(kept:),
      )
    UnitMoved(unit_id:, ..) -> "unit " <> int.to_string(unit_id) <> " moved"
    UnitRemoved(unit_id:) -> "unit " <> int.to_string(unit_id) <> " removed"
    LineHeard(line:) ->
      "heard "
      <> heard_channel(line)
      <> " from "
      <> line.sender
      <> ": "
      <> line.text
    NameLookupNeeded(line:) ->
      "would send 0x0597 for the name of the sender of: " <> line.text
    LineAccepted(chat_message_id:, name:) ->
      "answer 0x01C2: line "
      <> int.to_string(chat_message_id)
      <> " accepted as "
      <> name
    LineRefused(chat_message_id:, channel_type:, result:) ->
      "answer 0x01D3: line "
      <> int.to_string(chat_message_id)
      <> " refused on "
      <> channel_name(chat_channel.from_id(id: channel_type))
      <> " with result "
      <> int.to_string(result)
    WhisperFailed(chat_message_id:, target:) ->
      "answer 0x01D9: whisper "
      <> int.to_string(chat_message_id)
      <> " to "
      <> target
      <> " failed"
    EffectReceived(effect:) -> effects.describe(effect)
    PressSent(
      client_cast_id:,
      bag_index:,
      spell4_base_id:,
      target_unit_id:,
      target_name:,
    ) ->
      "sent press 0x009A: cast id "
      <> int.to_string(client_cast_id)
      <> " bag index "
      <> int.to_string(bag_index)
      <> " spell4 base "
      <> int.to_string(spell4_base_id)
      <> " at unit "
      <> int.to_string(target_unit_id)
      <> " "
      <> target_name
    PressSkipped(target_name:) ->
      "press skipped: " <> target_name <> " is not in sight"
    TrainerClicked(unit_id:, creature_id:) ->
      "sent trainer click 0x07EA kind 43: unit "
      <> int.to_string(unit_id)
      <> " Creature2 "
      <> int.to_string(creature_id)
    LearnSent(tradeskill_id:) ->
      "sent learn 0x0857: tradeskill " <> int.to_string(tradeskill_id)
    LearnAnswered(tradeskill_id:) ->
      "answer 0x0860: tradeskill " <> int.to_string(tradeskill_id)
    EquipMoveSent(of:, item_guid:, from:, to:) ->
      "sent equip move 0x0182: "
      <> case of {
        OfPiece(name:) -> name
        OfProbe(item2_id:, ..) -> "probe " <> int.to_string(item2_id)
      }
      <> " item "
      <> int.to_string(item_guid)
      <> " from "
      <> int.to_string(from.location)
      <> "/"
      <> int.to_string(from.bag_index)
      <> " to "
      <> int.to_string(to.location)
      <> "/"
      <> int.to_string(to.bag_index)
    HuntSent(send:) -> "sent " <> describe_hunt_send(send:)
    LootSent(send:) -> "sent " <> describe_loot_send(send:)
    LootTaken(owner_unit_id:, looter_unit_id:, loot_id:, item_id:) ->
      "heard the loot "
      <> int.to_string(loot_id)
      <> " of item "
      <> int.to_string(item_id)
      <> " of unit "
      <> int.to_string(owner_unit_id)
      <> " taken by unit "
      <> int.to_string(looter_unit_id)
    ServerEnded(reason:) -> "the server ended the connection: " <> reason
    Checked(line:) -> line
  }
}

/// What the hunt's message says: its message id and what it does.
fn describe_hunt_send(send send: hunt.Send) -> String {
  case send {
    hunt.DrawWeapons -> "weapons toggle 0x0177: draw"
    hunt.SetTarget(unit_id:) -> "target 0x0185: unit " <> int.to_string(unit_id)
    hunt.ClearTarget -> "target 0x0185: none"
    hunt.Attack -> "default attack 0x00E3"
    hunt.SheatheWeapons -> "weapons toggle 0x0177: sheathe"
  }
}

/// What the loot's message says: its message id and what it does.
fn describe_loot_send(send send: loot.Send) -> String {
  case send {
    loot.WalkTo(place: #(x, _y, z)) ->
      "walk 0x0637 onto the pickup at "
      <> float.to_string(x)
      <> ", "
      <> float.to_string(z)
    loot.Take(owner_unit_id:, loot_id:) ->
      "take 0x014F: corpse "
      <> int.to_string(owner_unit_id)
      <> ", loot "
      <> int.to_string(loot_id)
    loot.Vacuum(loot_ids:) ->
      "vacuum 0x01AD: loot "
      <> string.join(list.map(loot_ids, int.to_string), ", ")
  }
}

/// The channel a heard line came on, by name, with its id when it has one.
fn heard_channel(line: HeardLine) -> String {
  let name = channel_name(chat_channel.from_id(id: line.channel_type))
  case line.channel_id {
    0 -> name
    id -> name <> " " <> int.to_string(id)
  }
}

fn channel_name(channel: ChannelType) -> String {
  case channel {
    chat_channel.Say -> "say"
    chat_channel.Yell -> "yell"
    chat_channel.Emote -> "emote"
    chat_channel.Zone -> "zone"
    chat_channel.ZonePvP -> "zone pvp"
    chat_channel.Trade -> "trade"
    chat_channel.Nexus -> "nexus"
    chat_channel.Custom -> "custom"
    chat_channel.Whisper -> "whisper"
    chat_channel.Party -> "party"
    chat_channel.Guild -> "guild"
    chat_channel.GuildOfficer -> "officer"
    chat_channel.Support -> "support"
    chat_channel.Instance -> "instance"
    chat_channel.AccountWhisper -> "account whisper"
    chat_channel.Other(id:) -> "channel " <> int.to_string(id)
  }
}

/// The one line the bot ends with.
fn summary(tally: Tally) -> String {
  "sitting bot left: lines sent "
  <> int.to_string(tally.lines_sent)
  <> ", answers got "
  <> int.to_string(tally.answers_got)
  <> ", lines heard "
  <> int.to_string(tally.lines_heard)
  <> ", units seen "
  <> int.to_string(tally.units_seen)
  <> ", effects seen "
  <> int.to_string(tally.effects_seen)
  <> ", presses sent "
  <> int.to_string(tally.presses_sent)
}

/// The events a message of the server is: none for a message the bot does not
/// follow.
pub fn events_of(frame: Frame) -> List(Event) {
  case frame.message_id {
    0x0262 -> {
      let assert Ok(created) = game_client.created_unit(body: frame.body)
        as "0x0262 decodes as a player's, a creature's, a pickup's, a harvest node's, a player's bot's or a static object's"
      case created {
        game_client.PlayerCreated(unit:) -> [
          UnitShown(unit_id: unit.unit_id, name: unit.name),
        ]
        game_client.CreatureCreated(unit:) -> [
          CreatureShown(unit_id: unit.unit_id, creature_id: unit.creature_id),
        ]
        game_client.GhostCreated(..)
        | game_client.PickupCreated(..)
        | game_client.HarvestCreated(..)
        | game_client.PlugCreated(..)
        | game_client.PetCreated(..)
        | game_client.MountCreated(..)
        | game_client.ObjectCreated(..) -> []
      }
    }
    0x0638 -> {
      let assert Ok(moved) = unit_movement.decode(frame.body)
        as "0x0638 decodes"
      [
        UnitMoved(
          unit_id: moved.unit_id,
          server_time: moved.server_time,
          commands: moved.commands,
        ),
      ]
    }
    0x0355 -> {
      let assert Ok(gone) = unit_destroyed.decode(frame.body)
        as "0x0355 decodes"
      [UnitRemoved(unit_id: gone.unit_id)]
    }
    0x01C8 -> {
      let assert Ok(line) = game_client.heard_line(frame:) as "0x01C8 is a line"
      case line.sender {
        "" -> [LineHeard(line:), NameLookupNeeded(line:)]
        _ -> [LineHeard(line:)]
      }
    }
    0x01C2 -> {
      let assert Ok(accept) = chat_line_accepted.decode(frame.body)
        as "0x01C2 decodes"
      [LineAccepted(chat_message_id: accept.chat_message_id, name: accept.name)]
    }
    0x01D3 -> {
      let assert Ok(refusal) = chat_result.decode(frame.body)
        as "0x01D3 decodes"
      [
        LineRefused(
          chat_message_id: refusal.chat_message_id,
          channel_type: refusal.channel_type,
          result: chat_channel_result.to_value(refusal.result),
        ),
      ]
    }
    0x01D9 -> {
      let assert Ok(failed) = whisper_failed.decode(frame.body)
        as "0x01D9 decodes"
      [
        WhisperFailed(
          chat_message_id: failed.chat_message_id,
          target: game_client.from_units(failed.target_name),
        ),
      ]
    }
    _ -> []
  }
}

// ---- the sitting ----

/// The bot at its table: its connection and what it has read but not used, its
/// chat, the zone channel of its entry, and what it has done and counted.
pub opaque type Sitting {
  Sitting(
    game: Game,
    have: BitArray,
    chatter: Chatter,
    zone_channel: Int,
    seat: Seat,
    schedule: Schedule,
    following: Option(Following),
    bag_index: Option(Int),
    target_unit_id: Option(Int),
    done: Done,
    tally: Tally,
    book: Book,
    creatures: creature_book.Book,
    routes: creature_watch.Routes,
    watch: creature_watch.Watch,
    tracker: cast_tracker.Tracker,
    checks: cast_checks.State,
    fights: fight_checks.State,
    running: List(RunningCheck),
    started_ms: Int,
    ends_ms: Int,
    report: fn(Event) -> Nil,
  )
}

/// The longest the bot waits for the server before it looks again for a request
/// to stop, in milliseconds.
const stop_check_ms = 100

/// Logs in as the bot's account and plays its character into the world, as the
/// load player does, then sits there until `for_ms` has passed, a stop is asked
/// of this process (`request_stop`, SIGTERM through `stop_on_sigterm`) or the
/// server closes the connection: it sends what the schedule says, tells
/// `report` each event that gets a line, closes its connection and gives what it
/// counted. A step of the server that is not what the client expects stops the
/// process.
pub fn sit(
  ports ports: Ports,
  seat seat: Seat,
  where where: Where,
  schedule schedule: Schedule,
  names names: ability.SpellNames,
  routes routes: creature_watch.Routes,
  for_ms for_ms: Int,
  report report: fn(Event) -> Nil,
) -> Tally {
  let #(game, auth, burst, have) = enter_seat(ports:, seat:)
  let started_ms = runtime.now().monotonic_ms
  let sitting =
    sitting_in(
      game:,
      have:,
      burst:,
      seat:,
      where:,
      schedule:,
      names:,
      routes:,
      started_ms:,
      for_ms:,
      report:,
    )
  let sitting = keep_sitting(read_burst(sitting, burst))
  let sitting =
    list.fold(
      checks_report(sitting:, now_ms: since_start_ms(sitting:)),
      sitting,
      fn(sitting, line) { note_and_report(sitting:, event: Checked(line:)) },
    )
  game_client.close(game:)
  let _closed = mug.shutdown(auth)
  sitting.tally
}

/// Logs in as the seated bot's account, plays its character into the world and reports its
/// zone, as the client does when its terrain is loaded. Gives the game connection, the login's
/// socket, the entry's frames and the bytes beyond.
pub fn enter_seat(
  ports ports: Ports,
  seat seat: Seat,
) -> #(Game, mug.Socket, List(Frame), BitArray) {
  let #(game, auth) = load_player.log_in(account: seat.account, ports:)
  load_player.list_characters(game)
  let #(burst, have) =
    load_player.play_into_world(game:, character_id: seat.character_id)
  report_terrain(game:, world_zone_id: seat.place.world_zone_id)
  #(game, auth, burst, have)
}

/// Sends what the client sends when the terrain of the zone it is in is loaded (0x00F2).
pub fn report_terrain(
  game game: Game,
  world_zone_id world_zone_id: Int,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: terrain_loaded.message_id,
    encoded: terrain_loaded.encode(TerrainLoaded(world_zone_id:)),
  )
}

/// The bot seated at `started_ms` in the world its entry's `burst` shows it in, that
/// has read nothing yet and sits for `for_ms`.
pub fn sitting_in(
  game game: Game,
  have have: BitArray,
  burst burst: List(Frame),
  seat seat: Seat,
  where where: Where,
  schedule schedule: Schedule,
  names names: ability.SpellNames,
  routes routes: creature_watch.Routes,
  started_ms started_ms: Int,
  for_ms for_ms: Int,
  report report: fn(Event) -> Nil,
) -> Sitting {
  let player = game_client.unit_create_player_in(frames: burst)
  Sitting(
    game:,
    have:,
    chatter: game_client.chatter(game:),
    zone_channel: game_client.zone_channel_in(frames: burst),
    seat:,
    schedule:,
    following: case schedule.walk, where {
      Follow(delay_ms:), Beside(name:) ->
        Some(follow.new(near: name, delay_ms:))
      Follow(..), At(..) | Circle(..), _ | Stand, _ -> None
    },
    bag_index: option.map(schedule.press, bag_index_of(burst:, press: _)),
    target_unit_id: None,
    done: Done(
      moves: 0,
      lines: 0,
      whispers: 0,
      presses: 0,
      checks: list.map(schedule.checks, fn(_) { 0 }),
    ),
    tally: nothing_yet(),
    book: effects.new_book(),
    creatures: creature_book.new(),
    routes:,
    watch: creature_watch.new(),
    tracker: cast_tracker.new(),
    checks: cast_checks.new(own_unit_id: player.unit_id, name_of: fn(spell4_id) {
      ability.spell_name(names:, spell4_id:)
    }),
    fights: fight_checks.new(
      own_unit_id: player.unit_id,
      own_faction_id: player.tail.faction_id,
      standing: schedule.walk == Stand,
    ),
    running: list.map(schedule.checks, fn(asked) {
      case asked {
        TrainerCheck(duty) ->
          RunningTrainer(trainer_checks.new(
            rows: duty.rows,
            own_unit_id: player.unit_id,
            own_faction_id: player.tail.faction_id,
            level: option.from_result(unit_fields.stat(
              tail: player.tail,
              stat_id: unit_fields.level_stat,
            )),
          ))
        EquipCheck(..) ->
          RunningEquip(equip_checks.new(
            own_unit_id: player.unit_id,
            items: game_client.items_in(frames: burst),
          ))
        DropCheck(duty) ->
          RunningDrop(Drops(
            duty:,
            state: drop_checks.new(
              own_faction_id: player.tail.faction_id,
              quest_items: duty.quest_items,
            ),
            killer: fight_plan.killer(
              bag: game_client.loadout_in(frames: burst).abilities,
              rows: duty.rows,
            ),
            ready_ms: 0,
          ))
        HuntCheck(duty) ->
          RunningHunt(
            Hunting(
              duty:,
              started_ms: duty.clock(),
              own_unit_id: player.unit_id,
              hunt: option.map(duty.creature_id, fn(creature_id) {
                hunt.new(
                  creature_id:,
                  kills_wanted: hunt.kills_for(looting: duty.loot),
                )
              }),
              checks: hunt_checks.new(
                own_unit_id: player.unit_id,
                creature_id: duty.creature_id,
                watching: duty.weapons_of,
              ),
              loot: case duty.loot {
                True ->
                  Some(Looting(
                    rule: loot.took(
                      loot: loot.new(own_unit_id: player.unit_id),
                      heard: loot.Placed(place: game_client.placed_at(
                        unit: player,
                      )),
                      at_ms: 0,
                    ),
                    checks: loot_checks.new(own_unit_id: player.unit_id),
                  ))
                False -> None
              },
            ),
          )
        ProbeCheck(duty) ->
          RunningProbe(
            probe_checks.new(plan: probe_picks.probes_in(
              picks: duty.picks,
              items: game_client.items_in(frames: burst),
            )),
          )
      }
    }),
    started_ms:,
    ends_ms: started_ms + for_ms,
    report:,
  )
}

/// The drop check at a sitting: its duty, what its rule has read, the press the bot kills with
/// (or why its bag holds none) and the time since the sitting began at which the bot may press
/// again.
type Drops {
  Drops(
    duty: DropDuty,
    state: drop_checks.State,
    killer: Result(fight_plan.Press, fight_plan.PlanError),
    ready_ms: Int,
  )
}

/// The hunt at a sitting: its duty, the rule that decides what the bot sends (none for a bot that
/// only watches) and what the checks have read. `started_ms` is the duty's clock when the hunt
/// was seated: the hunt and its checks are timed from it.
type Hunting {
  Hunting(
    duty: HuntDuty,
    started_ms: Int,
    own_unit_id: Int,
    hunt: Option(hunt.Hunt),
    checks: hunt_checks.State,
    loot: Option(Looting),
  )
}

/// The loot of a looting hunt: the rule that decides the walk, the take and the vacuum, and
/// what the checks have read. Both are timed by the hunt's clock.
type Looting {
  Looting(rule: loot.Loot, checks: loot_checks.State)
}

/// A check the sitting runs, with what its rule has read.
type RunningCheck {
  RunningHunt(Hunting)
  RunningTrainer(trainer_checks.State)
  RunningEquip(equip_checks.State)
  RunningDrop(Drops)
  RunningProbe(probe_checks.State)
}

/// The sitting after the step of the check at `index` in its schedule's checks, which sends
/// what the check's rule says is next, if anything, and reports it.
pub fn check_step(sitting sitting: Sitting, index index: Int) -> Sitting {
  on_check(sitting:, index:, change: step)
}

/// The sitting after `change` is made on the check at `index` (none changes nothing), which
/// gives the sitting it left and the check as it is after.
fn on_check(
  sitting sitting: Sitting,
  index index: Int,
  change change: fn(Sitting, RunningCheck) -> #(Sitting, RunningCheck),
) -> Sitting {
  case list.drop(sitting.running, index) {
    [] -> sitting
    [check, ..] -> {
      let #(sitting, check) = change(sitting, check)
      Sitting(
        ..sitting,
        running: changed_at(sitting.running, index:, change: fn(_) { check }),
      )
    }
  }
}

/// The items with the one at `index` changed.
fn changed_at(
  items items: List(a),
  index index: Int,
  change change: fn(a) -> a,
) -> List(a) {
  list.index_map(items, fn(item, at) {
    case at == index {
      True -> change(item)
      False -> item
    }
  })
}

/// What the check sends next, if anything, and the check after it.
fn step(
  sitting sitting: Sitting,
  check check: RunningCheck,
) -> #(Sitting, RunningCheck) {
  case check {
    RunningTrainer(state) -> trainer_stepped(sitting:, state:)
    RunningEquip(state) -> equip_stepped(sitting:, state:)
    RunningDrop(drops) -> drop_stepped(sitting:, drops:)
    RunningProbe(state) -> probe_stepped(sitting:, state:)
    RunningHunt(hunting) -> hunt_stepped(sitting:, hunting:)
  }
}

/// The hunt sends what its rule says is next at the time since the sitting began, reports
/// each message and hands it to the checks; an ending the rule reached is handed to them too.
/// A looting hunt then steps its loot, which goes on after the hunt has ended.
fn hunt_stepped(
  sitting sitting: Sitting,
  hunting hunting: Hunting,
) -> #(Sitting, RunningCheck) {
  let at_ms = hunt_ms(hunting:)
  let #(sitting, hunting) = hunt_decided(sitting:, hunting:, at_ms:)
  let #(sitting, hunting) = loot_stepped(sitting:, hunting:, at_ms:)
  #(sitting, RunningHunt(hunting))
}

/// The hunt's own step. A looting hunt that has killed waits for the take of its first drop
/// before it targets the next creature.
fn hunt_decided(
  sitting sitting: Sitting,
  hunting hunting: Hunting,
  at_ms at_ms: Int,
) -> #(Sitting, Hunting) {
  let waits = case hunting.loot {
    Some(looting) -> loot.waiting(loot: looting.rule, at_ms:)
    None -> False
  }
  case hunting.hunt, waits {
    None, _ | _, True -> #(sitting, hunting)
    Some(running), False -> {
      let #(after, sends) =
        hunt.step(hunt: running, creatures: sitting.creatures, at_ms:)
      let sitting = list.fold(sends, sitting, hunt_sent)
      let checks =
        list.fold(sends, hunting.checks, fn(checks, send) {
          case send {
            hunt.SetTarget(unit_id:) ->
              hunt_checks.sent(
                state: checks,
                sent: hunt_checks.Targeted(unit_id:),
                at_ms:,
              )
            hunt.Attack ->
              hunt_checks.sent(state: checks, sent: hunt_checks.Pressed, at_ms:)
            hunt.DrawWeapons | hunt.ClearTarget | hunt.SheatheWeapons -> checks
          }
        })
      let hunting =
        Hunting(
          ..hunting,
          hunt: Some(after),
          checks: hunt_ended(before: hunting.hunt, after:, checks:, at_ms:),
        )
      #(sitting, hunting)
    }
  }
}

/// The loot after the server or the hunt told it something: the rule and the checks read it.
fn loot_heard(
  hunting hunting: Hunting,
  heard heard: loot.Heard,
  at_ms at_ms: Int,
) -> Hunting {
  case hunting.loot {
    None -> hunting
    Some(looting) ->
      Hunting(
        ..hunting,
        loot: Some(Looting(
          rule: loot.took(loot: looting.rule, heard:, at_ms:),
          checks: loot_checks.heard(state: looting.checks, heard:, at_ms:),
        )),
      )
  }
}

/// The loot sends what its rule says is next, reports each message and hands it to the checks.
/// A walk is taken as done: the bot stands at the pickup unit's place from then on.
fn loot_stepped(
  sitting sitting: Sitting,
  hunting hunting: Hunting,
  at_ms at_ms: Int,
) -> #(Sitting, Hunting) {
  case hunting.loot {
    None -> #(sitting, hunting)
    Some(looting) -> {
      let #(rule, sends) = loot.step(loot: looting.rule, at_ms:)
      let hunting = Hunting(..hunting, loot: Some(Looting(..looting, rule:)))
      list.fold(sends, #(sitting, hunting), fn(held, send) {
        let #(sitting, hunting) = held
        let sitting = loot_sent(sitting:, send:)
        let hunting = case send {
          loot.WalkTo(place:) ->
            loot_heard(hunting:, heard: loot.Placed(place:), at_ms:)
          loot.Take(owner_unit_id:, loot_id:) ->
            loot_checks_sent(
              hunting:,
              sent: loot_checks.Took(owner_unit_id:, loot_id:),
              at_ms:,
            )
          loot.Vacuum(loot_ids:) ->
            loot_checks_sent(
              hunting:,
              sent: loot_checks.Vacuumed(loot_ids:),
              at_ms:,
            )
        }
        #(sitting, hunting)
      })
    }
  }
}

fn loot_checks_sent(
  hunting hunting: Hunting,
  sent sent: loot_checks.Sent,
  at_ms at_ms: Int,
) -> Hunting {
  case hunting.loot {
    None -> hunting
    Some(looting) ->
      Hunting(
        ..hunting,
        loot: Some(
          Looting(
            ..looting,
            checks: loot_checks.sent(state: looting.checks, sent:, at_ms:),
          ),
        ),
      )
  }
}

/// Sends the loot's message as the client does and reports it.
fn loot_sent(sitting sitting: Sitting, send send: loot.Send) -> Sitting {
  case send {
    loot.WalkTo(place: #(x, y, z)) ->
      game_client.move_to(
        game: sitting.game,
        clock: since_start_ms(sitting:),
        x:,
        y:,
        z:,
      )
    loot.Take(owner_unit_id:, loot_id:) ->
      game_client.take_loot(game: sitting.game, owner_unit_id:, loot_id:)
    loot.Vacuum(..) -> game_client.loot_vacuum(game: sitting.game)
  }
  note_and_report(sitting:, event: LootSent(send:))
}

/// The checks after the hunt's rule: when its ending is new, they are told it.
fn hunt_ended(
  before before: Option(hunt.Hunt),
  after after: hunt.Hunt,
  checks checks: hunt_checks.State,
  at_ms at_ms: Int,
) -> hunt_checks.State {
  let was_over = case option.map(before, hunt.ending) {
    Some(Some(_)) -> True
    _ -> False
  }
  case hunt.ending(hunt: after), was_over {
    Some(ending), False -> hunt_checks.ended(state: checks, ending:, at_ms:)
    _, _ -> checks
  }
}

/// Sends the hunt's message as the client does and reports it.
fn hunt_sent(sitting: Sitting, send: hunt.Send) -> Sitting {
  case send {
    hunt.DrawWeapons ->
      game_client.toggle_weapons(game: sitting.game, sheathe: False)
    hunt.SheatheWeapons ->
      game_client.toggle_weapons(game: sitting.game, sheathe: True)
    hunt.SetTarget(unit_id:) ->
      game_client.set_target(game: sitting.game, unit_id:)
    hunt.ClearTarget -> game_client.set_target(game: sitting.game, unit_id: 0)
    hunt.Attack -> game_client.default_attack(game: sitting.game)
  }
  note_and_report(sitting:, event: HuntSent(send:))
}

/// The drop duty presses the killer at the creature's lowest-numbered living unit when the rule wants a
/// kill, the press is ready and the unit is not dead.
fn drop_stepped(
  sitting sitting: Sitting,
  drops drops: Drops,
) -> #(Sitting, RunningCheck) {
  let at_ms = since_start_ms(sitting:)
  use <- bool.guard(
    !drop_checks.wants_a_press(state: drops.state) || at_ms < drops.ready_ms,
    #(sitting, RunningDrop(drops)),
  )
  let unit =
    creature_book.unit_where(
      book: sitting.creatures,
      creature_id: drops.duty.creature_id,
      keep: fn(unit_id) { drop_checks.alive(state: drops.state, unit_id:) },
    )
  case drops.killer, unit {
    Ok(killer), Ok(unit_id) -> #(
      send_press(
        sitting:,
        bag_index: killer.bag_index,
        spell4_base_id: killer.spell4_base_id,
        target_unit_id: unit_id,
        target_name: "Creature2 " <> int.to_string(drops.duty.creature_id),
      ),
      RunningDrop(
        Drops(
          ..drops,
          state: drop_checks.pressed(state: drops.state, unit_id:),
          ready_ms: at_ms + killer.wait_ms,
        ),
      ),
    )
    _, _ -> #(sitting, RunningDrop(drops))
  }
}

/// Sends the press and reports it. The client's cast ids start at 2 and count up
/// (0x140c1e71c).
fn send_press(
  sitting sitting: Sitting,
  bag_index bag_index: Int,
  spell4_base_id spell4_base_id: Int,
  target_unit_id target_unit_id: Int,
  target_name target_name: String,
) -> Sitting {
  let client_cast_id = sitting.tally.presses_sent + 2
  game_client.press_ability(
    game: sitting.game,
    client_cast_id:,
    bag_index:,
    target: target_unit_id,
  )
  note_and_report(
    sitting:,
    event: PressSent(
      client_cast_id:,
      bag_index:,
      spell4_base_id:,
      target_unit_id:,
      target_name:,
    ),
  )
}

/// The equip duty sends the move the rule says is next, if any.
fn equip_stepped(
  sitting sitting: Sitting,
  state state: equip_checks.State,
) -> #(Sitting, RunningCheck) {
  let at_ms = since_start_ms(sitting:)
  case equip_checks.next_step(state:, now_ms: at_ms) {
    None -> #(sitting, RunningEquip(state))
    Some(step) -> {
      let equip_checks.Move(piece:, item_guid:, from:, to:) = step
      #(
        send_move(
          sitting:,
          of: OfPiece(name: piece.name),
          item_guid:,
          from:,
          to:,
        ),
        RunningEquip(equip_checks.sent(state:, step:, at_ms:)),
      )
    }
  }
}

/// The probe duty sends the move the rule says is next, if any.
fn probe_stepped(
  sitting sitting: Sitting,
  state state: probe_checks.State,
) -> #(Sitting, RunningCheck) {
  let at_ms = since_start_ms(sitting:)
  case probe_checks.next_step(state:, now_ms: at_ms) {
    None -> #(sitting, RunningProbe(state))
    Some(step) -> #(
      send_move(
        sitting:,
        of: OfProbe(kind: step.kind, item2_id: step.item2_id),
        item_guid: step.item_guid,
        from: step.from,
        to: step.to,
      ),
      RunningProbe(probe_checks.sent(state:, step:, at_ms:)),
    )
  }
}

/// Sends the move of one item (0x0182) and reports it.
fn send_move(
  sitting sitting: Sitting,
  of of: MoveOf,
  item_guid item_guid: Int,
  from from: ItemPlace,
  to to: ItemPlace,
) -> Sitting {
  game_client.send_world(
    game: sitting.game,
    message_id: item_move.message_id,
    body: item_bot.move_body(from:, to:),
  )
  note_and_report(sitting:, event: EquipMoveSent(of:, item_guid:, from:, to:))
}

/// The trainer duty sends the click or the learn the rule says is next, if any.
fn trainer_stepped(
  sitting sitting: Sitting,
  state state: trainer_checks.State,
) -> #(Sitting, RunningCheck) {
  case trainer_checks.next_step(state:, creatures: sitting.creatures) {
    None -> #(sitting, RunningTrainer(state))
    Some(step) -> {
      let event = case step {
        trainer_checks.Click(unit_id:, creature_id:) -> {
          game_client.click(
            game: sitting.game,
            unit_id:,
            kind: interaction.trainer_kind,
          )
          TrainerClicked(unit_id:, creature_id:)
        }
        trainer_checks.Learn(tradeskill_id:, replaced_id:) -> {
          let assert Ok(body) =
            tradeskill_learn.encode(TradeskillLearn(
              learn_id: tradeskill_id,
              replaced_id:,
            ))
            as "0x857 encodes"
          game_client.send_world(
            game: sitting.game,
            message_id: tradeskill_learn.message_id,
            body:,
          )
          LearnSent(tradeskill_id:)
        }
      }
      #(
        note_and_report(sitting:, event:),
        RunningTrainer(trainer_checks.sent(
          state:,
          step:,
          at_ms: since_start_ms(sitting:),
        )),
      )
    }
  }
}

/// What the sitting's checks of the casts have judged.
pub fn checks_of(sitting sitting: Sitting) -> cast_checks.State {
  sitting.checks
}

/// The line for each check, in order, as the sitting prints them at its end: check 1's,
/// check 3's, check 4's, check 10's and check 12b's, the fight checks' (7, 13 and 14) at
/// `now_ms` since the sitting began, then the cast checks', then the lines of each check the
/// sitting was asked for, in the order of the schedule's checks.
pub fn checks_report(
  sitting sitting: Sitting,
  now_ms now_ms: Int,
) -> List(String) {
  [
    creature_watch.line(watch: sitting.watch, creatures: sitting.creatures),
    creature_watch.route_line(
      watch: sitting.watch,
      creatures: sitting.creatures,
      check: creature_watch.LoopClosesItsLap,
    ),
    creature_watch.route_line(
      watch: sitting.watch,
      creatures: sitting.creatures,
      check: creature_watch.TripRetracesItsLine,
    ),
    creature_watch.pair_line(
      watch: sitting.watch,
      creatures: sitting.creatures,
      check: creature_watch.HoundBesideMaster,
    ),
    creature_watch.pair_line(
      watch: sitting.watch,
      creatures: sitting.creatures,
      check: creature_watch.BruiserWithSurvivor,
    ),
    ..list.append(
      fight_checks.lines(
        state: sitting.fights,
        creatures: sitting.creatures,
        now_ms:,
      ),
      cast_checks.lines(state: sitting.checks, creatures: sitting.creatures),
    )
  ]
  |> list.append(
    list.flat_map(sitting.running, check_lines(sitting:, check: _, now_ms:)),
  )
}

/// The lines of a check at `now_ms` since the sitting began: one for the trainer check, one for
/// each piece of the equip check, one for each kind of probe, one for the drop check.
fn check_lines(
  sitting sitting: Sitting,
  check check: RunningCheck,
  now_ms now_ms: Int,
) -> List(String) {
  case check {
    RunningTrainer(state) -> [
      trainer_checks.line(state:, creatures: sitting.creatures, now_ms:),
    ]
    RunningEquip(state) ->
      list.map(equip_checks.outcomes(state:, now_ms:), equip_checks.line)
    RunningProbe(state) -> probe_checks.lines(state:, now_ms:)
    // The hunt is timed by its own clock, the one its sends and reads were stamped with, so it
    // is judged at that clock's now, whatever the sitting's `now_ms` is.
    RunningHunt(hunting) ->
      list.append(
        hunt_checks.lines(state: hunting.checks, now_ms: hunt_ms(hunting:)),
        case hunting.loot {
          Some(looting) ->
            loot_checks.lines(state: looting.checks, now_ms: hunt_ms(hunting:))
          None -> []
        },
      )
    RunningDrop(Drops(state:, killer:, ..)) -> [
      drop_checks.line(drop_checks.outcome(state:))
      <> case killer {
        Ok(_) -> ""
        Error(error) ->
          " The bot has no ability to kill with: "
          <> fight_plan.describe(error:)
      },
    ]
  }
}

/// The bag index the entry's 0x0111 messages give the ability to press: the
/// slot a press names (opcode.0x9a), found by the ability's Spell4Base id among
/// the abilities and the innate.
fn bag_index_of(burst burst: List(Frame), press press: Press) -> Int {
  let assert Ok(bag_index) =
    game_client.bag_index_of_ability(
      frames: burst,
      spell4_base_id: press.spell4_base_id,
    )
    as "the entry's ability bag holds the ability the bot was seated to press"
  bag_index
}

fn keep_sitting(sitting: Sitting) -> Sitting {
  let now_ms = runtime.now().monotonic_ms
  case stop_requested() || now_ms >= sitting.ends_ms {
    True -> sitting
    False -> {
      let elapsed_ms = now_ms - sitting.started_ms
      let #(due_ms, duty) =
        next_duty(schedule: sitting.schedule, done: sitting.done)
      let echo_wait_ms = case sitting.following {
        Some(following) ->
          option.map(follow.next_due_ms(following), fn(due_ms) {
            due_ms - elapsed_ms
          })
        None -> None
      }
      let wait_ms =
        int.min(due_ms - elapsed_ms, option.unwrap(echo_wait_ms, stop_check_ms))
      case wait_ms <= 0 {
        True ->
          case due_ms <= elapsed_ms {
            True -> keep_sitting(perform(sitting:, duty:))
            False -> keep_sitting(replay(sitting:, elapsed_ms:))
          }
        False ->
          case
            game_client.poll(
              game: sitting.game,
              have: sitting.have,
              wait_ms: int.min(wait_ms, stop_check_ms),
            )
          {
            Ok(#(frames, have)) ->
              keep_sitting(list.fold(frames, Sitting(..sitting, have:), read))
            Error(error) ->
              connection_closed(sitting:, reason: mug.describe_error(error))
          }
      }
    }
  }
}

/// The sitting after the server closed the connection for this reason: it is reported, and
/// the hunt's checks, which end unjudged, say it.
fn connection_closed(
  sitting sitting: Sitting,
  reason reason: String,
) -> Sitting {
  let sitting = note_and_report(sitting:, event: ServerEnded(reason:))
  Sitting(
    ..sitting,
    running: list.map(sitting.running, fn(check) {
      case check {
        RunningHunt(hunting) ->
          RunningHunt(
            Hunting(
              ..hunting,
              checks: hunt_checks.closed(
                state: hunting.checks,
                reason: "the server ended the connection: " <> reason,
              ),
              loot: option.map(hunting.loot, fn(looting) {
                Looting(
                  ..looting,
                  checks: loot_checks.closed(
                    state: looting.checks,
                    reason: "the server ended the connection: " <> reason,
                  ),
                )
              }),
            ),
          )
        other -> other
      }
    }),
  )
}

/// Sends the follow walk's next replay, which is due, as the bot's own 0x0637
/// with the bot's clock.
fn replay(sitting sitting: Sitting, elapsed_ms elapsed_ms: Int) -> Sitting {
  let assert Some(following) = sitting.following
    as "a replay is due only in a follow walk"
  let assert Ok(#(commands, following)) =
    follow.take_due(following:, elapsed_ms:)
    as "the replay that was due is waiting"
  send_replay(game: sitting.game, commands:, clock_ms: elapsed_ms)
  Sitting(..sitting, following: Some(following))
}

/// Sends a follow walk's replay as the bot's own 0x0637, stamped with the bot's clock.
pub fn send_replay(
  game game: Game,
  commands commands: List(MovementCommand),
  clock_ms clock_ms: Int,
) -> Nil {
  game_client.send_world(
    game:,
    message_id: 0x0637,
    body: game_client.moves_body(
      client_clock: clock_ms,
      commands: follow.stamped(commands:, clock_ms:),
    ),
  )
}

/// Does the duty, which is due.
fn perform(sitting sitting: Sitting, duty duty: Duty) -> Sitting {
  let sitting = Sitting(..sitting, done: after(done: sitting.done, duty:))
  case duty {
    Move(number:) -> {
      let #(x, y, z) = circle_position(start: sitting.seat.place, step: number)
      game_client.send_world(
        game: sitting.game,
        message_id: 0x0637,
        body: game_client.moves_body(
          client_clock: runtime.now().monotonic_ms - sitting.started_ms,
          commands: [game_client.position_command(x:, y:, z:)],
        ),
      )
      sitting
    }
    Chat(line:) -> {
      let channel_id = case line.channel {
        chat_channel.Zone -> sitting.zone_channel
        _ -> 0
      }
      let #(chatter, chat_message_id) =
        game_client.line_next(
          chatter: sitting.chatter,
          channel_type: chat_channel.id(line.channel),
          channel_id:,
          text: line.text,
        )
      note_and_report(
        sitting: Sitting(..sitting, chatter:),
        event: LineSent(
          channel: channel_name(line.channel),
          chat_message_id:,
          text: line.text,
        ),
      )
    }
    PressAt(..) -> {
      let assert Some(press) = sitting.schedule.press
        as "a press is due only when the schedule has one"
      press_at(sitting:, press:)
    }
    CheckStep(index:) -> check_step(sitting:, index:)
    Whisper(number:, to:) -> {
      let text = "bot whisper " <> int.to_string(number)
      let #(chatter, chat_message_id) =
        game_client.whisper_next(chatter: sitting.chatter, target: to, text:)
      note_and_report(
        sitting: Sitting(..sitting, chatter:),
        event: LineSent(channel: "whisper to " <> to, chat_message_id:, text:),
      )
    }
  }
}

/// Presses the ability at the named player's unit, or reports that the player is
/// not in sight.
fn press_at(sitting sitting: Sitting, press press: Press) -> Sitting {
  let assert Some(bag_index) = sitting.bag_index
    as "a bot that presses found its ability's bag index at its entry"
  case sitting.target_unit_id {
    Some(target_unit_id) ->
      send_press(
        sitting:,
        bag_index:,
        spell4_base_id: press.spell4_base_id,
        target_unit_id:,
        target_name: press.at,
      )
    None ->
      note_and_report(sitting:, event: PressSkipped(target_name: press.at))
  }
}

/// Takes what a message of the server tells.
pub fn read(sitting: Sitting, frame: Frame) -> Sitting {
  list.fold(events_of(frame), sitting, fn(sitting, event) {
    note_and_report(sitting:, event:)
  })
  |> told(frame:)
}

/// The sitting after the frames of the entry's burst, which it takes as `read` takes a
/// frame, but without booking the creatures they show.
pub fn read_burst(sitting: Sitting, burst: List(Frame)) -> Sitting {
  list.fold(burst, sitting, fn(sitting, frame) { told(sitting:, frame:) })
}

/// Takes the casts, heals, buffs, vitals and fight frames a message of the server tells.
/// A frame `read` takes finds the creature book holding the creatures it shows, as `read`
/// booked its events first; the entry's burst books nothing, as `read_burst` calls this
/// for each of its frames directly.
fn told(sitting sitting: Sitting, frame frame: Frame) -> Sitting {
  let at_ms = since_start_ms(sitting:)
  let fights =
    fights_told(frame:, fights: sitting.fights, creatures: sitting.creatures)
  let #(book, received) = effects.read(book: sitting.book, frame:)
  list.fold(received, Sitting(..sitting, book:, fights:), fn(sitting, effect) {
    cast_told(sitting:, effect:, at_ms:)
  })
  |> list.fold(received, _, fn(sitting, effect) {
    note_and_report(sitting:, event: EffectReceived(effect:))
  })
  |> list.index_fold(sitting.running, _, fn(sitting, _, index) {
    on_check(sitting:, index:, change: fn(sitting, check) {
      check_told(sitting:, check:, frame:)
    })
  })
}

/// What a message of the server tells a check, and the check after it.
fn check_told(
  sitting sitting: Sitting,
  check check: RunningCheck,
  frame frame: Frame,
) -> #(Sitting, RunningCheck) {
  case check {
    RunningTrainer(state) ->
      trainer_read(sitting:, state:, frame:)
      |> pair.map_second(RunningTrainer)
    RunningEquip(state) -> equip_read(sitting:, state:, frame:)
    RunningDrop(drops) -> #(
      sitting,
      RunningDrop(drop_read(sitting:, drops:, frame:)),
    )
    RunningProbe(state) -> probe_read(sitting:, state:, frame:)
    RunningHunt(hunting) -> hunt_read(sitting:, hunting:, frame:)
  }
}

/// The hunt after a message of the server.
///
/// - The checks read the bot's own cast starts and every refusal (0x07FC, 0x07FF), the
///   deaths (0x088C, or 0x0937 of health 0) of the hunted creature's units, another
///   player's weapons state (0x0938 of stat 15) and the players shown (0x0262).
/// - The rule reads the refusals, and the deaths and revivals of the hunted creature's
///   units and of the bot's own.
/// - It steps at once when the message changes its choice (the hunted creature shown, a
///   unit removed, a death), not at the duty's next tick, so the target is cleared and the
///   weapons are sheathed as the death is read.
fn hunt_read(
  sitting sitting: Sitting,
  hunting hunting: Hunting,
  frame frame: Frame,
) -> #(Sitting, RunningCheck) {
  let at_ms = hunt_ms(hunting:)
  let own = hunting.own_unit_id
  let casts = game_client.casts_in(frames: [frame])
  let deaths =
    list.append(
      game_client.deaths_in(frames: [frame]),
      list.filter_map(game_client.fight_in(frames: [frame]), fn(event) {
        case event {
          game_client.HealthIs(unit_id:, health: 0) -> Ok(#(unit_id, True))
          _ -> Error(Nil)
        }
      }),
    )
  let hunted_units =
    list.filter(deaths, fn(death) {
      Some(creature_book.creature_of(book: sitting.creatures, unit_id: death.0))
      == option.map(hunting.duty.creature_id, Ok)
    })
  let heard =
    list.flatten([
      list.filter_map(casts, fn(event) {
        case event {
          // A spell a press's spell triggers names its parent; only the press's own start
          // (parent 0) is a press the checks count: the Medic's one press starts six. The client
          // reads it so: HandleSpellStart copies the parent into the cast and ApplySpellGo takes
          // a non-zero parent for a triggered cast (client fact opcode.0x7ff.root_parent).
          game_client.CastStarted(
            caster_unit_id:,
            primary_target_unit_id:,
            parent_spell4_id: 0,
            ..,
          ) ->
            Ok(hunt_checks.CastStart(
              caster_unit_id:,
              target_unit_id: primary_target_unit_id,
            ))
          game_client.CastRefused(result:, ..) ->
            Ok(hunt_checks.CastRefused(result:))
          _ -> Error(Nil)
        }
      }),
      list.filter_map(hunted_units, fn(death) {
        case death {
          #(unit_id, True) -> Ok(hunt_checks.Died(unit_id:))
          #(_, False) -> Error(Nil)
        }
      }),
      list.map(
        game_client.sheathed_in(frames: [frame], own_unit_id: own),
        fn(read) { hunt_checks.WeaponsOf(unit_id: read.0, sheathed: read.1) },
      ),
      case frame.message_id {
        0x0262 ->
          case game_client.created_unit(body: frame.body) {
            Ok(game_client.PlayerCreated(unit:)) -> [
              hunt_checks.Shown(unit_id: unit.unit_id, name: unit.name),
            ]
            _ -> []
          }
        _ -> []
      },
    ])
  let checks =
    list.fold(heard, hunting.checks, fn(checks, heard) {
      hunt_checks.heard(state: checks, heard:, at_ms:)
    })
  let hunting =
    loot_read(hunting: Hunting(..hunting, checks:), frame:, deaths:, at_ms:)
  // The server's answer to a take or the vacuum is reported, so a run can wait for it.
  let sitting = case hunting.loot {
    None -> sitting
    Some(_) ->
      list.fold(
        game_client.loot_taken_in(frames: [frame]),
        sitting,
        fn(sitting, taken) {
          note_and_report(
            sitting:,
            event: LootTaken(
              owner_unit_id: taken.owner_unit_id,
              looter_unit_id: taken.looter_unit_id,
              loot_id: taken.item.loot_id,
              item_id: taken.item.item_id,
            ),
          )
        },
      )
  }
  case hunting.hunt {
    None -> #(sitting, RunningHunt(hunting))
    Some(running) -> {
      let told =
        list.flatten([
          list.filter_map(casts, fn(event) {
            case event {
              game_client.CastRefused(result:, ..) -> Ok(hunt.Refused(result:))
              _ -> Error(Nil)
            }
          }),
          list.filter_map(deaths, fn(death) {
            case death, death.0 == own {
              #(_, True), True -> Ok(hunt.OwnDied)
              #(_, False), True -> Error(Nil)
              #(unit_id, True), False ->
                case list.contains(hunted_units, death) {
                  True -> Ok(hunt.Died(unit_id:))
                  False -> Error(Nil)
                }
              #(unit_id, False), False ->
                case list.contains(hunted_units, death) {
                  True -> Ok(hunt.Revived(unit_id:))
                  False -> Error(Nil)
                }
            }
          }),
        ])
      let after =
        list.fold(told, running, fn(running, heard) {
          hunt.took(hunt: running, heard:)
        })
      // Each unit the hunt counts as killed is a corpse the loot has to look at, the one held
      // or one the press struck.
      let hunting =
        list.fold(
          list.drop(hunt.killed(hunt: after), hunt.kills(hunt: running)),
          Hunting(
            ..hunting,
            hunt: Some(after),
            checks: hunt_ended(
              before: Some(running),
              after:,
              checks: hunting.checks,
              at_ms:,
            ),
          ),
          fn(hunting, unit_id) {
            loot_heard(hunting:, heard: loot.Killed(unit_id:), at_ms:)
          },
        )
      case hunt_changes_the_choice(hunting:, frame:, deaths:) {
        True -> hunt_stepped(sitting:, hunting:)
        False -> #(sitting, RunningHunt(hunting))
      }
    }
  }
}

/// The loot after a message of the server: the notices, pickup units, removals, takes and
/// added items it holds, and the bot's own death.
fn loot_read(
  hunting hunting: Hunting,
  frame frame: Frame,
  deaths deaths: List(#(Int, Bool)),
  at_ms at_ms: Int,
) -> Hunting {
  let own = hunting.own_unit_id
  let frames = [frame]
  let heard =
    list.flatten([
      list.map(game_client.loot_notices_in(frames:), fn(notice) {
        loot.Notified(
          owner_unit_id: notice.owner_unit_id,
          parent_unit_id: notice.parent_unit_id,
          explosion: notice.explosion,
          items: list.map(notice.items, fn(item) {
            loot.Item(
              loot_id: item.loot_id,
              loot_type: item.loot_type,
              item_id: item.item_id,
              can_loot: item.can_loot,
              explosion: item.explosion,
            )
          }),
        )
      }),
      list.map(game_client.pickups_in(frames:), fn(pickup) {
        loot.PickupShown(
          loot_id: pickup.loot_id,
          item_id: pickup.item_id,
          place: pickup.place,
        )
      }),
      list.map(game_client.removals_in(frames:), fn(loot_id) {
        loot.PickupGone(loot_id:)
      }),
      list.map(game_client.loot_removals_in(frames:), fn(owner_unit_id) {
        loot.Removed(owner_unit_id:)
      }),
      list.map(game_client.loot_taken_in(frames:), fn(taken) {
        loot.Taken(
          owner_unit_id: taken.owner_unit_id,
          looter_unit_id: taken.looter_unit_id,
          loot_id: taken.item.loot_id,
          item_id: taken.item.item_id,
        )
      }),
      list.map(game_client.held_items_in(frames:), fn(held) {
        loot.ItemAdded(
          item_id: held.item.item_id,
          item_guid: held.item.item_guid,
          reason: held.reason,
        )
      }),
      list.map(game_client.count_changes_in(frames:), fn(change) {
        loot.ItemCounted(item_guid: change.item_guid, reason: change.reason)
      }),
      list.filter_map(deaths, fn(death) {
        case death {
          #(unit_id, True) if unit_id == own -> Ok(loot.OwnDied)
          _ -> Error(Nil)
        }
      }),
    ])
  list.fold(heard, hunting, fn(hunting, heard) {
    loot_heard(hunting:, heard:, at_ms:)
  })
}

/// Whether the message is one the hunt steps at once for: a death, a unit removed, the hunted
/// creature shown, or, for a looting hunt, a notice, a pickup unit or a take it reads, which
/// the loot waits for.
fn hunt_changes_the_choice(
  hunting hunting: Hunting,
  frame frame: Frame,
  deaths deaths: List(#(Int, Bool)),
) -> Bool {
  loot_told(hunting:, frame:)
  || case frame.message_id {
    0x0355 -> True
    0x0262 ->
      list.any(events_of(frame), fn(event) {
        case event {
          CreatureShown(creature_id:, ..) ->
            Some(creature_id) == hunting.duty.creature_id
          _ -> False
        }
      })
    _ -> deaths != []
  }
}

/// Whether a looting hunt reads in the message a notice, a pickup unit or a take.
fn loot_told(hunting hunting: Hunting, frame frame: Frame) -> Bool {
  let frames = [frame]
  option.is_some(hunting.loot)
  && {
    game_client.loot_notices_in(frames:) != []
    || game_client.pickups_in(frames:) != []
    || game_client.loot_taken_in(frames:) != []
  }
}

/// The drop check after a message of the server: the deaths, revivals and loot grants it reads
/// (`effects.read_drop`) are taken in the order they come.
fn drop_read(
  sitting sitting: Sitting,
  drops drops: Drops,
  frame frame: Frame,
) -> Drops {
  let state =
    effects.read_drop(frame:)
    |> list.filter(of_the_target(sitting:, drops:, effect: _))
    |> list.fold(drops.state, fn(state, effect) {
      drop_checks.took(state:, effect:)
    })
  Drops(..drops, state:)
}

/// Whether the effect belongs to the drop check: a grant does, and a death or revival does
/// when the unit is one the book holds as the target creature.
fn of_the_target(
  sitting sitting: Sitting,
  drops drops: Drops,
  effect effect: effects.DropEffect,
) -> Bool {
  case effect {
    effects.DropGranted(..) -> True
    effects.DropDied(unit_id:) | effects.DropRevived(unit_id:) ->
      creature_book.creature_of(book: sitting.creatures, unit_id:)
      == Ok(drops.duty.creature_id)
  }
}

/// The probes after a message of the server: the replies the rule reads (`effects.read_probe`)
/// are taken in the order they come, and the next probe goes at once when one was answered, not
/// at the next tick of the duty.
fn probe_read(
  sitting sitting: Sitting,
  state state: probe_checks.State,
  frame frame: Frame,
) -> #(Sitting, RunningCheck) {
  let read = effects.read_probe(frame:)
  use <- bool.guard(list.is_empty(read), #(sitting, RunningProbe(state)))
  let at_ms = since_start_ms(sitting:)
  let state =
    list.fold(read, state, fn(state, effect) {
      probe_checks.took(state:, effect:, at_ms:)
    })
  probe_stepped(sitting:, state:)
}

/// The equip check after a message of the server: the replies it reads (`effects.read_equip`)
/// are taken in the order they come, and the next move goes at once when the last settled, not
/// at the next tick of the duty, which is the retry once a window has ended.
fn equip_read(
  sitting sitting: Sitting,
  state state: equip_checks.State,
  frame frame: Frame,
) -> #(Sitting, RunningCheck) {
  let read =
    effects.read_equip(frame:, own_unit_id: equip_checks.own_unit_id(state:))
  use <- bool.guard(list.is_empty(read), #(sitting, RunningEquip(state)))
  let at_ms = since_start_ms(sitting:)
  let state =
    list.fold(read, state, fn(state, effect) {
      equip_checks.took(state:, effect:, at_ms:)
    })
  equip_stepped(sitting:, state:)
}

/// The trainer check after a message of the server: the bot's own level on a rise (0x0938; its level at entry is in its own 0x0262), the
/// tradeskills it holds (0x0856) and the first 0x0860 for the tradeskill its learn named,
/// which is reported once, not for each frame that repeats it.
fn trainer_read(
  sitting sitting: Sitting,
  state state: trainer_checks.State,
  frame frame: Frame,
) -> #(Sitting, trainer_checks.State) {
  case frame.message_id {
    0x0938 -> #(
      sitting,
      list.fold(game_client.fight_in(frames: [frame]), state, fn(state, event) {
        case event {
          game_client.LevelIs(unit_id:, level:) ->
            trainer_checks.took_level(state:, unit_id:, level:)
          _ -> state
        }
      }),
    )
    0x0856 ->
      case
        bot_frames.decoded(
          [frame],
          professions_list.message_id,
          professions_list.decode,
        )
      {
        [listed] -> #(
          sitting,
          trainer_checks.took_held(
            state:,
            held: list.map(listed.professions, fn(entry) {
              store.HeldTradeskill(
                tradeskill_id: entry.tradeskill_id,
                experience: entry.experience,
                active: int.bitwise_and(entry.active, 1) == 1,
              )
            }),
          ),
        )
        _ -> #(sitting, state)
      }
    0x0860 ->
      case
        bot_frames.decoded(
          [frame],
          tradeskill_update.message_id,
          tradeskill_update.decode,
        )
      {
        [update] -> trainer_answered(sitting:, state:, entry: update.entry)
        _ -> #(sitting, state)
      }
    _ -> #(sitting, state)
  }
}

/// The sitting after a 0x0860: the check keeps it when it is the reply to the learn, which is
/// reported once, not for each frame that repeats it.
fn trainer_answered(
  sitting sitting: Sitting,
  state state: trainer_checks.State,
  entry entry: ProfessionEntry,
) -> #(Sitting, trainer_checks.State) {
  let after =
    trainer_checks.took_update(state:, tradeskill_id: entry.tradeskill_id)
  case trainer_checks.replied(state:), trainer_checks.replied(state: after) {
    False, True -> #(
      note_and_report(
        sitting:,
        event: LearnAnswered(tradeskill_id: entry.tradeskill_id),
      ),
      after,
    )
    _, _ -> #(sitting, after)
  }
}

/// What a message of the server tells the fight checks, read in the order it came: the
/// faction and the tagger a creature is shown with (when the book holds the unit as that
/// creature, so a repeat under another Creature2 id adds none), the tag made for a unit
/// (0x093E) and the target or threat a unit is (0x0908 and 0x090A: the only fight frames
/// the rule reads).
fn fights_told(
  frame frame: Frame,
  fights fights: fight_checks.State,
  creatures creatures: creature_book.Book,
) -> fight_checks.State {
  let fights = case frame.message_id {
    0x0262 -> creatures_shown(fights:, frame:, creatures:)
    _ -> fights
  }
  let tags = case frame.message_id {
    0x093E -> game_client.tags_in(frames: [frame])
    _ -> []
  }
  let fights =
    list.fold(tags, fights, fn(fights, tag) {
      let #(unit_id, tagger_unit_id, _group_id) = tag
      fight_checks.took_tag(
        state: fights,
        unit_id:,
        tagger_unit_id:,
        how: fight_checks.Live,
        creatures:,
      )
    })
  let fight_events = case frame.message_id {
    0x0908 | 0x090A -> game_client.fight_in(frames: [frame])
    _ -> []
  }
  list.fold(fight_events, fights, fn(fights, event) {
    fight_checks.took_fight(state: fights, event:, creatures:)
  })
}

/// The fight checks after a 0x0262: a creature the book holds under the Creature2 id the
/// frame names is shown with the faction and the tagger its tail gives.
fn creatures_shown(
  fights fights: fight_checks.State,
  frame frame: Frame,
  creatures creatures: creature_book.Book,
) -> fight_checks.State {
  list.fold(
    game_client.creatures_created_in(frames: [frame]),
    fights,
    fn(fights, unit) {
      use <- bool.guard(
        creature_book.creature_of(book: creatures, unit_id: unit.unit_id)
          != Ok(unit.creature_id),
        fights,
      )
      fight_checks.took_creature(
        state: fights,
        creature_id: unit.creature_id,
        faction_id: unit.tail.faction_id,
      )
      |> fight_checks.took_tag(
        unit_id: unit.unit_id,
        tagger_unit_id: unit.tail.tagged_by_unit_id,
        how: fight_checks.OnArrival,
        creatures:,
      )
    },
  )
}

/// The sitting after a cast effect: the tracker takes it first, then each rule reads it
/// with the tracker as it is after it, `at_ms` after the sitting began.
fn cast_told(
  sitting sitting: Sitting,
  effect effect: Effect,
  at_ms at_ms: Int,
) -> Sitting {
  let creatures = sitting.creatures
  let tracker = cast_tracker.took(tracker: sitting.tracker, effect:, creatures:)
  Sitting(
    ..sitting,
    tracker:,
    fights: fight_checks.took_cast(
      state: sitting.fights,
      effect:,
      tracker:,
      creatures:,
      at_ms:,
    ),
    checks: cast_checks.took(state: sitting.checks, effect:, tracker:),
  )
}

/// The time since the hunt was seated on its duty's clock, in milliseconds.
fn hunt_ms(hunting hunting: Hunting) -> Int {
  hunting.duty.clock() - hunting.started_ms
}

/// The time since the sitting began on the bot's clock, in milliseconds.
fn since_start_ms(sitting sitting: Sitting) -> Int {
  runtime.now().monotonic_ms - sitting.started_ms
}

fn note_and_report(sitting sitting: Sitting, event event: Event) -> Sitting {
  let elapsed_ms = since_start_ms(sitting:)
  let #(creatures, event) =
    booked(creatures: sitting.creatures, event:, at_ms: elapsed_ms)
  let #(tally, shown) = note(tally: sitting.tally, event:)
  case shown {
    True -> sitting.report(event)
    False -> Nil
  }
  Sitting(
    ..sitting,
    creatures:,
    watch: walk_watched(sitting:, creatures:, event:),
    tally:,
    following: option.map(sitting.following, followed(_, event:, elapsed_ms:)),
    target_unit_id: pressed_at(sitting:, event:),
  )
}

/// The creature book after the event, and the event the bot goes on with: a
/// creature shown for a unit the book holds is a repeat that names the creature
/// the book keeps, a creature the book adds is sighted at `at_ms` (the bot's clock
/// when it read the event), and a unit removed leaves the book.
pub fn booked(
  creatures creatures: creature_book.Book,
  event event: Event,
  at_ms at_ms: Int,
) -> #(creature_book.Book, Event) {
  case of_unit(event) {
    ShownCreature(unit_id:, creature_id:) ->
      case creature_book.shown(book: creatures, unit_id:, creature_id:) {
        #(creatures, creature_book.Added) -> #(
          creature_book.sighted(book: creatures, creature_id:, at_ms:),
          event,
        )
        #(creatures, creature_book.Repeated(kept:)) -> #(
          creatures,
          CreatureRepeated(unit_id:, creature_id:, kept:),
        )
      }
    Removed(unit_id:) -> #(creature_book.gone(book: creatures, unit_id:), event)
    Shown(..) | Moved(..) | Other -> #(creatures, event)
  }
}

/// The walk watch after the event: a unit's 0x0638 commands are read against the creature
/// book as it stands after the event's own booking, and a unit removed drops its last walk.
fn walk_watched(
  sitting sitting: Sitting,
  creatures creatures: creature_book.Book,
  event event: Event,
) -> creature_watch.Watch {
  case of_unit(event) {
    Moved(unit_id:, commands:, ..) ->
      creature_watch.took_move(
        watch: sitting.watch,
        routes: sitting.routes,
        creatures:,
        unit_id:,
        commands:,
      )
    Removed(unit_id:) -> creature_watch.removed(watch: sitting.watch, unit_id:)
    Shown(..) | ShownCreature(..) | Other -> sitting.watch
  }
}

/// The unit the bot presses at after the event: the named player's unit when it
/// is shown (in any case, as names are unique in any case) and none when it is
/// removed.
fn pressed_at(sitting sitting: Sitting, event event: Event) -> Option(Int) {
  case sitting.schedule.press {
    None -> sitting.target_unit_id
    Some(press) ->
      case of_unit(event) {
        Shown(unit_id:, name:) ->
          case string.lowercase(name) == string.lowercase(press.at) {
            True -> Some(unit_id)
            False -> sitting.target_unit_id
          }
        Removed(unit_id:) ->
          case Some(unit_id) == sitting.target_unit_id {
            True -> None
            False -> sitting.target_unit_id
          }
        ShownCreature(..) | Moved(..) | Other -> sitting.target_unit_id
      }
  }
}

/// What the follow walk takes from an event: the named character's unit shown,
/// moving and removed.
fn followed(
  following following: Following,
  event event: Event,
  elapsed_ms elapsed_ms: Int,
) -> Following {
  case of_unit(event) {
    Shown(unit_id:, name:) -> follow.shown(following:, unit_id:, name:)
    Moved(unit_id:, server_time:, commands:) ->
      follow.moved(following:, unit_id:, server_time:, commands:, elapsed_ms:)
    Removed(unit_id:) -> follow.removed(following:, unit_id:)
    ShownCreature(..) | Other -> following
  }
}

/// Whether a stop was asked of this process, which the server's SIGTERM (after
/// `stop_on_sigterm`) and `request_stop` both do. The Erlang runtime has no
/// Gleam library for either, and OTP's own handler for SIGTERM ends the node
/// before the bot can leave.
@external(erlang, "sitting_bot_ffi", "stop_requested")
fn stop_requested() -> Bool

/// Asks the process to stop sitting: it leaves, and gives its tally.
@external(erlang, "sitting_bot_ffi", "request_stop")
pub fn request_stop(pid: Pid) -> Nil

/// Makes this node's SIGTERM ask the process for a stop, in place of OTP's
/// handler, which ends the node at once.
@external(erlang, "sitting_bot_ffi", "stop_on_sigterm")
pub fn stop_on_sigterm(pid: Pid) -> Nil

/// The operating system's process id of this node, the one SIGTERM must be sent
/// to: `gleam run` starts the node as a child of its own process, and a signal
/// sent to `gleam run` does not reach the node.
@external(erlang, "sitting_bot_ffi", "os_pid")
fn os_pid() -> String

// ---- the tool ----

/// Why the tool did not run to its end.
pub type Failure {
  BadArguments(usage: Usage)
  NotSeated(failure: SeatFailure)
  /// The tables or the language file the ability is found in could not be read.
  TablesNotLoaded(failure: ability.LoadFailure)
  /// No character is named as the player to press at.
  NoSuchTarget(name: String)
  NoOneAbility(refusal: ability.Refusal)
  /// The bot's character could not be made a holder of the ability.
  NotEquipped(failure: dev_database.Failure)
  /// The client's tables do not allow the faction or the level.
  ChangeRefused(refusal: seat_rule.Refusal)
  /// The bot's faction or level could not be written.
  NotWritten(failure: dev_database.Failure)
  /// The client's tables lack the Creature2 row of a trainer the check clicks.
  NoTrainerRow(creature_id: Int)
  /// The saved sweep `--equip-answers` names could not be read, or was made for another
  /// character.
  SweepRefused(file: String, refusal: probe_picks.Refusal)
  /// The probe items could not be put in the bot's bag, or its profile could not be read.
  ProbesNotSeated(failure: dev_database.Failure)
}

/// The client's own ports, on this machine: the play server listens on them
/// whatever address it hands the client.
pub fn local_ports() -> Ports {
  Ports(sts_port: 6600, auth_port: 23_115, game_port: 24_000)
}

pub fn main() -> Nil {
  dev_database.finish(result: run(), describe: describe_failure)
}

fn run() -> Result(String, Failure) {
  use options <- result.try(
    parse_arguments(argv.load().arguments) |> result.map_error(BadArguments),
  )
  use pool <- result.try(
    dev_database.connect()
    |> result.map_error(fn(failure) { NotSeated(Database(failure:)) }),
  )
  use sweep <- result.try(sweep_of(options:))
  use equipment <- result.try(equipment_of(pool:, options:))
  use #(seat, press, loaded, probing) <- result.try(
    case options.stage, options.where {
      SitPrepared, _ ->
        prepared_seat(pool:, character_name: options.bot_name)
        |> result.map(fn(seat) { #(seat, press_of(equipment:), None, None) })
        |> result.map_error(NotSeated)
      PrepareAndSit, Beside(name:) | PrepareOnly, Beside(name:) -> {
        let needs_tables =
          option.is_some(options.faction)
          || option.is_some(options.level)
          || options.trainer
          || option.is_some(options.drop)
          || option.is_some(options.hunt)
          || option.is_some(options.equip_answers)
        use #(loaded, probing) <- result.try(case needs_tables {
          False -> Ok(#(None, None))
          True -> {
            use tables <- result.try(
              ability.load_tables() |> result.map_error(TablesNotLoaded),
            )
            use Nil <- result.map(check_changes(tables:, options:))
            #(Some(tables), probing_of(sweep:, tables:))
          }
        })
        prepare(pool:, near: name, character_name: options.bot_name, equipment:)
        |> result.map(fn(prepared) {
          #(prepared.seat, prepared.press, loaded, probing)
        })
      }
      PrepareAndSit, At(place:) | PrepareOnly, At(place:) -> {
        use tables <- result.try(
          ability.load_tables() |> result.map_error(TablesNotLoaded),
        )
        use Nil <- result.try(check_changes(tables:, options:))
        seat_at(pool:, place:, tables:, character_name: options.bot_name)
        |> result.map(fn(seat) {
          #(
            seat,
            press_of(equipment:),
            Some(tables),
            probing_of(sweep:, tables:),
          )
        })
        |> result.map_error(NotSeated)
      }
    },
  )
  use Nil <- result.try(
    change_faction_and_level(
      pool:,
      seat:,
      faction_id: options.faction,
      level: options.level,
    )
    |> result.map_error(NotWritten),
  )
  list.each(
    option.values([
      option.map(options.faction, fn(faction_id) {
        "faction " <> int.to_string(faction_id)
      }),
      option.map(options.level, fn(level) { "level " <> int.to_string(level) }),
    ]),
    fn(given) { print("gave " <> options.bot_name <> " " <> given) },
  )
  use probe <- result.try(probe_duty(pool:, seat:, probing:))
  let verb = case options.stage {
    SitPrepared -> "sitting the prepared "
    PrepareOnly -> "prepared "
    PrepareAndSit -> "seated "
  }
  print(
    verb
    <> options.bot_name
    <> " in world "
    <> int.to_string(seat.place.world_id)
    <> " zone "
    <> int.to_string(seat.place.world_zone_id)
    <> " at "
    <> float.to_string(seat.place.x)
    <> " "
    <> float.to_string(seat.place.y)
    <> " "
    <> float.to_string(seat.place.z)
    <> case options.where {
      Beside(name:) -> ", near " <> name
      At(..) -> ""
    },
  )
  case options.stage {
    PrepareOnly ->
      Ok(
        "prepared: list "
        <> seat.account.login_name
        <> " in GENESIS_RECORD_ACCOUNTS, start the sitting, then run the bot with --prepared",
      )
    PrepareAndSit | SitPrepared ->
      sit_run(options:, seat:, press:, equipment:, loaded:, probe:)
  }
}

/// The saved sweep `--equip-answers` names, read before anything is changed: a file that cannot
/// be read or decoded refuses the run, so no probe goes against answers nobody can name.
fn sweep_of(
  options options: Options,
) -> Result(Option(#(String, probe_picks.Sweep)), Failure) {
  case options.equip_answers {
    None -> Ok(None)
    Some(file) -> {
      use text <- result.try(
        simplifile.read(file)
        |> result.map_error(fn(error) {
          SweepRefused(
            file:,
            refusal: probe_picks.Unreadable(why: simplifile.describe_error(
              error,
            )),
          )
        }),
      )
      probe_picks.read_sweep(text:)
      |> result.map(fn(sweep) { Some(#(file, sweep)) })
      |> result.map_error(fn(refusal) { SweepRefused(file:, refusal:) })
    }
  }
}

/// What a run with `--equip-answers` holds once the tables are loaded: the saved sweep, the
/// file it came from and the tables its picks are judged on.
type Probing {
  Probing(file: String, sweep: probe_picks.Sweep, tables: table_store.Tables)
}

fn probing_of(
  sweep sweep: Option(#(String, probe_picks.Sweep)),
  tables tables: table_store.Tables,
) -> Option(Probing) {
  option.map(sweep, fn(saved) {
    Probing(file: saved.0, sweep: saved.1, tables:)
  })
}

/// The probe duty `--equip-answers` asks for. The bot's profile, read after its faction and
/// level are written, must be the one the sweep was saved for; then the picked items are put
/// in its bag, in the order the picks go.
fn probe_duty(
  pool pool: pog.Connection,
  seat seat: Seat,
  probing probing: Option(Probing),
) -> Result(Option(ProbeDuty), Failure) {
  case probing {
    None -> Ok(None)
    Some(Probing(file:, sweep:, tables:)) -> {
      use bot <- result.try(
        bot_profile(pool:, seat:) |> result.map_error(ProbesNotSeated),
      )
      use Nil <- result.try(
        probe_picks.check_profile(sweep:, bot:)
        |> result.map_error(fn(refusal) { SweepRefused(file:, refusal:) }),
      )
      let picks = probe_picks.picks(tables:, sweep:)
      use Nil <- result.map(
        seat_probes(
          pool:,
          seat:,
          tables:,
          profile: bot,
          item2_ids: list.filter_map(picks, fn(pick) {
            result.map(pick, fn(picked) { picked.item2_id })
          }),
        )
        |> result.map_error(ProbesNotSeated),
      )
      Some(ProbeDuty(picks:, every_ms: step_every_ms))
    }
  }
}

/// Checks the faction and the level the run gives against the client's tables, before
/// anything is written.
fn check_changes(
  tables tables: table_store.Tables,
  options options: Options,
) -> Result(Nil, Failure) {
  use Nil <- result.try(case options.faction {
    Some(faction_id) ->
      seat_rule.check_faction(tables:, faction_id:)
      |> result.map_error(ChangeRefused)
    None -> Ok(Nil)
  })
  use Nil <- result.try(case options.level {
    Some(level) ->
      seat_rule.check_level(tables:, level:) |> result.map_error(ChangeRefused)
    None -> Ok(Nil)
  })
  case options.hunt {
    Some(creature_id) ->
      seat_rule.check_creature(tables:, creature_id:)
      |> result.map_error(ChangeRefused)
    None -> Ok(Nil)
  }
}

/// The sitting itself, once the bot's character is seated: logs in, walks and
/// talks until the minutes are up or a SIGTERM comes, and gives the tally.
fn sit_run(
  options options: Options,
  seat seat: Seat,
  press press: Option(Press),
  equipment equipment: Equipment,
  loaded loaded: Option(table_store.Tables),
  probe probe: Option(ProbeDuty),
) -> Result(String, Failure) {
  use names <- result.try(names_of(equipment:, loaded:))
  use trainer <- result.try(trainer_duty(options:, loaded:))
  let drop = drop_duty(options:, loaded:)
  use routes <- result.try(
    creature_watch.routes_read(folder: table_folder.path())
    |> result.map_error(fn(error) {
      TablesNotLoaded(failure: ability.TablesUnreadable(error:))
    }),
  )
  stop_on_sigterm(process.self())
  print("stop with: kill " <> os_pid())
  let tally =
    sit(
      ports: options.ports,
      seat:,
      where: options.where,
      schedule: Schedule(
        ..client_schedule(walk: options.walk, where: options.where),
        press:,
        checks: option.values([
          option.map(trainer, TrainerCheck),
          case options.equip {
            True -> Some(EquipCheck(every_ms: step_every_ms))
            False -> None
          },
          option.map(drop, DropCheck),
          option.map(hunt_duty(options:), HuntCheck),
          option.map(probe, ProbeCheck),
        ]),
      ),
      names:,
      routes:,
      for_ms: options.minutes * 60_000,
      report: fn(event) { print(describe(event)) },
    )
  Ok(summary(tally))
}

/// How often the bot looks for its next trainer step or equip move, in milliseconds: this
/// tooling's own pace, one look a second.
const step_every_ms = 1000

/// The trainer duty `--trainer` asks for, from the tables the run loaded (it loads them for
/// `--trainer`), or the first trainer the tables lack.
fn trainer_duty(
  options options: Options,
  loaded loaded: Option(table_store.Tables),
) -> Result(Option(TrainerDuty), Failure) {
  case options.trainer, loaded {
    False, _ -> Ok(None)
    True, Some(tables) ->
      trainer_checks.rows_of(tables:)
      |> result.map(fn(rows) {
        Some(TrainerDuty(rows:, every_ms: step_every_ms))
      })
      |> result.map_error(fn(creature_id) { NoTrainerRow(creature_id:) })
    True, None -> panic as "a run with --trainer loads the tables"
  }
}

/// The drop duty `--drop` asks for, from the tables the run loaded (it loads them for `--drop`;
/// a missing Quest2 row of a quest-start item fails that load): the Quest2
/// `questPlayerFactionEnum` of each Item2 that starts a quest, and the rows the killer is
/// chosen from. The aggro ring only sets how far the bot stands, which the bot does
/// not use, so the tables' own is not read.
fn drop_duty(
  options options: Options,
  loaded loaded: Option(table_store.Tables),
) -> Option(DropDuty) {
  case options.drop, loaded {
    None, _ -> None
    Some(creature_id), Some(tables) ->
      Some(DropDuty(
        creature_id:,
        quest_items: quest_start_item.quests(tables:)
          |> dict.map_values(fn(_, quest) { quest.quest_player_faction_enum }),
        rows: row_data.rows_over(tables:, aggro_range_metres: 0.0),
        every_ms: step_every_ms,
      ))
    Some(_), None -> panic as "a run with --drop loads the tables"
  }
}

/// The hunt duty `--hunt` and `--weapons-of` ask for: none when the run has neither, one tick
/// each 250 ms, so a press due at the second is sent within a quarter of it.
fn hunt_duty(options options: Options) -> Option(HuntDuty) {
  case options.hunt, options.weapons_of {
    None, None -> None
    creature_id, weapons_of ->
      Some(
        HuntDuty(
          creature_id:,
          weapons_of:,
          loot: options.loot,
          every_ms: hunt_every_ms,
          clock: fn() { runtime.now().monotonic_ms },
        ),
      )
  }
}

/// How often the hunt looks for its next send, in milliseconds: this tooling's own pace, which
/// the one-second press follows within a quarter of a second.
const hunt_every_ms = 250

/// What a press needs the bot to hold: the tables, the ability and the faction
/// of the player pressed at.
pub type Equipment {
  NoEquipment
  Equipment(
    known: ability.Known,
    choice: ability.Choice,
    faction_id: Int,
    options: PressOptions,
  )
}

/// What names a spell: the tables a press or the run's faction or place already loaded,
/// else the two tables of spells the client's files hold.
fn names_of(
  equipment equipment: Equipment,
  loaded loaded: Option(table_store.Tables),
) -> Result(ability.SpellNames, Failure) {
  case equipment, loaded {
    Equipment(known:, ..), _ -> Ok(ability.spell_names_of(known:))
    NoEquipment, Some(tables) ->
      ability.spell_names_in(tables:) |> result.map_error(TablesNotLoaded)
    NoEquipment, None ->
      ability.load_spell_names() |> result.map_error(TablesNotLoaded)
  }
}

/// Finds the ability to press at the faction of the player pressed at, before
/// anything is changed, so a refusal leaves the bot as it was.
fn equipment_of(
  pool pool: pog.Connection,
  options options: Options,
) -> Result(Equipment, Failure) {
  case options.press {
    None -> Ok(NoEquipment)
    Some(press) -> {
      use known <- result.try(
        ability.load() |> result.map_error(TablesNotLoaded),
      )
      use faction <- result.try(
        ability.faction_of(pool:, name: press.at)
        |> result.map_error(fn(failure) { NotSeated(Database(failure:)) }),
      )
      use faction_id <- result.try(result.replace_error(
        faction,
        NoSuchTarget(name: press.at),
      ))
      use choice <- result.map(
        ability.resolve(known:, wanted: press.ability, faction_id:)
        |> result.map_error(NoOneAbility),
      )
      Equipment(known:, choice:, faction_id:, options: press)
    }
  }
}

/// Makes the seated bot a holder of the ability, when one is to be pressed, and
/// gives the press the bot makes.
fn equip(
  pool pool: pog.Connection,
  seat seat: Seat,
  equipment equipment: Equipment,
) -> Result(Option(Press), Failure) {
  case equipment {
    NoEquipment -> Ok(None)
    Equipment(known:, choice:, faction_id:, options:) -> {
      use Nil <- result.try(
        ability.equip(
          pool:,
          known:,
          character_id: seat.character_id,
          login_name: seat.account.login_name,
          choice:,
          faction_id:,
        )
        |> result.map_error(NotEquipped),
      )
      print(
        "equipped as class "
        <> int.to_string(choice.class_id)
        <> " level "
        <> int.to_string(choice.level)
        <> " faction "
        <> int.to_string(faction_id)
        <> " to press "
        <> choice.name
        <> " (Spell4Base "
        <> int.to_string(choice.spell4_base_id)
        <> ") at "
        <> options.at
        <> " every "
        <> int.to_string(options.every_s)
        <> " s",
      )
      Ok(press_of(equipment:))
    }
  }
}

/// The press the bot makes, when the equipment holds one.
fn press_of(equipment equipment: Equipment) -> Option(Press) {
  case equipment {
    NoEquipment -> None
    Equipment(choice:, options:, ..) ->
      Some(Press(
        spell4_base_id: choice.spell4_base_id,
        at: options.at,
        every_ms: options.every_s * 1000,
      ))
  }
}

/// The bot's character as `prepare` leaves it, and the press it makes.
pub type Prepared {
  Prepared(seat: Seat, press: Option(Press))
}

/// Makes the bot's character ready for a sitting without connecting to
/// anything: creates it, seats it at the place of the character `near` and
/// equips it for the press, so a sitting can save its rows before the bot logs
/// in. The refusals are those of `seat` and of the equip, and each leaves what
/// it refused unchanged.
pub fn prepare(
  pool pool: pog.Connection,
  near near: String,
  character_name character_name: String,
  equipment equipment: Equipment,
) -> Result(Prepared, Failure) {
  use seat <- result.try(
    seat_as(pool:, near:, character_name:) |> result.map_error(NotSeated),
  )
  use press <- result.map(equip(pool:, seat:, equipment:))
  Prepared(seat:, press:)
}

/// The seat of the bot whose character has this name, which `prepare` made,
/// read as it stands: its character and the place that character is saved at.
/// No row is written, so a bot that nothing prepared is refused and not made.
pub fn prepared_seat(
  pool pool: pog.Connection,
  character_name character_name: String,
) -> Result(Seat, SeatFailure) {
  let bot = account_of(character_name:)
  use place <- result.try(place_of(pool:, name: character_name))
  use rows <- result.try(
    sql.account_character(pool, bot.login_name, character_name)
    |> result.map_error(database),
  )
  case rows.rows {
    [row, ..] -> Ok(Seat(character_id: row.character_id, account: bot, place:))
    [] -> Error(NoSuchCharacter(name: character_name))
  }
}

/// Prints a line with the local time.
fn print(line: String) -> Nil {
  let #(_date, time) =
    timestamp.to_calendar(timestamp.system_time(), calendar.local_offset())
  let two = fn(number) { string.pad_start(int.to_string(number), 2, "0") }
  io.println(
    two(time.hours)
    <> ":"
    <> two(time.minutes)
    <> ":"
    <> two(time.seconds)
    <> " "
    <> line,
  )
}

fn describe_failure(failure: Failure) -> String {
  case failure {
    BadArguments(usage:) -> describe_usage(usage)
    NotSeated(failure:) -> describe_seat_failure(failure)
    TablesNotLoaded(failure:) -> ability.describe_load_failure(failure)
    NoSuchTarget(name:) ->
      "no character is named "
      <> name
      <> ": the bot presses at a character that exists"
    NoOneAbility(refusal:) -> ability.describe_refusal(refusal)
    NotEquipped(failure:) ->
      dev_database.describe(failure:, change: "equip the sitting bot")
    ChangeRefused(refusal:) -> seat_rule.describe(refusal:)
    NotWritten(failure:) ->
      dev_database.describe(
        failure:,
        change: "give the sitting bot its faction and level",
      )
    NoTrainerRow(creature_id:) ->
      "the client's tables hold no Creature2 row "
      <> int.to_string(creature_id)
      <> ", a trainer the check clicks"
    SweepRefused(file:, refusal:) ->
      "the sweep " <> file <> ": " <> probe_picks.describe(refusal:)
    ProbesNotSeated(failure:) ->
      dev_database.describe(
        failure:,
        change: "put the probe items in the sitting bot's bag",
      )
  }
}
