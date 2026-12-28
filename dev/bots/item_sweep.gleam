//// The item sweep: a bot grants itself each item the client gives a spell, uses it as the client
//// does (0x943), lists the server's answer, and deletes what the use left.
////
//// ```
//// expectation (raw rows) ─▶ !item ─▶ use (0x943) ─▶ frames, stamped ─▶ answer ─▶ Row ─▶ gate lines
////                                                                              └─ delete what is held
//// ```

import bots/game_client
import bots/item_bot
import bots/item_sweep/agree
import bots/item_sweep/answer.{type Answer, NotGranted, NotSent}
import bots/item_sweep/expect.{type Expected}
import bots/item_sweep/gate
import bots/sitting_bot/cast_checks
import bots/sitting_bot/effects
import bots/spell_sweep/answer.{type Timed, Timed} as spell_answer
import genesis_prime/character/ability/ability_book_frame
import genesis_prime/data/gap
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/item_use.{type ItemUse, ItemUse}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/target_mechanic
import gleam/bool
import gleam/int
import gleam/list
import gleam/string

/// One item's result: the answer to its use, how many items the bag held at most while it was
/// used, and how many it held after the bot deleted what the use left.
pub type Row {
  Row(
    expected: Expected,
    answer: Answer,
    gave: answer.Gave,
    held_peak: Int,
    held_after: Int,
  )
}

/// The player the sweep uses items for: its connection, its own unit, the unit of the creature
/// its Targeted spells are cast at, how it reads what the server wrote, and how it lets time
/// pass.
pub type Seat {
  Seat(
    game: game_client.Game,
    own_unit: Int,
    creature: Int,
    read: fn(BitArray) -> #(List(Frame), BitArray),
    advance: fn(Int) -> Nil,
  )
}

/// What a sweep did: a row for each item, and the bytes read beyond the last frame.
pub type Sweep {
  Sweep(rows: List(Row), have: BitArray)
}

/// How long the bot lets the server's clock run between two reads while it waits for the answer
/// to a use, in milliseconds.
pub const step_ms = 250

/// The time the bot adds to the spell's own cast, channel and cooldown before the next item, in
/// milliseconds.
pub const wait_margin_ms = 1000

/// The second place the client sends with every use: location 300 and no bag index, for a use
/// that is not on another item (`0x1403998e0`).
const no_second_item = ItemPlace(location: 300, bag_index: 0xffffffff)

/// What the bot knows while it sweeps: the bytes it has read beyond the last frame, what the
/// server has told it of its casts and of the items it holds, its clock and its next ids.
type Bot {
  Bot(
    seat: Seat,
    have: BitArray,
    book: effects.Book,
    now_ms: Int,
    next_cast_id: Int,
    next_chat_id: Int,
    held: List(SharedItem),
    held_peak: Int,
  )
}

/// What one read gave: the frames and each effect they carry, stamped with the bot's clock.
type Heard {
  Heard(frames: List(Frame), seen: List(Timed))
}

/// The use the client sends for the item at the place: the item's place, the unit its spell's
/// target mechanic picks (the caster's own unit, the unit the player has targeted, or none for
/// the ground), and the second place the client sends with every use.
pub fn use_message(
  expected expected: Expected,
  place place: ItemPlace,
  own_unit own_unit: Int,
  picked picked: Int,
  client_cast_id client_cast_id: Int,
) -> ItemUse {
  ItemUse(
    client_cast_id:,
    item: place,
    target_unit_id: case expected.kind {
      target_mechanic.Caster -> own_unit
      target_mechanic.Targeted -> picked
      _ -> 0
    },
    second_item: no_second_item,
    position_x: 0,
    position_y: 0,
    position_z: 0,
  )
}

/// Uses each item once, one after the other: it is granted, used, read until the answer is whole
/// and deleted with what its use gave. The player has the creature targeted, as a Targeted spell
/// is cast at the unit the player has targeted.
pub fn sweep(
  seat seat: Seat,
  have have: BitArray,
  items items: List(Expected),
) -> Sweep {
  game_client.set_target(game: seat.game, unit_id: seat.creature)
  let bot =
    Bot(
      seat:,
      have:,
      book: effects.new_book(),
      now_ms: 0,
      next_cast_id: 1,
      next_chat_id: 1,
      held: [],
      held_peak: 0,
    )
  let #(bot, rows) =
    list.fold(items, #(bot, []), fn(state, expected) {
      let #(bot, row) = row_of(bot: state.0, expected:)
      #(bot, [row, ..state.1])
    })
  Sweep(rows: list.reverse(rows), have: bot.have)
}

