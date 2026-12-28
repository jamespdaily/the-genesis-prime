//// The combat log options the client sends (0xD5 at every world entry, 0x248 and 0x249 in
//// the world) and the entries of 0x247 they turn off. Expected values come from these places.
//// - The client's filter `CombatLogFilter` (0x1403c2ee0), which `HandleCombatLog` (0x1403c3190)
////   calls for each entry: the entry is hidden when the bit its kind names in the word at
////   game+0x7ba8 is set, and the table below (`kind_bits`) is that filter's switch, kind by
////   kind. The kinds 2, 20, 21, 23, 24 and 25 (its default case) are shown only for the
////   player's own unit, whatever the words say. The flag at game+0x7ba4 is read with the
////   unit's field +0xd50, which the server does not model, so it hides no entry here.
//// - The senders: 0x1403f7640 writes 0x248 (one u32, only bit 0 ever set) and 0x1403f76b0 to
////   0x1403f7cc0 write 0x249 (one u32 of the 14 kind bits), both with the writer 0x14007d010.
////   The client registers a writer only for both ids (`no_reader` from the client oracle for
////   ids 584 and 585), so the vectors below are what the writer gives: 0x248 on is
////   `01 00 00 00` and off `00 00 00 00`; 0x249 with the bit 0x20 is `20 00 00 00` and with
////   the bits 0x2 and 0x2000 is `02 20 00 00`.
//// - 0xD5 (`opcode.0xd5`): the input flags, the flag and the 14 kinds at every world entry;
////   the committed session's one 0xD5 holds input flags 11, the flag 1 and no kind.

import character/world_entry_support
import connection/intent_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/intent
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_message
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_cc_state.{CombatLogCcState}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/combat_log_flag.{CombatLogFlag}
import genesis_prime/data/message/combat_log_interrupted.{CombatLogInterrupted}
import genesis_prime/data/message/combat_log_kinds.{CombatLogKinds}
import genesis_prime/data/message/combat_log_transference
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/crowd_control_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed
import genesis_prime/data/message/unit_stat_interrupt_armor.{
  UnitStatInterruptArmor,
}
import genesis_prime/data/message/world_entry_options.{WorldEntryOptions}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/link/routing.{InsideWorldMessage, OnItsOwn}
import genesis_prime/platform/address/generation
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/combat_log_options.{Options}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/life_effect
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import shared/creature/spawn_support
import shared/spell/crowd_control_support
import support/game_connection_support
import support/message_support
import tools/owned_test
import tools/wire_replay_support as support
import unit/cast/cast_support
import unit/life/player_life_support

// ---- the codec ----

pub fn combat_log_options_codec_round_trips_test() -> Nil {
  use <- owned_test.run(5000)
  // The writer 0x14007d010 gives the vectors (the client has no reader).
  message_support.assert_codec(
    name: "0x248 on",
    body: message_support.hex("01000000"),
    value: CombatLogFlag(hides_other_players: 1),
    encode: combat_log_flag.encode,
    decode: combat_log_flag.decode,
  )
  message_support.assert_codec(
    name: "0x248 off",
    body: message_support.hex("00000000"),
    value: CombatLogFlag(hides_other_players: 0),
    encode: combat_log_flag.encode,
    decode: combat_log_flag.decode,
  )
  message_support.assert_codec(
    name: "0x249 with the bit 0x20",
    body: message_support.hex("20000000"),
    value: CombatLogKinds(hidden_kinds: 0x20),
    encode: combat_log_kinds.encode,
    decode: combat_log_kinds.decode,
  )
  message_support.assert_codec(
    name: "0x249 with the bits 0x2 and 0x2000",
    body: message_support.hex("02200000"),
    value: CombatLogKinds(hidden_kinds: 0x2002),
    encode: combat_log_kinds.encode,
    decode: combat_log_kinds.decode,
  )
}

