-- One questline drawn as a tree: earlier quests on the left (or at the top,
-- see the direction setting). Drag to pan, mouse wheel to scroll (Shift:
-- sideways, Ctrl: zoom), hover a quest to light up what leads to it and what
-- it leads to.
local _, ns = ...
local U, Q, W, data = ns.U, ns.Q, ns.W, ns.data
local A = ns.A

local Tree = {}
ns.Tree = Tree

local MIN_ZOOM, MAX_ZOOM = W.ZOOM[1], W.ZOOM[2]
-- Border of the selected quest: white, unlike any status color.
local FOCUS_EDGE = { 1, 1, 1, 1 }

local EDGE_COLORS = {
  all = { 0.85, 0.87, 0.90 },
  any = { 0.31, 0.76, 0.97 },
  parent = { 1.0, 0.82, 0.25 },
  next = { 0.45, 0.47, 0.52 },
}

local function legend()
  return "Lines:  white required   " .. U.Color("ff4fc3f7", "blue one of") .. "   "
    .. U.Color("ffffd140", "gold while in log") .. "   " .. U.Color(W.T.dim, "grey follow-up")
end

local function clamp(value, low, high) return math.max(low, math.min(high, value)) end

-- Geometry of the current draw. "Flow" runs from earlier to later quests
-- (x when across, y when down); "cross" is the other axis.
local G = {}

local function measure()
  G.down = W.DB().treeDirection == "down"
  G.width, G.height = W.S(G.down and 250 or 240), W.S(38)
  G.flowSize = G.down and G.height or G.width
  G.crossSize = G.down and G.width or G.height
  G.flowGap = W.S(G.down and 40 or 56)
  G.crossGap = W.S(G.down and 18 or 12)
  G.pad = W.S(16)
  G.offset = 0
end

-- Start of a column along the flow, and the middle of a row across it.
-- G.offset centres a tree narrower than the view across the flow.
local function flowAt(col) return G.pad + (col - 1) * (G.flowSize + G.flowGap) end
local function crossAt(row)
  return G.offset + G.pad + (row - 1) * (G.crossSize + G.crossGap) + G.crossSize / 2
end
-- Canvas x, y of a (flow, cross) point.
local function xy(flow, cross)
  if G.down then return cross, flow end
  return flow, cross
end

