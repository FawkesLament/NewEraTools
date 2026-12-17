---Compact raid debuff HUD facade: global appearance, preview helpers, and multi-column instance orchestration.
local _, ns = ...

local Assets = ns.Assets
local Theme = ns.Theme
local Widgets = ns.Widgets
local Internal = ns._DebuffMonitorInternal
local Columns = Internal.Columns
local Constants = Internal.Constants
local Row = Internal.Row
local AuraBinding = Internal.AuraBinding

local Fonts = Theme.Fonts

local ACCENT_WIDTH = Constants.ACCENT_WIDTH
local NAME_PAD = Constants.NAME_PAD
local VALUE_GAP = Constants.VALUE_GAP
local VALUE_PAD = Constants.VALUE_PAD
local DEFAULT_VALUE_WIDTH = Constants.DEFAULT_VALUE_WIDTH
local DEFAULT_ROW_HEIGHT = Constants.DEFAULT_ROW_HEIGHT
local DEFAULT_COLUMN_GAP = Constants.DEFAULT_COLUMN_GAP
local DEFAULT_NAME_WIDTH = Constants.DEFAULT_NAME_WIDTH
local DEFAULT_NAME_FONT = Constants.DEFAULT_NAME_FONT
local DEFAULT_VALUE_FONT = Constants.DEFAULT_VALUE_FONT
local DEFAULT_HEADER_HEIGHT = Constants.DEFAULT_HEADER_HEIGHT
local DEFAULT_TITLE_HEIGHT = Constants.DEFAULT_TITLE_HEIGHT
local DEFAULT_MAX_STACKS = Constants.DEFAULT_MAX_STACKS
local DEFAULT_MAX_DURATION = Constants.DEFAULT_MAX_DURATION
local DEFAULT_MAX_GROUP_SIZE = Constants.DEFAULT_MAX_GROUP_SIZE
local BAR_COLOR = Constants.BAR_COLOR
local ROW_BG = Constants.ROW_BG
local TITLE_COLOR = Constants.TITLE_COLOR
local HEADER_COLOR = Constants.HEADER_COLOR
local VALUE_COLOR = Constants.VALUE_COLOR

local CoalesceNumber = Row.CoalesceNumber

local DebuffMonitor = {}
ns.DebuffMonitor = DebuffMonitor

DebuffMonitor.SPLIT_BY_PLAYER = Constants.SPLIT_BY_PLAYER
DebuffMonitor.SPLIT_BY_SUBGROUP = Constants.SPLIT_BY_SUBGROUP
DebuffMonitor.DISPLAY_DURATION = Constants.DISPLAY_DURATION
DebuffMonitor.DISPLAY_STACKS = Constants.DISPLAY_STACKS

local PREVIEW_CLASSES = {
    "WARRIOR",
    "PALADIN",
    "HUNTER",
    "ROGUE",
    "PRIEST",
    "DEATHKNIGHT",
    "SHAMAN",
    "MAGE",
    "WARLOCK",
    "MONK",
    "DRUID",
    "DEMONHUNTER",
    "EVOKER",
}

---@class DebuffMonitorMember
---@field name string
---@field unit string|nil
---@field classFile string|nil
---@field subgroup number|nil
---@field index number|nil

---@class DebuffMonitorAppearance
---@field rowHeight number|nil
---@field rowGap number|nil
---@field columnGap number|nil
---@field nameColumnWidth number|nil
---@field valueColumnWidth number|nil
---@field nameFontSize number|nil
---@field valueFontSize number|nil
---@field headerHeight number|nil
---@field titleHeight number|nil
---@field barColor { r: number, g: number, b: number, a: number|nil }|nil
---@field valueColor { r: number, g: number, b: number, a: number|nil }|nil
---@field barTexture string|nil
---@field spark boolean|nil
---@field backgroundOpacity number|nil
---@field barOpacity number|nil
---@field maxStacks number|nil
---@field maxDuration number|nil

---@class DebuffMonitorApplyOptions
---@field live boolean|nil
---@field enableAuras boolean|nil
---@field values table<number|string, number>|nil

