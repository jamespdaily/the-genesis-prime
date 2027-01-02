//// The sweep: a bot per class casts each ability of its bag once and lists the server's answer.
////
//// ```
//// expectation (raw rows) ─▶ press (0x9a) ─▶ frames, stamped ─▶ answer ─▶ Row ─▶ gate lines
////                                      frames to the wait's end ─▶ reach ──┘
//// ```

import bots/bot_frames
import bots/game_client
import bots/sitting_bot/cast_checks
import bots/sitting_bot/effects
import bots/spell_sweep/answer.{type Answer, type Timed, Timed}
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/flag.{type Flag}
import bots/spell_sweep/gate
import bots/spell_sweep/tier_pass
import genesis_prime/data/gap
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_remove
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/shared/spell/target_mechanic
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// One ability's result: the answer to its first press, how long its cast took from start to
/// finish when it started one, the answer to a second press made inside its cooldown, and for
/// a Targeted ability the answer to a press with no target. `tier` is 1 for the ability's own
/// row and 2 to 9 for a tier row, whose `expected` is the tier's Spell4 row; `crash` holds the
/// error-level log lines written from the press before to the end of its wait. `answer` is
/// read from the reply window, `reach` from everything up to the end of the wait.
/// `pressed_again` says the row is that of a second press, made after a refusal for Actuators.
pub type Row {
  Row(
    expected: Expected,
    tier: Int,
    crash: List(String),
    answer: Answer,
    cast_span_ms: Option(Int),
    second_press: Option(Answer),
    without_target: Option(Answer),
    scene: PressScene,
    placed: Option(Placed),
    reach: answer.Reach,
    pressed_again: Bool,
  )
}