/// What a use gave when it gave nothing the frames show.
const no_gave = answer.Gave(buffs: [], schematics: [])

/// One item: granted, used and cleared away.
fn row_of(bot bot: Bot, expected expected: Expected) -> #(Bot, Row) {
  use <- bool.guard(when: !expect.casts(row: expected), return: #(
    bot,
    Row(expected:, answer: NotSent, gave: no_gave, held_peak: 0, held_after: 0),
  ))
  let bot = Bot(..bot, held_peak: 0)
  let bot = granted(bot:, item2_id: expected.item2_id)
  let #(bot, reply, gave) = case
    list.find(bot.held, fn(item) { item.item_id == expected.item2_id })
  {
    Error(Nil) -> #(bot, NotGranted, no_gave)
    Ok(item) -> used(bot:, expected:, item:)
  }
  let peak = bot.held_peak
  let bot = cleared(bot:)
  #(
    bot,
    Row(
      expected:,
      answer: reply,
      gave:,
      held_peak: peak,
      held_after: list.length(bot.held),
    ),
  )
}

/// The bot after it asked the server for the item with the development chat command and read
/// the answer.
fn granted(bot bot: Bot, item2_id item2_id: Int) -> Bot {
  game_client.say(
    game: bot.seat.game,
    text: "!item " <> int.to_string(item2_id),
    chat_message_id: bot.next_chat_id,
  )
  let #(bot, _) = read_now(bot: Bot(..bot, next_chat_id: bot.next_chat_id + 1))
  bot
}

/// The use of the item sent, and the server read in steps of `step_ms` until the answer is whole
/// or the reply window ends, then once more for the item frames that follow the cast. It gives
/// the answer and what the use gave.
fn used(
  bot bot: Bot,
  expected expected: Expected,
  item item: SharedItem,
) -> #(Bot, Answer, answer.Gave) {
  let client_cast_id = bot.next_cast_id
  item_bot.use_item(
    game: bot.seat.game,
    message: use_message(
      expected:,
      place: ItemPlace(location: item.location, bag_index: item.bag_index),
      own_unit: bot.seat.own_unit,
      picked: bot.seat.creature,
      client_cast_id:,
    ),
  )
  let sent_ms = bot.now_ms
  let bot = Bot(..bot, next_cast_id: client_cast_id + 1)
  let #(bot, heard) =
    watch(
      bot:,
      expected:,
      item:,
      client_cast_id:,
      sent_ms:,
      heard: Heard(frames: [], seen: []),
    )
  let #(bot, later) = read_now(bot:)
  let heard = joined(heard, later)
  let reply = classified(expected:, item:, client_cast_id:, sent_ms:, heard:)
  let #(bot, heard) = case reply {
    answer.Used(cast: spell_answer.NoTargetInReach, ..) ->
      read_to_window_end(bot:, sent_ms:, heard:)
    _ -> #(bot, heard)
  }
  let gave =
    answer.gave(
      answer: reply,
      spell4_id: expected.spell4_id,
      sent_ms:,
      seen: heard.seen,
      frames: heard.frames,
    )
  #(waited(bot:, expected:, answer: reply), reply, gave)
}

fn watch(
  bot bot: Bot,
  expected expected: Expected,
  item item: SharedItem,
  client_cast_id client_cast_id: Int,
  sent_ms sent_ms: Int,
  heard heard: Heard,
) -> #(Bot, Heard) {
  let #(bot, now) = read_now(bot:)
  let heard = joined(heard, now)
  case
    answer.complete(answer: classified(
      expected:,
      item:,
      client_cast_id:,
      sent_ms:,
      heard:,
    ))
    || bot.now_ms + step_ms >= cast_checks.window_ends_ms(sent_ms:)
  {
    True -> #(bot, heard)
    False ->
      watch(
        bot: ticked(bot:, ms: step_ms),
        expected:,
        item:,
        client_cast_id:,
        sent_ms:,
        heard:,
      )
  }
}

