//// Other players and creatures on the game connection
//// (genesis_prime/connection/connection): what the map sends about who sees the
//// player, and what a viewer writes of news of the units its client shows.
////
//// - **Other players' units.** The map decides who sees whom
////   (genesis_prime/map/map) and tells the connection of each player in
////   it, as the message `SentByMap`, who sees its player (`SeenBy(by, unit_id,
////   generation)` when a player comes to see it, `UnseenBy(by, generation)` when one
////   stops), and `Gone(unit)` when a player's connection has ended. The connection
////   keeps the connections that see its player as its viewers, each with its player's
////   address and the generation of that sight, in the player's `unit/state.State`, and sends its
////   moves to them itself, as `SentByMove`; everything else about its unit reaches a
////   viewer from the map (`PlayerUnseen`, and the relays of its snapshot and its news):
////
////   ```
////   owner's connection (player in the world)           map                      viewer's connection             client
////   SeenBy(v, unit, g) ─▶ PlayerSnapshot(by: owner, viewer: v, g, [Appeared(0x262 at its place, g)]) ─▶ Relayed(News) ─▶ writes 0x262 if not shown ─▶ the unit is created
////   0x637 accepted             ─▶ Tell(map, Moved(place)); Tell(each viewer, Move(0x638 chunk, its g)) ─▶ writes 0x638 if the sight is g ─▶ the unit moves
////   UnseenBy(v, g)             ─▶ the copy drops v: no more moves for it
////   the pair leaves sight, its camp (0xC0), its connection's end ─▶ PlayerUnseen(unit, g) ─▶ writes 0x355 if shown ─▶ the unit is removed
////   its connection ends        ─▶ the map sends every player Gone(unit)  ─▶ writes 0x355 if shown, and the unit is gone
////   ```
////
////   The shell takes a send between steps, after an ask's outcome and the step it
////   starts, and entering the world writes its whole burst in the one step that
////   takes the map's `Joined`, so no send reaches the connection between the
////   answer and the end of the burst: no status holds sends during entry, and a
////   0x262 of another unit never lands while the client waits on 0x636 (0x1403d9760).
////   A send that arrives while any ask is out, a save among them, waits for its
////   outcome. With no player in the world (after the camp's leave, say) a send is
////   dropped and nothing is written for other units; a player that enters again
////   starts with no viewers and no units shown, and the map's new join sends it a
////   `SeenBy` for each player in sight, whose owners then send it their 0x262s.
//// - **What a viewer writes** is what its client can take, kept by the player's
////   `unit/state.State` for the current run of the map: `shown`, the units it has written
////   a 0x262 of and not a 0x355, and `gone`, the units the map reported `Gone`. A
////   0x262 is written for a unit not shown and not gone, and it is then shown (the
////   client keeps one unit per id until its 0x355, and a unit id 0 would be the
////   controlled unit, 0x1403d9760); a 0x638 and a 0x355 are written for a shown
////   unit only, a 0x355 ends it; `Gone` writes a 0x355 for a shown unit and marks
////   the unit gone, so a 0x262 from the owner that ended, which lands after it,
////   shows no ghost.
//// - **A boss's field unit** (genesis_prime/shared/creature/field_unit) is news of the boss:
////   `FieldStood` writes its 0x262 while the boss is shown and `FieldGone` its 0x355, and the
////   viewer keeps which it holds of which boss (`State.field_units`). It is no unit of the
////   picture, so no area and no request reads it.
//// - **One removal.** A unit leaves the viewer's client at one function, `unit_removed`,
////   whether the map's `PlayerUnseen`, the creature's `Removed` news, the map's `Gone` or the map's `ObjectsUnseen`
////   ends it, so a unit's casts are finished before its 0x355 the same way for each
////   (`cast.target_node_end`).
//// - **Sight is symmetric.** A pair leaves sight in both directions in one step
////   (`map.goes_out_of_sight`), so the caster's connection drops the viewer from its copy on the map's
////   `UnseenBy`, and the viewer ends each cast of the unit before its 0x355 on the map's
////   `PlayerUnseen`: the viewer's client reads a cast's 0x7fe before the unit's 0x355 only
////   for a unit it still shows (`cast.target_node_end`).
//// - **Chat lines.** A Say, Yell or Emote line another player says is told to the map, which
////   relays it as `SentByLine` to the viewer's unit, and is taken by the chat
////   feature (genesis_prime/character/chat/chat) only in the unit's own turn: a line queued across a
////   re-entry of the same run finds no unit at the earlier address and is dropped, and one that arrives while an ask
////   is out waits for its answer.
//// - **Addresses.** Every message another process sends to the player's unit in the
////   world (the map's notices, a peer's or a creature's news, a creature's threat,
////   release and strike) comes in one envelope, `StaySent`, and is taken at one
////   entry point (`unit_sent`): the unit registry delivers it only to the unit of the address
////   it was sent to (genesis_prime/platform/address/unit_address), so one sent to an earlier unit,
////   before a camp or the Holocrypt, finds no process and is dropped. The map issues the address in `Joined`, and each viewer's
////   address, as the map's `SeenBy` gave it, is where the player sends it each move.
//// - **Static objects** are the map's own units (genesis_prime/shared/creature/static_object):
////   the map tells the connection the objects its player comes to see,
////   `ObjectsSeen` with each one's 0x262, and the ones it stops seeing,
////   `ObjectsUnseen` with their ids. The viewer writes a 0x262 for each object
////   not shown and not gone, shown then as `ShownObject`, and a 0x355 for each
////   shown one, by the rules below. One sender, the map, speaks of these units.
////   A platform that rides a path (`creature_route_book.platform`) is told the path by a 0x638 after its 0x262
////   and again at the first terrain-ready report (`frames.platform_frame`), and is kept in `State.platforms`
////   until it is removed. Only such a unit's model carries the player on it (`opcode.0x637.kind_1`).
//// - **A creature's unit** reaches a viewer the same way, as news from the
////   creature's own process (`CreatureAppeared`, then `Removed`), and is shown,
////   removed and marked gone by the same rules: the viewer neither knows nor asks
////   whose process owns a unit (genesis_prime/unit/creature/creature).
//// - **Order.** For one viewer, an owner's 0x262, 0x638s and 0x355 are that
////   owner's messages only, which the BEAM delivers in the order sent (it orders
////   the signals of one sender to one receiver); the map's `SeenBy` and
////   `UnseenBy` to one owner are the map's only, so the owner's viewers change in
////   order. The one case two senders speak of a unit, `Gone` after the owner has
////   ended, is the viewer's `gone`.
//// - **A player's stealth** is the cast rule's (genesis_prime/unit/cast/cast): the owner's
////   connection writes 0x8f5 to its own client and tells each viewer `Stealth`, which
////   the viewer writes as 0x8f5 and then 0x247 of type 24 for a unit it shows. The
////   owner's own client logs its own change from the 0x8f5, so it is sent no type 24
////   (`opcode.0x8f5`, `opcode.0x247.type24`). A viewer that first sees a stealthed
////   player gets its 0x262 with create flag 16 (`opcode.0x262.unit_fields`), and a
////   `Stealth` news follows that 0x262 from the same sender, in order:
////
////   ```
////   owner's connection (cast rule)                 viewer's connection              viewer's client
////   a go, a blow or the death moves the stealth
////     StealthChanged(s) ─▶ 0x8f5 {owner, s}  ─────────────────────────────────────▶ the owner's client
////                       ─▶ Tell(each viewer, Stealth(s)) ─▶ shown? 0x8f5 {owner, s}, 0x247 type 24 {owner, exiting = !s}
////                       ─▶ Tell(the owner's map, StealthChanged(owner, s))  (genesis_prime/unit/spell/casting)
////   SeenBy(v) while stealthed ─▶ Tell(v, Appeared(0x262, flag 16)) ─▶ writes 0x262 if not shown
////   ```
////
////   - A viewer whose connection is gone, or that no longer sees the owner, is not told
////     (`news_to`), and a tell to a connection that has ended is dropped.
////   - The owner dying or leaving: a death ends the stealth first (`StealthChanged`
////     after the casts' 0x7fe, before 0x247 type 22); a camp or the Holocrypt sends the
////     viewers `Removed` and nothing about stealth, and the next stay starts unstealthed.
////   - A `Stealth` news for a unit the viewer does not show, or no longer shows, is
////     dropped and writes nothing.
//// - **A player's look** is the cast rule's too (genesis_prime/shared/item/look): the owner's
////   connection writes 0x933 to its own client and tells each viewer `LookChanged`, which
////   the viewer writes as 0x933 for a unit it shows and drops otherwise. A viewer that
////   first sees the owner mid-disguise gets its 0x262 with the disguised slots' visuals
////   already in its list (`frames.appearance_at`), so it needs no 0x933; one that comes
////   after the end gets the base visuals:
////
////   ```
////   owner's connection                                viewer's connection              viewer's client
////   a disguise starts or ends
////     0x933 {owner, visuals} ─────────────────────────────────────────────────────────▶ the owner's client
////     Tell(each viewer, LookChanged(visuals)) ─▶ shown? 0x933 {owner, visuals} ────────▶ the unit changes
////   SeenBy(v) mid-disguise ─▶ Tell(v, Appeared(0x262 with the overlay)) ─▶ writes 0x262 if not shown
////   ```
////
////   - A `LookChanged` for a unit the viewer does not show, or no longer shows, is dropped
////     and writes nothing; a viewer that shows the owner again gets a new `Appeared`
////     with the overlay.
////   - A look bought at a stylist can change the unit's bones: the owner's connection writes
////     0x931 to its own client and tells each viewer `BonesChanged`, which the viewer writes
////     for a unit it shows; a viewer that shows the owner later reads them from its 0x262.
////   - The owner dying ends its disguise in the death's step (the 0x933 restore); a camp
////     or the Holocrypt sends the viewers `Removed` and no 0x933.
//// - **A rider** is told by its moves and its 0x262, not by the map: each says the ride its
////   player is on, and the viewer writes a change of it before the move
////   (genesis_prime/unit/ride/ride_step). While the viewer shows a mount the move's 0x638
////   names the mount, else the player.
//// - **A player's title** (0x189) goes the same way: the owner's connection writes it to its
////   own client and tells each viewer `TitleChanged`, which the viewer writes for a unit it
////   shows and drops otherwise; a viewer that shows the owner later reads the title from the
////   unit's record (`frames.appearance_at`).
//// - **Casts a viewer's client holds** (genesis_prime/unit/spell/client_casts): a player's 0x262
////   lists its own casts and the casts other players' casts hold on it, whether or not the
////   viewer shows their caster (`cast.unknown_caster`); a cast whose caster told the viewer
////   its start ends by the caster's frames, and any other by the unit that listed it:
////
////   ```
////   ally T's create lists cast X of caster C ─▶ viewer: C told it X? no: X is borrowed from T
////   T's go-time tell HeldCastStarted(0x7ff, 0x7f4) ─▶ T shown, X held in no state and its caster not
////                                                     the viewer's own unit? write both, borrow X from T
////   U's go-time tell of X, borrowed from T ─▶ write its go, borrow X from U as well
////   T's last source of X ends ─▶ Tell(each viewer, HeldCastEnded(X)) ─▶ borrowed? 0x811 {X, [T]},
////                                  and 0x7fe after the last holder's when the client keeps X
////   ```
////
////   - A borrowed cast gets none of its caster's later frames, so the caster's removal does not
////     end it before T's tell does; T's removal drops it with the client's nodes on T.
////   - T's start is written when the viewer shows T and holds the cast in no state (written by
////     its caster, borrowed, held with no caster, or ended by its caster's finish): the client
////     restarts a cast id that is live (`opcode.0x7ff`), so one sender wins and the other's
////     start is dropped. A viewer that does not show the caster makes the cast too
////     (`cast.unknown_caster`).
////   - The viewer's own ledger decides which frames of a cast it writes, from the news the
////     map relays of the caster. A caster's go,
////     tick, finish and 0x811 are written for a cast held as written; a caster's 0x87f is
////     written for a cast held as written and its 0x880 for an instance the viewer's picture
////     holds, so a viewer that came after the 0x87f is written no 0x880 of it. A creature's
////     0x87f and 0x880 are not a cast's of the viewer's and are written for any shown unit.
////   - A cast its caster's finish ended stays in the ledger as an ended hold until its
////     caster's unit is forgotten, so an ally's start of that cast that arrives after the
////     finish is dropped. A start whose caster is the viewer's own unit is dropped: the
////     viewer's own cast rule finished that cast and its client holds it itself.
//// - **A player's move at its viewer** is stamped with the generation of the sight the
////   mover's copy holds for that viewer, and taken by the rule of
////   genesis_prime/shared/unit/move_stamp: applied for the sight the viewer holds, dropped for an
////   older one or one that ended, held (at most 16 chunks of a unit, a guess) for a
////   newer one or a unit it holds nothing of until that sight's 0x262 comes, which
////   releases the held moves in order. A hold that overflows is warned of once; the
////   holds and the memory of ended sights end with the stay. The viewer's failure rows:
////
////   | Point | What happens |
////   |---|---|
////   | a move of a generation older than the one held, or at most the last that ended | dropped |
////   | a move newer than the one held, or for a unit not held | held until the notice of its generation |
////   | the 0x262 of a generation, with held moves | 0x262, then the held moves of it in order; older dropped; newer kept |
////   | the end of a sight of at least a held move's generation, or the owner's `Gone` | the hold is dropped with one warning that counts its chunks; the generation is remembered |
////   | a hold past 16 chunks | the oldest chunk is dropped with one warning that names the sight held and the one awaited |
////   | the notice never comes | the hold ends with the stay |
////   | the map ends a sight older than the one the player's copy holds for a viewer | an error line; the copy and the viewer are left as they are |
////   | the owner's notice of a sight older than the one held or ended, or of a unit the map reported gone | nothing is written; a stale one is an error line, and a gone unit's held moves are dropped with one warning that counts them |
//// - **A unit's 0x638 and 0x262** are stamped with the map's clock: the connection
////   holds the origin `Joined` carried and takes the time of the input from it
////   (`shared/server_clock.server_time`, mod 2^32), in the order it takes its inputs, so
////   for a viewer the times of one unit only go forward. More than 31 commands are sent as several 0x638s
////   in order, each of at most 31 (its count is 5 bits, opcode.0x638). A move with
////   no viewer sends none, and one with nothing to relay sends none and tells the
////   map nothing. A viewer that has just been `Unwatched`, or gone, may still be
////   sent one: a send to a process that has ended is dropped, and one for a unit
////   the viewer does not show is dropped by it.

