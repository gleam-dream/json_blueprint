-module(copy_cost_ffi).
-export([
    flat_size_words/1,
    shared_size_words/1,
    external_bytes/1,
    reference_words/0,
    round_trip/1,
    through_process/1,
    allocated_words/1,
    reductions/1
]).

%% Words a copy to another process takes: sharing is not preserved.
flat_size_words(Term) -> erts_debug:flat_size(Term).

%% Words the term takes in the heap that built it, counting shared parts once.
shared_size_words(Term) -> erts_debug:size(Term).

external_bytes(Term) -> byte_size(term_to_binary(Term)).

%% Words one reference takes in a copy.
reference_words() -> erts_debug:flat_size(make_ref()).

%% The term after an external-format round trip, as a stored codec would be.
round_trip(Term) -> binary_to_term(term_to_binary(Term)).

%% The term as another process received it.
through_process(Term) ->
    Self = self(),
    Pid = spawn(fun() ->
        receive
            {term, Received} -> Self ! {back, Received}
        end
    end),
    Pid ! {term, Term},
    receive
        {back, Back} -> Back
    end.

%% Words that one run allocates on a process heap, from what the collector
%% reclaims after it. The least of three runs, since other processes count too.
allocated_words(Run) ->
    Self = self(),
    Measure = fun() ->
        Run(),
        erlang:garbage_collect(),
        {_, Before, _} = erlang:statistics(garbage_collection),
        Run(),
        erlang:garbage_collect(),
        {_, After, _} = erlang:statistics(garbage_collection),
        After - Before
    end,
    {Pid, Monitor} = spawn_opt(
        fun() -> Self ! {allocated, lists:min([Measure() || _ <- [1, 2, 3]])} end,
        [monitor, {min_heap_size, 10000000}]
    ),
    receive
        {allocated, Words} ->
            erlang:demonitor(Monitor, [flush]),
            Words;
        {'DOWN', Monitor, process, Pid, Reason} ->
            erlang:error(Reason)
    end.

%% The function calls of one run, in a process of its own.
reductions(Run) ->
    Self = self(),
    {Pid, Monitor} = spawn_opt(
        fun() ->
            Run(),
            {reductions, Before} = process_info(self(), reductions),
            Run(),
            {reductions, After} = process_info(self(), reductions),
            Self ! {reductions_used, After - Before}
        end,
        [monitor, {min_heap_size, 1000000}]
    ),
    receive
        {reductions_used, Used} ->
            erlang:demonitor(Monitor, [flush]),
            Used;
        {'DOWN', Monitor, process, Pid, Reason} ->
            erlang:error(Reason)
    end.