/// The server read once at the last millisecond of the reply window of the use sent at
/// `sent_ms`, the driven clock moved there in one step. The answer "no target" is whole at the
/// empty go, but the spell may go on to start child casts after it (a periodic Proxy starts one
/// at each tick), and `answer.gave` lists what starts inside the window. No wall-clock time
/// passes, and `answer.gave` lists the id of a child cast once, however many ticks of its Proxy
/// the window holds.
fn read_to_window_end(
  bot bot: Bot,
  sent_ms sent_ms: Int,
  heard heard: Heard,
) -> #(Bot, Heard) {
  let last_ms = cast_checks.window_ends_ms(sent_ms:) - 1
  case last_ms > bot.now_ms {
    False -> #(bot, heard)
    True -> {
      let #(bot, later) = read_now(bot: ticked(bot:, ms: last_ms - bot.now_ms))
      #(bot, joined(heard, later))
    }
  }
}

/// What two reads gave, the first then the second.
fn joined(first: Heard, second: Heard) -> Heard {
  Heard(
    frames: list.append(first.frames, second.frames),
    seen: list.append(first.seen, second.seen),
  )
}

/// The answer to the use `client_cast_id` of the item, from what the bot has heard so far.
fn classified(
  expected expected: Expected,
  item item: SharedItem,
  client_cast_id client_cast_id: Int,
  sent_ms sent_ms: Int,
  heard heard: Heard,
) -> Answer {
  answer.classify(
    client_cast_id:,
    spell4_id: expected.spell4_id,
    sent_ms:,
    seen: heard.seen,
    frames: heard.frames,
    item_guid: item.item_guid,
    granted_count: item.stack_count,
  )
}

/// The bot after the wait the use asks for: the spell's cast, channel and cooldown and a margin,
/// unless the server refused the use, which holds the player for no time.
fn waited(
  bot bot: Bot,
  expected expected: Expected,
  answer answer: Answer,
) -> Bot {
  case answer {
    answer.Used(cast: spell_answer.Refused(..), ..) -> bot
    _ -> ticked(bot:, ms: expected.recovery_ms + wait_margin_ms)
  }
}

/// The bot after it deleted each item it holds and read what the server wrote.
fn cleared(bot bot: Bot) -> Bot {
  let #(bot, _) = read_now(bot:)
  list.each(bot.held, fn(item) {
    item_bot.send_delete(
      game: bot.seat.game,
      place: ItemPlace(location: item.location, bag_index: item.bag_index),
    )
  })
  let #(bot, _) = read_now(bot:)
  bot
}

/// The bot after the server's clock moved on by `ms`; what the server wrote meanwhile is read
/// by the next read.
fn ticked(bot bot: Bot, ms ms: Int) -> Bot {
  bot.seat.advance(ms)
  Bot(..bot, now_ms: bot.now_ms + ms)
}

/// What the server has written to the bot, each effect stamped with the bot's clock, and the
/// items the bag holds after it.
fn read_now(bot bot: Bot) -> #(Bot, Heard) {
  let #(frames, have) = bot.seat.read(bot.have)
  let #(book, told) =
    list.fold(frames, #(bot.book, []), fn(state, frame) {
      let #(book, told) = effects.read(book: state.0, frame:)
      #(book, list.append(state.1, told))
    })
  let held = held_after(held: bot.held, frames:)
  #(
    Bot(
      ..bot,
      have:,
      book:,
      held:,
      held_peak: int.max(bot.held_peak, list.length(held)),
    ),
    Heard(
      frames:,
      seen: list.map(told, fn(effect) { Timed(at_ms: bot.now_ms, effect:) }),
    ),
  )
}

