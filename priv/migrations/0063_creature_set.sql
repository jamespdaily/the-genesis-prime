-- Content table `creature_set`: the creature set the server gives a creature, the 18-bit
-- value its 0x262 carries as `field_20` and the client's TargetGroup type 9 tests
-- (`TargetGroup.type.9`, `TargetGroupContainsUnit` 0x1403b4a20, `opcode.0x262.unit_fields`).
-- A unit is in a type 9 group when one of the group's non-zero words equals the value, and a
-- unit of value 0 is in none. The client keeps no table of which creature has which value,
-- and no record the project holds gives one, so every `set_id` below is the server's own pick.
--
-- `source` says where the creature of a row comes from, not the value: `retail_record` for a
-- creature a retail record (Jabbithole's quest page) names for the objective's quest, `client`
-- for a creature the objective's own client text names, `server_choice` for a creature the
-- server chose.
--
-- A row is keyed by the creature's Creature2 id. A creature with no row carries 0. The load
-- refuses a row whose creature the client's Creature2 table lacks and a set that no type 9
-- word of the client's TargetGroup table holds, since no group could test it
-- (genesis_prime/shared/creature/creature_set).

create table creature_set (
  creature_id integer primary key,
  set_id integer not null,
  source text not null,
  constraint creature_set_source_is_a_content_source
    foreign key (source) references content_source (name),
  constraint creature_set_creature_id_is_a_creature
    check (creature_id between 1 and 262143),
  constraint creature_set_set_id_is_in_18_bits
    check (set_id between 1 and 262143)
);
comment on table creature_set is 'The creature set value the server gives a creature: field_20 of its 0x262, tested by the client''s TargetGroup type 9.';
comment on column creature_set.set_id is 'The set value, one the server picked from the type 9 words of the objective''s group (a guess: the client holds no table of sets).';
comment on column creature_set.source is 'Where the creature of the row comes from: retail_record, client or server_choice.';

-- QuestObjective 4918 (type 8, quest 3797 Securing the Area): data 1177, a type 11 group
-- over 1160, 1113, 1891, 6406 and 7235. Group 1160 (type 11) names group 1159 (type 9, words
-- 12537 and 11998). Of the creatures Jabbithole's page of the quest names, Creature2 51126
-- is the one the type 1 groups of 1177 do not hold; the eight others are counted through them
-- already.
insert into creature_set (creature_id, set_id, source) values
  (51126, 12537, 'retail_record');

-- QuestObjective 6176 (type 8, quest 4536 Yeti Extermination): data 1584 (type 9, words
-- 16040, 16041 and 16042). Jabbithole's page of the quest names the Icemaw Frostclaw,
-- Creature2 16632 (client text 151559). The other creature of the quest, 16630, belongs to
-- QuestObjective 6178, and 16631 has no spawn.
insert into creature_set (creature_id, set_id, source) values
  (16632, 16040, 'retail_record');

-- QuestObjective 7898 (type 8, quest 5347 Toxin Feeders): data 2351 (type 9, words 22680
-- and 22681). The objective's own client text names both creatures (`$m(creature=...)`),
-- Creature2 23301 and 23302 (client text 192462, "Kill $m(creature=23301) and
-- $m(creature=23302)"; their name texts read Toxic Fraz and Toxic Frizlet). Jabbithole's name
-- for 23301 matches no Creature2 row exactly, so the client's text is the source. Group 6209,
-- the reward pane of QuestObjective 7911 (type 32, quest 5348), also holds 22680; type 32
-- counts no kill, so a kill of either creature does not advance it.
insert into creature_set (creature_id, set_id, source) values
  (23301, 22680, 'client'),
  (23302, 22680, 'client');

-- QuestObjective 7941 (type 8, quest 5397 Purging the Truth): data 2362 (type 9, words
-- 23050, 23051, 23052, 23053, 22890, 22807 and 22809). Jabbithole's page of the quest names
-- these eight creatures, each with a spawn in world 51.
insert into creature_set (creature_id, set_id, source) values
  (22456, 23050, 'retail_record'),
  (23656, 23050, 'retail_record'),
  (23657, 23050, 'retail_record'),
  (22458, 23050, 'retail_record'),
  (23658, 23050, 'retail_record'),
  (23519, 23050, 'retail_record'),
  (22460, 23050, 'retail_record'),
  (23660, 23050, 'retail_record');

-- QuestObjective 17983 (type 8, quest 9426 Simple Samples): data 9166, a type 11 group over
-- 8996 and 9165 (type 9, word 60157). A guess by elimination: Jabbithole's page of the quest
-- names spawned creatures, and these eight are the ones that none of the quest's other three
-- objectives (17981, 17982 and 17984) names in its own data.
insert into creature_set (creature_id, set_id, source) values
  (23589, 60157, 'server_choice'),
  (29639, 60157, 'server_choice'),
  (9634, 60157, 'server_choice'),
  (9633, 60157, 'server_choice'),
  (23588, 60157, 'server_choice'),
  (61532, 60157, 'server_choice'),
  (15756, 60157, 'server_choice'),
  (23427, 60157, 'server_choice');

-- QuestObjective 18095 (type 8, quest 9475 Vermin): data 9008 (type 9, words 58915, 58916
-- and 58917). Jabbithole's page of the quest names four creatures: Darkcavern Slank, Mite,
-- Snapper and Lasher, and its objectives are "Kill slanks", "Kill spikehordes" and "Kill a
-- Lasher". The quest's two type 2 objectives kill one creature each: QuestObjective 18094
-- kills Creature2 59613 (the Slank) and 18096 kills 59011 (the Lasher). So the Mite and the
-- Snapper are the spikehordes of 18095. The client's name texts agree: Creature2 59015 reads
-- "Darkcavern Mite" (text 560905) and 59017 reads "Darkcavern Snapper" (text 560924).
insert into creature_set (creature_id, set_id, source) values
  (59015, 58915, 'retail_record'),
  (59017, 58915, 'retail_record');