import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/float32
import genesis_prime/data/message/public_event_objective_status.{Inactive}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/spell_targets_removed
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_create_cast.{type UnitCreateCast}
import genesis_prime/data/message/unit_create_creature.{
  type UnitCreateCreature, UnitCreateCreature,
}
import genesis_prime/data/message/unit_create_player.{
  type UnitCreatePlayer, UnitCreatePlayer,
}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_position_command.{
  type UnitPositionCommand, UnitPositionCommand,
}
import genesis_prime/data/message/unit_stat.{type UnitStat}
import genesis_prime/data/message/unit_tag.{UnitTag}
import genesis_prime/data/message/unit_target.{UnitTarget}
import genesis_prime/data/message/unit_threat.{UnitThreat}
import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, Creature2Id, RaceId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/event_medal
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/field_unit
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/player/map_answer.{type Answer}
import genesis_prime/shared/public_event/frame as public_event_frame
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/public_event/news as public_event_news
import genesis_prime/shared/quest/objective_advance
import genesis_prime/shared/server_clock
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/move_stamp
import genesis_prime/shared/unit/pet_unit
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_frame
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/combat_log_options
import genesis_prime/unit/life/landing as connection_landing
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/departures
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/duel
import genesis_prime/unit/player/objective
import genesis_prime/unit/player/soldier_event
import genesis_prime/unit/ride/ride_step
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/held_changes
import genesis_prime/unit/sight/held_target
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/sight/player_state.{type PlayerState, PlayerState}
import genesis_prime/unit/sight/shown.{
  ShownCreature, ShownObject, ShownPet, ShownPlayer,
}
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/client_casts
import genesis_prime/unit/spell/strike
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/summoned_unit
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set

/// The map's answer to a tell of the character, handed to the character as the map sent it,
/// with the facts the unit holds now; a prop's unit with the unit's own alone, since its rule
/// reads none and a plot holds up to 1,000 props.
fn map_answered(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  answer answer: Answer,
) -> Out {
  out.ToCharacter(message: character_message.Event(
    from: entered.address,
    facts: case answer {
      map_answer.PropStood(..) | map_answer.PlotChanged(..) ->
        unit_state.own_facts_of(entered:)
      map_answer.ChairClaimed(..) | map_answer.ChairRefused(..) ->
        unit_state.event_facts_of(entered:, tables: unit_settings.tables, now:)
    },
    event: character_message.MapAnswered(answer:),
  ))
}

/// The news of the player's summons, vanity pet included, for one new viewer, after the player's own:
/// each as it was made, at where it is now, then what is left of the path it runs.
fn bot_news(
  entered entered: unit_state.State,
  now now: Now,
) -> List(unit_news.PeerNews) {
  let now_ms = now.monotonic_ms
  summoned_unit.out(state: entered.summoned)
  |> list.flat_map(fn(running) {
    let unit_id = running.summon.unit_id
    let path = running.bot.path
    let pet =
      unit_news.Pet(
        ..running.pet,
        place: creature_path.place_at(path:, now_ms:),
      )
    [
      unit_news.PeerNews(unit_id:, news: unit_news.PetAppeared(pet:)),
      ..case creature_path.rest_of(path:, now_ms:) {
        creature_path.Standing(..) -> []
        creature_path.Running(..) as rest
        | creature_path.Timed(..) as rest
        | creature_path.Routed(..) as rest -> [
          unit_news.PeerNews(
            unit_id:,
            news: unit_news.CreatureMoved(path: rest),
          ),
        ]
      }
    ]
  })
}

/// What the character is told of news that ends an event for its player: an end with a
/// standing, which it pays for, and that its dungeon is done. A dungeon's end with medals is
/// told as both. A player who arrives in a finished dungeon is told of it only by the done
/// goals of its `Left`.
fn end_told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  news news: public_event_news.News,
) -> List(Out) {
  let told = fn(event) {
    objective.told(entered:, unit_settings:, now:, event:).1
  }
  case news {
    public_event_news.Ended(end: public_event_news.End(
      standing: Some(standing),
      event_id:,
      won:,
      ..,
    )) -> {
      let paid =
        told(character_message.EventEnded(
          event_id:,
          won:,
          reward: standing.reward,
        ))
      case standing.reward.kind {
        event_medal.Script ->
          list.append(paid, told(character_message.DungeonEnded))
        event_medal.Unranked
        | event_medal.Individual
        | event_medal.Speed
        | event_medal.Completion -> paid
      }
    }
    public_event_news.Ended(end: public_event_news.End(standing: None, ..))
    | public_event_news.Left(done: [_, ..], ..) ->
      told(character_message.DungeonEnded)
    public_event_news.Left(done: [], ..)
    | public_event_news.Joined(..)
    | public_event_news.ObjectiveChanged(..)
    | public_event_news.PointsChanged(..)
    | public_event_news.Marked(..) -> []
  }
}

/// The unit with the goals `news` tells it of, as its client holds them
/// (genesis_prime/shared/public_event/goals). The event of a changed goal is the one its
/// PublicEventObjective row names, as the client finds it.
fn goals_told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  news news: public_event_news.News,
) -> unit_state.State {
  unit_state.State(
    ..entered,
    goals: goals.told(goals: entered.goals, news:, event_of: event_of_objective(
      unit_settings.tables,
      _,
    )),
  )
}

/// The event of the objective, the one its PublicEventObjective row names.
fn event_of_objective(
  tables: table_store.Tables,
  objective: PublicEventObjectiveId,
) -> Result(PublicEventId, Nil) {
  public_event_objective.get(tables:, id: objective)
  |> result.map(public_event_objective.public_event_id)
}

/// The unit's tell of the quest goals the news does (`dungeon_event.QuestGoal`): those of its
/// event whose moment the news tells (`moment_told`). News that does no quest goal tells the
/// character nothing.
fn quest_goals_told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  news news: public_event_news.News,
) -> List(Out) {
  let tables = unit_settings.tables
  let event_id = case news {
    public_event_news.Left(event_id:, ..)
    | public_event_news.PointsChanged(event_id:, ..)
    | public_event_news.Marked(event_id:, ..) -> Ok(event_id)
    public_event_news.Joined(snapshot:) -> Ok(snapshot.event_id)
    public_event_news.Ended(end:) -> Ok(end.event_id)
    public_event_news.ObjectiveChanged(objective:) ->
      event_of_objective(tables, objective.id)
  }
  let advances =
    event_id
    |> result.try(dungeon_event.of_event(tables:, event_id: _))
    |> result.map(fn(record) {
      list.filter(record.quest_goals, fn(goal) {
        moment_told(goal.moment, news)
      })
      |> list.map(fn(goal) {
        objective_advance.Advance(
          quest_id: goal.quest_id.value,
          objective_index: goal.objective_index,
          amount: goal.amount,
        )
      })
    })
    |> result.unwrap([])
  case advances {
    [] -> []
    [_, ..] ->
      objective.advanced(
        entered:,
        unit_settings:,
        now:,
        advances:,
        with: option.None,
      ).1
  }
}

/// Whether the news tells the moment: the event's win, or the opening of a goal it names as
/// opened. An end that is not won tells neither. A player who arrives in a finished run is told
/// `Left` with the goals done and no end, which stands for the win: a guess.
fn moment_told(
  moment: dungeon_event.Moment,
  news: public_event_news.News,
) -> Bool {
  let #(won, lost) = case news {
    public_event_news.Ended(end:) -> #(end.won, !end.won)
    public_event_news.Left(done: [_, ..], ..) -> #(True, False)
    public_event_news.Left(done: [], ..)
    | public_event_news.Joined(..)
    | public_event_news.ObjectiveChanged(..)
    | public_event_news.PointsChanged(..)
    | public_event_news.Marked(..) -> #(False, False)
  }
  case moment {
    dungeon_event.AtWin -> won
    dungeon_event.AtOpening(goal:) ->
      !lost && list.contains(public_event_news.opened(news:), goal)
  }
}

/// The player with the goals the news tells are done that a lift of its world waits for.
fn lift_goals_heard(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  news news: public_event_news.News,
) -> unit_state.State {
  let opened =
    public_event_news.succeeded(news:)
    |> list.filter(dungeon.awaited(tables:, objective: _))
    |> set.from_list
  unit_state.State(
    ..entered,
    lift_goals_done: set.union(entered.lift_goals_done, opened),
  )
}

/// The unit with what `news` tells it of: the goals its client holds, and those a lift waits for.
fn news_heard(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  news news: public_event_news.News,
) -> unit_state.State {
  goals_told(entered:, unit_settings:, news:)
  |> lift_goals_heard(tables: unit_settings.tables, news:)
}