---@class DebuffMonitorConfig
---@field name string
---@field parent Frame|nil
---@field splitBy "player"|"subgroup"|nil
---@field columns number|nil
---@field collapseEmpty boolean|nil
---@field organize (fun(members: DebuffMonitorMember[]): DebuffMonitorColumnData[])|nil
---@field displayMode "duration"|"stacks"
---@field slotKey string
---@field spellId number|nil
---@field auraFilter string|nil
---@field candidateFilters table|nil
---@field title string|nil
---@field showTitle boolean|nil
---@field showSubgroupHeaders boolean|nil
---@field maxGroups number|nil
---@field maxGroupSize number|nil
---@field spark boolean|nil
---@field maxStacks number|nil
---@field barColor { r: number, g: number, b: number, a: number|nil }|nil
---@field getAppearance (fun(): DebuffMonitorAppearance)|nil
---@field getPosition (fun(): LayoutPosition|nil)|nil
---@field listenForScale boolean|nil

---@class DebuffMonitorColumnData
---@field group number|nil
---@field label string|nil
---@field members DebuffMonitorMember[]
---@field collapse boolean
---@field subgroups number[]|nil

---@class DebuffMonitorRow
---@field frame Frame
---@field bg Texture
---@field accent Texture
---@field bar StatusBar
---@field spark Texture|nil
---@field sparkGlow Texture|nil
---@field sparkEnabled boolean|nil
---@field sparkFollowFill boolean|nil
---@field textLayer Frame
---@field nameText FontString
---@field stackHost Frame
---@field stackText FontString
---@field liveStackText FontString|nil
---@field container Frame|nil
---@field auraButton Frame|nil
---@field boundUnit string|nil
---@field auraPending boolean|nil
---@field applicationCountBound boolean|nil
---@field durationTextBound boolean|nil
---@field barBoundMode string|nil
---@field collapseHooked boolean|nil
---@field engineShown boolean|nil
---@field member DebuffMonitorMember|nil
---@field collapseEmpty boolean|nil

---@class DebuffMonitorColumnFrame
---@field frame Frame
---@field bg Texture
---@field header Frame|nil
---@field headerBg Texture|nil
---@field headerText FontString|nil
---@field rows DebuffMonitorRow[]
---@field collapse boolean|nil

---@class DebuffMonitor
---@field root Frame
---@field titleHost Frame|nil
---@field titleBg Texture|nil
---@field titleText FontString|nil
---@field columns DebuffMonitorColumnFrame[]
---@field boundColumns DebuffMonitorColumnData[]|nil
---@field boundMembers DebuffMonitorMember[]|nil
---@field boundStacks table<number|string, number>|nil
---@field liveDisplay boolean|nil
---@field enableAuras boolean|nil
---@field config DebuffMonitorConfig
---@field Apply fun(self: DebuffMonitor, members: DebuffMonitorMember[]|nil, opts: DebuffMonitorApplyOptions|nil)
---@field DisableAllAuras fun(self: DebuffMonitor)
---@field ApplyScale fun(self: DebuffMonitor)
---@field Refresh fun(self: DebuffMonitor)

---@type DebuffMonitorAppearance
local globalAppearance = {}
local instances = setmetatable({}, { __mode = "k" })

---Sets the shared default appearance applied to all DebuffMonitor instances.
---Individual instances may still override any field via config or getAppearance.
---@param appearance DebuffMonitorAppearance|nil
function DebuffMonitor.SetGlobalAppearance(appearance)
    globalAppearance = {}
    if type(appearance) == "table" then
        for key, value in pairs(appearance) do
            globalAppearance[key] = value
        end
    end
    for monitor in pairs(instances) do
        monitor:Refresh()
    end
end

---@return DebuffMonitorAppearance
function DebuffMonitor.GetGlobalAppearance()
    local copy = {}
    for key, value in pairs(globalAppearance) do
        copy[key] = value
    end
    return copy
end

---@param appearance DebuffMonitorAppearance|nil
---@return number
function DebuffMonitor.ColumnWidth(appearance)
    appearance = appearance or {}
    local nameWidth = CoalesceNumber(
        appearance.nameColumnWidth,
        CoalesceNumber(globalAppearance.nameColumnWidth, DEFAULT_NAME_WIDTH)
    )
    local valueWidth = CoalesceNumber(
        appearance.valueColumnWidth,
        CoalesceNumber(globalAppearance.valueColumnWidth, DEFAULT_VALUE_WIDTH)
    )
    return ACCENT_WIDTH + NAME_PAD + nameWidth + VALUE_GAP + valueWidth + VALUE_PAD