/// What a press placed on the ground sent and started: the point, where the character stood,
/// and the position each cast start the press raised carried.
pub type Placed {
  Placed(
    point: #(Float, Float, Float),
    caster: #(Float, Float, Float),
    starts: List(#(Float, Float, Float)),
  )
}

/// What the frames the bot has read hold of the creature, the character and the ally at a
/// press: whether the creature stands alive, whether it is in a fight, where it and the
/// character stand, as the client's own unit table would place them (`game_client.observe`),
/// and whether the character is grouped with its ally.
pub type PressScene {
  PressScene(
    creature_alive: Bool,
    creature_fighting: Bool,
    caster: #(Float, Float, Float),
    creature: #(Float, Float, Float),
    ally_grouped: Bool,
  )
}

/// The grouped ally the sweep's player stands with: its unit, its character, and how it reads
/// what the server wrote to it, with the bytes it read beyond the last frame.
pub type Mate {
  Mate(
    unit_id: Int,
    character_id: Int,
    read: fn(BitArray) -> #(List(Frame), BitArray),
    have: BitArray,
  )
}

/// How far apart the bot reads the server's frames while it waits for an answer, in
/// milliseconds.
pub const step_ms = 50

/// The time added to the longest cast time and cooldown of a class in the wait between presses.
pub const wait_margin_ms = 1000

/// The player the sweep presses for: its connection, the frames of its entry, the unit id of
/// the creature the Targeted abilities are pressed at, the id of the character (to play it again), how it reads what the server wrote,
/// how it lets time pass, the error-level log lines written since it was last asked, and the
/// grouped ally it stands with, if any.
pub type Seat {
  Seat(
    game: game_client.Game,
    entry: List(Frame),
    creature: Int,
    character_id: Int,
    read: fn(BitArray) -> #(List(Frame), BitArray),
    advance: fn(Int) -> Nil,
    crashes: fn() -> List(String),
    mate: Option(Mate),
  )
}

/// What a sweep did: a row for each ability, the Spell4 id of each press it sent in order, the
/// bytes read beyond the last frame, and the error-level log lines written while the bot played
/// the character again and saved the tiers of a pass, which belong to no ability's row.
pub type Sweep {
  Sweep(
    rows: List(Row),
    pressed: List(Int),
    have: BitArray,
    outside: List(String),
  )
}

/// How many bag slots the seat's entry holds: the abilities and the innate.
pub fn bag_slots(entry entry: List(Frame)) -> Int {
  let held = game_client.loadout_in(frames: entry)
  list.length(held.abilities)
  + case held.innate {
    Some(_) -> 1
    None -> 0
  }
}

/// How long the bot waits after a press before the next, in milliseconds: the longest cast
/// time, channel, threshold and cooldown of the class's raw rows and a margin.
pub fn wait_ms(abilities abilities: List(Expected)) -> Int {
  expect.recovery_ms(abilities:) + wait_margin_ms
}

/// What the bot knows while it sweeps: its own unit id, the bytes it has read beyond the last frame, what the
/// server has told it, its clock, the next client cast id and the presses it has sent.
type Bot {
  Bot(
    seat: Seat,
    player: Int,
    creature_alive: Bool,
    creature_fighting: Bool,
    others: game_client.Others,
    have: BitArray,
    book: effects.Book,
    now_ms: Int,
    next_cast_id: Int,
    pressed: List(Int),
    wait_ms: Int,
    crash: List(String),
    mate_have: BitArray,
    grouped: Bool,
    log: List(Timed),
    summoned: List(Int),
  )
}

/// A press and what it gave: the answer, the effects and the frames it read, the point a
/// Ground ability was placed at, the bot's time when it was sent, its client cast id and the
/// bot after it.
type Pressed {
  Pressed(
    bot: Bot,
    answer: Answer,
    seen: List(Timed),
    frames: List(Frame),
    point: #(Float, Float, Float),
    sent_ms: Int,
    client_cast_id: Int,
  )
}

/// Presses each ability of the class once, and the second press of those that hold a cooldown.
/// A Ground ability is placed where the creature stands. A Targeted ability is pressed last, at the
/// creature (at the ally when its rows pass only a friendly unit), after a press with no target; an ability that holds a cast open (a threshold) is
/// pressed after all the others, so what it leaves open refuses no other; an ability that gives
/// Spell Surge is pressed last of all, so no other press is swapped to its alternate. Then each
/// pass of tier rows is bought through the ability builder's save (`bought`) and its rows are
/// pressed the same way.
pub fn sweep(
  seat seat: Seat,
  have have: BitArray,
  abilities abilities: List(Expected),
  passes passes: List(List(#(tier_pass.Item, Expected))),
) -> Sweep {
  let bot =
    Bot(
      seat:,
      player: game_client.unit_create_player_in(frames: seat.entry).unit_id,
      creature_alive: True,
      creature_fighting: False,
      others: list.fold(seat.entry, dict.new(), fn(others, frame) {
        game_client.observe(others:, frame:)
      }),
      have:,
      book: effects.new_book(),
      now_ms: 0,
      next_cast_id: 1,
      pressed: [],
      wait_ms: wait_ms(abilities:),
      crash: [],
      mate_have: case seat.mate {
        Some(mate) -> mate.have
        None -> <<>>
      },
      grouped: grouped_after(
        grouped: False,
        mate: seat.mate,
        frames: seat.entry,
      ),
      log: [],
      summoned: [],
    )
  // Lines the node wrote before the first press belong to no row: the read that turns the
  // bot to the creature takes them, and they are dropped.
  let bot = Bot(..faced_the_creature(bot:), crash: [])
  let #(bot, first) =
    pressed_in_order(bot:, rows: list.map(abilities, fn(row) { #(row, 1) }))
  let #(bot, tiers, _, outside) =
    list.fold(passes, #(bot, [], [], []), fn(state, pass) {
      let #(bot, done, previous, outside) = state
      let items = list.map(pass, fn(entry) { entry.0 })
      let set_up = bought(bot: relogged(bot:), previous:, items:)
      // What the node logged while the bot played again and saved belongs to no ability: the
      // lines are read by now, so none goes to the first press of the pass.
      let bot =
        Bot(
          ..set_up,
          crash: [],
          wait_ms: wait_ms(abilities: list.map(pass, fn(entry) { entry.1 })),
        )
      // The creature walks home and every cooldown ends before the first press of the pass.
      let bot = waited(bot:)
      let #(bot, rows) =
        pressed_in_order(
          bot:,
          rows: list.map(pass, fn(entry) { #(entry.1, { entry.0 }.tier) }),
        )
      #(bot, list.append(done, rows), items, list.append(outside, set_up.crash))
    })
  Sweep(
    rows: list.append(first, tiers),
    pressed: list.reverse(bot.pressed),
    have: bot.have,
    outside:,
  )
}

/// The rows, each with its tier, pressed in the order the doc of `sweep` gives, and the rows in
/// the order they were given.
fn pressed_in_order(
  bot bot: Bot,
  rows rows: List(#(Expected, Int)),
) -> #(Bot, List(Row)) {
  let numbered = list.index_map(rows, fn(row, index) { #(index, row) })
  let #(surging, numbered) =
    list.partition(numbered, fn(entry) { { entry.1.0 }.surges })
  let #(held, free) =
    list.partition(numbered, fn(entry) { { entry.1.0 }.threshold_ms > 0 })
  let #(targeted, others) =
    list.partition(free, fn(entry) {
      { entry.1.0 }.kind == target_mechanic.Targeted
    })
  let #(bot, done) =
    list.fold(
      list.flatten([others, targeted, held, surging]),
      #(bot, []),
      fn(state, entry) {
        let #(bot, done) = state
        let #(bot, row) =
          row_with_its_resource(bot:, row: entry.1.0, tier: entry.1.1)
        // A line written while the bot waits for the creature to return belongs to the row
        // pressed next, which is this one: the wait comes just before its press.
        #(Bot(..ally_drained(bot:), crash: []), [
          #(entry.0, Row(..row, crash: bot.crash)),
          ..done
        ])
      },
    )
  #(
    bot,
    list.sort(done, by: fn(a, b) { int.compare(a.0, b.0) })
      |> list.map(fn(entry) { entry.1 }),
  )
}

/// The refusal of a cost in the Medic's Actuators: 50 + slot 5, the last of the class slots
/// that name them, which no other class's vital reaches. A Medic gets none back in a fight,
/// and the creature stays in one with a character 2 m from it, so a press after the one that
/// spent them all would read the scene and not the spell.
const short_of_actuators = 55

/// The row of `row_of`, made again after the bot played the character again, which enters
/// with the Actuators full (`class_resource`), when its press was refused for them.
fn row_with_its_resource(
  bot bot: Bot,
  row row: Expected,
  tier tier: Int,
) -> #(Bot, Row) {
  let #(bot, pressed) = row_of(bot: awaited_the_creature(bot:), row:, tier:)
  case pressed.answer {
    answer.Refused(result:) if result == short_of_actuators -> {
      let #(bot, again) = row_of(bot: relogged(bot:), row:, tier:)
      #(bot, Row(..again, pressed_again: True))
    }
    _ -> #(bot, pressed)
  }
}

/// The bot after it read what the server has written to its ally, so that connection never
/// fills. Once a press is enough: the sweep judges none of it.
fn ally_drained(bot bot: Bot) -> Bot {
  case bot.seat.mate {
    Some(mate) -> Bot(..bot, mate_have: mate.read(bot.mate_have).1)
    None -> bot
  }
}

/// The bot after it camped and played the same character again (`game_client.camp_and_play`), as
/// the client does: the server refuses the ability builder's save while the player is in combat,
/// and the creature the earlier presses fought leaves the fight only when its target goes out of
/// sight, as a camped player does. The entry's frames are the bot's new seat. The world entry
/// ends before the map shows the creature, so the bot waits for it to be created (a creature the
/// earlier presses killed is created when it returns), then turns to it again.
fn relogged(bot bot: Bot) -> Bot {
  let #(entry, have) =
    game_client.camp_and_play(
      game: bot.seat.game,
      have: bot.have,
      character_id: bot.seat.character_id,
    )
  // The group service writes the group again to a member that returns, from a process of its
  // own, so the entry may end before it.
  let #(entry, have) = case bot.seat.mate {
    Some(_) -> with_group(game: bot.seat.game, entry:, have:)
    None -> #(entry, have)
  }
  let bot =
    Bot(
      ..bot,
      seat: Seat(..bot.seat, entry:),
      have:,
      player: game_client.unit_create_player_in(frames: entry).unit_id,
      creature_alive: game_client.alive_after(
        alive: False,
        unit_id: bot.seat.creature,
        frames: entry,
      ),
      creature_fighting: False,
      others: list.fold(entry, dict.new(), fn(others, frame) {
        game_client.observe(others:, frame:)
      }),
      book: effects.new_book(),
      grouped: grouped_after(grouped: False, mate: bot.seat.mate, frames: entry),
    )
  faced_the_creature(bot: awaited_the_creature(bot:))
}

/// The entry's frames and the bytes beyond, read on until the group is written (0x427).
fn with_group(
  game game: game_client.Game,
  entry entry: List(Frame),
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  let joined = fn(frames: List(Frame)) {
    list.any(frames, fn(frame) { frame.message_id == group_join.message_id })
  }
  case joined(entry) {
    True -> #(entry, have)
    False -> {
      let #(more, have) = game_client.read_until(game:, have:, found: joined)
      #(list.append(entry, more), have)
    }
  }
}

/// Whether the player is grouped with its ally after the frames. With no ally, never.
fn grouped_after(
  grouped grouped: Bool,
  mate mate: Option(Mate),
  frames frames: List(Frame),
) -> Bool {
  case mate {
    None -> False
    Some(Mate(character_id:, ..)) ->
      list.fold(frames, grouped, fn(grouped, frame) {
        grouped_by(grouped:, character_id:, frame:)
      })
  }
}

/// Whether the player is grouped with the character `character_id` after the frame: its group
/// written with that member (0x427) says so, and leaving the group (0x42d) or the member's
/// removal (0x450) ends it.
fn grouped_by(
  grouped grouped: Bool,
  character_id character_id: Int,
  frame frame: Frame,
) -> Bool {
  case frame.message_id {
    id if id == group_join.message_id ->
      bot_frames.decoded([frame], id, group_join.decode)
      |> list.any(fn(joined) {
        list.any(joined.group.members, fn(member) {
          member.character_id == character_id
        })
      })
    id if id == group_left.message_id -> False
    id if id == group_remove.message_id ->
      grouped
      && !{
        bot_frames.decoded([frame], id, group_remove.decode)
        |> list.any(fn(removed) { removed.character_id == character_id })
      }
    _ -> grouped
  }
}

/// The bot after the ability builder's save that holds the items' tiers, and no tier of the
/// items of the pass before (`previous`) that this pass does not hold: the points are judged on
/// the tiers a save leaves. The save is the bar the entry gave, unchanged. A save the server
/// refuses stops the bot, naming the result.
fn bought(
  bot bot: Bot,
  previous previous: List(tier_pass.Item),
  items items: List(tier_pass.Item),
) -> Bot {
  let changes =
    list.append(
      list.map(items, fn(item) { #(item.base.value, item.tier) }),
      list.filter_map(previous, fn(item) {
        case list.any(items, fn(held) { held.base == item.base }) {
          True -> Error(Nil)
          False -> Ok(#(item.base.value, 1))
        }
      }),
    )
  assert list.length(changes) <= 31
    as "a save carries at most 31 tier edits (5 bits)"
  game_client.save_tiers(
    game: bot.seat.game,
    bar: game_client.bar_in(frames: bot.seat.entry),
    changes:,
    amp_ids: [],
  )
  let #(bot, frames, _) = read_frames(bot: ticked(bot:, ms: step_ms))
  case game_client.action_set_results_in(frames:) {
    [1] -> bot
    results ->
      panic as {
        "the server accepted the tier save of "
        <> int.to_string(list.length(changes))
        <> " edits, answered "
        <> string.join(list.map(results, int.to_string), ",")
      }
  }
}

/// One ability pressed as its kind says, with the wait after it.
fn row_of(bot bot: Bot, row row: Expected, tier tier: Int) -> #(Bot, Row) {
  case row.kind {
    target_mechanic.Targeted -> {
      let bag_index = bag_index_of(bot:, row:)
      let Pressed(bot:, answer: bare, ..) =
        press(bot:, row:, bag_index:, target: 0)
      let bot = waited(bot:)
      // A spell whose rows pass a friendly unit and no hostile one is pressed at the ally.
      let selected = case row.at_ally, bot.seat.mate {
        True, Some(mate) -> mate.unit_id
        True, None | False, _ -> bot.seat.creature
      }
      game_client.set_target(game: bot.seat.game, unit_id: selected)
      let bot = unread(bot:)
      let scene = scene_of(bot:)
      let target =
        game_client.picked_target(kind: row.kind, caster: bot.player, selected:)
      let first_press = press(bot:, row:, bag_index:, target:)
      let Pressed(bot:, answer: first, seen:, client_cast_id: sent_cast_id, ..) =
        first_press
      let bot = released(bot:, after: first_press, row:, bag_index:, target:)
      let bot = waited(bot:)
      let #(bot, reach) = reached(bot:, row:, client_cast_id: sent_cast_id)
      // The presses that follow are made with the creature selected, as before this one.
      game_client.set_target(game: bot.seat.game, unit_id: bot.seat.creature)
      #(
        bot,
        Row(
          expected: row,
          tier:,
          crash: [],
          answer: first,
          cast_span_ms: answer.span_ms(
            seen:,
            client_cast_id: sent_cast_id,
            spell4_id: row.spell4_id,
          ),
          second_press: None,
          without_target: Some(bare),
          scene:,
          placed: None,
          reach:,
          pressed_again: False,
        ),
      )
    }
    target_mechanic.Caster
    | target_mechanic.Ground
    | target_mechanic.Unread(..) -> {
      let bot = unread(bot:)
      let scene = scene_of(bot:)
      let bag_index = bag_index_of(bot:, row:)
      let target = picked(bot:, row:)
      let first_press =
        press_again_after_a_cooldown(bot:, row:, bag_index:, target:)
      let Pressed(
        bot:,
        answer: first,
        seen:,
        sent_ms:,
        client_cast_id: sent_cast_id,
        ..,
      ) = first_press
      let #(bot, second) =
        second_press_of(bot:, row:, bag_index:, target:, first:, sent_ms:)
      let bot = released(bot:, after: first_press, row:, bag_index:, target:)
      let bot = waited(bot:)
      let #(bot, placed) =
        placed_of(bot:, row:, after: first_press, caster: scene.caster)
      let #(bot, reach) = reached(bot:, row:, client_cast_id: sent_cast_id)
      #(
        bot,
        Row(
          expected: row,
          tier:,
          crash: [],
          answer: first,
          cast_span_ms: answer.span_ms(
            seen:,
            client_cast_id: sent_cast_id,
            spell4_id: row.spell4_id,
          ),
          second_press: second,
          without_target: None,
          scene:,
          placed:,
          reach:,
          pressed_again: False,
        ),
      )
    }
  }
}

/// The bot with nothing read for the press that follows: what the server has written is read
/// first, so none of it counts for that press.
fn unread(bot bot: Bot) -> Bot {
  let #(bot, _) = read_now(bot:)
  Bot(..bot, log: [], summoned: [])
}

/// What the press reached, from everything read since the press to the end of its wait.
fn reached(
  bot bot: Bot,
  row row: Expected,
  client_cast_id client_cast_id: Int,
) -> #(Bot, answer.Reach) {
  let #(bot, _) = read_now(bot:)
  let units =
    answer.Units(
      caster: bot.player,
      ally: option.map(bot.seat.mate, fn(mate) { mate.unit_id }),
      foe: bot.seat.creature,
    )
  #(
    bot,
    answer.reach(
      units:,
      client_cast_id:,
      spell4_id: row.spell4_id,
      seen: bot.log,
      summoned: bot.summoned,
    ),
  )
}

/// The press, and once more after the wait when a cooldown of an earlier ability refused it
/// (14, 15, 16) or a cast of an earlier ability was still under way (13).
fn press_again_after_a_cooldown(
  bot bot: Bot,
  row row: Expected,
  bag_index bag_index: Int,
  target target: Int,
) -> Pressed {
  let first = press(bot:, row:, bag_index:, target:)
  case first.answer {
    answer.Refused(result: 13)
    | answer.Refused(result: 14)
    | answer.Refused(result: 15)
    | answer.Refused(result: 16) ->
      press(bot: waited(bot: first.bot), row:, bag_index:, target:)
    _ -> first
  }
}

/// The second press of an ability whose table holds a cooldown over the queue window, made
/// `expect.second_press_by_ms` after the first press (the first read of the answer ends before
/// that, or the press goes at once).
fn second_press_of(
  bot bot: Bot,
  row row: Expected,
  bag_index bag_index: Int,
  target target: Int,
  first first: Answer,
  sent_ms sent_ms: Int,
) -> #(Bot, Option(Answer)) {
  case row.second_press, first {
    Some(_), answer.Cast(..)
    | Some(_), answer.Confirmed(..)
    | Some(_), answer.NoTargetInReach
    -> {
      let bot =
        ticked(
          bot:,
          ms: int.max(0, sent_ms + expect.second_press_by_ms - bot.now_ms),
        )
      let Pressed(bot:, answer: second, ..) =
        press(bot:, row:, bag_index:, target:)
      #(bot, Some(second))
    }
    _, _ -> #(bot, None)
  }
}

/// The key of a charge-and-release ability comes up (0x4db, held 0, the message the client's
/// default setting sends for a key's release): the held cast fires its charged stage and ends, so the next press is not
/// refused as a cast under way (13). When the server refuses that release (the charged stage
/// costs a resource the bot does not hold: a 0x7fc with client cast id 0), the threshold stays
/// open, and the bot sends 0x801 for the press's server cast id to end it. A gap: whether the
/// client sends 0x801 after a refused release is not read, and the server's cast stays open
/// without it (`gaps`). Any other ability is left as it is.
fn released(
  bot bot: Bot,
  after press: Pressed,
  row row: Expected,
  bag_index bag_index: Int,
  target target: Int,
) -> Bot {
  case row.threshold_ms > 0 {
    False -> bot
    True -> {
      game_client.hold_ability(
        game: bot.seat.game,
        bag_index:,
        target:,
        held: 0,
      )
      let #(bot, told) = read_now(bot: ticked(bot:, ms: step_ms))
      let release_refused =
        list.any(told, fn(timed) {
          case timed.effect {
            effects.PressRefused(client_cast_id: 0, ..) -> True
            _ -> False
          }
        })
      let opened =
        answer.confirmed_start(
          seen: press.seen,
          client_cast_id: press.client_cast_id,
        )
      case release_refused, opened {
        True, Ok(#(cast_id, _)) -> {
          game_client.cancel_threshold(game: bot.seat.game, cast_id:)
          let #(bot, _) = read_now(bot: ticked(bot:, ms: step_ms))
          bot
        }
        _, _ -> bot
      }
    }
  }
}

/// The point a Ground ability's press was placed at and where the casts it started stand,
/// `None` for any other kind. It reads the server once more: a field the cast starts later
/// than the answer is written by the end of the wait.
fn placed_of(
  bot bot: Bot,
  row row: Expected,
  after press: Pressed,
  caster caster: #(Float, Float, Float),
) -> #(Bot, Option(Placed)) {
  case row.kind {
    target_mechanic.Ground -> {
      let #(bot, later, _) = read_frames(bot:)
      let starts =
        game_client.cast_starts_in(
          frames: list.append(press.frames, later),
          client_cast_id: press.client_cast_id,
          spell4_id: row.spell4_id,
          caster_unit_id: bot.player,
        )
      #(bot, Some(Placed(point: press.point, caster:, starts:)))
    }
    target_mechanic.Caster
    | target_mechanic.Targeted
    | target_mechanic.Unread(..) -> #(bot, None)
  }
}

