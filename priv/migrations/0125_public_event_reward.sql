-- How each open-world public event rewards a win: the client's PublicEventRewardType
-- (0x140687d40), which no client table gives a row of PublicEvent. Each type is the one the
-- event's retail record states, and 0 where the record states none; the events with no record
-- page are the project's choice of 0.

alter table content.public_event_run add column reward_type integer;
alter table content.public_event_run add column reward_source text;

update content.public_event_run as run
set reward_type = rewards.reward_type, reward_source = rewards.reward_source
from (values
  (43, 2, 'retail_record'),
  (100, 3, 'retail_record'),
  (142, 0, 'retail_record'),
  (147, 1, 'retail_record'),
  (154, 0, 'retail_record'),
  (163, 0, 'retail_record'),
  (238, 1, 'retail_record'),
  (252, 0, 'retail_record'),
  (254, 1, 'retail_record'),
  (255, 1, 'retail_record'),
  (256, 1, 'retail_record'),
  (262, 2, 'retail_record'),
  (263, 2, 'retail_record'),
  (264, 2, 'retail_record'),
  (265, 2, 'retail_record'),
  (266, 2, 'retail_record'),
  (267, 2, 'retail_record'),
  (268, 2, 'retail_record'),
  (401, 0, 'server_choice'),
  (437, 0, 'retail_record'),
  (484, 0, 'retail_record'),
  (520, 0, 'retail_record'),
  (532, 2, 'retail_record'),
  (534, 2, 'retail_record'),
  (535, 2, 'retail_record'),
  (537, 2, 'retail_record'),
  (538, 2, 'retail_record'),
  (539, 2, 'retail_record'),
  (540, 2, 'retail_record'),
  (542, 2, 'retail_record'),
  (546, 2, 'retail_record'),
  (547, 2, 'retail_record'),
  (548, 2, 'retail_record'),
  (549, 2, 'retail_record'),
  (551, 2, 'retail_record'),
  (553, 2, 'retail_record'),
  (569, 2, 'retail_record'),
  (588, 1, 'retail_record'),
  (701, 0, 'retail_record'),
  (864, 0, 'server_choice'),
  (865, 0, 'server_choice'),
  (866, 0, 'server_choice'),
  (867, 0, 'server_choice'),
  (868, 0, 'server_choice')
) as rewards (public_event_id, reward_type, reward_source)
where run.public_event_id = rewards.public_event_id;

alter table content.public_event_run
  alter column reward_type set not null,
  alter column reward_source set not null,
  add constraint public_event_run_reward_type_is_one_the_server_gives
    check (reward_type between 0 and 3),
  add constraint public_event_run_reward_source_is_a_content_source
    foreign key (reward_source) references content.content_source (name);

comment on column content.public_event_run.reward_type is 'The client''s PublicEventRewardType: 0 none, 1 individual, 2 speed, 3 completion. It chooses how a win''s medal is earned.';
comment on column content.public_event_run.reward_source is 'Where the reward type comes from.';
