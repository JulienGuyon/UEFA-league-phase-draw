# How often does a draw that ignores the scheduling constraint need an extra
# match day? (Remark of Section 3.3 of the paper.)
#
# Draws are made without the scheduling constraint; each outcome is then tested
# for a schedule in m = pk match days. A draw graph has no such schedule if and
# only if its chromatic index is m + 1.
#
#   julia --project=RandomDraw --threads=8 RandomDraw/scripts/chromatic_index_experiment.jl
#
# Settings (environment variables): COMPETITION, NB_DRAWS, SEED_OFFSET, SOLVER
# and OUTPUT_DIR as in simulate.jl, and
#
#   BATCH_SIZE   results are appended to the files after every batch of draws   [200]
#
# Output files, in OUTPUT_DIR:
#   chromatic_index_<competition>.txt      one line "<draw> <chromatic index>" per draw
#   extra_matchday_<competition>.txt       matchups of the draws that need m + 1 days

include("common.jl")
using Printf

function main()
    competition_ = competition_from_env()
    solver = solver_from_env()
    ndraws = setting("NB_DRAWS", 10_000)
    offset = setting("SEED_OFFSET", 0)
    batch_size = setting("BATCH_SIZE", 200)
    output_dir = setting("OUTPUT_DIR", ".")
    mkpath(output_dir)
    results_path = joinpath(output_dir, "chromatic_index_$(competition_.key).txt")
    matchups_path = joinpath(output_dir, "extra_matchday_$(competition_.key).txt")

    method = DrawMatchupsFirst(scheduling = IgnoreScheduling)
    m = nmatchdays(competition_)
    name(i) = competition_.teams[i].name
    nextra = 0
    start = time()
    for first in 1:batch_size:ndraws
        batch = min(batch_size, ndraws - first + 1)
        seed = offset + first - 1
        outcomes = simulate(method, competition_; ndraws = batch, seed, solver)
        extra = needs_extra_matchday(outcomes, competition_; solver)
        open(results_path, "a") do io
            for s in 1:batch
                println(io, seed + s, " ", extra[s] ? m + 1 : m)
            end
        end
        open(matchups_path, "a") do io
            for s in findall(extra)
                println(io, "draw ", seed + s, ": ", [(name(home), name(away)) for (home, away) in outcomes[s].matches])
            end
        end
        nextra += count(extra)
        @info @sprintf("%d / %d draws, %d need an extra match day (%.0f s)", first + batch - 1, ndraws, nextra, time() - start)
    end
    @printf("%s: %d of %d draws need %d match days (%.4f %%)\n",
        competition_.key, nextra, ndraws, m + 1, 100 * nextra / ndraws)
end

main()
