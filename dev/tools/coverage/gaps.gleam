//// What the server leaves undone, as the coverage measure prints it.
////
//// ```
//// each module's `gaps()`  ──▶  registry  ──▶  render  ──▶  the measure's section
//// ```
////
//// - The registry calls `gaps()` of every module that declares it, in the order of the
////   list below; `test/code_rule/gap_rule` fails a module that declares `gaps` and is
////   not called here.
//// - The section holds the entries no other section of the measure prints: the engine
////   checklists, the later abilities, the press report, the items' uses and the left-out
////   parts keep printing what they print.
//// - The render groups the entries by area in the order each area is first met, and keeps
////   the entries' order within an area.

import bots/item_sweep
import bots/quest_walk
import bots/sitting_bot
import bots/sitting_bot/creature_book
import bots/sitting_bot/seat_rule
import bots/spell_sweep
import bots/tutorial_bot
import bots/vendor_sweep
import genesis_prime/character/ability/amp_reset
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/account_inventory
import genesis_prime/character/challenge/challenge
import genesis_prime/character/chat/dev_command
import genesis_prime/character/cinematic
import genesis_prime/character/daily_login
import genesis_prime/character/flight_purchase
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship
import genesis_prime/character/friendship/own_status
import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild
import genesis_prime/character/info/info as character_info
import genesis_prime/character/interaction
import genesis_prime/character/item/conversion
import genesis_prime/character/item/currency
import genesis_prime/character/item/random_stat
import genesis_prime/character/item/satchel_move
import genesis_prime/character/item/wear
import genesis_prime/character/item_store/item_store
import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/keys/keys
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/path_reward
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/pushed_item
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/rotation_essence_reward
import genesis_prime/character/quest/tool_objective
import genesis_prime/character/quest/virtual_pane
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/house
import genesis_prime/character/residence/neighbours
import genesis_prime/character/residence/plot_exit
import genesis_prime/character/residence/privacy
import genesis_prime/character/residence/visit
import genesis_prime/character/reward/contract_track
import genesis_prime/character/reward/reward_rotation
import genesis_prime/character/seat
import genesis_prime/character/support/report
import genesis_prime/character/title_grant
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/tradeskill/gather
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/character/world_entry
import genesis_prime/data/gap.{type Entry}
import genesis_prime/data/message/achievement_list
import genesis_prime/data/message/movement_kind_4
import genesis_prime/data/message/movement_path
import genesis_prime/data/message/movement_timed_path
import genesis_prime/data/message/professions_list
import genesis_prime/data/message/quest_log
import genesis_prime/data/message/reward_property_integer
import genesis_prime/data/message/shared_item
import genesis_prime/data/message/spell_damage_description
import genesis_prime/data/message/spell_missed
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/store_catalog_begin
import genesis_prime/data/message/store_offer
import genesis_prime/data/message/store_offer_price
import genesis_prime/data/message/store_purchase_row
import genesis_prime/data/message/vendor_items
import genesis_prime/data/world/combatant
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/target_group
import genesis_prime/link/character_select
import genesis_prime/link/dropped
import genesis_prime/link/hello_reply
import genesis_prime/link/routing
import genesis_prime/map/dungeon_copy
import genesis_prime/map/objective_spawn
import genesis_prime/map/public_event
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/health/look as look_record
import genesis_prime/platform/health/looker
import genesis_prime/platform/recording/fixture as wire_recording_fixture
import genesis_prime/platform/socket/shell as socket_shell
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/who
import genesis_prime/shared/combat/cooldown
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/creature/spawn_ground
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/look
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/player/path_log
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/server_proxy
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/sprint
import genesis_prime/shared/spell/ticking
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/control as cast_control
import genesis_prime/unit/cast/cost as cast_cost
import genesis_prime/unit/cast/heal as cast_heal
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/combat_log_options
import genesis_prime/unit/creature/creature
import genesis_prime/unit/creature/creature_control
import genesis_prime/unit/creature/creature_fight
import genesis_prime/unit/life/heal_split
import genesis_prime/unit/life/landing as connection_landing
import genesis_prime/unit/life/player_control
import genesis_prime/unit/movement/dash
import genesis_prime/unit/movement/movement
import genesis_prime/unit/player/weapons
import genesis_prime/unit/process as unit_process
import genesis_prime/unit/ride/ride_step
import genesis_prime/unit/sight/held_target
import genesis_prime/unit/spell/casting
import genesis_prime/unit/spell/class_attack
import genesis_prime/unit/spell/item_use
import genesis_prime/unit/spell/strike
import glance
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/string
import tools/retail_creature_vendor

