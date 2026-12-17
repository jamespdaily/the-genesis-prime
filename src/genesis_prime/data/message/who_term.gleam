//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A union inside a message body: one term of a /who search: the kind in 4
//// bits picks the layout of its value, and the client's writer fails on a kind
//// of 9 or more. Its variants are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x140c1ed80` names the union.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/who_term_class.{type WhoTermClass}
import genesis_prime/data/message/who_term_faction.{type WhoTermFaction}
import genesis_prime/data/message/who_term_guild.{type WhoTermGuild}
import genesis_prime/data/message/who_term_level.{type WhoTermLevel}
import genesis_prime/data/message/who_term_path.{type WhoTermPath}
import genesis_prime/data/message/who_term_player.{type WhoTermPlayer}
import genesis_prime/data/message/who_term_race.{type WhoTermRace}
import genesis_prime/data/message/who_term_word.{type WhoTermWord}
import genesis_prime/data/message/who_term_zone.{type WhoTermZone}
import gleam/pair
import gleam/result

/// One item of the union: its first 4 bits are its kind, which picks the
/// variant, and the variant's record reads them again as its first field. A
/// kind no variant has is refused.
pub type WhoTerm {
  /// Kind 0, read by `who_term_level`. The fact file's `0x140c1ed80` names the
  /// kind.
  Level(WhoTermLevel)
  /// Kind 1, read by `who_term_race`. The fact file's `0x140c1ed80` names the
  /// kind.
  Race(WhoTermRace)
  /// Kind 2, read by `who_term_path`. The fact file's `0x140c1ed80` names the
  /// kind.
  Path(WhoTermPath)
  /// Kind 3, read by `who_term_class`. The fact file's `0x140c1ed80` names the
  /// kind.
  Class(WhoTermClass)
  /// Kind 4, read by `who_term_zone`. The fact file's `0x140c1ed80` names the
  /// kind.
  Zone(WhoTermZone)
  /// Kind 5, read by `who_term_guild`. The fact file's `0x140c1ed80` names the
  /// kind.
  Guild(WhoTermGuild)
  /// Kind 6, read by `who_term_player`. The fact file's `0x140c1ed80` names the
  /// kind.
  Player(WhoTermPlayer)
  /// Kind 7, read by `who_term_word`. The fact file's `0x140c1ed80` names the
  /// kind.
  Word(WhoTermWord)
  /// Kind 8, read by `who_term_faction`. The fact file's `0x140c1ed80` names
  /// the kind.
  Faction(WhoTermFaction)
}

/// Writes the variant's record to the stream.
pub fn write(writer writer: Writer, record record: WhoTerm) -> Writer {
  case record {
    Level(variant) -> who_term_level.write(writer, variant)
    Race(variant) -> who_term_race.write(writer, variant)
    Path(variant) -> who_term_path.write(writer, variant)
    Class(variant) -> who_term_class.write(writer, variant)
    Zone(variant) -> who_term_zone.write(writer, variant)
    Guild(variant) -> who_term_guild.write(writer, variant)
    Player(variant) -> who_term_player.write(writer, variant)
    Word(variant) -> who_term_word.write(writer, variant)
    Faction(variant) -> who_term_faction.write(writer, variant)
  }
}

/// Reads the item from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoTerm, Reader), DecodeError) {
  use kind <- result.try(bit_stream.peek_unsigned(reader, 4))
  case kind {
    0 -> reader |> who_term_level.read |> result.map(pair.map_first(_, Level))
    1 -> reader |> who_term_race.read |> result.map(pair.map_first(_, Race))
    2 -> reader |> who_term_path.read |> result.map(pair.map_first(_, Path))
    3 -> reader |> who_term_class.read |> result.map(pair.map_first(_, Class))
    4 -> reader |> who_term_zone.read |> result.map(pair.map_first(_, Zone))
    5 -> reader |> who_term_guild.read |> result.map(pair.map_first(_, Guild))
    6 -> reader |> who_term_player.read |> result.map(pair.map_first(_, Player))
    7 -> reader |> who_term_word.read |> result.map(pair.map_first(_, Word))
    8 ->
      reader
      |> who_term_faction.read
      |> result.map(pair.map_first(_, Faction))
    _ -> Error(bit_stream.UnexpectedValue(field: "who_term", value: kind))
  }
}
