//// The mover-to-viewer delay of the movement load run (`load/load_moves`):
//// how long after a player sends a move a player who sees it has it in hand.
////
//// ```
//// probe 1 ── 0x0637 (step k at z = base + 0.01 k) ──▶ server ──▶ 0x0638 ──▶ probes 2, 3, 4
////        └ stamps k's send                                     └ each stamps k's receipt
//// ```
////
//// A few clients of the real protocol, the probes, join the map among the walkers.
//// Each sends a 0x0637 every 125 ms like a walker, but the position of its step `k`
//// is the walkers' own z plus 0.01 `k`, so a 0x0638 that carries it names the step
//// (`step_of`), and each probe reads its socket as the frames arrive, so it stamps a
//// receipt when the client's side of the socket has it and not at its next send. The
//// delay of a move to a viewer is the viewer's stamp of the 0x0638 minus the mover's
//// stamp just before it wrote the 0x0637, both on this node's monotonic clock in
//// microseconds.
////
//// What it measures is the path a walker's move takes to a viewer's socket plus the
//// clients' own scheduling (the clients share four schedulers with the walkers), so a
//// run is compared with another by the same instrument and not with a bound of the
//// client's. The probes are clients like the walkers, so they add to the map's players
//// (100 walkers and the probes). A move a viewer never read is counted, not left out of
//// the number of moves expected.
////
//// The probes begin when the walkers have all arrived, are all in the world by `sync_ms`
//// (a probe that is not stops the run), send for `window_ms` and leave.
////
//// A probe has a role (`Role`): a mover sends the moves above; a buyer (the store-wait run,
//// `load/load_wait`) sends none, opens the window of a vendor it is shown, and sends a
//// buy at each time its `Buying` gives, after `sync_ms`, reading and stamping meanwhile. An item
//// added or a stack grown that it reads is the answer of its oldest buy that has none.
////
//// A probe also keeps what it reads of the other players (`load/load_sight`): it
//// reads its socket as the frames arrive from its entry on, stamping each, so the time of
//// its last 0x262 of another player after its entry is the time it took to be shown them
//// all.

import bots/game_client
import bots/item_bot
import bots/login_client.{type Ports}
import exception
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/vendor_item.{type VendorItem}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import load/load_player.{type Account}
import load/load_sample
import load/load_sight.{type Sight}
import load/load_step
import mug

/// How often a probe sends a move: the walkers' and the client's.
const move_every_ms = 125

