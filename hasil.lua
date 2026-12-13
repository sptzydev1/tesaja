-- ==== SCRIPT IMPORT & EXPORT by ikyy PAKE INI

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local ALLOWED_PLACE_ID = 0
if ALLOWED_PLACE_ID ~= 0 and game.PlaceId ~= ALLOWED_PLACE_ID then
    warn("[IKYY Importer] PlaceId tidak diizinkan: " .. tostring(game.PlaceId))
    return
end

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService       = game:GetService("HttpService")
local InsertService     = game:GetService("InsertService")
local CollectionService = game:GetService("CollectionService")
local CoreGui           = game:GetService("CoreGui")
local TweenService      = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

local CoreDest = (pcall(function() return CoreGui.Name end) and CoreGui)
    or LocalPlayer:WaitForChild("PlayerGui")
local VERSION = "v20.0"

_G.MA_IMPORTER_SOURCES = _G.MA_IMPORTER_SOURCES or {}

-- ════════════════════════════════
--   PALETTE (White & Soft Gray — IKYY Style)
-- ════════════════════════════════
local C = {
    bg0        = Color3.fromRGB(255, 255, 255),
    bg1        = Color3.fromRGB(250, 250, 252),
    bg2        = Color3.fromRGB(244, 244, 247),
    bg3        = Color3.fromRGB(238, 238, 242),
    bg4        = Color3.fromRGB(230, 230, 236),
    border     = Color3.fromRGB(215, 215, 222),
    borderHi   = Color3.fromRGB(190, 190, 200),
    borderGlow = Color3.fromRGB(220, 220, 228),
    btnWhite   = Color3.fromRGB(242, 242, 246),
    btnWhiteH  = Color3.fromRGB(228, 228, 235),
    txt0       = Color3.fromRGB(15,  15,  15),
    txt1       = Color3.fromRGB(25,  25,  25),
    txt2       = Color3.fromRGB(55,  55,  55),
    txt3       = Color3.fromRGB(90,  90,  90),
    hiWhite    = Color3.fromRGB(255, 255, 255),
    ok         = Color3.fromRGB(20,  120, 70),
    warn       = Color3.fromRGB(140, 95,  10),
}

local totalLoaded = 0
local totalExported = 0

-- ════════════════════════════════
--   RBXM PARSER
-- ════════════════════════════════
local function Buffer(str, allowOverflows)
    local S = {
        Offset = 0,
        Source = str or "",
        Length = #(str or ""),
        AllowOverflows = (allowOverflows == nil) and true or allowOverflows,
    }

    function S:read(len, shift)
        len = len or 1
        shift = (shift == nil) and true or shift
        if len <= 0 then return "" end
        local d = string.sub(self.Source, self.Offset + 1, self.Offset + len)
        if shift then self:seek(len) end
        return d
    end

    function S:seek(len)
        self.Offset = math.clamp(self.Offset + (len or 0), 0, self.Length)
    end

    function S:readNumber(fmt, shift)
        fmt = fmt or "I1"
        local sz = string.packsize(fmt)
        local c = self:read(sz, shift)
        if #c < sz then return 0 end
        return string.unpack(fmt, c)
    end

    function S:append(s)
        self.Source = self.Source .. s
        self.Length = #self.Source
    end

    function S:toEnd()
        self.Offset = self.Length
    end

    return S
end

local function transformInt(x)
    return (x % 2 == 0) and (x / 2) or (-(x + 1) / 2)
end

local function rbxF32(x)
    x = bit32.rrotate(x, 1)
    return string.unpack(">f", string.pack(">I4", x))
end

local basicTypes = {}

function basicTypes.String(b)
    local len = b:readNumber("<I4")
    if len <= 0 then return "" end
    return b:read(len)
end

function basicTypes.Int32(b)
    return transformInt(b:readNumber(">I4"))
end

function basicTypes.Int64(b)
    return transformInt(b:readNumber(">I8"))
end

function basicTypes.Float32(b)
    return rbxF32(b:readNumber(">I4"))
end

function basicTypes.Float64(b)
    return b:readNumber("<d")
end

function basicTypes.InterleaveArrayWithSize(b, count, sizeof)
    if count < 0 then return Buffer("", false) end
    local stream = b:read(count * sizeof)
    local out = table.create(count)
    for i = 1, count do
        local chunk = table.create(sizeof)
        for s = 0, sizeof - 1 do
            local bp = i + (count * s)
            chunk[s + 1] = string.sub(stream, bp, bp)
        end
        out[i] = table.concat(chunk)
    end
    return Buffer(table.concat(out), false)
end

function basicTypes.Int32Array(b, count)
    if count < 1 then return {} end
    local o = table.create(count)
    local s = basicTypes.InterleaveArrayWithSize(b, count, 4)
    for i = 1, count do o[i] = basicTypes.Int32(s) end
    return o
end

function basicTypes.Int64Array(b, count)
    if count < 1 then return {} end
    local o = table.create(count)
    local s = basicTypes.InterleaveArrayWithSize(b, count, 8)
    for i = 1, count do o[i] = basicTypes.Int64(s) end
    return o
end

function basicTypes.RbxF32Array(b, count)
    if count < 1 then return {} end
    local o = table.create(count)
    local s = basicTypes.InterleaveArrayWithSize(b, count, 4)
    for i = 1, count do o[i] = basicTypes.Float32(s) end
    return o
end

function basicTypes.RefArray(b, count)
    if count < 1 then return {} end
    local o = table.create(count)
    local refs = basicTypes.Int32Array(b, count)
    local last = 0
    for i = 1, count do
        local r = last + (refs[i] or 0)
        o[i] = r
        last = r
    end
    return o
end

local function lz4(data)
    local is = Buffer(data, false)
    local compLen = string.unpack("<I4", is:read(4))
    local decLen = string.unpack("<I4", is:read(4))
    local reserved = string.unpack("<I4", is:read(4))
    if reserved ~= 0 then error("not lz4") end
    if compLen == 0 then return is:read(decLen) end

    local out = {}
    local outLen = 0

    while outLen < decLen and is.Offset < is.Length do
        local tokenByte = is:read(1)
        if #tokenByte == 0 then break end
        local token = string.byte(tokenByte)
        local litLen = bit32.rshift(token, 4)
        local matLen = bit32.band(token, 15) + 4

        if litLen >= 15 then
            repeat
                local nbByte = is:read(1)
                if #nbByte == 0 then break end
                local nb = string.byte(nbByte)
                litLen = litLen + nb
            until nb ~= 0xFF
        end

        if litLen > 0 then
            local lit = is:read(litLen)
            for i = 1, #lit do
                outLen = outLen + 1
                out[outLen] = string.sub(lit, i, i)
            end
        end

        if outLen >= decLen or is.Offset + 2 > is.Length then break end

        local offset = string.unpack("<I2", is:read(2))
        if matLen >= 19 then
            repeat
                local nbByte = is:read(1)
                if #nbByte == 0 then break end
                local nb = string.byte(nbByte)
                matLen = matLen + nb
            until nb ~= 0xFF
        end

        local startIdx = outLen - offset + 1
        for i = 0, matLen - 1 do
            if outLen >= decLen then break end
            local srcChar = out[startIdx + (i % offset)]
            if srcChar then
                outLen = outLen + 1
                out[outLen] = srcChar
            end
        end
    end

    return table.concat(out)
end

local function b64encode(str)
    local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local out = {}
    for i = 1, #str, 3 do
        local b0, b1, b2 = string.byte(str, i, i + 2)
        local b = bit32.lshift(b0 or 0, 16) + bit32.lshift(b1 or 0, 8) + (b2 or 0)
        table.insert(out, chars:sub(bit32.extract(b, 18, 6) + 1, bit32.extract(b, 18, 6) + 1))
        table.insert(out, chars:sub(bit32.extract(b, 12, 6) + 1, bit32.extract(b, 12, 6) + 1))
        table.insert(out, b1 and chars:sub(bit32.extract(b, 6, 6) + 1, bit32.extract(b, 6, 6) + 1) or "=")
        table.insert(out, b2 and chars:sub(bit32.band(b, 63) + 1, bit32.band(b, 63) + 1) or "=")
    end
    return table.concat(out)
end

local function zstd(stream)
    local z = b64encode(stream)
    local json = '{"m":null,"t":"buffer","zbase64":"' .. z .. '"}'
    return buffer.tostring(HttpService:JSONDecode(json))
end

