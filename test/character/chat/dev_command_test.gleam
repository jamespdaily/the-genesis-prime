//// The development chat commands' grammar (`genesis_prime/character/chat/dev_command`):
//// which `!` lines are commands and which are refused. The commands are a test
//// tool of the server's own choosing (for the play container), so the expected
//// values are the design's choices, stated by the module's doc comment: `!` then a word, then
//// its arguments split at spaces; `summon` takes one whole decimal number, a
//// Creature2 id, and then optionally a second, the level; the word is read as typed, in lower case; a line the grammar
//// refuses is answered, never said. The one Creature2 id, 75048, is Commander
//// Durek's, the live check's creature. `level` and `xp` each take one whole
//// decimal number. The highest level is 50 (GameFormula 145 dataint0) and the
//// experience of level 50 is 26,360,090 (XpPerLevel row 50, minXpForLevel). `quest` takes one
//// whole decimal number, a Quest2 id, and the word `done`; Quest2 5972 is a row of the
//// fixture and 999999 is none (the client refuses an unknown quest: `opcode.0x35c`,
//// FindQuestById fails 0xa00b0001).

import genesis_prime/character/chat/dev_command.{
  AccountCurrencyTakesATypeAndATotal, AccountCurrencyTotalAboveColumn,
  AccountCurrencyTypeIsNotKept, AxisX, AxisY, AxisZ, CompleteQuest, Coordinates,
  CurrencyAmountAboveCap, CurrencyAmountAboveColumn,
  CurrencyTakesATypeAndAnAmount, CurrencyTypeIsNotKept, ExperienceOutOfRange,
  ExperienceTakesAWholeNumber, GiveItem, Go, GoTakesAPlace, ItemCountIsZero,
  ItemHasNoRow, ItemIsAProxy, ItemTakesAnItem2IdAndACount, LevelOutOfRange,
  LevelTakesAWholeNumber, Named, NoQuest2Row, PathExperience,
  PathExperienceTakesAWholeNumber, PositionOutsideTheBox,
  QuestTakesAQuest2IdAndDone, RaiseToExperience, RaiseToLevel, RevokeTitle,
  Settle, SettleTakesNoWords, SummonLevelIsNotAWholeNumber,
  SummonTakesACreature2Id, Title, TitleRevokeTakesAWholeNumber,
  TitleTakesAWholeNumber, UnknownCommand, WorldHasNoRow, WorldLocation2HasNoRow,
  WorldZoneHasNoRow,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/id.{
  AccountCurrencyTypeId, Creature2Id, CurrencyTypeId, Item2Id, Quest2Id,
}
import genesis_prime/data/world/start_place
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import qcheck
import support/client_tables
import support/fixture_tables
import support/planted_table.{Float, Integer}
import tools/owned_test
import unitest

fn parsed(text: String) -> Result(dev_command.Command, dev_command.Refusal) {
  dev_command.parse(text: bit_stream.utf16_units(text))
}

pub fn a_line_is_a_command_only_when_its_first_unit_is_a_bang_test() -> Nil {
  use <- owned_test.run(5000)
  assert dev_command.is_command(text: bit_stream.utf16_units("!summon 75048"))
    as "the grammar: `!` first"
  assert dev_command.is_command(text: bit_stream.utf16_units("!"))
  assert !dev_command.is_command(text: bit_stream.utf16_units(" !summon 75048"))
    as "a line that opens with a space is a line to say"
  assert !dev_command.is_command(text: bit_stream.utf16_units("Hello!"))
  assert !dev_command.is_command(text: [])
}

pub fn summon_takes_a_creature2_id_and_an_optional_level_as_whole_decimal_numbers_test() -> Nil {
  use <- owned_test.run(5000)
  assert parsed("!summon 75048")
    == Ok(dev_command.Summon(creature2_id: Creature2Id(75_048), level: None))
    as "the grammar: summon takes one whole decimal number, and with no level the summon is as before"
  assert parsed("!summon 0") == Ok(dev_command.Summon(Creature2Id(0), None))
    as "the number is any whole number: whether a Creature2 row has it is the map's check"
  assert parsed("!summon 007") == Ok(dev_command.Summon(Creature2Id(7), None))
    as "leading zeros are still a decimal number"
  assert parsed("!summon 75048 3")
    == Ok(dev_command.Summon(creature2_id: Creature2Id(75_048), level: Some(3)))
    as "the grammar: a second whole decimal number is the level"
  assert parsed("!summon  75048   03 ")
    == Ok(dev_command.Summon(creature2_id: Creature2Id(75_048), level: Some(3)))
    as "spaces split the words and leading zeros are still a decimal number"
  assert parsed("!summon 75048 0")
    == Ok(dev_command.Summon(creature2_id: Creature2Id(75_048), level: Some(0)))
    as "the level is any whole number: whether a CreatureLevel row has it is the map's check"
}

pub fn level_and_experience_take_whole_decimal_numbers_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("!level 4", Ok(RaiseToLevel(level: 4)), "a level is one whole number"),
      #(
        "!xp 2859",
        Ok(RaiseToExperience(experience: 2859)),
        "an experience is one whole number",
      ),
      #("!level", Error(LevelTakesAWholeNumber), "no argument"),
      #("!level 4 5", Error(LevelTakesAWholeNumber), "two arguments"),
      #("!xp 1x", Error(ExperienceTakesAWholeNumber), "a letter in the number"),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
}