/// What a probe saw of the others and sent itself, when it finished: its unit, the
/// microsecond it stamped for the send of each step, and the moves of other probes it
/// read, as the unit, the step and the microsecond it stamped.
pub type Probed {
  Probed(unit_id: Int, sent_us: Dict(Int, Int), seen: List(#(Int, Int, Int)))
}

/// A buy a buyer sent, at the microsecond it wrote the 0xBE, and the microsecond it read
/// the answer (an item added or a stack's count changed), none for a buy never answered.
pub type Buy {
  Buy(sent_us: Int, answered_us: Option(Int))
}

/// What a buyer does beside reading: the creature of the vendor it opens the window of
/// when it is shown it, what it does to its new character before it plays it (`prepare`, given
/// the character's id), the window item it buys (`choose`, none when the window has no item it
/// can buy), and when it sends each buy, in milliseconds after `Plan.sync_ms`.
pub type Buying {
  Buying(
    vendor_creature_id: Int,
    prepare: fn(Int) -> Nil,
    choose: fn(List(VendorItem)) -> Result(VendorItem, Nil),
    send_at_ms: List(Int),
  )
}

/// What a probe sends: a mover sends a move every 125 ms; a buyer sends none and buys.
pub type Role {
  Mover
  Buyer(buying: Buying)
}

/// What a probe reports: what it sent and saw of the probes' moves, what it read of the
/// other players, the microsecond it asked to play its character, and the buys it sent.
pub type Reported {
  Reported(probed: Probed, sight: Sight, entered_us: Int, bought: List(Buy))
}

/// A probe's account, what it does, the time it logs in, the time all probes are in the
/// world, and how long it sends.
pub type Plan {
  Plan(
    account: Account,
    role: Role,
    begin_ms: Int,
    sync_ms: Int,
    window_ms: Int,
  )
}

/// The delays of the moves the probes read, in microseconds, and how many moves a
/// viewer should have read.
pub type Delays {
  Delays(microseconds: List(Int), expected: Int)
}

/// Starts a probe on `plan`, which sends what it saw to `report` when it is done, or
/// what it ended with when it crashed.
pub fn start(
  plan plan: Plan,
  ports ports: Ports,
  report report: Subject(Result(Reported, String)),
) -> Nil {
  let _pid =
    process.spawn_unlinked(fn() {
      case exception.rescue(fn() { run(plan:, ports:) }) {
        Ok(probed) -> process.send(report, Ok(probed))
        Error(crash) -> process.send(report, Error(string.inspect(crash)))
      }
    })
  Nil
}

/// What a probe sent to `report`, waiting up to `within_ms`; a probe that crashed or
/// did not report stops the run with the reason.
pub fn reported(
  report report: Subject(Result(Reported, String)),
  within_ms within_ms: Int,
) -> Reported {
  let assert Ok(found) = process.receive(report, within: within_ms)
    as "every probe reported"
  case found {
    Ok(probed) -> probed
    Error(crash) -> panic as { "a probe crashed: " <> crash }
  }
}

fn run(plan plan: Plan, ports ports: Ports) -> Reported {
  process.sleep(int.max(0, plan.begin_ms - runtime.now().monotonic_ms))
  let #(game, auth) = load_player.log_in(account: plan.account, ports:)
  load_player.list_characters(game)
  let character_id =
    load_player.create_character(
      game:,
      name: plan.account.character_name,
      creation_id: load_player.warrior_creation_id,
      labels: load_player.exile_labels,
    )
  case plan.role {
    Buyer(buying:) -> buying.prepare(character_id)
    Mover -> Nil
  }
  let entered_us = load_sample.microseconds()
  let #(burst, have) = load_player.play_into_world(game:, character_id:)
  assert runtime.now().monotonic_ms <= plan.sync_ms
    as "a probe is in the world by the time the probes begin to send"
  let unit_id = game_client.unit_create_player_in(frames: burst).unit_id
  let sight =
    load_sight.read_all(
      sight: load_sight.new(own_unit_id: unit_id),
      frames: burst,
      at_us: load_sample.microseconds(),
    )
  let until_sync_us = fn() {
    load_sample.microseconds()
    + int.max(0, plan.sync_ms - runtime.now().monotonic_ms)
    * 1000
  }
  let probed = Probed(unit_id:, sent_us: dict.new(), seen: [])
  let poll = fn(have, wait_ms) { frames_within(game:, have:, wait_ms:) }
  let #(have, probed, sight, unique_id) = case plan.role {
    Mover -> #(have, probed, sight, 0)
    Buyer(buying:) -> {
      let #(have, probed, sight, vendor_unit_id) =
        find_vendor(
          poll:,
          have:,
          burst:,
          vendor_creature_id: buying.vendor_creature_id,
          until_us: until_sync_us(),
          probed:,
          sight:,
        )
      let #(window, have) =
        item_bot.open_vendor(game:, have:, unit_id: vendor_unit_id)
      let assert Ok(item) = buying.choose(window.items)
        as "the vendor's window holds an item the buyer can buy"
      #(have, probed, sight, item.unique_id)
    }
  }
  let #(have, probed, sight) =
    read_until(poll:, have:, until_us: until_sync_us(), probed:, sight:)
  let started_us = load_sample.microseconds()
  let ends_us = started_us + plan.window_ms * 1000
  let #(probed, sight, bought) = case plan.role {
    Mover -> {
      let #(probed, sight) =
        probe(game:, have:, step: 1, started_us:, ends_us:, probed:, sight:)
      #(probed, sight, [])
    }
    Buyer(buying:) ->
      buy_probe(
        game:,
        have:,
        unique_id:,
        sends_us: list.map(buying.send_at_ms, fn(at_ms) {
          plan.sync_ms * 1000 + at_ms * 1000
        }),
        ends_us:,
        probed:,
        sight:,
        bought: [],
      )
  }
  game_client.close(game:)
  let _closed = mug.shutdown(auth)
  Reported(probed:, sight:, entered_us:, bought: list.reverse(bought))
}

/// The frames that arrive within `wait_ms` and the bytes held; a connection that ended stops
/// the probe.
fn frames_within(
  game game: game_client.Game,
  have have: BitArray,
  wait_ms wait_ms: Int,
) -> #(List(Frame), BitArray) {
  let assert Ok(polled) = game_client.poll(game:, have:, wait_ms:)
    as "the game server's connection held while a probe read it"
  polled
}

