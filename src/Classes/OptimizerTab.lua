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
	{ label = "Poison DPS", stat = "PoisonDPS" },
	{ label = "Total EHP", stat = "TotalEHP" },
}

local attributes = {
	{ label = "Strength", value = "Strength" },
	{ label = "Dexterity", value = "Dexterity" },
	{ label = "Intelligence", value = "Intelligence" },
}

local defaults = {
	metric = "CombinedDPS",
	budget = 120,
	maxRefunds = 5,
	minRefunds = 1,
	travelAttribute = "Dexterity",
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

	controls.sectionSettings = new("SectionControl"):SectionControl({ "TOPLEFT", self, "TOPLEFT" }, { 12, 28, 600, 236 }, "^7Optimizer Settings")

	controls.metricLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 18, 0, 16 }, "^7Metric")
	controls.metric = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 16, 220, 20 }, metrics, reset, "Stat to maximize.")
	controls.metric:SelByValue(defaults.metric, "stat")

	controls.minEhpLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 46, 0, 16 }, "^7Min EHP")
	controls.minEhp = new("EditControl"):EditControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 44, 120, 20 }, "", nil, "%D", 9, reset)
	controls.minEhp:SetPlaceholder("Optional")
	controls.minEhp.tooltipText = "Minimum Total EHP. Leave blank for no minimum."

	controls.budgetLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 74, 0, 16 }, "^7Trial budget")
	controls.budget = new("EditControl"):EditControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 72, 100, 20 }, tostring(defaults.budget), nil, "%D", 4, reset)
	controls.budget.tooltipText = "Maximum number of candidate allocations to evaluate (1-500, default 120)."
	controls.budgetHint = new("LabelControl"):LabelControl({ "LEFT", controls.budget, "RIGHT" }, { 8, 0, 0, 16 }, "^8(1-500, default 120)")

	controls.minRefundsLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 102, 0, 16 }, "^7Min refunds")
	controls.minRefunds = new("EditControl"):EditControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 100, 70, 20 }, tostring(defaults.minRefunds), nil, "%D", 2, reset)
	controls.minRefunds.tooltipText = "Minimum passives to refund (1 to max refunds)."
	controls.maxRefundsLabel = new("LabelControl"):LabelControl({ "LEFT", controls.minRefunds, "RIGHT" }, { 28, 0, 0, 16 }, "^7Max refunds")
	controls.maxRefunds = new("EditControl"):EditControl({ "LEFT", controls.maxRefundsLabel, "RIGHT" }, { 8, 0, 70, 20 }, tostring(defaults.maxRefunds), nil, "%D", 2, reset)
	controls.maxRefunds.tooltipText = "Maximum passives to refund (1-12, default 5)."

	controls.travelAttributeLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 130, 0, 16 }, "^7Travel attribute")
	controls.travelAttribute = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 160, 128, 180, 20 }, attributes, reset, "Attribute used for travel attribute passives on new paths.")
	controls.travelAttribute:SelByValue(defaults.travelAttribute, "value")

	controls.notes = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 12, 160, 0, 16 }, table.concat({
		"^7Try 3-6 refunds to replace a branch. Travel nodes count toward the total.",
		"^7Weapon-set passives stay fixed. Only shared points move.",
		"^7Changing a setting cancels the run or clears the preview.",
	}, "\n"))

	controls.sectionStatus = new("SectionControl"):SectionControl({ "TOPLEFT", self, "TOPLEFT" }, { 12, 288, 600, 212 }, "^7Optimization")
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

function OptimizerTabClass:GetSettings()
	local controls = self.controls
	local metric = controls.metric:GetSelValueByKey("stat")
	local budget = clampInteger(controls.budget.buf, defaults.budget, 1, 500)
	local minEhp = tonumber(controls.minEhp.buf)
	local maxRefunds = clampInteger(controls.maxRefunds.buf, defaults.maxRefunds, 1, 12)
	local travelAttribute = controls.travelAttribute:GetSelValueByKey("value")
	local minRefunds = clampInteger(controls.minRefunds.buf, defaults.minRefunds, 1, maxRefunds)
	return metric, budget, minEhp, maxRefunds, travelAttribute, minRefunds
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
