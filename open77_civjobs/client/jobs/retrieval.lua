-- Client Track 3: Goods Retrieval GPS & staging circle helper.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Jobs = CivJobsClient.Jobs or {}

local RetClient = {}
CivJobsClient.Jobs.Retrieval = RetClient

local lastRunId = nil

function RetClient.onStateSync(state)
    local ret = type(state) == "table" and state.phase1 and state.phase1.retrieval
    local run = ret and ret.activeRun
    if run and run.runId ~= lastRunId then
        lastRunId = run.runId
        local target = run.loaded and run.depotPos or run.dockPos
        if target and CivJobsClient.MapBlips then
            CivJobsClient.MapBlips.focusLocation(target)
        end
    elseif not run then
        lastRunId = nil
    end
end
