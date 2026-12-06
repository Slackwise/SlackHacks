-- Run from the addon root with Lua 5.1: lua tests\scheduler.lua
SlackHacks = setmetatable({}, { __index = _G })
local now, combat = 0, false
local timers, frames = {}, {}

--- Reports simulated time.
---@return number time
function GetTime() return now end
--- Reports simulated combat.
---@return boolean combat
function InCombatLockdown() return combat end
--- Creates a combat-event frame.
---@return table frame
function CreateFrame()
  local frame = { events = {} }
  --- Stores the event handler.
  ---@param _ string Script name.
  ---@param callback function Handler.
  function frame:SetScript(_, callback) self.callback = callback end
  --- Registers an event.
  ---@param event string Event name.
  function frame:RegisterEvent(event) self.events[event] = true end
  --- Unregisters all events.
  function frame:UnregisterAllEvents() self.events = {} end
  frames[#frames + 1] = frame
  return frame
end
C_Timer = {
  --- Records a cancellable timer.
  ---@param delay number Delay.
  ---@param callback function Handler.
  ---@return table timer
  NewTimer = function(delay, callback)
    local timer = { delay = delay, due = now + delay, callback = callback }
    --- Marks this timer cancelled.
    function timer:Cancel() self.cancelled = true end
    timers[#timers + 1] = timer
    return timer
  end,
}

--- Dispatches a combat transition.
---@param event string Event name.
local function fire(event)
  for _, frame in ipairs(frames) do
    if frame.events[event] then frame.callback(frame, event) end
  end
end

--- Executes the earliest non-cancelled timer.
local function tick()
  local index, due
  for i, timer in ipairs(timers) do
    if not timer.cancelled and (not due or timer.due < due) then index, due = i, timer.due end
  end
  local timer = table.remove(timers, assert(index, "Expected a timer"))
  now = math.max(now, timer.due)
  timer.callback()
end

assert(loadfile("Scheduler.lua"))()
local queue = SlackHacks.Scheduler:New()
local order = {}

-- Each sequence runs to completion in FIFO order, including retry and yield steps.
local retries = 0
local first = queue:Enqueue({
  function() order[#order + 1] = "first:one" end,
  function()
    retries = retries + 1
    order[#order + 1] = "first:two:" .. retries
    return retries == 1 and "retry" or "done"
  end,
  function() order[#order + 1] = "first:three" end,
})
local second = queue:Enqueue({
  function() order[#order + 1] = "second:one"; return "done" end,
  function() order[#order + 1] = "second:two" end,
})
assert(first.active and not second.active and not second.timer)
local earlyStart, earlyError = pcall(function() second:Start() end)
assert(not earlyStart and earlyError:find("FIFO head", 1, true))
for _ = 1, 6 do tick() end
assert(table.concat(order, ",") == "first:one,first:two:1,first:two:2,first:three,second:one,second:two")
assert(first.finished and second.finished and not queue.head and not queue.tail)
assert(not first.actions and not first.options and not first.owner, "Finished handles must release captured work")

-- A key coalesces only matching work; unkeyed or differently keyed payloads all run.
order = {}
local original, created = queue:Enqueue(function() order[#order + 1] = "scan" end, { key = "scan" })
assert(created)
local duplicate
duplicate, created = queue:Enqueue(function() error("duplicate ran") end, { key = "scan" })
assert(not created and duplicate == original)
local a = queue:Enqueue(function() order[#order + 1] = "payload:a" end, { key = "payload:a" })
local b = queue:Enqueue(function() order[#order + 1] = "payload:b" end, { key = "payload:b" })
local unkeyed1 = queue:Enqueue(function() order[#order + 1] = "unkeyed:1" end)
local unkeyed2 = queue:Enqueue(function() order[#order + 1] = "unkeyed:2" end)
local queuedDuplicate
queuedDuplicate, created = queue:Enqueue(function() error("queued duplicate ran") end, { key = "payload:a" })
assert(not created and queuedDuplicate == a)
for _ = 1, 5 do tick() end
assert(table.concat(order, ",") == "scan,payload:a,payload:b,unkeyed:1,unkeyed:2")
assert(a.finished and b.finished and unkeyed1.finished and unkeyed2.finished and not next(queue.keyed))
local again
again, created = queue:Enqueue(function() end, { key = "scan" })
assert(created and again ~= original)
tick()

-- Lightweight delayed work does not wait behind a combat-blocked FIFO head.
order, combat = {}, true
local waiting = queue:Enqueue(function() order[#order + 1] = "queued" end, { afterCombat = true })
local behind = queue:Enqueue(function() order[#order + 1] = "behind" end)
local delayed = queue:After(function() order[#order + 1] = "delayed" end, { initialDelay = 0.2, key = "delay" })
duplicate, created = queue:After(function() error("duplicate delayed work ran") end, { key = "delay" })
assert(not created and duplicate == delayed and not waiting.timer and not behind.active)
duplicate, created = queue:Enqueue(function() error("cross-mode duplicate ran") end, { key = "delay" })
assert(not created and duplicate == delayed, "Keys must coalesce across queued and delayed jobs")
tick()
assert(table.concat(order, ",") == "delayed" and delayed.finished)
combat = false
fire("PLAYER_REGEN_ENABLED")
tick()
tick()
assert(table.concat(order, ",") == "delayed,queued,behind")

-- A queue reuses one combat frame for concurrent queued and delayed jobs.
combat = false
local existingFrame, frameCount = queue.frame, #frames
local combatHead = queue:Enqueue(function() order[#order + 1] = "combat-head" end, { afterCombat = true })
local combatDelay = queue:After(function() order[#order + 1] = "combat-delay" end, { afterCombat = true })
assert(queue.frame == existingFrame and #frames == frameCount)
combat = true
fire("PLAYER_REGEN_DISABLED")
assert(not combatHead.timer and not combatDelay.timer)
combat = false
fire("PLAYER_REGEN_ENABLED")
tick()
assert(next(queue.frame.events), "Combat events must stay registered while another job needs them")
tick()
assert(combatHead.finished and combatDelay.finished and not next(queue.frame.events))

-- Backoff is bounded by the retry deadline; the next job proceeds after timeout.
now, retries = 0, 0
local expired = 0
local retryJob = queue:Enqueue(function()
  retries = retries + 1
  return "retry"
end, {
  initialDelay = 0.1, retryStep = 0.1, maxDelay = 0.3, timeout = 1, afterCombat = true,
  onTimeout = function() expired = expired + 1 end,
})
local afterTimeout = queue:Enqueue(function() order[#order + 1] = "after-timeout" end)
tick(); assert(math.abs(retryJob.timer.delay - 0.2) < 0.00001)
tick(); assert(math.abs(retryJob.timer.delay - 0.3) < 0.00001)
tick(); assert(math.abs(retryJob.timer.delay - 0.3) < 0.00001)
tick(); assert(math.abs(retryJob.timer.delay - 0.1) < 0.00001)
tick()
assert(expired == 1 and retryJob.finished and afterTimeout.active and retries == 4)
tick()
assert(afterTimeout.finished)

-- Combat pauses the active budget and invalidates a timer interrupted before resumption.
now, combat = 0, true
retryJob = queue:Enqueue(function() retries = retries + 1; return "retry" end,
  { initialDelay = 0.1, timeout = 1, afterCombat = true })
assert(retryJob.pausedAt == 0 and not retryJob.timer)
now, combat = 600, false
fire("PLAYER_REGEN_ENABLED")
tick()
local interrupted = retryJob.timer.callback
combat = true
fire("PLAYER_REGEN_DISABLED")
now, combat = now + 600, false
fire("PLAYER_REGEN_ENABLED")
local resumed = retryJob.timer
interrupted()
assert(retryJob.timer == resumed and retryJob.active)
tick()
assert(retryJob.active and expired == 1)
retryJob:Cancel()
assert(not retryJob.timer and not next(queue.frame.events))

-- Cancelling queued entries, the head, or all work must not invoke stale callbacks.
order = {}
local head = queue:Enqueue(function() order[#order + 1] = "cancelled" end, { key = "head" })
local stale = head.timer.callback
local middle = queue:Enqueue(function() error("cancelled middle ran") end, { key = "middle" })
local last = queue:Enqueue(function() order[#order + 1] = "last" end)
middle:Cancel()
assert(not queue.keyed.middle and not last.active)
head:Cancel()
stale()
assert(last.active and #order == 0)
tick()
assert(order[1] == "last" and not queue.head)
head = queue:Enqueue(function() error("cancelled head ran") end)
queue:Enqueue(function() error("cancelled tail ran") end)
delayed = queue:After(function() error("cancelled delay ran") end)
local staleHead, staleDelayed = head.timer.callback, delayed.timer.callback
queue:CancelAll()
staleHead(); staleDelayed()
assert(not queue.head and not next(queue.delayed) and not next(queue.keyed))

-- Reentrant cancellation and enqueue must not let the old callback cancel new work.
local replacement
head = queue:Enqueue(function()
  queue:CancelAll()
  replacement = queue:Enqueue(function() order[#order + 1] = "replacement" end, { key = "same" })
  return "done"
end, { key = "same" })
tick()
assert(head.finished and replacement.active)
tick()
assert(order[#order] == "replacement" and replacement.finished)

-- Errors are visible, release the job, and do not strand the rest of the queue.
head = queue:Enqueue(function() error("expected failure") end, { afterCombat = true, key = "fail" })
last = queue:Enqueue(function() order[#order + 1] = "after-error" end)
local ok, message = pcall(tick)
assert(not ok and message:find("expected failure", 1, true))
assert(head.finished and not head.timer and not queue.keyed.fail and not next(queue.frame.events) and last.active)
tick()
assert(order[#order] == "after-error")
local defaultRetry = queue:Enqueue(function() return "retry" end)
tick()
assert(defaultRetry.timer.delay == 0.1)
defaultRetry:Cancel()
local timeoutWithoutHandler = queue:Enqueue(function() return "retry" end, { timeout = 0.1 })
tick()
ok, message = pcall(tick)
assert(not ok and message:find("Deferred work timed out", 1, true) and timeoutWithoutHandler.finished,
  "An unhandled timeout must be visible and release the job")

-- Invalid work is rejected without leaving an unstartable queue entry.
for _, invalid in ipairs({
  function() queue:Enqueue({}) end,
  function() queue:Enqueue({ [1] = function() end, [3] = function() end }) end,
  function() queue:Enqueue(function() end, false) end,
  function() queue:Enqueue(function() end, { retryStep = 0 }) end,
  function() queue:Enqueue(function() end, { timeout = -1 }) end,
}) do
  assert(not pcall(invalid) and not queue.head and not next(queue.keyed))
end
print("Scheduler tests passed")
