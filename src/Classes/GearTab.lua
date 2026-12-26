-- Path of Building
--
-- Class: Gear Tab
-- Equipment advisor settings and results for the native optimizer module.
--
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local s_format = string.format
local t_insert = table.insert
local t_concat = table.concat
local json = require("dkjson")
local optimizer = prerequire("poe2opt")

local metrics = {
	{ label = "Combined DPS", stat = "CombinedDPS" },
	{ label = "Average Damage", stat = "AverageDamage" },
	{ label = "Poison DPS", stat = "PoisonDPS" },
	{ label = "Minion Combined DPS", stat = "Minion.CombinedDPS" },
	{ label = "Total EHP", stat = "TotalEHP" },
}

local defaults = {
	metric = "CombinedDPS",
}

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
	local value = formatNumSep(s_format("%.1f", after))
	if not before or before == 0 then
		return value
	end
	local color = after > before and "^x70FF70" or after < before and "^xFF7070" or "^8"
	local change = s_format("%+.2f%%", (after / before - 1) * 100)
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
			t_insert(lines, line)
			line = word
		else
			line = nextLine
		end
	end
	t_insert(lines, line)
	return lines
end

local function statsFor(candidate)
	return candidate.stats or { }
end

local function buildStatRows(candidate, data)
	local baseline, stats = data.baseline or { }, statsFor(candidate)
	local rows = { }
	local section
	local function stat(label, before, after, percent, requirement)
		if type(before) ~= "number" or type(after) ~= "number" then
			return
		end
		if section then
			t_insert(rows, { "^xE6C283" .. section, height = 18 })
			section = nil
		end
		local format = percent and "%.1f" or "%.0f"
		local delta = after - before
		local change = percent and before ~= 0 and s_format("%+.2f%%", delta / before * 100) or s_format(percent and "%+.1f" or "%+.0f", delta)
		local gain = requirement and -delta or delta
		local color = gain > 0 and "^x70FF70" or gain < 0 and "^xFF7070" or "^8"
		t_insert(rows, {
			"^7" .. label,
			"^7" .. formatNumSep(s_format(format, before)),
			"^7" .. formatNumSep(s_format(format, after)),
			color .. (delta == 0 and "0" or change),
			height = 16,
		})
	end
	local metric = data.metric
	stat(metricLabel(metric), baseline.metric, stats.metric, true)
	if metric ~= "TotalEHP" then
		stat("Total EHP", baseline.TotalEHP, stats.TotalEHP, true)
	end
	stat("Physical max hit", baseline.PhysicalMaximumHitTaken, stats.PhysicalMaximumHitTaken, true)
	section = "Resists (%)"
	for _, name in ipairs({ "Fire", "Cold", "Lightning", "Chaos" }) do
		stat(name, baseline[name .. "Resist"], stats[name .. "Resist"])
	end
	section = "Unreserved"
	for _, name in ipairs({ "Spirit", "Life", "Mana" }) do
		stat(name, baseline[name .. "Unreserved"], stats[name .. "Unreserved"])
	end
	local attributes = { "Str", "Dex", "Int" }
	section = "Attributes"
	for _, key in ipairs(attributes) do
		stat(key, baseline[key], stats[key])
	end
	section = "Requirements"
	for _, key in ipairs(attributes) do
		stat(key, baseline["Req" .. key], stats["Req" .. key], false, true)
	end
	section = "Attribute margins"
	for _, key in ipairs(attributes) do
		local req = "Req" .. key
		if baseline[key] and baseline[req] and stats[key] and stats[req] then
			stat(key, baseline[key] - baseline[req], stats[key] - stats[req])
		end
	end
	return rows
end