/// The scene at a press, from the frames the bot has read: the creature's life and fight and
/// where the character and the creature stand.
fn scene_of(bot bot: Bot) -> PressScene {
  let place = fn(unit_id: Int) {
    case dict.get(bot.others, unit_id) {
      Ok(there) -> there
      Error(Nil) ->
        panic as "the frames the bot has read place the character and the creature"
    }
  }
  PressScene(
    creature_alive: bot.creature_alive,
    creature_fighting: bot.creature_fighting,
    caster: place(bot.player),
    creature: place(bot.seat.creature),
    ally_grouped: bot.grouped,
  )
}

/// The target the client names in the ability's press (`game_client.picked_target`): for a
/// Caster-kind ability the bot's own unit id.
fn picked(bot bot: Bot, row row: Expected) -> Int {
  game_client.picked_target(
    kind: row.kind,
    caster: bot.player,
    selected: bot.seat.creature,
  )
}

/// How often the bot looks for the creature that died, and how long it waits for it, in
/// milliseconds on the sweep's clock.
const creature_check_ms = 1000

const creature_return_ms = 600_000

/// The bot after the wait for the creature to stand alive again, when an earlier press killed
/// it: the server brings it back after its respawn time, and a press made while it is dead
/// finds no creature in the strike's reach for a reason that is not the ability's.
///
/// The server is read first: the wait between presses reads nothing, and a tick of an earlier
/// ability can kill the creature inside it.
fn awaited_the_creature(bot bot: Bot) -> Bot {
  let #(bot, _) = read_now(bot:)
  await_creature(bot:, waited_ms: 0)
}

