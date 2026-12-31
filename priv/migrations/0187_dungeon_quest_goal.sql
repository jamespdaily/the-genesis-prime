-- The quest goals that a moment of a dungeon's event does (genesis_prime/data/world/dungeon_event,
-- `QuestGoal`). Each is a held_objective row, which stays open until the run's news does it:
-- `opens_goal_id` names the event's goal whose opening counts, and null is the event's win.
-- The rows of the events that place files hold (priv/places) are in those files.
--
-- No client row says when such a goal counts and no recording shows it: each row is a guess,
-- this project's (`server_choice`) or another server's (`bezgelor_guess`).

create table content.dungeon_quest_goal (
  quest2_id integer not null,
  objective_id integer not null,
  event_id integer not null,
  opens_goal_id integer,
  source text not null,
  constraint dungeon_quest_goal_pkey primary key (quest2_id, objective_id),
  constraint dungeon_quest_goal_event_is_stored
    foreign key (event_id) references content.dungeon_event (event_id) on delete cascade,
  constraint dungeon_quest_goal_opens_with_a_goal_of_its_event
    foreign key (event_id, opens_goal_id)
    references content.dungeon_goal (event_id, objective_id) on delete cascade,
  constraint dungeon_quest_goal_objective_is_held
    foreign key (objective_id) references content.held_objective (objective_id),
  constraint dungeon_quest_goal_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_quest_goal_ids_are_positive check (
    quest2_id > 0 and objective_id > 0 and opens_goal_id > 0)
);

-- The Sanctuary of the Swordmaiden (PublicEvent 166): Help Selene's Echo counts when goal 492,
-- Selene's, opens. Infestation (95) and Fragment Zero (680): the win.
insert into content.dungeon_quest_goal (quest2_id, objective_id, event_id, opens_goal_id, source)
values
  (9742, 18653, 166, 492, 'server_choice'),
  (9743, 18655, 166, 492, 'server_choice'),
  (10126, 19344, 680, null, 'bezgelor_guess'),
  (10127, 19346, 95, null, 'bezgelor_guess');