local function parseRBXMForSources(data)
    local sources = {}
    local rb = Buffer(data, false)
    if rb:read(8) ~= "<roblox!" or rb:read(6) ~= string.char(137, 255, 13, 10, 26, 10) then
        return sources, "Invalid header"
    end
    if rb:read(2) ~= (string.char(0) .. string.char(0)) then
        return sources, "Invalid version"
    end

    rb:readNumber("<i4")
    rb:readNumber("<i4")
    if rb:read(8) ~= string.char(0, 0, 0, 0, 0, 0, 0, 0) then
        return sources, "Invalid reserved header"
    end

    local classRefs, virtualInstances, chunkInfo = {}, {}, {}
    local _EC = "END" .. string.char(0)
    local valid = {
        [_EC] = true, ["INST"] = true, ["META"] = true,
        ["PRNT"] = true, ["PROP"] = true, ["SIGN"] = true, ["SSTR"] = true,
    }
    for k in pairs(valid) do chunkInfo[k] = {} end

    local last_chunk
    repeat
        local header = rb:read(4)
        if not valid[header] then return sources, "Invalid chunk" end
        local chunk = { Header = header }
        local lz4Header = rb:read(16, false)
        local compressed = string.unpack("<I4", string.sub(lz4Header, 1, 4))
        local decompressed = string.unpack("<I4", string.sub(lz4Header, 5, 8))
        local zstd_check = string.sub(lz4Header, 13, 16)
        local dataChunk

        if compressed == 0 then
            dataChunk = rb:read(decompressed + 12)
        else
            if zstd_check == string.char(40, 181, 47, 253) then
                rb:seek(12)
                dataChunk = zstd(rb:read(compressed))
            else
                dataChunk = lz4(rb:read(compressed + 12))
            end
        end

        chunk.Data = Buffer(dataChunk, false)
        table.insert(chunkInfo[header], chunk)
        last_chunk = chunk
    until last_chunk and last_chunk.Header == _EC

    for _, chunk in ipairs(chunkInfo["INST"] or {}) do
        local buf = chunk.Data
        local classID = buf:readNumber("<I4")
        local className = basicTypes.String(buf)
        if buf:read(1) == "\1" then return sources, "Contains services" end
        local count = buf:readNumber("<I4")
        local refs = basicTypes.RefArray(buf, count)
        classRefs[classID] = { Name = className, Sizeof = count, Refs = refs }
        for _, ref in ipairs(refs) do
            virtualInstances[ref] = {
                ClassId = classID,
                ClassName = className,
                Ref = ref,
                Properties = {},
                Children = {},
            }
        end
    end

    for _, chunk in ipairs(chunkInfo["PROP"] or {}) do
        local buf = chunk.Data
        local classID = buf:readNumber("<I4")
        local classref = classRefs[classID]
        if classref then
            local refs = classref.Refs
            local sizeof = classref.Sizeof
            local name = basicTypes.String(buf)
            if string.byte(buf:read(1, false) or "\0") == 0x1E then buf:seek(1) end
            local typeByte = buf:read(1)
            if #typeByte > 0 then
                local typeID = string.byte(typeByte)
                local props = {}
                if typeID == 0x01 or typeID == 0x1D then
                    for i = 1, sizeof do props[i] = basicTypes.String(buf) end
                elseif typeID == 0x02 then
                    for i = 1, sizeof do props[i] = (buf:read(1) ~= string.char(0)) end
                elseif typeID == 0x03 then
                    props = basicTypes.Int32Array(buf, sizeof)
                elseif typeID == 0x04 then
                    props = basicTypes.RbxF32Array(buf, sizeof)
                elseif typeID == 0x05 then
                    for i = 1, sizeof do props[i] = basicTypes.Float64(buf) end
                elseif typeID == 0x13 then
                    props = basicTypes.RefArray(buf, sizeof)
                end

                if name == "Source" or name == "ContentText" or name == "Name" then
                    for i, v in ipairs(refs) do
                        if virtualInstances[v] and props[i] ~= nil then
                            virtualInstances[v].Properties[name] = props[i]
                        end
                    end
                end
            end
        end
    end

    for _, chunk in ipairs(chunkInfo["PRNT"] or {}) do
        local buf = chunk.Data
        if buf:read(1) == string.char(0) then
            local count = buf:readNumber("<I4")
            local cr = basicTypes.RefArray(buf, count)
            local pr = basicTypes.RefArray(buf, count)
            for i = 1, count do
                local child = virtualInstances[cr[i]]
                local parent = virtualInstances[pr[i]]
                if child and parent then table.insert(parent.Children, child) end
            end
        end
    end

    local hasParentSet = {}
    for _, inst in pairs(virtualInstances) do
        for _, child in ipairs(inst.Children or {}) do
            hasParentSet[child.Ref] = true
        end
    end

    local function buildSourceMap(node, path)
        local src = node.Properties["Source"] or node.Properties["ContentText"]
        if type(src) == "string" and #src > 0 then
            sources[path] = src
        end
        for _, child in ipairs(node.Children or {}) do
            local childName = child.Properties["Name"] or "unnamed"
            buildSourceMap(child, path .. "." .. child.ClassName .. ":" .. childName)
        end
    end

    for _, inst in pairs(virtualInstances) do
        if not hasParentSet[inst.Ref] then
            local rootName = inst.Properties["Name"] or "root"
            buildSourceMap(inst, inst.ClassName .. ":" .. rootName)
        end
    end

    return sources, nil
end

-- ════════════════════════════════
--   STUDIO LITE INTEGRATION
-- ════════════════════════════════
local slFolder    = ReplicatedStorage:FindFirstChild("StudioLiteFolder")
local serverFuncs = slFolder and slFolder:FindFirstChild("ServerFunctions")

local function triggerServerLoad(idStr)
    if not serverFuncs or not idStr or idStr == "" then return end
    local id = tostring(idStr):match("%d+")
    if id then
        pcall(function()
            serverFuncs:InvokeServer("LoadMeshToRuntimeMeshes", tonumber(id))
        end)
    end
end

local SL_CACHE = {}

local function injectStudioLiteUI(scr, sourceMap)
    if not scr or not scr:IsA("LuaSourceContainer") then return end
    local path = scr.ClassName .. ":" .. scr.Name
    local realSource = sourceMap and sourceMap[path]
    if not realSource then
        pcall(function() realSource = scr.Source end)
    end

    if type(realSource) == "string" and #realSource > 0 then
        local _np = string.char(0)
        realSource = realSource:gsub(_np .. "*$", "")
    else
        realSource = "-- [IKYY Importer] Source tidak ditemukan."
    end

    _G.MA_IMPORTER_SOURCES[scr] = realSource
    local UI_TEXT = realSource
    if #UI_TEXT > 150000 then
        UI_TEXT = "-- [IKYY Importer] Source terlalu panjang.\n\n"
            .. string.sub(UI_TEXT, 1, 150000)
            .. "\n\n... [TERPOTONG]"
    end

    local existingTB = scr:FindFirstChild("SL_CodeTextBox")
    if existingTB then
        pcall(function() existingTB.Text = UI_TEXT end)
        if scr.ClassName == "ModuleScript" then
            local ro = scr:FindFirstChild("SL_1ReadOnly")
            if ro then
                pcall(function()
                    ro.ContentText = UI_TEXT
                    ro.Text = UI_TEXT
                end)
            end
        end
        return
    end

    if not serverFuncs then return end
    local map = {
        Script = "InsertScriptScript",
        LocalScript = "InsertLocalScriptLocalScript",
        ModuleScript = "InsertModuleScriptModuleScript",
    }
    local assetName = map[scr.ClassName]
    if not assetName then return end

    if not SL_CACHE[assetName] then
        pcall(function()
            serverFuncs:InvokeServer("LoadAssetToPlayerGui", assetName)
            local guiF = LocalPlayer:WaitForChild("PlayerGui"):WaitForChild(assetName, 3)
            if guiF then
                SL_CACHE[assetName] = {}
                for _, c in ipairs(guiF:GetChildren()) do
                    table.insert(SL_CACHE[assetName], c:Clone())
                end
                serverFuncs:InvokeServer("ClearAssetFromPlayerGui", assetName)
            end
        end)
    end

    if not SL_CACHE[assetName] then return end
    pcall(function()
        for _, c in ipairs(SL_CACHE[assetName]) do
            c:Clone().Parent = scr
        end
        local tb = scr:FindFirstChild("SL_CodeTextBox")
        if tb then
            tb.Text = UI_TEXT
            if scr.ClassName == "ModuleScript" then
                local ro = scr:FindFirstChild("SL_1ReadOnly")
                if ro then
                    ro.ContentText = UI_TEXT
                    ro.Text = UI_TEXT
                end
            end
        end
    end)
end

local function injectAllScripts(root, sourceMap)
    if not root then return 0 end
    local list = {}
    if root:IsA("LuaSourceContainer") then table.insert(list, root) end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("LuaSourceContainer") then table.insert(list, d) end
    end
    local count = 0
    for _, s in ipairs(list) do
        pcall(injectStudioLiteUI, s, sourceMap)
        count += 1
        task.wait(0.02)
    end
    return count
end