fn await_creature(bot bot: Bot, waited_ms waited_ms: Int) -> Bot {
  case bot.creature_alive {
    True -> bot
    False -> {
      assert waited_ms < creature_return_ms
        as "the creature the sweep presses at came back within its respawn wait"
      let #(bot, _) = read_now(bot: ticked(bot:, ms: creature_check_ms))
      await_creature(bot:, waited_ms: waited_ms + creature_check_ms)
    }
  }
}

/// The bot turned to the creature the Targeted abilities are pressed at, before any press: the
/// server aims an ability's hit shape from the caster's facing. That the bot faces the creature
/// is the server's own choice of scene, marked as a guess: the client sets no facing for a
/// Caster-kind spell. The bot stands on the creature's side of the ring and the creature stands
/// where its entry placed it.
fn faced_the_creature(bot bot: Bot) -> Bot {
  let player =
    game_client.placed_at(game_client.unit_create_player_in(
      frames: bot.seat.entry,
    ))
  let there = case dict.get(bot.others, bot.seat.creature) {
    Ok(there) -> there
    Error(Nil) -> panic as "the frames create the creature the sweep presses at"
  }
  let bot = ticked(bot:, ms: step_ms)
  game_client.face(
    game: bot.seat.game,
    yaw: game_client.yaw_toward(from: #(player.0, player.2), target: #(
      there.0,
      there.2,
    )),
    clock: bot.now_ms,
  )
  let #(bot, _) = read_now(bot:)
  bot
}