/// Every module's entries, in the order the modules are listed.
pub fn registry() -> List(Entry) {
  list.flatten([
    quest.gaps(),
    quest_turn_in.gaps(),
    rotation_essence_reward.gaps(),
    reward_rotation.gaps(),
    currency.gaps(),
    decor.gaps(),
    house.gaps(),
    flight_purchase.gaps(),
    rapid_transport.gaps(),
    seat.gaps(),
    communicator_call.gaps(),
    objective.gaps(),
    prerequisite.gaps(),
    item_property.gaps(),
    reward_property.gaps(),
    item_use.gaps(),
    account_inventory.gaps(),
    class_attack.gaps(),
    random_stat.gaps(),
    satchel_move.gaps(),
    target_group.gaps(),
    combatant.gaps(),
    interaction.gaps(),
    vendor_purchase.gaps(),
    dev_command.gaps(),
    chat_channel.gaps(),
    channel_rule.gaps(),
    who.gaps(),
    character_info.gaps(),
    friendship.gaps(),
    account_friends.gaps(),
    account_status.gaps(),
    friend_status.gaps(),
    own_status.gaps(),
    group.gaps(),
    finder.gaps(),
    guild.gaps(),
    mail.gaps(),
    commodity.gaps(),
    auction.gaps(),
    item_store.gaps(),
    store_catalog.gaps(),
    store_catalog_begin.gaps(),
    store_offer.gaps(),
    store_offer_price.gaps(),
    store_purchase_row.gaps(),
    report.gaps(),
    keys.gaps(),
    routing.gaps(),
    hello_reply.gaps(),
    dropped.gaps(),
    vendor_sale.gaps(),
    wear.gaps(),
    world_entry.gaps(),
    plot_exit.gaps(),
    visit.gaps(),
    privacy.gaps(),
    neighbours.gaps(),
    casting.gaps(),
    daily_login.gaps(),
    contract_track.gaps(),
    challenge.gaps(),
    schematic_book.gaps(),
    tradeskill_book.gaps(),
    talents.gaps(),
    craft.gaps(),
    conversion.gaps(),
    grid_craft.gaps(),
    circuit_craft.gaps(),
    gather.gaps(),
    achievement_book.gaps(),
    title_grant.gaps(),
    path_log.gaps(),
    path_reward.gaps(),
    spell_plan.gaps(),
    spell_area.gaps(),
    spell_effect.gaps(),
    ticking.gaps(),
    forced_move.gaps(),
    unit_casts.gaps(),
    unit_properties.gaps(),
    gear.gaps(),
    creature_control.gaps(),
    player_control.gaps(),
    creature.gaps(),
    creature_fight.gaps(),
    creature_attack_guess.gaps(),
    creature_special.gaps(),
    boss_ability.gaps(),
    creature_drop.gaps(),
    creature_route.gaps(),
    spawn_ground.gaps(),
    movement.gaps(),
    achievement_list.gaps(),
    movement_kind_4.gaps(),
    movement_path.gaps(),
    movement_timed_path.gaps(),
    professions_list.gaps(),
    quest_log.gaps(),
    reward_property_integer.gaps(),
    shared_item.gaps(),
    spell_damage_description.gaps(),
    spell_missed.gaps(),
    spell_started.gaps(),
    vendor_items.gaps(),
    retail_creature_vendor.gaps(),
    server_proxy.gaps(),
    cooldown.gaps(),
    look.gaps(),
    hit.gaps(),
    strike.gaps(),
    connection_landing.gaps(),
    click_objective.gaps(),
    tool_objective.gaps(),
    kill_objective.gaps(),
    held_objective.gaps(),
    collect_source.gaps(),
    pushed_item.gaps(),
    virtual_pane.gaps(),
    class_resource.gaps(),
    dash.gaps(),
    sprint.gaps(),
    weapons.gaps(),
    character_select.gaps(),
    cast_press.gaps(),
    ride_step.gaps(),
    activate.gaps(),
    limited_action_set.gaps(),
    amp_reset.gaps(),
    cast.gaps(),
    cast_control.gaps(),
    cast_cost.gaps(),
    cast_heal.gaps(),
    combat_log_options.gaps(),
    cast_proc.gaps(),
    heal_split.gaps(),
    objective_spawn.gaps(),
    public_event.gaps(),
    dungeon_copy.gaps(),
    dungeon_event.gaps(),
    wire_recording_fixture.gaps(),
    look_record.gaps(),
    looker.gaps(),
    socket_shell.gaps(),
    unit_process.gaps(),
    creature_book.gaps(),
    tutorial_bot.gaps(),
    seat_rule.gaps(),
    held_target.gaps(),
    sitting_bot.gaps(),
    spell_sweep.gaps(),
    vendor_sweep.gaps(),
    item_sweep.gaps(),
    quest_walk.gaps(),
    cinematic.gaps(),
  ])
}

