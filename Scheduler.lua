setfenv(1, _G.SlackHacks)

Scheduler = {}
Scheduler.__index = Scheduler

local Job = {}
Job.__index = Job

---@class SchedulerOptions
---@field key any|nil Optional identity for coalescing queued and running work.
---@field initialDelay number|nil Initial delay in seconds; defaults to zero.
---@field retryStep number|nil Seconds added after each retry; defaults to 0.1.
---@field maxDelay number|nil Maximum retry delay in seconds; defaults to 3.
---@field timeout number|nil Maximum duration in seconds after the job starts.
---@field afterCombat boolean|nil Pause execution and timeout during combat.
---@field onTimeout function|nil Called when the retry budget expires; otherwise an error is raised.

--- Creates an independent FIFO queue and delayed-job scheduler.
---@return table queue Deferred work queue.
function Scheduler:New()
  return setmetatable({ keyed = {}, delayed = {}, combatJobs = {} }, self)
end

--- Registers combat transitions only while at least one active job needs them.
---@param job table Active job.
---@param active boolean Whether the job needs combat events.
function Scheduler:SetCombatJob(job, active)
  if active and not self.frame then
    self.frame = CreateFrame("Frame")
    --- Pauses or resumes all active combat-sensitive jobs.
    ---@param _ table Event frame.
    ---@param event string Combat transition.
    self.frame:SetScript("OnEvent", function(_, event)
      for current in pairs(self.combatJobs) do
        if event == "PLAYER_REGEN_DISABLED" then
          current:PauseForCombat()
        elseif event == "PLAYER_REGEN_ENABLED" then
          current:ResumeAfterCombat()
        end
      end
    end)
  end
  self.combatJobs[job] = active or nil
  if not self.frame then return end
  if next(self.combatJobs) then
    self.frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    self.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  else
    self.frame:UnregisterAllEvents()
  end
end

--- Removes a finished job and starts the next FIFO entry when appropriate.
---@param job table Finished job.
function Scheduler:Finish(job)
  local key = job.options.key
  if key ~= nil and self.keyed[key] == job then self.keyed[key] = nil end
  if job.queued then
    local previous, following = job.previous, job.following
    if previous then previous.following = following else self.head = following end
    if following then following.previous = previous else self.tail = previous end
    job.previous, job.following = nil, nil
    if not previous and following and not self.cancelling then following:Start() end
  else
    self.delayed[job] = nil
  end
end

--- Creates a job from a function or an ordered, nonempty sequence of functions.
---@param actions function|table One action or an ordered array of actions.
---@param options SchedulerOptions|nil Scheduling and deduplication options.
---@param queued boolean Whether this job belongs to the FIFO.
---@return table job Existing or newly created job.
---@return boolean created Whether a new job was created.
function Scheduler:CreateJob(actions, options, queued)
  if options == nil then options = {} end
  if type(options) ~= "table" then error("Deferred work options must be a table") end
  local key = options.key
  if type(key) == "number" and key ~= key then error("Deferred work keys cannot be NaN") end
  if key ~= nil and self.keyed[key] then return self.keyed[key], false end
  if type(actions) == "function" then actions = { actions } end
  if type(actions) ~= "table" then error("Deferred work requires at least one action") end
  local steps, count = {}, 0
  for index, action in pairs(actions) do
    if type(index) ~= "number" or index < 1 or index ~= math.floor(index) or type(action) ~= "function" then
      error("Deferred work actions must be a contiguous array of functions")
    end
    steps[index] = action
    count = count + 1
  end
  if count == 0 then error("Deferred work requires at least one action") end
  for index = 1, count do
    if not steps[index] then error("Deferred work actions must be a contiguous array of functions") end
  end
  for _, name in ipairs({ "initialDelay", "retryStep", "maxDelay", "timeout" }) do
    local value = options[name]
    if value ~= nil and (type(value) ~= "number" or value ~= value or value >= math.huge
      or (name == "initialDelay" and value < 0) or (name ~= "initialDelay" and value <= 0)) then
      error("Invalid deferred work option: " .. name)
    end
  end
  if options.afterCombat ~= nil and type(options.afterCombat) ~= "boolean" then
    error("Invalid deferred work option: afterCombat")
  end
  if options.onTimeout ~= nil and type(options.onTimeout) ~= "function" then
    error("Invalid deferred work option: onTimeout")
  end
  local settings = {}
  for name, value in pairs(options) do settings[name] = value end
  local job = setmetatable({ owner = self, actions = steps, options = settings, index = 1, queued = queued }, Job)
  if key ~= nil then self.keyed[key] = job end
  return job, true
end