/// The slot of the ability among the abilities and the innate the entry's 0x0111 messages hold:
/// the index a press names (opcode.0x9a).
fn bag_index_of(bot bot: Bot, row row: Expected) -> Int {
  case
    game_client.bag_index_of_ability(
      frames: bot.seat.entry,
      spell4_base_id: row.spell4_base_id,
    )
  {
    Ok(bag_index) -> bag_index
    Error(Nil) ->
      panic as "the entry's ability bag holds each ability of the class"
  }
}

/// The bot after the wait between presses, in which every cooldown of the class ends.
fn waited(bot bot: Bot) -> Bot {
  ticked(bot:, ms: bot.wait_ms)
}

/// The bot after the server's clock moved on by `ms`; what the server wrote meanwhile is read
/// by the next read.
fn ticked(bot bot: Bot, ms ms: Int) -> Bot {
  bot.seat.advance(ms)
  Bot(..bot, now_ms: bot.now_ms + ms)
}

/// Sends the press and reads the server in steps of `step_ms` until the answer is whole or the
/// reply window ends.
fn press(
  bot bot: Bot,
  row row: Expected,
  bag_index bag_index: Int,
  target target: Int,
) -> Pressed {
  let client_cast_id = bot.next_cast_id
  let point = case row.kind {
    target_mechanic.Ground -> scene_of(bot:).creature
    target_mechanic.Caster
    | target_mechanic.Targeted
    | target_mechanic.Unread(..) -> #(0.0, 0.0, 0.0)
  }
  let #(message_id, body) =
    game_client.press_message(
      kind: row.kind,
      client_cast_id:,
      bag_index:,
      target:,
      point:,
    )
  game_client.send_world(game: bot.seat.game, message_id:, body:)
  let sent_ms = bot.now_ms
  let bot =
    Bot(..bot, next_cast_id: client_cast_id + 1, pressed: [
      row.spell4_id,
      ..bot.pressed
    ])
  watch(
    Pressed(
      bot:,
      answer: answer.NoAnswer,
      seen: [],
      frames: [],
      point:,
      sent_ms:,
      client_cast_id:,
    ),
    spell4_id: row.spell4_id,
  )
}