/// A unit that is no ASCII digit and no space (which would split the word).
fn not_a_digit(unit: Int) -> Int {
  use <- bool.guard(unit >= 0x30 && unit <= 0x39 || unit == 0x20, 0x41)
  unit
}

pub fn a_number_with_any_other_unit_than_an_ascii_digit_is_refused_or_checked_not_crashed_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let digits =
    qcheck.generic_list(
      qcheck.bounded_int(from: 0x30, to: 0x39),
      qcheck.bounded_int(from: 0, to: 4),
    )
  use #(level_word, before, bad, after) <- qcheck.given(qcheck.tuple4(
    qcheck.bool(),
    digits,
    qcheck.map(qcheck.bounded_int(from: 0, to: 0xFFFF), not_a_digit),
    digits,
  ))
  let word = case level_word {
    True -> "!level "
    False -> "!xp "
  }
  let text = list.flatten([bit_stream.utf16_units(word), before, [bad], after])
  assert dev_command.parse(text:)
    == Error(case level_word {
      True -> LevelTakesAWholeNumber
      False -> ExperienceTakesAWholeNumber
    })
    as "the grammar: a number is ASCII digits only, whatever unit sits among them"
}

pub fn item_takes_an_item2_id_and_an_optional_count_as_whole_decimal_numbers_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "!item 90021",
        Ok(GiveItem(item2_id: Item2Id(90_021), count: 1)),
        "no count is a count of 1",
      ),
      #(
        "!item 90021 3",
        Ok(GiveItem(item2_id: Item2Id(90_021), count: 3)),
        "an Item2 id and a count",
      ),
      #("!item", Error(ItemTakesAnItem2IdAndACount), "no argument"),
      #("!item 1 2 3", Error(ItemTakesAnItem2IdAndACount), "three arguments"),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
}

pub fn quest_takes_a_quest2_id_and_the_word_done_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "!quest 5972 done",
        Ok(CompleteQuest(quest2_id: Quest2Id(5972))),
        "a Quest2 id and the word done",
      ),
      #(
        "!quest 5972",
        Error(QuestTakesAQuest2IdAndDone),
        "no word after the id",
      ),
      #("!quest", Error(QuestTakesAQuest2IdAndDone), "no argument"),
      #(
        "!quest 5972 finish",
        Error(QuestTakesAQuest2IdAndDone),
        "a word other than done",
      ),
      #("!quest 5972 Done", Error(QuestTakesAQuest2IdAndDone), "read as typed"),
      #(
        "!quest x done",
        Error(QuestTakesAQuest2IdAndDone),
        "an id that is no number",
      ),
      #(
        "!quest 5972 done now",
        Error(QuestTakesAQuest2IdAndDone),
        "a third word",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
}

pub fn settle_with_no_words_after_it_parses_to_settle_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("!settle", Ok(Settle), "the word alone"),
      #("!settle ", Ok(Settle), "a space after the word holds no word"),
      #("!settle   ", Ok(Settle), "a run of spaces is one split"),
      #(
        "!SETTLE",
        Error(UnknownCommand),
        "the word is read as typed, in lower case",
      ),
      #("!Settle", Error(UnknownCommand), "no capital letter in the word"),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
  assert refused("!settle") == Ok(Settle)
    as "the tables hold nothing that refuses a settle"
}

