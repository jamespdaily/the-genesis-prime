//// The gaps the cast modules state reach the coverage measure: every limit a comment of
//// the casting modules states is one entry of its module's `gaps()`, in the registry the
//// section prints (`tools/coverage/gaps`). The registry's own layout is
//// `coverage_gaps_test`.

import genesis_prime/data/gap.{type Entry}
import genesis_prime/shared/spell/activate
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/control as cast_control
import genesis_prime/unit/cast/cost as cast_cost
import genesis_prime/unit/cast/heal as cast_heal
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/life/heal_split
import genesis_prime/unit/life/landing as connection_landing
import genesis_prime/unit/spell/strike
import gleam/list
import gleam/string
import tools/coverage/gaps
import tools/owned_test
import unitest

/// A limit the code states: the entries of the module that lists it, the area it is in,
/// the words its one entry holds, and what the limit is.
type Limit {
  Limit(entries: List(Entry), area: String, words: List(String), limit: String)
}

fn limits() -> List(Limit) {
  [
    Limit(
      cast_press.gaps(),
      "Casting",
      ["another player's unit", "does not land"],
      "a cast at another player is refused",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["press of an ability at another player", "refused as not built"],
      "a spell with a cast group, a target vital, a required zone, an unread target condition bit or value or a target angle a movement flag can waive, pressed at another player, is refused as not built",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["press of an ability at another player", "line of sight"],
      "a press at another player is never refused for line of sight or terrain (166)",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["press of an ability at another player", "invulnerable"],
      "a press at another player is not judged for an invulnerable or immune state or a taxi ride (96, 92, 120)",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["duel", "Hostile"],
      "the opponent in a duel is counted by faction and group, not as Hostile",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["press of an ability at another player", "pet or master"],
      "a press at another player whose spell needs the target to be the caster's pet or master is refused 255 or 256",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["PvP flag", "in sight"],
      "a PvP flag that changes while a player is in sight reaches no viewer",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["press of an ability at another player", "2 m"],
      "a press at another player is allowed 2 m beyond the spell's maximum range, the server's guess",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["placed on the ground", "(0, 0, 0)"],
      "a press placed at the origin is judged by range, which the client does not do",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["placed on the ground", "primary target"],
      "a placed cast is on the caster, a guess",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["placed on the ground", "counts the caster as standing at its centre"],
      "a placed heal area counts the caster at its centre",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["prerequisite type the server does not read"],
      "a prerequisite type the server does not read refuses a press",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["cannot plan", "cast method is not built"],
      "a spell the server cannot plan or cast is refused",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["until removed", "dropped"],
      "a crowd-control state that lasts until removed is dropped",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["press at a creature", "zone", "vital"],
      "a press at a creature does not test its zone or vital state",
    ),
    Limit(
      cast_press.gaps(),
      "Casting",
      ["Channeled", "Normal"],
      "an activate cast of a mismatched Channeled spell is cast as a Normal one",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["crowd-control state", "fight state"],
      "an activate cast does not test the target's crowd-control or fight state",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["strikes no unit", "Fluff or Scale", "refused"],
      "an activate cast strikes no unit, so a spell with a strike effect is refused",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["releases the object at the go", "shows for no time", "31873", "5891"],
      "a counted use ends the look of a quest object at the go",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["carries no life of the creature", "comes into sight", "stack group"],
      "a used unit's look is not shown to a player who comes into sight of it later, and other casters' casts on it do not count to a shared stack cap",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["Heal", "RavelSignal", "UnitStateSet", "drops"],
      "an activate cast drops the target and area effects it cannot apply",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      [
        "DespawnUnit", "removal", "static object", "leaves out",
        "no use of a creature", "plan is refused",
      ],
      "an activate cast reads a despawn row as the used unit's removal and leaves out a row with a dataBits column or a prerequisite and a row of an item's spell with no Activate row, reads none of a spell whose plan is refused, and removes no static object",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["QuestAdvanceObjective", "advances nothing"],
      "a quest advance aimed at the target alone advances nothing",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["vertical offset"],
      "the client's per-unit vertical offset is not modelled",
    ),
    Limit(
      activate.gaps(),
      "Casting",
      ["0x6c", "0x148"],
      "the creature words that make the client pick no spell are not read",
    ),
    Limit(
      cast_cost.gaps(),
      "Casting",
      ["request word"],
      "the cast request word is read as 0 for every press",
    ),
    Limit(
      cast_cost.gaps(),
      "Casting",
      ["combat sprint", "caster conditions"],
      "the combat sprint's press leaves a bit of its caster conditions unread",
    ),
    Limit(
      cast_heal.gaps(),
      "Casting",
      ["creature", "another player", "delay", "caster gate", "in sight"],
      "a heal aimed at a creature lands nothing, one with a delay on another player is split when told, a periodic one at another player in sight ticks on it, and a row aimed at the caster and another player is listed on that player only while its caster gate passes",
    ),
    Limit(
      cast.gaps(),
      "Casting",
      ["delay", "lasts until removed"],
      "a row aimed at another player with a delay or lasting until removed lands nothing",
    ),
    Limit(
      cast.gaps(),
      "Casting",
      ["dead player", "refuses"],
      "a row aimed at a dead player is listed and told, and the player refuses it",
    ),
    Limit(
      cast.gaps(),
      "Casting",
      ["primary target of a cast on a struck unit", "other unit"],
      "a child of a struck unit's or a proc's cast at its primary target starts on the caster and changes nobody, nor does a proc the caster's heal on itself fires",
    ),
    Limit(
      cast.gaps(),
      "Casting",
      ["Personal Defense Unit", "absorb"],
      "Personal Defense Unit gives no absorb when its Defense runs out",
    ),
    Limit(
      cast.gaps(),
      "Casting",
      ["periodic Proxy", "target apply prerequisite"],
      "a periodic Proxy aimed at the caster starts its child at each tick without reading its target apply prerequisite",
    ),
    Limit(
      cast.gaps(),
      "Casting",
      ["target apply prerequisite", "picture"],
      "a target gate on an absorb or modifier row aimed at another player reads what the caster's picture shows of it",
    ),
    Limit(
      cast_control.gaps(),
      "Casting",
      ["stack", "different casters"],
      "the modifiers of different casters on one creature do not stack",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["LandsHeal", "ReceivesHeal", "23414"],
      "a heal told to a player raises neither the healer's LandsHeal nor the healed player's ReceivesHeal, and three abilities hold ReceivesHeal procs that would fire",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["round", "closed"],
      "a heal told to a player is applied also after the caster's round has closed",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["its caster told", "next go"],
      "a viewer its caster told a cast's start, whose client held no copy of the player at the go, is shown no buff on the player until the caster's next go",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["took a cast's changes", "create listed"],
      "a viewer that comes into sight of the player between its taking a cast's changes and its taking the cast's go is shown the changes the player's create listed, and the player's start is dropped",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["comes back", "kept change"],
      "a caster that comes back into the sight of a player that still holds its kept change is shown no buff on it",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      [
        "borrowed", "client_casts", "the start the player tells",
        "no_spell_that_lands_a_change_on_another_player_and_restricts_its_caster_has_a_second_go_test",
      ],
      "a cast a viewer borrowed from a player's create or from the start the player tells is ended by the players that hold it alone, and the whole-table check that no spell landing a change on a player and restricting its caster has a second go is named",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["dead viewer", "written the start"],
      "a dead viewer is written the start a player tells as a live one is",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["leave each other's sight", "is dropped", "any other cast does not"],
      "a change told to a player while the two leave each other's sight is dropped, and only a field tells it again",
    ),
    Limit(
      cast.gaps(),
      "Casting",
      ["field's Proxy", "walks in later"],
      "a field's Proxy with no tickTime starts its child at the go alone",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["joins again", "kept change", "released_unseen"],
      "a kept change a caster put on a player stays after the caster joins again under a new address, as after it left sight, and only the caster's end tell or the removal of its unit takes it off",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["death", "stack group"],
      "a held change ends at its holder's death as a guess, is not scaled by the holder's stats, and two casters sharing a stack group both apply",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      ["another player", "icon", "kept"],
      "a viewer of the ally other than the ally loses the buff icon of a kept cast when the caster leaves its sight, and a cast that holds a change on two players the ally sees ends in the ally's client with the ally's end",
    ),
    Limit(
      connection_landing.gaps(),
      "Casting",
      [
        "Proc row the caster holds on an ally",
        "applies nothing",
        "walks into the area",
      ],
      "a Proc row the caster holds on an ally is told as a change that applies nothing, is held for the allies the round selected at the go, and ends with the change on the ally, the ally's death included",
    ),
    Limit(
      strike.gaps(),
      "Casting",
      ["target gate", "another player", "not read"],
      "a target gate on a heal row told to another player reads what the caster holds of it, not the player's own state",
    ),
    Limit(
      strike.gaps(),
      "Casting",
      ["periodic", "another player", "first tick"],
      "a periodic heal on another player ends at the first tick with no answer, a dead player or a player gone from the caster's picture, and does not resume",
    ),
    Limit(
      heal_split.gaps(),
      "Casting",
      ["HealToShieldConversion", "above 1", "guess"],
      "a share above 1 caps the shield part at the heal, while the client shows the uncapped part",
    ),
  ]
}

