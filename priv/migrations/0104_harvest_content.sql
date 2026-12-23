-- What a harvest node gives, how its recorded health is counted and which quest objective hands
-- out a gathering tool.

create table content.harvest_yield (
  tradeskill_tier_id integer not null,
  item2_id integer not null,
  role text not null,
  drops integer not null,
  "of" integer not null,
  source text not null,
  constraint harvest_yield_pkey primary key (tradeskill_tier_id, item2_id),
  constraint harvest_yield_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint harvest_yield_tradeskill_tier_id_is_positive check (tradeskill_tier_id > 0),
  constraint harvest_yield_item2_id_is_positive check (item2_id > 0),
  constraint harvest_yield_role_is_known check (role in ('primary', 'secondary')),
  constraint harvest_yield_drops_is_within_of check (drops between 1 and "of")
);
create unique index harvest_yield_has_one_primary
  on content.harvest_yield (tradeskill_tier_id) where role = 'primary';
comment on table content.harvest_yield is 'One item the nodes of a tradeskill tier give, with how often.';
comment on column content.harvest_yield.tradeskill_tier_id is 'The TradeskillTier id of the nodes.';
comment on column content.harvest_yield.item2_id is 'The Item2 id of the item a node gives.';
comment on column content.harvest_yield.role is 'primary for the item every node of the tier gives, secondary for an item given by chance.';
comment on column content.harvest_yield.drops is 'The chance of the item, as the top of the fraction drops over of.';
comment on column content.harvest_yield."of" is 'The bottom of the fraction of drops, equal to the primary item''s count of the tier.';

insert into content.harvest_yield
  (tradeskill_tier_id, item2_id, role, drops, "of", source)
values
  (8, 81821, 'primary', 134000, 134000, 'retail_record'),
  (8, 81823, 'secondary', 22479, 134000, 'retail_record'),
  (21, 81830, 'primary', 169593, 169593, 'retail_record'),
  (21, 81832, 'secondary', 28356, 169593, 'retail_record'),
  (21, 81831, 'secondary', 12704, 169593, 'retail_record'),
  (23, 81839, 'primary', 139761, 139761, 'retail_record'),
  (23, 81841, 'secondary', 40774, 139761, 'retail_record'),
  (23, 81840, 'secondary', 10153, 139761, 'retail_record'),
  (24, 81848, 'primary', 317732, 317732, 'retail_record'),
  (24, 81850, 'secondary', 50344, 317732, 'retail_record'),
  (24, 81849, 'secondary', 22940, 317732, 'retail_record'),
  (25, 81857, 'primary', 422735, 422735, 'retail_record'),
  (25, 81859, 'secondary', 65062, 422735, 'retail_record'),
  (25, 81858, 'secondary', 29977, 422735, 'retail_record'),
  (28, 14700, 'primary', 66807, 66807, 'retail_record'),
  (29, 14701, 'primary', 102538, 102538, 'retail_record'),
  (30, 14702, 'primary', 12797, 12797, 'retail_record'),
  (31, 14703, 'primary', 195334, 195334, 'retail_record'),
  (32, 14704, 'primary', 203581, 203581, 'retail_record'),
  (46, 14781, 'primary', 77770, 77770, 'retail_record'),
  (46, 14774, 'secondary', 11816, 77770, 'retail_record'),
  (47, 14782, 'primary', 89141, 89141, 'retail_record'),
  (47, 14775, 'secondary', 13926, 89141, 'retail_record'),
  (48, 14783, 'primary', 70253, 70253, 'retail_record'),
  (48, 14776, 'secondary', 11901, 70253, 'retail_record'),
  (49, 14784, 'primary', 161573, 161573, 'retail_record'),
  (49, 14777, 'secondary', 28178, 161573, 'retail_record'),
  (50, 16565, 'primary', 247382, 247382, 'retail_record'),
  (50, 14778, 'secondary', 41137, 247382, 'retail_record');

create table content.harvest_node_step (
  creature_id integer not null,
  level integer not null,
  health_step integer not null,
  source text not null,
  constraint harvest_node_step_pkey primary key (creature_id, level),
  constraint harvest_node_step_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint harvest_node_step_creature_id_is_a_creature
    check (creature_id between 1 and 262143),
  constraint harvest_node_step_level_is_positive check (level > 0),
  constraint harvest_node_step_health_step_is_positive check (health_step > 0)
);
comment on table content.harvest_node_step is 'The health one unit of a node''s size adds, for the nodes whose yield grows with their health.';
comment on column content.harvest_node_step.level is 'The level of the node.';
comment on column content.harvest_node_step.health_step is 'The health of one size step; a node''s size is its maximum health divided by this.';

insert into content.harvest_node_step (creature_id, level, health_step, source)
values
  (18563, 10, 770, 'world_database'),
  (24518, 10, 770, 'world_database'),
  (35612, 8, 498, 'world_database'),
  (35673, 12, 1040, 'world_database'),
  (20408, 15, 1604, 'world_database'),
  (24582, 15, 1604, 'world_database'),
  (35674, 18, 2274, 'world_database'),
  (27968, 20, 2658, 'world_database'),
  (34032, 20, 2658, 'world_database'),
  (35675, 24, 3346, 'world_database'),
  (24681, 25, 3534, 'world_database'),
  (24682, 25, 3534, 'world_database'),
  (35676, 28, 3959, 'world_database'),
  (34065, 30, 4459, 'world_database'),
  (34066, 30, 4459, 'world_database'),
  (34067, 35, 5337, 'world_database'),
  (34068, 35, 5337, 'world_database'),
  (34069, 40, 6557, 'world_database'),
  (34071, 40, 6557, 'world_database'),
  (34072, 45, 8176, 'world_database'),
  (34073, 45, 8176, 'world_database'),
  (34074, 50, 10177, 'world_database'),
  (34076, 50, 10177, 'world_database'),
  (26369, 10, 616, 'world_database'),
  (27265, 15, 1283, 'world_database'),
  (27267, 25, 2827, 'world_database'),
  (31811, 35, 4269, 'world_database'),
  (31816, 45, 6540, 'world_database');

create table content.harvest_tool_grant (
  quest_objective_id integer not null,
  item2_id integer not null,
  source text not null,
  constraint harvest_tool_grant_pkey primary key (quest_objective_id),
  constraint harvest_tool_grant_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint harvest_tool_grant_quest_objective_id_is_positive check (quest_objective_id > 0),
  constraint harvest_tool_grant_item2_id_is_positive check (item2_id > 0)
);
comment on table content.harvest_tool_grant is 'The quest objective at which the player is given a gathering tool.';
comment on column content.harvest_tool_grant.quest_objective_id is 'The QuestObjective id of the talk objective.';
comment on column content.harvest_tool_grant.item2_id is 'The Item2 id of the tool given.';

insert into content.harvest_tool_grant (quest_objective_id, item2_id, source)
values
  (16237, 12631, 'client'),
  (16310, 12631, 'client'),
  (16313, 12631, 'client'),
  (16316, 12631, 'client'),
  (16234, 16051, 'client'),
  (16330, 16051, 'client'),
  (16333, 16051, 'client'),
  (16384, 16051, 'client'),
  (16247, 17978, 'client'),
  (16375, 17978, 'client'),
  (16378, 17978, 'client'),
  (16381, 17978, 'client');