pub fn settle_with_any_words_after_it_is_refused_with_a_system_line_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    ["!settle 1", "!settle now", "!settle  1 2", "!settle 35"],
    fn(text) {
      assert parsed(text) == Error(SettleTakesNoWords)
        as "a word after settle is refused, as the other commands refuse words they do not take"
    },
  )
  assert dev_command.describe(refusal: SettleTakesNoWords)
    == "!settle takes no words after it"
    as "the line the player reads names the command and what it takes"
}

pub fn a_pathxp_line_with_one_whole_number_parses_to_its_amount_test() -> Nil {
  use <- owned_test.run(5000)
  let forty_digits = string.repeat("9", times: 40)
  let assert Ok(forty_nines) = int.parse(forty_digits)
  list.each(
    [
      #(
        "!pathxp 270",
        Ok(PathExperience(amount: 270)),
        "the amount is one whole number, read as `!xp`'s is",
      ),
      #(
        "!pathxp 0",
        Ok(PathExperience(amount: 0)),
        "0 parses; the rule answers it, as a gain that adds nothing",
      ),
      #(
        "!pathxp " <> forty_digits,
        Ok(PathExperience(amount: forty_nines)),
        "a number has any length; the rule caps the total, so the grammar refuses none",
      ),
      #(
        "!pathxp 270   ",
        Ok(PathExperience(amount: 270)),
        "spaces after the number hold no word",
      ),
      #(
        "!pathxp   270",
        Ok(PathExperience(amount: 270)),
        "a run of spaces is one split",
      ),
      #(
        "!PATHXP 270",
        Error(UnknownCommand),
        "the word is read as typed, in lower case",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
  assert refused("!pathxp " <> forty_digits)
    == Ok(PathExperience(amount: forty_nines))
    as "the tables refuse no amount: the rule's cap answers a huge one, so `checked` holds no arm for it"
}

pub fn pathxp_with_anything_but_one_whole_number_is_refused_with_a_system_line_test() -> Nil {
  use <- owned_test.run(5000)
  let arabic_indic_five = "\u{0665}"
  list.each(
    [
      #("!pathxp", "no argument"),
      #("!pathxp ", "no argument, a space after the word"),
      #("!pathxp 5 6", "two arguments"),
      #("!pathxp -5", "a sign is no digit: no negative gain"),
      #("!pathxp +5", "a plus is no digit"),
      #("!pathxp 1.5", "a fraction"),
      #("!pathxp 5x", "a letter in the number"),
      #("!pathxp 0x10", "a prefix"),
      #(
        "!pathxp " <> arabic_indic_five,
        "another script's digit is no ASCII digit",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == Error(PathExperienceTakesAWholeNumber) as row.1
    },
  )
}

pub fn a_title_line_with_one_whole_number_parses_to_its_id_test() -> Nil {
  use <- owned_test.run(5000)
  let forty_digits = string.repeat("9", times: 40)
  let assert Ok(forty_nines) = int.parse(forty_digits)
  list.each(
    [
      #("!title 5", Ok(Title(id: 5)), "the id is one whole number"),
      #(
        "!title 0",
        Ok(Title(id: 0)),
        "0 parses; the rule refuses it, as an id with no CharacterTitle row",
      ),
      #(
        "!title " <> forty_digits,
        Ok(Title(id: forty_nines)),
        "a number has any length; the rule refuses an id with no row, so the grammar refuses none",
      ),
      #("!title 5   ", Ok(Title(id: 5)), "spaces after the number hold no word"),
      #(
        "!TITLE 5",
        Error(UnknownCommand),
        "the word is read as typed, in lower case",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
}

pub fn title_with_anything_but_one_whole_number_is_refused_with_a_system_line_test() -> Nil {
  use <- owned_test.run(5000)
  let arabic_indic_five = "\u{0665}"
  list.each(
    [
      #("!title", "no argument"),
      #("!title ", "no argument, a space after the word"),
      #("!title 5x", "a letter in the number"),
      #("!title 5 6", "two numbers"),
      #("!title -5", "a sign is no digit: no negative id"),
      #(
        "!title " <> arabic_indic_five,
        "another script's digit is no ASCII digit",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == Error(TitleTakesAWholeNumber) as row.1
    },
  )
  assert dev_command.describe(refusal: TitleTakesAWholeNumber)
    == "!title takes one whole number, a CharacterTitle id, as !title 12"
    as "the line the player reads names the command and what it takes"
}