local function ApplyStudioLiteProperties(obj)
    if not obj then return end
    pcall(function()
        if obj:IsA("BasePart") then
            local oa, oc = obj.Anchored, obj.CanCollide
            obj.Anchored = true
            if obj:GetAttribute("SL_Anchored") == nil then obj:SetAttribute("SL_Anchored", oa) end
            if obj:GetAttribute("SL_CanCollide") == nil then obj:SetAttribute("SL_CanCollide", oc) end
        end
    end)
    for _, child in ipairs(obj:GetChildren()) do
        ApplyStudioLiteProperties(child)
    end
end

local function LoadAssetsToSLServer(obj)
    if not obj then return end
    local function scan(node)
        pcall(function()
            if node:IsA("MeshPart") then
                triggerServerLoad(node.MeshId)
                triggerServerLoad(node.TextureID)
            elseif node:IsA("Decal") or node:IsA("Texture") then
                triggerServerLoad(node.Texture)
            elseif node:IsA("SpecialMesh") then
                triggerServerLoad(node.MeshId)
                triggerServerLoad(node.TextureId)
            elseif node:IsA("Clothing") or node:IsA("ShirtGraphic") then
                local prop = (node.ClassName == "ShirtGraphic") and node.Graphic or node[node.ClassName .. "Template"]
                triggerServerLoad(prop)
            elseif node:IsA("UnionOperation") or node:IsA("PartOperation") then
                triggerServerLoad(node.AssetId)
            end
        end)
        for _, child in ipairs(node:GetChildren()) do
            scan(child)
        end
    end
    scan(obj)
end

local SVC_MAP = {
    Workspace = workspace,
    ReplicatedStorage = ReplicatedStorage,
    ReplicatedFirst = game:GetService("ReplicatedFirst"),
    StarterGui = game:GetService("StarterGui"),
    StarterPack = game:GetService("StarterPack"),
    StarterPlayer = game:GetService("StarterPlayer"),
    Lighting = game:GetService("Lighting"),
    SoundService = game:GetService("SoundService"),
    ServerScriptService = _G.sss or ReplicatedStorage,
    ServerStorage = _G.ss or ReplicatedStorage,
    Teams = ReplicatedStorage,
    Chat = ReplicatedStorage,
}

local function insertObjects(objects, isRbxl, sourceMap)
    local count = 0
    for _, obj in ipairs(objects) do
        pcall(function()
            local target = (isRbxl and (SVC_MAP[obj.ClassName] or SVC_MAP[obj.Name])) or workspace
            if target == workspace and obj:IsA("Service") then
                target = ReplicatedStorage
            end
            if isRbxl and target ~= workspace then
                for _, ch in ipairs(obj:GetChildren()) do
                    pcall(function()
                        ch.Parent = target
                        injectAllScripts(ch, sourceMap)
                        ApplyStudioLiteProperties(ch)
                        LoadAssetsToSLServer(ch)
                        count += 1
                    end)
                    task.wait(0.01)
                end
            else
                obj.Parent = target
                injectAllScripts(obj, sourceMap)
                ApplyStudioLiteProperties(obj)
                LoadAssetsToSLServer(obj)
                count += 1
            end
        end)
    end
    return count
end

local function safeReadFile(p)
    if type(readfile) ~= "function" then return nil end
    local ok, d = pcall(readfile, p)
    return (ok and type(d) == "string") and d or nil
end