/// The items the bag holds after the frames: the ones added, less the ones removed, with the
/// counts the server gave.
fn held_after(
  held held: List(SharedItem),
  frames frames: List(Frame),
) -> List(SharedItem) {
  let told = item_bot.answer_in(frames:)
  list.append(held, list.map(told.added, fn(added) { added.item }))
  // A 0x111 at the ability book's location is an ability the use gave, a mount or a vanity pet, which the bag
  // does not hold and no deletion clears.
  |> list.filter(fn(item) {
    item.location != ability_book_frame.ability_location
  })
  |> list.filter(fn(item) {
    !list.any(told.removed, fn(removed) { removed.item_guid == item.item_guid })
  })
  |> list.map(fn(item) {
    case
      list.filter(told.count_changed, fn(changed) {
        changed.item_guid == item.item_guid
      })
      |> list.last
    {
      Ok(changed) -> shared_item.SharedItem(..item, stack_count: changed.count)
      Error(Nil) -> item
    }
  })
}

/// The rows as the gate reads them. The real client checks the first line of each answer word.
pub fn lines(rows rows: List(Row)) -> List(gate.Line) {
  list.map(rows, fn(row) {
    gate.Line(
      item2_id: row.expected.item2_id,
      spell4_id: row.expected.spell4_id,
      word: answer.word(answer: row.answer),
      detail: answer.detail(answer: row.answer),
      gave: answer.gave_text(gave: row.gave),
      sample: is_sample(rows:, row:),
    )
  })
}

/// Whether the row is the first of its answer word and what became of the item: the real
/// client checks one item of each pair by sight, so a refusal that left the item and a cast
/// that consumed it are each looked at.
fn is_sample(rows rows: List(Row), row row: Row) -> Bool {
  list.find(rows, fn(other) {
    answer.word(answer: other.answer) == answer.word(answer: row.answer)
    && answer.detail(answer: other.answer) == answer.detail(answer: row.answer)
  })
  == Ok(row)
}