--- Builds the tree view inside parent. Returns the view object.
function Tree.Create(parent)
  local view = { nodes = {}, lines = {}, dots = {}, lineCount = 0, dotCount = 0, scrollX = 0, scrollY = 0, width = 1, height = 1 }
  local frame = CreateFrame("Frame", nil, parent)
  view.frame = frame
  frame:SetAllPoints()
  frame:Hide()

  local fit = W.Button(frame, "Fit", 40, function() view:Fit() end, { "Zoom to show the whole questline.",
    "Drag to move around. Mouse wheel: scroll (Shift: sideways, Ctrl: zoom)." })
  fit:SetPoint("TOPRIGHT", -4, -2)
  local zoomIn = W.Button(frame, "+", 26, function() view:SetZoom(W.DB().zoom + 0.1) end, "Zoom in (Ctrl + mouse wheel).")
  zoomIn:SetPoint("RIGHT", fit, "LEFT", -4, 0)
  local zoomOut = W.Button(frame, "-", 26, function() view:SetZoom(W.DB().zoom - 0.1) end, "Zoom out (Ctrl + mouse wheel).")
  zoomOut:SetPoint("RIGHT", zoomIn, "LEFT", -4, 0)
  local focus = W.Button(frame, "Focus", 50, function() view:ScrollToFocus() end, "Scroll to the selected quest.")
  focus:SetPoint("RIGHT", zoomOut, "LEFT", -10, 0)
  view.directionButtons = {}
  local down = W.Button(frame, "Down", 48, function() view:SetDirection("down") end, "Earlier quests at the top.")
  down:SetPoint("RIGHT", focus, "LEFT", -10, 0)
  local across = W.Button(frame, "Across", 54, function() view:SetDirection("across") end, "Earlier quests on the left.")
  across:SetPoint("RIGHT", down, "LEFT", -4, 0)
  view.directionButtons.down, view.directionButtons.across = down, across

  view.title = W.Text(frame, W.F.header)
  view.title:SetPoint("TOPLEFT", 4, -4)
  view.title:SetPoint("RIGHT", across, "LEFT", -8, 0)
  view.title:SetWordWrap(false)
  -- The legend has a line of its own under the buttons, and may wrap.
  view.legend = W.Text(frame, W.F.dim)
  view.legend:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -W.S(10))
  view.legend:SetPoint("RIGHT", frame, "RIGHT", -4, 0)
  view.legend:SetWordWrap(true)

  -- The holder keeps its place at any zoom; the scroll frame inside scales.
  local holder = CreateFrame("Frame", nil, frame)
  holder:SetPoint("TOPLEFT", view.legend, "BOTTOMLEFT", -4, -10)
  holder:SetPoint("BOTTOMRIGHT")
  view.holder = holder
  W.Panel(holder, W.C.sunken)
  local scroll = CreateFrame("ScrollFrame", nil, holder)
  scroll:SetAllPoints(holder)
  view.scroll = scroll
  local canvas = CreateFrame("Frame", nil, scroll)
  canvas:SetSize(1, 1)
  scroll:SetScrollChild(canvas)
  view.canvas = canvas

  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(_, delta)
    local viewWidth, viewHeight = view:ViewSize()
    if IsControlKeyDown and IsControlKeyDown() then
      view:SetZoom(W.DB().zoom + delta * 0.1)
    elseif (IsShiftKeyDown and IsShiftKeyDown()) or view.height <= viewHeight then
      view:ScrollTo(view.scrollX - delta * viewWidth / 6, view.scrollY)
    else
      view:ScrollTo(view.scrollX, view.scrollY - delta * viewHeight / 8)
    end
  end)
  scroll:EnableMouse(true)
  local drag
  scroll:SetScript("OnMouseDown", function()
    if not GetCursorPosition then return end
    local x, y = GetCursorPosition()
    local scale = (scroll.GetEffectiveScale and scroll:GetEffectiveScale()) or 1
    drag = { x = x, y = y, scrollX = view.scrollX, scrollY = view.scrollY, scale = scale > 0 and scale or 1 }
  end)
  -- Panning runs per frame only while the mouse button is down.
  local function pan()
    if not drag then return end
    local x, y = GetCursorPosition()
    view:ScrollTo(drag.scrollX - (x - drag.x) / drag.scale, drag.scrollY + (y - drag.y) / drag.scale)
  end
  local function stop()
    drag = nil
    scroll:SetScript("OnUpdate", nil)
  end
  scroll:HookScript("OnMouseDown", function() if drag then scroll:SetScript("OnUpdate", pan) end end)
  scroll:SetScript("OnMouseUp", stop)
  scroll:SetScript("OnHide", stop)
  -- A new size can change the centring: draw again.
  holder:HookScript("OnSizeChanged", function()
    if view.chain and frame:IsShown() then view:Draw(view.chain, view.focus, false) end
  end)

  return setmetatable(view, { __index = Tree })
end

function Tree:Area()
  local width, height = self.holder:GetWidth(), self.holder:GetHeight()
  if type(width) ~= "number" or width <= 0 then width = 600 end
  if type(height) ~= "number" or height <= 0 then height = 400 end
  return width, height
end

function Tree:ViewSize()
  local zoom = W.DB().zoom
  local width, height = self:Area()
  return width / zoom, height / zoom
end

function Tree:ScrollTo(x, y)
  local viewWidth, viewHeight = self:ViewSize()
  self.scrollX = clamp(x, 0, math.max(0, self.width - viewWidth))
  self.scrollY = clamp(y, 0, math.max(0, self.height - viewHeight))
  self.scroll:SetHorizontalScroll(self.scrollX)
  self.scroll:SetVerticalScroll(self.scrollY)
end