pub fn the_cast_gaps_list_the_five_cases_the_issue_type_named_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let printed = list.map(gaps.registry(), fn(entry) { entry.missing })
  list.each(
    [
      #("another player's unit", "an effect cast at another player"),
      #(
        "prerequisite type the server does not read",
        "the unread prerequisite types",
      ),
      #("cannot plan", "a spell the server cannot plan"),
      #("strikes no unit", "the activate cast's checks and effects"),
      #(
        "crowd-control state on another unit that lasts until removed",
        "a state that lasts until removed",
      ),
    ],
    fn(named) {
      let #(words, name) = named
      assert list.count(printed, string.contains(_, words)) == 1 as name
    },
  )
}

pub fn each_limit_the_cast_modules_state_is_one_entry_of_its_module_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  list.each(limits(), fn(limit) {
    let matching =
      list.filter(limit.entries, fn(entry) {
        list.all(limit.words, string.contains(entry.missing, _))
      })
    assert list.length(matching) == 1 as limit.limit
    let assert [entry] = matching
    assert entry.area == limit.area as limit.limit
    assert !string.contains(string.lowercase(entry.missing), "issue")
      && !string.contains(entry.missing, "#")
      as limit.limit
    assert list.contains(gaps.registry(), entry)
      as { limit.limit <> ": the registry prints it" }
  })
  assert list.all(connection_landing.gaps(), fn(entry) {
    list.any(limits(), fn(limit) {
      limit.entries == connection_landing.gaps()
      && list.all(limit.words, string.contains(entry.missing, _))
    })
  })
    as "each gap the landing module states has a row above, held changes and heals alike"
  assert !list.any(connection_landing.gaps(), fn(entry) {
    string.contains(entry.missing, "which the viewer drops")
  })
    as "a viewer writes the start a player tells it, so no entry says the viewer drops it and shows no buff"
  assert list.all(gaps.registry(), fn(entry) {
    !string.contains(entry.missing, "no description of what the heal applied")
  })
    as "the go lists the heal a player applied with its description, so no entry says the go lists a told player without one"
}

/// A press at a creature is refused for a held invulnerable or immune-to-beneficial state
/// (`cast.aimed_at_a_creature` runs `press.unit_state_refusal` first), so the entry names
/// only the states the press does not test.
pub fn the_press_entry_names_only_the_creature_states_a_press_does_not_test_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  assert list.contains(
    cast_press.gaps(),
    gap.Entry(
      area: "Casting",
      missing: "A press at a creature is not refused for a zone or vital state of its target that the server does not hold.",
    ),
  )
  assert !list.any(cast_press.gaps(), fn(entry) {
    string.contains(entry.missing, "another player")
    && string.contains(entry.missing, "accepted without")
  })
    as "a press at another player is judged by the target's life, combat, crowd-control states, range, faction and group, so no entry says it is accepted without them"
}