/// What the sweep leaves unread, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item sweep",
      missing: "an item's class and race prerequisites (Item2.prerequisiteId and the spell's caster and target prerequisites) are not evaluated: the bot holds a level 50 Warrior of the Exile, and the baseline holds the server's own answer for each",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the bot waits out the spell's own cast, channel, cooldown, global cooldown and the cooldown groups its Spell4 row names, and not a cooldown the item itself holds with other items of its use: an item of a shared cooldown group the spell rows do not name may be refused for a use made before the group ends",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "a spell with a Spell4Effects row of type 127 (a talent point unlock) is used and its answer is listed, but the effect is not played",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the seven Item2 rows whose spell has no Spell4 row (6038, 6041, 6127, 6129, 6130, 6189 and 15048) are listed and not used: the client sends no use for them (its UseItem finds no spell)",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the server answers 285 to "
        <> int.to_string(agree.gap_count(gap: agree.NotBuilt))
        <> " items whose rows name no refusal: the use of a spell it does not build (cast.gleam's not-built cast path); no client row gives that result, so the baseline holds it as the server's own answer",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the server answers 285 to "
        <> int.to_string(agree.gap_count(gap: agree.NotBuiltBehind(first: 17)))
        <> " items whose rows allow 17, "
        <> int.to_string(agree.gap_count(gap: agree.NotBuiltBehind(first: 151)))
        <> " whose first refusal is 151 and "
        <> int.to_string(agree.gap_count(gap: agree.NotBuiltBehind(first: 281)))
        <> " whose first is 281: the prerequisite is not evaluated for the bot (except a caster prerequisite that asks only for no combat, which the bot meets and the rows leave out), and the server's not-built answer comes before the client's refusal would, so the sweep cannot say whether the client would refuse first",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the server answers 285 to "
        <> int.to_string(agree.gap_count(gap: agree.NotBuiltBehind(first: 28)))
        <> " items whose first refusal is the quest's 28: the client checks the spell before the quest, so a spell the server does not build answers 285 first and the sweep cannot say whether the spell's own checks would refuse",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the character stands 12 yards from the creature it casts at, so the server refuses 105 (out of range) to "
        <> int.to_string(agree.gap_count(gap: agree.OutOfRange))
        <> " items whose spell reaches less than 12 yards (targetMaxRange 1 to 8, such as item 12402 with Spell4 1545); the sweep does not move the character into reach, so the answer is the setup's and not a fault the rows show",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the creature the sweep casts at is of no target group, so the server refuses 89 to "
        <> int.to_string(agree.gap_count(gap: agree.OtherTargetGroup))
        <> " items whose spell names a cast group (item 12512 with Spell4 27053 and item 5729 with Spell4 5645); the sweep does not choose a creature of the group",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the character already knows the schematic that "
        <> int.to_string(agree.gap_count(gap: agree.SchematicTaught))
        <> " items' GiveSchematic effects teach, so the server refuses 180: for item 18701 with Spell4 36943 an item earlier in the run taught it, so that answer depends on the order of the run; item 18702 with Spell4 36944 teaches schematic 148, which Cooking teaches by itself and every character holds",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the character already owns the mount or vanity pet that "
        <> int.to_string(agree.gap_count(gap: agree.CollectedOwned))
        <> " items give, so the server refuses 320: an item earlier in the run gave it, so that answer depends on the order of the run",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the server answers \"no target\" to "
        <> int.to_string(agree.hidden_total())
        <> " items whose spell is cast at no one: "
        <> int.to_string(agree.hidden_consumed)
        <> " consumed, "
        <> int.to_string(agree.hidden_kept)
        <> " kept (Item2.maxCharges 0 for the "
        <> int.to_string(agree.hidden_kept)
        <> "); "
        <> int.to_string(agree.hidden_count(hidden: agree.LostBuff))
        <> " have a Proxy effect (type 26), of which "
        <> int.to_string(
        agree.hidden_count(hidden: agree.LostBuff) - gave_none_total(),
      )
        <> " gave a child cast and "
        <> int.to_string(gave_none_total())
        <> " gave none inside the reply window ("
        <> int.to_string(agree.gap_count(gap: agree.NoChildCastBehindUnreadGate))
        <> " items, 61514, 61735, 85543, 86550, 90286 and 91771, use Spell4 83602, 83566 or 87369, whose Proxy rows each sit behind a prerequisite of type 115, which the server reads for no character, so no child cast starts for any character; "
        <> int.to_string(agree.gap_count(gap: agree.NoChildCastBehindGate))
        <> " items, 85663, 86549, 90291, 91768 and 91964, use Spell4 83563 or 83609, whose Proxy rows each sit behind a prerequisite of type 71 on the caster or the target: whether each gate fails for the bot's character is open); "
        <> int.to_string(agree.hidden_count(hidden: agree.LostSchematic))
        <> " have a GiveSchematic effect (type 38), each read as the recipe its 0x85F teaches; "
        <> int.to_string(agree.hidden_count(hidden: agree.NoEffectRows))
        <> " have no Spell4Effects row and "
        <> int.to_string(agree.hidden_count(hidden: agree.OtherEffects))
        <> " other effects, the mounts and vanity pets of their items among them, which give no child cast and no recipe; whether retail sends a Proxy's child as a cast of its own, or folds it into the parent's go, is open until a retail capture of one shows it",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "an item the supply satchel takes (a crafting material, such as item 15634) is granted into the satchel and not a bag, so the bot has no item to use and lists it as not granted",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "a gathering tool's use from outside the tool slot is dropped and gets no answer: "
        <> int.to_string(agree.gap_count(gap: agree.ToolOutOfSlot))
        <> " item, 26828 (a test pickaxe with no equip slot), can only be used from a bag, and what retail answers there is not known",
    ),
    gap.Entry(
      area: "Item sweep",
      missing: "the use of an item whose spell is cast at the ground carries position 0, 0, 0: the bot has no ground to pick, as the client does by the cursor, so the server refuses 91 to "
        <> int.to_string(agree.gap_count(gap: agree.NoGroundPicked))
        <> " item whose rows name a quest (item 5733 with Spell4 5640) where the spell's checks come before the quest's 28",
    ),
  ]
}

/// The "no target" answers that gave no child cast, of every counted class.
fn gave_none_total() -> Int {
  agree.gap_count(gap: agree.NoChildCastBehindUnreadGate)
  + agree.gap_count(gap: agree.NoChildCastBehindGate)
}

/// The rows as the table a person reads.
pub fn table(rows rows: List(Row)) -> String {
  list.map(rows, fn(row) {
    string.join(
      [
        int.to_string(row.expected.item2_id),
        int.to_string(row.expected.spell4_id),
        answer.describe(answer: row.answer),
        "held " <> int.to_string(row.held_peak),
        "after " <> int.to_string(row.held_after),
      ],
      "\t",
    )
  })
  |> string.join("\n")
}