function Tree:SetZoom(zoom)
  local viewWidth, viewHeight = self:ViewSize()
  local centerX, centerY = self.scrollX + viewWidth / 2, self.scrollY + viewHeight / 2
  W.DB().zoom = clamp(zoom, MIN_ZOOM, MAX_ZOOM)
  self.scroll:SetScale(W.DB().zoom)
  -- The view holds more or less at the new zoom, so the centring moves.
  if self.chain then self:Draw(self.chain, self.focus, false) end
  viewWidth, viewHeight = self:ViewSize()
  self:ScrollTo(centerX - viewWidth / 2, centerY - viewHeight / 2)
end

function Tree:Fit()
  local width, height = self:Area()
  self:SetZoom(math.min(width / self.contentWidth, height / self.contentHeight, 1))
  self:ScrollTo(0, 0)
end

--- Scrolls so a node (canvas x, y of its top left) is a third of the way in
--- along the flow and centred across it.
function Tree:ScrollToNode(target)
  local viewWidth, viewHeight = self:ViewSize()
  if not target then return self:ScrollTo(0, 0) end
  if G.down then
    self:ScrollTo(target.x + G.width / 2 - viewWidth / 2, target.y - viewHeight / 3)
  else
    self:ScrollTo(target.x - viewWidth / 3, target.y + G.height / 2 - viewHeight / 2)
  end
end

function Tree:ScrollToFocus()
  self:ScrollToNode(self.target)
end

--- Switches between left-to-right and top-to-bottom and redraws.
function Tree:SetDirection(direction)
  W.DB().treeDirection = direction
  if self.chain then self:Draw(self.chain, self.focus, true) end
end