local function buildItemRows(row, data, width)
	local candidate = row.candidate
	local stats = statsFor(candidate)
	local baseline = data.baseline or { }
	local lines = { }
	local function add(text, height)
		for line in (text .. "\n"):gmatch("(.-)\n") do
			if line == "" then
				t_insert(lines, { height = 8 })
			else
				for _, wrapped in ipairs(wrap(line, width, 16)) do
					t_insert(lines, { wrapped, height = 16 })
				end
			end
		end
	end
	add("Slot: " .. row.slot .. "    Current: " .. row.current.name)
	add("Suggested: " .. candidate.itemName .. " (" .. candidate.kind .. ")")
	add(s_format("Objective: +%.2f%%    Total EHP: %s (%+.2f%%)",
		candidate.gainPct,
		formatNumSep(s_format("%.1f", stats.TotalEHP or 0)),
		baseline.TotalEHP and (stats.TotalEHP / baseline.TotalEHP - 1) * 100 or 0))
	if candidate.midRoll then
		local mid = candidate.midRoll
		add(s_format("Mid-roll estimate: %+.2f%% objective, Total EHP %s (feasible: %s)",
			baseline.metric and mid.metric and (mid.metric / baseline.metric - 1) * 100 or 0,
			formatNumSep(s_format("%.1f", mid.TotalEHP or 0)),
			candidate.midFeasible and "yes" or "no"))
	end
	add("")
	add((candidate.itemText or ""):gsub("\r", ""))
	add("")
	if candidate.kind == "unique" then
		add("Unique template from PoB's local unique data; current socketed runes were not copied.")
	else
		add("Base implicit, quality, sockets/runes and item level preserved from the current item; explicit modifiers use max rolls.")
	end
	return lines
end

---@class GearTab: ControlHost, Control
local GearTabClass = newClass("GearTab", "ControlHost", "Control")

function GearTabClass:GearTab(build)
	self:ControlHost()
	self:Control()
	self.build = build
	local controls = self.controls

	local function reset()
		self:CancelGear("")
	end

	controls.sectionSettings = new("SectionControl"):SectionControl({ "TOPLEFT", self, "TOPLEFT" }, { 10, 18 }, "^7Equipment Advisor")
	controls.metricLabel = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 10, 18, 0, 16 }, "^7Metric")
	controls.metric = new("DropDownControl"):DropDownControl({ "TOPLEFT", controls.sectionSettings, "TOPLEFT" }, { 84, 16, 240, 20 }, metrics, reset, "Damage or defense metric to maximize.")
	self.defaultMetric = defaults.metric
	controls.metric:SelByValue(defaults.metric, "stat")
	controls.notes = new("LabelControl"):LabelControl({ "BOTTOMLEFT", controls.sectionSettings, "BOTTOMLEFT" }, { 10, -8, 0, 14 },
		"^8Strict: >=99% EHP, resistance floors, safe resources and requirements. Crafted rares keep runes; unique runes not copied.")

	controls.sectionStatus = new("SectionControl"):SectionControl({ "TOPLEFT", controls.sectionSettings, "BOTTOMLEFT" }, { 0, 18 }, "^7Suggestions")
	controls.run = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 12, 100, 20 }, function()
		return self.run and self.run.job and "Cancel" or "Run"
	end, function()
		if self.run and self.run.job then
			self:CancelGear("")
		else
			self:StartGear()
		end
	end)
	controls.run.tooltipText = function()
		if self.run and self.run.job then
			return "Cancel the running equipment search."
		end
		return "Search equipped slots for strict single-slot upgrades."
	end
	controls.copyItem = new("ButtonControl"):ButtonControl({ "LEFT", controls.run, "RIGHT" }, { 8, 0, 100, 20 }, "Copy item", function()
		local row = self:SelectedRow()
		if row then
			Copy(row.candidate.raw or row.candidate.itemText or "")
		end
	end)
	controls.copyItem.tooltipText = "Copy the selected candidate's item text (Ctrl+C)."
	controls.copyItem.shown = false
	controls.status = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 40, 0, 16 }, "")
	controls.results = new("ListControl"):ListControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 62 }, 20, "VERTICAL", false, { })
	local results = controls.results
	results.shown = false
	results.colLabels = true
	results.showRowSeparators = true
	results.colList = {
		{ label = "Slot" },
		{ label = "Item" },
		{ label = "Type" },
		{ label = function() return metricLabel(self.run and self.run.metric or self.defaultMetric) end },
		{ label = "Total EHP" },
		{ label = "Resists F/C/L/Ch" },
	}
	results.GetRowValue = function(list, column, index, value)
		local data = self.run and self.run.data
		local baseline = data and data.baseline or { }
		local candidate = value.candidate
		local stats = candidate.stats or { }
		local columns = list.colList
		if column == 1 then
			return " " .. value.slot
		elseif column == 2 then
			return " " .. candidate.itemName
		elseif column == 3 then
			return " " .. candidate.kind
		elseif column == 4 then
			return " " .. formatChange(baseline.metric, stats.metric, columns[column].width)
		elseif column == 5 then
			return " " .. formatChange(baseline.TotalEHP, stats.TotalEHP, columns[column].width)
		else
			return s_format(" %s/%s/%s/%s", stats.FireResist or "-", stats.ColdResist or "-",
				stats.LightningResist or "-", stats.ChaosResist or "-")
		end
	end
	results.OnSelect = function(list, index)
		self.selectedIndex = index
		self.detailsFor = nil
	end
	results.OnSelCopy = function()
		local row = self:SelectedRow()
		if row then
			Copy(row.candidate.raw or row.candidate.itemText or "")
		end
	end

	controls.statTab = new("ButtonControl"):ButtonControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 0, 122, 20 }, "Compare stats", function()
		self.showItem = false
	end)
	controls.itemTab = new("ButtonControl"):ButtonControl({ "LEFT", controls.statTab, "RIGHT" }, { 6, 0, 112, 20 }, "Item details", function()
		self.showItem = true
	end)
	controls.statTab.locked = function() return not self.showItem end
	controls.itemTab.locked = function() return self.showItem end
	controls.statTab.shown = false
	controls.itemTab.shown = false
	controls.stats = new("TextListControl"):TextListControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 0 }, { { x = 8, align = "LEFT" } })
	controls.items = new("TextListControl"):TextListControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 12, 0 }, { { x = 8, align = "LEFT" } })
	controls.stats.shown = false
	controls.items.shown = false
	for index, title in ipairs({ "Stat", "Current", "Suggested", "Change" }) do
		controls["heading" .. index] = new("LabelControl"):LabelControl({ "TOPLEFT", controls.sectionStatus, "TOPLEFT" }, { 0, 0, 0, 16 }, "^xE6C283" .. title)
		controls["heading" .. index].shown = false
	end
	return self