pub fn combat_log_options_ids_test() -> Nil {
  use <- owned_test.run(5000)
  assert combat_log_flag.message_id == 0x0248
    as "the client registers 0x248 at 0x14006c290 line 926"
  assert combat_log_kinds.message_id == 0x0249
    as "the client registers 0x249 at 0x14006c290 line 927"
  list.each([0x0248, 0x0249], fn(message_id) {
    assert result_owner(InsideWorldMessage, message_id) == Ok(routing.Unit)
      as "both go through SendWorldMessage, so each arrives inside the carrier 0x38c"
    assert routing.placed(arrival: OnItsOwn, message_id:) == Error(Nil)
      as "and none arrives bare"
  })
}

fn result_owner(
  arrival: routing.Arrival,
  message_id: Int,
) -> Result(routing.Owner, Nil) {
  case routing.placed(arrival:, message_id:) {
    Ok(routed) -> Ok(routed.owner)
    Error(Nil) -> Error(Nil)
  }
}

/// The oracle's answer for the ids 584 and 585 with each vector is `no_reader`
/// ("the client registers a writer only: it never receives this id"), so no reader
/// settles the vectors; the writer 0x14007d010 is their source, and each is the
/// four bytes of one u32, the first byte the lowest.
pub fn combat_log_options_vectors_ride_the_client_oracle_test() -> Nil {
  use <- owned_test.run(5000)
  assert combat_log_flag.message_id == 584 as "the oracle's id of 0x248"
  assert combat_log_kinds.message_id == 585 as "the oracle's id of 0x249"
  let vectors = [
    #(combat_log_flag.message_id, <<1, 0, 0, 0>>, 1),
    #(combat_log_flag.message_id, <<0, 0, 0, 0>>, 0),
    #(combat_log_kinds.message_id, <<0x20, 0, 0, 0>>, 0x20),
    #(combat_log_kinds.message_id, <<0x02, 0x20, 0, 0>>, 0x2002),
  ]
  list.each(vectors, fn(vector) {
    let #(message_id, body, word) = vector
    let assert Ok(decoded) = client_message.decode(message_id:, body:)
      as "a message the client's writer writes decodes"
    let value = case decoded {
      client_message.CombatLogFlag(message:) -> message.hides_other_players
      client_message.CombatLogKinds(message:) -> message.hidden_kinds
      _ -> -1
    }
    assert value == word
      as "the four bytes are one u32 of the writer 0x14007d010, little end first"
  })
}

// ---- the intent ----

pub fn combat_log_options_are_routed_to_the_unit_test() -> Nil {
  use <- owned_test.run(5000)
  assert intent.for_unit(message_id: 0x0248, body: <<1, 0, 0, 0>>)
    == Ok(
      intent_unit.Moving(
        movement: intent_unit.CombatLogFlagSent(flag: CombatLogFlag(
          hides_other_players: 1,
        )),
      ),
    )
    as "0x248 is the unit's flag"
  assert intent.for_unit(message_id: 0x0249, body: <<0x20, 0, 0, 0>>)
    == Ok(
      intent_unit.Moving(
        movement: intent_unit.CombatLogKindsSent(kinds: CombatLogKinds(
          hidden_kinds: 0x20,
        )),
      ),
    )
    as "0x249 is the unit's kind word"
}

pub fn a_hide_word_with_a_bit_the_client_cannot_set_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's code sets only bit 0 of the 0x248 word (0x1403f7640) and the
  // 14 low bits of the 0x249 word (0x1403f76b0 to 0x1403f7cc0).
  assert intent.for_unit(message_id: 0x0249, body: <<0xFF, 0x3F, 0, 0>>)
    == Ok(
      intent_unit.Moving(
        movement: intent_unit.CombatLogKindsSent(kinds: CombatLogKinds(
          hidden_kinds: 0x3FFF,
        )),
      ),
    )
    as "0x249 with all 14 bits is taken, so the refusal below is the 15th bit's"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_unit(message_id: 0x0249, body: <<0, 0x40, 0, 0>>),
    message_id: 0x0249,
  )
    as "0x249 with the bit 0x4000 is refused under its own id"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_unit(message_id: 0x0248, body: <<2, 0, 0, 0>>),
    message_id: 0x0248,
  )
    as "0x248 with the bit 0x2 is refused under its own id"
}