local function nodeEnter(button)
  local view, id = button.view, button.id
  view:Highlight(button.node.group)
  local quest = data.quests[id]
  local lines = { { Q.STATUS_TEXT[button.status], 0.8, 0.8, 0.8 } }
  local reason = Q.ReasonText(id)
  if reason then lines[#lines + 1] = reason end
  local place = Q.PlaceText(id, button.status)
  if place ~= "" then lines[#lines + 1] = { place, 0.7, 0.7, 0.7, true } end
  local progress = Q.ProgressText(id)
  if progress then lines[#lines + 1] = { "Progress: " .. progress, 1, 1, 1 } end
  local xp, exact = Q.XP(id, button.status)
  if xp then lines[#lines + 1] = { Q.XPText(xp, exact), 0.65, 0.58, 1 } end
  if #button.node.ext > 0 then
    lines[#lines + 1] = { "Also needs quests from other questlines:", 1, 0.63, 0.25 }
    for _, other in ipairs(button.node.ext) do lines[#lines + 1] = { "  " .. data.quests[other].n, 1, 0.63, 0.25 } end
  end
  if button.node.out > 0 then
    lines[#lines + 1] = { "Unlocks " .. U.Plural(button.node.out, "quest") .. " in other questlines", 0.37, 0.83, 0.37 }
  end
  if button.groupSize > 1 then
    lines[#lines + 1] = { "One of " .. button.groupSize .. " versions of this step (often one per class or race); any one counts.",
      0.7, 0.7, 0.7, true }
  end
  lines[#lines + 1] = { "Click: details   Right-click: waypoint", 0.31, 0.76, 0.97 }
  W.Tip(button, "[" .. (quest.l or "?") .. "] " .. quest.n, lines)
end

local function nodeLeave(button)
  button.view:Highlight(nil)
  W.HideTip()
end

local function nodeClick(button, mouseButton)
  if mouseButton ~= "RightButton" and W.LinkQuest(button.id) then return end
  if mouseButton == "RightButton" then
    local target = Q.Target(button.id, button.status)
    if target then A.waypoint(target) end
    return
  end
  A.select(button.id, true)
end

function Tree:Node(index)
  local button = self.nodes[index]
  if button then return button end
  button = CreateFrame("Button", nil, self.canvas)
  -- A small panel with the game's tooltip border, tinted by status.
  button.boxed = W.Backdrop(button, "panel", W.C.node, W.C.border)
  button.edge = button:CreateTexture(nil, "BACKGROUND")
  button.edge:SetPoint("TOPLEFT", -1, 1)
  button.edge:SetPoint("BOTTOMRIGHT", 1, -1)
  button.fill = button:CreateTexture(nil, "BORDER")
  button.fill:SetAllPoints()
  if button.boxed then
    button.edge:Hide()
    button.fill:Hide()
  end
  button.band = button:CreateTexture(nil, "ARTWORK")
  button.band:SetPoint("TOPLEFT", 3, -3)
  button.band:SetPoint("BOTTOMLEFT", 3, 3)
  button.band:SetWidth(3)
  button.text = W.Line(button)
  button.sub = W.Line(button, W.F.dim)
  button.hover = W.RowHighlight(button)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnClick", nodeClick)
  button:SetScript("OnEnter", nodeEnter)
  button:SetScript("OnLeave", nodeLeave)
  button.view, button.index = self, index
  self.nodes[index] = button
  return button
end

function Tree:Line(x1, y1, x2, y2, edgeIndex, color, alpha)
  if not self.canvas.CreateLine then return end
  self.lineCount = self.lineCount + 1
  local line = self.lines[self.lineCount]
  if not line then
    line = self.canvas:CreateLine(nil, "BACKGROUND")
    line:SetThickness(2)
    self.lines[self.lineCount] = line
  end
  W.Solid(line, color, 1)
  line:SetAlpha(alpha)
  line.edge, line.alpha = edgeIndex, alpha
  line:SetStartPoint("TOPLEFT", self.canvas, x1, -y1)
  line:SetEndPoint("TOPLEFT", self.canvas, x2, -y2)
  line:Show()
end

-- A small square where a line enters a quest, so the direction reads at a
-- glance.
function Tree:Dot(x, y, edgeIndex, color, alpha)
  self.dotCount = self.dotCount + 1
  local dot = self.dots[self.dotCount]
  if not dot then
    dot = self.canvas:CreateTexture(nil, "ARTWORK")
    self.dots[self.dotCount] = dot
  end
  local size = W.S(6)
  dot:SetSize(size, size)
  W.Solid(dot, color, 1)
  dot:SetAlpha(alpha)
  dot.edge, dot.alpha = edgeIndex, alpha
  dot:ClearAllPoints()
  dot:SetPoint("CENTER", self.canvas, "TOPLEFT", x, -y)
  dot:Show()
end

-- Cross positions of a group's first and last box and its middle.
local function spanOf(group)
  local first, last = crossAt(group.row), crossAt(group.row + group.span - 1)
  return first, last, (first + last) / 2
end

-- One line between two groups of quests (most groups are one quest), drawn
-- as in an org chart: a short line out of each box of the earlier group onto
-- a shared bar, one line on to a bar before the later group, and a short
-- line into each of its boxes. Lines that skip columns run through their own
-- empty slots.
function Tree:Edge(edgeIndex, edge, layout)
  local from, to = layout.groups[edge.from], layout.groups[edge.to]
  local color = EDGE_COLORS[edge.kind] or EDGE_COLORS.all
  local finished = true
  for _, member in ipairs(to.members) do
    if layout.nodes[member].status ~= "done" then finished = false end
  end
  local alpha = finished and 0.35 or 0.9
  local function line(f1, c1, f2, c2)
    local x1, y1 = xy(f1, c1)
    local x2, y2 = xy(f2, c2)
    self:Line(x1, y1, x2, y2, edgeIndex, color, alpha)
  end
  local fromFirst, fromLast, fromMid = spanOf(from)
  local toFirst, toLast, toMid = spanOf(to)
  if from.col >= to.col then
    line(flowAt(from.col), fromMid, flowAt(to.col) + G.flowSize, toMid)
    return
  end
  local third = math.floor(G.flowGap / 3)
  local outFlow, inFlow = flowAt(from.col) + G.flowSize, flowAt(to.col)
  local busOut, busIn = outFlow + third, inFlow - third

  for row = from.row, from.row + from.span - 1 do line(outFlow, crossAt(row), busOut, crossAt(row)) end
  if from.span > 1 then line(busOut, fromFirst, busOut, fromLast) end

  local flow, cross = busOut, fromMid
  for _, slot in ipairs(edge.path) do
    local slotIn, slotCross = flowAt(slot.col), crossAt(slot.row)
    local middle = slotIn - third
    line(flow, cross, middle, cross)
    if slotCross ~= cross then line(middle, cross, middle, slotCross) end
    line(middle, slotCross, slotIn + G.flowSize + third, slotCross)
    flow, cross = slotIn + G.flowSize + third, slotCross
  end

  line(flow, cross, busIn, cross)
  local low, high = math.min(toFirst, cross), math.max(toLast, cross)
  if high > low then line(busIn, low, busIn, high) end
  for row = to.row, to.row + to.span - 1 do
    line(busIn, crossAt(row), inFlow, crossAt(row))
    local x, y = xy(inFlow, crossAt(row))
    self:Dot(x, y, edgeIndex, color, alpha)
  end
end

--- Fades everything not before or after a group of quests; nil restores.
function Tree:Highlight(groupIndex)
  local layout = self.layout
  if not layout then return end
  local before, after
  if groupIndex then
    before, after = { [groupIndex] = true }, { [groupIndex] = true }
    local changed = true
    while changed do
      changed = false
      for _, edge in ipairs(layout.edges) do
        if before[edge.to] and not before[edge.from] then before[edge.from], changed = true, true end
        if after[edge.from] and not after[edge.to] then after[edge.to], changed = true, true end
      end
    end
  end
  for index, node in ipairs(layout.nodes) do
    local lit = not groupIndex or before[node.group] or after[node.group]
    self.nodes[index]:SetAlpha(lit and 1 or 0.3)
  end
  local function fade(item)
    local edge = layout.edges[item.edge]
    local related = not groupIndex or (before[edge.from] and before[edge.to]) or (after[edge.from] and after[edge.to])
    item:SetAlpha(related and (groupIndex and 1 or item.alpha) or 0.12)
  end
  for index = 1, self.lineCount do fade(self.lines[index]) end
  for index = 1, self.dotCount do fade(self.dots[index]) end
end

-- Second line of a node: status, progress, experience, links elsewhere.
local function subline(node, groupSize)
  local parts = { W.StatusTag(node.id, node.status) }
  local progress = node.status == "active" and Q.ProgressText(node.id)
  if progress then parts[#parts + 1] = U.Color(W.T.white, progress) end
  local xp, exact = Q.XP(node.id, node.status)
  if xp and node.status ~= "done" and node.status ~= "blocked" then
    parts[#parts + 1] = U.Color(W.T.xp, Q.XPText(xp, exact))
  end
  if groupSize > 1 then parts[#parts + 1] = U.Color(W.T.dim, "1 of " .. groupSize) end
  if #node.ext > 0 then parts[#parts + 1] = U.Color("ffffa040", "needs " .. #node.ext .. " elsewhere") end
  if node.out > 0 then parts[#parts + 1] = U.Color("ff5fd35f", "unlocks " .. node.out .. " elsewhere") end
  return table.concat(parts, U.Color(W.T.faint, "  -  "))
end

-- Places and colors one node. Returns its canvas x, y (top left).
function Tree:PaintNode(button, node, focus)
  local quest = data.quests[node.id]
  local flow, cross = flowAt(node.col), crossAt(node.row) - G.crossSize / 2
  local x, y = xy(flow, cross)
  button:SetSize(G.width, G.height)
  button:ClearAllPoints()
  button:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", x, -y)
  button.id, button.status, button.node = node.id, node.status, node
  button.groupSize = #self.layout.groups[node.group].members
  local pad = W.S(10)
  button.text:ClearAllPoints()
  button.text:SetPoint("TOPLEFT", pad, -W.S(5))
  button.text:SetPoint("RIGHT", -W.S(6), 0)
  button.sub:ClearAllPoints()
  button.sub:SetPoint("BOTTOMLEFT", pad, W.S(5))
  button.sub:SetPoint("RIGHT", -W.S(6), 0)
  button.text:SetText(W.LevelText(quest.l) .. "  " .. W.QuestName(quest.n, node.status))
  button.sub:SetText(subline(node, button.groupSize))
  local info = W.STATUS[node.status]
  W.Solid(button.band, info.rgb, 1)
  button.band:SetWidth(W.S(4))
  local edge
  if node.id == focus then
    edge = FOCUS_EDGE
  elseif info.now then
    edge = { math.min(1, info.rgb[1] * 2.4), math.min(1, info.rgb[2] * 2.4), math.min(1, info.rgb[3] * 2.4), 1 }
  else
    edge = W.C.border
  end
  if button.boxed then
    W.TintBackdrop(button, W.C.node, edge)
  else
    W.Solid(button.fill, W.C.node)
    W.Solid(button.edge, edge, 1)
  end
  button:SetAlpha(1)
  button:Show()
  return x, y
end

--- Draws a chain; focus is a quest id to mark and scroll to (optional).
--- fresh scrolls to the focus or the first quest with something to do.
function Tree:Draw(chainIndex, focus, fresh)
  local layout = Q.Layout(chainIndex)
  self.layout, self.chain, self.focus = layout, chainIndex, focus
  measure()
  for name, button in pairs(self.directionButtons) do button:SetOn((G.down and "down" or "across") == name) end
  local flowExtent = G.pad * 2 + layout.cols * (G.flowSize + G.flowGap) - G.flowGap
  local crossExtent = G.pad * 2 + layout.rows * (G.crossSize + G.crossGap) - G.crossGap
  self.contentWidth, self.contentHeight = xy(flowExtent, crossExtent)
  -- Narrower than the view across the flow: centre it there.
  local viewWidth, viewHeight = self:ViewSize()
  local viewCross = G.down and viewWidth or viewHeight
  G.offset = math.max(0, math.floor((viewCross - crossExtent) / 2))
  self.width, self.height = xy(flowExtent, crossExtent + 2 * G.offset)
  self.canvas:SetSize(math.max(1, self.width), math.max(1, self.height))

  local target, firstNow, done, xpLeft, exact = nil, nil, 0, 0, true
  for index, node in ipairs(layout.nodes) do
    local x, y = self:PaintNode(self:Node(index), node, focus)
    if node.status == "done" then
      done = done + 1
    elseif node.status ~= "blocked" then
      local xp, isExact = Q.XP(node.id, node.status)
      if xp then xpLeft, exact = xpLeft + xp, exact and isExact end
    end
    if node.id == focus then target = { x = x, y = y } end
    if not firstNow and W.STATUS[node.status].now then firstNow = { x = x, y = y } end
  end
  for index = #layout.nodes + 1, #self.nodes do self.nodes[index]:Hide() end
  self.lineCount, self.dotCount = 0, 0
  for index, edge in ipairs(layout.edges) do self:Edge(index, edge, layout) end
  for index = self.lineCount + 1, #self.lines do self.lines[index]:Hide() end
  for index = self.dotCount + 1, #self.dots do self.dots[index]:Hide() end

  self.target = target or firstNow
  local xpText = xpLeft > 0 and ("   " .. U.Color(W.T.xp, Q.XPText(xpLeft, exact) .. " left")) or ""
  self.title:SetText(U.Color(W.T.gold, layout.name) .. U.Color(W.T.dim, "   " .. done .. "/" .. #layout.nodes .. " done") .. xpText)
  self.legend:SetText(legend())
  self.scroll:SetScale(W.DB().zoom)
  if fresh then self:ScrollToNode(self.target) else self:ScrollTo(self.scrollX, self.scrollY) end
end

function Tree:Show() self.frame:Show() end
function Tree:Hide() self.frame:Hide() end
function Tree:IsShown() return self.frame:IsShown() end