end

---@return number
local function MainPanelScale()
    local mainPanel = ns.MainPanel
    if mainPanel and mainPanel.GetScale then
        return mainPanel.GetScale()
    end
    return 1
end

---@param frame Frame
---@param getPosition (fun(): LayoutPosition|nil)|nil
local function ApplyScale(frame, getPosition)
    local scale = MainPanelScale()
    local oldScale = frame:GetScale() or 1
    if math.abs(oldScale - scale) >= 0.001 then
        frame:SetScale(scale)
    end
    if getPosition and ns.LayoutEditor and ns.LayoutEditor.ApplyPosition then
        local position = getPosition()
        if position then
            ns.LayoutEditor.ApplyPosition(frame, position)
        end
    end
end

---@param frame Frame
---@param getPosition (fun(): LayoutPosition|nil)|nil
local function ListenForScale(frame, getPosition)
    local mainPanel = ns.MainPanel
    if not mainPanel or not mainPanel.OnScaleChanged then
        return
    end
    mainPanel.OnScaleChanged(function(scale)
        frame:SetScale(scale)
        if getPosition and ns.LayoutEditor and ns.LayoutEditor.ApplyPosition then
            local position = getPosition()
            if position then
                ns.LayoutEditor.ApplyPosition(frame, position)
            end
        end
    end)
end

---@param config DebuffMonitorConfig
---@param appearance DebuffMonitorAppearance|nil
---@return DebuffMonitorAppearance
local function ResolveAppearance(config, appearance)
    appearance = appearance or {}
    local spark = appearance.spark
    if spark == nil then
        spark = config.spark
    end
    if spark == nil then
        spark = globalAppearance.spark
    end
    if spark == nil then
        spark = true
    end
    return {
        rowHeight = CoalesceNumber(
            appearance.rowHeight,
            CoalesceNumber(globalAppearance.rowHeight, DEFAULT_ROW_HEIGHT)
        ),
        rowGap = CoalesceNumber(appearance.rowGap, CoalesceNumber(globalAppearance.rowGap, 0)),
        columnGap = CoalesceNumber(
            appearance.columnGap,
            CoalesceNumber(globalAppearance.columnGap, DEFAULT_COLUMN_GAP)
        ),
        nameColumnWidth = CoalesceNumber(
            appearance.nameColumnWidth,
            CoalesceNumber(globalAppearance.nameColumnWidth, DEFAULT_NAME_WIDTH)
        ),
        valueColumnWidth = CoalesceNumber(
            appearance.valueColumnWidth,
            CoalesceNumber(globalAppearance.valueColumnWidth, DEFAULT_VALUE_WIDTH)
        ),
        nameFontSize = CoalesceNumber(
            appearance.nameFontSize,
            CoalesceNumber(globalAppearance.nameFontSize, DEFAULT_NAME_FONT)
        ),
        valueFontSize = CoalesceNumber(
            appearance.valueFontSize,
            CoalesceNumber(globalAppearance.valueFontSize, DEFAULT_VALUE_FONT)
        ),
        headerHeight = CoalesceNumber(
            appearance.headerHeight,
            CoalesceNumber(globalAppearance.headerHeight, DEFAULT_HEADER_HEIGHT)
        ),
        titleHeight = CoalesceNumber(
            appearance.titleHeight,
            CoalesceNumber(globalAppearance.titleHeight, DEFAULT_TITLE_HEIGHT)
        ),
        barColor = appearance.barColor or config.barColor or globalAppearance.barColor or BAR_COLOR,
        valueColor = appearance.valueColor or globalAppearance.valueColor or VALUE_COLOR,
        barTexture = appearance.barTexture
            or config.barTexture
            or globalAppearance.barTexture
            or Assets.Textures.WHITE,
        spark = spark,
        backgroundOpacity = CoalesceNumber(
            appearance.backgroundOpacity,
            CoalesceNumber(globalAppearance.backgroundOpacity, ROW_BG.a)
        ),
        barOpacity = CoalesceNumber(appearance.barOpacity, CoalesceNumber(globalAppearance.barOpacity, 1)),
        maxStacks = appearance.maxStacks or config.maxStacks or globalAppearance.maxStacks or DEFAULT_MAX_STACKS,
        maxDuration = appearance.maxDuration
            or config.maxDuration
            or globalAppearance.maxDuration
            or DEFAULT_MAX_DURATION,
    }