// ---- the step ----

fn taken(
  unit unit: unit_state.State,
  movement movement: intent_unit.Movement,
) -> unit_state.State {
  unit_take_support.take(
    state: unit,
    input: unit_input.Intended(intent: intent_unit.Moving(movement:)),
  ).0
}

fn world_entry(
  unit unit: unit_state.State,
  flag flag: Int,
  kinds kinds: Int,
) -> unit_state.State {
  taken(
    unit:,
    movement: intent_unit.WorldEntryOptionsSent(options: WorldEntryOptions(
      input_flags: 11,
      combat_log_hides_other_players: flag,
      combat_log_hidden_kinds: kinds,
    )),
  )
}

fn flag_sent(unit unit: unit_state.State, flag flag: Int) -> unit_state.State {
  taken(
    unit:,
    movement: intent_unit.CombatLogFlagSent(flag: CombatLogFlag(
      hides_other_players: flag,
    )),
  )
}

fn kinds_sent(
  unit unit: unit_state.State,
  kinds kinds: Int,
) -> unit_state.State {
  taken(
    unit:,
    movement: intent_unit.CombatLogKindsSent(kinds: CombatLogKinds(
      hidden_kinds: kinds,
    )),
  )
}

pub fn world_entry_options_are_kept_on_the_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  let first =
    world_entry(unit: unit_take_support.entered(), flag: 1, kinds: 0x2001)
  assert first.combat_log
    == Options(hides_other_players: 1, hidden_kinds: 0x2001)
    as "0xD5 stores the flag and the kind word"
  let second = world_entry(unit: first, flag: 0, kinds: 0x4)
  assert second.combat_log == Options(hides_other_players: 0, hidden_kinds: 0x4)
    as "a second 0xD5 replaces both"
}

pub fn combat_log_flag_message_replaces_only_the_flag_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    world_entry(unit: unit_take_support.entered(), flag: 0, kinds: 0x2001)
  let on = flag_sent(unit:, flag: 1)
  assert on.combat_log == Options(hides_other_players: 1, hidden_kinds: 0x2001)
    as "0x248 on leaves the kind word as it was"
  let off = flag_sent(unit: on, flag: 0)
  assert off.combat_log == Options(hides_other_players: 0, hidden_kinds: 0x2001)
    as "0x248 off leaves the kind word as it was"
}

pub fn combat_log_kind_message_replaces_only_the_kind_word_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    world_entry(unit: unit_take_support.entered(), flag: 1, kinds: 0x2001)
  let sent = kinds_sent(unit:, kinds: 0x0040)
  assert sent.combat_log
    == Options(hides_other_players: 1, hidden_kinds: 0x0040)
    as "0x249 leaves the flag as it was and replaces the whole word, not OR-ed"
}

/// The client's filter (0x1403c2ee0): the bit of the word at game+0x7ba8 that hides each
/// kind of entry it has a case for.
fn kind_bits() -> List(#(Int, Int)) {
  [
    #(0, 0x1),
    #(1, 0x2),
    #(3, 0x4),
    #(4, 0x4),
    #(5, 0x4),
    #(6, 0x4),
    #(7, 0x4),
    #(17, 0x8),
    #(10, 0x10),
    #(11, 0x20),
    #(8, 0x40),
    #(9, 0x80),
    #(12, 0x80),
    #(13, 0x80),
    #(18, 0x100),
    #(19, 0x200),
    #(14, 0x400),
    #(15, 0x800),
    #(16, 0x1000),
    #(22, 0x2000),
  ]
}

/// Every kind of 0x247 entry the client numbers, 0 to 25 (`opcode.0x247`).
fn all_kinds() -> List(Int) {
  [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21,
    22, 23, 24, 25,
  ]
}

/// The kinds the filter's default case takes: shown for the player's own unit only.
fn own_only_kinds() -> List(Int) {
  [2, 20, 21, 23, 24, 25]
}

const own = 1

const another_player = 9

const a_creature = 21

