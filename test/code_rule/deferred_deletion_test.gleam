//// The deferred-deletion rule over planted files and over the real tree.

import code_rule/deferred_deletion
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import gleam/list
import gleam/string
import tools/owned_test
import unitest

pub fn no_test_or_module_says_the_host_is_deleted_later_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  // Planted: each phrase the issue names, one to a line, once in a comment of a test.
  let file =
    planted.file("test/planted_test.gleam", [
      "// Kept (host, until 11b): the host saves.",
      "// fine: the connection saves.",
      "/// Part 11B deletes the host's end.",
      "// The host is deleted when the split ends.",
    ])
  assert planted.lines(deferred_deletion.breaches(file)) == [1, 3, 4]
    as "each phrase breaks, in any case, and a plain reason does not"
  // The real tree: no file under src, test or dev says it. The rule's own files hold the
  // phrases by the nature of the rule.
  let own = ["test/code_rule/deferred_deletion.gleam"]
  let files =
    repository.texts(under: ["src", "test", "dev"])
    |> list.filter(fn(file) {
      !list.contains(own, file.path)
      && !string.ends_with(file.path, "deferred_deletion_test.gleam")
    })
  rule_report.check_breaches(
    rule: "deferred_deletion",
    breaches: list.flat_map(files, deferred_deletion.breaches),
  )
}