pub fn a_revoke_line_with_one_whole_number_parses_to_its_id_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("!title revoke 5", Ok(RevokeTitle(id: 5)), "the id is one whole number"),
      #(
        "!title revoke 5  ",
        Ok(RevokeTitle(id: 5)),
        "spaces after the number hold no word",
      ),
      #(
        "!title revoke 0",
        Ok(RevokeTitle(id: 0)),
        "0 parses; the rule finds no such title held",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
  list.each(
    [
      #("!title revoke", "no argument"),
      #("!title revoke 5x", "a letter in the number"),
      #("!title revoke 5 6", "two numbers"),
      #("!title revoke -5", "a sign is no digit"),
    ],
    fn(row) {
      assert parsed(row.0) == Error(TitleRevokeTakesAWholeNumber) as row.1
    },
  )
  assert dev_command.describe(refusal: TitleRevokeTakesAWholeNumber)
    == "!title revoke takes one whole number, a CharacterTitle id, as !title revoke 12"
    as "the line the player reads names the command and what it takes"
}

fn currency(type_id: Int, amount: Int) -> dev_command.Command {
  dev_command.SetCurrency(currency_type_id: CurrencyTypeId(type_id), amount:)
}

pub fn currency_takes_a_type_and_an_amount_as_whole_decimal_numbers_test() -> Nil {
  use <- owned_test.run(60_000)
  assert refused("!currency 1 500001") == Ok(currency(1, 500_001))
    as "CurrencyType 1 has capAmount 0, which is no cap for a full character (`0x1403b59f0`)"
  list.each(
    [
      #(
        "!currency 1 5000",
        Ok(currency(1, 5000)),
        "a currency type and an amount, each one whole decimal number",
      ),
      #(
        "!currency 1",
        Error(CurrencyTakesATypeAndAnAmount),
        "the amount is missing: a usage refusal",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
}

fn account_currency(type_id: Int, total: Int) -> dev_command.Command {
  dev_command.SetAccountCurrency(
    account_currency_type_id: AccountCurrencyTypeId(type_id),
    total:,
  )
}

/// The most the account_currency amount column (a bigint) holds.
const column_limit = 9_223_372_036_854_775_807

pub fn account_currency_takes_a_type_and_a_total_as_whole_decimal_numbers_within_the_column_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "!currency account 9 60",
        Ok(account_currency(9, 60)),
        "the word account, then an account currency type and a total, each one whole decimal number",
      ),
      #(
        "!currency 9 60",
        Ok(currency(9, 60)),
        "no word account: the character's command, unchanged",
      ),
      #(
        "!currency account",
        Error(AccountCurrencyTakesATypeAndATotal),
        "the type and the total are missing",
      ),
      #(
        "!currency account 9",
        Error(AccountCurrencyTakesATypeAndATotal),
        "the total is missing",
      ),
      #(
        "!currency account 9 60 1",
        Error(AccountCurrencyTakesATypeAndATotal),
        "a word more",
      ),
      #(
        "!currency account 9 -1",
        Error(AccountCurrencyTakesATypeAndATotal),
        "a sign: the column is not below 0 and the grammar has no sign",
      ),
      #(
        "!currency account 9 sixty",
        Error(AccountCurrencyTakesATypeAndATotal),
        "a total that is no number",
      ),
      #(
        "!currency account nine 60",
        Error(AccountCurrencyTakesATypeAndATotal),
        "a type that is no number",
      ),
      #(
        "!currency account 9 6.5",
        Error(AccountCurrencyTakesATypeAndATotal),
        "a point",
      ),
      #(
        "!currency account 9 0",
        Ok(account_currency(9, 0)),
        "a total of 0 is the column's lowest",
      ),
      #(
        "!currency account 9 9223372036854775807",
        Ok(account_currency(9, column_limit)),
        "2^63 - 1, the column's highest (a bigint) and the 64-bit total the 0x0967 holds",
      ),
      #(
        "!currency account 9 9223372036854775808",
        Error(AccountCurrencyTotalAboveColumn(
          total: 9_223_372_036_854_775_808,
          highest: column_limit,
        )),
        "one above the column",
      ),
      #(
        "!currency account 9 18446744073709551616",
        Error(AccountCurrencyTotalAboveColumn(
          total: 18_446_744_073_709_551_616,
          highest: column_limit,
        )),
        "2^64, which a 64-bit word would wrap to 0",
      ),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
}

