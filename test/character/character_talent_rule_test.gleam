//// Crafting talents in the character's rule: a pick (0x084E) and a reset (0x0858) asked of the
//// store and told, and every profession record carrying the points and picks. Expected values
//// come from these places.
//// - The profession record (`opcode.0x860`, `0x1405e52f0`) holds the property proficiency
////   mask, the talent points and ten TradeskillBonus ids by tier index, 0 for none; each 0x0860
////   replaces all of them, so a record that leaves them 0 wipes them on screen. The login list
////   0x0856 carries the same record.
//// - Achievements 6675 and 6676 give Weaponsmith (1) 1 and 2 points; 2531 gives Cooking (2) 1
////   point; 1471 gives Technologist (16) 1. Weaponsmith's first tier unlocks at 3 points, costs
////   100 and holds the bonus 359; Cooking's first tier costs 100 and holds 146; Technologist's
////   first tier holds 52.
//// - A reset pays Crafting Vouchers (currency 4), or credits (currency 1) for a hobby. The talent
////   window redraws on a currency change (`TradeskillTalents.lua`), so the record goes first.

import bots/bot_frames
import character/character_loot_support as loot
import character/craft_bench
import character/quest/dorian_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/data/message/float32
import genesis_prime/data/message/profession_entry.{type ProfessionEntry}
import genesis_prime/data/message/tradeskill_bonus_list
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/grid_point
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldTalent, type HeldTradeskill, CurrencyChange, ForTalents, HeldTalent,
}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import support/achievement_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/item_builder
import support/path_unlock_support
import support/planted_table.{Integer}
import support/tradeskill_learn_support as learning
import tools/owned_test
import unit/cast/cast_support

const seq = 7

const weaponsmith = 1

const cooking = 2

const armorer = 12

const outfitter = 14

const technologist = 16

const weapon_pick = HeldTalent(1, 0, 359)

/// Weaponsmith's 3 points.
fn three_points() -> List(store.HeldAchievement) {
  [achievement_support.met(6675), achievement_support.met(6676)]
}

/// A level 3 player that holds this book, these achievements and these picks, with nothing owed.
fn player(
  book book: List(HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  picks picks: List(HeldTalent),
) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(holding(state: player.character, book:, achievements:, picks:), rules)
}

fn holding(
  state state: State,
  book book: List(HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  picks picks: List(HeldTalent),
) -> State {
  State(
    ..state,
    tradeskills: book,
    achievements:,
    talent_picks: picks,
    stands: character.StandsJudged,
    achievements_owed: [],
  )
}

fn asked_of_the_window(
  state state: State,
  rules rules: Rules,
  asked asked: intent_character.TalentAsked,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq:,
      intent: intent_character.Talent(asked:),
      facts: facts_support.none(),
    ),
  )
}

/// What a profession record says of an entry: the tradeskill, its talent points and the ids of
/// its ten tiers.
fn said(record record: ProfessionEntry) -> #(Int, Int, List(Int)) {
  let assert <<
    a:little-size(32),
    b:little-size(32),
    c:little-size(32),
    d:little-size(32),
    e:little-size(32),
    f:little-size(32),
    g:little-size(32),
    h:little-size(32),
    i:little-size(32),
    j:little-size(32),
  >> = record.talent_bonus_ids
    as "ten words of picks"
  assert record.property_proficiency_mask == 0 as "the mask stays 0"
  #(record.tradeskill_id, record.talent_points, [a, b, c, d, e, f, g, h, i, j])
}

/// `said` of a record that holds `picked` from tier 0 on.
fn record(
  tradeskill: Int,
  points: Int,
  picked: List(Int),
) -> #(Int, Int, List(Int)) {
  #(
    tradeskill,
    points,
    list.append(picked, list.repeat(0, 10 - list.length(picked))),
  )
}

/// The records of the 0x0860 frames, in order.
fn updates(frames frames: List(Frame)) -> List(#(Int, Int, List(Int))) {
  bot_frames.decoded(
    frames,
    tradeskill_update.message_id,
    tradeskill_update.decode,
  )
  |> list.map(fn(update) { said(update.entry) })
}