end

function GearTabClass:InitDefaultMetric()
	if self.metricInitialized then
		return
	end
	self.metricInitialized = true
	local main = self.build.calcsTab and self.build.calcsTab.mainOutput
	if not main or (main.CombinedDPS or 0) ~= 0 then
		return
	end
	local minion = type(main.Minion) == "table" and main.Minion.CombinedDPS or 0
	local initialMetric
	if minion > 0 then
		initialMetric = "Minion.CombinedDPS"
	elseif (main.AverageDamage or 0) > 0 then
		initialMetric = "AverageDamage"
	elseif (main.PoisonDPS or 0) > 0 then
		initialMetric = "PoisonDPS"
	end
	if initialMetric then
		self.defaultMetric = initialMetric
		self.controls.metric:SelByValue(initialMetric, "stat")
	end
end

function GearTabClass:GetSettings()
	return self.controls.metric:GetSelValueByKey("stat")
end

function GearTabClass:SelectedRow()
	local run = self.run
	return run and run.rows and self.selectedIndex and run.rows[self.selectedIndex] or nil
end

function GearTabClass:Snapshot()
	local xml = self.build:SaveDB("gear")
	if not xml then
		return nil
	end
	return xml:gsub("<TreeView [^>]*/>", ""):gsub(' viewMode="[^"]*"', "")
end

function GearTabClass:CancelGear(message)
	if self.run and self.run.job then
		self.run.job:cancel()
		self.cancellingJob = self.run.job
	end
	self.run = nil
	self.selectedIndex = nil
	self.detailsFor = nil
	self.gearError = message
end

