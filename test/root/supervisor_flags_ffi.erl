-module(supervisor_flags_ffi).
-export([read/1, read_factory/1]).

%% The supervisor's flags as the Gleam record `Flags(strategy, intensity,
%% period)`, which is the tuple {flags, Strategy, Intensity, Period}, with the
%% strategy as the atom of the Gleam variant (one_for_one, one_for_all or
%% rest_for_one). `supervisor` keeps its flags in the record
%% #state{name, strategy, children, dynamics, intensity, period, ...}
%% (lib/stdlib/src/supervisor.erl of OTP 29.1.3), so they are elements 3, 6
%% and 7 of the state; a state of any other shape is an error, not a guess.
-spec read(pid()) ->
    {flags, one_for_one | one_for_all | rest_for_one, non_neg_integer(),
        pos_integer()}.
read(Supervisor) ->
    case state_flags(Supervisor) of
        {Strategy, Intensity, Period}
          when Strategy =:= one_for_one; Strategy =:= one_for_all; Strategy =:= rest_for_one ->
            {flags, Strategy, Intensity, Period};
        Other ->
            error({unexpected_supervisor_state, Other})
    end.

%% The intensity and period of a `simple_one_for_one` supervisor (pgo's `pgo_connection_sup`),
%% whose strategy `read`'s record cannot name; a supervisor of any other strategy is an error,
%% not a guess.
-spec read_factory(pid()) -> {non_neg_integer(), pos_integer()}.
read_factory(Supervisor) ->
    case state_flags(Supervisor) of
        {simple_one_for_one, Intensity, Period} -> {Intensity, Period};
        Other -> error({unexpected_supervisor_state, Other})
    end.

%% Elements 3, 6 and 7 of the state; any other shape of state is returned as it is.
state_flags(Supervisor) ->
    case sys:get_state(Supervisor) of
        State when element(1, State) =:= state,
                   is_integer(element(6, State)),
                   is_integer(element(7, State)) ->
            {element(3, State), element(6, State), element(7, State)};
        Other ->
            Other
    end.