local function decodePropValue(entry)
    if type(entry) ~= "table" then return nil end
    local t = entry.type
    local v = entry.value
    if t == "nil" then return nil
    elseif t == "boolean" or t == "string" then return v
    elseif t == "number" then return tonumber(v) or 0
    elseif t == "Vector3" and type(v) == "table" then
        return Vector3.new(v[1] or 0, v[2] or 0, v[3] or 0)
    elseif t == "Vector2" and type(v) == "table" then
        return Vector2.new(v[1] or 0, v[2] or 0)
    elseif t == "CFrame" and type(v) == "table" then
        return CFrame.new(table.unpack(v))
    elseif t == "Color3" and type(v) == "table" then
        return Color3.new(v[1] or 0, v[2] or 0, v[3] or 0)
    elseif t == "BrickColor" then
        local ok, bc = pcall(BrickColor.new, tonumber(v) or 194)
        return ok and bc or nil
    elseif t == "UDim" and type(v) == "table" then
        return UDim.new(v[1] or 0, v[2] or 0)
    elseif t == "UDim2" and type(v) == "table" then
        return UDim2.new(v[1] or 0, v[2] or 0, v[3] or 0, v[4] or 0)
    elseif t == "NumberRange" and type(v) == "table" then
        local ok, nr = pcall(NumberRange.new, v[1] or 0, v[2] or 0)
        return ok and nr or nil
    elseif t == "NumberSequence" and type(v) == "table" then
        local kps = {}
        for _, kp in ipairs(v) do
            kps[#kps + 1] = NumberSequenceKeypoint.new(kp[1] or 0, kp[2] or 0, kp[3] or 0)
        end
        local ok, ns = pcall(NumberSequence.new, kps)
        return ok and ns or nil
    elseif t == "ColorSequence" and type(v) == "table" then
        local kps = {}
        for _, kp in ipairs(v) do
            kps[#kps + 1] = ColorSequenceKeypoint.new(kp[1] or 0, Color3.new(kp[2] or 1, kp[3] or 1, kp[4] or 1))
        end
        local ok, cs = pcall(ColorSequence.new, kps)
        return ok and cs or nil
    elseif t == "EnumItem" then
        if entry.enumType and Enum[tostring(entry.enumType):gsub("^Enum%.", "")] then
            local et = Enum[tostring(entry.enumType):gsub("^Enum%.", "")]
            for _, item in ipairs(et:GetEnumItems()) do
                if item.Value == v or item.Name == entry.name then
                    return item
                end
            end
        end
    end
    return nil
end

local function buildFromJsonNode(node, parentInst, stats, sourceMap)
    if type(node) ~= "table" then return nil end
    local okNew, inst = pcall(Instance.new, tostring(node.className or "Folder"))
    if not okNew or not inst then
        inst = Instance.new("Folder")
    end

    if type(node.props) == "table" then
        for pName, pSpec in pairs(node.props) do
            local decoded = decodePropValue(pSpec)
            if decoded ~= nil then
                pcall(function() inst[pName] = decoded end)
            end
        end
    end
    if node.name and inst.Name ~= tostring(node.name) then
        pcall(function() inst.Name = tostring(node.name) end)
    end

    if type(node.attributes) == "table" then
        for aKey, aSpec in pairs(node.attributes) do
            local decoded = decodePropValue(aSpec)
            if decoded ~= nil then
                pcall(function() inst:SetAttribute(aKey, decoded) end)
            end
        end
    end

    if type(node.tags) == "table" then
        for _, tagName in ipairs(node.tags) do
            pcall(function() CollectionService:AddTag(inst, tostring(tagName)) end)
        end
    end

    if inst:IsA("LuaSourceContainer") and node.props and type(node.props.Source) == "table" and type(node.props.Source.value) == "string" then
        _G.MA_IMPORTER_SOURCES[inst] = node.props.Source.value
        if sourceMap then
            sourceMap[inst.ClassName .. ":" .. inst.Name] = node.props.Source.value
        end
    end

    stats.count += 1
    if stats.count % 120 == 0 then task.wait() end

    if type(node.children) == "table" then
        for _, childNode in ipairs(node.children) do
            buildFromJsonNode(childNode, inst, stats, sourceMap)
        end
    end

    if parentInst then
        pcall(function() inst.Parent = parentInst end)
    end
    return inst
end

local function loadJsonExport(data, fileInfo)
    local okDec, decoded = pcall(function() return HttpService:JSONDecode(data) end)
    if not okDec or type(decoded) ~= "table" or type(decoded.tree) ~= "table" then
        return false, "JSON export tidak valid"
    end

    local container = Instance.new("Folder")
    container.Name = tostring(decoded.folderName or fileInfo.name:gsub("%.json$", ""))
    local stats = { count = 0 }
    local sourceMap = {}

    if type(decoded.tree.children) == "table" then
        for _, chNode in ipairs(decoded.tree.children) do
            buildFromJsonNode(chNode, container, stats, sourceMap)
        end
    end

    insertObjects({ container }, false, sourceMap)
    return true, stats.count .. " object(s) loaded from JSON"
end

local function loadFile(fileInfo)
    local isRbxl = fileInfo.ftype == "RBXL"
    local isJson = fileInfo.ftype == "JSON"
    local data = safeReadFile(fileInfo.path)
    if not data or #data == 0 then
        return false, "readfile gagal"
    end

    if isJson then
        return loadJsonExport(data, fileInfo)
    end

    local sourceMap = {}
    if not isRbxl then
        local ok, sources = pcall(parseRBXMForSources, data)
        if ok and type(sources) == "table" then sourceMap = sources end
    end

    if isRbxl then
        if type(getcustomasset) == "function" then
            local ok1, aid = pcall(getcustomasset, fileInfo.path)
            if ok1 and aid then
                local ok2, objs = pcall(function() return game:GetObjects(aid) end)
                if ok2 and objs and #objs > 0 then
                    return true, insertObjects(objs, isRbxl, sourceMap) .. " object(s) loaded from RBXL"
                end
            end
        end

        local ok3, o3 = pcall(function() return game:GetObjects("rbxasset://" .. fileInfo.path) end)
        if ok3 and o3 and #o3 > 0 then
            return true, insertObjects(o3, isRbxl, sourceMap) .. " object(s) loaded from RBXL"
        end

        if InsertService then
            local assetId = fileInfo.path:match("%d+")
            if assetId then
                local ok4, obj = pcall(function() return InsertService:LoadAsset(tonumber(assetId)) end)
                if ok4 and obj then
                    return true, insertObjects({ obj }, isRbxl, sourceMap) .. " object(s) loaded from RBXL"
                end
            end
        end

        return false, "RBXL gagal dimuat di executor ini"
    end

    if type(getcustomasset) == "function" then
        local ok1, aid = pcall(getcustomasset, fileInfo.path)
        if ok1 and aid then
            local ok2, objs = pcall(function() return game:GetObjects(aid) end)
            if ok2 and objs and #objs > 0 then
                return true, insertObjects(objs, isRbxl, sourceMap) .. " object(s) loaded"
            end
        end
    end

    local ok3, o3 = pcall(function() return game:GetObjects("rbxasset://" .. fileInfo.path) end)
    if ok3 and o3 and #o3 > 0 then
        return true, insertObjects(o3, isRbxl, sourceMap) .. " object(s) loaded"
    end

    return false, "Semua metode load gagal"
end

-- ════════════════════════════════
--   MAP EXPORTER (JSON + writefile)
-- ════════════════════════════════
local EXPORT_DIRS = {
    "IKYY_Exports",
    "ZADataStorage/Copy Map",
    "workspace/IKYY_Exports",
}

local function sanitizeFileName(name)
    local s = tostring(name or "MapExport")
    s = s:gsub("[<>:\"/\\|%?%*]", "_"):gsub("[%c]", "_"):gsub("%s+$", "")
    if s == "" then s = "MapExport" end
    if #s > 70 then s = s:sub(1, 70) end
    return s
end

local function ensureExportDir()
    if type(isfolder) ~= "function" or type(makefolder) ~= "function" then
        return nil, "isfolder/makefolder tidak tersedia"
    end
    for _, dir in ipairs(EXPORT_DIRS) do
        local clean = dir:gsub("\\", "/"):gsub("/+$", "")
        local okEx, ex = pcall(isfolder, clean)
        if okEx and ex == true then
            return clean
        end
        local cur = ""
        for part in clean:gmatch("[^/]+") do
            cur = (cur == "" and part) or (cur .. "/" .. part)
            local okP, hasP = pcall(isfolder, cur)
            if not okP or hasP ~= true then
                pcall(makefolder, cur)
            end
        end
        local okAfter, afterEx = pcall(isfolder, clean)
        if okAfter and afterEx == true then
            return clean
        end
    end
    return nil, "Gagal menyiapkan folder export"
end

local function encodePropValue(val)
    local t = typeof(val)
    if t == "nil" or t == "boolean" or t == "string" then
        return { type = t, value = val }
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return { type = "number", value = 0 }
        end
        return { type = "number", value = val }
    elseif t == "Vector3" then
        return { type = "Vector3", value = { val.X, val.Y, val.Z } }
    elseif t == "Vector2" then
        return { type = "Vector2", value = { val.X, val.Y } }
    elseif t == "CFrame" then
        return { type = "CFrame", value = { val:GetComponents() } }
    elseif t == "Color3" then
        return { type = "Color3", value = { val.R, val.G, val.B } }
    elseif t == "BrickColor" then
        return { type = "BrickColor", value = val.Number }
    elseif t == "UDim" then
        return { type = "UDim", value = { val.Scale, val.Offset } }
    elseif t == "UDim2" then
        return { type = "UDim2", value = { val.X.Scale, val.X.Offset, val.Y.Scale, val.Y.Offset } }
    elseif t == "NumberRange" then
        return { type = "NumberRange", value = { val.Min, val.Max } }
    elseif t == "NumberSequence" then
        local kps = {}
        for _, kp in ipairs(val.Keypoints) do
            kps[#kps + 1] = { kp.Time, kp.Value, kp.Envelope }
        end
        return { type = "NumberSequence", value = kps }
    elseif t == "ColorSequence" then
        local kps = {}
        for _, kp in ipairs(val.Keypoints) do
            kps[#kps + 1] = { kp.Time, kp.Value.R, kp.Value.G, kp.Value.B }
        end
        return { type = "ColorSequence", value = kps }
    elseif t == "EnumItem" then
        return { type = "EnumItem", enumType = tostring(val.EnumType), value = val.Value, name = val.Name }
    end
    return nil
end

local EXPORT_PROPS = {
    "Name", "Anchored", "CanCollide", "CanTouch", "CanQuery", "Transparency",
    "Reflectance", "Material", "MaterialVariant", "Color", "Size", "CFrame",
    "Shape", "CastShadow", "Massless", "Position", "Orientation",
    "Text", "TextScaled", "TextColor3", "BackgroundColor3", "BackgroundTransparency",
    "Image", "ImageColor3", "Value", "SoundId", "Volume", "PlaybackSpeed", "Looped",
}

local function collectExportProps(inst)
    local out = {}
    for _, pName in ipairs(EXPORT_PROPS) do
        local ok, v = pcall(function() return inst[pName] end)
        if ok then
            local enc = encodePropValue(v)
            if enc then out[pName] = enc end
        end
    end
    if inst:IsA("LuaSourceContainer") then
        local src = _G.MA_IMPORTER_SOURCES[inst]
        if not src then
            pcall(function() src = inst.Source end)
        end
        if type(src) == "string" then
            out.Source = { type = "string", value = src }
        end
    end
    return out
end

local function serializeInstanceTree(inst, stats, onStep)
    stats.nodes += 1
    if stats.nodes % 120 == 0 then
        if onStep then pcall(onStep, stats.nodes) end
        task.wait()
    end

    local attrs = {}
    local okA, rawA = pcall(function() return inst:GetAttributes() end)
    if okA and type(rawA) == "table" then
        for k, v in pairs(rawA) do
            local enc = encodePropValue(v)
            if enc then attrs[tostring(k)] = enc end
        end
    end

    local tags = {}
    local okT, rawT = pcall(function() return CollectionService:GetTags(inst) end)
    if okT and type(rawT) == "table" then
        for _, tg in ipairs(rawT) do tags[#tags + 1] = tostring(tg) end
    end

    local childrenOut = {}
    local okC, kids = pcall(function() return inst:GetChildren() end)
    if okC and type(kids) == "table" then
        for _, child in ipairs(kids) do
            if not tostring(child.Name):match("^SL_") then
                childrenOut[#childrenOut + 1] = serializeInstanceTree(child, stats, onStep)
            end
        end
    end

    return {
        name = inst.Name,
        className = inst.ClassName,
        props = collectExportProps(inst),
        attributes = attrs,
        tags = tags,
        children = childrenOut,
    }
end

local function exportTargetToFile(targetInst, customName, onProgress)
    if type(writefile) ~= "function" then
        return false, "API writefile tidak tersedia di executor"
    end
    if typeof(targetInst) ~= "Instance" then
        return false, "Target objek tidak valid"
    end

    local dir, dirErr = ensureExportDir()
    if not dir then
        return false, dirErr or "Folder export gagal"
    end

    if onProgress then pcall(onProgress, 0.25, "SERIALIZING...") end
    local stats = { nodes = 0 }
    local tree = serializeInstanceTree(targetInst, stats, function(n)
        if onProgress then
            pcall(onProgress, 0.65, "EXPORTING (" .. tostring(n) .. ")...")
        end
    end)

    if onProgress then pcall(onProgress, 0.85, "ENCODING JSON...") end
    local payload = {
        exportedBy = "ikyy | @sptzyy",
        version = VERSION,
        placeId = game.PlaceId,
        placeName = game.Name,
        folderName = targetInst.Name,
        exportedAt = os.time(),
        totalObjects = stats.nodes,
        tree = tree,
    }

    local okJson, jsonStr = pcall(function()
        return HttpService:JSONEncode(payload)
    end)
    if not okJson or type(jsonStr) ~= "string" then
        return false, "Gagal JSONEncode: " .. tostring(jsonStr)
    end

    local base = sanitizeFileName((customName ~= "" and customName) or (targetInst.Name .. "_" .. tostring(game.PlaceId)))
    local outPath = dir .. "/" .. base .. ".json"
    if type(isfile) == "function" then
        local okEx, ex = pcall(isfile, outPath)
        if okEx and ex == true then
            for i = 2, 9999 do
                local cand = dir .. "/" .. base .. "_" .. i .. ".json"
                local okC, hasC = pcall(isfile, cand)
                if not (okC and hasC == true) then
                    outPath = cand
                    break
                end
            end
        end
    end

    local okW, wErr = pcall(writefile, outPath, jsonStr)
    if not okW then
        return false, "Gagal writefile: " .. tostring(wErr)
    end

    return true, "Exported " .. stats.nodes .. " obj -> " .. base .. ".json", outPath, #jsonStr
end

-- ════════════════════════════════
--   FILE SCANNER (.rbxl/.rbxm/.json)
-- ════════════════════════════════
local function safeListFiles(p)
    if type(listfiles) ~= "function" then return nil end
    local ok, f = pcall(listfiles, p)
    return (ok and type(f) == "table") and f or nil
end

local function getFileName(p)
    return tostring(p):match("([^/\\]+)$") or tostring(p)
end

local function getFileType(n)
    n = tostring(n):lower()
    if n:match("%.rbxlx?$") then return "RBXL"
    elseif n:match("%.rbxmx?$") then return "RBXM"
    elseif n:match("%.json$") then return "JSON"
    end
    return nil
end

local function looksFolder(p)
    return not getFileName(p):match("%.[%a%d]+$")
end

local SCAN_PATHS = {
    "workspace",
    "IKYY_Exports",
    "ZADataStorage/Copy Map",
    "Delta/workspace",
    "delta/workspace",
    "Android/Delta/workspace",
    "/sdcard/Delta/workspace",
    "/sdcard/Android/Delta/workspace",
    "../workspace",
    ".",
    "",
}

local function scanDeep(folder, depth, results, seen)
    if depth > 4 or seen[folder] then return end
    seen[folder] = true
    local list = safeListFiles(folder)
    if not list then return end

    for _, path in ipairs(list) do
        local name = getFileName(path)
        local ftype = getFileType(name)
        if ftype and not seen[path] then
            seen[path] = true
            local raw = safeReadFile(path)
            table.insert(results, {
                name = name,
                path = path,
                ftype = ftype,
                folder = folder,
                sizeBytes = raw and #raw or 0,
            })
        elseif looksFolder(path) then
            scanDeep(path, depth + 1, results, seen)
        end
    end
end

local function scanAll()
    local results, seen = {}, {}
    for _, p in ipairs(SCAN_PATHS) do
        if safeListFiles(p) then
            scanDeep(p, 0, results, seen)
        end
    end
    return results
end

-- ════════════════════════════════
--   DESTROY OLD GUI & BUILD GUI
-- ════════════════════════════════
for _, name in ipairs({ "MA_Importer", "LANGZImporterUI", "VNY_Importer", "IKYY_Importer" }) do
    local old = CoreDest:FindFirstChild(name)
    if old then old:Destroy() end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "IKYY_Importer"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.DisplayOrder = 999
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = CoreDest

local function corner(p, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 7)
    c.Parent = p
    return c
end

local function glow(p, col, th)
    local s = Instance.new("UIStroke")
    s.Color = col or C.borderGlow
    s.Thickness = (th or 1) + 1
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Transparency = 0.35
    s.Parent = p
    return s
end

local function stroke(p, col, th)
    local s = Instance.new("UIStroke")
    s.Color = col or C.border
    s.Thickness = th or 1.2
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = p

    local gradient = Instance.new("UIGradient")
    gradient.Name = "IKYYShimmer"
    gradient.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0,   Color3.fromRGB(225, 225, 232)),
        ColorSequenceKeypoint.new(0.4, Color3.fromRGB(245, 245, 250)),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.6, Color3.fromRGB(245, 245, 250)),
        ColorSequenceKeypoint.new(1,   Color3.fromRGB(225, 225, 232)),
    })
    gradient.Rotation = 120
    gradient.Parent = s

    task.spawn(function()
        gradient.Offset = Vector2.new(-1, 0)
        local tween = TweenService:Create(
            gradient,
            TweenInfo.new(2.5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
            { Offset = Vector2.new(1, 0) }
        )
        tween:Play()
    end)

    return s
end

local function shimmerBtn(btn)
    local gradient = Instance.new("UIGradient")
    gradient.Name = "IKYYBtnShimmer"
    gradient.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0,    Color3.fromRGB(236, 236, 242)),
        ColorSequenceKeypoint.new(0.35, Color3.fromRGB(246, 246, 250)),
        ColorSequenceKeypoint.new(0.5,  Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.65, Color3.fromRGB(246, 246, 250)),
        ColorSequenceKeypoint.new(1,    Color3.fromRGB(236, 236, 242)),
    })
    gradient.Rotation = 45
    gradient.Parent = btn

    task.spawn(function()
        gradient.Offset = Vector2.new(-1.2, 0)
        local tween = TweenService:Create(
            gradient,
            TweenInfo.new(2.8, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
            { Offset = Vector2.new(1.2, 0) }
        )
        tween:Play()
    end)

    return gradient
end

local function lbl(parent, txt, sz, pos, col, fs, font, xalign)
    local l = Instance.new("TextLabel")
    l.Size = sz
    l.Position = pos
    l.BackgroundTransparency = 1
    l.Text = txt
    l.TextColor3 = col or C.txt0
    l.TextSize = fs or 10
    l.Font = font or Enum.Font.Gotham
    l.TextXAlignment = xalign or Enum.TextXAlignment.Left
    l.TextTruncate = Enum.TextTruncate.AtEnd
    l.ZIndex = 18
    l.Parent = parent
    return l
end

local function mkBtn(parent, txt, sz, pos, bg, tc, fs)
    local b = Instance.new("TextButton")
    b.Size = sz
    b.Position = pos
    b.BackgroundColor3 = bg
    b.BorderSizePixel = 0
    b.Text = txt
    b.TextColor3 = tc or C.txt0
    b.TextSize = fs or 10
    b.Font = Enum.Font.GothamBold
    b.AutoButtonColor = false
    b.ZIndex = 18
    b.Parent = parent
    return b
end

local function addHover(btn, n, h)
    btn.MouseEnter:Connect(function()
        TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = h }):Play()
    end)
    btn.MouseLeave:Connect(function()
        TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = n }):Play()
    end)
