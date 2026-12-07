"""
    LeaguePhaseDraw

Draw procedures for incomplete round-robin tournaments with seeding pots, such as
the league phase of the UEFA club competitions.

A tournament format is described by three integers `(p, q, k)`: `p` seeding pots of
`q` teams each, every team facing `k` opponents from each pot. Two draw procedures
are implemented:

- [`DrawMatchupsFirst`](@ref): matchups are drawn team by team, an integer program
  guaranteeing at every step that the draw can still be completed;
- [`BuildScheduleFirst`](@ref): a schedule template with placeholders is fixed
  beforehand and the draw assigns teams to placeholders.

# Example
```julia
using LeaguePhaseDraw
ucl = competition("ucl_2024_25")
outcomes = simulate(DrawMatchupsFirst(), ucl; ndraws = 100)
matchup_frequencies(outcomes, ucl)
```
"""
module LeaguePhaseDraw

using JuMP
using Printf: @sprintf
using Random
import Combinatorics: combinations
import Gurobi
import HiGHS
import TOML

export Format, nteams, nmatchdays, nmatches, pot_of, pot_members
export HomeAwayRule, BalancedPerPot, BalancedPerPotPair, pot_groups
export Team, AssociationRules, Competition
export competition, load_competition, available_competitions, synthetic_competition
export Solver, HiGHSSolver, GurobiSolver, CustomSolver
export find_schedule, is_schedulable, needs_extra_matchday
export DrawMethod, DrawOutcome, DeadEndError
export DrawMatchupsFirst, SchedulingMode, IgnoreScheduling, JointScheduling, LazyScheduling
export DrawTemplate, draw_grid_template, load_template, check_template
export paper_ucl_template, ucl_counterexample_graph
export BuildScheduleFirst
export simulate, draw, violations, DrawStatistics
export matchup_frequencies, opponent_rating_sums
export write_matches, read_matches, write_rating_sums, output_prefix

include("formats.jl")
include("competitions.jl")
include("solvers.jl")
include("scheduling.jl")
include("draw_state.jl")
include("matchup_model.jl")
include("simulation.jl")
include("draw_matchups_first.jl")
include("templates.jl")
include("build_schedule_first.jl")
include("results.jl")

end # module