function GearTabClass:StartGear()
	if not optimizer or not optimizer.gear then
		self.gearError = "Equipment advisor requires the native optimizer module."
		return
	end
	local xml = self:Snapshot()
	if not xml then
		self.gearError = "Could not snapshot the current build."
		return
	end
	local metric = self:GetSettings()
	local ok, job = pcall(optimizer.gear, xml, metric)
	if not ok then
		self.run = nil
		self.gearError = tostring(job)
		return
	end
	self.run = { job = job, revision = self.build.outputRevision, metric = metric, done = 0, total = 0 }
	self.selectedIndex = nil
	self.detailsFor = nil
	self.gearError = nil
end

function GearTabClass:AcceptResult(result)
	local ok, data = pcall(function() return json.decode(result) end)
	if not ok or type(data) ~= "table" then
		self.run = nil
		self.gearError = "Could not decode equipment advisor output."
		return
	end
	local rows, noUpgrade = { }, { }
	for _, slot in ipairs(data.slots or { }) do
		local current = slot.current
		if slot.candidates and #slot.candidates > 0 then
			for _, candidate in ipairs(slot.candidates) do
				t_insert(rows, { slot = current.slot, current = current, candidate = candidate, slotData = slot })
			end
		elseif current then
			t_insert(noUpgrade, current.slot)
		end
	end
	self.run.data = data
	self.run.rows = rows
	self.run.noUpgrade = noUpgrade
	self.run.seconds = data.seconds
	self.run.metric = data.metric or self.run.metric
	self.selectedIndex = #rows > 0 and 1 or nil
	self.detailsFor = nil
	self.gearError = nil
end

function GearTabClass:PollGear()
	if self.cancellingJob and self.cancellingJob:poll().state ~= "running" then
		self.cancellingJob = nil
	end
	local run = self.run
	if not run then
		return
	end
	if run.revision ~= self.build.outputRevision then
		self:CancelGear("Build changed. Run again.")
		return
	end
	if not run.job then
		return
	end
	local status = run.job:poll()
	run.done, run.total = status.done or 0, status.total or 0
	if status.state == "running" then
		return
	end
	run.job = nil
	if status.state == "cancelled" then
		self.run = nil
		self.gearError = ""
	elseif status.state == "error" then
		self.run = nil
		self.gearError = tostring(status.error or "Equipment search failed.")
	else
		self:AcceptResult(status.result)
	end
end

function GearTabClass:LayoutSettings()
	local width = m_min(self.width, 1120) - 20
	local x = m_floor((self.width - width) / 2)
	local settings = self.controls.sectionSettings
	settings.x, settings.width, settings.height = x, width, 78
	local controls = self.controls
	controls.sectionStatus.width = width
	self.panelHeight = self.height - 78 - 46
end