end

---@param config DebuffMonitorConfig
---@return DebuffMonitorAppearance
local function CurrentAppearance(config)
    if config.getAppearance then
        return ResolveAppearance(config, config.getAppearance())
    end
    return ResolveAppearance(config, {})
end

---@param parent Frame
---@return DebuffMonitorColumnFrame
local function CreateColumn(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:EnableMouse(false)
    local bg = Row.ColorTex(frame, "BACKGROUND", ROW_BG)
    bg:SetAllPoints()
    local header = CreateFrame("Frame", nil, frame)
    header:EnableMouse(false)
    local headerBg = Row.ColorTex(header, "BACKGROUND", ROW_BG)
    headerBg:SetAllPoints()
    local headerText = Widgets.CreateLabel(header, Fonts.TINY_MUTED)
    headerText:SetJustifyH("LEFT")
    headerText:SetPoint("LEFT", header, "LEFT", ACCENT_WIDTH + NAME_PAD, 0)
    headerText:SetTextColor(Widgets.UnpackColor(HEADER_COLOR))
    Row.ApplyTextShadow(headerText)
    header:Hide()
    return {
        frame = frame,
        bg = bg,
        header = header,
        headerBg = headerBg,
        headerText = headerText,
        rows = {},
        collapse = nil,
    }
end

---Layout-editable compact raid debuff monitor. Callers own encounter lifecycle and member lists.
---@param config DebuffMonitorConfig
---@return DebuffMonitor
function DebuffMonitor.Create(config)
    assert(type(config) == "table", "DebuffMonitor.Create requires config")
    assert(type(config.name) == "string", "DebuffMonitor.Create requires name")
    assert(type(config.slotKey) == "string", "DebuffMonitor.Create requires slotKey")
    local displayMode = config.displayMode or DebuffMonitor.DISPLAY_STACKS
    config.splitBy = config.splitBy or DebuffMonitor.SPLIT_BY_PLAYER
    config.displayMode = displayMode

    local parent = config.parent or UIParent
    local root = CreateFrame("Frame", config.name, parent)
    root:SetFrameStrata("MEDIUM")
    root:SetToplevel(true)
    root:SetClampedToScreen(true)
    root:EnableMouse(false)
    root:SetScale(MainPanelScale())
    if config.getPosition and ns.LayoutEditor and ns.LayoutEditor.ApplyPosition then
        ns.LayoutEditor.ApplyPosition(root, config.getPosition())
    end
    root:Hide()
    if config.listenForScale ~= false then
        ListenForScale(root, config.getPosition)
    end

    local titleHost = CreateFrame("Frame", nil, root)
    titleHost:EnableMouse(false)
    local titleBg = Row.ColorTex(titleHost, "BACKGROUND", ROW_BG)
    titleBg:SetAllPoints()
    local titleText = Widgets.CreateLabel(titleHost, Fonts.SUBTITLE)
    titleText:SetJustifyH("LEFT")
    titleText:SetPoint("LEFT", titleHost, "LEFT", ACCENT_WIDTH + NAME_PAD, 0)
    titleText:SetTextColor(Widgets.UnpackColor(TITLE_COLOR))
    Row.ApplyTextShadow(titleText)
    titleHost:Hide()

    ---@class DebuffMonitor
    local instance = {
        root = root,
        titleHost = titleHost,
        titleBg = titleBg,
        titleText = titleText,
        columns = {},
        boundColumns = nil,
        boundMembers = nil,
        boundStacks = nil,
        liveDisplay = nil,
        enableAuras = nil,
        config = config,
    }

    local applying = false

    local function Relayout()
        if applying or not instance.boundMembers then
            return
        end
        instance:Apply(instance.boundMembers, {
            live = instance.liveDisplay,
            enableAuras = instance.enableAuras,
            values = instance.boundStacks,
        })
    end

    ---@param slot number
    ---@return DebuffMonitorColumnFrame
    local function EnsureColumn(slot)
        local column = instance.columns[slot]
        if column then
            return column
        end
        column = CreateColumn(root)
        instance.columns[slot] = column
        return column
    end

    ---@param column DebuffMonitorColumnFrame
    ---@param slot number
    ---@param appearance DebuffMonitorAppearance
    ---@return DebuffMonitorRow
    local function EnsureRow(column, slot, appearance)
        local row = column.rows[slot]
        if row then
            return row
        end
        row = Row.CreateRow(column.frame, appearance)
        column.rows[slot] = row
        return row
    end

    ---@param row DebuffMonitorRow
    ---@param member DebuffMonitorMember|nil
    ---@param stack number|nil
    ---@param live boolean|nil
    ---@param enableAuras boolean|nil
    ---@param appearance DebuffMonitorAppearance
    ---@param collapse boolean|nil
    local function BindRow(row, member, stack, live, enableAuras, appearance, collapse)
        row.member = member
        row.collapseEmpty = collapse == true
        row.sparkFollowFill = live == true
        if not member then
            AuraBinding.DisableAuraContainer(row, config)
            Row.ClearVisuals(row)
            return
        end
        Row.ApplyMemberVisuals(row, member)
        if live then
            local unit = member.unit
            if type(unit) == "string" and unit ~= "" then
                AuraBinding.BindAuraUnit(row, unit, config, enableAuras, Relayout)
            else
                AuraBinding.DisableAuraContainer(row, config)
                row.stackText:SetText("")
            end
            return
        end
        AuraBinding.DisableAuraContainer(row, config, false)
        Row.ApplyMockVisuals(row, displayMode, stack, appearance)
    end

    function instance:DisableAllAuras()
        AuraBinding.DisableAllAuras(self)
    end

    function instance:ApplyScale()
        ApplyScale(self.root, config.getPosition)
    end

    ---@param members DebuffMonitorMember[]|nil
    ---@param opts DebuffMonitorApplyOptions|nil
    function instance:Apply(members, opts)
        opts = opts or {}
        applying = true
        local appearance = CurrentAppearance(config)
        local columns = Columns.BuildColumns(config, members)
        self.boundMembers = members or {}
        self.boundColumns = columns
        self.boundStacks = opts.values
        self.liveDisplay = opts.live == true
        self.enableAuras = opts.enableAuras
        local live = self.liveDisplay
        local aurasOn = live and opts.enableAuras ~= false
        local values = opts.values
        Row.PaintPanel(self.titleBg, appearance)
        local rowHeight = appearance.rowHeight
        local rowGap = appearance.rowGap
        local columnGap = appearance.columnGap
        local nameWidth = appearance.nameColumnWidth
        local valueWidth = appearance.valueColumnWidth
        local columnWidth = DebuffMonitor.ColumnWidth(appearance)
        local showTitle = config.showTitle == true
        local titleHeight = 0
        if showTitle then
            titleHeight = appearance.titleHeight
            self.titleHost:ClearAllPoints()
            self.titleHost:SetPoint("TOPLEFT", self.root, "TOPLEFT", 0, 0)
            self.titleHost:SetPoint("TOPRIGHT", self.root, "TOPRIGHT", 0, 0)
            self.titleHost:SetHeight(titleHeight)
            self.titleText:SetText(config.title or "")
            Row.ApplyFont(self.titleText, Fonts.SUBTITLE, appearance.nameFontSize, TITLE_COLOR)
            self.titleHost:Show()
        else
            self.titleText:SetText("")
            self.titleHost:Hide()
        end
        local showHeaders = config.showSubgroupHeaders == true
        local populated = #columns
        local maxBody = 0
        for slot = 1, populated do
            local data = columns[slot]
            local column = EnsureColumn(slot)
            column.collapse = data.collapse
            Row.PaintPanel(column.bg, appearance)
            Row.PaintPanel(column.headerBg, appearance)
            column.frame:Show()
            column.frame:ClearAllPoints()
            column.frame:SetPoint("TOPLEFT", self.root, "TOPLEFT", (slot - 1) * (columnWidth + columnGap), -titleHeight)
            local headerHeight = 0
            if showHeaders and data.label then
                headerHeight = appearance.headerHeight
                column.header:ClearAllPoints()
                column.header:SetPoint("TOPLEFT", column.frame, "TOPLEFT", 0, 0)
                column.header:SetPoint("TOPRIGHT", column.frame, "TOPRIGHT", 0, 0)
                column.header:SetHeight(headerHeight)
                column.headerText:SetText(data.label)
                Row.ApplyFont(column.headerText, Fonts.TINY_MUTED, appearance.nameFontSize, HEADER_COLOR)
                column.header:Show()
            else
                if column.headerText then
                    column.headerText:SetText("")
                end
                if column.header then
                    column.header:Hide()
                end
            end
            local visible = 0
            local previousRow
            for rowSlot = 1, #data.members do
                local member = data.members[rowSlot]
                local row = EnsureRow(column, rowSlot, appearance)
                local stack = Row.MockValue(values, member)
                BindRow(row, member, stack, live, aurasOn, appearance, data.collapse)
                local minTextLevel = AuraBinding.GetMinTextLevel(row)
                Row.ApplyRowFonts(row, appearance)
                Row.PaintPanel(row.bg, appearance)
                Row.PaintBar(row, appearance, minTextLevel)
                local hideCollapsed = false
                if data.collapse then
                    if live then
                        hideCollapsed = row.engineShown == false
                    else
                        hideCollapsed = stack == nil
                    end
                end
                if hideCollapsed then
                    row.frame:Hide()
                else
                    Row.PlaceRow(
                        column,
                        row,
                        previousRow,
                        headerHeight,
                        rowHeight,
                        rowGap,
                        nameWidth,
                        valueWidth,
                        minTextLevel
                    )
                    row.frame:Show()
                    previousRow = row
                    visible = visible + 1
                end
            end
            for rowSlot = #data.members + 1, #column.rows do
                local row = column.rows[rowSlot]
                BindRow(row, nil, nil, false, false, appearance, false)
                row.frame:Hide()
            end
            local bodyHeight = headerHeight + visible * rowHeight + math.max(visible - 1, 0) * rowGap
            column.frame:SetSize(columnWidth, bodyHeight)
            if bodyHeight > maxBody then
                maxBody = bodyHeight
            end
        end
        for slot = populated + 1, #self.columns do
            local column = self.columns[slot]
            column.frame:Hide()
            for _, row in ipairs(column.rows) do
                BindRow(row, nil, nil, false, false, appearance, false)
                row.frame:Hide()
            end
        end
        self:ApplyScale()
        applying = false
        if populated == 0 then
            self.root:SetSize(0, titleHeight)
            return
        end
        self.root:SetSize(populated * columnWidth + (populated - 1) * columnGap, titleHeight + maxBody)
    end

    function instance:Refresh()
        if self.boundMembers then
            self:Apply(self.boundMembers, {
                live = self.liveDisplay,
                enableAuras = self.enableAuras,
                values = self.boundStacks,
            })
            return
        end
        self:ApplyScale()
    end

    instances[instance] = true
    return instance
end

---@param count number
---@param options { groupSize: number|nil }|nil
---@return DebuffMonitorMember[]
function DebuffMonitor.BuildPreviewMembers(count, options)
    options = options or {}
    local groupSize = options.groupSize or DEFAULT_MAX_GROUP_SIZE
    local members = {}
    local size = math.max(0, math.floor(count or 0))
    for index = 1, size do
        members[index] = {
            name = "Player" .. index,
            index = index,
            subgroup = math.ceil(index / groupSize),
            classFile = PREVIEW_CLASSES[((index - 1) % #PREVIEW_CLASSES) + 1],
            unit = "raid" .. index,
        }
    end
    return members
end

---@param members DebuffMonitorMember[]
---@param displayMode string|nil
---@return table<number, number>
function DebuffMonitor.PreviewValues(members, displayMode)
    local values = {}
    displayMode = displayMode or DebuffMonitor.DISPLAY_STACKS
    for _, member in ipairs(members) do
        if displayMode == DebuffMonitor.DISPLAY_DURATION then
            values[member.index] = 4 + (member.index % 12)
        else
            values[member.index] = (member.index - 1) % 10
        end
    end
    return values
end
