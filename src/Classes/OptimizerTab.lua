-- Path of Building
--
-- Class: Optimizer Tab
-- Settings and status for the native passive tree optimizer.
--
local m_min = math.min
local m_max = math.max
local m_floor = math.floor

local metrics = {
	{ label = "Combined DPS", stat = "CombinedDPS" },
	{ label = "Average Damage", stat = "AverageDamage" },
	{ label = "Poison DPS", stat = "PoisonDPS" },
	{ label = "Minion Combined DPS", stat = "Minion.CombinedDPS" },
	{ label = "Total EHP", stat = "TotalEHP" },
}

local attributes = {
	{ label = "Strength", value = "Strength" },
	{ label = "Dexterity", value = "Dexterity" },
	{ label = "Intelligence", value = "Intelligence" },
}

local scopes = {
	{ label = "Local (bounded)", value = "local" },
	{ label = "Whole tree", value = "whole" },
}

local strategies = {
	{ label = "Scan", value = "scan" },
	{ label = "Kernel UCB", value = "kernel" },
	{ label = "Random forest", value = "forest" },
	{ label = "Evolution", value = "evolution" },
	{ label = "Guided Evolution", value = "guided" },
	{ label = "Bayesian EI", value = "bayes" },
	{ label = "Cross-entropy", value = "cem" },
}

local defaults = {
	metric = "CombinedDPS",
	budget = 120,
	maxRefunds = 5,
	minRefunds = 1,
	travelAttribute = "Dexterity",
	scope = "local",
	strategy = "scan",
	seed = 7,
}

local function clampInteger(value, default, lower, upper)
	local number = tonumber(value)
	if not number then
		return default
	end
	return m_max(lower, m_min(upper, m_floor(number)))
end

local function metricLabel(stat)
	for _, metric in ipairs(metrics) do
		if metric.stat == stat then
			return metric.label
		end
	end
	return stat or "Objective"
end

local function formatNumber(value, decimals)
	if type(value) ~= "number" then
		return "?"
	end
	local scale = 10 ^ decimals
	local rounded = value >= 0 and m_floor(value * scale + 0.5) / scale or -m_floor(-value * scale + 0.5) / scale
	local sign = rounded < 0 and "-" or ""
	local fixed = string.format("%." .. decimals .. "f", math.abs(rounded))
	local integer, fraction = fixed:match("^(%d+)(%.%d*)")
	if not integer then
		return sign .. fixed
	end
	integer = integer:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return sign .. integer .. fraction
end

local function formatChange(before, after, decimals)
	if type(after) ~= "number" then
		return "-"
	end
	if type(before) ~= "number" or before == 0 then
		return formatNumber(after, decimals)
	end
	return string.format("%s (%+.2f%%)", formatNumber(after, decimals), (after / before - 1) * 100)
end