fn pick_359() -> intent_character.TalentAsked {
  intent_character.TalentPick(
    tradeskill_id: TradeskillId(weaponsmith),
    tier_index: 0,
    bonus_id: 359,
  )
}

pub fn a_pick_is_saved_then_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    player(
      book: [learning.held_active(weaponsmith, 0)],
      achievements: three_points(),
      picks: [],
    )
  let #(asking, outs) = asked_of_the_window(state:, rules:, asked: pick_359())
  assert path_unlock_support.asked(outs:)
    == [
      store.Talents(store.PickTalent(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch: state.saves.session_epoch,
        pick: weapon_pick,
      )),
    ]
    as "the store is asked to save the pick"
  assert path_unlock_support.settled(outs:) == []
    as "the intent waits for the answer"
  assert asking.talent_picks == [] as "nothing is held before the answer"
  list.each(
    [
      #("saved", store.TalentPicked, True),
      #("this same pick already stored", store.TalentAlreadyPicked, True),
      #("another pick in the tier", store.TalentTierTaken, False),
      #("a later login holds the character", store.TalentsNotHeld, False),
      #("refused", store.TalentsRefused(constraint: "a_check"), False),
    ],
    fn(row) {
      let #(why, answer, told) = row
      let #(after, outs) =
        learning.answered(
          state: asking,
          rules:,
          outcome: Answered(ForTalents(answer)),
        )
      let assert [#(_, frames)] = path_unlock_support.settled(outs:)
        as { why <> ": the intent settles" }
      assert #(after.talent_picks, updates(frames:))
        == case told {
          True -> #([weapon_pick], [record(weaponsmith, 3, [359])])
          False -> #([], [])
        }
        as why
    },
  )
  // Sent again after the save, the tier holds a pick, so the store is not asked.
  let #(saved, _) =
    learning.answered(
      state: asking,
      rules:,
      outcome: Answered(ForTalents(store.TalentPicked)),
    )
  let #(_, outs) = asked_of_the_window(state: saved, rules:, asked: pick_359())
  assert path_unlock_support.asked(outs:) == [] as "a second pick asks nothing"
  let assert [#(_, frames)] = path_unlock_support.settled(outs:)
    as "and settles"
  assert updates(frames:) == [record(weaponsmith, 3, [359])]
    as "and tells the picks held, which a client that shows older ones lacks"
}

pub fn a_reset_takes_the_price_then_tells_the_picks_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        "Weaponsmith pays vouchers",
        weaponsmith,
        weapon_pick,
        three_points(),
        3,
        4,
      ),
      #(
        "Cooking pays credits",
        cooking,
        HeldTalent(cooking, 0, 146),
        [achievement_support.met(2531)],
        1,
        1,
      ),
    ],
    fn(row) {
      let #(why, tradeskill, pick, achievements, points, currency_type_id) = row
      let #(state, rules) =
        player(
          book: [learning.held_active(tradeskill, 0)],
          achievements:,
          picks: [pick],
        )
      let state =
        State(
          ..state,
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id:,
            total: 500,
          ),
        )
      let #(asking, outs) =
        asked_of_the_window(
          state:,
          rules:,
          asked: intent_character.TalentReset(TradeskillId(tradeskill)),
        )
      assert path_unlock_support.asked(outs:)
        == [
          store.Talents(store.ResetTalents(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_id: tradeskill,
            picks: [pick],
            price: CurrencyChange(currency_type_id:, held: 500, after: 400),
          )),
        ]
        as { why <> ": the picks and the price, together" }
      let #(after, outs) =
        learning.answered(
          state: asking,
          rules:,
          outcome: Answered(ForTalents(store.TalentsReset(amount: 400))),
        )
      let assert [#(_, [told, paid, bonuses])] =
        path_unlock_support.settled(outs:)
        as { why <> ": three frames settle the intent" }
      assert updates(frames: [told]) == [record(tradeskill, points, [])]
        as { why <> ": the record first, its picks gone" }
      assert paid == currency.changed_frame(currency_type_id:, total: 400)
        as { why <> ": then the currency" }
      assert bonus_lists(frames: [bonuses]) == [[]]
        as { why <> ": then the bonuses, none left" }
      assert after.talent_picks == [] as why
      assert currency.held(currencies: after.currencies, currency_type_id:)
        == 400
        as why
      let #(kept, outs) =
        learning.answered(
          state: asking,
          rules:,
          outcome: Answered(ForTalents(store.TalentsNotReset)),
        )
      assert kept.talent_picks == [pick]
        && path_unlock_support.settled(outs:) == [#(seq, [])]
        as { why <> ": not reset at the store: nothing changes or is told" }
      // Sent again after the reset, nothing is picked, so the store is not asked.
      let #(_, outs) =
        asked_of_the_window(
          state: after,
          rules:,
          asked: intent_character.TalentReset(TradeskillId(tradeskill)),
        )
      let assert [#(_, frames)] = path_unlock_support.settled(outs:)
        as { why <> ": a second reset settles" }
      assert #(path_unlock_support.asked(outs:), updates(frames:))
        == #([], [record(tradeskill, points, [])])
        as { why <> ": a second reset asks nothing and tells the picks gone" }
    },
  )
}