end

-- Letak icon tetap seperti sebelumnya
local ToolbarBtn = mkBtn(ScreenGui, "IKYY", UDim2.new(0, 52, 0, 30), UDim2.new(0, 710, 0, 38), C.bg0, C.txt0, 10)
corner(ToolbarBtn, 7)
glow(ToolbarBtn, C.borderGlow, 0.5)
stroke(ToolbarBtn, C.border, 1.2)
addHover(ToolbarBtn, C.bg0, C.bg2)

local ActiveDot = Instance.new("Frame")
ActiveDot.Size = UDim2.new(0, 6, 0, 6)
ActiveDot.Position = UDim2.new(1, -7, 0, 1)
ActiveDot.BackgroundColor3 = C.txt3
ActiveDot.BorderSizePixel = 0
ActiveDot.ZIndex = 21
ActiveDot.Parent = ToolbarBtn
corner(ActiveDot, 10)

-- Panel utama persegi empat rapi (360 x 372)
local Panel = Instance.new("Frame")
Panel.Name = "MainPanel"
Panel.Size = UDim2.new(0, 360, 0, 372)
Panel.Position = UDim2.new(0.5, -180, 0.5, -186)
Panel.BackgroundColor3 = C.bg0
Panel.BorderSizePixel = 0
Panel.Visible = false
Panel.ClipsDescendants = false
Panel.ZIndex = 15
Panel.Parent = ScreenGui
corner(Panel, 12)
glow(Panel, C.borderGlow, 1)
stroke(Panel, C.border, 1.5)

local mainCard = Instance.new("Frame")
mainCard.Size = UDim2.new(1, 0, 1, 0)
mainCard.Position = UDim2.new(0, 0, 0, 0)
mainCard.BackgroundColor3 = C.bg1
mainCard.BorderSizePixel = 0
mainCard.ZIndex = 16
mainCard.Parent = Panel
corner(mainCard, 12)

lbl(mainCard, "IKYY STUDIO", UDim2.new(1, -155, 0, 18), UDim2.new(0, 12, 0, 9), C.txt0, 12, "GothamBold", "Left")
lbl(mainCard, "IMPORT & EXPORT (" .. VERSION .. ")", UDim2.new(1, -155, 0, 11), UDim2.new(0, 12, 0, 26), C.txt2, 8, "Gotham", "Left")

local importTabBtn = mkBtn(mainCard, "IMPORT", UDim2.new(0, 56, 0, 22), UDim2.new(1, -162, 0, 11), C.btnWhiteH, C.txt0, 8)
corner(importTabBtn, 5)
stroke(importTabBtn, C.border, 1)

