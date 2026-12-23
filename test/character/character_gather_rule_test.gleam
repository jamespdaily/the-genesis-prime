//// The character's rule for a broken harvest node (`character_rule.step` on `Gathered`, then
//// the drawn entropy and the store's answer) and for the gathering tool a talk hands out, over
//// the fixture tables. Expected values come from these places.
//// - The yields, health steps and tool grants are the rows of `content.harvest_yield`,
////   `harvest_node_step` and `harvest_tool_grant` (migration 0104) these tests name.
//// - The primary item's count is 2 to 4, and for an ore node whose maximum health is 2 to 5
////   steps it is 2, 3 to 4, 4 to 5 and 5 (`harvest_yield.primary_range`).
//// - The nodes: Creature2 18563, an Iron Node of TradeskillTier 8 (Mining, 13; craftXp 60;
////   the tradeskill's top requiredXp is 56 700), and 24861, a tree of tier 28 (Survivalist,
////   15). The satchel's materials: Item2 81821 is material 165, 81823 is 167, 14700 is 36.
//// - An item the bags cannot take is refused whole, the loot rule (a marked guess).
//// - 0x199 tells a satchel count, 0x111 a new stack, 0x17F a grown one (reason 15, Loot) and
////   0x860 the experience. No craft ran, so no 0x853 is told.
//// - Quests 9030, 9031 and 9037 each have a type 3 objective (16234, 16237, 16247) that names
////   the person who hands out a Relic Hunter's, a miner's and a Survivalist's tool.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_rule.{type Out, type Rules, Draw, Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/inventory
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/message as character_message
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/tradeskill/harvest_yield.{
  GrantRow, StepRow, YieldRow,
}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/game_connection_support as connection_support
import support/path_unlock_support
import support/quest_support
import support/vendor_support
import tools/owned_test

const iron_node = 18_563

const tree = 24_861

const mining = 13

const survivalist = 15

const iron = 81_821

const quartz = 81_823

const wood = 14_700

const iron_material = 165

const quartz_material = 167

const wood_material = 36

const step_health = 770

/// The word that takes the least of a range and every chance.
const low = 0

/// The word that takes the most of a range and no chance.
const high = 0xffffffff

fn character_player(
  quests quests: List(store.QuestRow),
) -> #(driver.Player, Rules) {
  let #(player, rules) =
    driver.a_player_in(tables: character_tables.shared(), level: 10, quests:)
  let assert Ok(harvest) =
    harvest_yield.select(
      yields: [
        YieldRow(8, iron, "primary", 134_000, 134_000),
        YieldRow(8, quartz, "secondary", 22_479, 134_000),
        YieldRow(28, wood, "primary", 1, 1),
      ],
      steps: [StepRow(iron_node, 10, step_health)],
      grants: [
        GrantRow(16_234, 16_051),
        GrantRow(16_237, 12_631),
        GrantRow(16_247, 17_978),
      ],
      tables: rules.tables,
    )
    as "the rows name ids the tables hold"
  #(player, Rules(..rules, harvest:))
}

/// A level 10 miner and woodcutter at no experience, with an empty satchel.
fn gatherer() -> #(State, Rules) {
  let #(player, rules) = character_player(quests: [])
  #(
    State(
      ..player.character,
      tradeskills: [book(mining, 0), book(survivalist, 0)],
      materials: [],
    ),
    rules,
  )
}

fn book(tradeskill: Int, experience: Int) -> store.HeldTradeskill {
  store.HeldTradeskill(tradeskill_id: tradeskill, experience:, active: True)
}

fn satchel_holding(material: Int, count: Int) -> store.HeldMaterial {
  store.HeldMaterial(material_id: material, count:)
}

/// The state with every slot of its bags filled by one stick each, which no node gives.
fn bags_full(state state: State, rules rules: Rules) -> State {
  let assert Ok(size) = inventory.size(items: state.items, tables: rules.tables)
    as "the character's bags are known items"
  let filler =
    list.map(
      int.range(from: 0, to: size, with: [], run: list.prepend),
      fn(slot) {
        store.HeldItem(
          item_guid: 9000 + slot,
          item2_id: Item2Id(16_051),
          location: 1,
          bag_index: slot,
          stack_count: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        )
      },
    )
  let kept = list.filter(state.items, fn(item) { item.location != 1 })
  State(..state, items: list.append(kept, filler))
}

