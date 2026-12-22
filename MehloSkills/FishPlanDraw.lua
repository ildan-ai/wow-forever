local _, ns = ...

-- Paints the items of FishPlanLayout onto one scroll child. Regions are
-- pooled per draw layer and per use, because a reused texture keeps its file
-- and tint. Borders are plain colour textures so no backdrop template is needed.
local FishPlanDraw = {}
ns.FishPlanDraw = FishPlanDraw

local FONTS = { normal = "GameFontNormal", highlight = "GameFontHighlight", small = "GameFontHighlightSmall" }
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local COLORS = {
    white = { 1, 1, 1 }, grey = { 0.6, 0.6, 0.6 }, gold = { 1, 0.82, 0 }, guide = { 1, 0.82, 0 },
    yours = { 0.50, 0.82, 0.50 }, ref = { 0.62, 0.71, 1 }, unknown = { 1, 0.54, 0.50 }, link = { 0.62, 0.71, 1 },
}
local BORDERS = {
    gold = { 1, 0.82, 0 }, plain = { 0.42, 0.37, 0.29 }, guide = { 0.54, 0.48, 0.31 }, yours = { 0.29, 0.54, 0.29 },
    ref = { 0.35, 0.42, 0.60 }, unknown = { 0.60, 0.29, 0.29 }, hero = { 0.11, 0.10, 0.07 },
    sep = { 0.23, 0.21, 0.18 }, row = { 0.15, 0.13, 0.11 }, ring = { 0.54, 0.48, 0.31 }, inside = { 0.06, 0.05, 0.05 },
}

local function textColor(key, class)
    if key == "class" then
        local api = _G.C_ClassColor
        local c = api and api.GetClassColor and class and api.GetClassColor(class)
        if c and c.r then return c.r, c.g, c.b end
        return 1, 1, 1
    end
    local c = COLORS[key] or COLORS.white
    return c[1], c[2], c[3]
end

local function place(region, host, x, y)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", host.child, "TOPLEFT", x, -y)
    region:Show()
end

-- Next region of a pool, created on first need.
local function take(host, counts, name, layer)
    local pool = host[name]
    if not pool then
        pool = {}
        host[name] = pool
    end
    local n = (counts[name] or 0) + 1
    counts[name] = n
    local region = pool[n]
    if not region then
        if name == "texts" then
            region = host.child:CreateFontString(nil, layer)
        else
            region = host.child:CreateTexture(nil, layer)
        end
        pool[n] = region
    end
    return region
end

local function solid(host, counts, name, layer, key, x, y, w, h)
    local tex = take(host, counts, name, layer)
    local c = BORDERS[key] or BORDERS.plain
    tex:SetColorTexture(c[1], c[2], c[3], 1)
    tex:SetSize(w, h)
    place(tex, host, x, y)
end

local function disc(host, counts, sublevel, key, x, y, size)
    local tex = take(host, counts, "circles", "ARTWORK")
    local c = BORDERS[key]
    tex:SetTexture(CIRCLE)
    tex:SetVertexColor(c[1], c[2], c[3])
    tex:SetDrawLayer("ARTWORK", sublevel)
    tex:SetSize(size, size)
    place(tex, host, x, y)
end

local function ensureLink(host, onClick)
    if host.link then return host.link end
    local button = _G.CreateFrame("Button", nil, host.child)
    button:RegisterForClicks("LeftButtonUp")
    button:SetScript("OnClick", onClick)
    button.label = button:CreateFontString(nil, "OVERLAY")
    button.label:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    button.line = button:CreateTexture(nil, "ARTWORK")
    button.line:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 0, 0)
    host.link = button
    return button
end

function FishPlanDraw.Draw(host, items, onClick)
    local counts = {}
    local hasLink = false
    for _, item in ipairs(items) do
        if item.type == "text" then
            local fs = take(host, counts, "texts", "OVERLAY")
            fs.item = item
            fs:SetFontObject(FONTS[item.font] or FONTS.highlight)
            fs:SetTextColor(textColor(item.color, item.class))
            -- Lines arrive wrapped, so the width stays automatic and nothing truncates.
            fs:SetWidth(0)
            fs:SetWordWrap(false)
            fs:SetText(item.text)
            place(fs, host, item.x, item.y)
        elseif item.type == "box" then
            if item.fill then
                solid(host, counts, "fills", "BACKGROUND", item.fill, item.x, item.y, item.w, item.h)
            end
            local t = item.thick or 1
            solid(host, counts, "edges", "BORDER", item.border, item.x, item.y, item.w, t)
            solid(host, counts, "edges", "BORDER", item.border, item.x, item.y + item.h - t, item.w, t)
            solid(host, counts, "edges", "BORDER", item.border, item.x, item.y, t, item.h)
            solid(host, counts, "edges", "BORDER", item.border, item.x + item.w - t, item.y, t, item.h)
        elseif item.type == "rule" then
            solid(host, counts, "edges", "BORDER", item.shade, item.x, item.y, item.w, 1)
        elseif item.type == "icon" then
            local tex = take(host, counts, "icons", "ARTWORK")
            tex:SetTexture(item.texture)
            tex:SetSize(item.w, item.h)
            place(tex, host, item.x, item.y)
        elseif item.type == "circle" then
            disc(host, counts, 1, "ring", item.x, item.y, 18)
            disc(host, counts, 2, "inside", item.x + 1, item.y + 1, 16)
        elseif item.type == "link" then
            hasLink = true
            local button = ensureLink(host, onClick)
            button:SetSize(item.w, item.h)
            button.label:SetFontObject(FONTS.highlight)
            button.label:SetTextColor(textColor("link"))
            button.label:SetText(item.text)
            local c = COLORS.link
            button.line:SetColorTexture(c[1], c[2], c[3], 1)
            button.line:SetSize(item.w, 1)
            place(button, host, item.x, item.y)
        end
    end
    for _, name in ipairs({ "texts", "fills", "edges", "icons", "circles" }) do
        local pool = host[name] or {}
        for i = (counts[name] or 0) + 1, #pool do
            pool[i]:Hide()
        end
    end
    if not hasLink and host.link then host.link:Hide() end
end

return FishPlanDraw