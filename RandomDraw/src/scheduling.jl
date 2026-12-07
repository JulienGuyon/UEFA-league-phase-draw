# The scheduling constraint: can a set of matchups be played in m = pk match days,
# every team playing exactly once per match day? In graph terms: is the chromatic
# index of the draw graph equal to its degree?

"""
    find_schedule(matches, format, optimizer) -> Union{Nothing, Vector{Int}}

Look for a compact schedule of `matches` (pairs of teams): an assignment of each
match to one of the `nmatchdays(format)` match days such that no team plays twice
on the same day. Return the match day of each match, or `nothing` if no such
schedule exists, i.e. if the draw graph needs an extra match day.

This is an edge colouring of the draw graph with ``pk`` colours, solved as an
integer program.
"""
function find_schedule(
    matches::AbstractVector{<:Tuple{Integer,Integer}},
    format::Format,
    optimizer,
)
    days = 1:nmatchdays(format)
    matches_of = [Int[] for _ in 1:nteams(format)]
    for (e, (i, j)) in enumerate(matches)
        push!(matches_of[i], e)
        push!(matches_of[j], e)
    end
    # A team with more matches than match days cannot be scheduled.
    any(>(length(days)) ∘ length, matches_of) && return nothing

    model = new_model(optimizer)
    @variable(model, on_day[eachindex(matches), days], Bin)
    @constraint(model, [e in eachindex(matches)], sum(on_day[e, t] for t in days) == 1)
    @constraint(model, [i in eachindex(matches_of), t in days],
        sum(on_day[e, t] for e in matches_of[i]) <= 1)

    solve_feasibility!(model) || return nothing
    return [findfirst(t -> value(on_day[e, t]) > 0.5, days) for e in eachindex(matches)]
end

"""
    is_schedulable(matches, format, optimizer) -> Bool

Whether `matches` can be played in `nmatchdays(format)` match days.
See [`find_schedule`](@ref).
"""
function is_schedulable(matches, format::Format, optimizer)
    return find_schedule(matches, format, optimizer) !== nothing
end

"""
    needs_extra_matchday(outcomes, competition; solver = HiGHSSolver(),
                         ntasks = Threads.nthreads()) -> BitVector

For each draw outcome, whether its matchups cannot be played in
`nmatchdays(competition)` match days. Useful after draws made with
`IgnoreScheduling` to estimate how often the scheduling constraint matters.
"""
function needs_extra_matchday(
    outcomes::AbstractVector,
    competition::Competition;
    solver::Solver = HiGHSSolver(),
    ntasks::Integer = Threads.nthreads(),
)
    extra = Vector{Bool}(undef, length(outcomes))   # one slot per draw: safe across tasks
    ntasks = clamp(ntasks, 1, max(length(outcomes), 1))
    @sync for task in 1:ntasks
        Threads.@spawn begin
            optimizer = worker_optimizer(solver)
            for s in task:ntasks:length(outcomes)
                extra[s] = !is_schedulable(outcomes[s].matches, competition.format, optimizer)
            end
        end
    end
    return BitVector(extra)
end