/// The unit taken after the group: `heard` is the unit with what `news` tells it, and `before`
/// without. A goal that the news opens moves a player to its landing
/// (`dungeon.landing_of`). An entry, which names the goals that have opened, moves a player
/// that entered behind the group (`dungeon.landing_now`). A dead player and one already
/// leaving stay; the move is the lift's (`departures.begin`).
fn group_followed(
  before before: unit_state.State,
  heard heard: unit_state.State,
  tables tables: table_store.Tables,
  news news: public_event_news.News,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(
    when: heard.departing != None
      || player_life.state(life: heard.life) == player_life.Dead,
    return: #(heard, []),
  )
  let landing = case news {
    public_event_news.ObjectiveChanged(..) ->
      dungeon.landing_of(
        tables:,
        world_id: start_place.world_id(movement.place(heard.movement)),
        // A goal opens once: the unit held it closed before and holds it open now. The
        // count of an open goal is news of it too, and moves nobody.
        opened: public_event_news.opened(news:)
          |> list.filter(fn(goal) {
            goals.status(goals: before.goals, objective: goal.value) == Inactive
            && goals.status(goals: heard.goals, objective: goal.value)
            != Inactive
          })
          |> set.from_list,
      )
    public_event_news.Joined(..) | public_event_news.Left(..) ->
      dungeon.landing_now(
        tables:,
        opened: set.from_list(public_event_news.opened(news:)),
        place: heard.entered_at,
      )
    public_event_news.Ended(..)
    | public_event_news.PointsChanged(..)
    | public_event_news.Marked(..) -> Error(Nil)
  }
  case landing {
    Ok(to) -> departures.begin(entered: heard, to:)
    Error(Nil) -> #(heard, [])
  }
}

/// What the map sent to the player's unit (`unit_sent`): who sees its player
/// (`SeenBy`, `UnseenBy`), a unit whose owner ended (`Gone`), and the static
/// objects its player sees (`ObjectsSeen`) and stops seeing (`ObjectsUnseen`),
/// written as `viewer_takes` writes a unit's 0x262 and 0x355. A connection
/// sends its moves itself and tells the map the rest: told `SeenBy(by, unit_id, generation)`
/// it keeps `by` with its unit id and generation and tells the map its snapshot of that
/// generation, the 0x262 at its current place with its health now and the cast it holds the bar of,
/// which the map relays to `by`; told `UnseenBy(by, generation)` for the sight it holds for `by`
/// it drops `by` and ends the sources `by` put on it that end with its sight. The unit takes a
/// send after the ask's outcome and the step it starts are done, and world entry writes its
/// whole burst in the one step that takes the map's `Joined`, so a send of the map, which
/// comes after its answer, is always taken after the burst: no status holds sends during
/// entry.
pub fn map_sent(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  notice notice: map_message.Notice,
) -> #(unit_state.State, List(Out)) {
  case notice {
    map_message.SeenBy(by:, unit_id:, generation:) -> #(
      viewers_changed(entered:, change: dict.insert(
        _,
        by,
        player_address.Viewer(unit_id:, generation:),
      )),
      [
        unit_tell.to_the_map(
          told: map_message.PlayerSnapshot(
            by: entered.address,
            viewer: by,
            generation:,
            burst: [
              unit_news.PeerNews(
                unit_id: entered.unit_id,
                news: unit_news.Appeared(
                  unit: appearance(entered:, now:),
                  generation:,
                  ride: option.map(
                    ride.riding(state: entered.cast.ride),
                    movement_step.ridden(entered:, ride: _),
                  ),
                  place: movement.place(entered.movement),
                ),
              ),
              ..list.append(
                case player_life.in_combat(life: entered.life) {
                  True -> [
                    unit_news.PeerNews(
                      unit_id: entered.unit_id,
                      news: unit_news.CombatState(in_combat: True),
                    ),
                  ]
                  False -> []
                },
                bot_news(entered:, now:),
              )
            ],
          ),
        ),
      ],
    )
    map_message.UnseenBy(by:, generation:) ->
      case dict.get(entered.viewers, by) {
        Ok(player_address.Viewer(generation: held, ..)) ->
          case generation.compare(first: generation, second: held) {
            order.Lt -> #(entered, [
              out.Log(
                level: step.LogError,
                text: "the map ended a sight of viewer "
                  <> int.to_string(unit_address.number(address: by))
                  <> " that is older than the one held: "
                  <> int.to_string(generation.number(generation:))
                  <> " against "
                  <> int.to_string(generation.number(generation: held)),
              ),
            ])
            order.Eq | order.Gt ->
              viewer_unseen(entered:, unit_settings:, now:, by:)
          }
        Error(Nil) -> viewer_unseen(entered:, unit_settings:, now:, by:)
      }
    map_message.PlayerUnseen(unit_id:, generation:) ->
      unit_departed(entered:, unit_settings:, now:, unit_id:, generation:)
    map_message.UnitUnseen(unit_id:, generation: _) -> {
      let #(entered, removal) =
        unit_removed(entered:, unit_settings:, now:, unit_id:, keeping: [])
      #(entered, list.append(removal.written, removal.ended))
    }
    map_message.Gone(unit_id:) -> {
      let #(life, by_life) = player_life.released(life: entered.life, unit_id:)
      let #(viewing, dropped) =
        move_stamp.gone(viewing: entered.viewing, unit_id:)
      let #(removed, removal) =
        unit_removed(
          entered: marked_gone(
            entered: unit_state.State(..entered, life:, viewing:),
            unit_id:,
          ),
          unit_settings:,
          now:,
          unit_id:,
          keeping: [],
        )
      let #(released, released_outs, _) =
        connection_life.carried(
          entered: removed,
          unit_settings:,
          now:,
          effects: by_life,
        )
      let #(entered, held_ended) =
        connection_landing.caster_removed(
          entered: released,
          unit_settings:,
          now:,
          unit_id:,
        )
      #(
        entered,
        list.flatten([
          moves_dropped_logged(unit_id:, dropped:),
          removal.written,
          removal.ended,
          held_ended,
          released_outs,
        ]),
      )
    }
    map_message.ObjectsSeen(units:) -> {
      let #(refused, named) =
        units
        |> list.map(fn(seen) { #(static_object.unit_id(created: seen.1), seen) })
        |> list.partition(fn(unit) { names_own_unit(entered:, unit_id: unit.0) })
      let fresh =
        list.filter(named, fn(unit) {
          !dict.has_key(entered.shown, unit.0)
          && !set.contains(entered.gone, unit.0)
        })
      let platforms = platforms_of(tables: unit_settings.tables, units: fresh)
      let entered =
        unit_state.State(
          ..entered,
          platforms: dict.merge(entered.platforms, platforms),
        )
      #(
        objects_shown(entered:, change: fn(picture) {
          list.fold(fresh, picture, fn(picture, unit) {
            let #(unit_id, #(spawn_id, created)) = unit
            dict.insert(
              picture,
              unit_id,
              object_shown(
                tables: unit_settings.tables,
                spawn_id:,
                created:,
                world_place: movement.place(entered.movement),
              ),
            )
          })
        }),
        list.append(
          list.map(refused, fn(unit) { refusal_logged(unit_id: unit.0) }),
          list.flat_map(fresh, fn(unit) {
            let #(unit_id, #(_, created)) = unit
            [
              out.Write(connection_frames.object_created_frame(unit: created)),
              ..path_told(entered:, unit_id:, now:)
            ]
          }),
        ),
      )
    }
    // The client marks only a unit it holds (opcode.0x8bb).
    map_message.PublicEvent(
      news: public_event_news.Marked(unit_id:, ..) as news,
    ) ->
      shown_frame(
        entered:,
        shown: dict.has_key(entered.shown, unit_id),
        frame: fn() {
          public_event_frame.of(tables: unit_settings.tables, news:)
        },
      )
    map_message.PublicEvent(news:) -> {
      let #(followed, leaving) =
        group_followed(
          before: entered,
          heard: news_heard(entered:, unit_settings:, news:),
          tables: unit_settings.tables,
          news:,
        )
      #(followed, [
        out.Write(public_event_frame.of(tables: unit_settings.tables, news:)),
        ..list.flatten([
          end_told(entered:, unit_settings:, now:, news:),
          quest_goals_told(entered:, unit_settings:, now:, news:),
          leaving,
        ])
      ])
    }
    map_message.ForCharacter(answer:) -> #(entered, [
      map_answered(entered:, unit_settings:, now:, answer:),
    ])
    map_message.Duel(news:) -> duel.told(entered:, unit_settings:, now:, news:)
    map_message.SoldierEvent(news:) -> {
      let #(frames, advances) =
        soldier_event.told(entered:, tables: unit_settings.tables, news:)
      case advances {
        [] -> #(entered, frames)
        [_, ..] -> {
          let #(entered, told) =
            objective.advanced(
              entered:,
              unit_settings:,
              now:,
              advances:,
              with: None,
            )
          #(entered, list.append(frames, told))
        }
      }
    }
    // The client does nothing for a unit it does not hold (opcode.0x755).
    map_message.ChairInUse(chair_unit_id:, in_use:) ->
      shown_frame(
        entered:,
        shown: dict.has_key(entered.shown, chair_unit_id),
        frame: fn() {
          unit_frame.unit_in_use_frame(unit_id: chair_unit_id, in_use:)
        },
      )
    // The client does nothing for a unit it does not hold (opcode.0x93c).
    map_message.DoorStands(unit_id:, stand:) ->
      shown_frame(
        entered:,
        shown: dict.has_key(entered.shown, unit_id),
        frame: fn() {
          unit_frame.stand_state_frame(
            unit_id:,
            stand_state: static_object.stand_state(stand),
          )
        },
      )
    map_message.PlugsStood(buildings:) -> {
      let #(refused, named) =
        list.partition(buildings, fn(building) {
          names_own_unit(entered:, unit_id: building.unit_id)
        })
      let held =
        list.fold(named, entered.buildings, fn(ids, building) {
          set.insert(ids, building.unit_id)
        })
      #(
        unit_state.State(..entered, buildings: held),
        list.append(
          list.map(refused, fn(building) {
            refusal_logged(unit_id: building.unit_id)
          }),
          list.map(named, fn(building) {
            out.Write(static_object.plug_frame(building:))
          }),
        ),
      )
    }
    map_message.ObjectsUnseen(unit_ids:) -> {
      let #(refused, named) =
        list.partition(unit_ids, fn(unit_id) {
          names_own_unit(entered:, unit_id:)
        })
      let shown_ids = list.filter(named, on_client(entered:, unit_id: _))
      let #(forgotten, removals) =
        list.fold(shown_ids, #(entered, []), fn(so_far, unit_id) {
          let #(entered, removals) = so_far
          let #(entered, removal) =
            unit_removed(entered:, unit_settings:, now:, unit_id:, keeping: [])
          #(entered, list.append(removals, [removal]))
        })
      #(
        forgotten,
        list.flatten([
          list.map(refused, fn(unit_id) { refusal_logged(unit_id:) }),
          list.flat_map(removals, fn(removal) { removal.written }),
          list.flat_map(removals, fn(removal) { removal.ended }),
        ]),
      )
    }
  }
}

/// The place of the last of the position commands, as the player's client holds it: x, y and
/// z of the command in `world_place`'s world and zone, none when there is no command or a
/// float is not finite.
fn player_place(
  commands commands: List(UnitPositionCommand),
  world_place world_place: Place,
) -> Option(Place) {
  case list.last(commands) {
    Ok(UnitPositionCommand(x:, y:, z:, ..)) ->
      option.from_result({
        use x <- result.try(result.try(float32.bits(number: x), float32.value))
        use y <- result.try(result.try(float32.bits(number: y), float32.value))
        use z <- result.try(result.try(float32.bits(number: z), float32.value))
        Ok(start_place.moved(place: world_place, x:, y:, z:))
      })
    Error(Nil) -> None
  }
}