/// The records of the login list of a play of a character that holds this.
fn login_records(
  book book: List(HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  picks picks: List(HeldTalent),
) -> #(List(#(Int, Int, List(Int))), List(HeldTalent)) {
  let #(effects, played, _) =
    world_entry_support.entry_holding_talents(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 3),
      tradeskills: book,
      achievements:,
      talent_picks: picks,
      current_craft: None,
    )
  let assert [listed] =
    world_entry_support.professions_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "one login list"
  #(list.map(listed.professions, said), played.talent_picks)
}

pub fn picked_talents_are_told_at_login_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("with picks", [learning.held_active(weaponsmith, 0)], [weapon_pick], [
        record(weaponsmith, 3, [359]),
      ]),
      #("with none", [learning.held_active(weaponsmith, 0)], [], [
        record(weaponsmith, 3, []),
      ]),
      #(
        "a swapped-out tradeskill keeps its picks",
        [
          learning.held_inactive(weaponsmith, 40),
          learning.held_active(armorer, 0),
        ],
        [HeldTalent(weaponsmith, 1, 306), weapon_pick],
        [record(weaponsmith, 3, [359, 306]), record(armorer, 0, [])],
      ),
    ],
    fn(row) {
      let #(why, book, picks, records) = row
      assert login_records(book:, achievements: three_points(), picks:)
        == #(records, picks)
        as why
    },
  )
  // A map change keeps them in the character, and the client keeps its list.
  let #(_, played, entered) =
    world_entry_support.entering_played(class_id: 4, level: 3)
  let #(rejoined, _, effects) =
    world_entry_support.rejoined(
      character: State(..played, talent_picks: [weapon_pick]),
      entered:,
    )
  assert rejoined.talent_picks == [weapon_pick] as "a map change keeps them"
  assert world_entry_support.professions_lists(
      frames: world_entry_support.frames_of(effects:),
    )
    == []
    as "and sends no list again"
}

/// The frames the answer writes, with those the unit writes before each copy it is sent, then
/// those that settle the intent and those the applied copies release.
fn frames_after(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Frame)) {
  let #(state, outs) = driver.steps(state:, rules:, messages: [message])
  let #(state, released) = driver.applied_each(state:, rules:, outs:)
  #(
    state,
    list.flatten([
      loot.written(outs:),
      driver.settled_frames(outs:),
      driver.all_frames(outs: released),
    ]),
  )
}

/// A craft of recipe 1243 (Technologist, tier 1) asked of the store, with the store's answer
/// that saves it.
fn crafting(
  tables tables: table_store.Tables,
  achievements achievements: List(store.HeldAchievement),
  picks picks: List(HeldTalent),
) -> #(State, Rules, character_message.Message) {
  let bench = craft_bench.bench(setup: craft_bench.weapon_materials(), tables:)
  let rules = bench.rules
  let state =
    holding(
      state: bench.state,
      book: [learning.held_active(technologist, 0)],
      achievements:,
      picks:,
    )
  let #(asking, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: craft_bench.craft_message(bench:, schematic: 1243, count: 1),
    )
  let assert [store.Items(store.CraftItem(placed: [placed], ..))] =
    path_unlock_support.asked(outs:)
    as "a craft asks the store once"
  let made =
    store.StacksMade(
      made: list.map(placed.make, fn(stack) {
        item_builder.made(item_guid: 9100, item2_id: placed.item2_id, stack:)
      }),
    )
  #(asking, rules, loot.answered(made))
}