fn watch(pressed pressed: Pressed, spell4_id spell4_id: Int) -> Pressed {
  let pressed = read_on(pressed:)
  let heard =
    answer.classify(
      client_cast_id: pressed.client_cast_id,
      spell4_id:,
      sent_ms: pressed.sent_ms,
      seen: pressed.seen,
    )
  let pressed = Pressed(..pressed, answer: heard)
  case
    answer.complete(answer: heard)
    || pressed.bot.now_ms + step_ms
    >= cast_checks.window_ends_ms(sent_ms: pressed.sent_ms)
  {
    True -> settled(pressed, spell4_id:)
    False ->
      watch(
        Pressed(..pressed, bot: ticked(bot: pressed.bot, ms: step_ms)),
        spell4_id:,
      )
  }
}

/// The press with what the server has written to the bot now added to what it read.
fn read_on(pressed pressed: Pressed) -> Pressed {
  let #(bot, frames, told) = read_frames(bot: pressed.bot)
  Pressed(
    ..pressed,
    bot:,
    seen: list.append(pressed.seen, told),
    frames: list.append(pressed.frames, frames),
  )
}

/// The press, read on after a first go until the cast's finish (0x7fe) is read or the reply
/// window ends: a cast with a cast time goes first at its press and again at its cast time, and
/// a cast time is measured to the last go.
fn settled(pressed pressed: Pressed, spell4_id spell4_id: Int) -> Pressed {
  let went = case pressed.answer {
    answer.NoTargetInReach | answer.Confirmed(went: True) -> True
    _ -> False
  }
  case
    went
    && !answer.finished(
      seen: pressed.seen,
      client_cast_id: pressed.client_cast_id,
      spell4_id:,
    )
    && pressed.bot.now_ms + step_ms
    < cast_checks.window_ends_ms(sent_ms: pressed.sent_ms)
  {
    False -> pressed
    True ->
      settled(
        read_on(
          pressed: Pressed(
            ..pressed,
            bot: ticked(bot: pressed.bot, ms: step_ms),
          ),
        ),
        spell4_id:,
      )
  }
}