/// What a press judges of a player whose 0x262 the viewer takes, as the viewer's client
/// reads it (genesis_prime/unit/sight/player_state): alive when its health stat is above 0, with
/// that health and its Base Health as the maximum (0 when the 0x262 holds none), out of
/// combat and holding no state, the last position command's place in the viewer's world,
/// the Race row's hit radius, the viewer's faction's disposition toward its faction, bit 0 of
/// its PvP flags and its group id.
pub fn player_appeared(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
  unit unit: UnitCreatePlayer,
) -> PlayerState {
  let health =
    result.unwrap(
      unit_fields.stat(tail: unit.tail, stat_id: unit_fields.health_stat),
      0,
    )
  PlayerState(
    alive: health > 0,
    health:,
    maximum_health: result.unwrap(
      player_state.base_health_of(properties: unit.tail.properties),
      0,
    ),
    in_combat: False,
    held: [],
    place: player_place(
      commands: list.filter_map(unit.tail.movement_commands, fn(command) {
        case command {
          start_movement.Position(position) -> Ok(position)
          _ -> Error(Nil)
        }
      }),
      world_place: movement.place(entered.movement),
    ),
    hit_radius: hit_radius.of_playing(tables:, race_id: RaceId(unit.race_id)),
    disposition: faction_level.disposition(
      levels: faction_level.of(tables:),
      from: entered.unit.tail.faction_id,
      to: unit.tail.faction_id,
    ),
    pvp_flagged: player_state.flagged(pvp_flags: unit.pvp_flags),
    group_id: unit.group_id,
    dueling: entered.duel_opponent == Some(unit.unit_id),
    faction_id: unit.tail.faction_id,
  )
}

/// What a viewer writes of news of a unit, from the units this connection has
/// shown and the ones the map reported gone: a 0x262 for a unit not shown and not
/// gone, which is then shown (the client keeps one unit per id until its 0x355,
/// and a unit that is gone would be a ghost), then the moves held for its sight; a
/// 0x355 for a shown unit, which is then no longer shown. Anything else is dropped. A
/// 0x262 or 0x355 that names unit 0 or this player's own unit is refused with an
/// error line, and writes nothing: the client makes the controlled unit of a
/// 0x262 with either id (0x1403d9760) and removes a unit with a 0x355
/// (0x1403d9590).
pub fn viewer_takes(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  news news: unit_news.PeerNews,
) -> #(unit_state.State, List(Out)) {
  let unit_id = news.unit_id
  let shown = dict.has_key(entered.shown, unit_id)
  let creates_or_removes = case news.news {
    unit_news.Appeared(..)
    | unit_news.CreatureAppeared(..)
    | unit_news.PetAppeared(..)
    | unit_news.Removed -> True
    unit_news.CastStarted(..)
    | unit_news.CastWent(..)
    | unit_news.CastMissed(..)
    | unit_news.CastTicked(..)
    | unit_news.DrainLogged(..)
    | unit_news.CastTargetsRemoved(..)
    | unit_news.CastStackRemoved(..)
    | unit_news.CastFinished(..)
    | unit_news.CastInterrupted(..)
    | unit_news.Health(..)
    | unit_news.Died
    | unit_news.CameBack
    | unit_news.DeathLogged
    | unit_news.CameBackLogged
    | unit_news.CreatureMoved(..)
    | unit_news.CreaturePlaced(..)
    | unit_news.CreatureFaces(..)
    | unit_news.Targeting(..)
    | unit_news.Tagged(..)
    | unit_news.Threat(..)
    | unit_news.CombatState(..)
    | unit_news.Shield(..)
    | unit_news.CrowdControlApplied(..)
    | unit_news.CrowdControlEnded(..)
    | unit_news.CasterRestrictionApplied(..)
    | unit_news.CasterRestrictionEnded(..)
    | unit_news.UnitStateHeld(..)
    | unit_news.UnitStateEnded(..)
    | unit_news.InterruptArmor(..)
    | unit_news.Absorption(..)
    | unit_news.Level(..)
    | unit_news.Sheathed(..)
    | unit_news.PropertiesChanged(..)
    | unit_news.Stealth(..)
    | unit_news.LookChanged(..)
    | unit_news.TitleChanged(..)
    | unit_news.PvpFlags(..)
    | unit_news.BonesChanged(..)
    | unit_news.GuildChanged(..)
    | unit_news.GroupChanged(..)
    | unit_news.HeldCastEnded(..)
    | unit_news.HeldCastStarted(..)
    | unit_news.FieldStood(..)
    | unit_news.FieldGone(..) -> False
  }
  use <- bool.guard(
    when: creates_or_removes && names_own_unit(entered:, unit_id:),
    return: #(entered, [refusal_logged(unit_id:)]),
  )
  case news.news {
    unit_news.Appeared(unit:, generation:, ride: told, place:) -> {
      use <- bool.guard(when: set.contains(entered.gone, unit_id), return: {
        let #(viewing, dropped) =
          move_stamp.departed(viewing: entered.viewing, unit_id:, generation:)
        #(
          viewing_set(entered:, viewing:),
          moves_dropped_logged(unit_id:, dropped:),
        )
      })
      use #(viewing, released, dropped) <- snapshot_taken(
        entered:,
        unit_id:,
        generation:,
        snapshot: move_stamp.snapshot(
          viewing: entered.viewing,
          unit_id:,
          generation:,
        ),
      )
      let entered = viewing_set(entered:, viewing:)
      // The ride is written after the rider's own create and before the moves held for it:
      // a held end of the ride then takes the mount away again.
      let ridden_and_moved = fn(entered) {
        let #(entered, ridden) =
          ride_step.shown_as_told(
            entered:,
            unit_settings:,
            unit_id:,
            told:,
            place:,
            server_time: server_clock.server_time(
              origin_ms: entered.clock_origin_ms,
              monotonic_ms: now.monotonic_ms,
            ),
          )
        let #(entered, written) =
          moves_released(entered:, unit_settings:, now:, released:)
        #(entered, list.append(ridden, written))
      }
      use <- bool.guard(when: shown, return: {
        let #(entered, written) = ridden_and_moved(entered)
        #(
          entered,
          list.append(moves_dropped_logged(unit_id:, dropped:), written),
        )
      })
      let unit =
        casts_listed(
          unit:,
          caster_unit_id: unit_id,
          viewer_unit_id: entered.unit_id,
        )
      let entered =
        unit_state.State(
          ..entered,
          client_casts: casts_recorded(
            casts: entered.client_casts,
            tables: unit_settings.tables,
            unit_id:,
            listed: unit.tail.casts,
          ),
        )
      let entered =
        unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: dict.insert(
            _,
            unit_id,
            ShownPlayer(state: player_appeared(
              tables: unit_settings.tables,
              entered:,
              unit:,
            )),
          ),
        )
      // The 0x262 carries the player's true PvP flags, so the duel opponent is flagged
      // again for this client (`duel.flagged`).
      let created = [
        out.Write(unit_frame.unit_created_frame(unit:)),
        ..case entered.duel_opponent == Some(unit_id) {
          True -> [duel.flagged(unit_id:)]
          False -> []
        }
      ]
      let #(entered, written) = ridden_and_moved(entered)
      #(entered, list.append(created, written))
    }
    unit_news.CreatureAppeared(
      unit:,
      unit_type:,
      spawn_id:,
      life:,
      place:,
      hit_radius:,
      attackable:,
      hostile_to:,
      area_pickable:,
    ) -> {
      use <- bool.guard(
        when: shown || set.contains(entered.gone, unit_id),
        return: #(entered, []),
      )
      let unit = creature_casts_kept(unit:, casts: entered.client_casts)
      let creature_health =
        shown.health_appeared(
          healths: entered.creature_health,
          unit_id:,
          health: creature_unit.health_of(unit:),
          properties: unit.tail.properties,
        )
      #(
        unit_state.with_shown_unit_changed(
          entered: unit_state.State(..entered, creature_health:),
          unit_id:,
          change: dict.insert(
            _,
            unit_id,
            ShownCreature(
              spawn_id:,
              creature_id: Creature2Id(unit.creature_id),
              faction_id: unit.tail.faction_id,
              checklist_index: unit.checklist_index,
              path: creature_path.Standing(at: place),
              life:,
              alive: creature_unit.health_of(unit:) > 0,
              hit_radius:,
              attackable:,
              hostile_to:,
              area_pickable:,
              in_combat: False,
              held: [],
              unit_states: [],
              face: None,
              faced_yaw: None,
            ),
          ),
        ),
        [
          out.Write(connection_frames.creature_created_frame(unit:, unit_type:)),
        ],
      )
    }
    unit_news.Removed -> {
      let #(entered, written) =
        unit_left(entered:, unit_settings:, now:, unit_id:, logged: [])
      #(entered, written)
    }
    unit_news.CastStarted(start:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      use <- bool.guard(
        when: client_casts.is_borrowed(
          casts: entered.client_casts,
          cast_id: start.cast_id,
        ),
        return: #(entered, []),
      )
      #(
        unit_state.State(
          ..entered,
          client_casts: client_casts.written(
            casts: entered.client_casts,
            cast_id: start.cast_id,
            caster_unit_id: unit_id,
          ),
        ),
        [out.Write(cast_frame.started_frame(start:))],
      )
    }
    unit_news.HeldCastStarted(start:, go:) -> {
      use <- bool.guard(
        when: !shown || start.caster_unit_id == entered.unit_id,
        return: #(entered, []),
      )
      // A second ally of a borrowed cast is added by its go alone
      // (`opcode.0x7f4.instance_count`: a later go adds a unit with no node).
      case
        client_casts.joined(
          casts: entered.client_casts,
          cast_id: start.cast_id,
          ally_unit_id: unit_id,
        ),
        client_casts.is_held(
          casts: entered.client_casts,
          cast_id: start.cast_id,
          now_ms: now.monotonic_ms,
        )
      {
        Ok(casts), _ -> #(unit_state.State(..entered, client_casts: casts), [
          out.Write(cast_frame.went_frame(go:)),
        ])
        Error(Nil), True -> #(entered, [])
        Error(Nil), False -> #(
          unit_state.State(
            ..entered,
            client_casts: client_casts.borrow(
              casts: entered.client_casts,
              cast_id: start.cast_id,
              ally_unit_id: unit_id,
              kept: kept_without_target(
                tables: unit_settings.tables,
                spell4_id: start.spell4_id,
              ),
            ),
          ),
          [
            out.Write(cast_frame.started_frame(start:)),
            out.Write(cast_frame.went_frame(go:)),
          ],
        )
      }
    }
    unit_news.HeldCastEnded(cast_id:) ->
      case
        client_casts.ally_ended(
          casts: entered.client_casts,
          cast_id:,
          ally_unit_id: unit_id,
        )
      {
        Ok(client_casts.AllyEnd(casts:, finish:)) -> {
          let removed =
            out.Write(
              cast_frame.targets_removed_frame(
                removed: spell_targets_removed.SpellTargetsRemoved(
                  cast_id:,
                  unit_ids: [unit_id],
                ),
              ),
            )
          #(unit_state.State(..entered, client_casts: casts), case finish {
            True -> [removed, out.Write(cast_frame.finished_frame(cast_id:))]
            False -> [removed]
          })
        }
        Error(Nil) -> #(entered, [])
      }
    unit_news.CastWent(go:) ->
      written_cast_frame(
        entered:,
        unit_settings:,
        now:,
        cast_id: go.cast_id,
        frame: cast_frame.went_frame(go:),
        forgetting: False,
      )
    unit_news.CastMissed(missed:) ->
      written_cast_frame(
        entered:,
        unit_settings:,
        now:,
        cast_id: missed.cast_id,
        frame: cast_frame.missed_frame(missed:),
        forgetting: False,
      )
    // Every client that shows the caster is told, as its own combat log options allow: a
    // guess, since no record says who reads another player's drain.
    unit_news.DrainLogged(log:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(
        entered,
        combat_log_options.written(
          options: entered.combat_log,
          kind: combat_log_options.transference,
          unit_id: log.caster_unit_id,
          own_unit_id: entered.unit_id,
          frame: cast_frame.transference_logged_frame(log:),
        ),
      )
    }
    unit_news.CastTicked(tick:) ->
      written_cast_frame(
        entered:,
        unit_settings:,
        now:,
        cast_id: tick.cast_id,
        frame: cast_frame.ticked_frame(tick:),
        forgetting: False,
      )
    unit_news.CastTargetsRemoved(removed:, destroyed:) ->
      written_cast_frame(
        entered:,
        unit_settings:,
        now:,
        cast_id: removed.cast_id,
        frame: cast_frame.targets_removed_frame(removed:),
        forgetting: destroyed,
      )
    unit_news.CastStackRemoved(removed:) ->
      written_cast_frame(
        entered:,
        unit_settings:,
        now:,
        cast_id: removed.cast_id,
        frame: cast_frame.stack_removed_frame(removed:),
        forgetting: False,
      )
    unit_news.CastInterrupted(cast_id:) ->
      written_cast_frames(
        entered:,
        unit_settings:,
        now:,
        cast_id:,
        frames: [
          cast_frame.interrupted_frame(cast_id:, unit_id:),
          cast_frame.finished_frame(cast_id:),
        ],
        forgetting: True,
      )
    unit_news.CastFinished(cast_id:) ->
      written_cast_frame(
        entered:,
        unit_settings:,
        now:,
        cast_id:,
        frame: cast_frame.finished_frame(cast_id:),
        forgetting: True,
      )
    unit_news.Health(health:, dead:) ->
      creature_news(entered:, unit_id:, news: unit_news.Health(health:, dead:))
    unit_news.Died -> {
      let #(entered, seen) =
        creature_news(entered:, unit_id:, news: unit_news.Died)
      // The player's fields end their hold on the dead unit.
      let #(entered, ended) =
        connection_casting.cast_carried(
          entered:,
          unit_settings:,
          now:,
          taken: cast.fields_let_go(
            cast: entered.cast,
            unit_id:,
            now_ms: now.monotonic_ms,
          ),
        )
      #(entered, list.append(seen, ended))
    }
    unit_news.CameBack | unit_news.DeathLogged | unit_news.CameBackLogged ->
      life_news(entered:, unit_id:, news: news.news)
    unit_news.CreatureMoved(path:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(
        creature_changed(entered:, now:, unit_id:, change: fn(picture) {
          shown.with_path(picture:, unit_id:, path:)
        }),
        case
          connection_frames.path_frame(
            entered:,
            unit_id:,
            path:,
            face: shown.face_of(picture: entered.shown, unit_id:),
            now_ms: now.monotonic_ms,
            replaces_route: shown.walks_a_route(
              picture: entered.shown,
              unit_id:,
            ),
          )
        {
          Some(frame) -> [out.Write(frame)]
          None -> []
        },
      )
    }
    unit_news.CreaturePlaced(place:, at_ms:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(
        creature_changed(entered:, now:, unit_id:, change: fn(picture) {
          shown.with_path(
            picture:,
            unit_id:,
            path: creature_path.Standing(at: place),
          )
        }),
        [
          out.Write(connection_frames.placed_frame(
            entered:,
            unit_id:,
            place:,
            at_ms:,
            replaces_route: shown.walks_a_route(
              picture: entered.shown,
              unit_id:,
            ),
          )),
        ],
      )
    }
    unit_news.CreatureFaces(face:, at_ms:) ->
      case shown.place_of(picture: entered.shown, unit_id:, now_ms: at_ms) {
        Error(Nil) -> #(entered, [])
        Ok(standing_at) -> #(
          unit_state.with_creatures_resolved(
            entered: creature_changed(
              entered:,
              now:,
              unit_id:,
              change: fn(picture) { shown.with_face(picture:, unit_id:, face:) },
            ),
            unit_ids: [unit_id],
            now_ms: now.monotonic_ms,
          ),
          [
            out.Write(connection_frames.face_frame(
              entered:,
              unit_id:,
              standing_at:,
              face:,
              at_ms:,
            )),
          ],
        )
      }
    unit_news.Targeting(target_unit_id:, threat:) ->
      shown_frame(entered:, shown:, frame: fn() {
        Frame(
          message_id: unit_target.message_id,
          body: bit_stream.must(
            UnitTarget(unit_id:, target_unit_id:, threat:),
            unit_target.encode,
          ),
        )
      })
    unit_news.Tagged(tagger_unit_id:, group_id:) ->
      shown_frame(entered:, shown:, frame: fn() {
        Frame(
          message_id: unit_tag.message_id,
          body: bit_stream.must(
            UnitTag(unit_id:, tagger_unit_id:, group_id:),
            unit_tag.encode,
          ),
        )
      })
    unit_news.Threat(other_unit_id:, threat:) ->
      shown_frame(entered:, shown:, frame: fn() {
        Frame(
          message_id: unit_threat.message_id,
          body: bit_stream.must(
            UnitThreat(unit_id:, other_unit_id:, threat:),
            unit_threat.encode,
          ),
        )
      })
    unit_news.CombatState(in_combat:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      let entered =
        unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: fn(picture) {
            shown.with_in_combat(picture:, unit_id:, in_combat:)
          },
        )
      #(entered, [
        out.Write(connection_frames.combat_state_frame(unit_id:, in_combat:)),
      ])
    }
    unit_news.Shield(shield:) ->
      creature_news(entered:, unit_id:, news: unit_news.Shield(shield:))
    unit_news.InterruptArmor(armor:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.interrupt_armor_frame(unit_id:, armor:)),
      ])
    }
    unit_news.Absorption(absorption:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.absorption_frame(unit_id:, absorption:)),
      ])
    }
    unit_news.Level(level:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.level_frame(unit_id:, level:)),
      ])
    }
    unit_news.Sheathed(sheathed:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.sheathed_frame(unit_id:, sheathed:)),
      ])
    }
    unit_news.PropertiesChanged(properties:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      let creature_health =
        shown.maximum_told(
          healths: entered.creature_health,
          unit_id:,
          properties:,
        )
      let entered =
        unit_state.with_shown_unit_changed(
          entered: unit_state.State(..entered, creature_health:),
          unit_id:,
          change: fn(picture) {
            shown.with_base_health(picture:, unit_id:, properties:)
          },
        )
      #(entered, [
        out.Write(connection_frames.properties_changed_frame(
          unit_id:,
          properties:,
        )),
      ])
    }
    unit_news.Stealth(stealthed:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.unit_stealth_frame(unit_id:, stealthed:)),
        out.Write(connection_frames.stealth_logged_frame(
          unit_id:,
          exiting: !stealthed,
        )),
      ])
    }
    unit_news.LookChanged(item_visuals:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.item_visuals_frame(unit_id:, item_visuals:)),
      ])
    }
    unit_news.TitleChanged(title_id:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.unit_title_frame(unit_id:, title_id:)),
      ])
    }
    unit_news.PvpFlags(pvp_flags:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      let entered =
        unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: fn(picture) {
            shown.with_player_pvp_flags(picture:, unit_id:, pvp_flags:)
          },
        )
      // This client holds its duel opponent as flagged until the duel ends.
      use <- bool.guard(
        when: entered.duel_opponent == Some(unit_id),
        return: #(entered, []),
      )
      #(entered, [
        out.Write(connection_frames.unit_pvp_flags_frame(unit_id:, pvp_flags:)),
      ])
    }
    unit_news.BonesChanged(bones:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(entered, [
        out.Write(connection_frames.unit_bones_frame(unit_id:, bones:)),
      ])
    }
    unit_news.GroupChanged(group_id:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      let entered =
        unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: fn(picture) {
            shown.with_player_group(picture:, unit_id:, group_id:)
          },
        )
      #(entered, [
        out.Write(connection_frames.unit_group_frame(unit_id:, group_id:)),
      ])
    }
    unit_news.GuildChanged(named:, guild_ids:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(
        entered,
        list.map(
          connection_frames.unit_guild_frames(unit_id:, named:, guild_ids:),
          out.Write,
        ),
      )
    }
    unit_news.CrowdControlApplied(state:, instance_id:) ->
      case shown {
        True -> control_applied(entered:, unit_id:, state:, instance_id:)
        False -> #(entered, [])
      }
    unit_news.CrowdControlEnded(state:, cast_id:, instance_id:) ->
      case shown {
        True ->
          control_ended(entered:, unit_id:, state:, cast_id:, instance_id:)
        False -> #(entered, [])
      }
    unit_news.CasterRestrictionApplied(cast_id:, state:, instance_id:) ->
      case
        shown && client_casts.is_written(casts: entered.client_casts, cast_id:)
      {
        True -> control_applied(entered:, unit_id:, state:, instance_id:)
        False -> #(entered, [])
      }
    unit_news.CasterRestrictionEnded(state:, cast_id:, instance_id:) ->
      case
        shown
        && shown.holds_instance(picture: entered.shown, unit_id:, instance_id:)
      {
        True ->
          control_ended(entered:, unit_id:, state:, cast_id:, instance_id:)
        False -> #(entered, [])
      }
    unit_news.UnitStateHeld(state:, number:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(
        unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: fn(picture) {
            shown.with_unit_state_held(picture:, unit_id:, state:, number:)
          },
        ),
        [],
      )
    }
    unit_news.PetAppeared(pet:) -> {
      use <- bool.guard(when: shown, return: #(entered, []))
      #(
        unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: dict.insert(
            _,
            unit_id,
            ShownPet(path: creature_path.Standing(at: pet.place)),
          ),
        ),
        [
          out.Write(pet_unit.create_frame(
            unit_id:,
            pet:,
            server_time_ms: server_clock.server_time(
              origin_ms: entered.clock_origin_ms,
              monotonic_ms: now.monotonic_ms,
            ),
          )),
        ],
      )
    }
    unit_news.FieldStood(unit:, unit_id: field_id, place:) -> {
      use <- bool.guard(
        when: !shown || dict.has_key(entered.field_units, field_id),
        return: #(entered, []),
      )
      #(
        unit_state.State(
          ..entered,
          field_units: dict.insert(entered.field_units, field_id, unit_id),
        ),
        [
          out.Write(
            connection_frames.object_created_frame(unit: field_unit.create(
              unit:,
              unit_id: field_id,
              place:,
              server_time_estimate_start: server_clock.server_time(
                origin_ms: entered.clock_origin_ms,
                monotonic_ms: now.monotonic_ms,
              ),
            )),
          ),
        ],
      )
    }
    unit_news.FieldGone(unit_id: field_id) -> {
      use <- bool.guard(
        when: !dict.has_key(entered.field_units, field_id),
        return: #(entered, []),
      )
      #(
        unit_state.State(
          ..entered,
          field_units: dict.delete(entered.field_units, field_id),
        ),
        [out.Write(unit_frame.unit_removed_frame(unit_id: field_id))],
      )
    }
    unit_news.UnitStateEnded(number:) -> {
      use <- bool.guard(when: !shown, return: #(entered, []))
      #(
        unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: fn(picture) {
            shown.with_unit_state_ended(picture:, unit_id:, number:)
          },
        ),
        [],
      )
    }
  }
}