local exportTabBtn = mkBtn(mainCard, "EXPORT", UDim2.new(0, 56, 0, 22), UDim2.new(1, -101, 0, 11), C.btnWhite, C.txt2, 8)
corner(exportTabBtn, 5)
stroke(exportTabBtn, C.border, 1)

local CloseBtn = mkBtn(Panel, "X", UDim2.new(0, 26, 0, 26), UDim2.new(1, -36, 0, 9), C.bg2, C.txt0, 11)
corner(CloseBtn, 6)
stroke(CloseBtn, C.border, 1)
addHover(CloseBtn, C.bg2, C.bg4)

-- ── TAB IMPORT ──
local importPage = Instance.new("Frame")
importPage.Size = UDim2.new(1, -24, 0, 222)
importPage.Position = UDim2.new(0, 12, 0, 42)
importPage.BackgroundTransparency = 1
importPage.ZIndex = 17
importPage.Parent = mainCard

local leftSearchRow = Instance.new("Frame")
leftSearchRow.Size = UDim2.new(1, 0, 0, 26)
leftSearchRow.Position = UDim2.new(0, 0, 0, 0)
leftSearchRow.BackgroundColor3 = C.bg2
leftSearchRow.BorderSizePixel = 0
leftSearchRow.ZIndex = 17
leftSearchRow.Parent = importPage
corner(leftSearchRow, 7)
stroke(leftSearchRow, C.border, 1.2)

local leftSearchInput = Instance.new("TextBox")
leftSearchInput.Size = UDim2.new(1, -14, 1, 0)
leftSearchInput.Position = UDim2.new(0, 7, 0, 0)
leftSearchInput.BackgroundTransparency = 1
leftSearchInput.Text = ""
leftSearchInput.PlaceholderText = "Search .rbxl / .rbxm / .json..."
leftSearchInput.PlaceholderColor3 = C.txt3
leftSearchInput.TextColor3 = C.txt0
leftSearchInput.Font = Enum.Font.Gotham
leftSearchInput.TextSize = 10
leftSearchInput.TextXAlignment = Enum.TextXAlignment.Left
leftSearchInput.ClearTextOnFocus = false
leftSearchInput.ZIndex = 18
leftSearchInput.Parent = leftSearchRow

local leftFileScroll = Instance.new("ScrollingFrame")
leftFileScroll.Size = UDim2.new(1, 0, 0, 146)
leftFileScroll.Position = UDim2.new(0, 0, 0, 32)
leftFileScroll.BackgroundColor3 = C.bg2
leftFileScroll.BorderSizePixel = 0
leftFileScroll.ScrollBarThickness = 3
leftFileScroll.ScrollBarImageColor3 = C.borderHi
leftFileScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
leftFileScroll.ZIndex = 17
leftFileScroll.Parent = importPage
corner(leftFileScroll, 7)
stroke(leftFileScroll, C.border, 1.2)

local leftFileLayout = Instance.new("UIListLayout")
leftFileLayout.Padding = UDim.new(0, 5)
leftFileLayout.SortOrder = Enum.SortOrder.LayoutOrder
leftFileLayout.Parent = leftFileScroll

local leftFilePad = Instance.new("UIPadding")
leftFilePad.PaddingLeft = UDim.new(0, 6)
leftFilePad.PaddingRight = UDim.new(0, 6)
leftFilePad.PaddingTop = UDim.new(0, 6)
leftFilePad.PaddingBottom = UDim.new(0, 6)
leftFilePad.Parent = leftFileScroll

leftFileLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
    leftFileScroll.CanvasSize = UDim2.new(0, 0, 0, leftFileLayout.AbsoluteContentSize.Y + 12)
end)

local leftEmptyLbl = Instance.new("TextLabel")
leftEmptyLbl.Size = UDim2.new(1, -12, 1, 0)
leftEmptyLbl.Position = UDim2.new(0, 6, 0, 0)
leftEmptyLbl.BackgroundTransparency = 1
leftEmptyLbl.Text = "Tekan SCAN untuk mencari file"
leftEmptyLbl.TextColor3 = C.txt2
leftEmptyLbl.Font = Enum.Font.Gotham
leftEmptyLbl.TextSize = 10
leftEmptyLbl.TextWrapped = true
leftEmptyLbl.TextXAlignment = Enum.TextXAlignment.Center
leftEmptyLbl.TextYAlignment = Enum.TextYAlignment.Center
leftEmptyLbl.ZIndex = 18
leftEmptyLbl.Parent = leftFileScroll

local scanBtn = mkBtn(importPage, "SCAN", UDim2.new(1, 0, 0, 34), UDim2.new(0, 0, 0, 184), C.btnWhite, C.txt0, 11)
corner(scanBtn, 7)
stroke(scanBtn, C.border, 1.2)
shimmerBtn(scanBtn)
addHover(scanBtn, C.btnWhite, C.btnWhiteH)

-- ── TAB EXPORT ──
local exportPage = Instance.new("Frame")
exportPage.Size = UDim2.new(1, -24, 0, 222)
exportPage.Position = UDim2.new(0, 12, 0, 42)
exportPage.BackgroundTransparency = 1
exportPage.Visible = false
exportPage.ZIndex = 17
exportPage.Parent = mainCard

lbl(exportPage, "Target Object / Folder (Workspace or ReplicatedStorage)", UDim2.new(1, 0, 0, 13), UDim2.new(0, 0, 0, 0), C.txt2, 8, "GothamBold", "Left")

local targetRow = Instance.new("Frame")
targetRow.Size = UDim2.new(1, 0, 0, 28)
targetRow.Position = UDim2.new(0, 0, 0, 15)
targetRow.BackgroundColor3 = C.bg2
targetRow.BorderSizePixel = 0
targetRow.ZIndex = 17
targetRow.Parent = exportPage
corner(targetRow, 7)
stroke(targetRow, C.border, 1.2)

local targetBox = Instance.new("TextBox")
targetBox.Size = UDim2.new(1, -14, 1, 0)
targetBox.Position = UDim2.new(0, 7, 0, 0)
targetBox.BackgroundTransparency = 1
targetBox.Text = "MapBuilder"
targetBox.PlaceholderText = "Nama Folder/Model di Workspace (kosong = Workspace)"
targetBox.PlaceholderColor3 = C.txt3
targetBox.TextColor3 = C.txt0
targetBox.Font = Enum.Font.Gotham
targetBox.TextSize = 10
targetBox.TextXAlignment = Enum.TextXAlignment.Left
targetBox.ClearTextOnFocus = false
targetBox.ZIndex = 18
targetBox.Parent = targetRow

lbl(exportPage, "Output File Name (.json)", UDim2.new(1, 0, 0, 13), UDim2.new(0, 0, 0, 49), C.txt2, 8, "GothamBold", "Left")

local fileNameRow = Instance.new("Frame")
fileNameRow.Size = UDim2.new(1, 0, 0, 28)
fileNameRow.Position = UDim2.new(0, 0, 0, 64)
fileNameRow.BackgroundColor3 = C.bg2
fileNameRow.BorderSizePixel = 0
fileNameRow.ZIndex = 17
fileNameRow.Parent = exportPage
corner(fileNameRow, 7)
stroke(fileNameRow, C.border, 1.2)

local fileNameBox = Instance.new("TextBox")
fileNameBox.Size = UDim2.new(1, -14, 1, 0)
fileNameBox.Position = UDim2.new(0, 7, 0, 0)
fileNameBox.BackgroundTransparency = 1
fileNameBox.Text = ""
fileNameBox.PlaceholderText = "Default: <NamaTarget>_<PlaceId>"
fileNameBox.PlaceholderColor3 = C.txt3
fileNameBox.TextColor3 = C.txt0
fileNameBox.Font = Enum.Font.Gotham
fileNameBox.TextSize = 10
fileNameBox.TextXAlignment = Enum.TextXAlignment.Left
fileNameBox.ClearTextOnFocus = false
fileNameBox.ZIndex = 18
fileNameBox.Parent = fileNameRow

local quickWorkspaceBtn = mkBtn(exportPage, "USE WORKSPACE", UDim2.new(0.49, 0, 0, 26), UDim2.new(0, 0, 0, 100), C.bg3, C.txt0, 8)
corner(quickWorkspaceBtn, 6)
stroke(quickWorkspaceBtn, C.border, 1)
addHover(quickWorkspaceBtn, C.bg3, C.bg4)

local quickFolderBtn = mkBtn(exportPage, "FIND FOLDER", UDim2.new(0.49, 0, 0, 26), UDim2.new(0.51, 0, 0, 100), C.bg3, C.txt0, 8)
corner(quickFolderBtn, 6)
stroke(quickFolderBtn, C.border, 1)
addHover(quickFolderBtn, C.bg3, C.bg4)