pub fn every_profession_record_carries_points_and_picks_test() -> Nil {
  use <- owned_test.run(60_000)
  let achievements = three_points()
  let picks = [weapon_pick]
  let weapons = record(weaponsmith, 3, [359])
  // Login.
  assert login_records(
      book: [learning.held_active(weaponsmith, 0)],
      achievements:,
      picks:,
    ).0
    == [weapons]
    as "login"
  // A learn of a tradeskill dropped before.
  let #(state, rules) =
    player(
      book: [learning.held_inactive(weaponsmith, 300)],
      achievements:,
      picks:,
    )
  let #(asking, _) =
    learning.clicked(state:, rules:, seq:, learn_id: 1, replaced_id: 0)
  // The relearn joins recipes, so the frames wait for the unit's copy.
  let #(_, frames) = frames_after(state: asking, rules:, message: learn_saved())
  assert updates(frames:) == [weapons] as "learn"
  // A swap: the dropped entry keeps its points and picks.
  let #(state, rules) =
    player(
      book: [
        learning.held_active(weaponsmith, 0),
        learning.held_active(armorer, 0),
      ],
      achievements:,
      picks:,
    )
  let #(asking, _) =
    learning.clicked(
      state:,
      rules:,
      seq:,
      learn_id: outfitter,
      replaced_id: weaponsmith,
    )
  let #(_, frames) = frames_after(state: asking, rules:, message: learn_saved())
  assert updates(frames:) == [weapons, record(outfitter, 0, [])] as "swap"
  // A turn-in's experience reward.
  use tables <- quest_turn_in_support.with_changes(
    changes: quest_turn_in_support.two_tradeskill_rows(),
  )
  let turned =
    turned_in(tables:, quest_id: 7415, achievements:, picks:, book: [
      learning.held_active(weaponsmith, 100),
      learning.held_active(17, 30),
    ])
  assert updates(frames: turned) == [weapons, record(17, 0, [])] as "turn-in"
  // A craft's experience.
  let #(asking, rules, saved) =
    crafting(
      tables: character_tables.shared(),
      achievements: [achievement_support.met(1471)],
      picks: [HeldTalent(technologist, 0, 52)],
    )
  let #(_, frames) = frames_after(state: asking, rules:, message: saved)
  assert updates(frames:) == [record(technologist, 1, [52])] as "craft"
}

/// The store's answer to a learn: saved.
fn learn_saved() -> character_message.Message {
  character_message.Answered(
    Answered(store.ForTradeskills(store.TradeskillsSaved)),
  )
}