local function formatResists(stats)
	if not stats then
		return "-"
	end
	local values = { }
	for _, key in ipairs({ "FireResist", "ColdResist", "LightningResist", "ChaosResist" }) do
		values[#values + 1] = type(stats[key]) == "number" and formatNumber(stats[key], 0) or "-"
	end
	return table.concat(values, "/")
end

---@class OptimizerTab: ControlHost, Control
local OptimizerTabClass = newClass("OptimizerTab", "ControlHost", "Control")

function OptimizerTabClass:OptimizerTab(build)
	self:ControlHost()
	self:Control()
	self.build = build
	local controls = self.controls

	local function reset()
		self.build.treeTab:CancelOptimization("")
	end

	local function isLocalScope()
		return controls.scope:GetSelValueByKey("value") == "local"
	end

	controls.sectionSettings = new("SectionControl"):SectionControl({ "TOPLEFT", self, "TOPLEFT" }, { 12, 28, 600, 280 }, "^7Optimizer Settings")

	controls.metricLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 16, 0, 16 }, "^7Metric")
	controls.metric = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 14, 220, 20 }, metrics, reset, "Stat to maximize.")
	controls.metric:SelByValue(defaults.metric, "stat")

	controls.minEhpLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 40, 0, 16 }, "^7Min EHP")
	controls.minEhp = new("EditControl"):EditControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 38, 120, 20 }, "", nil, "%D", 9, reset)
	controls.minEhp:SetPlaceholder("Optional")
	controls.minEhp.tooltipText = "Minimum Total EHP. Leave blank for no minimum."

	controls.budgetLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 64, 0, 16 }, "^7Trial budget")
	controls.budget = new("EditControl"):EditControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 62, 100, 20 }, tostring(defaults.budget), nil, "%D", 5, reset)
	controls.budget.tooltipText = "Total candidate trials. Raise the budget after an evolutionary run to continue from the last result.\nKeep this build, seed and all other settings unchanged. Changing the seed starts fresh."
	controls.budgetHint = new("LabelControl"):LabelControl({ "LEFT", controls.budget, "RIGHT" }, { 8, 0, 0, 16 }, function()
		return "^8(1-"..self:BudgetLimit()..", default 120)"
	end)

	controls.minRefundsLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 88, 0, 16 }, function()
		return isLocalScope() and "^7Min refunds" or "^8Min refunds"
	end)
	controls.minRefunds = new("EditControl"):EditControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 86, 70, 20 }, tostring(defaults.minRefunds), nil, "%D", 2, reset)
	controls.minRefunds.tooltipText = "Minimum passives to refund (1 to max refunds). Ignored on whole-tree scope."
	controls.minRefunds.enabled = isLocalScope
	controls.maxRefundsLabel = new("LabelControl"):LabelControl({ "LEFT", controls.minRefunds, "RIGHT" }, { 28, 0, 0, 16 }, function()
		return isLocalScope() and "^7Max refunds" or "^8Max refunds"
	end)
	controls.maxRefunds = new("EditControl"):EditControl({ "LEFT", controls.maxRefundsLabel, "RIGHT" }, { 8, 0, 70, 20 }, tostring(defaults.maxRefunds), nil, "%D", 2, reset)
	controls.maxRefunds.tooltipText = "Maximum passives to refund (1-12, default 5). Ignored on whole-tree scope."
	controls.maxRefunds.enabled = isLocalScope

	controls.travelAttributeLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 112, 0, 16 }, "^7Travel attribute")
	controls.travelAttribute = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 110, 180, 20 }, attributes, reset, "Attribute used for travel attribute passives on new paths.")
	controls.travelAttribute:SelByValue(defaults.travelAttribute, "value")

	controls.scopeLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 136, 0, 16 }, "^7Scope")
	controls.scope = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 134, 190, 20 }, scopes, reset, "Local changes 1-12 shared passives within the refund range. Whole tree can replace any number of shared passives, ignoring min/max refunds, while fixed nodes and weapon-set passives stay protected.")
	controls.scope:SelByValue(defaults.scope, "value")
	controls.scopeHint = new("LabelControl"):LabelControl({ "LEFT", controls.scope, "RIGHT" }, { 24, 0, 0, 16 }, function()
		return isLocalScope() and "^8Refund range 1-12" or "^8Refund limits overridden"
	end)

	controls.strategyLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 160, 0, 16 }, "^7Strategy")
	controls.strategy = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 158, 190, 20 }, strategies, reset, "Scan tests a fixed order locally or samples the whole tree.\nEvolution combines and mutates promising trees.\nGuided Evolution uses Bayesian EI to shortlist offspring for PoB.\nBayesian EI weighs expected gains against feasibility.\nCross-entropy favors nodes common to the best trials.\nKernel UCB and Random forest rank candidates with uncertainty.")
	controls.strategy:SelByValue(defaults.strategy, "value")
	controls.seedLabel = new("LabelControl"):LabelControl({ "LEFT", controls.strategy, "RIGHT" }, { 24, 0, 0, 16 }, "^7Seed")
	controls.seed = new("EditControl"):EditControl({ "LEFT", controls.seedLabel, "RIGHT" }, { 8, 0, 120, 20 }, tostring(defaults.seed), nil, "%D", 9, reset)
	controls.seed.tooltipText = "Random seed (0-999999999, default 7) for whole-tree sampling and learned strategies."

	controls.notes = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 192, 0, 16 }, function()
		local lines
		if isLocalScope() then
			lines = {
				"^7Local changes 1-12 shared passives; travel nodes count toward the total.",
				"^7Weapon-set passives stay fixed. Only shared points move.",
				"^7Learned rankings are per run; results are not a guaranteed optimum.",
				"^7Changing a setting cancels the run or clears the preview.",
			}
		else
			lines = {
				"^7Whole tree replaces any number of shared passives; refund limits ignored.",
				"^7Fixed nodes and weapon-set passives stay protected.",
				"^7Learned rankings are per run; results are not a guaranteed optimum.",
				"^7Changing a setting cancels the run or clears the preview.",
			}
		end
		return table.concat(lines, "\n")
	end)

	controls.sectionStatus = new("SectionControl"):SectionControl({ "TOPLEFT", self, "TOPLEFT" }, { 12, 316, 600, function()
		return m_max(360, (self.height or 0) - 316 - 8)
	end }, "^7Optimization")
	controls.run = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 12, 100, 20 }, function()
		local treeTab = self.build.treeTab
		if not treeTab.optimization then
			return "Run"
		end
		return treeTab.optimization.job and "Cancel" or "Dismiss"
	end, function()
		self.build.treeTab.controls.optimize:Click()
	end)
	controls.run.enabled = function()
		local treeTab = self.build.treeTab
		return treeTab.controls.optimize:IsEnabled()
	end
	controls.run.tooltipText = function()
		local treeTab = self.build.treeTab
		if treeTab.optimization then
			if treeTab.optimization.job then
				return "Cancel the running search."
			end
			return "Dismiss the preview without changing your tree."
		end
		if treeTab.optimizeError then
			return tostring(treeTab.optimizeError)
		end
		return "Search for a better passive tree."
	end

	controls.viewTree = new("ButtonControl"):ButtonControl({ "LEFT", controls.run, "RIGHT" }, { 8, 0, 100, 20 }, "View Tree", function()
		self.build.viewMode = "TREE"
	end)
	controls.viewTree.tooltipText = function()
		local treeTab = self.build.treeTab
		if treeTab.optimization and treeTab.optimization.nodes then
			return "Open the Tree tab to inspect the selected candidate.\n\n" .. treeTab.optimization.nodes
		end
		return "Open the Tree tab to inspect the tree and optimization preview."
	end

	controls.status = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 40, 0, 16 }, function()
		local treeTab = self.build.treeTab
		local status = treeTab.controls.optimizeStatus.label
		if treeTab.optimizeError then
			return status == "" and treeTab.optimizeError or status:gsub("hover Optimize", "hover Run")
		end
		return status
	end)

	local treeTab = self.build.treeTab
	controls.resultsLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 62, 0, 16 }, function()
		local run = treeTab.optimization
		if run and run.trialSummary and run.trialSummary ~= "" then
			return "^7Ranked candidates (click to preview)    ^8" .. run.trialSummary
		end
		return "^7Ranked candidates (click to preview)"
	end)
	controls.results = new("ListControl"):ListControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 82, 576, 102 }, 16, "VERTICAL", false, { })
	controls.results.colLabels = true
	controls.results.showRowSeparators = true
	controls.results.defaultText = "Run the optimizer to see ranked candidates."
	controls.results.colList = {
		{ width = 24, label = "#" },
		{ width = 174, label = function()
			local run = treeTab.optimization
			return run and metricLabel(run.metric) or "Objective"
		end },
		{ width = 174, label = "Total EHP" },
		{ width = 108, label = "Resists F/C/L/Ch" },
		{ width = 76, label = "Passives" },
	}
	controls.results.GetRowValue = function(list, column, index, value)
		local run = treeTab.optimization
		local stats = value.stats or { }
		local baseline = run and run.baseline or { }
		if column == 1 then
			return tostring(index)
		elseif column == 2 then
			local metric = run and run.metric
			return formatChange(baseline[metric], stats[metric] or value.value, 1)
		elseif column == 3 then
			return formatChange(baseline.TotalEHP, stats.TotalEHP, 1)
		elseif column == 4 then
			return formatResists(stats)
		elseif column == 5 then
			local remove = value.remove and #value.remove or 0
			local add = value.add and #value.add or 0
			return string.format("-%d / +%d", remove, add)
		end
		return ""
	end
	controls.results.OnSelect = function(list, index, value)
		self.build.treeTab:SelectOptimizationCandidate(index)
	end
	controls.details = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 194, 0, 16 }, function()
		return self.build.treeTab:GetOptimizationDetails() or ""
	end)
	return self