function GearTabClass:LayoutContent(resized)
	local controls = self.controls
	local run = self.run
	local selected = self:SelectedRow()
	local width = controls.sectionStatus.width - 24
	local status
	if run and run.job then
		status = s_format("Searching equipped gear... %d / %d slots", run.done or 0, run.total or 0)
	elseif self.gearError and self.gearError ~= "" then
		status = self.gearError
	elseif run and run.data then
		local slotCount = 0
		for _ in ipairs(run.data.slots or { }) do
			slotCount = slotCount + 1
		end
		status = s_format("%d strict upgrade%s across %d slot%s in %.1fs",
			#(run.rows or { }), #(run.rows or { }) == 1 and "" or "s", slotCount, slotCount == 1 and "" or "s", run.seconds or 0)
		if run.noUpgrade and #run.noUpgrade > 0 then
			status = status .. "    No strict upgrade: " .. t_concat(run.noUpgrade, ", ")
		end
	else
		status = "Choose a metric and click Run to scan equipped gear."
	end
	local statusLines = wrap(status, width, 16)
	controls.status.label = t_concat(statusLines, "\n")
	controls.status.y = 40
	controls.copyItem.shown = selected ~= nil
	controls.results.shown = selected ~= nil
	for _, button in ipairs({ controls.statTab, controls.itemTab }) do
		button.shown = false
	end
	controls.stats.shown = selected ~= nil
	controls.items.shown = selected ~= nil
	for index = 1, 4 do
		controls["heading" .. index].shown = selected ~= nil and controls.stats.shown
	end
	if not selected then
		controls.sectionStatus.height = 52 + 16 * #statusLines
		controls.results.list = { }
		controls.results.selIndex, controls.results.selValue = nil, nil
		controls.stats.list, controls.items.list = { }, { }
		self.detailsFor = nil
		return
	end
	controls.sectionStatus.height = self.panelHeight
	local results = controls.results
	if results.list ~= run.rows then
		results.list = run.rows
		results.controls.scrollBarV.offset = 0
	end
	results.selIndex = self.selectedIndex
	results.selValue = run.rows[self.selectedIndex]
	local listY = 44 + #statusLines * 16
	results.y = listY
	results.width = width
	local maxRows = m_max(1, m_floor((controls.sectionStatus.height - listY - 250) / results.rowHeight))
	results.height = 22 + m_min(#run.rows, maxRows) * results.rowHeight
	local columns = results.colList
	columns[1].width, columns[3].width, columns[6].width = 86, 66, 112
	local fixed = columns[1].width + columns[3].width + columns[6].width
	local available = results:GetRowRegion().width - fixed
	columns[2].width = m_floor(available * 0.42)
	columns[4].width = m_floor(available * 0.30)
	columns[5].width = available - columns[2].width - columns[4].width

	local detailTop = listY + results.height + 10
	local split = width >= 760
	local headingY, statY
	if not split then
		controls.statTab.y, controls.itemTab.y = detailTop, detailTop
		controls.statTab.shown, controls.itemTab.shown = true, true
		headingY, statY = detailTop + 24, detailTop + 44
		controls.stats.shown = not self.showItem
		controls.items.shown = self.showItem
	else
		headingY, statY = detailTop, detailTop + 20
		controls.stats.shown, controls.items.shown = true, true
	end
	local paneHeight = controls.sectionStatus.height - statY - 12
	local statWidth = split and m_floor((width - 10) * 0.54) or width
	local itemX = split and 12 + statWidth + 10 or 12
	local itemWidth = width - (itemX - 12)
	controls.stats.x, controls.stats.y, controls.stats.width, controls.stats.height = 12, statY, statWidth, paneHeight
	controls.items.x, controls.items.y, controls.items.width, controls.items.height = itemX, statY, itemWidth, paneHeight
	local right = statWidth - 28
	controls.stats.columns = {
		{ x = 8, align = "LEFT" },
		{ x = m_floor(right * 0.56), align = "RIGHT_X" },
		{ x = m_floor(right * 0.81), align = "RIGHT_X" },
		{ x = right, align = "RIGHT_X" },
	}
	for index, column in ipairs(controls.stats.columns) do
		local heading = controls["heading" .. index]
		heading.shown = controls.stats.shown
		heading.x, heading.y = 12 + column.x + 2, headingY
	end
	local signature = self.selectedIndex .. ":" .. statWidth .. ":" .. itemWidth
	if self.detailsFor ~= signature then
		local row = selected
		controls.stats.list = buildStatRows(row.candidate, run.data)
		controls.items.list = buildItemRows(row, run.data, itemWidth - 36)
		controls.stats.controls.scrollBar.offset = 0
		controls.items.controls.scrollBar.offset = 0
		self.detailsFor = signature
	end
end

function GearTabClass:Draw(viewPort, inputEvents)
	self:InitDefaultMetric()
	local resized = self.width ~= viewPort.width or self.height ~= viewPort.height
	self.x, self.y = viewPort.x, viewPort.y
	self.width, self.height = viewPort.width, viewPort.height
	if self.cancellingJob and self.cancellingJob:poll().state ~= "running" then
		self.cancellingJob = nil
	end
	self:PollGear()
	if resized then
		self:LayoutSettings()
	end
	self:LayoutContent(resized)
	for _, event in ipairs(inputEvents) do
		if event.key == "WHEELUP" or event.key == "WHEELDOWN" then
			if not (self.selControl and self.selControl.dropped) then
				local target = self:GetMouseOverControl()
				if target == self.controls.results or target == self.controls.stats or target == self.controls.items then
					self:SelectControl(target)
				end
			end
		end
	end
	self:ProcessControlsInput(inputEvents, viewPort)
	self:LayoutContent()
	main:DrawBackground(viewPort)
	self:DrawControls(viewPort)
end

return GearTabClass