/// Reads until a creature of `vendor_creature_id` is created (in the `burst` of the entry or
/// after it), and gives its unit's id; the vendor not shown by `until_us` stops the run.
fn find_vendor(
  poll poll: fn(BitArray, Int) -> #(List(Frame), BitArray),
  have have: BitArray,
  burst burst: List(Frame),
  vendor_creature_id vendor_creature_id: Int,
  until_us until_us: Int,
  probed probed: Probed,
  sight sight: Sight,
) -> #(BitArray, Probed, Sight, Int) {
  let created =
    list.find(game_client.creatures_created_in(frames: burst), fn(creature) {
      creature.creature_id == vendor_creature_id
    })
  case created {
    Ok(vendor) -> #(have, probed, sight, vendor.unit_id)
    Error(Nil) -> {
      assert load_sample.microseconds() < until_us
        as "the vendor is shown to the buyer before the probes begin to send"
      let #(frames, have) = poll(have, 5)
      let #(probed, sight) = taken(probed:, sight:, frames:)
      find_vendor(
        poll:,
        have:,
        burst: frames,
        vendor_creature_id:,
        until_us:,
        probed:,
        sight:,
      )
    }
  }
}

/// A buyer's loop: sends the buy at each of `sends_us` and reads and stamps what arrives, until
/// `ends_us`; an item added or a stack grown that it reads is the answer of its oldest buy that
/// has none. Gives the buys, the last sent first.
fn buy_probe(
  game game: game_client.Game,
  have have: BitArray,
  unique_id unique_id: Int,
  sends_us sends_us: List(Int),
  ends_us ends_us: Int,
  probed probed: Probed,
  sight sight: Sight,
  bought bought: List(Buy),
) -> #(Probed, Sight, List(Buy)) {
  let now_us = load_sample.microseconds()
  use <- bool.guard(when: now_us >= ends_us, return: #(probed, sight, bought))
  case sends_us {
    [due_us, ..later] if now_us >= due_us -> {
      item_bot.send_buy(game:, unique_id:, quantity: 1)
      buy_probe(
        game:,
        have:,
        unique_id:,
        sends_us: later,
        ends_us:,
        probed:,
        sight:,
        bought: [
          Buy(sent_us: load_sample.microseconds(), answered_us: None),
          ..bought
        ],
      )
    }
    _ -> {
      let wait_ms = case sends_us {
        [due_us, ..] -> { due_us - now_us } / 1000
        [] -> 5
      }
      let #(frames, have) =
        frames_within(game:, have:, wait_ms: int.max(1, int.min(5, wait_ms)))
      let #(probed, sight) = taken(probed:, sight:, frames:)
      let answered =
        list.any(frames, fn(frame) {
          frame.message_id == item_added.message_id
          || frame.message_id == item_count_changed.message_id
        })
      buy_probe(
        game:,
        have:,
        unique_id:,
        sends_us:,
        ends_us:,
        probed:,
        sight:,
        bought: case answered {
          True -> answer_oldest(bought:, at_us: load_sample.microseconds())
          False -> bought
        },
      )
    }
  }
}

/// The buys (the last sent first) with the answer of the oldest buy that has none given at
/// `at_us`.
fn answer_oldest(bought bought: List(Buy), at_us at_us: Int) -> List(Buy) {
  let #(answered, waiting) =
    list.split_while(list.reverse(bought), fn(buy) {
      option.is_some(buy.answered_us)
    })
  case waiting {
    [] -> bought
    [oldest, ..newer] ->
      list.reverse(
        list.flatten([
          answered,
          [Buy(..oldest, answered_us: Some(at_us))],
          newer,
        ]),
      )
  }
}

/// Reads and stamps what arrives, through `poll` (the bytes held and how long it may wait, in
/// milliseconds, to the frames read and the bytes held), until `until_us` and at least once,
/// so a probe that is waiting for the others to be in the world still reads each frame when
/// it is written, a move of a probe that began to send among them.
pub fn read_until(
  poll poll: fn(BitArray, Int) -> #(List(Frame), BitArray),
  have have: BitArray,
  until_us until_us: Int,
  probed probed: Probed,
  sight sight: Sight,
) -> #(BitArray, Probed, Sight) {
  let waited_us = load_sample.microseconds()
  let #(frames, have) =
    poll(have, int.max(1, int.min(5, { until_us - waited_us } / 1000)))
  let #(probed, sight) = taken(probed:, sight:, frames:)
  use <- bool.guard(when: load_sample.microseconds() >= until_us, return: #(
    have,
    probed,
    sight,
  ))
  read_until(poll:, have:, until_us:, probed:, sight:)
}

/// What the probe saw of the others and what it read after it took `frames`, stamped
/// now: the probes' moves among them and each frame of the sight.
fn taken(
  probed probed: Probed,
  sight sight: Sight,
  frames frames: List(Frame),
) -> #(Probed, Sight) {
  let stamped_us = load_sample.microseconds()
  let seen =
    list.filter_map(frames, fn(frame) {
      step_of(frame)
      |> result.map(fn(moved) { #(moved.0, moved.1, stamped_us) })
    })
  #(
    Probed(..probed, seen: list.append(seen, probed.seen)),
    load_sight.read_all(sight:, frames:, at_us: stamped_us),
  )
}

