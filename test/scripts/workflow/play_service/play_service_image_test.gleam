//// The play server's image recipe (`release/Containerfile`) copies what its own steps read.
//// `gleam deps download` opens the folder of each package `manifest.toml` reads from this
//// project, so a folder that is not copied before that line fails every build of the image.

import code_rule/project_file
import gleam/list
import gleam/option
import gleam/string
import simplifile
import tools/owned_test

pub fn each_package_kept_in_this_project_is_copied_before_the_dependencies_are_fetched_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(manifest) = simplifile.read("manifest.toml")
  let folders =
    project_file.manifest_packages(manifest)
    |> list.filter_map(fn(package) { option.to_result(package.path, Nil) })
  assert folders != [] as "the manifest reads a package from this project"

  let assert Ok(recipe) = simplifile.read("release/Containerfile")
  let assert Ok(#(before, _)) =
    string.split_once(recipe, "\nRUN gleam deps download\n")
  let copied = list.flat_map(string.split(before, "\n"), copy_sources)
  let missing =
    list.filter(folders, fn(folder) {
      !list.any(copied, fn(source) {
        source == folder || string.starts_with(folder, source <> "/")
      })
    })
  assert missing == [] as "folders the image does not copy in time"
}

/// The sources a `COPY` line names; none for any other line.
fn copy_sources(line: String) -> List(String) {
  case string.split(line, " ") {
    ["COPY", ..words] -> list.take(words, list.length(words) - 1)
    _ -> []
  }
}