/// The frames of a saved turn-in of `quest_id` at Dorian by a player who holds this.
fn turned_in(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  book book: List(HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  picks picks: List(HeldTalent),
) -> List(Frame) {
  let #(entered, rules, facts) =
    dorian_support.a_player_at_dorian_holding(
      tables:,
      quest_id:,
      tradeskills: book,
    )
  let entered =
    driver.Player(
      ..entered,
      character: holding(state: entered.character, book:, achievements:, picks:),
    )
  let #(asking, outs) =
    dorian_support.turn_in_of_asked(entered:, rules:, facts:, quest_id:)
  let assert [store.Items(store.TurnInQuest(..))] =
    path_unlock_support.asked(outs:)
    as "the turn-in asks the store"
  let assert Some(character_ask.TurningIn(turn_in:, ..)) = asking.asking
    as "the turn-in waits for the store"
  frames_after(state: asking, rules:, message: dorian_support.saved(turn_in:)).1
}

/// Achievement 6675, Weaponsmith's 1 point, made one that counts quests done that cannot be taken
/// again, so any turn-in of one completes it.
fn a_quest_gives_the_point() -> #(
  String,
  Int,
  List(#(String, planted_table.Cell)),
) {
  #("Achievement", 6675, [#("achievementTypeId", Integer(3))])
}

pub fn a_completed_achievement_tells_the_new_points_test() -> Nil {
  use <- owned_test.run(60_000)
  // A craft: achievement 1471 made to need one craft of Item2 14892.
  {
    use tables <- quest_turn_in_support.with_changes(changes: [
      #("Achievement", 1471, [
        #("objectId", Integer(14_892)),
        #("value", Integer(1)),
      ]),
    ])
    let #(asking, rules, saved) = crafting(tables:, achievements: [], picks: [])
    let #(crafted, frames) = frames_after(state: asking, rules:, message: saved)
    assert updates(frames:) == [record(technologist, 0, [])]
      as "craft: the experience is told before the achievement is saved"
    let #(judging, _) =
      driver.steps(state: crafted, rules:, messages: [loot.end_of_input()])
    let #(_, frames) =
      frames_after(
        state: judging,
        rules:,
        message: driver.an_achievements_answer(answer: store.AchievementsSaved),
      )
    assert updates(frames:) == [record(technologist, 1, [])] as "craft"
  }
  // Turn-ins: experience only, points only and both, one 0x0860 for each tradeskill.
  {
    use tables <- quest_turn_in_support.with_changes(
      changes: quest_turn_in_support.two_tradeskill_rows(),
    )
    let book = [
      learning.held_active(weaponsmith, 100),
      learning.held_active(17, 30),
    ]
    assert updates(
        frames: turned_in(
          tables:,
          quest_id: 7415,
          book:,
          achievements: [],
          picks: [],
        ),
      )
      == [record(weaponsmith, 0, []), record(17, 0, [])]
      as "experience only"
  }
  {
    use tables <- quest_turn_in_support.with_changes(changes: [
      a_quest_gives_the_point(),
    ])
    assert updates(
        frames: turned_in(
          tables:,
          quest_id: 10_520,
          book: [
            learning.held_active(weaponsmith, 100),
            learning.held_active(armorer, 0),
          ],
          achievements: [],
          picks: [],
        ),
      )
      == [record(weaponsmith, 1, [])]
      as "points only: the tradeskill that gained one, with no experience"
  }
  {
    use tables <- quest_turn_in_support.with_changes(changes: [
      a_quest_gives_the_point(),
      ..quest_turn_in_support.two_tradeskill_rows()
    ])
    assert updates(
        frames: turned_in(
          tables:,
          quest_id: 7415,
          book: [
            learning.held_active(weaponsmith, 100),
            learning.held_active(17, 30),
          ],
          achievements: [],
          picks: [],
        ),
      )
      == [record(weaponsmith, 1, []), record(17, 0, [])]
      as "both: one 0x0860, with the experience and the point"
  }
  // The login's judging: achievement 6675 made one the held tier of Weaponsmith completes.
  use tables <- quest_turn_in_support.with_changes(changes: [
    #("Achievement", 6675, [
      #("achievementTypeId", Integer(37)),
      #("objectId", Integer(1)),
    ]),
  ])
  let #(player, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let state =
    State(
      ..player.character,
      tradeskills: [learning.held_active(weaponsmith, 0)],
      achievements: [],
      stands: character.StandsOwed(
        played_filetime: world_entry_support.filetime,
      ),
    )
  let #(judging, _) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  let #(_, frames) =
    frames_after(
      state: judging,
      rules:,
      message: driver.an_achievements_answer(answer: store.AchievementsSaved),
    )
  assert updates(frames:) == [record(weaponsmith, 1, [])] as "login judging"
}

const circuit_recipe = 5617

/// The ids of the frames a talent change or a play tells its bonuses among.
const opcode_bonus_list = 0x084C

const opcode_current_craft = 0x0854

const opcode_professions_list = 0x0856

/// Each 0x084C of the frames: of each entry the kind, the three filters and the value's bits,
/// in one order whatever the order sent.
fn bonus_lists(
  frames frames: List(Frame),
) -> List(List(#(Int, Int, Int, Int, Int))) {
  bot_frames.decoded(
    frames,
    tradeskill_bonus_list.message_id,
    tradeskill_bonus_list.decode,
  )
  |> list.map(fn(message) {
    list.map(message.bonuses, fn(entry) {
      #(
        entry.bonus_kind,
        entry.object_id_primary,
        entry.object_id_secondary,
        entry.object_id_tertiary,
        entry.value,
      )
    })
    |> list.sort(fn(a, b) {
      int.compare(a.0, b.0)
      |> order.break_tie(int.compare(a.1, b.1))
      |> order.break_tie(int.compare(a.2, b.2))
      |> order.break_tie(int.compare(a.3, b.3))
    })
  })
}