fn shown(
  options options: combat_log_options.Options,
  kind kind: Int,
  unit_id unit_id: Int,
) -> Bool {
  combat_log_options.shows(options:, kind:, unit_id:, own_unit_id: own)
}

pub fn a_kind_whose_bit_is_set_is_not_shown_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(kind_bits(), fn(row) {
    let #(kind, bit) = row
    let named =
      "kind " <> int.to_string(kind) <> " and the bit " <> int.to_string(bit)
    list.each([own, another_player, a_creature], fn(unit_id) {
      assert !shown(
        options: Options(hides_other_players: 0, hidden_kinds: bit),
        kind:,
        unit_id:,
      )
        as { named <> ": set, the entry is not shown" }
      assert shown(
        options: Options(hides_other_players: 0, hidden_kinds: 0),
        kind:,
        unit_id:,
      )
        as { named <> ": clear, the entry is shown" }
      assert shown(
        options: Options(
          hides_other_players: 0,
          hidden_kinds: int.bitwise_exclusive_or(0x3FFF, bit),
        ),
        kind:,
        unit_id:,
      )
        as { named <> ": clear among the other 13 set, the entry is shown" }
    })
  })
}

pub fn a_set_bit_hides_no_other_kind_test() -> Nil {
  use <- owned_test.run(5000)
  let bits = list.unique(list.map(kind_bits(), fn(row) { row.1 }))
  assert list.length(bits) == 14 as "the 14 bits of the word"
  list.each(bits, fn(bit) {
    let options = Options(hides_other_players: 0, hidden_kinds: bit)
    list.each(all_kinds(), fn(kind) {
      let named =
        "the bit " <> int.to_string(bit) <> " and kind " <> int.to_string(kind)
      case list.key_find(kind_bits(), kind) {
        Ok(own_bit) if own_bit == bit -> Nil
        Ok(_) ->
          list.each([own, another_player, a_creature], fn(unit_id) {
            assert shown(options:, kind:, unit_id:)
              as { named <> ": a kind of another bit is shown" }
          })
        Error(Nil) -> {
          assert shown(options:, kind:, unit_id: own)
            as { named <> ": a kind with no bit is shown for the own unit" }
          Nil
        }
      }
    })
  })
}

pub fn kinds_without_a_bit_are_shown_only_for_the_players_own_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let words = [
    Options(hides_other_players: 0, hidden_kinds: 0),
    Options(hides_other_players: 1, hidden_kinds: 0),
    Options(hides_other_players: 0, hidden_kinds: 0x3FFF),
    Options(hides_other_players: 1, hidden_kinds: 0x3FFF),
  ]
  list.each(own_only_kinds(), fn(kind) {
    let named = "kind " <> int.to_string(kind)
    list.each(words, fn(options) {
      assert shown(options:, kind:, unit_id: own)
        as { named <> " for the own unit is shown whatever the words say" }
      assert !shown(options:, kind:, unit_id: another_player)
        as {
          named <> " for another player is not shown whatever the words say"
        }
      assert !shown(options:, kind:, unit_id: a_creature)
        as { named <> " for a creature is not shown whatever the words say" }
    })
  })
}

pub fn the_hide_other_players_flag_hides_no_entry_test() -> Nil {
  use <- owned_test.run(5000)
  // The client reads the flag with the unit's field +0xd50, which the server does not
  // model, so the flag alone changes nothing.
  list.each(all_kinds(), fn(kind) {
    list.each([own, another_player, a_creature], fn(unit_id) {
      let off = Options(hides_other_players: 0, hidden_kinds: 0)
      let on = Options(hides_other_players: 1, hidden_kinds: 0)
      assert shown(options: on, kind:, unit_id:)
        == shown(options: off, kind:, unit_id:)
        as {
          "kind "
          <> int.to_string(kind)
          <> " for unit "
          <> int.to_string(unit_id)
          <> ": the flag changes nothing"
        }
    })
  })
  list.each(kind_bits(), fn(row) {
    assert shown(
      options: Options(hides_other_players: 1, hidden_kinds: 0),
      kind: row.0,
      unit_id: another_player,
    )
      as "a kind with a bit is shown for another player with the flag on"
  })
}

