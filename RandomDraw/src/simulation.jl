# Common interface of the draw procedures, and Monte Carlo simulation.

"""
    DrawMethod

A draw procedure: [`DrawMatchupsFirst`](@ref) or [`BuildScheduleFirst`](@ref).

A method implements `workspace(method, competition, optimizer)`, which builds the
reusable data of one worker (integer programs in particular), and
`draw!(rng, workspace)`, which performs one draw and returns a
[`DrawOutcome`](@ref).
"""
abstract type DrawMethod end

"""
    DrawOutcome

Result of a draw: the list of `matches`, as pairs `(home, away)` of team indices.
For [`BuildScheduleFirst`](@ref), `assignment[s]` is the team assigned to
placeholder `s` (empty otherwise) and `oriented` tells whether the template
specifies the venues; if not, the order within a pair is meaningless.
"""
struct DrawOutcome
    matches::Vector{Tuple{Int,Int}}
    assignment::Vector{Int}
    oriented::Bool
end

DrawOutcome(matches) = DrawOutcome(matches, Int[], true)

"""
    DeadEndError

Thrown when no admissible option is left at some step of a draw. Since every
choice is checked to keep the draw completable, this can only happen if the
competition admits no valid draw at all, or in case of a solver failure.
"""
struct DeadEndError <: Exception
    message::String
end

Base.showerror(io::IO, e::DeadEndError) = print(io, "DeadEndError: ", e.message)

"Counters describing the work done during one draw."
Base.@kwdef mutable struct DrawStatistics
    "Integer programs solved."
    solves::Int = 0
    "Candidates accepted without solving, thanks to a known complete draw."
    shortcuts::Int = 0
    "Complete draws checked against the scheduling constraint (`LazyScheduling`)."
    schedule_checks::Int = 0
    "Joint programs solved because a complete draw needed an extra match day."
    joint_solves::Int = 0
    "Matches `(team, opponent)` whose venue was drawn at random (`BalancedPerPotPair`)."
    venue_draws::Vector{Tuple{Int,Int}} = Tuple{Int,Int}[]
end

function reset!(statistics::DrawStatistics)
    statistics.solves = statistics.shortcuts = 0
    statistics.schedule_checks = statistics.joint_solves = 0
    empty!(statistics.venue_draws)
    return statistics
end

function add!(total::DrawStatistics, statistics::DrawStatistics)
    total.solves += statistics.solves
    total.shortcuts += statistics.shortcuts
    total.schedule_checks += statistics.schedule_checks
    total.joint_solves += statistics.joint_solves
    append!(total.venue_draws, statistics.venue_draws)
    return total
end

"""
    draw(method, competition; seed = 0, solver = HiGHSSolver()) -> DrawOutcome

Perform a single draw.
"""
function draw(method::DrawMethod, competition::Competition; seed::Integer = 0, solver::Solver = HiGHSSolver())
    return draw!(Xoshiro(seed), workspace(method, competition, worker_optimizer(solver)))
end

"""
    simulate(method, competition; ndraws, seed = 0, solver = HiGHSSolver(),
             ntasks = Threads.nthreads(), progress = false) -> Vector{DrawOutcome}

Simulate `ndraws` independent draws of `competition` with the procedure `method`.

Draw number `s` uses its own random generator seeded with `seed + s`: results are
reproducible, do not depend on the number of threads, and a simulation can be
split into disjoint jobs (draws `1:1000` with `seed = 0`, then `seed = 1000`...).

Draws are distributed over `ntasks` tasks, each owning its solver environment
and integer programs. Start Julia with `--threads` to run them in parallel.

Pass a [`DrawStatistics`](@ref) as `statistics` to accumulate the work counters
of all the draws (number of integer programs solved, etc.).
"""
function simulate(
    method::DrawMethod,
    competition::Competition;
    ndraws::Integer,
    seed::Integer = 0,
    solver::Solver = HiGHSSolver(),
    ntasks::Integer = Threads.nthreads(),
    progress::Bool = false,
    statistics::Union{Nothing,DrawStatistics} = nothing,
)
    outcomes = Vector{DrawOutcome}(undef, ndraws)
    statistics_lock = ReentrantLock()
    ntasks = clamp(ntasks, 1, max(ndraws, 1))
    completed = Threads.Atomic{Int}(0)
    start = time()
    @sync for task in 1:ntasks
        Threads.@spawn begin
            ws = workspace(method, competition, worker_optimizer(solver))
            for s in task:ntasks:ndraws
                outcomes[s] = draw!(Xoshiro(seed + s), ws)
                statistics === nothing || lock(() -> add!(statistics, ws.statistics), statistics_lock)
                done = Threads.atomic_add!(completed, 1) + 1
                if progress && (done % max(1, ndraws ÷ 20) == 0 || done == ndraws)
                    @info @sprintf("%d / %d draws (%.0f s)", done, ndraws, time() - start)
                end
            end
        end
    end
    return outcomes
end

"""
    violations(competition, outcome) -> Vector{String}

Check a draw outcome against all the draw rules of `competition` and return a
description of each violated rule (an empty vector for a valid draw). The
scheduling constraint is not checked: see [`is_schedulable`](@ref).
"""
function violations(competition::Competition, outcome::DrawOutcome)
    format = competition.format
    n, k = nteams(format), format.opponents_per_pot
    problems = String[]
    state = DrawState(competition)
    for (home, away) in outcome.matches
        compatible(competition, home, away) ||
            push!(problems, "teams $home and $away may not meet")
        state.met[home, away] && push!(problems, "teams $home and $away meet twice")
        record!(state, home, away)
    end
    length(outcome.matches) == nmatches(format) ||
        push!(problems, "$(length(outcome.matches)) matches instead of $(nmatches(format))")
    for team in 1:n
        for pot in 1:format.npots
            nopponents(state, team, pot) == k ||
                push!(problems, "team $team has $(nopponents(state, team, pot)) opponents in pot $pot")
        end
        if outcome.oriented
            for group in eachindex(competition.pot_groups)
                quota = home_quota(competition, group)
                home_matches(state, team, group) == quota ||
                    push!(problems, "team $team plays $(home_matches(state, team, group)) " *
                                    "home matches against pot group $group instead of $quota")
            end
        end
    end
    limit = competition.association_rules.max_opponents_per_association
    if limit !== nothing
        for index in findall(>(limit), state.association_count)
            team, association = Tuple(index)
            push!(problems, "team $team has more than $limit opponents from " *
                            competition.associations[association])
        end
    end
    return problems
end
