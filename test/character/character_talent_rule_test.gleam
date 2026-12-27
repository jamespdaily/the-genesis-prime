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

import character/character_loot_support as loot
import character/quest/dorian_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_rule.{
  type Out, type Rules, ToLink, ToUnit,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/profession_entry.{type ProfessionEntry}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldTalent, type HeldTradeskill, CurrencyChange, ForTalents,
  HeldAchievement, HeldTalent,
}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{Some}
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/item_builder
import support/path_unlock_support
import support/planted_table.{Integer}
import support/tradeskill_learn_support as learning
import support/trainer_support as trainers
import tools/owned_test

const seq = 7

const weaponsmith = 1

const cooking = 2

const armorer = 12

const outfitter = 14

const technologist = 16

const filetime = 133_000_000_000_000_000

const weapon_pick = HeldTalent(1, 0, 359)

fn completed(achievement_id: Int) -> store.HeldAchievement {
  HeldAchievement(
    achievement_id:,
    word_a: 1,
    word_b: 0,
    completed_filetime: filetime,
  )
}

/// Weaponsmith's 3 points.
fn three_points() -> List(store.HeldAchievement) {
  [completed(6675), completed(6676)]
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
  list.filter(frames, fn(frame) {
    frame.message_id == tradeskill_update.message_id
  })
  |> list.map(fn(frame) {
    let assert Ok(update) = tradeskill_update.decode(frame.body)
      as "a 0x0860 the codec reads"
    said(update.entry)
  })
}

/// The frames the settled intents carry, one list for each.
fn settled(outs outs: List(Out)) -> List(List(Frame)) {
  list.filter_map(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(frames:, ..)) -> Ok(frames)
      _ -> Error(Nil)
    }
  })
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
  assert settled(outs) == [] as "the intent waits for the answer"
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
      let assert [frames] = settled(outs) as { why <> ": the intent settles" }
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
  assert settled(outs) == [[]] as "and settles with no frame"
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
        [completed(2531)],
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
      let assert [[told, paid]] = settled(outs)
        as { why <> ": two frames settle the intent" }
      assert updates(frames: [told]) == [record(tradeskill, points, [])]
        as { why <> ": the record first, its picks gone" }
      assert paid == currency.changed_frame(currency_type_id:, total: 400)
        as { why <> ": then the currency" }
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
      assert kept.talent_picks == [pick] && settled(outs) == [[]]
        as { why <> ": not reset at the store: nothing changes or is told" }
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

/// The frames the unit writes before each copy the answer sends it, then those the answer and
/// the applied copies write or settle with.
fn frames_after(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Frame)) {
  let #(state, outs) = driver.steps(state:, rules:, messages: [message])
  let #(state, released) = driver.applied_each(state:, rules:, outs:)
  let copied =
    list.flat_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.Copy(before:, ..)) -> before
        _ -> []
      }
    })
  #(
    state,
    list.flatten([
      copied,
      dorian_support.frames_of(outs:),
      dorian_support.frames_of(outs: released),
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
  let #(player, rules) = driver.a_player_in(tables:, level: 10, quests: [])
  let rules = trainers.rules_with_the_vendor(rules:)
  let state =
    holding(
      state: player.character,
      book: [learning.held_active(technologist, 0)],
      achievements:,
      picks:,
    )
  let state =
    State(
      ..state,
      items: list.filter(state.items, fn(item) { item.location != 1 }),
      schematics: set.from_list([1243]),
      materials: [
        store.HeldMaterial(material_id: 11, count: 10),
        store.HeldMaterial(material_id: 107, count: 4),
      ],
      window: Some(interaction.Station(unit_id: trainers.unit)),
    )
  let #(asking, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Craft(
        from: state.unit,
        station: trainers.unit,
        schematic: 1243,
        count: 1,
        facts: facts_support.at(
          picture: trainers.picture_with_the_vendor(
            creature_id: 56_722,
            gap: 1.0,
          ),
          now_ms: 1000,
        ),
      ),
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
  use tables <- quest_turn_in_support.with_changes(changes: two_rows())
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
      achievements: [completed(1471)],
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

/// The changes that give quest 7415 two fixed tradeskill rows (Weaponsmith and tradeskill 17),
/// with Dorian receiving it.
fn two_rows() -> List(#(String, Int, List(#(String, planted_table.Cell)))) {
  [
    quest_turn_in_support.receiving(7415),
    #("Quest2Reward", 2471, [#("quest2Id", Integer(7415))]),
  ]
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
    use tables <- quest_turn_in_support.with_changes(changes: two_rows())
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
      ..two_rows()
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
      stands: character.StandsOwed(played_filetime: filetime),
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