// ---- the shell ----

fn frames_of(outs: List(Out)) -> List(Frame) {
  list.filter_map(outs, fn(out) {
    case out {
      out.Write(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

fn others_than_frames(outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      out.Write(..) -> False
      _ -> True
    }
  })
}

const the_spell = Spell4Id(value: 58_591)

const the_interrupted_cast = Spell4Id(value: 58_000)

/// The caster's log of the one state a go landed on the unit 9, with the interrupt of
/// a cast it broke if `breaks` (`cast_frame.states_logged`), carried out by the unit.
fn control_logged(
  unit unit: unit_state.State,
  breaks breaks: Bool,
) -> #(unit_state.State, List(Out)) {
  let landed =
    strike_tell.ControlLanded(
      ..crowd_control_support.kick_landed(ends_at_ms: 4166),
      interrupted: case breaks {
        True -> Some(strike_tell.Interrupted(spell4_id: the_interrupted_cast))
        False -> None
      },
    )
  let aimed =
    cast_state.Aimed(
      units: [],
      reached: [],
      reach_logs: [],
      controls: [#(landed, another_player)],
      restrictions: [],
      ticking: [],
      rolls_left: [],
    )
  casting.cast_carried(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    taken: cast_frame.states_logged(
      cast: cast_state.new(),
      caster: cast_state.Caster(..cast_support.caster(), unit_id: unit.unit_id),
      spell4_id: the_spell,
      aimed:,
      now_ms: 1000,
    ),
  )
}

fn the_control_frame(unit unit: unit_state.State) -> Frame {
  cast_frame.control_logged_frame(
    caster_unit_id: unit.unit_id,
    unit_id: another_player,
    spell4_id: the_spell,
    state: crowd_control_support.kick_landed(ends_at_ms: 0).tell.row.state,
    removed: False,
    armor_hit: 0,
    result: crowd_control_result.Ok,
  )
}

/// 0x247 of type 19 as `opcode.0x247.interrupted` lays it out.
fn the_interrupt_frame(unit unit: unit_state.State) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(
        entry: combat_log_entry.Interrupted(CombatLogInterrupted(
          interrupting_spell4_id: the_spell.value,
          cast_result: cast_result.SpellInterrupted,
          caster_unit_id: unit.unit_id,
          target_unit_id: another_player,
          spell4_id: the_interrupted_cast.value,
          combat_result: combat_result.Hit,
        )),
      ),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

fn effects_carried(
  unit unit: unit_state.State,
  effects effects: List(cast_state.Effect),
) -> List(Out) {
  casting.cast_effects(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    effects:,
  ).1
}

fn own_life_logged(
  unit unit: unit_state.State,
  written written: List(player_life.Written),
) -> List(Out) {
  life_logged(
    unit:,
    effects: list.map(written, fn(written) { player_life.ToClient(written:) }),
  )
}

/// A unit that sees the player 9.
fn viewing_another(unit unit: unit_state.State) -> unit_state.State {
  let unit = unit_state.State(..unit, readiness: readiness.ClientReady)
  viewers.viewer_takes(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    news: PeerNews(
      unit_id: another_player,
      news: unit_news.Appeared(
        unit: game_connection_support.another_unit(),
        generation: generation.first(),
        ride: None,
        place: player_life_support.place(),
      ),
    ),
  ).0
}

fn viewer_told(
  unit unit: unit_state.State,
  news news: unit_news.News,
) -> List(Out) {
  viewers.viewer_takes(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    news: PeerNews(unit_id: another_player, news:),
  ).1
}

pub fn the_server_writes_every_kind_it_builds_when_no_bit_is_set_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  assert unit.combat_log == combat_log_options.none
    as "a unit starts with no bit set"
  let spell = the_spell
  // Kind 1, with kind 19 after it for a state that broke a cast.
  assert frames_of(control_logged(unit:, breaks: False).1)
    == [the_control_frame(unit:)]
    as "kind 1 goes out"
  assert frames_of(control_logged(unit:, breaks: True).1)
    == [the_control_frame(unit:), the_interrupt_frame(unit:)]
    as "kind 19 goes out after kind 1"
  // Kinds 18 and 14.
  assert frames_of(
      effects_carried(unit:, effects: [
        cast_frame.immunity_logged(
          caster_unit_id: unit.unit_id,
          unit_id: another_player,
          spell4_id: spell,
        ),
      ]),
    )
    == [
      cast_frame.immunity_logged_frame(
        caster_unit_id: unit.unit_id,
        unit_id: another_player,
        spell4_id: spell,
      ),
    ]
    as "kind 18 goes out"
  assert frames_of(
      effects_carried(unit:, effects: [
        cast_frame.armor_logged(
          caster_unit_id: unit.unit_id,
          unit_id: another_player,
          spell4_id: spell,
          amount: 2,
        ),
      ]),
    )
    == [
      cast_frame.armor_logged_frame(
        caster_unit_id: unit.unit_id,
        unit_id: another_player,
        spell4_id: spell,
        amount: 2,
      ),
    ]
    as "kind 14 goes out"
  // Kind 15, a drain's blow.
  let drain = drain_log(caster_unit_id: unit.unit_id, unit_id: another_player)
  let assert [written] =
    frames_of(
      effects_carried(unit:, effects: [
        cast_frame.transference_logged(log: drain),
      ]),
    )
    as "kind 15 goes out"
  assert combat_log.decode(written.body)
    == Ok(CombatLog(entry: combat_log_entry.Transference(drain)))
    as "as the entry of type 15"
  // Kinds 22 and 23 of the unit's own life.
  assert frames_of(
      own_life_logged(unit:, written: [
        player_life.OwnDeathLogged,
        player_life.OwnCameBackLogged,
      ]),
    )
    == [
      connection_frames.combat_log_frame(unit_id: unit.unit_id, died: True),
      connection_frames.combat_log_frame(unit_id: unit.unit_id, died: False),
    ]
    as "kinds 22 and 23 go out"
  // Kind 24 of another player's stealth.
  let viewing = viewing_another(unit)
  assert list.contains(
    frames_of(viewer_told(
      unit: viewing,
      news: unit_news.Stealth(stealthed: True),
    )),
    connection_frames.stealth_logged_frame(
      unit_id: another_player,
      exiting: False,
    ),
  )
    as "kind 24 goes out"
}

/// The type 15 entry of a blow of 9 damage that paid no heal.
fn drain_log(
  caster_unit_id caster_unit_id: Int,
  unit_id unit_id: Int,
) -> combat_log_transference.CombatLogTransference {
  cast_frame.transference_log(
    caster_unit_id:,
    unit_id:,
    spell4_id: the_spell,
    damage: cast_support.landed_damage(
      amount: 9,
      killed: 0,
      combat_result: combat_result.Hit,
      damage_type: damage_type.Tech,
    ),
    heals: [],
  )
}

pub fn a_viewer_reads_another_players_drain_unless_its_options_hide_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let viewing = viewing_another(unit)
  let log = drain_log(caster_unit_id: another_player, unit_id: a_creature)
  let news = unit_news.DrainLogged(log:)
  let assert [written] = frames_of(viewer_told(unit: viewing, news:))
    as "a viewer that shows the caster reads its drain"
  assert combat_log.decode(written.body)
    == Ok(CombatLog(entry: combat_log_entry.Transference(log)))
    as "as the caster reads it"
  // 0x800 is the bit of kind 15 (`CombatLogFilter`).
  let hiding =
    unit_state.State(
      ..viewing,
      combat_log: Options(hides_other_players: 0, hidden_kinds: 0x800),
    )
  assert frames_of(viewer_told(unit: hiding, news:)) == []
    as "the viewer's own options hide it"
  let away = unit_state.State(..unit, readiness: readiness.ClientReady)
  assert frames_of(viewer_told(unit: away, news:)) == []
    as "a unit that does not show the caster reads nothing"
}

