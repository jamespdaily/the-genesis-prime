-- Content table `tool_objective`: the QuestObjective rows of type 5 (a scripted objective, done
-- only by the server's 0x361) that ask the player to use a tool at the units of the objective's
-- reward pane, loaded once at start into a persistent term (genesis_prime/content) and never
-- queried during play. It follows the pattern of `click_objective` (0047, 0053): `source` and
-- `source_row`, and the same checks.
--
-- The client counts a unit of the objective's reward pane TargetGroup for an objective of any
-- type (0x140550c50), and its tracker holds a button for a type 5 objective (0x176), so a row
-- here is done by pressing the button of its linked spell at units of its pane, one count for
-- each unit. The client has no rule that says which type 5 objective asks for a tool or which
-- spell is the tool, so each row is the server's choice (`server_choice`): the spell is the one
-- whose Spell4 description names the quest ("Q5041") and whose cast group is the reward pane,
-- or else the one spell that names the quest (genesis_prime/shared/quest/tool_link). The load
-- checks each row against the client's tables (genesis_prime/character/quest/tool_objective).
--
-- What this table does not state: the link and the count of one press for each new unit are
-- guesses of the server, not a client rule. A type 5 step that asks for a tool and has no row
-- here (its spell is aimed at the caster, no unit of it is spawned, no press could count, or
-- several spells or none name its quest) keeps finishing when the quest is accepted.
--
-- Objective 8366 (quest 5594) has no row: the one creature of its reward pane has Creature2.flags
-- bit 0 set and the spell's cast group is 0, so the client refuses every press at it (result 89,
-- the cast-group check 0x1403b44b0) and the step could never count. It keeps finishing when the
-- quest is accepted.

create table tool_objective (
  objective_id integer not null,
  source text not null,
  source_row integer,
  constraint tool_objective_pkey primary key (objective_id),
  constraint tool_objective_id_is_positive check (objective_id > 0),
  constraint tool_objective_source_is_a_content_source
    foreign key (source) references content_source (name),
  constraint tool_objective_source_row_is_unique unique (source, source_row),
  constraint tool_objective_source_row_is_positive check (source_row > 0),
  constraint tool_objective_world_database_row_has_a_source_row
    check ((source = 'world_database') = (source_row is not null))
);

insert into tool_objective (objective_id, source) values
  (7224, 'server_choice'),
  (7225, 'server_choice'),
  (7367, 'server_choice'),
  (7722, 'server_choice'),
  (7854, 'server_choice'),
  (7961, 'server_choice'),
  (8855, 'server_choice'),
  (8920, 'server_choice'),
  (8965, 'server_choice'),
  (8966, 'server_choice'),
  (9690, 'server_choice'),
  (10277, 'server_choice'),
  (13777, 'server_choice'),
  (13904, 'server_choice');