--- Adds an action sequence to the FIFO. Retries and combat waits hold the head of the queue.
--- A matching non-nil key ignores duplicates; callers must merge any new data before enqueueing.
--- Omit the key or use distinct keys when payloads must be processed independently.
--- Actions return nil/"done" to advance, "continue" to yield, "progress" to reset backoff, or "retry".
---@param actions function|table Action or ordered array of actions.
---@param options SchedulerOptions|nil Scheduling and deduplication options.
---@return table job Job handle; cancel it with job:Cancel().
---@return boolean created Whether a new job was queued.
function Scheduler:Enqueue(actions, options)
  local job, created = self:CreateJob(actions, options, true)
  if not created then return job, false end
  job.previous = self.tail
  if self.tail then self.tail.following = job else self.head = job end
  self.tail = job
  if self.head == job and not self.cancelling then job:Start() end
  return job, true
end

--- Schedules lightweight work independently of the FIFO, with optional keyed coalescing.
---@param actions function|table Action or ordered array of actions.
---@param options SchedulerOptions|nil Scheduling and deduplication options.
---@return table job Job handle; cancel it with job:Cancel().
---@return boolean created Whether a new job was scheduled.
function Scheduler:After(actions, options)
  local job, created = self:CreateJob(actions, options, false)
  if not created then return job, false end
  self.delayed[job] = true
  job:Start()
  return job, true
end

--- Cancels all queued and independently delayed jobs without starting the next entry.
function Scheduler:CancelAll()
  self.cancelling = true
  while self.head do self.head:Cancel() end
  for job in pairs(self.delayed) do job:Cancel() end
  self.cancelling = false
end

--- Cancels the pending native timer and invalidates stale callbacks.
function Job:CancelTimer()
  self.timerToken = (self.timerToken or 0) + 1
  if self.timer then
    self.timer:Cancel()
    self.timer = nil
  end
end

--- Cancels a queued, running, or delayed job and releases its scheduler references.
function Job:Cancel()
  if self.finished then return end
  self.finished, self.active = true, false
  self.generation = (self.generation or 0) + 1
  self:CancelTimer()
  self.pausedAt = nil
  if self.options.afterCombat then self.owner:SetCombatJob(self, false) end
  self.owner:Finish(self)
  self.actions, self.options, self.owner = nil, nil, nil
end

--- Schedules one callback without retaining an expired timer.
---@param delay number Delay in seconds.
function Job:Schedule(delay)
  self:CancelTimer()
  if self.options.timeout then
    delay = math.min(delay, math.max(0, self.startedAt + self.options.timeout - GetTime()))
  end
  local generation, token = self.generation, self.timerToken
  --- Ignores callbacks from cancelled or superseded timers.
  self.timer = C_Timer.NewTimer(delay, function()
    if self.generation ~= generation or self.timerToken ~= token then return end
    self.timer = nil
    self:Run()
  end)
end

--- Pauses an active job while combat prevents its actions.
function Job:PauseForCombat()
  if not self.active or self.pausedAt then return end
  self.pausedAt = GetTime()
  self:CancelTimer()
end

--- Resumes a paused job without counting combat against its retry budget.
function Job:ResumeAfterCombat()
  if not self.active or not self.pausedAt or InCombatLockdown() then return end
  self.startedAt = self.startedAt + GetTime() - self.pausedAt
  self.pausedAt = nil
  self:Schedule(self.options.initialDelay or 0)
end

--- Starts an independent job or the current FIFO head.
function Job:Start()
  if self.active or self.finished then return end
  if self.queued and self.owner.head ~= self then error("Only the FIFO head can start") end
  self.active = true
  self.startedAt = GetTime()
  self.delay = self.options.initialDelay or 0
  if self.options.afterCombat then
    self.owner:SetCombatJob(self, true)
    if InCombatLockdown() then self:PauseForCombat(); return end
  end
  self:Schedule(self.delay)
end

--- Runs one action step and schedules its next step or retry.
function Job:Run()
  if not self.active then return end
  if self.options.afterCombat and InCombatLockdown() then self:PauseForCombat(); return end
  local timeout = self.options.timeout
  if timeout and GetTime() >= self.startedAt + timeout then
    local onTimeout = self.options.onTimeout
    self:Cancel()
    if onTimeout then onTimeout() else error("Deferred work timed out") end
    return
  end
  local generation = self.generation
  local ok, result = pcall(self.actions[self.index])
  if not ok then
    if self.generation == generation then self:Cancel() end
    error(result)
  end
  if not self.active or self.generation ~= generation then return end
  if result == nil or result == "done" then
    self.index = self.index + 1
    if self.index > #self.actions then
      self:Cancel()
    else
      self.delay = self.options.initialDelay or 0
      self:Schedule(0)
    end
  elseif result == "continue" or result == "progress" then
    if result == "progress" then self.delay = self.options.initialDelay or 0 end
    self:Schedule(0)
  elseif result == "retry" then
    self.delay = math.min(self.delay + (self.options.retryStep or 0.1), self.options.maxDelay or 3)
    self:Schedule(self.delay)
  else
    self:Cancel()
    error("Deferred work action must return nil, 'done', 'continue', 'progress', or 'retry'")
  end
end
