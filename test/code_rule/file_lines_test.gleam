//// The file-lines rule. The character's rule file holds at most 2,000 lines and each
//// `*_step.gleam` under `character/` at most 2,000, so a change to one feature stays in that
//// feature's file, and each module of the quest bot at most 2,000. Every case is planted but
//// the last two, which read the real tree.

import code_rule/file_lines
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import gleam/list
import gleam/string
import tools/owned_test
import unitest

const router = "src/genesis_prime/character/character_rule.gleam"

const step = "src/genesis_prime/character/mail/mail_step.gleam"

const quest_bot = "dev/bots/tutorial_bot.gleam"

const quest_bot_module = "dev/bots/route_bot/fights.gleam"

pub fn file_lines_ceilings_are_kept_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #(router, 2000, 0, "the router at its ceiling"),
      #(router, 2001, 1, "the router one line past its ceiling"),
      #(step, 2000, 0, "a step module at its ceiling"),
      #(step, 2001, 1, "a step module one line past its ceiling"),
      #(quest_bot, 2000, 0, "the quest bot's file at its ceiling"),
      #(quest_bot, 2001, 1, "the quest bot's file one line past its ceiling"),
      #(quest_bot_module, 2000, 0, "a module of the quest bot at its ceiling"),
      #(
        quest_bot_module,
        2001,
        1,
        "a module of the quest bot one line past its ceiling",
      ),
      #(
        "dev/bots/group_bot.gleam",
        2001,
        0,
        "a bot that is no part of the quest bot has no ceiling",
      ),
      #(
        "src/genesis_prime/character/character_ask.gleam",
        3001,
        0,
        "a file of the character that is neither has no ceiling",
      ),
      #(
        "src/genesis_prime/unit/unit_step.gleam",
        2001,
        0,
        "a step module outside the character has no ceiling",
      ),
    ],
    fn(row) {
      let #(path, lines, breaches, reason) = row
      let file = planted.file(path, list.repeat("// a line", lines))
      assert list.length(file_lines.breaches(files: [file])) == breaches
        as reason
    },
  )
}

pub fn file_lines_of_the_character_are_within_their_ceilings_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let files = repository.sources(["src/genesis_prime/character"])
  assert list.any(files, fn(file) { file.path == router })
    as "the router is read"
  assert list.any(files, fn(file) { string.ends_with(file.path, "_step.gleam") })
    as "step modules are read"
  rule_report.check_breaches(
    rule: "file_lines",
    breaches: file_lines.breaches(files:),
  )
}

pub fn file_lines_of_the_quest_bot_are_within_their_ceilings_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let files = repository.sources(["dev/bots"])
  assert list.any(files, fn(file) { file.path == quest_bot })
    as "the quest bot's file is read"
  assert list.any(files, fn(file) {
    string.starts_with(file.path, "dev/bots/route_bot/")
  })
    as "the quest bot's folder is read"
  rule_report.check_breaches(
    rule: "file_lines",
    breaches: file_lines.breaches(files:),
  )
}