fn words(words words: List(Int)) -> BitArray {
  list.fold(words, <<>>, fn(bytes, word) { <<bytes:bits, word:32>> })
}

/// The node broke under this player's blow, and the host drew these words: the state and what
/// the second step did.
fn gathered(
  state state: State,
  rules rules: Rules,
  node node: Int,
  max_health max_health: Int,
  drawn drawn: List(Int),
) -> #(State, List(Out)) {
  let #(state, asked) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Event(
        from: state.unit,
        facts: facts_support.none(),
        event: character_message.Gathered(gathered: harvest_node.Gathered(
          creature_id: Creature2Id(node),
          level: 10,
          max_health:,
        )),
      ),
    )
  assert asked == [Draw(count: list.length(drawn) * 4)]
    as "one word for the primary's count and one for each secondary"
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Drawn(entropy: words(words: drawn)),
  )
}

/// The one write the store is asked for: the experience before and after, the satchel's changes
/// as (material, held, after) and the placed items as (Item2, grown, made) counts.
type Asked {
  Asked(
    tradeskill: Int,
    experience: #(Int, Int),
    satchel: List(#(Int, Int, Int)),
    placed: List(#(Int, List(Int), List(Int))),
  )
}

fn asked(outs outs: List(Out)) -> Asked {
  let assert [
    store.Items(store.CraftItem(
      tradeskill_id:,
      experience:,
      experience_after:,
      taken: [],
      satchel:,
      placed:,
      ..,
    )),
  ] = path_unlock_support.asked(outs:)
    as "a gather asks the store once and takes nothing"
  Asked(
    tradeskill: tradeskill_id,
    experience: #(experience, experience_after),
    satchel: list.map(satchel, fn(change) {
      #(change.material_id, change.held, change.after)
    }),
    placed: list.map(placed, fn(one) {
      #(
        one.item2_id.value,
        list.map(one.grow, fn(growth) { growth.new_count }),
        list.map(one.make, fn(stack) { stack.stack_count }),
      )
    }),
  )
}

pub fn a_gathered_node_asks_the_store_for_its_rolled_yield_and_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = gatherer()
  // The primary's count by the node's health steps, the least and the most of each range; the
  // secondary's word is high, so it misses.
  list.each(
    [
      #(2, low, 2),
      #(2, high, 2),
      #(3, low, 3),
      #(3, high, 4),
      #(4, low, 4),
      #(4, high, 5),
      #(5, low, 5),
      #(5, high, 5),
      #(10, low, 2),
      #(10, high, 4),
    ],
    fn(row) {
      let #(steps, word, count) = row
      let #(_, outs) =
        gathered(
          state:,
          rules:,
          node: iron_node,
          max_health: steps * step_health,
          drawn: [word, high],
        )
      assert asked(outs:)
        == Asked(mining, #(0, 60), [#(iron_material, 0, count)], [
          #(iron, [], []),
        ])
        as { int.to_string(steps) <> " steps of health" }
    },
  )
  let #(_, hit) =
    gathered(state:, rules:, node: iron_node, max_health: 1540, drawn: [
      low,
      low,
    ])
  assert asked(outs: hit).satchel
    == [#(iron_material, 0, 2), #(quartz_material, 0, 1)]
    as "the secondary's word lands within its share: one of it too"
  let #(_, from_tree) =
    gathered(state:, rules:, node: tree, max_health: 498, drawn: [high])
  assert asked(outs: from_tree)
    == Asked(survivalist, #(0, 50), [#(wood_material, 0, 4)], [#(wood, [], [])])
    as "a tree gives its wood and its tier's experience"
  let limit = supply_satchel.limit(tables: rules.tables)
  let full =
    State(..state, materials: [
      satchel_holding(iron_material, limit),
      satchel_holding(quartz_material, limit),
    ])
  let #(_, past) =
    gathered(state: full, rules:, node: iron_node, max_health: 1540, drawn: [
      low,
      low,
    ])
  assert asked(outs: past)
    == Asked(mining, #(0, 60), [], [#(iron, [], [2]), #(quartz, [], [1])])
    as "both materials past a full satchel go to the bags in one write"
  let short =
    bags_full(
      state: State(..state, materials: [
        satchel_holding(iron_material, limit - 1),
      ]),
      rules:,
    )
  let #(_, refused) =
    gathered(state: short, rules:, node: iron_node, max_health: 1540, drawn: [
      low,
      low,
    ])
  assert asked(outs: refused)
    == Asked(mining, #(0, 60), [#(quartz_material, 0, 1)], [#(quartz, [], [])])
    as "iron does not fit whole, so its satchel part is not given either; the quartz is"
  let near_top = State(..state, tradeskills: [book(mining, 56_690)])
  let #(_, capped) =
    gathered(state: near_top, rules:, node: iron_node, max_health: 1540, drawn: [
      low,
      high,
    ])
  assert asked(outs: capped).experience == #(56_690, 56_700)
    as "the experience stops at the tradeskill's top requiredXp"
}

/// The frames a step writes, as their opcodes in order.
fn opcodes(outs outs: List(Out)) -> List(Int) {
  list.map(loot.written(outs:), fn(frame) { frame.message_id })
}

/// The satchel counts, stacks and experience a step tells.
fn counts(outs outs: List(Out)) -> List(#(String, Int, Int)) {
  list.filter_map(loot.written(outs:), fn(frame) {
    case frame.message_id {
      0x199 -> {
        let assert Ok(message) = supply_satchel_update.decode(frame.body)
        Ok(#("satchel", message.material_id, message.stack_count))
      }
      0x111 -> {
        let assert Ok(message) = item_added.decode(frame.body)
        let held = message.held_item
        Ok(#("new stack", held.item.stack_count, held.reason))
      }
      0x17F -> {
        let assert Ok(message) = item_count_changed.decode(frame.body)
        Ok(#("grown stack", message.count, message.reason))
      }
      0x860 -> {
        let assert Ok(message) = tradeskill_update.decode(frame.body)
        Ok(#(
          "experience",
          message.entry.tradeskill_id,
          message.entry.experience,
        ))
      }
      _ -> Error(Nil)
    }
  })
}

fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [loot.answered(answer)])
}

pub fn a_saved_gather_tells_the_satchel_counts_then_the_tradeskill_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = gatherer()
  let gather = fn(state) {
    gathered(state:, rules:, node: iron_node, max_health: 1540, drawn: [
      low,
      low,
    ])
  }
  // The satchel only.
  let #(asking, _) = gather(state)
  let #(saved, outs) =
    answered(state: asking, rules:, answer: store.StacksMade(made: []))
  assert opcodes(outs:) == [0x199, 0x199, 0x860]
    as "the counts, then the experience, and no frame of a craft"
  assert counts(outs:)
    == [
      #("satchel", iron_material, 2),
      #("satchel", quartz_material, 1),
      #("experience", mining, 60),
    ]
  // A second node broken after the answer asks from what the first left.
  let #(_, second) = gather(saved)
  assert asked(outs: second)
    == Asked(
      mining,
      #(60, 120),
      [#(iron_material, 2, 4), #(quartz_material, 1, 2)],
      [#(iron, [], []), #(quartz, [], [])],
    )
  // Past a full satchel: a new stack, and on the next gather that stack grows.
  let limit = supply_satchel.limit(tables: rules.tables)
  let full =
    State(..state, materials: [
      satchel_holding(iron_material, limit),
      satchel_holding(quartz_material, limit),
    ])
  let #(asking, _) = gather(full)
  let made = [
    loot.made(item2: iron, guid: 9100, count: 2),
    loot.made(item2: quartz, guid: 9101, count: 1),
  ]
  let #(saved, outs) =
    answered(state: asking, rules:, answer: store.StacksMade(made:))
  assert counts(outs:)
    == [
      #("new stack", 2, 15),
      #("new stack", 1, 15),
      #("experience", mining, 60),
    ]
  let #(asking, _) = gather(saved)
  let #(_, outs) =
    answered(state: asking, rules:, answer: store.StacksMade(made: []))
  assert counts(outs:)
    == [
      #("grown stack", 4, 15),
      #("grown stack", 2, 15),
      #("experience", mining, 120),
    ]
  // A write the store did not make.
  let #(asking, _) = gather(state)
  let #(unsaved, outs) =
    answered(state: asking, rules:, answer: store.ItemsNotSaved)
  assert opcodes(outs:) == [] as "nothing is told"
  assert list.all(outs, fn(out) {
    case out {
      character_rule.Ends(..) -> False
      _ -> True
    }
  })
    as "the connection goes on"
  assert unsaved.materials == [] && unsaved.tradeskills == state.tradeskills
    as "nothing held changed"
  // At capped experience the satchel is told and no 0x860.
  let capped = State(..state, tradeskills: [book(mining, 56_700)])
  let #(asking, first) = gather(capped)
  assert asked(outs: first).experience == #(56_700, 56_700)
  let #(saved, outs) =
    answered(state: asking, rules:, answer: store.StacksMade(made: []))
  assert opcodes(outs:) == [0x199, 0x199]
  let #(_, second) = gather(saved)
  assert asked(outs: second).experience == #(56_700, 56_700)
}

/// A picture that shows the person, unit 40, one unit of distance ahead of the player.
fn picture_of(creature creature: Int) -> shown.Picture {
  let entry = connection_support.entry_place()
  let place =
    start_place.moved(
      place: entry,
      x: start_place.x(entry),
      y: start_place.y(entry),
      z: start_place.z(entry) -. { 2.0 +. vendor_support.player_radius },
    )
  dict.from_list([
    #(
      40,
      shown.ShownCreature(
        spawn_id: SpawnId(1),
        creature_id: Creature2Id(creature),
        faction_id: 0,
        checklist_index: 0,
        path: creature_path.Standing(at: place),
        life: 1,
        alive: True,
        hit_radius: 1.0,
        attackable: Attackable(exile: False, dominion: False),
        hostile_to: Hostile(exile: False, dominion: False),
        in_combat: False,
        held: [],
        unit_states: [],
        face: None,
        faced_yaw: None,
        area_pickable: True,
      ),
    ),
  ])
}

/// A talk with the person, then the end of its input, which starts what the talk owes.
fn talked(
  state state: State,
  rules rules: Rules,
  creature creature: Int,
) -> #(State, List(Out)) {
  let facts = facts_support.at(picture: picture_of(creature:), now_ms: 1000)
  let #(state, talk) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: intent_character.Interaction(
          asked: interaction.RequestAsked(request: InteractionRequest(
            unit_id: 40,
            kind: 37,
          )),
        ),
        facts:,
      ),
    )
  let #(state, owed) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Completing(facts:),
    )
  #(state, list.append(talk, owed))
}