/// A `bonus_lists` entry.
fn entry_of(
  kind: Int,
  tradeskill: Int,
  second: Int,
  third: Int,
  value: Float,
) -> #(Int, Int, Int, Int, Int) {
  #(kind, tradeskill, second, third, float32.to_bits(value))
}

/// The two entries of Weaponsmith's first tier bonus 359: kinds 8 and 13.
fn entries_of_359() -> List(#(Int, Int, Int, Int, Int)) {
  [entry_of(8, weaponsmith, 0, 0, 10.0), entry_of(13, weaponsmith, 0, 0, 0.0)]
}

/// What a play tells of a character that holds these picks and this craft.
fn played_frames(
  picks picks: List(HeldTalent),
  craft craft: Option(store.CurrentCraft),
) -> #(List(Frame), State) {
  let #(effects, played, _) =
    world_entry_support.entry_holding_talents(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 3),
      tradeskills: [learning.held_active(weaponsmith, 0)],
      achievements: three_points(),
      talent_picks: picks,
      current_craft: craft,
    )
  #(world_entry_support.frames_of(effects:), played)
}

pub fn the_bonus_list_holds_the_applied_bonuses_of_the_picks_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #(
      "the output and material filters, and one entry for each slot",
      [HeldTalent(technologist, 5, 268), HeldTalent(weaponsmith, 2, 305)],
      [
        [
          entry_of(6, weaponsmith, 0, 521, 1.0),
          entry_of(6, weaponsmith, 0, 540, 1.0),
          entry_of(6, technologist, 214, 202, 4.0),
        ],
      ],
    ),
    #(
      "329 names Outfitter and counts for the Armorer whose tier holds it",
      [HeldTalent(armorer, 0, 329)],
      [[entry_of(1, armorer, 0, 0, 5.0)]],
    ),
    #(
      "a bonus that half works sends its material kind alone",
      [HeldTalent(cooking, 2, 152)],
      [[entry_of(6, cooking, 0, 208, 1.0)]],
    ),
    #("a gap kind sends nothing", [HeldTalent(cooking, 0, 146)], []),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, lists) = row
    assert bonus_lists(frames: played_frames(picks:, craft: None).0) == lists
      as why
  })
}

/// A circuit craft of recipe 5617 with Air and Fire sockets, and a grid craft.
fn a_craft(socket_groups socket_groups: Int) -> store.CurrentCraft {
  store.CurrentCraft(
    craft_id: 77,
    tradeskill_schematic2_id: circuit_recipe,
    craft_count: 1,
    additive_count: 0,
    marker: grid_point.origin,
    socket_groups:,
  )
}

fn holding_craft(
  state state: State,
  socket_groups socket_groups: Option(Int),
) -> State {
  State(
    ..state,
    grid_craft: grid_craft.State(
      current: option.map(socket_groups, a_craft),
      finishing: None,
    ),
  )
}

/// A Weaponsmith of 3 points with 500 vouchers who holds these picks.
fn weaponsmith_with(picks picks: List(HeldTalent)) -> #(State, Rules) {
  let #(state, rules) =
    player(
      book: [learning.held_active(weaponsmith, 0)],
      achievements: three_points(),
      picks:,
    )
  let currencies =
    currency.with_amount(
      currencies: state.currencies,
      currency_type_id: 4,
      total: 500,
    )
  #(State(..state, currencies:), rules)
}

fn weapon_reset() -> intent_character.TalentAsked {
  intent_character.TalentReset(TradeskillId(weaponsmith))
}