local exportNoteLbl = lbl(exportPage, "Menyimpan struktur, properti, atribut, tag & script ke .json", UDim2.new(1, 0, 0, 32), UDim2.new(0, 0, 0, 134), C.txt2, 8, "Gotham", "Left")
exportNoteLbl.TextWrapped = true

local doExportBtn = mkBtn(exportPage, "EXPORT JSON", UDim2.new(1, 0, 0, 36), UDim2.new(0, 0, 0, 182), C.btnWhite, C.txt0, 11)
corner(doExportBtn, 7)
stroke(doExportBtn, C.border, 1.2)
shimmerBtn(doExportBtn)
addHover(doExportBtn, C.btnWhite, C.btnWhiteH)

-- Progress & status box
local progContainer = Instance.new("Frame")
progContainer.Size = UDim2.new(1, -24, 0, 88)
progContainer.Position = UDim2.new(0, 12, 0, 272)
progContainer.BackgroundColor3 = C.bg2
progContainer.BorderSizePixel = 0
progContainer.ZIndex = 17
progContainer.Parent = mainCard
corner(progContainer, 7)
stroke(progContainer, C.border, 1.2)

local progText = lbl(progContainer, "READY — " .. (serverFuncs and "Studio Lite" or "Standalone"), UDim2.new(1, -14, 0, 14), UDim2.new(0, 7, 0, 6), C.txt0, 9, "GothamBold", "Left")

local progBarBg = Instance.new("Frame")
progBarBg.Size = UDim2.new(1, -14, 0, 13)
progBarBg.Position = UDim2.new(0, 7, 0, 23)
progBarBg.BackgroundColor3 = C.bg3
progBarBg.BorderSizePixel = 0
progBarBg.ZIndex = 17
progBarBg.Parent = progContainer
corner(progBarBg, 5)
stroke(progBarBg, C.border, 1)

local progBarFill = Instance.new("Frame")
progBarFill.Size = UDim2.new(0, 0, 1, 0)
progBarFill.BackgroundColor3 = C.bg0
progBarFill.BorderSizePixel = 0
progBarFill.ZIndex = 18
progBarFill.Parent = progBarBg
corner(progBarFill, 4)
shimmerBtn(progBarFill)

local progPercent = lbl(progContainer, "0%", UDim2.new(1, -14, 0, 11), UDim2.new(0, 7, 0, 39), C.txt1, 8, "GothamBold", "Right")
local selectedInfo = lbl(progContainer, "File: Belum dipilih", UDim2.new(1, -14, 0, 13), UDim2.new(0, 7, 0, 51), C.txt1, 8, "Gotham", "Left")

local infoBar = Instance.new("Frame")
infoBar.Size = UDim2.new(1, -14, 0, 14)
infoBar.Position = UDim2.new(0, 7, 0, 68)
infoBar.BackgroundTransparency = 1
infoBar.BorderSizePixel = 0
infoBar.ZIndex = 17
infoBar.Parent = progContainer

local filesInfo = lbl(infoBar, "FILES 0", UDim2.new(0, 72, 1, 0), UDim2.new(0, 0, 0, 0), C.txt1, 8, "Gotham", "Left")
local mbInfo = lbl(infoBar, "MB: 0.00", UDim2.new(0, 86, 1, 0), UDim2.new(0, 76, 0, 0), C.txt1, 8, "Gotham", "Left")
local statusInfo = lbl(infoBar, "LOADED: 0", UDim2.new(0, 100, 1, 0), UDim2.new(1, -100, 0, 0), C.txt1, 8, "Gotham", "Right")

local function setTab(mode)
    local isImport = (mode ~= "EXPORT")
    importPage.Visible = isImport
    exportPage.Visible = not isImport
    importTabBtn.BackgroundColor3 = isImport and C.btnWhiteH or C.btnWhite
    importTabBtn.TextColor3 = isImport and C.txt0 or C.txt2
    exportTabBtn.BackgroundColor3 = (not isImport) and C.btnWhiteH or C.btnWhite
    exportTabBtn.TextColor3 = (not isImport) and C.txt0 or C.txt2
end

importTabBtn.MouseButton1Click:Connect(function() setTab("IMPORT") end)
exportTabBtn.MouseButton1Click:Connect(function() setTab("EXPORT") end)

local allFileCards = {}

local function buildFileCard(fileInfo)
    leftEmptyLbl.Visible = false

    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 36)
    row.BackgroundColor3 = C.bg3
    row.BorderSizePixel = 0
    row.ZIndex = 18
    row.Parent = leftFileScroll
    corner(row, 6)
    stroke(row, C.border, 1)

    table.insert(allFileCards, { fileInfo = fileInfo, row = row })

    local badge = Instance.new("Frame")
    badge.Size = UDim2.new(0, 38, 0, 18)
    badge.Position = UDim2.new(0, 5, 0.5, -9)
    badge.BackgroundColor3 = C.bg0
    badge.BorderSizePixel = 0
    badge.ZIndex = 19
    badge.Parent = row
    corner(badge, 4)
    stroke(badge, C.border, 1)

    local badgeLbl = Instance.new("TextLabel")
    badgeLbl.Size = UDim2.new(1, 0, 1, 0)
    badgeLbl.BackgroundTransparency = 1
    badgeLbl.Text = fileInfo.ftype
    badgeLbl.TextColor3 = C.txt0
    badgeLbl.Font = Enum.Font.GothamBold
    badgeLbl.TextSize = 8
    badgeLbl.ZIndex = 20
    badgeLbl.Parent = badge

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Size = UDim2.new(1, -104, 0, 14)
    nameLbl.Position = UDim2.new(0, 48, 0, 3)
    nameLbl.BackgroundTransparency = 1
    nameLbl.Text = fileInfo.name
    nameLbl.TextColor3 = C.txt0
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.TextSize = 9
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left
    nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    nameLbl.ZIndex = 19
    nameLbl.Parent = row

    local pathLbl = Instance.new("TextLabel")
    pathLbl.Size = UDim2.new(1, -104, 0, 11)
    pathLbl.Position = UDim2.new(0, 48, 0, 19)
    pathLbl.BackgroundTransparency = 1
    pathLbl.Text = fileInfo.path
    pathLbl.TextColor3 = C.txt2
    pathLbl.Font = Enum.Font.Gotham
    pathLbl.TextSize = 7
    pathLbl.TextXAlignment = Enum.TextXAlignment.Left
    pathLbl.TextTruncate = Enum.TextTruncate.AtEnd
    pathLbl.ZIndex = 19
    pathLbl.Parent = row

    local selBtn = mkBtn(row, "SELECT", UDim2.new(0, 50, 0, 24), UDim2.new(1, -55, 0.5, -12), C.bg0, C.txt0, 8)
    corner(selBtn, 5)
    stroke(selBtn, C.border, 1)
    shimmerBtn(selBtn)
    addHover(selBtn, C.bg0, C.bg4)

    selBtn.MouseButton1Click:Connect(function()
        if selBtn.Text == "LOADING..." then return end
        selBtn.Text = "LOADING..."
        selBtn.TextColor3 = C.txt1
        selectedInfo.Text = "File: " .. fileInfo.name

        task.spawn(function()
            local ok, msg = loadFile(fileInfo)
            if ok then
                selBtn.Text = "DONE"
                selBtn.TextColor3 = C.ok
                selBtn.BackgroundColor3 = Color3.fromRGB(225, 245, 235)
                totalLoaded += 1
                statusInfo.Text = "LOADED: " .. tostring(totalLoaded)
                progText.Text = msg
                progText.TextColor3 = C.ok
            else
                selBtn.Text = "FAIL"
                selBtn.TextColor3 = C.warn
                selBtn.BackgroundColor3 = Color3.fromRGB(250, 238, 215)
                progText.Text = tostring(msg)
                progText.TextColor3 = C.warn
            end

            task.wait(1.5)
            selBtn.Text = "SELECT"
            selBtn.TextColor3 = C.txt0
            selBtn.BackgroundColor3 = C.bg0
        end)
    end)
end

local function filterCards(query)
    query = tostring(query or ""):lower():gsub("^%s*", ""):gsub("%s*$", "")
    local anyVisible = false
    for _, entry in ipairs(allFileCards) do
        local n = entry.fileInfo.name:lower()
        local p = entry.fileInfo.path:lower()
        local vis = (query == "") or (n:find(query, 1, true) ~= nil) or (p:find(query, 1, true) ~= nil)
        entry.row.Visible = vis
        if vis then anyVisible = true end
    end
    leftEmptyLbl.Visible = not anyVisible
end

leftSearchInput:GetPropertyChangedSignal("Text"):Connect(function()
    filterCards(leftSearchInput.Text)
end)

local function setProgress(pct, text, filesCount, totalBytes)
    pct = math.clamp(pct or 0, 0, 1)
    TweenService:Create(
        progBarFill,
        TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Size = UDim2.new(pct, 0, 1, 0) }
    ):Play()
    progPercent.Text = math.floor(pct * 100) .. "%"
    if text then progText.Text = text end
    if filesCount ~= nil then filesInfo.Text = "FILES " .. tostring(filesCount) end
    if totalBytes ~= nil then
        mbInfo.Text = string.format("MB: %.2f", totalBytes / (1024 * 1024))
    end
