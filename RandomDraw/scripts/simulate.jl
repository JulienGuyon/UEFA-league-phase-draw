# Simulate draws of a competition and write the results.
#
#   julia --project=RandomDraw --threads=8 RandomDraw/scripts/simulate.jl
#
# Settings are environment variables:
#
#   COMPETITION   bundled key (see data/competitions) or path of a TOML file   [ucl_2024_25]
#   METHOD        dmf (draw matchups first) or bsf (build schedule first)      [dmf]
#   RANDOMIZED    1 for the randomized variant of the method                   [0]
#   SCHEDULING    dmf only: lazy, joint or ignore (see SchedulingMode)         [lazy]
#   TEMPLATE      bsf only: grid, paper (UCL template of the paper) or a path  [grid]
#   NB_DRAWS      number of draws                                              [1000]
#   SEED_OFFSET   draws are numbered SEED_OFFSET + 1, SEED_OFFSET + 2, ...     [0]
#   SOLVER        HiGHS or Gurobi                                              [HiGHS]
#   OUTPUT_DIR    folder of the result files                                   [.]
#
# Draw number s is seeded with s, so jobs with disjoint ranges of draws (same
# NB_DRAWS, SEED_OFFSET = 0, NB_DRAWS, 2 * NB_DRAWS, ...) can run in parallel
# and their files be concatenated. Files are named after the method and the
# competition, e.g. dmf_rd_ucl_2024_25_matches.txt, with the suffix
# _from<first draw> when SEED_OFFSET is not zero.

include("common.jl")
using Printf

function method_from_env(competition_)
    randomized = setting("RANDOMIZED", false)
    name = lowercase(setting("METHOD", "dmf"))
    if name == "dmf"
        modes = Dict("lazy" => LazyScheduling, "joint" => JointScheduling, "ignore" => IgnoreScheduling)
        scheduling = modes[lowercase(setting("SCHEDULING", "lazy"))]
        return DrawMatchupsFirst(; randomized, scheduling)
    elseif name == "bsf"
        choice = setting("TEMPLATE", "grid")
        template = if choice == "grid"
            draw_grid_template(competition_.format; home_away_rule = competition_.home_away_rule)
        elseif choice == "paper"
            paper_ucl_template()
        else
            load_template(choice)
        end
        return BuildScheduleFirst(template; randomized)
    end
    error("unknown METHOD \"$name\": expected dmf or bsf")
end

function main()
    competition_ = competition_from_env()
    method = method_from_env(competition_)
    ndraws = setting("NB_DRAWS", 1000)
    offset = setting("SEED_OFFSET", 0)
    output_dir = setting("OUTPUT_DIR", ".")
    mkpath(output_dir)

    @info "Simulating" competition = competition_ method ndraws first_draw = offset + 1 threads = Threads.nthreads()
    statistics = DrawStatistics()
    elapsed = @elapsed outcomes = simulate(method, competition_;
        ndraws, seed = offset, solver = solver_from_env(), progress = true, statistics)

    suffix = offset == 0 ? "" : "_from$(offset + 1)"
    prefix = joinpath(output_dir, output_prefix(method, competition_))
    files = [write_matches("$(prefix)_matches$suffix.txt", outcomes, competition_)]
    for rating in sort!(collect(keys(competition_.ratings)))
        push!(files, write_rating_sums("$(prefix)_$(rating)$suffix.txt", outcomes, competition_, rating))
    end

    @printf("%d draws in %.0f s: %.2f s per draw and per thread\n",
        ndraws, elapsed, elapsed * Threads.nthreads() / ndraws)
    @printf("Integer programs solved per draw: %.1f (%d joint programs in total)\n",
        statistics.solves / ndraws, statistics.joint_solves)
    foreach(file -> println("Written: ", file), files)
end

main()
