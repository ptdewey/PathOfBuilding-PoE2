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

local function formatChange(before, after, width)
	if type(after) ~= "number" then
		return "-"
	end
	local value = formatNumSep(string.format("%.1f", after))
	if not before or before == 0 then
		return value
	end
	local color = after > before and "^x70FF70" or after < before and "^xFF7070" or "^8"
	local change = string.format("%+.2f%%", (after / before - 1) * 100)
	local full = value .. "  " .. color .. change
	if width and DrawStringWidth(16, "VAR", full) > width - 8 then
		return color .. change
	end
	return full
end

local function wrap(text, width, height)
	local lines, line = { }, ""
	for word in text:gmatch("%S+") do
		local nextLine = line == "" and word or line .. " " .. word
		if line ~= "" and DrawStringWidth(height, "VAR", nextLine) > width then
			table.insert(lines, line)
			line = word
		else
			line = nextLine
		end
	end
	table.insert(lines, line)
	return lines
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

	controls.sectionSettings = new("SectionControl"):SectionControl({ "TOPLEFT", self, "TOPLEFT" }, { 10, 18 }, "^7Optimizer Settings")
	local settings = { "TOPLEFT", controls.sectionSettings, "TOPLEFT" }
	local function dropdown(key, label, choices, field, tooltip)
		controls[key.."Label"] = new("LabelControl"):LabelControl(settings, { 0, 0, 0, 16 }, "^7" .. label)
		controls[key] = new("DropDownControl"):DropDownControl(settings, { 0, 0, 164, 20 }, choices, reset, tooltip)
		controls[key]:SelByValue(defaults[key], field)
	end
	local function number(key, label, digits, tooltip)
		controls[key.."Label"] = new("LabelControl"):LabelControl(settings, { 0, 0, 0, 16 }, label)
		controls[key] = new("EditControl"):EditControl(settings, { 0, 0, 118, 20 }, tostring(defaults[key] or ""), nil, "%D", digits, reset)
		controls[key].tooltipText = tooltip
	end
	dropdown("metric", "Metric", metrics, "stat", "Stat to maximize.")
	dropdown("scope", "Scope", scopes, "value", "Local changes 1-12 shared passives, including travel nodes.\nWhole tree ignores the refund range. Fixed nodes and weapon-set passives stay protected.")
	dropdown("travelAttribute", "Travel stat", attributes, "value", "Attribute used for travel passives on new paths.")
	dropdown("strategy", "Strategy", strategies, "value", "Scan tests a fixed order locally or samples the whole tree.\nEvolution combines and mutates promising trees.\nGuided Evolution uses Bayesian EI to shortlist offspring for PoB.\nBayesian EI weighs expected gains against feasibility.\nCross-entropy favors nodes common to the best trials.\nKernel UCB and Random forest rank candidates with uncertainty.")
	number("minEhp", "^7Min EHP", 9, "Minimum Total EHP. Leave blank for no minimum.")
	controls.minEhp:SetPlaceholder("Optional")
	number("budget", "^7Trial budget", 5, function()
		return "Trials: 1-"..self:BudgetLimit().." (default 120). Raise the budget after an evolutionary run to continue from the last result.\nKeep this build, seed and all other settings unchanged. Changing the seed starts fresh."
	end)
	number("seed", "^7Seed", 9, "Random seed (0-999999999, default 7) for whole-tree sampling and learned strategies.")
	number("minRefunds", function() return isLocalScope() and "^7Min refunds" or "^8Min refunds" end, 2, "Minimum passives to refund (1 to max refunds). Ignored on whole-tree scope.")
	number("maxRefunds", function() return isLocalScope() and "^7Max refunds" or "^8Max refunds" end, 2, "Maximum passives to refund (1-12, default 5). Ignored on whole-tree scope.")
	controls.minRefunds.enabled = isLocalScope
	controls.maxRefunds.enabled = isLocalScope
	controls.budgetHint = new("LabelControl"):LabelControl({ "LEFT", controls.budget, "RIGHT" }, { 8, 0, 0, 14 }, function()
		return "^8(1-"..self:BudgetLimit()..")"
	end)
	controls.notes = new("LabelControl"):LabelControl({ "BOTTOMLEFT", controls.sectionSettings, "BOTTOMLEFT" }, { 10, -8, 0, 14 }, function()
		return isLocalScope() and "^8Travel nodes count toward refunds. Weapon-set passives stay fixed." or "^8Whole tree ignores refund limits. Weapon-set passives stay fixed."
	end)

	local treeTab = self.build.treeTab
	controls.sectionStatus = new("SectionControl"):SectionControl({ "TOPLEFT", controls.sectionSettings, "BOTTOMLEFT" }, { 0, 18 }, "^7Suggestions")
	controls.run = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 12, 100, 20 }, function()
		return treeTab.optimization and treeTab.controls.optimize:GetProperty("label") or "Run"
	end, function()
		treeTab.controls.optimize:Click()
	end)
	controls.run.enabled = treeTab.controls.optimize.enabled
	controls.run.tooltipText = function()
		if treeTab.optimization then
			return treeTab.optimization.job and "Cancel the running search." or "Dismiss the preview without changing your tree."
		end
		return treeTab.optimizeError or "Search for a better passive tree.\nChanging a setting cancels the search or clears the preview."
	end

	controls.viewTree = new("ButtonControl"):ButtonControl({ "LEFT", controls.run, "RIGHT" }, { 8, 0, 100, 20 }, "View Tree", function()
		self.build.viewMode = "TREE"
	end)
	controls.viewTree.tooltipText = "Inspect the selected suggestion on the Tree tab. Green adds a passive; red refunds one."
	controls.compare = new("ButtonControl"):ButtonControl({ "LEFT", controls.viewTree, "RIGHT" }, { 8, 0, 124, 20 }, "Add & Compare", function()
		treeTab.controls.optimizeImport:Click()
		if treeTab.optimizerComparison then
			self.build.viewMode = "TREE"
		end
	end)
	controls.compare.shown = treeTab.controls.optimizeImport.shown
	controls.compare.tooltipText = treeTab.controls.optimizeImport.tooltipText
	controls.copy = new("ButtonControl"):ButtonControl({ "LEFT", controls.compare, "RIGHT" }, { 8, 0, 84, 20 }, "Copy", function()
		Copy(controls.details:GetProperty("label"))
	end)
	controls.copy.shown = controls.compare.shown
	controls.copy.tooltipText = "Copy the selected suggestion's stats and passive changes (Ctrl+C)."

	local panel = { "TOPLEFT", controls.sectionStatus, "TOPLEFT" }
	controls.resultsLabel = new("LabelControl"):LabelControl(panel, { 12, 40, 0, 16 }, "")
	controls.results = new("ListControl"):ListControl(panel, { 12, 62 }, 20, "VERTICAL", false, { })
	local results = controls.results
	results.shown = false
	results.colLabels = true
	results.showRowSeparators = true
	results.colList = {
		{ label = "#" },
		{ label = function() return metricLabel(treeTab.optimization.metric) end },
		{ label = function() return treeTab.optimization.metric == "TotalEHP" and "Phys max hit" or "Total EHP" end },
		{ label = "Resists F/C/L/Ch" },
		{ label = "Passives" },
	}
	results.GetRowValue = function(list, column, index, value)
		local run = treeTab.optimization
		local stats, baseline = value.stats, run.baseline
		if column == 1 then
			return " " .. index
		elseif column == 2 then
			return " " .. formatChange(baseline[run.metric] or run.before, stats[run.metric] or value.value, list.colList[column].width)
		elseif column == 3 then
			local key = run.metric == "TotalEHP" and "PhysicalMaximumHitTaken" or "TotalEHP"
			return " " .. formatChange(baseline[key], stats[key], list.colList[column].width)
		elseif column == 4 then
			return string.format(" %s/%s/%s/%s", stats.FireResist or "-", stats.ColdResist or "-", stats.LightningResist or "-", stats.ChaosResist or "-")
		else
			return string.format(" ^xFF7070-%d   ^x70FF70+%d", value.refundCount or #value.remove, value.addCount or #value.add)
		end
	end
	results.OnSelect = function(list, index)
		treeTab:SelectOptimizationCandidate(index)
	end
	results.OnSelCopy = controls.copy.onClick

	controls.passiveTab = new("ButtonControl"):ButtonControl(panel, { 12, 0, 152, 20 }, "Passive changes", function() self.showStats = false end)
	controls.statTab = new("ButtonControl"):ButtonControl({ "LEFT", controls.passiveTab, "RIGHT" }, { 6, 0, 112, 20 }, "Compare stats", function() self.showStats = true end)
	controls.passiveTab.locked = function() return not self.showStats end
	controls.statTab.locked = function() return self.showStats end
	controls.passives = new("TextListControl"):TextListControl(panel, { 12, 0 }, { { x = 8, align = "LEFT" } })
	controls.details = new("TextListControl"):TextListControl(panel, { 12, 0 })
	controls.passiveTab.shown, controls.passives.shown, controls.details.shown = false, false, false
	controls.details.label = function() return treeTab:GetOptimizationDetails() end
	for index, title in ipairs({ "Stat", "Current", "Suggested", "Change" }) do
		local point = index == 1 and "BOTTOMLEFT" or "BOTTOMRIGHT"
		controls["heading"..index] = new("LabelControl"):LabelControl({ point, controls.details, "TOPLEFT" }, { 0, -3, 0, 16 }, "^xE6C283" .. title)
	end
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

local wideSettings = {
	{ "metric", "scope", "strategy" },
	{ "travelAttribute", "minRefunds", "maxRefunds" },
	{ "minEhp", "budget", "seed" },
}
local compactSettings = {
	{ "metric", "scope", "travelAttribute", "strategy" },
	{ "minEhp", "minRefunds", "maxRefunds", "budget", "seed" },
}

function OptimizerTabClass:LayoutSettings()
	local controls = self.controls
	local wide = self.width >= 820
	local columns = wide and wideSettings or compactSettings
	local width = m_min(self.width, 1120) - 20
	controls.sectionSettings.x = m_floor((self.width - width) / 2)
	local spacing = m_floor((width - 20) / #columns)
	controls.sectionSettings.width = width
	controls.sectionSettings.height = wide and 118 or 172
	controls.budgetHint.shown = spacing >= 294
	for column, keys in ipairs(columns) do
		local x = 10 + (column - 1) * (spacing + (wide and 0 or 24))
		for row, key in ipairs(keys) do
			local y = 16 + (row - 1) * 26
			local label = controls[key.."Label"]
			label.x, label.y = x, y + 2
			controls[key].x, controls[key].y = x + (wide and 96 or column == 1 and 72 or 82), y
		end
	end
	controls.sectionStatus.width = width
	self.panelHeight = self.height - controls.sectionSettings.height - 46
end

local function passiveRows(candidate, width)
	local rows = { }
	local function group(action, count, names)
		table.insert(rows, { action .. "  (" .. count .. ")", height = 20 })
		for _, name in ipairs(names) do
			for index, line in ipairs(wrap(name, width - 62, 17)) do
				table.insert(rows, { "^7" .. line, height = 17, x = index == 1 and 20 or 30 })
			end
		end
	end
	group("^xFF7070Refund", candidate.refundCount, candidate.refunds)
	table.insert(rows, { height = 6 })
	group("^x70FF70Allocate", candidate.addCount, candidate.additions)
	return rows
end

local function fitStatRows(rows, columns)
	for _, row in ipairs(rows) do
		if row[2] then
			local function fits(height)
				local label = DrawStringWidth(height, "VAR", row[1])
				return label + DrawStringWidth(height, "VAR", row[2]) <= columns[2].x - columns[1].x - 8
					and DrawStringWidth(height, "VAR", row[3]) <= columns[3].x - columns[2].x - 8
					and DrawStringWidth(height, "VAR", row[4]) <= columns[4].x - columns[3].x - 8
			end
			row.height = fits(16) and 16 or fits(14) and 14 or 12
		end
	end
end

function OptimizerTabClass:LayoutSuggestions(resized)
	local controls = self.controls
	local treeTab = self.build.treeTab
	local run = treeTab.optimization
	local rows = run and run.candidates
	local candidate = rows and rows[run.candidateIndex]
	local results, passives, details = controls.results, controls.passives, controls.details
	local width = controls.sectionStatus.width - 24
	local split = width >= 760
	local status = treeTab.controls.optimizeStatus.label
	if candidate then
		results.selIndex, results.selValue = run.candidateIndex, candidate
	end
	if not resized and self.candidate == candidate and self.lastStatus == status and self.lastShowStats == self.showStats then
		return
	end
	self.lastStatus, self.lastShowStats = status, self.showStats
	if candidate then
		status = "^xE6C283Preview #" .. run.candidateIndex .. ": ^7" .. run.trialSummary
	elseif treeTab.optimizeError then
		status = status:gsub("hover Optimize", "hover Run")
	elseif status == "" then
		status = "Run the optimizer to see ranked suggestions."
	end
	local lines = wrap(status, width, 16)
	controls.resultsLabel.label = table.concat(lines, "\n")
	controls.sectionStatus.height = candidate and self.panelHeight or 52 + 16 * #lines
	results.shown = candidate ~= nil
	controls.passiveTab.shown = candidate ~= nil and not split
	passives.shown = candidate ~= nil and (split or not self.showStats)
	details.shown = candidate ~= nil and (split or self.showStats)
	if not candidate then
		results.list, results.selIndex, results.selValue = { }, nil, nil
		passives.list, details.list = { }, { }
		self.candidate = nil
		return
	end
	if results.list ~= rows then
		results.list = rows
		results.controls.scrollBarV.offset = 0
	end
	results.y = 46 + #lines * 16
	results.width = width
	local space = controls.sectionStatus.height - results.y
	local visibleRows = m_min(#rows, m_max(1, m_floor((space - 156) / results.rowHeight)))
	results.height = 22 + visibleRows * results.rowHeight
	local columns = results.colList
	columns[1].width, columns[4].width, columns[5].width = 28, 126, 82
	local available = results:GetRowRegion().width - columns[1].width - columns[4].width - columns[5].width
	columns[2].width = m_floor(available * 0.55)
	columns[3].width = available - columns[2].width

	controls.passiveTab.y = results.y + results.height + 10
	local y = controls.passiveTab.y + (split and 0 or 26)
	passives.y, details.y = y, y + 20
	passives.height = controls.sectionStatus.height - y - 12
	details.height = passives.height - 20
	local passiveWidth = split and m_floor(width * 0.37) or width
	details.x = split and 12 + passiveWidth + 12 or 12
	details.width = width - (details.x - 12)
	local right = details.width - 28
	details.columns = {
		{ x = 8, align = "LEFT" },
		{ x = m_floor(right * 0.56), align = "RIGHT_X" },
		{ x = m_floor(right * 0.81), align = "RIGHT_X" },
		{ x = right, align = "RIGHT_X" },
	}
	for index, column in ipairs(details.columns) do
		controls["heading"..index].x = column.x + 2
	end
	if self.candidate ~= candidate or passives.width ~= passiveWidth then
		passives.width = passiveWidth
		passives.list = passiveRows(candidate, passiveWidth)
		passives.controls.scrollBar.offset = 0
	end
	if self.candidate ~= candidate or resized then
		fitStatRows(candidate.rows, details.columns)
	end
	if self.candidate ~= candidate then
		self.candidate = candidate
		details.list = candidate.rows
		details.controls.scrollBar.offset = 0
	end
end

function OptimizerTabClass:Draw(viewPort, inputEvents)
	local resized = self.width ~= viewPort.width or self.height ~= viewPort.height
	self.x, self.y = viewPort.x, viewPort.y
	self.width, self.height = viewPort.width, viewPort.height
	self.build.treeTab:PollOptimization()
	if resized then
		self:LayoutSettings()
	end
	self:LayoutSuggestions(resized)
	for _, event in ipairs(inputEvents) do
		if (event.key == "WHEELUP" or event.key == "WHEELDOWN") and not (self.selControl and self.selControl.dropped) then
			local target = self:GetMouseOverControl()
			if target == self.controls.results or target == self.controls.passives or target == self.controls.details then
				self:SelectControl(target)
			end
		end
	end
	self:ProcessControlsInput(inputEvents, viewPort)
	self:LayoutSuggestions()
	main:DrawBackground(viewPort)
	self:DrawControls(viewPort)
end