pub fn a_talent_change_tells_the_bonuses_then_redraws_the_craft_test() -> Nil {
  use <- owned_test.run(60_000)
  let record = tradeskill_update.message_id
  let paid = 0x0919
  let stored = store.TalentPicked
  let reset = store.TalentsReset(amount: 400)
  let rows = [
    #(
      "a pick",
      [],
      pick_359(),
      stored,
      None,
      [record, opcode_bonus_list],
      entries_of_359(),
    ),
    #(
      "a pick with a circuit craft held",
      [],
      pick_359(),
      stored,
      Some(33),
      [record, opcode_bonus_list, opcode_current_craft],
      entries_of_359(),
    ),
    #(
      "a pick with a grid craft held",
      [],
      pick_359(),
      stored,
      Some(0),
      [record, opcode_bonus_list],
      entries_of_359(),
    ),
    #(
      "a reset to an empty list",
      [weapon_pick],
      weapon_reset(),
      reset,
      None,
      [record, paid, opcode_bonus_list],
      [],
    ),
    #(
      "a reset with a circuit craft held",
      [weapon_pick],
      weapon_reset(),
      reset,
      Some(33),
      [record, paid, opcode_bonus_list, opcode_current_craft],
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, asked, answer, craft, sent, entries) = row
    let #(state, rules) = weaponsmith_with(picks:)
    let state = holding_craft(state:, socket_groups: craft)
    let #(asking, _) = asked_of_the_window(state:, rules:, asked:)
    let #(_, outs) =
      learning.answered(
        state: asking,
        rules:,
        outcome: Answered(ForTalents(answer)),
      )
    let assert [#(_, frames)] = path_unlock_support.settled(outs:)
      as { why <> ": the intent settles" }
    assert cast_support.ids(frames:) == sent as why
    assert bonus_lists(frames:) == [entries] as why
  })
}

pub fn a_talent_change_is_refused_while_a_craft_finishes_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #("a pick", [], pick_359(), record(weaponsmith, 3, [])),
    #("a reset", [weapon_pick], weapon_reset(), record(weaponsmith, 3, [359])),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, asked, told) = row
    let #(state, rules) = weaponsmith_with(picks:)
    let state =
      State(
        ..state,
        grid_craft: grid_craft.State(
          current: Some(a_craft(socket_groups: 33)),
          finishing: Some(grid_craft.Finishing(
            client_cast_id: 9,
            craft_id: 77,
            additive_count: 0,
            circuit: None,
          )),
        ),
      )
    let #(after, outs) = asked_of_the_window(state:, rules:, asked:)
    assert path_unlock_support.asked(outs:) == []
      as { why <> ": nothing is saved" }
    let assert [#(_, frames)] = path_unlock_support.settled(outs:)
      as { why <> ": the intent settles" }
    assert cast_support.ids(frames:) == [tradeskill_update.message_id]
      && updates(frames:) == [told]
      as { why <> ": answered with the present record alone" }
    assert after.talent_picks == picks as why
  })
}

pub fn the_bonuses_are_told_at_login_before_the_held_craft_test() -> Nil {
  use <- owned_test.run(60_000)
  let told = [opcode_professions_list, opcode_bonus_list, opcode_current_craft]
  let rows = [
    #("with picks", [weapon_pick], None, [
      opcode_professions_list,
      opcode_bonus_list,
    ]),
    #("with none, no 0x084C", [], None, [opcode_professions_list]),
    #(
      "with a held craft",
      [weapon_pick],
      Some(a_craft(socket_groups: 33)),
      told,
    ),
    #("a held craft and no pick", [], Some(a_craft(socket_groups: 33)), [
      opcode_professions_list,
      opcode_current_craft,
    ]),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, craft, expected) = row
    let #(frames, _) = played_frames(picks:, craft:)
    assert list.filter(cast_support.ids(frames:), list.contains(told, _))
      == expected
      as why
  })
  assert bonus_lists(frames: played_frames(picks: [weapon_pick], craft: None).0)
    == [entries_of_359()]
    as "the entries of the pick"
  // A map change keeps them in the character, and the client keeps its list.
  let #(_, played, entered) =
    world_entry_support.entering_played(class_id: 4, level: 3)
  let #(rejoined, _, effects) =
    world_entry_support.rejoined(
      character: State(..played, talent_picks: [weapon_pick]),
      entered:,
    )
  assert rejoined.talent_picks == [weapon_pick] as "a map change keeps them"
  assert bonus_lists(frames: world_entry_support.frames_of(effects:)) == []
    as "and sends no list again"
}
