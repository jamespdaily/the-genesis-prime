%% What the channels load tool (load/load_channels) needs of the runtime and no Gleam library
%% or other load tool exposes: the memory an ETS table holds.
-module(load_channels_ffi).
-export([table_bytes/1]).

table_bytes(Name) ->
    ets:info(Name, memory) * erlang:system_info(wordsize).
