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

	controls.sectionStatus = new("SectionControl"):SectionControl({ "TOPLEFT", self, "TOPLEFT" }, { 12, 332, 600, 208 }, "^7Optimization")
	controls.run = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 16, 100, 20 }, function()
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
	controls.viewTree.tooltipText = "Open the Tree tab to inspect the tree and optimization preview."

	controls.status = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 44, 500, 16 }, function()
		local treeTab = self.build.treeTab
		local status = treeTab.controls.optimizeStatus.label
		if treeTab.optimizeError then
			return status == "" and treeTab.optimizeError or status:gsub("hover Optimize", "hover Run")
		end
		return status
	end)
	controls.details = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 68, 0, 16 }, "")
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
	self.controls.details.label = treeTab:GetOptimizationDetails()

	self:ProcessControlsInput(inputEvents, viewPort)
	main:DrawBackground(viewPort)
	self:DrawControls(viewPort)
end