/// Whether a 0x262 or 0x355 would name unit 0 or this player's own unit: the
/// client makes the controlled unit of a 0x262 with either id and removes a unit
/// with a 0x355 (0x1403d9760, 0x1403d9590). `viewer_takes`, `ObjectsSeen`, `PlugsStood` and
/// `ObjectsUnseen` refuse such a unit and write nothing for it.
fn names_own_unit(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> Bool {
  unit_id == 0 || unit_id == entered.unit_id
}

/// The platforms among these objects that ride a path (`creature_route_book.platform`), by unit id. The book is
/// read for a platform alone, so tables with no content key serve every other object.
fn platforms_of(
  tables tables: table_store.Tables,
  units units: List(#(Int, #(SpawnId, static_object.Created))),
) -> Dict(Int, creature_route_book.Platform) {
  list.filter_map(units, fn(unit) {
    let #(unit_id, #(SpawnId(spawn_id), created)) = unit
    use <- bool.guard(
      when: !static_object.is_platform(created:),
      return: Error(Nil),
    )
    creature_route_book.platform(tables:, spawn_id:)
    |> option.map(fn(platform) { #(unit_id, platform) })
    |> option.to_result(Nil)
  })
  |> dict.from_list
}

/// The path of a platform that rides, written after its 0x262; nothing for another object.
fn path_told(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  now now: Now,
) -> List(Out) {
  case dict.get(entered.platforms, unit_id) {
    Ok(platform) -> [
      out.Write(connection_frames.platform_frame(
        entered:,
        unit_id:,
        platform:,
        now_ms: now.monotonic_ms,
      )),
    ]
    Error(Nil) -> []
  }
}

/// What the picture holds of a static object its 0x262 creates: its spawn, the 0x262's creature,
/// where it puts the unit and its display's hit radius, 0.0 for a display with no
/// Creature2DisplayInfo row, and which player factions its faction is Hostile to. The
/// object stands in the world and zone of `world_place`, the player's place. The server
/// wrote the 0x262 with `static_object.create`, which always writes a position of finite
/// numbers.
fn object_shown(
  tables tables: table_store.Tables,
  spawn_id spawn_id: SpawnId,
  created created: static_object.Created,
  world_place world_place: Place,
) -> shown.Shown {
  let assert Ok(#(x, y, z)) = static_object.standing_at(created:)
    as "static_object.create writes a position of finite numbers"
  let hit_radius =
    hit_radius.of_display(
      tables:,
      display_info_id: static_object.display_info_id(created:),
    )
  let faction_id = static_object.faction_id(created:)
  ShownObject(
    spawn_id:,
    creature_id: static_object.creature_id(created:),
    faction_id:,
    checklist_index: static_object.checklist_index(created:),
    place: start_place.moved(place: world_place, x:, y:, z:),
    hit_radius:,
    hostile_to: faction_level.hostile_to_players(
      levels: faction_level.of(tables:),
      faction_id:,
    ),
  )
}

/// A frame about a unit the client shows, written as it is (`frame` encodes it, and runs only
/// for a shown unit); a unit it does not show yet is written nothing, and the news is dropped.
fn shown_frame(
  entered entered: unit_state.State,
  shown shown: Bool,
  frame frame: fn() -> Frame,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(when: !shown, return: #(entered, []))
  #(entered, [out.Write(frame())])
}

/// The error line for a unit a 0x262 or 0x355 was refused for (`names_own_unit`).
fn refusal_logged(unit_id unit_id: Int) -> Out {
  out.Log(
    level: step.LogError,
    text: "a unit's owner sent a 0x262 or 0x355 naming unit "
      <> int.to_string(unit_id)
      <> ", which is this player's own unit or none, so it is refused",
  )
}

/// A player's or a creature's unit leaves the viewer's sight: when its client shows the
/// unit, the unit's casts it still holds are
/// finished before its 0x355 (`unit_removed`), after the lines `logged`.
fn unit_left(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  unit_id unit_id: Int,
  logged logged: List(Out),
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(when: !dict.has_key(entered.shown, unit_id), return: #(
    entered,
    logged,
  ))
  let kept =
    list.filter(
      client_casts.written_of_unit(casts: entered.client_casts, unit_id:),
      fn(cast_id) {
        list.contains(
          held_changes.kept_casts_of_unit(held: entered.held, unit_id:),
          cast_id,
        )
      },
    )
  let #(entered, removal) =
    unit_removed(entered:, unit_settings:, now:, unit_id:, keeping: kept)
  #(entered, list.flatten([logged, removal.written, removal.ended]))
}

/// The map told the viewer that the unit `unit_id` is out of its sight from `generation`,
/// whether or not it took the unit's snapshot: the sight is remembered as ended, so the
/// unit's late moves of it are dropped, the unit leaves the client's picture through
/// `unit_left` (the finishes of its casts, then its 0x355), and the sources its player put
/// on this player that end with its sight end after that. The map sends this before the
/// `UnseenBy` of the same pair, so the unit's player is still among the viewers here.
fn unit_departed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  unit_id unit_id: Int,
  generation generation: Generation,
) -> #(unit_state.State, List(Out)) {
  let #(viewing, dropped) =
    move_stamp.departed(viewing: entered.viewing, unit_id:, generation:)
  let entered = viewing_set(entered:, viewing:)
  let #(entered, removed) =
    unit_left(
      entered:,
      unit_settings:,
      now:,
      unit_id:,
      logged: moves_dropped_logged(unit_id:, dropped:),
    )
  let #(entered, ended) =
    list.fold(
      viewers_of_unit(viewers: entered.viewers, unit_id:),
      #(entered, []),
      fn(so_far, by) {
        let #(entered, ended) = so_far
        let #(entered, more) =
          connection_landing.caster_unseen(entered:, unit_settings:, now:, by:)
        #(entered, list.append(ended, more))
      },
    )
  #(entered, list.append(removed, ended))
}

/// The map ended the sight of `by`, the player's viewer, at `generation`: `by` leaves the
/// copy, and the sources `by` put on the player that end
/// with its sight end. The removal of the player's unit at `by` is the map's `PlayerUnseen`,
/// which ends the same sources first (`unit_departed`, so that their writes follow the unit's
/// 0x355), and then this finds none. Both stay: the rule takes either notice alone, and the
/// map's order of the two is not the rule's to assume.
fn viewer_unseen(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  by by: UnitAddress,
) -> #(unit_state.State, List(Out)) {
  connection_landing.caster_unseen(
    entered: viewers_changed(entered:, change: dict.delete(_, by)),
    unit_settings:,
    now:,
    by:,
  )
}

/// What a viewer does with a chunk of a player's move (`SentByMove`): the move is applied,
/// dropped or held by the generation it is stamped with and the one the viewer holds
/// for the unit (genesis_prime/shared/unit/move_stamp); the map's `Gone` and the owner's later
/// notice leave that sight remembered as ended, so its moves are dropped. A hold that overflows is warned of once.
pub fn move_sent(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  move move: move_stamp.Move,
) -> #(unit_state.State, List(Out)) {
  let #(viewing, verdict) = move_stamp.take(viewing: entered.viewing, move:)
  let entered = viewing_set(entered:, viewing:)
  case verdict {
    move_stamp.Apply ->
      moves_released(entered:, unit_settings:, now:, released: [move])
    move_stamp.Drop | move_stamp.Hold | move_stamp.HoldDroppingOldest -> #(
      entered,
      [],
    )
    move_stamp.HoldFirstOverflow(sight:) -> #(entered, [
      out.Log(
        level: step.LogWarning,
        text: "a unit's moves wait for the map's notice of their sight past "
          <> int.to_string(move_stamp.most_held_chunks)
          <> " chunks, so the oldest is dropped: unit "
          <> int.to_string(move.unit_id)
          <> ", the sight held "
          <> case sight {
          Some(move_stamp.Held(generation:)) ->
            int.to_string(generation.number(generation:))
          Some(move_stamp.Departed(generation:)) ->
            "ended at " <> int.to_string(generation.number(generation:))
          None -> "none"
        }
          <> ", the sight awaited "
          <> int.to_string(generation.number(generation: move.generation)),
      ),
    ])
  }
}