pub fn a_hidden_death_entry_is_not_written_and_the_other_frames_still_are_test() -> Nil {
  use <- owned_test.run(60_000)
  let open = unit_take_support.entered()
  let hidden = kinds_sent(unit: open, kinds: 0x2000)
  let written = [
    player_life.OwnDeathState(dead: True),
    player_life.OwnDeathLogged,
    player_life.OwnCameBackLogged,
    player_life.OwnDeathState(dead: False),
  ]
  let death_entry =
    out.Write(frame: connection_frames.combat_log_frame(
      unit_id: open.unit_id,
      died: True,
    ))
  let shown_outs = own_life_logged(unit: open, written:)
  assert list.contains(shown_outs, death_entry)
    as "with no bit set the death entry is written"
  assert own_life_logged(unit: hidden, written:)
    == list.filter(shown_outs, fn(out) { out != death_entry })
    as "with 0x2000 set only the death entry is dropped; the coming back entry and the other frames are written"
  // Another player's death, seen by a viewer.
  let viewing = viewing_another(open)
  let other_death =
    out.Write(frame: connection_frames.combat_log_frame(
      unit_id: another_player,
      died: True,
    ))
  assert list.contains(
    viewer_told(unit: viewing, news: unit_news.DeathLogged),
    other_death,
  )
    as "with no bit set a viewer writes another player's death entry"
  assert !list.contains(
    viewer_told(unit: viewing_another(hidden), news: unit_news.DeathLogged),
    other_death,
  )
    as "with 0x2000 set a viewer does not"
  assert viewer_told(
      unit: viewing_another(hidden),
      news: unit_news.CameBackLogged,
    )
    == viewer_told(unit: viewing, news: unit_news.CameBackLogged)
    as "and the coming back entry is written as before"
}

