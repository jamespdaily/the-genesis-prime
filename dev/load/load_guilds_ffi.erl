%% What the guild load runs need of the runtime and no Gleam library exposes
%% (load/load_guilds): the connection of each character the guilds service holds in the
%% world, which no message of the service tells. It is read from the service's state
%% (sys:get_state), as the presence records the rule keeps by character.
-module(load_guilds_ffi).
-export([connections/1]).

%% [{CharacterId, ConnectionNumber}] of the characters the service holds.
connections(Pid) ->
    found(sys:get_state(Pid)).

found(Map) when is_map(Map) ->
    lists:flatmap(
        fun
            ({{character_id, Character}, Presence}) when
                element(1, Presence) =:= presence
            ->
                {connection_id, Connection} = element(2, Presence),
                [{Character, Connection}];
            ({_, Value}) ->
                found(Value)
        end,
        maps:to_list(Map)
    );
found(Tuple) when is_tuple(Tuple) ->
    found(tuple_to_list(Tuple));
found(List) when is_list(List) ->
    case io_lib:printable_list(List) of
        true -> [];
        false -> lists:flatmap(fun found/1, proper(List))
    end;
found(_) ->
    [].

proper([Head | Tail]) -> [Head | proper(Tail)];
proper(_) -> [].
