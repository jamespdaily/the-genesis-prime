//// The no-decode rule (`code_rule/no_decode_in_rules`): the planted cases show
//// what a breach is for an owner whose switch is on, and the rule modules of the
//// owners that are on are read against it.

import code_rule/no_decode_in_rules
import code_rule/planted
import code_rule/source.{SourceFile}
import genesis_prime/game/routing.{Character, CharacterAfterUnit, Link, Unit}
import gleam/list
import owned_test
import unitest

const path = "src/genesis_prime/game/planted.gleam"

pub fn a_rule_module_of_an_enforced_owner_decodes_no_client_message_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #(
        [
          "import genesis_prime/message/play_character",
          "",
          "pub fn take(body: BitArray) {",
          "  play_character.decode(body)",
          "}",
        ],
        [Link],
        Link,
        [4],
        "a call of a message module's decode is a breach",
      ),
      #(
        [
          "import genesis_prime/message/play_character as play",
          "",
          "pub fn take(body: BitArray) {",
          "  list.map([body], play.decode)",
          "}",
        ],
        [Link],
        Link,
        [4],
        "a decode of a message module under an alias, given as a value, is a breach",
      ),
      #(
        [
          "import genesis_prime/message/bit_stream",
          "",
          "pub type Refusal {",
          "  NotRead(error: bit_stream.DecodeError)",
          "}",
        ],
        [Link],
        Link,
        [4],
        "the name of a decode error is a breach",
      ),
      #(
        [
          "import genesis_prime/message/bit_stream.{type DecodeError}",
          "",
          "pub type Refusal {",
          "  NotRead(error: DecodeError)",
          "}",
        ],
        [Link],
        Link,
        [1, 4],
        "the name of a decode error imported bare is a breach at the import and the use",
      ),
      #(
        [
          "import genesis_prime/message/bit_stream",
          "",
          "pub fn describe(error: Error) {",
          "  bit_stream.describe_decode(error:)",
          "}",
        ],
        [Link],
        Link,
        [4],
        "the sentence of a decode error is a breach",
      ),
      #(
        [
          "import genesis_prime/game/intent/link",
          "import genesis_prime/message/bit_stream",
          "import genesis_prime/message/play_character",
          "",
          "// play_character.decode(body) and bit_stream.DecodeError are read in the link.",
          "pub fn frame(request: PlayCharacter) {",
          "  link.decode(message_id: 1, body: <<>>)",
          "  bit_stream.must(request, play_character.encode)",
          "}",
        ],
        [Link],
        Link,
        [],
        "the intent module's decode, an encode and a comment are no breach",
      ),
      #(
        [
          "import genesis_prime/message/quest_accept",
          "",
          "pub fn take(body: BitArray) {",
          "  quest_accept.decode(body)",
          "}",
        ],
        [Character, CharacterAfterUnit],
        Character,
        [4],
        "a call of a message module's decode in a rule of the character is a breach",
      ),
      #(
        [
          "import genesis_prime/message/vendor_sale as sale",
          "",
          "pub fn take(body: BitArray) {",
          "  sale.decode(body)",
          "}",
        ],
        [Character, CharacterAfterUnit],
        CharacterAfterUnit,
        [4],
        "a call of a message module's decode in a rule of the character after the unit is a breach",
      ),
      #(
        [
          "import genesis_prime/message/camp_request",
          "",
          "pub fn take(body: BitArray) {",
          "  camp_request.decode(body)",
          "}",
        ],
        [Link, Unit],
        Unit,
        [4],
        "a decode in the rule of the unit is a breach when the unit's switch is on",
      ),
      #(
        [
          "import genesis_prime/message/play_character",
          "",
          "pub fn take(body: BitArray) {",
          "  play_character.decode(body)",
          "}",
        ],
        [Link],
        Unit,
        [],
        "the rule of an owner that is not on decodes as it did",
      ),
      #(
        [
          "import genesis_prime/message/play_character",
          "",
          "pub fn take(body: BitArray) {",
          "  play_character.decode(body)",
          "}",
        ],
        [],
        Link,
        [],
        "with the link's switch off, nothing is a breach",
      ),
    ],
    fn(row) {
      let #(lines, enforced, owner, expected, reason) = row
      assert planted.lines(no_decode_in_rules.breaches(
          file: planted.file(path, lines),
          owner:,
          enforced:,
        ))
        == expected
        as reason
    },
  )
  // The rule modules of every owner whose switch is on.
  assert list.contains(no_decode_in_rules.enforced, Link)
    as "the link's switch is on"
  assert list.contains(no_decode_in_rules.enforced, Character)
    as "the character's switch is on"
  assert list.contains(no_decode_in_rules.enforced, CharacterAfterUnit)
    as "the switch of the character after the unit is on"
  assert list.contains(no_decode_in_rules.enforced, Unit)
    as "the unit's switch is on"
  list.each(no_decode_in_rules.enforced, fn(owner) {
    let modules = no_decode_in_rules.modules(owner:)
    assert modules != [] as "an enforced owner has rule modules to read"
    list.each(modules, fn(module_path) {
      let file = SourceFile(path: module_path, text: source.read(module_path))
      assert no_decode_in_rules.breaches(
          file:,
          owner:,
          enforced: no_decode_in_rules.enforced,
        )
        == []
        as {
          module_path <> " decodes a client message or names a decode error"
        }
    })
  })
}