/// The owner's notice of a sight taken by the viewer's memory of the unit: the
/// continuation with what the notice releases, or an error line and nothing written
/// when the viewer refused it as older than the sight it holds or has seen end.
fn snapshot_taken(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  generation generation: generation.Generation,
  snapshot snapshot: Result(
    #(move_stamp.Viewing, List(move_stamp.Move), Int),
    Nil,
  ),
  next next: fn(#(move_stamp.Viewing, List(move_stamp.Move), Int)) ->
    #(unit_state.State, List(Out)),
) -> #(unit_state.State, List(Out)) {
  case snapshot {
    Ok(taken) -> next(taken)
    Error(Nil) -> #(entered, [
      out.Log(
        level: step.LogError,
        text: "the owner's notice of a sight is older than the sight its viewer holds or has seen end, so nothing is written: unit "
          <> int.to_string(unit_id)
          <> ", the notice's sight "
          <> int.to_string(generation.number(generation:)),
      ),
    ])
  }
}

/// The warning that moves held for a unit were dropped without their notice, none
/// when none were.
fn moves_dropped_logged(
  unit_id unit_id: Int,
  dropped dropped: Int,
) -> List(Out) {
  case dropped {
    0 -> []
    _ -> [
      out.Log(
        level: step.LogWarning,
        text: int.to_string(dropped)
          <> " held chunks of a unit's moves were dropped, their sight ended or was replaced before its notice came: unit "
          <> int.to_string(unit_id),
      ),
    ]
  }
}

/// The unit with the moves held for a notice that has come applied, in order, and
/// what they write.
fn moves_released(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  released released: List(move_stamp.Move),
) -> #(unit_state.State, List(Out)) {
  list.fold(released, #(entered, []), fn(held, move) {
    let #(entered, written) = held
    let #(entered, more) = move_applied(entered:, unit_settings:, now:, move:)
    #(entered, list.append(written, more))
  })
}

/// A move of a unit the client shows: the ride it says is shown first, then its
/// 0x638 is written, under the mount's id while the unit rides one, and the picture's place
/// of the unit follows the move's last position; a unit the client does not show is written
/// nothing.
fn move_applied(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  move move: move_stamp.Move,
) -> #(unit_state.State, List(Out)) {
  let move_stamp.Move(unit_id:, server_time_ms:, commands:, ..) = move
  case dict.has_key(entered.shown, unit_id) {
    False -> #(entered, [])
    True -> {
      let resolved =
        unit_state.with_facers_resolved(
          entered:,
          unit_id:,
          now_ms: now.monotonic_ms,
        )
      let placed = case
        player_place(
          commands: position_commands(commands:),
          world_place: movement.place(entered.movement),
        )
      {
        Some(place) ->
          unit_state.with_shown_unit_changed(
            entered: resolved,
            unit_id:,
            change: shown.with_player_at(picture: _, unit_id:, place:),
          )
        None -> resolved
      }
      let #(seen, ridden) =
        ride_step.shown_as_told(
          entered: placed,
          unit_settings:,
          unit_id:,
          told: move.ride,
          place: move.place,
          server_time: server_time_ms,
        )
      let moved_unit_id = case ride_step.mount_shown(entered: seen, unit_id:) {
        Some(on) -> on.unit_id
        None -> unit_id
      }
      #(
        seen,
        list.append(ridden, [
          out.Write(connection_frames.unit_moved_frame(
            unit_id: moved_unit_id,
            server_time_ms:,
            commands:,
          )),
        ]),
      )
    }
  }
}

/// The position commands of a move's relayed commands, in order.
fn position_commands(
  commands commands: List(relayed_movement.RelayedMovement),
) -> List(UnitPositionCommand) {
  list.filter_map(commands, fn(command) {
    case command {
      relayed_movement.Position(position) -> Ok(position)
      _ -> Error(Nil)
    }
  })
}

/// The unit with the viewer's hold of players' moves replaced.
fn viewing_set(
  entered entered: unit_state.State,
  viewing viewing: move_stamp.Viewing,
) -> unit_state.State {
  unit_state.State(..entered, viewing:)
}