/// The Item2 of each item the outs ask the store to give.
fn tools_asked(outs outs: List(Out)) -> List(Int) {
  list.filter_map(path_unlock_support.asked(outs:), fn(request) {
    case request {
      store.Items(store.BuyFromVendor(item2_id:, ..)) -> Ok(item2_id.value)
      _ -> Error(Nil)
    }
  })
}

pub fn talking_to_the_person_a_gathering_quest_names_gives_its_tool_once_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(9031, 24_105, 12_631),
      #(9030, 32_296, 16_051),
      #(9037, 19_964, 17_978),
    ],
    fn(row) {
      let #(quest_id, person, tool) = row
      let why = "quest " <> int.to_string(quest_id)
      let #(player, rules) =
        character_player(quests: [
          quest_support.accepted(quest_id:, progress: [0, 0, 0]),
        ])
      let #(asking, outs) =
        talked(state: player.character, rules:, creature: person)
      assert tools_asked(outs:) == [tool] as why
      let #(holding, _) =
        answered(
          state: asking,
          rules:,
          answer: store.Bought(amount: 0, made: [
            loot.made(item2: tool, guid: 9200, count: 1),
          ]),
        )
      assert list.any(holding.items, fn(item) { item.item2_id == Item2Id(tool) })
        as { why <> ": the tool is held" }
      let #(_, again) = talked(state: holding, rules:, creature: person)
      assert tools_asked(outs: again) == []
        as { why <> ": held already, no second tool" }
      let #(stranger, rules) = character_player(quests: [])
      let #(_, outs) =
        talked(state: stranger.character, rules:, creature: person)
      assert tools_asked(outs:) == []
        as { why <> ": the quest is not in the log" }
    },
  )
}