pub fn only_the_account_currency_types_the_client_keeps_are_accepted_and_each_is_below_19_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = account_currency_type.all(tables)
  assert list.length(rows) == 17
    as "AccountCurrencyType holds the ids 1 to 9 and 11 to 18"
  list.each(rows, fn(row) {
    assert row.id < 19
      as "opcode.0x967: the id is 5 bits below 19, and the client's totals hold 19 entries"
    let line = "!currency account " <> int.to_string(row.id) <> " 60"
    let checked =
      parsed(line)
      |> result.try(fn(command) { dev_command.checked(command:, tables:) })
    assert checked == Ok(account_currency(row.id, 60))
      as {
        "row " <> int.to_string(row.id) <> " is a row of the client's table"
      }
  })
  let kept = list.map(rows, fn(row) { row.id })
  list.each([0, 10, 19, 20, 31], fn(number) {
    let line = "!currency account " <> int.to_string(number) <> " 60"
    let refusal =
      AccountCurrencyTypeIsNotKept(account_currency_type_id: number, kept:)
    assert parsed(line)
      |> result.try(fn(command) { dev_command.checked(command:, tables:) })
      == Error(refusal)
      as { "no AccountCurrencyType row " <> int.to_string(number) }
    assert dev_command.describe(refusal:)
      == "!currency account "
      <> int.to_string(number)
      <> " is no account currency type the client keeps (1 to 9 and 11 to 18)"
      as "the text lists the ids of the table's rows, as ranges"
  })
  let assert Ok(service_token) =
    account_currency_type.get(tables:, id: AccountCurrencyTypeId(9))
    as "row 9 is a row of the table"
  assert service_token.localized_text_id == 723_892
    as "AccountCurrencyType 9 is text 723892, Service Token"
}

/// A `!go` to World 22 and WorldZone 1189, rows of the client's tables, at a position.
fn at(x x: Int, y y: Int, z z: Int) -> dev_command.Command {
  Go(destination: Coordinates(world_id: 22, world_zone_id: 1189, x:, y:, z:))
}

pub fn go_takes_a_place_by_coordinates_or_by_a_world_location2_row_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "!go 22 1189 -5438 -966 -1093",
        Ok(at(x: -5438, y: -966, z: -1093)),
        "a world, a zone and three coordinates, a sign allowed on a coordinate",
      ),
      #(
        "!go 8300",
        Ok(Go(destination: Named(world_location2_id: 8300))),
        "a row",
      ),
      #("!go", Error(GoTakesAPlace), "no argument"),
      #("!go 22 1189 1 2", Error(GoTakesAPlace), "four arguments"),
      #("!go 22 1189 1 2 3 4 5 6", Error(GoTakesAPlace), "eight arguments"),
      #("!go 1.5", Error(GoTakesAPlace), "a fraction as the row"),
      #("!go 22 1189 - 2 3", Error(GoTakesAPlace), "a sign alone"),
      #("!go 22 1189 --1 2 3", Error(GoTakesAPlace), "two signs"),
      #("!go -22 1189 1 2 3", Error(GoTakesAPlace), "a sign on the world id"),
      #("!go 22 -1189 1 2 3", Error(GoTakesAPlace), "a sign on the zone id"),
      #("!go -8300", Error(GoTakesAPlace), "a sign on a row's id"),
    ],
    fn(row) {
      assert parsed(row.0) == row.1 as row.2
    },
  )
}

/// A line parsed, then checked against the fixture's tables, as the connection does.
fn refused(text: String) -> Result(dev_command.Command, dev_command.Refusal) {
  use command <- result.try(parsed(text))
  dev_command.checked(command:, tables: fixture_tables.shared())
}