/// A creature's or a player's health, shield or death news, for a unit this client shows: its picture
/// marks the unit dead at once, which a selection reads, a player's copy takes the health
/// (genesis_prime/unit/sight/player_state), as a creature's kept health does
/// (`shown.health_told`), and the frame is
/// written, or held until the go of the caster's own round that names the unit is
/// written, so the client shows the number before the death it caused
/// (genesis_prime/unit/spell/strike). Another watcher's connection is not held: it is told
/// the news and the cast by two senders, which no order holds.
fn creature_news(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(
    when: !dict.has_key(entered.shown, unit_id),
    return: #(entered, []),
  )
  let updated = case news {
    unit_news.Health(health:, dead:) -> {
      let dead = shown.is_dead(health:, dead:)
      unit_state.State(
        ..unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: fn(picture) {
            let picture = case dead {
              True -> shown.with_alive(picture:, unit_id:, alive: False)
              False -> picture
            }
            shown.with_player_health(picture:, unit_id:, health:, dead:)
          },
        ),
        held_target: held_target.health_told(
          held: entered.held_target,
          unit_id:,
          dead:,
        ),
        creature_health: shown.health_told(
          healths: entered.creature_health,
          unit_id:,
          health:,
        ),
      )
    }
    unit_news.Died ->
      unit_state.State(
        ..unit_state.with_shown_unit_changed(
          entered:,
          unit_id:,
          change: fn(picture) {
            shown.with_alive(picture:, unit_id:, alive: False)
          },
        ),
        held_target: held_target.unit_gone(held: entered.held_target, unit_id:),
      )
    unit_news.CameBack
    | unit_news.DeathLogged
    | unit_news.CameBackLogged
    | unit_news.Appeared(..)
    | unit_news.CreatureAppeared(..)
    | unit_news.Removed
    | unit_news.CastStarted(..)
    | unit_news.CastWent(..)
    | unit_news.CastMissed(..)
    | unit_news.CastTicked(..)
    | unit_news.DrainLogged(..)
    | unit_news.CastTargetsRemoved(..)
    | unit_news.CastStackRemoved(..)
    | unit_news.CastFinished(..)
    | unit_news.CastInterrupted(..)
    | unit_news.CreatureMoved(..)
    | unit_news.CreaturePlaced(..)
    | unit_news.CreatureFaces(..)
    | unit_news.Targeting(..)
    | unit_news.Tagged(..)
    | unit_news.Threat(..)
    | unit_news.CombatState(..)
    | unit_news.Shield(..)
    | unit_news.CrowdControlApplied(..)
    | unit_news.CrowdControlEnded(..)
    | unit_news.CasterRestrictionApplied(..)
    | unit_news.CasterRestrictionEnded(..)
    | unit_news.UnitStateHeld(..)
    | unit_news.UnitStateEnded(..)
    | unit_news.InterruptArmor(..)
    | unit_news.Absorption(..)
    | unit_news.Level(..)
    | unit_news.Sheathed(..)
    | unit_news.PropertiesChanged(..)
    | unit_news.Stealth(..)
    | unit_news.LookChanged(..)
    | unit_news.TitleChanged(..)
    | unit_news.PvpFlags(..)
    | unit_news.BonesChanged(..)
    | unit_news.GuildChanged(..)
    | unit_news.GroupChanged(..)
    | unit_news.HeldCastEnded(..)
    | unit_news.HeldCastStarted(..)
    | unit_news.PetAppeared(..)
    | unit_news.FieldStood(..)
    | unit_news.FieldGone(..) -> entered
  }
  case strike.holds(strike: entered.strike, unit_id:) {
    True -> #(
      connection_casting.with_strike(
        entered: updated,
        strike: strike.hold(strike: entered.strike, unit_id:, news:),
      ),
      [],
    )
    False -> #(
      updated,
      connection_casting.creature_news_frames(entered:, unit_id:, news:),
    )
  }
}

/// A player's news of its own death that its viewer writes for a unit its client
/// shows: 0x88c with the dead bit clear for `CameBack`, which marks the unit alive
/// in the picture, and 0x247 of type 22 or 23 for `DeathLogged` and
/// `CameBackLogged`. Dropped for a unit not shown, and the type 22 entry too when the
/// player's combat log options hide the kind.
fn life_news(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(
    when: !dict.has_key(entered.shown, unit_id),
    return: #(entered, []),
  )
  case news {
    unit_news.CameBack -> #(
      unit_state.with_shown_unit_changed(
        entered:,
        unit_id:,
        change: fn(picture) {
          shown.with_alive(picture:, unit_id:, alive: True)
        },
      ),
      [
        out.Write(connection_frames.death_state_frame(unit_id:, dead: False)),
      ],
    )
    unit_news.DeathLogged -> #(
      entered,
      combat_log_options.written(
        options: entered.combat_log,
        kind: combat_log_options.death,
        unit_id:,
        own_unit_id: entered.unit_id,
        frame: connection_frames.combat_log_frame(unit_id:, died: True),
      ),
    )
    unit_news.CameBackLogged -> #(entered, [
      out.Write(connection_frames.combat_log_frame(unit_id:, died: False)),
    ])
    unit_news.Appeared(..)
    | unit_news.CreatureAppeared(..)
    | unit_news.Removed
    | unit_news.CastStarted(..)
    | unit_news.CastWent(..)
    | unit_news.CastMissed(..)
    | unit_news.CastTicked(..)
    | unit_news.DrainLogged(..)
    | unit_news.CastTargetsRemoved(..)
    | unit_news.CastStackRemoved(..)
    | unit_news.CastFinished(..)
    | unit_news.CastInterrupted(..)
    | unit_news.Health(..)
    | unit_news.Died
    | unit_news.CreatureMoved(..)
    | unit_news.CreaturePlaced(..)
    | unit_news.CreatureFaces(..)
    | unit_news.Targeting(..)
    | unit_news.Tagged(..)
    | unit_news.Threat(..)
    | unit_news.CombatState(..)
    | unit_news.Shield(..)
    | unit_news.CrowdControlApplied(..)
    | unit_news.CrowdControlEnded(..)
    | unit_news.CasterRestrictionApplied(..)
    | unit_news.CasterRestrictionEnded(..)
    | unit_news.UnitStateHeld(..)
    | unit_news.UnitStateEnded(..)
    | unit_news.InterruptArmor(..)
    | unit_news.Absorption(..)
    | unit_news.Level(..)
    | unit_news.Sheathed(..)
    | unit_news.PropertiesChanged(..)
    | unit_news.Stealth(..)
    | unit_news.LookChanged(..)
    | unit_news.TitleChanged(..)
    | unit_news.PvpFlags(..)
    | unit_news.BonesChanged(..)
    | unit_news.GuildChanged(..)
    | unit_news.GroupChanged(..)
    | unit_news.HeldCastEnded(..)
    | unit_news.HeldCastStarted(..)
    | unit_news.PetAppeared(..)
    | unit_news.FieldStood(..)
    | unit_news.FieldGone(..) -> #(entered, [])
  }
}

/// A frame about a cast, written only for a cast whose start this viewer wrote, which
/// it then forgets when `forgetting`, with any mark that the client holds it with no caster:
/// the client drops a message that names a cast it does not hold.
fn written_cast_frame(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  cast_id cast_id: Int,
  frame frame: Frame,
  forgetting forgetting: Bool,
) -> #(unit_state.State, List(Out)) {
  written_cast_frames(
    entered:,
    unit_settings:,
    now:,
    cast_id:,
    frames: [frame],
    forgetting:,
  )
}

/// The frames of a cast of the unit written in order, when this client was sent the cast's
/// start (`client_casts.is_written`: a cast an ally listed or one held with no caster gets
/// none of its caster's frames); the cast is forgotten after them when `forgetting`.
fn written_cast_frames(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  cast_id cast_id: Int,
  frames frames: List(Frame),
  forgetting forgetting: Bool,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(
    when: !client_casts.is_written(casts: entered.client_casts, cast_id:),
    return: #(entered, []),
  )
  let forgotten = case forgetting {
    True ->
      unit_state.State(
        ..entered,
        client_casts: client_casts.finished(
          casts: entered.client_casts,
          cast_id:,
          now_ms: now.monotonic_ms,
          hold_ms: unit_settings.ask_deadline_ms,
        ),
      )
    False -> entered
  }
  #(forgotten, list.map(frames, out.Write))
}

/// What a unit's removal gives the client and the cast rule, in the order they go out: the
/// frames written to the client (the finish of each cast, then the unit's 0x355), then what
/// the cast rule asks when the player's casts lose the unit.
pub type Removal {
  Removal(written: List(Out), ended: List(Out))
}

/// A unit removed from what the player's client shows: the unit and the casts it listed
/// are forgotten (`unit_forgotten`), the casts in `keeping` held with no caster instead of
/// finished (`casts_orphaned`), and, for a unit the client shows, each cast it was sent the
/// start of is finished before the unit's 0x355 (`finishes_of_forgotten_casts`), its field
/// units are removed between the two and the player's own casts are told the unit is gone
/// (`cast_loses_unit`). A unit not shown is only forgotten and writes nothing. The removal news and the map's `Gone` and `ObjectsUnseen`
/// end a unit through it: the first keeps the casts a held change keeps, the others none.
pub fn unit_removed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  unit_id unit_id: Int,
  keeping keeping: List(Int),
) -> #(unit_state.State, Removal) {
  let forgotten = unit_forgotten(entered:, unit_id:)
  use <- bool.guard(when: !on_client(entered:, unit_id:), return: #(
    forgotten,
    Removal(written: [], ended: []),
  ))
  let #(after, ended) =
    cast_loses_unit(
      entered: casts_orphaned(entered: forgotten, cast_ids: keeping),
      unit_settings:,
      now:,
      unit_id:,
    )
  // A creature's field units go before it, after the finish of the casts on them.
  let fields =
    dict.filter(entered.field_units, fn(_, creature) { creature == unit_id })
    |> dict.keys
    |> list.sort(int.compare)
    |> list.map(fn(field_id) {
      out.Write(unit_frame.unit_removed_frame(unit_id: field_id))
    })
  // Removing a rider's unit does not remove its mount (0x1403d9590).
  let mount = case ride_step.mount_shown(entered:, unit_id:) {
    Some(on) -> [out.Write(unit_frame.unit_removed_frame(unit_id: on.unit_id))]
    None -> []
  }
  #(
    after,
    Removal(
      written: list.flatten([
        finishes_of_forgotten_casts(entered:, unit_id:, keeping:),
        fields,
        mount,
        [out.Write(unit_frame.unit_removed_frame(unit_id:))],
      ]),
      ended:,
    ),
  )
}

/// Whether the player's client holds the unit: one its picture shows, or a plot's building.
/// A building counts so that the `ObjectsUnseen` of a replaced one is written.
fn on_client(entered entered: unit_state.State, unit_id unit_id: Int) -> Bool {
  dict.has_key(entered.shown, unit_id)
  || set.contains(entered.buildings, unit_id)
}

/// 0x7fe for each cast of the unit that this client was sent the start of and no
/// finish, in cast id order, written before the unit's 0x355: the client keeps a
/// cast that never gets its 0x7fe live (`cast.no_answer`), and a cast id used
/// again restarts it (`opcode.0x7ff`). A cast in `keeping` is not finished: the client
/// keeps a cast of a spell with propertyFlags 0x100 and its buff on another unit when
/// its caster's unit is removed (`cast.target_node_end`), and the player's connection
/// finishes it when the last change it holds from it ends
/// (genesis_prime/unit/life/landing).
fn finishes_of_forgotten_casts(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  keeping keeping: List(Int),
) -> List(Out) {
  client_casts.written_of_unit(casts: entered.client_casts, unit_id:)
  |> list.filter(fn(cast_id) { !list.contains(keeping, cast_id) })
  |> list.map(fn(cast_id) { out.Write(cast_frame.finished_frame(cast_id:)) })
}

/// The unit with the casts `cast_ids` marked as held by the client with no caster.
fn casts_orphaned(
  entered entered: unit_state.State,
  cast_ids cast_ids: List(Int),
) -> unit_state.State {
  unit_state.State(
    ..entered,
    client_casts: client_casts.orphaned(casts: entered.client_casts, cast_ids:),
  )
}

/// The unit's record with the casts its client may be given: the entries with a cast id
/// above 0 (`CreateCast 0x140561780` files cast id 0 as a pending cast, which makes the
/// client skip the rest of the list) and a caster that is not the viewer's own unit (the
/// viewer's own cast rule finished such a cast when it dropped its last node,
/// `proc.nodes_left`, and its client holds its casts itself). The client makes a cast whose
/// caster it does not know (`cast.unknown_caster`), so the entries of other players' casts
/// the unit holds stay beside its own. The cast in progress is kept only when an entry of
/// the unit's own holds it (`SetUnitCast 0x1404697a0` looks it up in the list).
fn casts_listed(
  unit unit: UnitCreatePlayer,
  caster_unit_id caster_unit_id: Int,
  viewer_unit_id viewer_unit_id: Int,
) -> UnitCreatePlayer {
  let casts =
    list.filter(unit.tail.casts, fn(cast) {
      cast.cast_id != 0 && cast.caster_unit_id != viewer_unit_id
    })
  let own =
    list.filter(casts, fn(cast) { cast.caster_unit_id == caster_unit_id })
  let cast_id = case
    list.any(own, fn(cast) { cast.cast_id == unit.tail.cast_id })
  {
    True -> unit.tail.cast_id
    False -> 0
  }
  UnitCreatePlayer(..unit, tail: UnitCreateTail(..unit.tail, casts:, cast_id:))
}