/// What the server has written to the bot now, each message stamped with the bot's clock.
fn read_now(bot bot: Bot) -> #(Bot, List(Timed)) {
  let #(bot, _, told) = read_frames(bot:)
  #(bot, told)
}

/// The frames the server has written to the bot now, and what the bot made of them.
fn read_frames(bot bot: Bot) -> #(Bot, List(Frame), List(Timed)) {
  let #(frames, have) = bot.seat.read(bot.have)
  let summoned =
    list.filter_map(frames, fn(frame) {
      case frame.message_id {
        0x0262 ->
          case game_client.created_unit(body: frame.body) {
            Ok(game_client.PetCreated(unit:))
              if unit.owner_unit_id == bot.player
            -> Ok(unit.unit_id)
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  let crash = list.append(bot.crash, bot.seat.crashes())
  let #(book, told) =
    list.fold(frames, #(bot.book, []), fn(state, frame) {
      let #(book, told) = effects.read(book: state.0, frame:)
      #(book, list.append(state.1, told))
    })
  let alive =
    game_client.alive_after(
      alive: bot.creature_alive,
      unit_id: bot.seat.creature,
      frames:,
    )
  let timed = list.map(told, fn(effect) { Timed(at_ms: bot.now_ms, effect:) })
  #(
    Bot(
      ..bot,
      have:,
      grouped: grouped_after(grouped: bot.grouped, mate: bot.seat.mate, frames:),
      log: list.append(bot.log, timed),
      summoned: list.append(bot.summoned, summoned),
      crash:,
      book:,
      creature_alive: alive,
      creature_fighting: alive
        && list.fold(
          game_client.fight_in(frames:),
          bot.creature_fighting,
          fn(fighting, event) {
            case event {
              game_client.InCombat(unit_id:, in_combat:)
                if unit_id == bot.seat.creature
              -> in_combat
              _ -> fighting
            }
          },
        ),
      others: list.fold(frames, bot.others, fn(others, frame) {
        game_client.observe(others:, frame:)
      }),
    ),
    frames,
    timed,
  )
}

/// The rows as the gate reads them. The real client checks, in each class, the first ability
/// that cast, the first with a cast time and the first the server refused. A row the plans leave
/// out, answered as the plans say (flagged by no one: a refusal as an unknown spell, or at a tier
/// above 1 no cast of its own spell), reads `gate.unplanned_word`, so the baseline holds the
/// plans' choice and a row that becomes planned or unplanned is a change the gate names.
pub fn lines(
  rows rows: List(Row),
  planned planned: fn(Row) -> Bool,
) -> List(gate.Line) {
  list.map(rows, fn(row) {
    let left_out =
      !planned(row)
      && flag.of_answer(
        row: row.expected,
        tier: row.tier,
        planned: False,
        answer: row.answer,
      )
      == None
    let #(first_go, result) = case left_out {
      True -> #(gate.unplanned_word, gate.unplanned_word)
      False -> #(
        answer.word(answer: row.answer),
        answer.baseline_word(answer: row.answer, reach: row.reach),
      )
    }
    gate.Line(
      class_id: row.expected.class_id,
      spell4_id: row.expected.spell4_id,
      first_go:,
      result:,
      pressed_again: row.pressed_again,
      sample: is_sample(rows:, row:),
      cause: None,
    )
  })
}