pub fn a_line_the_grammar_or_the_tables_refuse_is_refused_and_answered_with_what_was_wrong_test() -> Nil {
  use <- owned_test.run(60_000)
  let huge_digits = string.repeat("9", times: 400)
  let assert Ok(huge) = int.parse(huge_digits)
  list.each(
    [
      #(
        "!teleport 1",
        UnknownCommand,
        "unknown command",
        "a word with no command",
      ),
      #(
        "!Summon 75048",
        UnknownCommand,
        "unknown command",
        "the word is read as typed, in lower case",
      ),
      #("!summons 75048", UnknownCommand, "unknown command", "a longer word"),
      #("!summo 75048", UnknownCommand, "unknown command", "a shorter word"),
      #("!!summon 75048", UnknownCommand, "unknown command", "two bangs"),
      #(
        "!summon x 3",
        SummonTakesACreature2Id,
        "!summon takes a Creature2 id and an optional level, as !summon 75048 or !summon 75048 3",
        "a creature that is no number is the usage refusal whatever the level is",
      ),
      #(
        "!summon 7x",
        SummonTakesACreature2Id,
        "!summon takes a Creature2 id and an optional level, as !summon 75048 or !summon 75048 3",
        "a creature that is no number",
      ),
      #(
        "!summon 75048 3x",
        SummonLevelIsNotAWholeNumber,
        "!summon's level is a whole number, as !summon 75048 3",
        "a level that is no number",
      ),
      #(
        "!level",
        LevelTakesAWholeNumber,
        "!level takes one whole number, a level, as !level 10",
        "no argument",
      ),
      #(
        "!xp 1x",
        ExperienceTakesAWholeNumber,
        "!xp takes one whole number, a total experience, as !xp 2860",
        "a letter in the number",
      ),
      #(
        "!level 0",
        LevelOutOfRange(level: 0, highest: 50),
        "!level 0 is outside the levels 1 to 50",
        "level 0 is below the first level",
      ),
      #(
        "!level 51",
        LevelOutOfRange(level: 51, highest: 50),
        "!level 51 is outside the levels 1 to 50",
        "GameFormula 145: the highest level is 50",
      ),
      #(
        "!level 99999999999999999999",
        LevelOutOfRange(level: 99_999_999_999_999_999_999, highest: 50),
        "!level 99999999999999999999 is outside the levels 1 to 50",
        "a number of any length parses and the table check refuses it",
      ),
      #(
        "!xp 26360091",
        ExperienceOutOfRange(experience: 26_360_091, highest: 26_360_090),
        "!xp 26360091 is above the experience of the highest level, 26360090",
        "XpPerLevel row 50: one above the highest minXpForLevel",
      ),
      #(
        "!item 1 2 3",
        ItemTakesAnItem2IdAndACount,
        "!item takes an Item2 id and an optional count, as !item 90021 or !item 90021 3",
        "three arguments",
      ),
      #(
        "!item 999999999",
        ItemHasNoRow(item2_id: Item2Id(999_999_999)),
        "!item 999999999 is no row of the Item2 table",
        "no Item2 row has the id",
      ),
      #(
        "!item 29213",
        ItemIsAProxy(item2_id: Item2Id(29_213)),
        "!item does not give a proxy item (29213): the client reads its stack limit and its deletable flag from another item, and the server reads the item's own row",
        "Item2 29213 has the proxy flag 0x4000",
      ),
      #(
        "!item 90021 0",
        ItemCountIsZero,
        "!item's count is at least 1",
        "a count of 0 gives nothing",
      ),
      #(
        "!quest 5972",
        QuestTakesAQuest2IdAndDone,
        "!quest takes a Quest2 id and the word done, as !quest 5972 done",
        "no word after the id",
      ),
      #(
        "!quest 999999 done",
        NoQuest2Row(quest2_id: Quest2Id(999_999)),
        "!quest 999999 names no Quest2 row",
        "the client refuses a quest it has no row for",
      ),
      #(
        "!currency 1",
        CurrencyTakesATypeAndAnAmount,
        "!currency takes a currency type and an amount, as !currency 1 5000",
        "the amount is missing",
      ),
      #(
        "!currency 8 1",
        CurrencyTypeIsNotKept(currency_type_id: 8),
        "!currency 8 is no currency type the client keeps (1 to 7 and 9 to 14)",
        "CurrencyType has no row 8",
      ),
      #(
        "!currency 5 12001",
        CurrencyAmountAboveCap(currency_type_id: 5, amount: 12_001, cap: 12_000),
        "!currency 5 12001 is above the most that currency holds, 12000",
        "CurrencyType 5 capAmount: Prestige stops at 12,000",
      ),
      #(
        "!currency 1 9223372036854775808",
        CurrencyAmountAboveColumn(
          amount: column_limit + 1,
          highest: column_limit,
        ),
        "!currency amount 9223372036854775808 is above the most a total can hold, 9223372036854775807",
        "the character_currency.amount column is a bigint, tested before the cap",
      ),
      #(
        "!go 22 1189 1 2",
        GoTakesAPlace,
        "!go takes a World id, a WorldZone id and x y z, as !go 22 1189 -5438 -966 -1093, or a WorldLocation2 id, as !go 8300",
        "four arguments",
      ),
      #(
        "!currency account 9",
        AccountCurrencyTakesATypeAndATotal,
        "!currency account takes an account currency type and a total, as !currency account 9 60",
        "the total is missing",
      ),
      #(
        "!currency account 9 9223372036854775808",
        AccountCurrencyTotalAboveColumn(
          total: 9_223_372_036_854_775_808,
          highest: column_limit,
        ),
        "!currency account total 9223372036854775808 is above the most a total can hold, 9223372036854775807",
        "the account_currency.amount column is a bigint",
      ),
      #(
        "!currency account 10 1",
        AccountCurrencyTypeIsNotKept(account_currency_type_id: 10, kept: [
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          9,
          11,
          12,
          13,
          14,
          15,
          16,
          17,
          18,
        ]),
        "!currency account 10 is no account currency type the client keeps (1 to 9 and 11 to 18)",
        "AccountCurrencyType has no row 10",
      ),
      #(
        "!pathxp x",
        PathExperienceTakesAWholeNumber,
        "!pathxp takes one whole number, an experience to add, as !pathxp 270",
        "an amount that is no number is the usage refusal",
      ),
      #(
        "!pathxp 5 6",
        PathExperienceTakesAWholeNumber,
        "!pathxp takes one whole number, an experience to add, as !pathxp 270",
        "two arguments are refused with the same line",
      ),
      #(
        "!go 99999 1189 0 0 0",
        WorldHasNoRow(world_id: 99_999),
        "!go: World 99999 is not in the client's tables",
        "no World row has the id",
      ),
      #(
        "!go 22 999999 0 0 0",
        WorldZoneHasNoRow(world_zone_id: 999_999),
        "!go: WorldZone 999999 is not in the client's tables",
        "no WorldZone row has the id",
      ),
      #(
        "!go 99999999",
        WorldLocation2HasNoRow(world_location2_id: 99_999_999),
        "!go: WorldLocation2 99999999 is not in the client's tables",
        "no WorldLocation2 row has the id",
      ),
      #(
        "!go 99999 999999 40000 0 0",
        WorldHasNoRow(world_id: 99_999),
        "!go: World 99999 is not in the client's tables",
        "the world is refused before the zone, and the zone before the position",
      ),
      #(
        "!go 22 999999 40000 0 0",
        WorldZoneHasNoRow(world_zone_id: 999_999),
        "!go: WorldZone 999999 is not in the client's tables",
        "the zone is refused before the position",
      ),
      #(
        "!go 22 1189 " <> huge_digits <> " 2 3",
        PositionOutsideTheBox(axis: AxisX, coordinate: huge),
        "!go: x " <> huge_digits <> " is outside -32768 to 32768",
        "a coordinate of any length parses; the check holds it one past the limit before it is a float, and the refusal names the whole number",
      ),
      #(
        "!go 22 1189 0 -2049 0",
        PositionOutsideTheBox(axis: AxisY, coordinate: -2049),
        "!go: y -2049 is outside -2048 to 2048",
        "one beyond the client's clamp on y",
      ),
    ],
    fn(row) {
      let #(line, refusal, description, reason) = row
      assert refused(line) == Error(refusal) as reason
      assert dev_command.describe(refusal:) == description as reason
    },
  )
}

