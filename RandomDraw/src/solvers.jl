# Solvers. All integer programs are written with JuMP, so any MILP solver can be
# used: the choice of the solver is left to the user.

"""
    Solver

Specification of the MILP solver used to check that a draw can be completed.
Available solvers: [`HiGHSSolver`](@ref) (open source, the default),
[`GurobiSolver`](@ref) (commercial, needs a licence) and [`CustomSolver`](@ref)
(any other JuMP-compatible solver).
"""
abstract type Solver end

"The open-source HiGHS solver."
struct HiGHSSolver <: Solver end

"""
    GurobiSolver(; parameters...)

The Gurobi solver. `parameters` are Gurobi parameters added to the defaults
(silent, one thread per solve: draws are parallelised, not individual solves).
"""
struct GurobiSolver <: Solver
    parameters::Dict{String,Any}
end
GurobiSolver(; parameters...) = GurobiSolver(Dict{String,Any}(string(k) => v for (k, v) in parameters))

"""
    CustomSolver(optimizer_factory)

Any JuMP-compatible solver. `optimizer_factory()` is called once per worker task
and must return an optimizer constructor accepted by `JuMP.Model`.

```julia
import SCIP
solver = CustomSolver(() -> SCIP.Optimizer)
```
"""
struct CustomSolver{F} <: Solver
    optimizer_factory::F
end

"""
    worker_optimizer(solver)

Optimizer constructor for one worker task. Each task gets its own: solver
environments (a Gurobi licence token in particular) must not be shared between
threads, and are costly to create, so one is reused for all the models of a task.
"""
function worker_optimizer(::HiGHSSolver)
    return optimizer_with_attributes(HiGHS.Optimizer, "threads" => 1)
end

function worker_optimizer(solver::GurobiSolver)
    defaults = Dict{String,Any}("OutputFlag" => 0, "LogToConsole" => 0, "Threads" => 1)
    env = Gurobi.Env(merge(defaults, solver.parameters))
    return () -> Gurobi.Optimizer(env)
end

worker_optimizer(solver::CustomSolver) = solver.optimizer_factory()

"A silent JuMP model on `optimizer`."
function new_model(optimizer)
    model = Model(optimizer; add_bridges = false)
    set_silent(model)
    set_string_names_on_creation(model, false)
    return model
end

"""
    solve_feasibility!(model) -> Bool

Solve a feasibility problem (no objective) and return whether it has a solution.
"""
function solve_feasibility!(model::Model)
    optimize!(model)
    status = termination_status(model)
    if status == MOI.OPTIMAL || primal_status(model) == MOI.FEASIBLE_POINT
        return true
    elseif status == MOI.INFEASIBLE || status == MOI.INFEASIBLE_OR_UNBOUNDED
        # Without an objective the problem cannot be unbounded.
        return false
    else
        error("unexpected solver status $status: the feasibility of the draw is unknown")
    end
end