pub fn a_hidden_cc_state_entry_is_not_written_but_the_state_is_applied_test() -> Nil {
  use <- owned_test.run(60_000)
  let open = unit_take_support.entered()
  let hidden = kinds_sent(unit: open, kinds: 0x2)
  let #(open_unit, open_outs) = control_logged(unit: open, breaks: True)
  let #(hidden_unit, hidden_outs) = control_logged(unit: hidden, breaks: True)
  assert frames_of(open_outs)
    == [the_control_frame(unit: open), the_interrupt_frame(unit: open)]
    as "with no bit set both entries are written"
  assert frames_of(hidden_outs) == [the_interrupt_frame(unit: hidden)]
    as "with 0x2 set the kind 1 entry is dropped and the kind 19 entry is written"
  assert others_than_frames(hidden_outs) == others_than_frames(open_outs)
    as "the timer that ends the state is started as before"
  assert hidden_unit.cast == open_unit.cast
    as "the cast rule's state, which holds the armed end of the state, is as before"
}

// ---- the replay ----

pub fn the_recorded_world_entry_options_replay_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(received, _) = support.committed_frames(game_connection.rule_name)
  let options =
    list.filter_map(received, fn(received) {
      case received.message {
        client_message.WorldEntryOptions(message:) -> Ok(message)
        _ -> Error(Nil)
      }
    })
  assert options
    == [
      WorldEntryOptions(
        input_flags: 11,
        combat_log_hides_other_players: 1,
        combat_log_hidden_kinds: 0,
      ),
    ]
    as "the committed session's 0xD5 (seq 132): input flags 11, the flag 1 and no kind"
  let assert [recorded] = options
  let unit =
    world_entry(
      unit: unit_take_support.entered(),
      flag: recorded.combat_log_hides_other_players,
      kinds: recorded.combat_log_hidden_kinds,
    )
  assert unit.combat_log == Options(hides_other_players: 1, hidden_kinds: 0)
    as "the unit keeps it"
  list.each(all_kinds(), fn(kind) {
    assert shown(options: unit.combat_log, kind:, unit_id: own)
      as {
        "no entry is hidden: kind "
        <> int.to_string(kind)
        <> " for the own unit"
      }
  })
  list.each(kind_bits(), fn(row) {
    assert shown(options: unit.combat_log, kind: row.0, unit_id: another_player)
      as {
        "no entry is hidden: kind "
        <> int.to_string(row.0)
        <> " for another player"
      }
  })
}