/// The flags of the rows, each with its row: a crash in the press's window, a refusal of a
/// planned ability that its raw rows do not explain, and an answer of an ability the plans leave
/// out that is not the refusal as an unknown spell. `planned` says whether the plans hold the row.
pub fn flags(
  rows rows: List(Row),
  planned planned: fn(Row) -> Bool,
) -> List(#(Row, Flag)) {
  list.flat_map(rows, fn(row) {
    [
      flag.of_crash(row.crash),
      flag.of_answer(
        row: row.expected,
        tier: row.tier,
        planned: planned(row),
        answer: row.answer,
      ),
    ]
    |> option.values
    |> list.map(fn(found) { #(row, found) })
  })
}

fn is_sample(rows rows: List(Row), row row: Row) -> Bool {
  let same_class =
    list.filter(rows, fn(other) {
      other.expected.class_id == row.expected.class_id
    })
  let first_of = fn(wanted: fn(Row) -> Bool) {
    list.find(same_class, wanted) == Ok(row)
  }
  first_of(fn(other) { answer.word(answer: other.answer) == "cast" })
  || first_of(fn(other) {
    other.expected.cast_time_ms > 0
    && answer.word(answer: other.answer) == "cast"
  })
  || first_of(fn(other) {
    case other.answer {
      answer.Refused(..) -> True
      _ -> False
    }
  })
}

/// What the sweep leaves unread, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Spell sweep",
      missing: "the sweep presses each ability with 0x9a, and the client's default hold-to-continue key sends 0x4db for the press (opcode.0x4db); the sweep's answers are those of the 0x9a press, and that the server answers 0x4db the same is not read",
    ),
    gap.Entry(
      area: "Spell sweep",
      missing: "after the server refuses the release of a charge-and-release ability (the charged stage costs a resource the bot does not hold), the bot sends a cancel (0x801) for the press's cast; whether the client does this is not read, and the server's cast stays open without it",
    ),
    gap.Entry(
      area: "Spell sweep",
      missing: "the sweep presses each Caster-kind ability in turn on one connection, so an earlier press that strikes the creature without killing it leaves it in a fight with the character. The sweep cannot end that fight (the creature leashes only when the character leaves its sight, or dies). In the run that stands the character 12 m from the creature, the creature then chases it to about 3 m, and each later press meets it there, not where the entry placed it: each press records its scene (creature alive, in a fight, and the places), and a no-target line pressed in a fight is held to no reason from the home scene, so a lost effect on it passes. A line pressed in a fight can answer another word when the chase is at another point: class 2 Energy Auger 34426, pressed in a fight, answers cast in most runs and no target in one run of the gate part. That class 2 Hyper Wave 41275 and class 4 Paralytic Surge 42352 answer by dice is not found: neither holds a Proc row, both were pressed at home, and both answered cast or effect under every seed name tried",
    ),
    gap.Entry(
      area: "Spell sweep",
      missing: "the three Targeted Esper buffs, Spell4 32820 Mind Over Body, 32821 Bolster and 32823 Phantasmal Armor (tier 1), have Spell4TargetMechanics flags 11, which sets the friendly-passes bit and not the hostile-passes bit, so the client's faction test (CheckCastTargetFaction 0x1403ad540) may refuse a press at a hostile creature before it is sent; whether it does, and why the server answers no target and not a refusal, is a question. The run with a grouped ally presses them at the ally; the run with none presses them at the creature",
    ),
    gap.Entry(
      area: "Spell sweep",
      missing: "a press reads as reaching the units its casts' goes (0x7f4) list an effect on and its ticks (0x7f8) name, and the caster also for a unit made for it: a change of the caster's properties, stats or resources names no cast and is not read, so a spell that only gives its caster a resource (Recharge, Preparation) reads nothing",
    ),
    gap.Entry(
      area: "Spell sweep",
      missing: "the sweep from 12 m with no ally (the nightly's) holds its rows to the refusals their raw rows explain and to the plans' unplanned rows, and not to crash lines: its run shares the node with other tests, whose lines it would take, so a crash met only at 12 m is not flagged",
    ),
    gap.Entry(
      area: "Spell sweep",
      missing: "a spell is held to the units its client rows call for (`bots/spell_sweep/must_reach`), and not to each row or to how much: of two effects on one unit, one that never lands is not seen (Personal Defense Unit tier 9 heals its caster and gives it no buff, and passes); a gated row calls for nobody, so a gated effect that never lands is not seen; a mark, a change of look or a life on a unit (Fluff, Scale, ItemVisualSwap, RavelSignal) counts as reaching it; a later tap or charge stage, the spell a Proc casts and a caster's resource are not judged; a wrong amount is not seen; and the rule calls for an ally where a spell's area takes one unit that may be the caster. Guesses it rests on: what targetFlags mean, that a child started on its caster has the caster as its primary target, that a beneficial mechanic with no harming row means allies (so a spell that harms and heals its area is held to the foe alone, and an ally its heal misses is not seen), which spell a Proxy row names, and that the units SummonCreature and SummonVanityPet rows make show as a pet of the caster",
    ),
    gap.Entry(
      area: "Spell sweep",
      missing: "a refused press passes with no cause, so the sweep does not learn whether that spell does anything; the baseline holds these lines as refused with the result",
    ),
  ]
}

/// The rows as the table a person reads.
pub fn table(rows rows: List(Row)) -> String {
  list.map(rows, fn(row) {
    string.join(
      [
        int.to_string(row.expected.class_id),
        int.to_string(row.expected.spell4_id),
        row.expected.name,
        answer.describe(answer: row.answer),
        case row.cast_span_ms {
          Some(span) -> "cast ran " <> int.to_string(span) <> " ms"
          None -> "-"
        },
        case row.second_press {
          Some(second) -> "second press: " <> answer.describe(answer: second)
          None -> "-"
        },
        case row.without_target {
          Some(bare) -> "no target: " <> answer.describe(answer: bare)
          None -> "-"
        },
      ],
      "\t",
    )
  })
  |> string.join("\n")
}

/// What the work gives and how long it took on the real clock, in milliseconds: the wall time
/// the check part reports.
pub fn timed(work work: fn() -> a) -> #(a, Int) {
  let started = runtime.now().monotonic_ms
  let given = work()
  #(given, runtime.now().monotonic_ms - started)
}
