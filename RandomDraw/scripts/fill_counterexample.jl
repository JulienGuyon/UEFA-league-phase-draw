# Fill the counter-example graph of Figure 3 of the paper with the teams of a
# competition: an assignment of the teams to the vertices that satisfies all the
# pot and association constraints, although the graph cannot be scheduled in
# m = pk match days.
#
#   julia --project=RandomDraw RandomDraw/scripts/fill_counterexample.jl
#
# Settings (environment variables): COMPETITION and SOLVER as in simulate.jl,
# SEED for another assignment.

include("common.jl")

function main()
    competition_ = competition_from_env()
    graph = ucl_counterexample_graph()
    outcome = draw(BuildScheduleFirst(graph), competition_;
        seed = setting("SEED", 0), solver = solver_from_env())
    @assert isempty(violations(competition_, outcome))
    for (vertex, team) in enumerate(outcome.assignment)
        println("vertex ", vertex, ": ", competition_.teams[team].name)
    end
end

main()