end

function OptimizerTabClass:BudgetLimit()
	local strategy = self.controls.strategy:GetSelValueByKey("value")
	return (strategy == "evolution" or strategy == "guided") and 10000 or 500
end

function OptimizerTabClass:GetSettings()
	local controls = self.controls
	local metric = controls.metric:GetSelValueByKey("stat")
	local budget = clampInteger(controls.budget.buf, defaults.budget, 1, self:BudgetLimit())
	local minEhp = tonumber(controls.minEhp.buf)
	local maxRefunds = clampInteger(controls.maxRefunds.buf, defaults.maxRefunds, 1, 12)
	local travelAttribute = controls.travelAttribute:GetSelValueByKey("value")
	local minRefunds = clampInteger(controls.minRefunds.buf, defaults.minRefunds, 1, maxRefunds)
	local scope = controls.scope:GetSelValueByKey("value")
	local strategy = controls.strategy:GetSelValueByKey("value")
	local seed = clampInteger(controls.seed.buf, defaults.seed, 0, 999999999)
	return metric, budget, minEhp, maxRefunds, travelAttribute, minRefunds, scope, strategy, seed
end

function OptimizerTabClass:Draw(viewPort, inputEvents)
	self.x = viewPort.x
	self.y = viewPort.y
	self.width = viewPort.width
	self.height = viewPort.height

	local treeTab = self.build.treeTab
	treeTab:PollOptimization()
	local run = treeTab.optimization
	local results = self.controls.results
	local rows = treeTab:GetOptimizationCandidates()
	if results.list ~= rows then
		results.list = rows
		results.selValue = nil
		results.selIndex = nil
		results.controls.scrollBarV.offset = 0
	end
	if run and run.candidateIndex and rows[run.candidateIndex] then
		results.selIndex = run.candidateIndex
		results.selValue = rows[run.candidateIndex]
	else
		results.selIndex = nil
		results.selValue = nil
	end
	self:ProcessControlsInput(inputEvents, viewPort)
	main:DrawBackground(viewPort)
	self:DrawControls(viewPort)
end