/// The first id of the WorldLocation2 rows the named-place test adds, above every row of the fixture.
const planted_first = 59_001

pub fn a_named_place_is_checked_as_a_coordinate_one_is_test() -> Nil {
  use <- owned_test.run(60_000)
  let planted = [
    #([], Ok(Nil), "a row whose world, zone and position the tables hold"),
    #(
      [#("worldId", Integer(0))],
      Error(WorldHasNoRow(world_id: 0)),
      "a row in world 0, which `start_place.of_row` refuses, is refused as World 0 is",
    ),
    #(
      [#("worldZoneId", Integer(999_999))],
      Error(WorldZoneHasNoRow(world_zone_id: 999_999)),
      "a row whose zone has no WorldZone row",
    ),
    #(
      [#("worldId", Integer(99_999))],
      Error(WorldHasNoRow(world_id: 99_999)),
      "a row whose world has no World row",
    ),
    #(
      [#("position0", Float(40_000.0))],
      Error(PositionOutsideTheBox(axis: AxisX, coordinate: 40_000)),
      "a row at x 40000, outside the box",
    ),
  ]
  let rows =
    list.index_fold(planted, fixture_tables.rows(), fn(rows, row, index) {
      let assert Ok(rows) =
        fixture_tables.add(
          rows:,
          table: "WorldLocation2",
          copy_of: 8300,
          id: planted_first + index,
          with: row.0,
        )
        as "row 8300 is committed and its columns are the table's"
      rows
    })
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  list.index_fold(planted, Nil, fn(_, row, index) {
    let command =
      Go(destination: Named(world_location2_id: planted_first + index))
    let expected = case row.1 {
      Ok(Nil) -> Ok(command)
      Error(refusal) -> Error(refusal)
    }
    assert dev_command.checked(command:, tables:) == expected as row.2
  })
}

