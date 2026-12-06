-- Content table `tool_objective`: the QuestObjective rows of type 5 (a scripted objective, done
-- only by the server's 0x361) that ask the player to use a tool at the units of the objective's
-- reward pane, loaded once at start into a persistent term (genesis_prime/content) and never
-- queried during play. It follows the pattern of `click_objective` (0047, 0053): `source` and
-- `source_row`, and the same checks.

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