end

local function resolveExportTarget(rawName)
    local q = tostring(rawName or ""):gsub("^%s*", ""):gsub("%s*$", "")
    if q == "" or q:lower() == "workspace" then
        return workspace
    end
    local found = workspace:FindFirstChild(q, true) or ReplicatedStorage:FindFirstChild(q, true)
    return found
end

quickWorkspaceBtn.MouseButton1Click:Connect(function()
    targetBox.Text = "Workspace"
    exportNoteLbl.Text = "Target: Seluruh Workspace"
end)

quickFolderBtn.MouseButton1Click:Connect(function()
    for _, ch in ipairs(workspace:GetChildren()) do
        if ch:IsA("Folder") or ch:IsA("Model") then
            targetBox.Text = ch.Name
            exportNoteLbl.Text = "Ditemukan: " .. ch.Name .. " (" .. ch.ClassName .. ")"
            return
        end
    end
    exportNoteLbl.Text = "Tidak ada Folder/Model di root Workspace"
end)

local exporting = false
doExportBtn.MouseButton1Click:Connect(function()
    if exporting or not doExportBtn.Active then return end
    exporting = true
    doExportBtn.Active = false
    doExportBtn.Text = "EXPORTING..."
    progText.TextColor3 = C.warn
    setProgress(0.1, "PREPARING EXPORT...")

    task.spawn(function()
        local targetInst = resolveExportTarget(targetBox.Text)
        if not targetInst then
            progText.Text = "Target tidak ditemukan: " .. tostring(targetBox.Text)
            progText.TextColor3 = C.warn
            setProgress(0)
            doExportBtn.Text = "EXPORT JSON"
            doExportBtn.Active = true
            exporting = false
            return
        end

        selectedInfo.Text = "Target: " .. targetInst.Name
        local ok, msg, outPath, byteLen = exportTargetToFile(targetInst, fileNameBox.Text, function(p, label)
            setProgress(p, label)
        end)

        if ok then
            totalExported += 1
            statusInfo.Text = "EXP: " .. tostring(totalExported)
            setProgress(1, msg, nil, byteLen)
            progText.TextColor3 = C.ok
            exportNoteLbl.Text = "Saved: " .. tostring(outPath)
        else
            setProgress(0, tostring(msg))
            progText.TextColor3 = C.warn
            exportNoteLbl.Text = "Gagal: " .. tostring(msg)
        end

        doExportBtn.Text = "EXPORT JSON"
        doExportBtn.Active = true
        exporting = false
    end)
end)

scanBtn.MouseButton1Click:Connect(function()
    if not scanBtn.Active then return end
    scanBtn.Text = "SCANNING..."
    scanBtn.TextColor3 = C.txt1
    scanBtn.Active = false
    progText.TextColor3 = C.warn

    setProgress(0.1, "SCANNING...", 0, 0)

    for _, c in ipairs(leftFileScroll:GetChildren()) do
        if c:IsA("Frame") then c:Destroy() end
    end
    allFileCards = {}
    leftEmptyLbl.Visible = true
    leftEmptyLbl.Text = "Memindai folder..."
    totalLoaded = 0
    statusInfo.Text = "LOADED: 0"

    task.spawn(function()
        setProgress(0.35, "SCANNING 35%...", 0, 0)
        task.wait(0.1)
        setProgress(0.65, "SCANNING 65%...", 0, 0)
        task.wait(0.1)

        local found = scanAll()
        local totalBytes = 0
        for _, f in ipairs(found) do
            totalBytes += (f.sizeBytes or 0)
        end

        setProgress(0.85, "LOADING FILES...", #found, totalBytes)
        for _, f in ipairs(found) do
            buildFileCard(f)
        end

        if #found == 0 then
            leftEmptyLbl.Visible = true
            leftEmptyLbl.Text = "Tidak ditemukan file .rbxl, .rbxm, atau .json"
            setProgress(1, "NO FILES FOUND", 0, 0)
            progText.TextColor3 = C.warn
        else
            setProgress(1, "DONE — " .. #found .. " FILE(S)", #found, totalBytes)
            progText.TextColor3 = C.ok
        end

        scanBtn.Text = "SCAN"
        scanBtn.TextColor3 = C.txt0
        scanBtn.Active = true
    end)
end)

local panelOpen = false
local function togglePanel(f)
    if f ~= nil then
        panelOpen = f
    else
        panelOpen = not panelOpen
    end
    Panel.Visible = panelOpen
    ActiveDot.BackgroundColor3 = panelOpen and C.ok or C.txt3
end

ToolbarBtn.MouseButton1Click:Connect(function() togglePanel() end)
CloseBtn.MouseButton1Click:Connect(function() togglePanel(false) end)

local drag, dragStart, startPos
Panel.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
        drag = true
        dragStart = i.Position
        startPos = Panel.Position
    end
end)

Panel.InputChanged:Connect(function(i)
    if drag and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType.MouseMovement) then
        local d = i.Position - dragStart
        Panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end)

Panel.InputEnded:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
        drag = false
    end
end)

task.spawn(function()
    if type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" and type(checkcaller) == "function" then
        local oldNamecall
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()
            local args = { ... }
            if not checkcaller() and method == "InvokeServer" and typeof(self) == "Instance" then
                if self.Name == "GetScriptSourceServerFunction" then
                    local target = tostring(args[1] or "")
                    for obj, src in pairs(_G.MA_IMPORTER_SOURCES) do
                        if typeof(obj) == "Instance" and (obj.ClassName .. obj.Name) == target then
                            if type(src) == "string" and src ~= "" then return src end
                        end
                    end
                    for _, place in ipairs({
                        workspace, ReplicatedStorage, _G.sss, _G.ss,
                        game:GetService("StarterGui"), game:GetService("StarterPlayer"),
                        LocalPlayer:FindFirstChild("PlayerGui"), LocalPlayer:FindFirstChild("Backpack"),
                    }) do
                        if place then
                            for _, obj in ipairs(place:GetDescendants()) do
                                if obj:IsA("LuaSourceContainer") and (obj.ClassName .. obj.Name) == target then
                                    local src = _G.MA_IMPORTER_SOURCES[obj]
                                    if type(src) == "string" and src ~= "" then return src end
                                end
                            end
                        end
                    end
                elseif self.Name == "SaveScriptSourceServerFunction" then
                    local target = tostring(args[1] or "")
                    local newSource = tostring(args[2] or "")
                    for obj, _ in pairs(_G.MA_IMPORTER_SOURCES) do
                        if typeof(obj) == "Instance" and (obj.ClassName .. obj.Name) == target then
                            _G.MA_IMPORTER_SOURCES[obj] = newSource
                            break
                        end
                    end
                end
            end
            return oldNamecall(self, ...)
        end)
    end

    if type(hookfunction) == "function" then
        local targetRequire = (type(getrenv) == "function" and getrenv().require) or require
        if targetRequire then
            local oldRequire
            oldRequire = hookfunction(targetRequire, function(module)
                if typeof(module) == "Instance" and module:IsA("ModuleScript") then
                    local src = _G.MA_IMPORTER_SOURCES[module]
                    if type(src) == "string" and src ~= "" then
                        local fn = loadstring(src)
                        if fn then
                            local ok, res = pcall(fn)
                            if ok then return res end
                        end
                    end
                end
                return oldRequire(module)
            end)
        end

        local oldGetObjects
        oldGetObjects = hookfunction(game.GetObjects, function(self, url, ...)
            local assetId = tostring(url or ""):match("%d+")
            if assetId then triggerServerLoad(assetId) end
            local objects = oldGetObjects(self, url, ...)
            if type(objects) == "table" then
                for _, obj in ipairs(objects) do
                    pcall(function() injectAllScripts(obj, {}) end)
                    pcall(function() ApplyStudioLiteProperties(obj) end)
                    pcall(function() LoadAssetsToSLServer(obj) end)
                end
            end
            return objects
        end)

        if InsertService then
            local oldLoadAsset
            oldLoadAsset = hookfunction(InsertService.LoadAsset, function(self, assetId, ...)
                triggerServerLoad(tostring(assetId or ""))
                local obj = oldLoadAsset(self, assetId, ...)
                if obj then
                    pcall(function() injectAllScripts(obj, {}) end)
                    pcall(function() ApplyStudioLiteProperties(obj) end)
                    pcall(function() LoadAssetsToSLServer(obj) end)
                end
                return obj
            end)
        end
    end
end)

togglePanel(false)
print("[IKYY Studio] RBXM/RBXL/JSON Importer & Exporter " .. VERSION .. " loaded!")
-- ====by ikyy