/// The casts the client holds after the create of the unit `unit_id` listed `listed`: an
/// entry of the unit's own cast is one its caster's frames end, and an entry of another
/// player's cast is borrowed from the unit (`client_casts`).
fn casts_recorded(
  casts casts: client_casts.Casts,
  tables tables: table_store.Tables,
  unit_id unit_id: Int,
  listed listed: List(UnitCreateCast),
) -> client_casts.Casts {
  list.fold(listed, casts, fn(casts, cast) {
    case cast.caster_unit_id == unit_id {
      True ->
        client_casts.written(
          casts:,
          cast_id: cast.cast_id,
          caster_unit_id: unit_id,
        )
      False ->
        client_casts.borrow(
          casts:,
          cast_id: cast.cast_id,
          ally_unit_id: unit_id,
          kept: kept_without_target(tables:, spell4_id: cast.spell4_id),
        )
    }
  })
}

/// Whether the client keeps a cast of Spell4 `spell4_id` that has no target left
/// (`cast_tick.keeps_without_target`), so the server writes its finish. A spell the tables
/// lack is none the client has either, so no finish is owed for it.
fn kept_without_target(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Bool {
  spell_plan.cast_method_of(tables:, spell4_id: Spell4Id(spell4_id))
  |> result.map(fn(method) { cast_tick.keeps_without_target(method:) })
  |> result.unwrap(False)
}

/// The creature's record with the casts its client was given: an entry of the list
/// stays only when the viewer was told its caster's start (`client_casts.is_written`). A
/// viewer not told of a cast is sent none of its 0x7fe, 0x7f9 or 0x811
/// (`written_cast_frames`), so the node of an entry for it would stay until the creature
/// leaves its sight (`cast.target_node_end`). The tail's cast id stays 0 and the viewer's
/// casts are not changed.
fn creature_casts_kept(
  unit unit: UnitCreateCreature,
  casts casts: client_casts.Casts,
) -> UnitCreateCreature {
  UnitCreateCreature(
    ..unit,
    tail: UnitCreateTail(
      ..unit.tail,
      casts: list.filter(unit.tail.casts, fn(cast) {
        client_casts.is_written(casts:, cast_id: cast.cast_id)
      }),
    ),
  )
}

/// The unit of the player's own record as another player is created with it: at
/// the place the player stands at now, with its health now as stat 0, so a dead
/// player is created dead (`0x140457bc5`), its shield now as stat 20
/// (`opcode.0x938`) and its Interrupt Armor as stat 21 while it is above 0
/// (`opcode.0x938.interrupt_armor`: the create's stat list sets it) and its absorption as
/// stat 22 while it is above 0 (`opcode.0x938`, `0x14064fb40`: the create's stat list sets
/// it), without its class resource, its Focus and its dash and sprint energy: the stat and the
/// ResourceMax property of the player's own 0x262, stat 1, stat 9 with properties 38 and 39,
/// and stat 2 with properties 9 and 16, are left out, since a 0x935 goes to the player alone
/// (`opcode.0x262.resource_stats`); property 5,
/// the Focus maximum, stays, a gear
/// property like the rest that 0x93a keeps current; stamped from the map's clock,
/// from the origin `Joined` carried (`map.server_time`). Its list holds the player's own
/// casts and the casts other players' casts hold on it (`held_changes.cast_views`), in the
/// order of `unit_casts.entries_of`.
fn appearance(
  entered entered: unit_state.State,
  now now: Now,
) -> UnitCreatePlayer {
  let unit =
    connection_frames.appearance_at(
      entered:,
      place: movement.place(entered.movement),
      now:,
    )
  let health = player_life.health(life: entered.life)
  let shield = player_life.shield(life: entered.life)
  let armor = player_life.interrupt_armor(life: entered.life)
  let absorption = player_life.absorption(life: entered.life)
  let slot = class_resource.slot(resources: entered.resources)
  let resource_stat = unit_fields.resource_stat_id(slot:)
  let focus_stat = unit_fields.resource_stat_id(slot: class_resource.focus_slot)
  let resource_max = unit_fields.resource_max_property(slot:)
  let dash_stat = unit_fields.resource_stat_id(slot: class_resource.dash_slot)
  let sprint_stat =
    unit_fields.resource_stat_id(slot: class_resource.sprint_slot)
  let energy_properties = [
    unit_properties.dash_maximum.value,
    unit_properties.dash_refill_multiplier.value,
    unit_properties.sprint_maximum.value,
    unit_properties.sprint_refill_multiplier.value,
  ]
  UnitCreatePlayer(
    ..unit,
    tail: UnitCreateTail(
      ..unit.tail,
      casts: unit_casts.entries_of(
        views: list.append(
          cast_state.views(cast: entered.cast, caster_unit_id: entered.unit_id),
          held_changes.cast_views(
            held: entered.held,
            holder_unit_id: entered.unit_id,
            now_ms: now.monotonic_ms,
          ),
        ),
        now_ms: now.monotonic_ms,
      ),
      cast_id: cast_state.current_cast_id(cast: entered.cast),
      stats: list.append(
        list.filter_map(unit.tail.stats, fn(stat) {
          case stat.stat_id {
            id if id == unit_fields.health_stat ->
              Ok(unit_fields.integer_stat(stat_id: id, value: health))
            id if id == unit_fields.shield_stat ->
              Ok(unit_fields.integer_stat(stat_id: id, value: shield))
            id
              if id == resource_stat
              || id == focus_stat
              || id == dash_stat
              || id == sprint_stat
            -> Error(Nil)
            _ -> Ok(stat)
          }
        }),
        list.flatten([
          stat_above_zero(
            stat_id: unit_fields.interrupt_armor_stat,
            value: armor,
          ),
          stat_above_zero(
            stat_id: unit_fields.absorption_stat,
            value: absorption,
          ),
        ]),
      ),
      properties: list.filter(unit.tail.properties, fn(property) {
        property.property_id != resource_max
        && !list.contains(energy_properties, property.property_id)
      }),
    ),
  )
}

/// The stat the create lists: `value` while it is above 0, and none at 0.
fn stat_above_zero(stat_id stat_id: Int, value value: Int) -> List(UnitStat) {
  case value > 0 {
    True -> [unit_fields.integer_stat(stat_id:, value:)]
    False -> []
  }
}

/// The unit with the player's viewers changed by `change`.
fn viewers_changed(
  entered entered: unit_state.State,
  change change: fn(Dict(UnitAddress, player_address.Viewer)) ->
    Dict(UnitAddress, player_address.Viewer),
) -> unit_state.State {
  unit_state.State(..entered, viewers: change(entered.viewers))
}

/// The addresses of the viewers that own the unit `unit_id`.
fn viewers_of_unit(
  viewers viewers: Dict(UnitAddress, player_address.Viewer),
  unit_id unit_id: Int,
) -> List(UnitAddress) {
  dict.to_list(viewers)
  |> list.filter_map(fn(viewer) {
    case { viewer.1 }.unit_id == unit_id {
      True -> Ok(viewer.0)
      False -> Error(Nil)
    }
  })
}

/// The unit with the creature `unit_id` holding the yaw its client shows now
/// (`unit_state.with_creatures_resolved`), then the picture changed by `change` at it and the
/// index of the creatures that face each unit following it (`unit_state.with_shown_unit_changed`).
fn creature_changed(
  entered entered: unit_state.State,
  now now: Now,
  unit_id unit_id: Int,
  change change: fn(shown.Picture) -> shown.Picture,
) -> unit_state.State {
  unit_state.with_shown_unit_changed(
    entered: unit_state.with_creatures_resolved(
      entered:,
      unit_ids: [unit_id],
      now_ms: now.monotonic_ms,
    ),
    unit_id:,
    change:,
  )
}

/// The shown unit holding the state a 0x87f gave under `instance_id`, and the 0x87f
/// written (opcode.0x87f).
fn control_applied(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  state state: CrowdControlState,
  instance_id instance_id: Int,
) -> #(unit_state.State, List(Out)) {
  let entered =
    unit_state.with_shown_unit_changed(entered:, unit_id:, change: fn(picture) {
      shown.with_held_applied(picture:, unit_id:, state:, instance_id:)
    })
  #(entered, [
    out.Write(cast_frame.control_applied_frame(unit_id:, state:, instance_id:)),
  ])
}

/// The shown unit no longer holding the instance `instance_id`, and the 0x880 written
/// (opcode.0x880).
fn control_ended(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  state state: CrowdControlState,
  cast_id cast_id: Int,
  instance_id instance_id: Int,
) -> #(unit_state.State, List(Out)) {
  let entered =
    unit_state.with_shown_unit_changed(entered:, unit_id:, change: fn(picture) {
      shown.with_held_ended(picture:, unit_id:, instance_id:)
    })
  #(entered, [
    out.Write(cast_frame.control_ended_frame(
      unit_id:,
      state:,
      cast_id:,
      instance_id:,
    )),
  ])
}

/// The unit with the objects `change` inserts into the units its client shows: an object has no
/// face, so the index of the creatures that face each unit is as it was.
fn objects_shown(
  entered entered: unit_state.State,
  change change: fn(shown.Picture) -> shown.Picture,
) -> unit_state.State {
  unit_state.State(..entered, shown: change(entered.shown))
}

/// The unit no longer showing the unit, the casts of it forgotten (the client is
/// written their finish before the unit's 0x355, `finishes_of_forgotten_casts`), the casts
/// it listed no longer held for it (`client_casts.unit_forgotten`), what the cast rule keeps
/// as on it dropped (`cast_tick.unit_forgotten`), the news held for it dropped and the player's target cleared when it is the unit (`held_target.unit_gone`).
fn unit_forgotten(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> unit_state.State {
  unit_state.State(
    ..unit_state.with_shown_unit_changed(
      entered:,
      unit_id:,
      change: dict.delete(_, unit_id),
    ),
    creature_health: dict.delete(entered.creature_health, unit_id),
    cast: cast_tick.unit_forgotten(cast: entered.cast, unit_id:),
    buildings: set.delete(entered.buildings, unit_id),
    rides_shown: dict.delete(entered.rides_shown, unit_id),
    platforms: dict.delete(entered.platforms, unit_id),
    field_units: dict.filter(entered.field_units, fn(_, creature) {
      creature != unit_id
    }),
    client_casts: client_casts.unit_forgotten(
      casts: entered.client_casts,
      unit_id:,
    ),
    strike: strike.forget(strike: entered.strike, unit_id:),
    held_target: held_target.unit_gone(held: entered.held_target, unit_id:),
  )
}

/// The player's casts told that a unit its client no longer shows is gone, so
/// their nodes on it end and its fields let go of it (`cast.unit_lost`).
fn cast_loses_unit(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  unit_id unit_id: Int,
) -> #(unit_state.State, List(Out)) {
  connection_casting.cast_carried(
    entered:,
    unit_settings:,
    now:,
    taken: cast.unit_lost(
      cast: entered.cast,
      unit_id:,
      now_ms: now.monotonic_ms,
    ),
  )
}

/// The unit with the unit `unit_id` marked gone, so a 0x262 of it that lands after the map's
/// `Gone` writes nothing.
fn marked_gone(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> unit_state.State {
  unit_state.State(..entered, gone: set.insert(entered.gone, unit_id))
}