/// The `pub fn gaps()` with no parameters that the module declares, when it does.
pub fn declaration(_module: glance.Module) -> Option(glance.Function) {
  None
}

/// What `gaps()` of the module with this name, such as `bots/quest_walk`, gives.
pub fn gaps_of(_module: String) -> List(Entry) {
  []
}

/// The section: a first line with the counts, then each area with a bullet for each of
/// its entries, or a line saying there are none when the list is empty.
pub fn render(entries entries: List(Entry)) -> String {
  let heading = "Gaps the server has: "
  case entries {
    [] -> heading <> "no gaps"
    [_, ..] -> {
      let areas = list.unique(list.map(entries, fn(entry) { entry.area }))
      string.join(
        [
          heading
            <> int.to_string(list.length(entries))
            <> " entries in "
            <> int.to_string(list.length(areas))
            <> " areas",
          ..list.map(areas, fn(area) { area_lines(entries:, area:) })
        ],
        "\n",
      )
    }
  }
}

/// An area's heading and a bullet for each of its entries.
fn area_lines(entries entries: List(Entry), area area: String) -> String {
  let bullets =
    list.filter_map(entries, fn(entry) {
      case entry.area == area {
        True -> Ok("- " <> entry.missing)
        False -> Error(Nil)
      }
    })
  string.join([area <> ":", ..bullets], "\n")
}

/// The words a change-log sentence uses, which a sentence of what the code does leaves out.
const change_log_words = ["now", "yet", "no longer", "used to", "so far"]

/// What is wrong with the entries, one line each: an area or a sentence that is empty or
/// only white space, a sentence that holds a change-log word, and an entry listed twice. A
/// breach stops the measure with exit code 1.
pub fn breaches(entries entries: List(Entry)) -> List(String) {
  let blank =
    list.filter_map(entries, fn(entry) {
      case string.trim(entry.area) == "" || string.trim(entry.missing) == "" {
        True -> Ok("a gap with no area or no sentence: " <> describe(entry))
        False -> Error(Nil)
      }
    })
  let change_log =
    list.filter_map(entries, fn(entry) {
      case
        list.any(change_log_words, fn(word) {
          words_contain(sentence: entry.missing, phrase: word)
        })
      {
        True -> Ok("a gap sentence with a change-log word: " <> describe(entry))
        False -> Error(Nil)
      }
    })
  let repeated =
    list.filter_map(list.unique(entries), fn(entry) {
      case list.count(entries, fn(other) { other == entry }) > 1 {
        True -> Ok("a gap listed twice: " <> describe(entry))
        False -> Error(Nil)
      }
    })
  list.flatten([blank, change_log, repeated])
}

/// Whether the sentence holds the phrase as whole words.
fn words_contain(sentence sentence: String, phrase phrase: String) -> Bool {
  let words = fn(text) {
    text
    |> string.lowercase
    |> string.replace(",", " ")
    |> string.replace(";", " ")
    |> string.replace(":", " ")
    |> string.replace(".", " ")
    |> string.split(" ")
    |> list.filter(fn(word) { word != "" })
    |> string.join(" ")
  }
  string.contains(" " <> words(sentence) <> " ", " " <> words(phrase) <> " ")
}

fn describe(entry: Entry) -> String {
  entry.area <> ": " <> entry.missing
}

/// The section over the real registry.
pub fn report() -> String {
  render(entries: registry())
}
