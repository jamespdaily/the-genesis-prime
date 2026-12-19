//// The client's files folder and the home folder. Expected values are the rule the folder
//// module states: `GENESIS_HOME` when it is set, else `.genesis-prime` under the user's home,
//// else `.genesis-prime` in the working folder; a folder a variable names when it is set,
//// else the folder of that name under the home folder.

import genesis_prime/data/client_folder
import gleam/list
import tools/owned_test

pub fn the_home_is_genesis_home_else_the_users_genesis_prime_folder_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #("both are set", Ok("/srv/gp"), Ok("/Users/jim"), "/srv/gp"),
    #("only GENESIS_HOME is set", Ok("/srv/gp"), Error(Nil), "/srv/gp"),
    #(
      "only the user's home is set",
      Error(Nil),
      Ok("/Users/jim"),
      "/Users/jim/.genesis-prime",
    ),
    #("neither is set", Error(Nil), Error(Nil), ".genesis-prime"),
  ]
  list.each(rows, fn(row) {
    assert client_folder.home_from(genesis_home: row.1, user_home: row.2)
      == row.3
      as row.0
  })
}

pub fn a_folder_is_the_one_its_variable_names_else_the_one_of_its_name_under_the_home_test() -> Nil {
  use <- owned_test.run(5000)
  assert client_folder.named_from(
      variable: Ok("/mnt/client"),
      else_under: "/Users/jim/.genesis-prime",
      name: "client-files",
    )
    == "/mnt/client"
    as "a variable that is set names the folder, whatever the home is"
  assert client_folder.named_from(
      variable: Error(Nil),
      else_under: "/Users/jim/.genesis-prime",
      name: "client-files",
    )
    == "/Users/jim/.genesis-prime/client-files"
    as "a variable that is not set leaves the folder under the home"
}