// ---- a state a player's armor blocked ----

pub fn a_state_a_players_armor_blocked_is_logged_to_the_player_with_the_points_taken_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row: the points of a type 52 row on property 44, the armor the state removes, then
  // the line's points and result and the armor stat 21 tells.
  let rows = [
    #(
      "a stun that takes a point",
      1,
      1,
      1,
      crowd_control_result.TargetInterruptArmorReduced,
      [0],
    ),
    #(
      "a state that removes nothing",
      1,
      0,
      0,
      crowd_control_result.TargetInterruptArmorBlocked,
      [],
    ),
    #(
      "infinite armor",
      -1,
      1,
      0,
      crowd_control_result.TargetInfiniteInterruptArmor,
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, maximum, removes, points, result, armor) = row
    let unit = unit_take_support.entered()
    let #(life, effects) = stunned(unit:, maximum:, removes:)
    let unit = unit_state.State(..unit, life:)
    let outs = life_logged(unit:, effects:)
    let assert [logged, ..stats] = armor_frames(outs)
      as { name <> ": the line comes first" }
    let assert Ok(decoded) = combat_log.decode(logged.body)
      as "the 0x247 decodes"
    assert logged.message_id == combat_log.message_id
      && decoded
      == CombatLog(
        entry: combat_log_entry.CcState(CombatLogCcState(
          state: crowd_control_state.Stun,
          removed: 0,
          interrupt_armor_hit: points,
          result:,
          diminishing_returns_id: 0,
          caster_unit_id: 7,
          target_unit_id: unit.unit_id,
          spell4_id: spawn_support.beast_attack().spell4_id.value,
          combat_result: combat_result.Hit,
        )),
      )
      as name
    assert list.map(stats, interrupt_armor_told) == armor as name
    // With the kind turned off the line alone goes.
    let hidden =
      unit_state.State(
        ..unit,
        // 0x2 is the bit of kind 1 (`CombatLogFilter`).
        combat_log: Options(hides_other_players: 0, hidden_kinds: 0x2),
      )
    assert armor_frames(life_logged(unit: hidden, effects:)) == stats
      as { name <> ": hidden, the stat 21 stays" }
    assert list.all(effects, fn(effect) {
      case effect {
        player_life.StatesLanded(..) -> False
        _ -> True
      }
    })
      as { name <> ": and the state stays blocked" }
  })
}

/// The unit's life with the armor of a row of `maximum` points (-1 infinite), struck by the
/// creature's stun of Spell4 54595 (Spell4Effects 129426) that removes `removes` armor.
fn stunned(
  unit unit: unit_state.State,
  maximum maximum: Int,
  removes removes: Int,
) -> #(player_life.Life, List(player_life.Effect)) {
  let properties =
    unit_properties.apply(
      properties: unit.properties,
      source: cast_support.source_of(cast_id: 1, effect_id: 199_192),
      modifier: unit_properties.interrupt_armor_modifier(points: maximum),
    ).0
  let #(life, _) = player_life.properties_changed(life: unit.life, properties:)
  player_life_support.struck_carrying(
    life:,
    offence: player_life_support.without_blows(),
    states: [crowd_control_support.beast_stun_landed(removes:)],
    cast_id: 2,
  )
}

fn life_logged(
  unit unit: unit_state.State,
  effects effects: List(player_life.Effect),
) -> List(Out) {
  life_effect.life_effects(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    effects:,
  )
}

/// The 0x247 and 0x938 frames among the outs, in order.
fn armor_frames(outs: List(Out)) -> List(Frame) {
  list.filter(frames_of(outs), fn(frame) {
    frame.message_id == combat_log.message_id
    || frame.message_id == unit_stat_changed.message_id
  })
}

/// The Interrupt Armor a 0x938 tells.
fn interrupt_armor_told(frame: Frame) -> Int {
  let assert Ok(changed) = unit_stat_changed.decode(frame.body)
    as "a 0x938 decodes"
  let assert unit_stat_change.InterruptArmor(UnitStatInterruptArmor(value:)) =
    changed.change
  value
}