pub fn every_edge_of_the_position_box_is_accepted_and_one_beyond_it_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  use #(axis, negative, first, second) <- qcheck.given(qcheck.tuple4(
    qcheck.bounded_int(from: 0, to: 2),
    qcheck.bool(),
    qcheck.bounded_int(from: -2048, to: 2048),
    qcheck.bounded_int(from: -2048, to: 2048),
  ))
  // The box of the client's clamp: x and z 32768, y 2048 (`0x1405b5070`).
  let #(name, limit) = case axis {
    0 -> #(AxisX, 32_768)
    1 -> #(AxisY, 2048)
    _ -> #(AxisZ, 32_768)
  }
  let sign = case negative {
    True -> -1
    False -> 1
  }
  let placed = fn(value: Int) {
    case name {
      AxisX -> at(x: value, y: first, z: second)
      AxisY -> at(x: first, y: value, z: second)
      AxisZ -> at(x: first, y: second, z: value)
    }
  }
  assert dev_command.checked(command: placed(sign * limit), tables:)
    == Ok(placed(sign * limit))
    as "the edge is inside the box, whatever the other axes hold"
  assert dev_command.checked(command: placed(sign * { limit + 1 }), tables:)
    == Error(PositionOutsideTheBox(axis: name, coordinate: sign * { limit + 1 }))
    as "one whole number beyond the edge is outside it, whatever the other axes hold"
}

pub fn a_coordinate_go_keeps_the_facing_it_is_given_and_a_named_go_takes_the_rows_facing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let facing = start_place.Facing(yaw: 1.5, pitch: 0.25, roll: -0.5)
  let assert Ok(coordinates) =
    dev_command.place_of(
      destination: Coordinates(
        world_id: 22,
        world_zone_id: 1189,
        x: -5438,
        y: -966,
        z: -1093,
      ),
      facing:,
      tables:,
    )
  assert start_place.world_id(coordinates) == 22
  assert start_place.world_zone_id(coordinates) == 1189
  assert #(
      start_place.x(coordinates),
      start_place.y(coordinates),
      start_place.z(coordinates),
    )
    == #(-5438.0, -966.0, -1093.0)
    as "the coordinates, whole, as the place's position"
  assert start_place.facing(coordinates) == facing
    as "a coordinate go keeps the facing it is given"
  let assert Ok(named) =
    dev_command.place_of(
      destination: Named(world_location2_id: 8300),
      facing:,
      tables:,
    )
  assert start_place.world_id(named) == 870 as "WorldLocation2 8300: world 870"
  assert start_place.world_zone_id(named) == 1227
    as "WorldLocation2 8300: zone 1227"
  assert #(start_place.x(named), start_place.y(named), start_place.z(named))
    == #(-7700.970703125, -941.0088500976562, -659.29150390625)
    as "WorldLocation2 8300's position"
  let row_facing = start_place.facing(named)
  // The row's quaternion (0, -0.66819, 0, 0.74399) is a turn about y of 2 atan2(y, w).
  assert float.absolute_value(row_facing.yaw +. 1.4635471) <. 0.000001
    as "the row's own facing, not the one given"
  assert float.absolute_value(row_facing.pitch) <. 0.000001
  assert float.absolute_value(row_facing.roll) <. 0.000001
}

pub fn give_item_refuses_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 12078 holds flags 0x4000, a deprecated item; 29213 is a row of the table test above.
  let proxy = Error(ItemIsAProxy(item2_id: Item2Id(12_078)))
  assert refused("!item 12078") == proxy
    as "the command refuses a deprecated item"
  assert refused("!item 12078 3") == proxy as "with a count too"
  assert refused("!item 12078 0") == proxy
    as "a deprecated item is refused as one before its count of 0 is"
  assert refused("!item 90021")
    == Ok(GiveItem(item2_id: Item2Id(90_021), count: 1))
    as "an item with no such flag is given"
}