/// Sends step `step`'s move when it is due and reads and stamps what arrives until
/// then, until `ends_us`.
fn probe(
  game game: game_client.Game,
  have have: BitArray,
  step step: Int,
  started_us started_us: Int,
  ends_us ends_us: Int,
  probed probed: Probed,
  sight sight: Sight,
) -> #(Probed, Sight) {
  let now_us = load_sample.microseconds()
  use <- bool.guard(when: now_us >= ends_us, return: #(probed, sight))
  let due_us = started_us + { step - 1 } * move_every_ms * 1000
  case now_us >= due_us {
    True -> {
      let sent_us = load_sample.microseconds()
      game_client.send_world(
        game:,
        message_id: 0x0637,
        body: game_client.moves_body(
          client_clock: step * move_every_ms,
          commands: [
            game_client.position_command(
              x: load_player.walk_x +. int.to_float(step % 10),
              y: load_player.walk_y,
              z: load_player.walk_z +. int.to_float(step) *. 0.01,
            ),
          ],
        ),
      )
      probe(
        game:,
        have:,
        step: step + 1,
        started_us:,
        ends_us:,
        probed: Probed(
          ..probed,
          sent_us: dict.insert(probed.sent_us, step, sent_us),
        ),
        sight:,
      )
    }
    False -> {
      let #(frames, have) =
        frames_within(
          game:,
          have:,
          wait_ms: int.max(1, int.min(5, { due_us - now_us } / 1000)),
        )
      let #(probed, sight) = taken(probed:, sight:, frames:)
      probe(game:, have:, step:, started_us:, ends_us:, probed:, sight:)
    }
  }
}

/// The unit and the step a 0x0638 carries, when it is a probe's move: its last kind 2
/// position has z above the walkers' by a whole number of hundredths, which no walker's
/// move has.
pub fn step_of(frame: Frame) -> Result(#(Int, Int), Nil) {
  use <- bool.guard(when: frame.message_id != 0x0638, return: Error(Nil))
  use moved <- result.try(
    unit_movement.decode(frame.body) |> result.replace_error(Nil),
  )
  list.filter_map(moved.commands, fn(command) {
    case command {
      relayed_movement.Position(placed) -> Ok(placed)
      _ -> Error(Nil)
    }
  })
  |> list.last
  |> result.try(fn(placed) {
    let #(_x, _y, z) = game_client.standing(placed)
    let step = float.round({ z -. load_player.walk_z } /. 0.01)
    case step >= 1 {
      True -> Ok(#(moved.unit_id, step))
      False -> Error(Nil)
    }
  })
}

/// The delays of a run as numbers: how many moves were read, their mean, 99th
/// percentile and longest, in microseconds.
pub type Summary {
  Summary(moves: Int, mean_us: Int, p99_us: Int, longest_us: Int)
}

/// The mean, 99th percentile (nearest rank, `load_step.percentile`) and longest of the
/// delays, 0 for no move.
pub fn summary(delays delays: Delays) -> Summary {
  let moves = list.length(delays.microseconds)
  Summary(
    moves:,
    mean_us: int.sum(delays.microseconds) / int.max(moves, 1),
    p99_us: load_step.percentile(values: delays.microseconds, percent: 99),
    longest_us: list.fold(delays.microseconds, 0, int.max),
  )
}

/// The delay of each move a probe read: its stamp minus the stamp of the send of the
/// same step by the probe that owns the unit, with the number of moves the probes
/// should have read (each probe's moves, to each other probe).
pub fn delays(probed probed: List(Probed)) -> Delays {
  delays_to(viewers: probed, from: probed)
}

/// The delay of each move a viewer read of a sender's, in microseconds (the viewer's stamp
/// minus the sender's stamp of the same step), and the moves the viewers should have read: each
/// sender's moves, to each viewer that is not the sender. A move of a unit that is not a
/// sender is no delay.
pub fn delays_to(
  viewers viewers: List(Probed),
  from senders: List(Probed),
) -> Delays {
  let sent_by =
    list.map(senders, fn(one) { #(one.unit_id, one.sent_us) })
    |> dict.from_list
  let microseconds =
    list.flat_map(viewers, fn(viewer) {
      list.filter_map(viewer.seen, fn(seen) {
        let #(unit_id, step, seen_us) = seen
        use sent_us <- result.try(
          dict.get(sent_by, unit_id)
          |> result.try(fn(sent_us) { dict.get(sent_us, step) }),
        )
        Ok(seen_us - sent_us)
      })
    })
  Delays(
    microseconds:,
    expected: list.fold(senders, 0, fn(sum, sender) {
      sum
      + dict.size(sender.sent_us)
      * list.count(viewers, fn(viewer) { viewer.unit_id != sender.unit_id })
    }),
  )
}
