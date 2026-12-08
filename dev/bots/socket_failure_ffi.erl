%% What socket_failure needs of the runtime and Gleam cannot do: raise a value that is no
%% panic. A Gleam panic is a map; this is the tuple {socket_failure, Failure}, so a reader
%% tells it by its shape.
-module(socket_failure_ffi).
-export([raise/1]).

raise(Failure) -> erlang:error({socket_failure, Failure}).
