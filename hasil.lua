-- by ikyy | @sptzyy

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")
local MarketplaceService = game:GetService("MarketplaceService")
local AssetService = game:GetService("AssetService")
local PhysicsService = game:GetService("PhysicsService")
local TweenService = game:GetService("TweenService")
local ScriptEditorService
pcall(function()
    ScriptEditorService = game:GetService("ScriptEditorService")
end)

local Player = Players.LocalPlayer or Players.PlayerAdded:Wait()

local function safeFn(name)
    local ok, v = pcall(function()
        return _G[name]
    end)
    if ok and type(v) == "function" then
        return v
    end
    return nil
end

local localLoadstring = safeFn("loadstring") or loadstring

local PREFERRED_OUTPUT_DIR = "ZADataStorage/Copy Map"
local OUTPUT_DIRS = {
    "ZADataStorage/Copy Map",
    "ZADataStorage/RBXM",
    "RBXM_Generator",
    "workspace",
    "Workspace",
    ".",
}

local function normPath(p)
    p = tostring(p or ""):gsub("\\", "/")
    while p:find("//", 1, true) do
        p = p:gsub("//", "/")
    end
    if #p > 1 and p:sub(-1) == "/" then
        p = p:sub(1, -2)
    end
    return p
end

local function sanitizeFileName(name)
    local s = tostring(name or "Model")
    s = s:gsub("[<>:\"/\\|%?%*]", "_"):gsub("[%c]", "_"):gsub("%s+$", "")
    if s == "" then s = "Model" end
    if #s > 80 then s = s:sub(1, 80) end
    return s
end

local function tryIsFolder(path)
    local fn = safeFn("isfolder")
    if not fn then return nil end
    local ok, res = pcall(fn, path)
    return ok and res == true or nil
end

local function tryMakeFolder(path)
    local fn = safeFn("makefolder")
    if not fn then return false end
    return pcall(fn, path)
end

local function ensureOutputDir(path)
    path = normPath(path)
    if tryIsFolder(path) == true then return true end
    local current = ""
    for part in path:gmatch("[^/]+") do
        current = (current == "" and path:sub(1, 1) == "/" and "/" or current)
            .. (current == "/" and "" or (current ~= "" and "/" or ""))
            .. part
        if tryIsFolder(current) ~= true then
            pcall(tryMakeFolder, current)
        end
    end
    return tryIsFolder(path) == true
end

local function chooseOutputDir()
    if ensureOutputDir(PREFERRED_OUTPUT_DIR) then
        return normPath(PREFERRED_OUTPUT_DIR)
    end
    for _, path in ipairs(OUTPUT_DIRS) do
        if tryIsFolder(path) == true then return normPath(path) end
    end
    for _, path in ipairs(OUTPUT_DIRS) do
        if ensureOutputDir(path) then return normPath(path) end
    end
    return "RBXM_Generator"
end

local OUTPUT_DIR = chooseOutputDir()

local function nextFilePath(baseName, dir, ext)
    ext = ext or ".rbxm"
    local safe = sanitizeFileName(baseName)
    local root = normPath(dir or OUTPUT_DIR)
    local path = root .. "/" .. safe .. ext
    local isfileFn = safeFn("isfile")
    if not isfileFn then return path end
    local ok, exists = pcall(isfileFn, path)
    if ok and exists then
        for i = 2, 9999 do
            local candidate = root .. "/" .. safe .. "_" .. i .. ext
            local e = false
            pcall(function() e = isfileFn(candidate) == true end)
            if not e then return candidate end
        end
    end
    return path
end

local SourceBridge = (function()
    local B = {}
    local CFG = {
        UseGuiProviders = true,
        UseDataModelScan = true,
        UseLinkedText = true,
        HideSLInternals = true,
        LinkMaxDepth = 3,
        LinkMaxNodes = 120,
        TreeMaxNodes = 40,
        AllowStitchedLines = true,
        AllowUnverifiedLineStitch = false,
        MaxSourceBytes = 8 * 1024 * 1024,
        GuiMaxNodes = 80000,
        GuiTimeBudget = 3,
        DmMaxNodes = 150000,
        DmTimeBudget = 3,
        TitleMaxLevel = 4,
        TitlePaneMaxNodes = 1500,
    }
    B.cfg = CFG

    local generatorGui = nil
    function B.setGui(g) generatorGui = g end

    local function isScriptClass(d)
        local c = d.ClassName
        return c == "Script" or c == "LocalScript" or c == "ModuleScript"
    end

    local function isLuaSource(obj)
        local ok, r = pcall(function()
            return typeof(obj) == "Instance" and isScriptClass(obj)
        end)
        return ok and r == true
    end
    B.isLuaSource = isLuaSource

    local function isSLInternalRoot(inst)
        if not CFG.HideSLInternals then return false end
        local ok, r = pcall(function()
            local n = inst.Name
            if type(n) ~= "string" or n:sub(1, 3) ~= "SL_" then return false end
            local p = inst.Parent
            return p ~= nil and isScriptClass(p)
        end)
        return ok and r == true
    end

    local function isSLInternal(inst)
        local cur = inst
        for _ = 1, 60 do
            if not cur then return false end
            if isSLInternalRoot(cur) then return true end
            cur = cur.Parent
        end
        return false
    end
    B.isSLInternal = isSLInternal

    local function usableSource(text)
        return type(text) == "string" and #text <= CFG.MaxSourceBytes
    end

    local LUA_TOKENS = {
        "local ", "function", "print(", "game", "script", "--", "return",
        "require", "Instance.new", "task.", "wait(", "if ", "for ", "while ",
    }

    local function plausibleSource(text, strict)
        if not usableSource(text) or #text == 0 then return false end
        if text:find("\0", 1, true) then return false end
        if text:find("[\1-\8\14-\31]") then return false end
        if not strict then return true end
        if text:find("\n", 1, true) then return true end
        for _, tok in ipairs(LUA_TOKENS) do
            if text:find(tok, 1, true) then return true end
        end
        return false
    end

    local function stripRichText(s)
        s = s:gsub("<br%s*/?>", "\n")
        s = s:gsub("<[^<>]*>", "")
        s = s:gsub("&lt;", "<")
        s = s:gsub("&gt;", ">")
        s = s:gsub("&quot;", "\"")
        s = s:gsub("&apos;", "'")
        s = s:gsub("&amp;", "&")
        return s
    end
    B.stripRichText = stripRichText

    local function rejectGeneratedFailure(text)
        if type(text) ~= "string" then return nil end
        local t = text:gsub("^%s+", "")
        if t:find("^%-%-%s*[Ff]ailed to get script bytecode")
            or t:find("^%-%-%s*Your Executor does NOT have a Decompiler")
            or t:find("^%-%-%[%[%s*Failed to decompile") then
            return nil
        end
        return text
    end

    local Session
    local captured = setmetatable({}, {__mode = "k"})

    function B.newSession()
        Session = {
            cache = {}, kind = {}, info = {},
            gui = nil, dm = nil,
            nameCount = nil, pathCount = nil, universeLower = nil,
        }
        return Session
    end
    B.newSession()

    local function getInfo(scr)
        local i = Session.info[scr]
        if not i then
            i = {
                ses = "NOT CHECKED", prop = "NOT CHECKED", open = "NOT CHECKED",
                link = "NOT CHECKED", linkNodes = 0,
                reg = 0, deep = 0, dm = 0, storage = 0,
                tb = 0, tl = 0, rich = false,
            }
            Session.info[scr] = i
        end
        return i
    end

    local function ensureUniverse()
        local S = Session
        if S.nameCount then return end
        local names, paths = {}, {}
        local ok, nodes = pcall(function() return game:GetDescendants() end)
        if ok then
            local t0 = os.clock()
            for i, d in ipairs(nodes) do
                if i > CFG.DmMaxNodes then break end
                if i % 5000 == 0 then
                    if os.clock() - t0 > CFG.DmTimeBudget then break end
                    task.wait()
                end
                if isScriptClass(d) then
                    names[d.Name] = (names[d.Name] or 0) + 1
                    local okf, f = pcall(function() return d:GetFullName():lower() end)
                    if okf then paths[f] = (paths[f] or 0) + 1 end
                end
            end
        end
        S.nameCount, S.pathCount = names, paths
        local lower = {}
        for n in pairs(names) do lower[n:lower()] = true end
        S.universeLower = lower
    end

    local function nameIsUnique(scr)
        ensureUniverse()
        return (Session.nameCount[scr.Name] or 0) <= 1
    end

    local function providerEditorService(scr, info)
        if not ScriptEditorService then
            info.ses = "NOT AVAILABLE"
            return nil
        end
        local lastErr = "no open document"
        local ok, doc = pcall(function() return ScriptEditorService:FindScriptDocument(scr) end)
        if ok and doc then
            local ok2, text = pcall(function() return doc:GetText() end)
            if ok2 and usableSource(text) then
                info.ses = "FOUND (FindScriptDocument)"
                return text, "EDITOR_DOC"
            end
            lastErr = tostring(text)
        elseif not ok then
            lastErr = tostring(doc)
        end
        local ok3, docs = pcall(function() return ScriptEditorService:GetScriptDocuments() end)
        if ok3 and type(docs) == "table" then
            for _, d in ipairs(docs) do
                local okS, ds = pcall(function() return d:GetScript() end)
                if okS and ds == scr then
                    local okT, text = pcall(function() return d:GetText() end)
                    if okT and usableSource(text) then
                        info.ses = "FOUND (GetScriptDocuments)"
                        return text, "EDITOR_DOC"
                    end
                end
            end
        elseif not ok3 then
            lastErr = tostring(docs)
        end
        local ok4, text4 = pcall(function() return ScriptEditorService:GetEditorSource(scr) end)
        if ok4 and usableSource(text4) then
            info.ses = "FOUND (GetEditorSource)"
            return text4, "EDITOR"
        end
        if not ok4 then lastErr = tostring(text4) end
        info.ses = "FAILED: " .. tostring(lastErr):sub(1, 90)
        return nil
    end

    local function providerProperty(scr, info)
        local ok, text = pcall(function() return scr.Source end)
        if ok and usableSource(text) and #text > 0 then
            info.prop = "FOUND"
            return text, "SOURCE"
        end
        info.prop = "NOT AVAILABLE"
        return nil
    end

    function B.store()
        local t = B._store
        if t then return t end
        t = setmetatable({}, {__mode = "k"})
        B._store = t
        return t
    end

    local function providerStore(scr)
        local v = B.store()[scr]
        if usableSource(v) and #v > 0 then return v, "STORE" end
        return nil
    end

    local function providerCaptured(scr)
        local text = captured[scr]
        if usableSource(text) then return text, "CAPTURED_EDITOR" end
        return nil
    end

    local sourceNames = {
        source = true, scriptsource = true, script_source = true,
        sourcecode = true, sourcetext = true, code = true, codetext = true,
    }

    local function providerStorage(scr, info)
        local found, kind
        local count = 0
        local okAttr, attrs = pcall(function() return scr:GetAttributes() end)
        if okAttr and type(attrs) == "table" then
            for key, value in pairs(attrs) do
                if sourceNames[tostring(key):lower()] and usableSource(value) and #value > 0 then
                    count += 1
                    if not found then found, kind = value, "ATTRIBUTE" end
                end
            end
        end
        local okC, children = pcall(function() return scr:GetChildren() end)
        if okC then
            for _, d in ipairs(children) do
                if d.ClassName == "StringValue" and sourceNames[tostring(d.Name):lower()] then
                    local okv, v = pcall(function() return d.Value end)
                    if okv and usableSource(v) and #v > 0 then
                        count += 1
                        if not found then found, kind = v, "STRINGVALUE_DIRECT" end
                    end
                end
            end
        end
        info.storage = count
        return found, kind
    end

    local TEXT_CLASSES = {TextBox = true, TextLabel = true, TextButton = true, StringValue = true}

    local function linkedRank(node, scr)
        local cls = node.ClassName
        if not TEXT_CLASSES[cls] then return nil end
        local n = tostring(node.Name):lower()
        if n == "sl_codetextbox" then return 0 end
        if n:find("codetextbox", 1, true) or n:find("sourcebox", 1, true)
            or n:find("sourcecode", 1, true) or n:find("scriptsource", 1, true)
            or n:find("codebox", 1, true) then
            return 1
        end
        if sourceNames[n] then return 2 end
        if cls == "TextBox" and node.Parent == scr then return 3 end
        return nil
    end

    local function readTextCarrier(node)
        local cls = node.ClassName
        local text, how
        if cls == "StringValue" then
            local ok, v = pcall(function() return node.Value end)
            if ok and type(v) == "string" then text, how = v, "StringValue.Value" end
        else
            local rich = false
            pcall(function() rich = node.RichText == true end)
            local okT, raw = pcall(function() return node.Text end)
            if okT and type(raw) == "string" then
                if rich then
                    local okC, content = pcall(function() return node.ContentText end)
                    if okC and type(content) == "string" then
                        text, how = content, cls .. ".ContentText"
                    else
                        text, how = stripRichText(raw), cls .. ".Text"
                    end
                else
                    text, how = raw, cls .. ".Text"
                end
            end
        end
        return text, how
    end

    local function gatherLinked(scr)
        local out = {}
        local ok, kids = pcall(function() return scr:GetChildren() end)
        if not ok then return out, 0 end
        local queue = {}
        for _, k in ipairs(kids) do queue[#queue + 1] = {k, 1} end
        local qi, visited = 1, 0
        while queue[qi] and visited < CFG.LinkMaxNodes do
            local node, depth = queue[qi][1], queue[qi][2]
            qi += 1
            visited += 1
            local okr, rank = pcall(linkedRank, node, scr)
            if okr and rank then out[#out + 1] = {node = node, rank = rank} end
            if depth < CFG.LinkMaxDepth and not isScriptClass(node) then
                local okc, ch = pcall(function() return node:GetChildren() end)
                if okc then
                    for _, c in ipairs(ch) do queue[#queue + 1] = {c, depth + 1} end
                end
            end
        end
        return out, visited
    end

    local function providerLinkedText(scr, info)
        if not CFG.UseLinkedText then info.link = "DISABLED"; return nil end
        local cands = gatherLinked(scr)
        info.linkNodes = #cands
        if #cands == 0 then
            info.link = "NOT FOUND"
            return nil
        end
        local byRank, ranks = {}, {}
        for _, c in ipairs(cands) do
            if not byRank[c.rank] then byRank[c.rank] = {}; ranks[#ranks + 1] = c.rank end
            table.insert(byRank[c.rank], c.node)
        end
        table.sort(ranks)
        for _, rank in ipairs(ranks) do
            local first, firstHow, firstNode
            local conflict = false
            for _, node in ipairs(byRank[rank]) do
                local text, how = readTextCarrier(node)
                if type(text) == "string" and #text > 0 and plausibleSource(text, false) then
                    if not first then
                        first, firstHow, firstNode = text, how, node
                    elseif first ~= text then
                        conflict = true
                    end
                end
            end
            if first and not conflict then
                info.link = string.format("FOUND (%s, %s, %d byte)", firstNode.Name, firstHow, #first)
                return first, "LINKED_TEXT"
            end
        end
        info.link = "NOT FOUND"
        return nil
    end

    local function buildDmIndex()
        local S = Session
        if S.dm then return S.dm end
        local idx = {byName = {}, n = 0, state = "OK", truncated = false}
        S.dm = idx
        if not CFG.UseDataModelScan then idx.state = "DISABLED"; return idx end
        local ok, nodes = pcall(function() return game:GetDescendants() end)
        if not ok then idx.state = "FAILED"; return idx end
        local t0 = os.clock()
        for i, d in ipairs(nodes) do
            if i > CFG.DmMaxNodes then idx.truncated = true; break end
            if i % 5000 == 0 then
                if os.clock() - t0 > CFG.DmTimeBudget then idx.truncated = true; break end
                task.wait()
            end
            if d.ClassName == "StringValue" then
                local okv, v = pcall(function() return d.Value end)
                if okv and type(v) == "string" and plausibleSource(v, true) then
                    local nm = d.Name:lower()
                    local l = idx.byName[nm]
                    if not l then l = {}; idx.byName[nm] = l end
                    l[#l + 1] = v
                    idx.n += 1
                end
            end
        end
        return idx
    end

    local function providerDataModel(scr, info)
        local idx = buildDmIndex()
        if not nameIsUnique(scr) then info.dm = 0; return nil end
        local n = scr.Name:lower()
        local variants = {n, n .. "source", n .. "_source", n .. " source", n .. "code", n .. "_code"}
        local first, consistent, count = nil, true, 0
        for _, key in ipairs(variants) do
            local list = idx.byName[key]
            if list then
                for _, v in ipairs(list) do
                    count += 1
                    if not first then first = v elseif first ~= v then consistent = false end
                end
            end
        end
        info.dm = count
        if first and consistent then return first, "DATAMODEL_REGISTRY" end
        return nil
    end

    local PROVIDERS = {
        {"CAPTURED", providerCaptured},
        {"EDITOR_SERVICE", providerEditorService},
        {"PROPERTY", providerProperty},
        {"STORE", providerStore},
        {"LINKED_TEXT", providerLinkedText},
        {"STORAGE", providerStorage},
        {"DATAMODEL", providerDataModel},
    }

    local function readBest(scr, runAll)
        if not isLuaSource(scr) then return nil, "NOT_SCRIPT" end
        local S = Session
        if not runAll then
            local c = S.cache[scr]
            if c ~= nil then
                if c == false then return nil, "UNAVAILABLE" end
                return c, S.kind[scr]
            end
        end
        local info = getInfo(scr)
        local chosen, chosenKind
        for _, p in ipairs(PROVIDERS) do
            if chosen and not runAll then break end
            local ok, text, kind = pcall(p[2], scr, info)
            if ok and usableSource(text) then
                text = rejectGeneratedFailure(text)
                if text and not chosen then chosen, chosenKind = text, kind or p[1] end
            end
        end
        if chosen then
            S.cache[scr], S.kind[scr] = chosen, chosenKind
            info.found = {provider = chosenKind, length = #chosen}
            return chosen, chosenKind
        end
        S.cache[scr] = false
        S.kind[scr] = "UNAVAILABLE"
        return nil, "UNAVAILABLE"
    end

    function B.read(scr) return readBest(scr, false) end

    function B.collectScripts(root)
        local list, skipped = {}, 0
        if not root then return list, skipped end
        if isLuaSource(root) then
            if isSLInternal(root) then skipped += 1 else list[1] = root end
        end
        local ok, desc = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, d in ipairs(desc) do
                if isScriptClass(d) then
                    if isSLInternal(d) then skipped += 1 else list[#list + 1] = d end
                end
            end
        end
        return list, skipped
    end

    function B.collectInternalRoots(root)
        local list = {}
        if not root or not CFG.HideSLInternals then return list end
        local ok, desc = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, d in ipairs(desc) do
                if isSLInternalRoot(d) then list[#list + 1] = d end
            end
        end
        return list
    end

    function B.prefetch(root, progress)
        local scripts, skipped = B.collectScripts(root)
        local stats = {total = #scripts, exact = 0, unavailable = 0, kinds = {}, internal = skipped}
        local missing = {}
        for i, s in ipairs(scripts) do
            local text, kind = readBest(s, false)
            if text then
                stats.exact += 1
                stats.kinds[kind] = (stats.kinds[kind] or 0) + 1
            else
                stats.unavailable += 1
                local okN, full = pcall(function() return s:GetFullName() end)
                missing[#missing + 1] = okN and full or tostring(s.Name)
            end
            if progress and (i % 3 == 0 or i == #scripts) then pcall(progress, i, #scripts) end
            if i % 8 == 0 then task.wait() end
        end
        return stats, missing
    end

    return B
end)()

local readBestScriptSource = SourceBridge.read

local RBXLImporter = (function()
    if type(buffer) ~= "table" or type(buffer.create) ~= "function" or type(bit32) ~= "table" then
        return {
            unsupported = "Client Roblox ini tidak mendukung library buffer/bit32.",
            analyze = function() return {ok = false, err = "buffer tidak tersedia"} end,
            import = function() return {ok = false, err = "buffer tidak tersedia"} end,
            scanFiles = function() return {} end,
            readFile = function() return nil, "readfile tidak tersedia" end,
            formatReport = function() return "buffer tidak tersedia" end,
        }
    end

    local S = {}
    do
        local floor = math.floor
        local band, rshift, lshift = bit32.band, bit32.rshift, bit32.lshift
        local readu8, readu16, readu32 = buffer.readu8, buffer.readu16, buffer.readu32
        local writeu8 = buffer.writeu8
        local bcopy, bfill, bcreate = buffer.copy, buffer.fill, buffer.create

        S.pace = S.pace or function() end

        local POW2, MASK = {}, {}
        for i = 0, 52 do POW2[i] = 2 ^ i end
        for i = 0, 31 do MASK[i] = lshift(1, i) - 1 end
        MASK[32] = 4294967295

        local function copyMatch(dst, dp, off, ml)
            if off >= ml then
                bcopy(dst, dp, dst, dp - off, ml)
            elseif off == 1 then
                bfill(dst, dp, readu8(dst, dp - 1), ml)
            else
                local from, at, left = dp - off, dp, ml
                while left > 0 do
                    local n = (left < off) and left or off
                    bcopy(dst, at, dst, from, n)
                    at = at + n
                    left = left - n
                end
            end
        end
        S.copyMatch = copyMatch

        function S.lz4(src, sOff, sLen, dLen, stopAt)
            local cap = dLen
            if stopAt and stopAt < dLen then cap = stopAt end
            local dst = bcreate(cap > 0 and cap or 1)
            local sp, sEnd, dp = sOff, sOff + sLen, 0
            while sp < sEnd do
                local token = readu8(src, sp); sp = sp + 1
                local lit = rshift(token, 4)
                if lit == 15 then
                    local b
                    repeat
                        b = readu8(src, sp); sp = sp + 1
                        lit = lit + b
                    until b ~= 255
                end
                if lit > 0 then
                    if sp + lit > sEnd or dp + lit > dLen then error("LZ4: literal melewati batas data", 0) end
                    if dp + lit >= cap and cap < dLen then
                        bcopy(dst, dp, src, sp, cap - dp)
                        return dst
                    end
                    bcopy(dst, dp, src, sp, lit)
                    sp = sp + lit
                    dp = dp + lit
                end
                if sp >= sEnd then break end
                local off = readu16(src, sp); sp = sp + 2
                if off == 0 or off > dp then error("LZ4: offset tidak valid", 0) end
                local ml = band(token, 15)
                if ml == 15 then
                    local b
                    repeat
                        b = readu8(src, sp); sp = sp + 1
                        ml = ml + b
                    until b ~= 255
                end
                ml = ml + 4
                if dp + ml > dLen then error("LZ4: match melewati batas data", 0) end
                if dp + ml >= cap and cap < dLen then
                    copyMatch(dst, dp, off, cap - dp)
                    return dst
                end
                copyMatch(dst, dp, off, ml)
                dp = dp + ml
            end
            if dp ~= dLen and not (stopAt and dp >= cap) then
                error("LZ4: ukuran hasil tidak cocok (" .. dp .. " dari " .. dLen .. ")", 0)
            end
            return dst
        end

        local function highbit(x)
            local n = 0
            while x > 1 do x = rshift(x, 1); n = n + 1 end
            return n
        end

        local LL_BASE, LL_BITS, ML_BASE, ML_BITS = {}, {}, {}, {}
        do
            for i = 0, 15 do LL_BASE[i] = i; LL_BITS[i] = 0 end
            local lb = {16,18,20,22,24,28,32,40,48,64,128,256,512,1024,2048,4096,8192,16384,32768,65536}
            local lbits = {1,1,1,1,2,2,3,3,4,6,7,8,9,10,11,12,13,14,15,16}
            for i = 1, 20 do LL_BASE[15 + i] = lb[i]; LL_BITS[15 + i] = lbits[i] end
            for i = 0, 31 do ML_BASE[i] = i + 3; ML_BITS[i] = 0 end
            local mb = {35,37,39,41,43,47,51,59,67,83,99,131,259,515,1027,2051,4099,8195,16387,32771,65539}
            local mbits = {1,1,1,1,2,2,3,3,4,4,5,7,8,9,10,11,12,13,14,15,16}
            for i = 1, 21 do ML_BASE[31 + i] = mb[i]; ML_BITS[31 + i] = mbits[i] end
        end

        local LL_DEFAULT = {[0]=4,3,2,2,2,2,2,2,2,2,2,2,2,1,1,1,2,2,2,2,2,2,2,2,2,3,2,1,1,1,1,1,-1,-1,-1,-1}
        local OF_DEFAULT = {[0]=1,1,1,1,1,1,2,2,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,-1,-1,-1,-1,-1}
        local ML_DEFAULT = {[0]=1,4,3,2,2,2,2,2,2}
        for i = 9, 45 do ML_DEFAULT[i] = 1 end
        for i = 46, 52 do ML_DEFAULT[i] = -1 end

        local function buildFSE(norm, maxSym, al)
            local size = lshift(1, al)
            local symAt, nextState = {}, {}
            local high = size - 1
            for s = 0, maxSym do
                local c = norm[s] or 0
                if c == -1 then
                    symAt[high] = s
                    high = high - 1
                    nextState[s] = 1
                else
                    nextState[s] = c
                end
            end
            local step = rshift(size, 1) + rshift(size, 3) + 3
            local mask = size - 1
            local pos = 0
            for s = 0, maxSym do
                local c = norm[s] or 0
                for _ = 1, c do
                    symAt[pos] = s
                    pos = band(pos + step, mask)
                    while pos > high do pos = band(pos + step, mask) end
                end
            end
            local sym, nb, base = {}, {}, {}
            for u = 0, size - 1 do
                local s = symAt[u]
                if s == nil then error("ZSTD: distribusi FSE tidak valid", 0) end
                local ns = nextState[s]
                nextState[s] = ns + 1
                local bits = al - highbit(ns)
                sym[u + 1] = s
                nb[u + 1] = bits
                base[u + 1] = lshift(ns, bits) - size
            end
            return {al = al, sym = sym, nb = nb, base = base}
        end

        local PREDEF = {}
        local function predefined(kind)
            local t = PREDEF[kind]
            if t then return t end
            if kind == "ll" then t = buildFSE(LL_DEFAULT, 35, 6)
            elseif kind == "of" then t = buildFSE(OF_DEFAULT, 28, 5)
            else t = buildFSE(ML_DEFAULT, 52, 6) end
            PREDEF[kind] = t
            return t
        end

        local function rleTable(symbol)
            return {al = 0, sym = {symbol}, nb = {0}, base = {0}}
        end

        local function fwdBits(src, pos, bitPos, n, limit)
            local p = pos + rshift(bitPos, 3)
            local sh = band(bitPos, 7)
            local b0 = (p < limit) and readu8(src, p) or 0
            local b1 = (p + 1 < limit) and readu8(src, p + 1) or 0
            local b2 = (p + 2 < limit) and readu8(src, p + 2) or 0
            local v = b0 + b1 * 256 + b2 * 65536
            return band(rshift(v, sh), MASK[n])
        end

        local function readFSE(src, pos, limit, maxSym, maxAL)
            local al = fwdBits(src, pos, 0, 4, limit) + 5
            if al > maxAL then error("ZSTD: accuracy log FSE terlalu besar", 0) end
            local bitPos = 4
            local remaining = lshift(1, al) + 1
            local threshold = lshift(1, al)
            local nbBits = al + 1
            local norm = {}
            local sym = 0
            local prev0 = false
            while remaining > 1 and sym <= maxSym do
                if prev0 then
                    local rep
                    repeat
                        rep = fwdBits(src, pos, bitPos, 2, limit)
                        bitPos = bitPos + 2
                        sym = sym + rep
                    until rep ~= 3
                    if sym > maxSym then error("ZSTD: simbol FSE melebihi batas", 0) end
                end
                local mx = (2 * threshold - 1) - remaining
                local v = fwdBits(src, pos, bitPos, nbBits, limit)
                local count
                if band(v, threshold - 1) < mx then
                    count = band(v, threshold - 1)
                    bitPos = bitPos + nbBits - 1
                else
                    count = v
                    if count >= threshold then count = count - mx end
                    bitPos = bitPos + nbBits
                end
                count = count - 1
                if count < 0 then remaining = remaining - 1 else remaining = remaining - count end
                norm[sym] = count
                sym = sym + 1
                prev0 = (count == 0)
                while remaining < threshold do
                    nbBits = nbBits - 1
                    threshold = rshift(threshold, 1)
                end
            end
            if remaining ~= 1 then error("ZSTD: tabel FSE rusak", 0) end
            return buildFSE(norm, sym - 1, al), pos + rshift(bitPos + 7, 3)
        end

        local function initBack(buf, start, size)
            if size < 1 then error("ZSTD: bitstream kosong", 0) end
            local last = readu8(buf, start + size - 1)
            if last == 0 then error("ZSTD: bitstream tidak valid", 0) end
            local hb = 7
            while band(rshift(last, hb), 1) == 0 do hb = hb - 1 end
            return (size - 1) * 8 + hb
        end

        local function readBack(buf, start, bp, n)
            if n == 0 then return 0, bp end
            local lo = bp - n
            if lo >= 0 then
                local p = start + rshift(lo, 3)
                local sh = band(lo, 7)
                local need = sh + n
                local v = readu8(buf, p)
                if need > 8 then v = v + readu8(buf, p + 1) * 256 end
                if need > 16 then v = v + readu8(buf, p + 2) * 65536 end
                if need > 24 then v = v + readu8(buf, p + 3) * 16777216 end
                if need <= 32 then
                    return band(rshift(v, sh), MASK[n]), lo
                end
                v = v + readu8(buf, p + 4) * 4294967296
                return floor(v / POW2[sh]) % POW2[n], lo
            end
            if bp <= 0 then return 0, lo end
            local v = readu8(buf, start)
            if bp > 8 then v = v + readu8(buf, start + 1) * 256 end
            if bp > 16 then v = v + readu8(buf, start + 2) * 65536 end
            if bp > 24 then v = v + readu8(buf, start + 3) * 16777216 end
            return band(v, MASK[bp]) * POW2[-lo], lo
        end

        local function decodeFSEWeights(buf, pos, compSize)
            local limit = pos + compSize
            local tab, p2 = readFSE(buf, pos, limit, 255, 6)
            local sStart, sSize = p2, limit - p2
            if sSize <= 0 then error("ZSTD: bobot Huffman tanpa bitstream", 0) end
            local bp = initBack(buf, sStart, sSize)
            local al = tab.al
            local sym, nbA, baseA = tab.sym, tab.nb, tab.base
            local s1, s2
            s1, bp = readBack(buf, sStart, bp, al)
            s2, bp = readBack(buf, sStart, bp, al)
            local weights, nw = {}, 0
            local v
            while true do
                weights[nw] = sym[s1 + 1]; nw = nw + 1
                v, bp = readBack(buf, sStart, bp, nbA[s1 + 1])
                s1 = baseA[s1 + 1] + v
                if bp < 0 then
                    weights[nw] = sym[s2 + 1]; nw = nw + 1
                    break
                end
                weights[nw] = sym[s2 + 1]; nw = nw + 1
                v, bp = readBack(buf, sStart, bp, nbA[s2 + 1])
                s2 = baseA[s2 + 1] + v
                if bp < 0 then
                    weights[nw] = sym[s1 + 1]; nw = nw + 1
                    break
                end
                if nw > 255 then error("ZSTD: bobot Huffman terlalu banyak", 0) end
            end
            return weights, nw
        end

        local function huffFromWeights(weights, nw)
            local total = 0
            for i = 0, nw - 1 do
                local w = weights[i]
                if w > 12 then error("ZSTD: bobot Huffman tidak valid", 0) end
                if w > 0 then total = total + lshift(1, w - 1) end
            end
            if total == 0 then error("ZSTD: bobot Huffman kosong", 0) end
            local maxBits = highbit(total) + 1
            if maxBits > 12 then error("ZSTD: Huffman terlalu dalam", 0) end
            local left = lshift(1, maxBits) - total
            local lw = highbit(left) + 1
            if lshift(1, lw - 1) ~= left then error("ZSTD: jumlah bobot Huffman bukan pangkat dua", 0) end
            weights[nw] = lw
            local ns = nw + 1
            local rankCount, rankStart = {}, {}
            for w = 1, maxBits do rankCount[w] = 0 end
            for i = 0, ns - 1 do
                local w = weights[i]
                if w > 0 then rankCount[w] = rankCount[w] + 1 end
            end
            local acc = 0
            for w = 1, maxBits do
                rankStart[w] = acc
                acc = acc + rankCount[w] * lshift(1, w - 1)
            end
            local hsym, hnb = {}, {}
            for i = 0, ns - 1 do
                local w = weights[i]
                if w > 0 then
                    local len = lshift(1, w - 1)
                    local nb = maxBits + 1 - w
                    for u = rankStart[w], rankStart[w] + len - 1 do
                        hsym[u + 1] = i
                        hnb[u + 1] = nb
                    end
                    rankStart[w] = rankStart[w] + len
                end
            end
            return {maxBits = maxBits, sym = hsym, nb = hnb}
        end

        local function readHuffTree(buf, pos)
            local hb = readu8(buf, pos)
            local weights, nw, consumed
            if hb >= 128 then
                nw = hb - 127
                weights = {}
                for i = 0, nw - 1 do
                    local byte = readu8(buf, pos + 1 + rshift(i, 1))
                    weights[i] = (band(i, 1) == 0) and rshift(byte, 4) or band(byte, 15)
                end
                consumed = 1 + rshift(nw + 1, 1)
            else
                weights, nw = decodeFSEWeights(buf, pos + 1, hb)
                consumed = 1 + hb
            end
            return huffFromWeights(weights, nw), consumed
        end

        local function decodeHuffStream(buf, start, size, huff, out, outOff, count)
            local bp = initBack(buf, start, size)
            local maxBits = huff.maxBits
            local hsym, hnb = huff.sym, huff.nb
            local mask = MASK[maxBits]
            for i = 0, count - 1 do
                local lo = bp - maxBits
                local v
                if lo >= 0 then
                    local p = start + rshift(lo, 3)
                    local x = readu8(buf, p) + readu8(buf, p + 1) * 256 + readu8(buf, p + 2) * 65536
                    v = band(rshift(x, band(lo, 7)), mask)
                elseif bp > 0 then
                    local x = readu8(buf, start) + readu8(buf, start + 1) * 256
                    v = band(x, MASK[bp]) * POW2[-lo]
                else
                    v = 0
                end
                local idx = v + 1
                writeu8(out, outOff + i, hsym[idx])
                bp = bp - hnb[idx]
            end
            if bp ~= 0 then error("ZSTD: aliran Huffman tidak habis tepat", 0) end
        end

        local function decodeLiterals(buf, pos, ctx)
            local b0 = readu8(buf, pos)
            local ltype = band(b0, 3)
            local sf = band(rshift(b0, 2), 3)
            if ltype <= 1 then
                local regen, hdr
                if sf == 0 or sf == 2 then
                    regen = rshift(b0, 3); hdr = 1
                elseif sf == 1 then
                    regen = rshift(b0, 4) + readu8(buf, pos + 1) * 16; hdr = 2
                else
                    regen = rshift(b0, 4) + readu8(buf, pos + 1) * 16 + readu8(buf, pos + 2) * 4096; hdr = 3
                end
                if ltype == 0 then
                    return buf, pos + hdr, regen, pos + hdr + regen
                end
                local tmp = bcreate(regen > 0 and regen or 1)
                if regen > 0 then bfill(tmp, 0, readu8(buf, pos + hdr), regen) end
                return tmp, 0, regen, pos + hdr + 1
            end
            local hdr, regen, comp, nstreams
            if sf <= 1 then
                local v = b0 + readu8(buf, pos + 1) * 256 + readu8(buf, pos + 2) * 65536
                hdr = 3
                regen = band(rshift(v, 4), 1023)
                comp = band(rshift(v, 14), 1023)
                nstreams = (sf == 0) and 1 or 4
            elseif sf == 2 then
                local v = readu32(buf, pos)
                hdr = 4
                regen = band(rshift(v, 4), 16383)
                comp = band(rshift(v, 18), 16383)
                nstreams = 4
            else
                local v0 = readu32(buf, pos)
                local v1 = readu8(buf, pos + 4)
                hdr = 5
                regen = band(rshift(v0, 4), 262143)
                comp = rshift(v0, 22) + v1 * 1024
                nstreams = 4
            end
            local sStart = pos + hdr
            local sSize = comp
            local huff
            if ltype == 2 then
                local used
                huff, used = readHuffTree(buf, sStart)
                sStart = sStart + used
                sSize = comp - used
                ctx.huff = huff
            else
                huff = ctx.huff
                if not huff then error("ZSTD: literal treeless tanpa tabel Huffman sebelumnya", 0) end
            end
            if sSize < 1 then error("ZSTD: stream literal kosong", 0) end
            local out = ctx.lit
            if not out or buffer.len(out) < regen then
                out = bcreate(regen < 131072 and 131072 or regen)
                ctx.lit = out
            end
            if nstreams == 1 then
                decodeHuffStream(buf, sStart, sSize, huff, out, 0, regen)
            else
                local s1 = readu16(buf, sStart)
                local s2 = readu16(buf, sStart + 2)
                local s3 = readu16(buf, sStart + 4)
                local s4 = sSize - 6 - s1 - s2 - s3
                if s4 < 1 then error("ZSTD: ukuran stream literal tidak valid", 0) end
                local seg = floor((regen + 3) / 4)
                local p = sStart + 6
                decodeHuffStream(buf, p, s1, huff, out, 0, seg)
                decodeHuffStream(buf, p + s1, s2, huff, out, seg, seg)
                decodeHuffStream(buf, p + s1 + s2, s3, huff, out, seg * 2, seg)
                decodeHuffStream(buf, p + s1 + s2 + s3, s4, huff, out, seg * 3, regen - seg * 3)
            end
            return out, 0, regen, pos + hdr + comp
        end

        local function pickTable(mode, kind, buf, pos, limit, maxSym, maxAL, ctx)
            local t
            if mode == 0 then
                t = predefined(kind)
            elseif mode == 1 then
                t = rleTable(readu8(buf, pos))
                pos = pos + 1
            elseif mode == 2 then
                t, pos = readFSE(buf, pos, limit, maxSym, maxAL)
            else
                t = ctx[kind]
                if not t then error("ZSTD: repeat mode tanpa tabel sebelumnya", 0) end
            end
            ctx[kind] = t
            return t, pos
        end

        local function decodeBlock(buf, pos, blockEnd, dst, dp, dLen, ctx)
            local litBuf, litOff, litLen
            litBuf, litOff, litLen, pos = decodeLiterals(buf, pos, ctx)
            local b0 = readu8(buf, pos); pos = pos + 1
            local nbSeq
            if b0 == 0 then
                nbSeq = 0
            elseif b0 < 128 then
                nbSeq = b0
            elseif b0 < 255 then
                nbSeq = (b0 - 128) * 256 + readu8(buf, pos); pos = pos + 1
            else
                nbSeq = readu8(buf, pos) + readu8(buf, pos + 1) * 256 + 32512; pos = pos + 2
            end
            local lp = 0
            if nbSeq > 0 then
                local modes = readu8(buf, pos); pos = pos + 1
                local ll, of, ml
                ll, pos = pickTable(rshift(modes, 6), "ll", buf, pos, blockEnd, 35, 9, ctx)
                of, pos = pickTable(band(rshift(modes, 4), 3), "of", buf, pos, blockEnd, 31, 8, ctx)
                ml, pos = pickTable(band(rshift(modes, 2), 3), "ml", buf, pos, blockEnd, 52, 9, ctx)
                local sStart, sSize = pos, blockEnd - pos
                local bp = initBack(buf, sStart, sSize)
                local llSym, llNb, llBase = ll.sym, ll.nb, ll.base
                local ofSym, ofNb, ofBase = of.sym, of.nb, of.base
                local mlSym, mlNb, mlBase = ml.sym, ml.nb, ml.base
                local sLL, sOF, sML
                sLL, bp = readBack(buf, sStart, bp, ll.al)
                sOF, bp = readBack(buf, sStart, bp, of.al)
                sML, bp = readBack(buf, sStart, bp, ml.al)
                local rep1, rep2, rep3 = ctx.rep1, ctx.rep2, ctx.rep3
                for i = 1, nbSeq do
                    local ofCode = ofSym[sOF + 1]
                    local mlCode = mlSym[sML + 1]
                    local llCode = llSym[sLL + 1]
                    local v
                    local ofv
                    v, bp = readBack(buf, sStart, bp, ofCode)
                    ofv = POW2[ofCode] + v
                    local mlen
                    v, bp = readBack(buf, sStart, bp, ML_BITS[mlCode])
                    mlen = ML_BASE[mlCode] + v
                    local llen
                    v, bp = readBack(buf, sStart, bp, LL_BITS[llCode])
                    llen = LL_BASE[llCode] + v
                    local off
                    if ofv > 3 then
                        off = ofv - 3
                        rep3 = rep2; rep2 = rep1; rep1 = off
                    elseif llen == 0 then
                        if ofv == 1 then
                            off = rep2; rep2 = rep1; rep1 = off
                        elseif ofv == 2 then
                            off = rep3; rep3 = rep2; rep2 = rep1; rep1 = off
                        else
                            off = rep1 - 1; rep3 = rep2; rep2 = rep1; rep1 = off
                        end
                    else
                        if ofv == 1 then
                            off = rep1
                        elseif ofv == 2 then
                            off = rep2; rep2 = rep1; rep1 = off
                        else
                            off = rep3; rep3 = rep2; rep2 = rep1; rep1 = off
                        end
                    end
                    if llen > 0 then
                        if lp + llen > litLen or dp + llen > dLen then error("ZSTD: literal melewati batas", 0) end
                        bcopy(dst, dp, litBuf, litOff + lp, llen)
                        lp = lp + llen
                        dp = dp + llen
                    end
                    if off < 1 or off > dp then error("ZSTD: offset melebihi history", 0) end
                    if dp + mlen > dLen then error("ZSTD: match melewati batas", 0) end
                    copyMatch(dst, dp, off, mlen)
                    dp = dp + mlen
                    if i < nbSeq then
                        v, bp = readBack(buf, sStart, bp, llNb[sLL + 1]); sLL = llBase[sLL + 1] + v
                        v, bp = readBack(buf, sStart, bp, mlNb[sML + 1]); sML = mlBase[sML + 1] + v
                        v, bp = readBack(buf, sStart, bp, ofNb[sOF + 1]); sOF = ofBase[sOF + 1] + v
                    end
                end
                if bp < 0 then error("ZSTD: bitstream sequence overflow", 0) end
                ctx.rep1, ctx.rep2, ctx.rep3 = rep1, rep2, rep3
            end
            local rest = litLen - lp
            if rest > 0 then
                if dp + rest > dLen then error("ZSTD: literal sisa melewati batas", 0) end
                bcopy(dst, dp, litBuf, litOff + lp, rest)
                dp = dp + rest
            end
            return dp
        end

        function S.zstd(src, sOff, sLen, dLen, stopAt)
            local buf = bcreate(sLen + 8)
            bcopy(buf, 0, src, sOff, sLen)
            local cap = dLen
            if stopAt and stopAt + 131072 < dLen then cap = stopAt + 131072 end
            local dst = bcreate(cap > 0 and cap or 1)
            local pos, dp = 0, 0
            while pos + 4 <= sLen and dp < cap do
                local magic = readu32(buf, pos)
                if magic == 4247762216 then
                    local fhd = readu8(buf, pos + 4)
                    pos = pos + 5
                    local fcsFlag = rshift(fhd, 6)
                    local single = band(rshift(fhd, 5), 1)
                    local hasSum = band(rshift(fhd, 2), 1)
                    local didFlag = band(fhd, 3)
                    if single == 0 then pos = pos + 1 end
                    if didFlag == 1 then pos = pos + 1 elseif didFlag == 2 then pos = pos + 2 elseif didFlag == 3 then pos = pos + 4 end
                    if fcsFlag == 0 then
                        if single == 1 then pos = pos + 1 end
                    elseif fcsFlag == 1 then pos = pos + 2
                    elseif fcsFlag == 2 then pos = pos + 4
                    else pos = pos + 8 end
                    local ctx = {rep1 = 1, rep2 = 4, rep3 = 8}
                    while true do
                        local h = readu8(buf, pos) + readu8(buf, pos + 1) * 256 + readu8(buf, pos + 2) * 65536
                        pos = pos + 3
                        local last = band(h, 1)
                        local btype = band(rshift(h, 1), 3)
                        local bsize = rshift(h, 3)
                        if btype == 0 then
                            if dp + bsize > cap then error("ZSTD: blok raw melewati batas", 0) end
                            bcopy(dst, dp, buf, pos, bsize)
                            dp = dp + bsize
                            pos = pos + bsize
                        elseif btype == 1 then
                            if dp + bsize > cap then error("ZSTD: blok RLE melewati batas", 0) end
                            if bsize > 0 then bfill(dst, dp, readu8(buf, pos), bsize) end
                            dp = dp + bsize
                            pos = pos + 1
                        elseif btype == 2 then
                            dp = decodeBlock(buf, pos, pos + bsize, dst, dp, cap, ctx)
                            pos = pos + bsize
                        else
                            error("ZSTD: tipe blok tidak dikenal", 0)
                        end
                        if last == 1 then break end
                        if stopAt and dp >= stopAt then return dst end
                    end
                    if hasSum == 1 then pos = pos + 4 end
                elseif band(magic, 4294967280) == 407710288 then
                    pos = pos + 8 + readu32(buf, pos + 4)
                else
                    error("ZSTD: magic frame tidak dikenal", 0)
                end
            end
            if dp ~= cap and not (stopAt and dp >= cap) then
                error("ZSTD: ukuran hasil tidak cocok (" .. dp .. " dari " .. cap .. ")", 0)
            end
            return dst
        end

        function S.decompress(src, sOff, sLen, dLen, stopAt)
            if sLen >= 4 and readu32(src, sOff) == 4247762216 then
                return S.zstd(src, sOff, sLen, dLen, stopAt)
            end
            return S.lz4(src, sOff, sLen, dLen, stopAt)
        end
    end

    do
        local band, rshift, rrotate = bit32.band, bit32.rshift, bit32.rrotate
        local readu8, readu16, readi16, readi32 = buffer.readu8, buffer.readu16, buffer.readi16, buffer.readi32
        local readf32, readf64, readstring = buffer.readf32, buffer.readf64, buffer.readstring
        local wu32 = buffer.writeu32
        local SIG = "<roblox!\137\255\r\n\26\n"
        S.NIL = {}

        local CF_IDS = {
            [0x02] = {1,0,0, 0,1,0, 0,0,1},
            [0x03] = {1,0,0, 0,0,-1, 0,1,0},
            [0x05] = {1,0,0, 0,-1,0, 0,0,-1},
            [0x06] = {1,0,0, 0,0,1, 0,-1,0},
            [0x07] = {0,1,0, 1,0,0, 0,0,-1},
            [0x09] = {0,0,1, 1,0,0, 0,1,0},
            [0x0A] = {0,-1,0, 1,0,0, 0,0,1},
            [0x0C] = {0,0,-1, 1,0,0, 0,-1,0},
            [0x0D] = {0,1,0, 0,0,1, 1,0,0},
            [0x0E] = {0,0,-1, 0,1,0, 1,0,0},
            [0x10] = {0,-1,0, 0,0,-1, 1,0,0},
            [0x11] = {0,0,1, 0,-1,0, 1,0,0},
            [0x14] = {-1,0,0, 0,1,0, 0,0,-1},
            [0x15] = {-1,0,0, 0,0,1, 0,1,0},
            [0x17] = {-1,0,0, 0,-1,0, 0,0,1},
            [0x18] = {-1,0,0, 0,0,-1, 0,-1,0},
            [0x19] = {0,1,0, -1,0,0, 0,0,1},
            [0x1B] = {0,0,-1, -1,0,0, 0,1,0},
            [0x1C] = {0,-1,0, -1,0,0, 0,0,-1},
            [0x1E] = {0,0,1, -1,0,0, 0,-1,0},
            [0x1F] = {0,1,0, 0,0,-1, -1,0,0},
            [0x20] = {0,0,1, 0,1,0, -1,0,0},
            [0x22] = {0,-1,0, 0,0,1, -1,0,0},
            [0x23] = {0,0,-1, 0,-1,0, -1,0,0},
        }
        S.CF_IDS = CF_IDS

        local F32 = buffer.create(8)
        local function be32(cb, base, n, i)
            return ((readu8(cb, base + i) * 256 + readu8(cb, base + n + i)) * 256
                + readu8(cb, base + 2 * n + i)) * 256 + readu8(cb, base + 3 * n + i)
        end
        local function rfloat(cb, base, n, i)
            wu32(F32, 0, rrotate(be32(cb, base, n, i), 1))
            return readf32(F32, 0)
        end
        local function rint(cb, base, n, i)
            local v = be32(cb, base, n, i)
            local h = rshift(v, 1)
            if band(v, 1) == 1 then return -h - 1 end
            return h
        end
        S.rint, S.be32, S.rfloat = rint, be32, rfloat

        local G = {}
        G[0x01] = function(cb, p0, pEnd, n)
            local offs, lens = {}, {}
            local p = p0
            for i = 1, n do
                if p + 4 > pEnd then error("PROP String terpotong", 0) end
                local len = readu32(cb, p)
                if p + 4 + len > pEnd then error("PROP String terpotong", 0) end
                offs[i] = p + 4
                lens[i] = len
                p = p + 4 + len
            end
            return function(i) return readstring(cb, offs[i + 1], lens[i + 1]) end
        end
        G[0x02] = function(cb, p0) return function(i) return readu8(cb, p0 + i) ~= 0 end end
        G[0x03] = function(cb, p0, pEnd, n) return function(i) return rint(cb, p0, n, i) end end
        G[0x04] = function(cb, p0, pEnd, n) return function(i) return rfloat(cb, p0, n, i) end end
        G[0x05] = function(cb, p0) return function(i) return readf64(cb, p0 + 8 * i) end end
        G[0x06] = function(cb, p0, pEnd, n)
            return function(i) return UDim.new(rfloat(cb, p0, n, i), rint(cb, p0 + 4 * n, n, i)) end
        end
        G[0x07] = function(cb, p0, pEnd, n)
            return function(i)
                return UDim2.new(rfloat(cb, p0, n, i), rint(cb, p0 + 8 * n, n, i),
                    rfloat(cb, p0 + 4 * n, n, i), rint(cb, p0 + 12 * n, n, i))
            end
        end
        G[0x08] = function(cb, p0)
            return function(i)
                local b = p0 + 24 * i
                return Ray.new(Vector3.new(readf32(cb, b), readf32(cb, b + 4), readf32(cb, b + 8)),
                    Vector3.new(readf32(cb, b + 12), readf32(cb, b + 16), readf32(cb, b + 20)))
            end
        end
        G[0x09] = function(cb, p0)
            return function(i)
                local v = readu8(cb, p0 + i)
                local list = {}
                if band(v, 1) ~= 0 then list[#list + 1] = Enum.NormalId.Front end
                if band(v, 2) ~= 0 then list[#list + 1] = Enum.NormalId.Bottom end
                if band(v, 4) ~= 0 then list[#list + 1] = Enum.NormalId.Left end
                if band(v, 8) ~= 0 then list[#list + 1] = Enum.NormalId.Back end
                if band(v, 16) ~= 0 then list[#list + 1] = Enum.NormalId.Top end
                if band(v, 32) ~= 0 then list[#list + 1] = Enum.NormalId.Right end
                return Faces.new(table.unpack(list))
            end
        end
        G[0x0a] = function(cb, p0)
            return function(i)
                local v = readu8(cb, p0 + i)
                local list = {}
                if band(v, 1) ~= 0 then list[#list + 1] = Enum.Axis.X end
                if band(v, 2) ~= 0 then list[#list + 1] = Enum.Axis.Y end
                if band(v, 4) ~= 0 then list[#list + 1] = Enum.Axis.Z end
                return Axes.new(table.unpack(list))
            end
        end
        G[0x0b] = function(cb, p0, pEnd, n)
            return function(i)
                local num = be32(cb, p0, n, i)
                local ok, bc = pcall(BrickColor.new, num)
                if ok then return bc end
                return BrickColor.new(194)
            end
        end
        G[0x0c] = function(cb, p0, pEnd, n)
            return function(i) return Color3.new(rfloat(cb, p0, n, i), rfloat(cb, p0 + 4 * n, n, i), rfloat(cb, p0 + 8 * n, n, i)) end
        end
        G[0x0d] = function(cb, p0, pEnd, n)
            return function(i) return Vector2.new(rfloat(cb, p0, n, i), rfloat(cb, p0 + 4 * n, n, i)) end
        end
        G[0x0e] = function(cb, p0, pEnd, n)
            return function(i) return Vector3.new(rfloat(cb, p0, n, i), rfloat(cb, p0 + 4 * n, n, i), rfloat(cb, p0 + 8 * n, n, i)) end
        end

        local function cframeColumn(cb, p0, n)
            local ids, rots = {}, {}
            local p = p0
            for i = 1, n do
                local id = readu8(cb, p)
                p = p + 1
                ids[i] = id
                if id == 0 then
                    rots[i] = p
                    p = p + 36
                end
            end
            local pos = p
            local function get(i)
                local x, y, z = rfloat(cb, pos, n, i), rfloat(cb, pos + 4 * n, n, i), rfloat(cb, pos + 8 * n, n, i)
                local id = ids[i + 1]
                if id == 0 then
                    local r = rots[i + 1]
                    return CFrame.new(x, y, z,
                        readf32(cb, r), readf32(cb, r + 4), readf32(cb, r + 8),
                        readf32(cb, r + 12), readf32(cb, r + 16), readf32(cb, r + 20),
                        readf32(cb, r + 24), readf32(cb, r + 28), readf32(cb, r + 32))
                end
                local m = CF_IDS[id]
                if id == 2 or not m then return CFrame.new(x, y, z) end
                return CFrame.new(x, y, z, m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9])
            end
            return get, pos + 12 * n
        end

        G[0x10] = function(cb, p0, pEnd, n) return cframeColumn(cb, p0, n) end
        G[0x12] = function(cb, p0, pEnd, n) return function(i) return be32(cb, p0, n, i) end end
        G[0x13] = function(cb, p0, pEnd, n)
            local arr, acc = {}, 0
            for i = 0, n - 1 do
                acc = acc + rint(cb, p0, n, i)
                arr[i + 1] = acc
            end
            return function(i) return arr[i + 1] end
        end
        G[0x14] = function(cb, p0)
            return function(i)
                local b = p0 + 6 * i
                return Vector3int16.new(readi16(cb, b), readi16(cb, b + 2), readi16(cb, b + 4))
            end
        end
        G[0x15] = function(cb, p0, pEnd, n)
            local offs, cnts = {}, {}
            local p = p0
            for i = 1, n do
                local c = readu32(cb, p)
                offs[i] = p + 4
                cnts[i] = c
                p = p + 4 + c * 12
            end
            return function(i)
                local b, c = offs[i + 1], cnts[i + 1]
                local kps = {}
                for k = 0, c - 1 do
                    local q = b + k * 12
                    kps[k + 1] = NumberSequenceKeypoint.new(readf32(cb, q), readf32(cb, q + 4), readf32(cb, q + 8))
                end
                local ok, ns = pcall(NumberSequence.new, kps)
                if ok then return ns end
                return NumberSequence.new(0)
            end
        end
        G[0x16] = function(cb, p0, pEnd, n)
            local offs, cnts = {}, {}
            local p = p0
            for i = 1, n do
                local c = readu32(cb, p)
                offs[i] = p + 4
                cnts[i] = c
                p = p + 4 + c * 20
            end
            return function(i)
                local b, c = offs[i + 1], cnts[i + 1]
                local kps = {}
                for k = 0, c - 1 do
                    local q = b + k * 20
                    kps[k + 1] = ColorSequenceKeypoint.new(readf32(cb, q), Color3.new(readf32(cb, q + 4), readf32(cb, q + 8), readf32(cb, q + 12)))
                end
                local ok, cs = pcall(ColorSequence.new, kps)
                if ok then return cs end
                return ColorSequence.new(Color3.new(1, 1, 1))
            end
        end
        G[0x17] = function(cb, p0)
            return function(i)
                local a, b = readf32(cb, p0 + 8 * i), readf32(cb, p0 + 8 * i + 4)
                local ok, nr = pcall(NumberRange.new, a, b)
                if ok then return nr end
                return NumberRange.new(0, 0)
            end
        end
        G[0x18] = function(cb, p0, pEnd, n)
            return function(i)
                return Rect.new(rfloat(cb, p0, n, i), rfloat(cb, p0 + 4 * n, n, i), rfloat(cb, p0 + 8 * n, n, i), rfloat(cb, p0 + 12 * n, n, i))
            end
        end
        G[0x19] = function(cb, p0, pEnd, n)
            local offs, flags = {}, {}
            local p = p0
            for i = 1, n do
                local f = readu8(cb, p)
                flags[i] = f
                offs[i] = p + 1
                p = p + 1
                if band(f, 1) ~= 0 then
                    p = p + 20
                    if band(f, 2) ~= 0 then p = p + 4 end
                end
            end
            return function(i)
                local f = flags[i + 1]
                if band(f, 1) == 0 then return S.NIL end
                local b = offs[i + 1]
                local ok, pp
                if band(f, 2) ~= 0 then
                    ok, pp = pcall(PhysicalProperties.new, readf32(cb, b), readf32(cb, b + 4), readf32(cb, b + 8), readf32(cb, b + 12), readf32(cb, b + 16), readf32(cb, b + 20))
                end
                if not ok then
                    ok, pp = pcall(PhysicalProperties.new, readf32(cb, b), readf32(cb, b + 4), readf32(cb, b + 8), readf32(cb, b + 12), readf32(cb, b + 16))
                end
                if ok then return pp end
                return S.NIL
            end
        end
        G[0x1a] = function(cb, p0, pEnd, n)
            return function(i) return Color3.fromRGB(readu8(cb, p0 + i), readu8(cb, p0 + n + i), readu8(cb, p0 + 2 * n + i)) end
        end
        G[0x1b] = function(cb, p0, pEnd, n)
            return function(i)
                local v = 0
                for k = 0, 7 do v = v * 256 + readu8(cb, p0 + k * n + i) end
                local low = v % 2
                local half = (v - low) / 2
                if low == 1 then return -(half + 1) end
                return half
            end
        end
        G[0x1c] = function(cb, p0, pEnd, n, model)
            local sstr = model and model.sstr or {}
            return function(i) return sstr[be32(cb, p0, n, i) + 1] end
        end
        G[0x1e] = function(cb, p0, pEnd, n)
            if readu8(cb, p0) ~= 0x10 then error("OptionalCoordinateFrame: tipe CFrame tidak ditemukan", 0) end
            local getCF, p = cframeColumn(cb, p0 + 1, n)
            if readu8(cb, p) ~= 0x02 then error("OptionalCoordinateFrame: array bool tidak ditemukan", 0) end
            local flagBase = p + 1
            return function(i)
                if readu8(cb, flagBase + i) ~= 0 then return getCF(i) end
                return S.NIL
            end
        end

        local fontCache = {}
        local function makeFont(family, weight, style)
            local key = family .. "|" .. weight .. "|" .. style
            local f = fontCache[key]
            if f then return f end
            local w, st
            for _, it in ipairs(Enum.FontWeight:GetEnumItems()) do if it.Value == weight then w = it; break end end
            for _, it in ipairs(Enum.FontStyle:GetEnumItems()) do if it.Value == style then st = it; break end end
            local ok, fnt = pcall(Font.new, family, w or Enum.FontWeight.Regular, st or Enum.FontStyle.Normal)
            if not ok then fnt = Font.new("rbxasset://fonts/families/SourceSansPro.json") end
            fontCache[key] = fnt
            return fnt
        end
        S.makeFont = makeFont

        G[0x20] = function(cb, p0, pEnd, n)
            local fam, wt, st = {}, {}, {}
            local p = p0
            for i = 1, n do
                local l = readu32(cb, p)
                fam[i] = readstring(cb, p + 4, l)
                p = p + 4 + l
                wt[i] = readu16(cb, p)
                st[i] = readu8(cb, p + 2)
                p = p + 3
                local l2 = readu32(cb, p)
                p = p + 4 + l2
            end
            return function(i) return makeFont(fam[i + 1], wt[i + 1], st[i + 1]) end
        end

        G[0x22] = function(cb, p0, pEnd, n)
            local p = p0 + 4 * n
            local uriCount = readu32(cb, p)
            p = p + 4
            local uris = {}
            for k = 1, uriCount do
                local l = readu32(cb, p)
                uris[k] = readstring(cb, p + 4, l)
                p = p + 4 + l
            end
            local map, c = {}, 0
            local types, c1, c2 = {}, 0, 0
            for i = 0, n - 1 do
                local t = be32(cb, p0, n, i)
                types[i] = t
                if t == 1 then c1 = c1 + 1 elseif t == 2 then c2 = c2 + 1 end
            end
            local uriCode = 1
            if c1 ~= uriCount and c2 == uriCount and uriCount > 0 then uriCode = 2 end
            for i = 0, n - 1 do
                if types[i] == uriCode then
                    c = c + 1
                    map[i + 1] = uris[c]
                end
            end
            return function(i)
                local uri = map[i + 1]
                if uri == nil or uri == "" then return S.NIL end
                if Content and Content.fromUri then
                    local ok, ct = pcall(Content.fromUri, uri)
                    if ok then return ct end
                end
                return uri
            end
        end
        S.getters = G

        function S.binOpen(fb, flen)
            if flen < 32 then error("File terlalu kecil untuk .rbxl/.rbxm", 0) end
            if readstring(fb, 0, 14) ~= SIG then error("Header biner Roblox tidak valid", 0) end
            local bin = {
                fb = fb, flen = flen,
                version = readu16(fb, 14),
                classCount = readi32(fb, 16),
                instCount = readi32(fb, 20),
                chunks = {},
                compression = "TANPA",
            }
            local pos = 32
            local chunks = bin.chunks
            while pos + 16 <= flen do
                local name = readstring(fb, pos, 4)
                local zpos = string.find(name, "\0", 1, true)
                if zpos then name = string.sub(name, 1, zpos - 1) end
                local comp = readu32(fb, pos + 4)
                local unc = readu32(fb, pos + 8)
                local dataOff = pos + 16
                local dataLen = (comp == 0) and unc or comp
                if dataOff + dataLen > flen then error("Chunk " .. name .. " terpotong", 0) end
                chunks[#chunks + 1] = {name = name, comp = comp, unc = unc, off = dataOff, len = dataLen}
                if comp ~= 0 and bin.compression == "TANPA" and dataLen >= 4 then
                    bin.compression = (readu32(fb, dataOff) == 4247762216) and "ZSTD" or "LZ4"
                end
                pos = dataOff + dataLen
                if name == "END" then break end
            end
            if #chunks == 0 or chunks[#chunks].name ~= "END" then error("Chunk END tidak ditemukan", 0) end
            return bin
        end

        function S.binChunk(bin, ch)
            if ch.comp == 0 then return bin.fb, ch.off, ch.unc end
            return S.decompress(bin.fb, ch.off, ch.len, ch.unc), 0, ch.unc
        end

        function S.binPrefix(bin, ch, want)
            if ch.comp == 0 then return bin.fb, ch.off end
            if want > ch.unc then want = ch.unc end
            return S.decompress(bin.fb, ch.off, ch.len, ch.unc, want), 0
        end

        local function readRefs(buf, p, n)
            local arr, acc = {}, 0
            for i = 0, n - 1 do
                acc = acc + rint(buf, p, n, i)
                arr[i + 1] = acc
                if i % 20000 == 19999 then S.pace() end
            end
            return arr
        end

        function S.binLoad(bin)
            local model = {
                kind = "binary", bin = bin,
                classes = {}, classList = {}, props = {},
                parent = {}, kids = {}, roots = {}, nodeClass = {},
                sstr = {}, meta = {}, count = 0,
            }
            local prnt
            for _, ch in ipairs(bin.chunks) do
                local nm = ch.name
                if nm == "INST" then
                    local b = S.binChunk(bin, ch)
                    local p = 0
                    local cid = readu32(b, p); p = p + 4
                    local nlen = readu32(b, p); p = p + 4
                    local cname = readstring(b, p, nlen); p = p + nlen
                    local fmt = readu8(b, p); p = p + 1
                    local count = readu32(b, p); p = p + 4
                    local refs = readRefs(b, p, count)
                    local cls = {id = cid, name = cname, isService = (fmt == 1), count = count, refs = refs, props = {}}
                    model.classes[cid] = cls
                    model.classList[#model.classList + 1] = cls
                    model.count = model.count + count
                    for i = 1, count do model.nodeClass[refs[i] + 1] = cls end
                    S.pace()
                elseif nm == "PRNT" then
                    prnt = ch
                elseif nm == "SSTR" then
                    local b = S.binChunk(bin, ch)
                    local p = 4
                    local count = readu32(b, p); p = p + 4
                    local arr, hashes = {}, {}
                    for i = 1, count do
                        hashes[i] = readstring(b, p, 16)
                        p = p + 16
                        local sl = readu32(b, p)
                        arr[i] = readstring(b, p + 4, sl)
                        p = p + 4 + sl
                    end
                    model.sstr = arr
                    model.sstrHash = hashes
                elseif nm == "META" then
                    local b = S.binChunk(bin, ch)
                    local p = 0
                    local count = readu32(b, p); p = p + 4
                    for _ = 1, count do
                        local kl = readu32(b, p); local k = readstring(b, p + 4, kl); p = p + 4 + kl
                        local vl = readu32(b, p); local v = readstring(b, p + 4, vl); p = p + 4 + vl
                        model.meta[k] = v
                    end
                end
            end

            for _, ch in ipairs(bin.chunks) do
                if ch.name == "PROP" then
                    local want = ch.unc < 400 and ch.unc or 400
                    local b, o = S.binPrefix(bin, ch, want)
                    local cid = readu32(b, o)
                    local nlen = readu32(b, o + 4)
                    local pname = readstring(b, o + 8, nlen)
                    local tid = readu8(b, o + 8 + nlen)
                    local cls = model.classes[cid]
                    if cls then
                        cls.props[#cls.props + 1] = {name = pname, tid = tid, chunk = ch, head = 8 + nlen + 1}
                    end
                    S.pace()
                end
            end

            if not prnt then error("Chunk PRNT tidak ditemukan", 0) end
            do
                local b, o = S.binChunk(bin, prnt)
                local p = o + 1
                local count = readu32(b, p); p = p + 4
                local childRefs = readRefs(b, p, count)
                local parentRefs = readRefs(b, p + 4 * count, count)
                local parent, kids, roots = model.parent, model.kids, model.roots
                for i = 1, count do
                    local c = childRefs[i] + 1
                    local pr = parentRefs[i]
                    if pr < 0 then
                        parent[c] = 0
                        roots[#roots + 1] = c
                    else
                        pr = pr + 1
                        parent[c] = pr
                        local k = kids[pr]
                        if not k then k = {}; kids[pr] = k end
                        k[#k + 1] = c
                    end
                    if i % 20000 == 0 then S.pace() end
                end
            end
            return model
        end

        function S.binColumns(model, cls)
            local cols = {}
            local bin = model.bin
            for _, pr in ipairs(cls.props) do
                local gf = G[pr.tid]
                if gf then
                    local b, o, l = S.binChunk(bin, pr.chunk)
                    local ok, getter = pcall(gf, b, o + pr.head, o + l, cls.count, model)
                    if ok and getter then
                        cols[#cols + 1] = {name = pr.name, tid = pr.tid, get = getter}
                    else
                        cols[#cols + 1] = {name = pr.name, tid = pr.tid, bad = tostring(getter)}
                    end
                else
                    cols[#cols + 1] = {name = pr.name, tid = pr.tid, unsupported = true}
                end
            end
            return cols
        end

        S.binTypeNames = {
            [0x01] = "String", [0x02] = "Bool", [0x03] = "Int32", [0x04] = "Float32", [0x05] = "Float64",
            [0x06] = "UDim", [0x07] = "UDim2", [0x08] = "Ray", [0x09] = "Faces", [0x0a] = "Axes",
            [0x0b] = "BrickColor", [0x0c] = "Color3", [0x0d] = "Vector2", [0x0e] = "Vector3", [0x10] = "CFrame",
            [0x12] = "Enum", [0x13] = "Referent", [0x14] = "Vector3int16", [0x15] = "NumberSequence",
            [0x16] = "ColorSequence", [0x17] = "NumberRange", [0x18] = "Rect", [0x19] = "PhysicalProperties",
            [0x1a] = "Color3uint8", [0x1b] = "Int64", [0x1c] = "SharedString", [0x1d] = "Bytecode",
            [0x1e] = "OptionalCoordinateFrame", [0x1f] = "UniqueId", [0x20] = "Font", [0x22] = "Content",
        }
    end

    do
        local find, sub, byte, gsub, match, gmatch = string.find, string.sub, string.byte, string.gsub, string.match, string.gmatch
        local char, concat = string.char, table.concat
        local band, rshift = bit32.band, bit32.rshift
        local floor = math.floor

        local B64 = {}
        do
            local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
            for i = 1, #alphabet do B64[byte(alphabet, i)] = i - 1 end
        end

        function S.base64decode(s)
            if find(s, "%s") then s = gsub(s, "%s+", "") end
            local n = #s
            if n == 0 then return "" end
            local out, oi = {}, 0
            local i = 1
            while i + 3 <= n do
                local a, b, c, d = byte(s, i, i + 3)
                local va, vb, vc, vd = B64[a], B64[b], B64[c], B64[d]
                if not (va and vb) then error("base64 tidak valid", 0) end
                if c == 61 then
                    oi = oi + 1; out[oi] = char(va * 4 + floor(vb / 16))
                elseif d == 61 then
                    if not vc then error("base64 tidak valid", 0) end
                    oi = oi + 1; out[oi] = char(va * 4 + floor(vb / 16), (vb % 16) * 16 + floor(vc / 4))
                else
                    if not (vc and vd) then error("base64 tidak valid", 0) end
                    oi = oi + 1
                    out[oi] = char(va * 4 + floor(vb / 16), (vb % 16) * 16 + floor(vc / 4), (vc % 4) * 64 + vd)
                end
                i = i + 4
                if oi >= 4096 then
                    out = {concat(out)}
                    oi = 1
                end
            end
            return concat(out)
        end

        local ENT = {amp = "&", lt = "<", gt = ">", quot = '"', apos = "'"}
        local function utf8char(cp)
            if cp < 128 then return char(cp) end
            if utf8 and utf8.char then
                local ok, ch = pcall(utf8.char, cp)
                if ok then return ch end
            end
            return "?"
        end

        local function unescape(s)
            if not find(s, "&", 1, true) then return s end
            s = gsub(s, "&#[xX](%x+);", function(h) return utf8char(tonumber(h, 16)) end)
            s = gsub(s, "&#(%d+);", function(d) return utf8char(tonumber(d)) end)
            s = gsub(s, "&(%a+);", function(n) return ENT[n] or ("&" .. n .. ";") end)
            return s
        end

        local function num(t)
            if t == nil then return 0 end
            local v = tonumber(t)
            if v then return v end
            t = gsub(t, "%s+", "")
            local u = t:upper()
            if u == "INF" or u == "+INF" then return math.huge end
            if u == "-INF" then return -math.huge end
            if u == "NAN" or u == "-NAN" then return 0 / 0 end
            return 0
        end

        local function child(inner, tag)
            return match(inner, "<" .. tag .. ">([^<]*)</" .. tag .. ">")
        end
        local function childNum(inner, tag) return num(child(inner, tag)) end

        local function parseCF(inner)
            return CFrame.new(childNum(inner, "X"), childNum(inner, "Y"), childNum(inner, "Z"),
                childNum(inner, "R00"), childNum(inner, "R01"), childNum(inner, "R02"),
                childNum(inner, "R10"), childNum(inner, "R11"), childNum(inner, "R12"),
                childNum(inner, "R20"), childNum(inner, "R21"), childNum(inner, "R22"))
        end

        local function faceList(v)
            local list = {}
            if band(v, 1) ~= 0 then list[#list + 1] = Enum.NormalId.Front end
            if band(v, 2) ~= 0 then list[#list + 1] = Enum.NormalId.Bottom end
            if band(v, 4) ~= 0 then list[#list + 1] = Enum.NormalId.Left end
            if band(v, 8) ~= 0 then list[#list + 1] = Enum.NormalId.Back end
            if band(v, 16) ~= 0 then list[#list + 1] = Enum.NormalId.Top end
            if band(v, 32) ~= 0 then list[#list + 1] = Enum.NormalId.Right end
            return list
        end

        local XD = {}
        XD["string"] = function(t, cdata)
            if cdata then return "String", t end
            return "String", unescape(t)
        end
        XD["ProtectedString"] = XD["string"]
        XD["BinaryString"] = function(t) return "String", S.base64decode(t) end
        XD["bool"] = function(t) return "Bool", (match(t, "^%s*(%a+)") == "true") end
        XD["int"] = function(t) return "Int32", floor(num(t)) end
        XD["int64"] = function(t) return "Int64", num(t) end
        XD["float"] = function(t) return "Float32", num(t) end
        XD["double"] = function(t) return "Float64", num(t) end
        XD["token"] = function(t) return "Enum", floor(num(t)) end
        XD["BrickColor"] = function(t) return "BrickColor", floor(num(t)) end
        XD["Ref"] = function(t) return "Referent", (match(t, "^%s*(.-)%s*$")) end
        XD["SharedString"] = function(t) return "SharedString", (match(t, "^%s*(.-)%s*$")) end
        XD["Vector2"] = function(t) return "Vector2", Vector2.new(childNum(t, "X"), childNum(t, "Y")) end
        XD["Vector3"] = function(t) return "Vector3", Vector3.new(childNum(t, "X"), childNum(t, "Y"), childNum(t, "Z")) end
        XD["Vector3int16"] = function(t) return "Vector3int16", Vector3int16.new(floor(childNum(t, "X")), floor(childNum(t, "Y")), floor(childNum(t, "Z"))) end
        XD["Color3"] = function(t)
            if find(t, "<R>", 1, true) then
                return "Color3", Color3.new(childNum(t, "R"), childNum(t, "G"), childNum(t, "B"))
            end
            local v = floor(num(t))
            return "Color3uint8", Color3.fromRGB(band(rshift(v, 16), 255), band(rshift(v, 8), 255), band(v, 255))
        end
        XD["Color3uint8"] = function(t)
            local v = floor(num(t))
            return "Color3uint8", Color3.fromRGB(band(rshift(v, 16), 255), band(rshift(v, 8), 255), band(v, 255))
        end
        XD["CoordinateFrame"] = function(t) return "CFrame", parseCF(t) end
        XD["CFrame"] = XD["CoordinateFrame"]
        XD["OptionalCoordinateFrame"] = function(t)
            local inner = match(t, "<CFrame>(.-)</CFrame>")
            if inner then return "OptionalCoordinateFrame", parseCF(inner) end
            return "OptionalCoordinateFrame", S.NIL
        end
        XD["UDim"] = function(t) return "UDim", UDim.new(childNum(t, "S"), floor(childNum(t, "O"))) end
        XD["UDim2"] = function(t) return "UDim2", UDim2.new(childNum(t, "XS"), floor(childNum(t, "XO")), childNum(t, "YS"), floor(childNum(t, "YO"))) end
        XD["Rect2D"] = function(t)
            local mn, mx = match(t, "<min>(.-)</min>"), match(t, "<max>(.-)</max>")
            if not (mn and mx) then return nil end
            return "Rect", Rect.new(childNum(mn, "X"), childNum(mn, "Y"), childNum(mx, "X"), childNum(mx, "Y"))
        end
        XD["Ray"] = function(t)
            local o, d = match(t, "<origin>(.-)</origin>"), match(t, "<direction>(.-)</direction>")
            if not (o and d) then return nil end
            return "Ray", Ray.new(Vector3.new(childNum(o, "X"), childNum(o, "Y"), childNum(o, "Z")), Vector3.new(childNum(d, "X"), childNum(d, "Y"), childNum(d, "Z")))
        end
        XD["NumberRange"] = function(t)
            local a, b = match(t, "^%s*(%S+)%s+(%S+)")
            a, b = num(a), num(b or a)
            local ok, nr = pcall(NumberRange.new, a, b)
            return "NumberRange", ok and nr or NumberRange.new(0, 0)
        end
        XD["NumberSequence"] = function(t)
            local v = {}
            for x in gmatch(t, "%S+") do v[#v + 1] = num(x) end
            local kps = {}
            for i = 1, #v - 2, 3 do kps[#kps + 1] = NumberSequenceKeypoint.new(v[i], v[i + 1], v[i + 2]) end
            local ok, ns = pcall(NumberSequence.new, kps)
            return "NumberSequence", ok and ns or NumberSequence.new(0)
        end
        XD["ColorSequence"] = function(t)
            local v = {}
            for x in gmatch(t, "%S+") do v[#v + 1] = num(x) end
            local kps = {}
            for i = 1, #v - 4, 5 do kps[#kps + 1] = ColorSequenceKeypoint.new(v[i], Color3.new(v[i + 1], v[i + 2], v[i + 3])) end
            local ok, cs = pcall(ColorSequence.new, kps)
            return "ColorSequence", ok and cs or ColorSequence.new(Color3.new(1, 1, 1))
        end
        XD["PhysicalProperties"] = function(t)
            if child(t, "CustomPhysics") ~= "true" then return "PhysicalProperties", S.NIL end
            local d, f, e, fw, ew = childNum(t, "Density"), childNum(t, "Friction"), childNum(t, "Elasticity"), childNum(t, "FrictionWeight"), childNum(t, "ElasticityWeight")
            local aa = child(t, "AcousticAbsorption")
            local ok, pp
            if aa then ok, pp = pcall(PhysicalProperties.new, d, f, e, fw, ew, num(aa)) end
            if not ok then ok, pp = pcall(PhysicalProperties.new, d, f, e, fw, ew) end
            return "PhysicalProperties", ok and pp or S.NIL
        end
        XD["Faces"] = function(t) return "Faces", Faces.new(table.unpack(faceList(floor(childNum(t, "faces"))))) end
        XD["Axes"] = function(t)
            local v = floor(childNum(t, "axes"))
            local list = {}
            if band(v, 1) ~= 0 then list[#list + 1] = Enum.Axis.X end
            if band(v, 2) ~= 0 then list[#list + 1] = Enum.Axis.Y end
            if band(v, 4) ~= 0 then list[#list + 1] = Enum.Axis.Z end
            return "Axes", Axes.new(table.unpack(list))
        end
        XD["Font"] = function(t)
            local fam = match(t, "<Family>.-<url>(.-)</url>") or "rbxasset://fonts/families/SourceSansPro.json"
            local w = floor(childNum(t, "Weight")); if w == 0 then w = 400 end
            local st = child(t, "Style") or "Normal"
            local sv = 0
            if st == "Italic" or st == "1" then sv = 1 end
            return "Font", S.makeFont(unescape(fam), w, sv)
        end
        XD["Content"] = function(t)
            local url = match(t, "<url>(.-)</url>")
            if url then return "String", unescape(url) end
            local uri = match(t, "<uri>(.-)</uri>")
            if uri then
                if Content and Content.fromUri then
                    local ok, ct = pcall(Content.fromUri, unescape(uri))
                    if ok then return "Content", ct end
                end
                return "String", unescape(uri)
            end
            return "String", ""
        end
        XD["ContentId"] = XD["Content"]

        local function attr(tagText, name)
            return match(tagText, "%f[%w]" .. name .. '%s*=%s*"([^"]*)"')
        end

        local function readText(data, p, tag)
            if sub(data, p, p + 8) == "<![CDATA[" then
                local parts = {}
                local q = p
                while sub(data, q, q + 8) == "<![CDATA[" do
                    local ce = find(data, "]]>", q + 9, true)
                    if not ce then error("CDATA tidak ditutup", 0) end
                    parts[#parts + 1] = sub(data, q + 9, ce - 1)
                    q = ce + 3
                end
                local close = find(data, "</" .. tag .. ">", q, true)
                if not close then error("tag penutup </" .. tag .. "> tidak ditemukan", 0) end
                return concat(parts), close + #tag + 3, true
            end
            local close = find(data, "</" .. tag .. ">", p, true)
            if not close then error("tag penutup </" .. tag .. "> tidak ditemukan", 0) end
            return sub(data, p, close - 1), close + #tag + 3, false
        end

        function S.xmlWalk(data, handlers)
            local pn, pk, pv = {}, {}, {}
            local stack, depth = {}, 0
            local pos = 1
            local itemCount = 0
            local len = #data
            local function resolve(entry, np)
                local parentIdx = 0
                if depth > 1 then parentIdx = stack[depth - 1].idx or 0 end
                entry.idx = handlers.item(entry.class, entry.ref, parentIdx, pn, pk, pv, np)
                itemCount = itemCount + 1
                if itemCount % 2000 == 0 then S.pace() end
            end
            while pos <= len do
                local lt = find(data, "<", pos, true)
                if not lt then break end
                local c = byte(data, lt + 1)
                if c == 63 then
                    local e = find(data, "?>", lt, true)
                    if not e then break end
                    pos = e + 2
                elseif c == 33 then
                    if sub(data, lt, lt + 3) == "<!--" then
                        local e = find(data, "-->", lt + 4, true)
                        if not e then break end
                        pos = e + 3
                    elseif sub(data, lt, lt + 8) == "<![CDATA[" then
                        local e = find(data, "]]>", lt + 9, true)
                        if not e then break end
                        pos = e + 3
                    else
                        local e = find(data, ">", lt, true)
                        if not e then break end
                        pos = e + 1
                    end
                elseif c == 47 then
                    local gt = find(data, ">", lt, true)
                    if not gt then break end
                    local tag = sub(data, lt + 2, gt - 1)
                    if tag == "Item" then
                        local top = stack[depth]
                        if top and top.idx == nil then resolve(top, 0) end
                        stack[depth] = nil
                        depth = depth - 1
                    elseif tag == "roblox" then
                        break
                    end
                    pos = gt + 1
                else
                    local gt = find(data, ">", lt, true)
                    if not gt then break end
                    local _, _, tag = find(data, "^([%w_:%.%-]+)", lt + 1)
                    if not tag then
                        pos = gt + 1
                    else
                        local selfClose = byte(data, gt - 1) == 47
                        if tag == "Item" then
                            local top = stack[depth]
                            if top and top.idx == nil then resolve(top, 0) end
                            local head = sub(data, lt, gt)
                            depth = depth + 1
                            stack[depth] = {class = unescape(attr(head, "class") or "Instance"), ref = attr(head, "referent")}
                            if selfClose then
                                resolve(stack[depth], 0)
                                stack[depth] = nil
                                depth = depth - 1
                            end
                            pos = gt + 1
                        elseif tag == "Properties" then
                            local np = 0
                            local top = stack[depth]
                            if not selfClose then
                                local p = gt + 1
                                while true do
                                    local plt = find(data, "<", p, true)
                                    if not plt then error("<Properties> tidak ditutup", 0) end
                                    if byte(data, plt + 1) == 47 then
                                        p = find(data, ">", plt, true) + 1
                                        break
                                    end
                                    local pgt = find(data, ">", plt, true)
                                    local _, _, ptag = find(data, "^([%w_]+)", plt + 1)
                                    local phead = sub(data, plt, pgt)
                                    local pname = attr(phead, "name")
                                    if not ptag then
                                        p = pgt + 1
                                    elseif byte(data, pgt - 1) == 47 then
                                        local dec = XD[ptag]
                                        if dec and pname then
                                            local ok, kind, val = pcall(dec, "")
                                            if ok and kind then np = np + 1; pn[np] = unescape(pname); pk[np] = kind; pv[np] = val end
                                        end
                                        p = pgt + 1
                                    else
                                        local text, after, isCdata = readText(data, pgt + 1, ptag)
                                        local dec = XD[ptag]
                                        if dec and pname then
                                            local ok, kind, val = pcall(dec, text, isCdata)
                                            if ok and kind then
                                                np = np + 1; pn[np] = unescape(pname); pk[np] = kind; pv[np] = val
                                            end
                                        end
                                        p = after
                                    end
                                end
                                pos = p
                            else
                                pos = gt + 1
                            end
                            if top and top.idx == nil then resolve(top, np) end
                        elseif tag == "SharedStrings" then
                            local map = {}
                            local p = gt + 1
                            if not selfClose then
                                while true do
                                    local slt = find(data, "<", p, true)
                                    if not slt then break end
                                    if byte(data, slt + 1) == 47 then
                                        p = find(data, ">", slt, true) + 1
                                        break
                                    end
                                    local sgt = find(data, ">", slt, true)
                                    local head = sub(data, slt, sgt)
                                    local key = attr(head, "md5")
                                    local text, after = readText(data, sgt + 1, "SharedString")
                                    if key then
                                        local ok, bytes = pcall(S.base64decode, text)
                                        if ok then map[key] = bytes end
                                    end
                                    p = after
                                end
                            end
                            if handlers.sharedStrings then handlers.sharedStrings(map) end
                            pos = p
                        elseif tag == "Meta" or tag == "External" then
                            if selfClose then pos = gt + 1
                            else
                                local close = find(data, "</" .. tag .. ">", gt, true)
                                pos = close and (close + #tag + 3) or (gt + 1)
                            end
                        else
                            pos = gt + 1
                        end
                    end
                end
            end
            return itemCount
        end

        function S.xmlScan(data)
            local total, depth = 0, 0
            local roots, rootCur = {}, nil
            local classes = {}
            local pos, n = 1, 0
            while true do
                local s, e, closing = find(data, "<(/?)Item[ >]", pos)
                if not s then break end
                pos = e + 1
                n = n + 1
                if n % 20000 == 0 then S.pace() end
                if closing == "/" then
                    depth = depth - 1
                else
                    local _, _, cls = find(data, 'class="([^"]*)"', e, false)
                    depth = depth + 1
                    total = total + 1
                    if cls then classes[cls] = (classes[cls] or 0) + 1 end
                    if depth == 1 then
                        rootCur = {class = cls or "?", count = 0}
                        roots[#roots + 1] = rootCur
                    end
                    if rootCur then rootCur.count = rootCur.count + 1 end
                end
            end
            return {total = total, roots = roots, classes = classes}
        end

        function S.detectFormat(head)
            if sub(head, 1, 8) == "<roblox!" then return "binary" end
            if find(head, "<roblox", 1, true) then return "xml" end
            return nil
        end
    end

    do
        local pcall, typeof, ipairs, type = pcall, typeof, ipairs, type
        local sub, find = string.sub, string.find
        local readu8, readu32, readi32, readf32, readf64, readstring = buffer.readu8, buffer.readu32, buffer.readi32, buffer.readf32, buffer.readf64, buffer.readstring

        local function setter(i, n, v) i[n] = v end
        local function getter(i, n) return i[n] end

        local SKIP = {
            UniqueId = true, HistoryId = true, SourceAssetId = true, ScriptGuid = true,
            Capabilities = true, DefinesCapabilities = true, SecurityCapabilities = true,
            formFactorRaw = true, FormFactor = true, NeedsPivotMigration = true,
            ModelMeshCFrame = true, ModelMeshData = true, ModelMeshSize = true, ModelInPrimary = true,
            CollisionGroupId = true, PhysicalConfigData = true, LinkedSource = true,
            Attributes = true, AttributesReplicate = true, DefinesCapabilities2 = true,
        }

        local ALIAS_PART = {size = "Size", Color3uint8 = "Color", shape = "Shape", MaterialVariantSerialized = "MaterialVariant"}
        local ALIAS_MODEL = {WorldPivotData = "WorldPivot"}
        local PRIO = {Name = -100, MeshId = -50, MeshContent = -50, InitialSize = -40, Font = -5, BrickColor = -5, FontFace = 5, Color3uint8 = 5}

        local function decodeAttributes(bytes)
            local out = {}
            local len = #bytes
            if len < 4 then return out end
            local buf = buffer.fromstring(bytes)
            local function run()
                local p = 0
                local count = readu32(buf, p); p = p + 4
                for _ = 1, count do
                    local kl = readu32(buf, p); p = p + 4
                    local key = readstring(buf, p, kl); p = p + kl
                    local tid = readu8(buf, p); p = p + 1
                    local val
                    if tid == 2 then
                        local l = readu32(buf, p); val = readstring(buf, p + 4, l); p = p + 4 + l
                    elseif tid == 3 then val = readu8(buf, p) ~= 0; p = p + 1
                    elseif tid == 5 then val = readf32(buf, p); p = p + 4
                    elseif tid == 6 then val = readf64(buf, p); p = p + 8
                    elseif tid == 9 then val = UDim.new(readf32(buf, p), readi32(buf, p + 4)); p = p + 8
                    elseif tid == 10 then
                        val = UDim2.new(readf32(buf, p), readi32(buf, p + 4), readf32(buf, p + 8), readi32(buf, p + 12)); p = p + 16
                    elseif tid == 14 then val = BrickColor.new(readu32(buf, p)); p = p + 4
                    elseif tid == 15 then val = Color3.new(readf32(buf, p), readf32(buf, p + 4), readf32(buf, p + 8)); p = p + 12
                    elseif tid == 16 then val = Vector2.new(readf32(buf, p), readf32(buf, p + 4)); p = p + 8
                    elseif tid == 17 then val = Vector3.new(readf32(buf, p), readf32(buf, p + 4), readf32(buf, p + 8)); p = p + 12
                    elseif tid == 20 then
                        local x, y, z = readf32(buf, p), readf32(buf, p + 4), readf32(buf, p + 8)
                        local id = readu8(buf, p + 12)
                        p = p + 13
                        if id == 0 then
                            val = CFrame.new(x, y, z, readf32(buf, p), readf32(buf, p + 4), readf32(buf, p + 8),
                                readf32(buf, p + 12), readf32(buf, p + 16), readf32(buf, p + 20),
                                readf32(buf, p + 24), readf32(buf, p + 28), readf32(buf, p + 32))
                            p = p + 36
                        else
                            local m = S.CF_IDS[id]
                            if m then val = CFrame.new(x, y, z, m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9]) else val = CFrame.new(x, y, z) end
                        end
                    elseif tid == 23 then
                        local c = readu32(buf, p); p = p + 4
                        local kps = {}
                        for k = 1, c do
                            kps[k] = NumberSequenceKeypoint.new(readf32(buf, p + 4), readf32(buf, p + 8), readf32(buf, p))
                            p = p + 12
                        end
                        val = NumberSequence.new(kps)
                    elseif tid == 25 then
                        local c = readu32(buf, p); p = p + 4
                        local kps = {}
                        for k = 1, c do
                            kps[k] = ColorSequenceKeypoint.new(readf32(buf, p + 4), Color3.new(readf32(buf, p + 8), readf32(buf, p + 12), readf32(buf, p + 16)))
                            p = p + 20
                        end
                        val = ColorSequence.new(kps)
                    elseif tid == 27 then val = NumberRange.new(readf32(buf, p), readf32(buf, p + 4)); p = p + 8
                    elseif tid == 28 then val = Rect.new(readf32(buf, p), readf32(buf, p + 4), readf32(buf, p + 8), readf32(buf, p + 12)); p = p + 16
                    else
                        return
                    end
                    out[#out + 1] = {key, val}
                end
            end
            pcall(run)
            return out
        end

        function S.newCtx(opts)
            return {
                opts = opts or {},
                fail = {}, failList = {},
                enumCache = {}, typeCache = {},
                classInfo = {},
                stats = {created = 0, merged = 0, placeholders = 0, propsSet = 0, propsFailed = 0, scripts = 0, tags = 0, attrs = 0, meshes = 0},
                refI = {}, refN = {}, refK = {}, nref = 0,
                ssI = {}, ssN = {}, ssK = {}, nss = 0,
                unanchored = {},
                meshTemplates = {},
                groups = {},
                scriptQ = {}, slTemplates = {}, sl = nil,
                placeholdersByClass = {},
            }
        end

        function S.noteFail(ctx, className, name, err)
            local key = className .. "." .. name
            local f = ctx.fail[key]
            ctx.stats.propsFailed = ctx.stats.propsFailed + 1
            if f then f.n = f.n + 1; return end
            err = tostring(err or "?")
            if #err > 110 then err = sub(err, 1, 110) .. "..." end
            f = {n = 1, err = err, key = key}
            ctx.fail[key] = f
            ctx.failList[#ctx.failList + 1] = f
        end

        function S.classInfo(ctx, className, inst)
            local ci = ctx.classInfo[className]
            if ci then return ci end
            ci = {class = className, plans = {}}
            local function isa(c)
                local ok, r = pcall(inst.IsA, inst, c)
                return ok and r == true
            end
            ci.part = isa("BasePart")
            ci.script = isa("LuaSourceContainer")
            ci.model = isa("Model")
            ctx.classInfo[className] = ci
            return ci
        end

        local function planFor(ci, pname)
            local p = ci.plans[pname]
            if p then return p end
            p = {name = pname, prio = PRIO[pname] or 0}
            if SKIP[pname] then
                p.skip = true
            elseif pname == "Tags" then
                p.special = "tags"
            elseif pname == "AttributesSerialize" then
                p.special = "attrs"
            elseif pname == "Source" and ci.script then
                p.special = "source"
            elseif (pname == "MeshId" or pname == "MeshContent") and ci.class == "MeshPart" then
                p.special = "meshid"
            elseif pname == "CollisionGroup" and ci.part then
                p.special = "collision"
            elseif ci.part and ALIAS_PART[pname] then
                p.name = ALIAS_PART[pname]
            elseif ci.model and ALIAS_MODEL[pname] then
                p.name = ALIAS_MODEL[pname]
            end
            ci.plans[pname] = p
            return p
        end

        local function currentValue(inst, name)
            local ok, cur = pcall(getter, inst, name)
            if ok then return true, cur end
            return false
        end

        local function enumItem(ctx, inst, className, name, num)
            local key = className .. "." .. name
            local info = ctx.enumCache[key]
            if info == nil then
                info = false
                local ok, cur = currentValue(inst, name)
                if ok and typeof(cur) == "EnumItem" then
                    local map = {}
                    for _, it in ipairs(cur.EnumType:GetEnumItems()) do map[it.Value] = it end
                    info = {map = map}
                else
                    local oke, items = pcall(function() return Enum[name]:GetEnumItems() end)
                    if oke and type(items) == "table" then
                        local map = {}
                        for _, it in ipairs(items) do map[it.Value] = it end
                        info = {map = map}
                    end
                end
                ctx.enumCache[key] = info
            end
            if info then return info.map[num] end
            return nil
        end

        local function propType(ctx, inst, className, name)
            local key = className .. "." .. name
            local t = ctx.typeCache[key]
            if t == nil then
                local ok, cur = currentValue(inst, name)
                t = ok and typeof(cur) or false
                ctx.typeCache[key] = t
            end
            return t
        end

        function S.detectSL()
            local ok, res = pcall(function()
                local n = 0
                for _, d in ipairs(game:GetDescendants()) do
                    n = n + 1
                    local nm = d.Name
                    if nm == "SL_CodeTextBox" or nm == "SL_ColorizeAndEditLocal" then return true end
                    if n > 60000 then break end
                end
                return false
            end)
            return ok and res == true
        end

        local function writeSource(ctx, inst, src)
            S.store()[inst] = src
            ctx.stats.srcBytes = (ctx.stats.srcBytes or 0) + #src
            local direct = pcall(setter, inst, "Source", src)
            ctx.stats.scripts = ctx.stats.scripts + 1
            if direct then
                ctx.stats.scriptsDirect = (ctx.stats.scriptsDirect or 0) + 1
            end
            ctx.scriptQ[#ctx.scriptQ + 1] = inst
        end

        local function setMeshId(ctx, inst, value)
            if value == nil or value == "" then return inst end
            if pcall(setter, inst, "MeshId", value) then
                ctx.stats.meshes = ctx.stats.meshes + 1
                return inst
            end
            local tpl = ctx.meshTemplates[value]
            if tpl == nil then
                tpl = false
                if AssetService then
                    local ok, mp = pcall(AssetService.CreateMeshPartAsync, AssetService, value)
                    if not ok and Content and Content.fromUri then
                        local okc, ct = pcall(Content.fromUri, value)
                        if okc then ok, mp = pcall(AssetService.CreateMeshPartAsync, AssetService, ct) end
                    end
                    if ok and mp then tpl = mp end
                end
                ctx.meshTemplates[value] = tpl
            end
            if tpl then
                local ok, c = pcall(tpl.Clone, tpl)
                if ok and c then
                    pcall(inst.Destroy, inst)
                    ctx.stats.meshes = ctx.stats.meshes + 1
                    return c
                end
            end
            S.noteFail(ctx, "MeshPart", "MeshId", "tidak dapat diatur")
            return inst
        end

        local function setProp(ctx, inst, className, name, value)
            local ok, err = pcall(setter, inst, name, value)
            if ok then
                ctx.stats.propsSet = ctx.stats.propsSet + 1
                return true
            end
            local tv = typeof(value)
            if tv == "string" and Content and Content.fromUri then
                local okc, ct = pcall(Content.fromUri, value)
                if okc and pcall(setter, inst, name, ct) then
                    ctx.stats.propsSet = ctx.stats.propsSet + 1
                    return true
                end
            elseif tv == "Content" then
                local okc, uri = pcall(function() return value.Uri end)
                if okc and type(uri) == "string" and pcall(setter, inst, name, uri) then
                    ctx.stats.propsSet = ctx.stats.propsSet + 1
                    return true
                end
            end
            S.noteFail(ctx, className, name, tostring(err))
            return false
        end

        local plansTmp = {}
        function S.applyProps(ctx, inst, ci, names, kinds, vals, n, isXml, skipName)
            local className = ci.class
            local opts = ctx.opts
            local skipScripts = (opts.Scripts == false)
            local plans = plansTmp
            local anyPrio = false
            for i = 1, n do
                local p = planFor(ci, names[i])
                plans[i] = p
                if p.prio ~= 0 then anyPrio = true end
            end
            for stage = 1, (anyPrio and 3 or 1) do
                for i = 1, n do
                    local p = plans[i]
                    local pr = p.prio
                    local run
                    if not anyPrio then run = true
                    elseif stage == 1 then run = pr < 0
                    elseif stage == 2 then run = pr == 0
                    else run = pr > 0 end
                    if run and not p.skip and not (skipName and p.name == "Name") then
                        local kind, value = kinds[i], vals[i]
                        local special = p.special
                        if kind == "Referent" then
                            if value ~= nil and value ~= -1 and value ~= "null" and value ~= "" then
                                local k = ctx.nref + 1
                                ctx.nref = k
                                ctx.refI[k], ctx.refN[k], ctx.refK[k] = inst, p.name, value
                            end
                        elseif kind == "SharedString" and isXml then
                            local k = ctx.nss + 1
                            ctx.nss = k
                            ctx.ssI[k], ctx.ssN[k], ctx.ssK[k] = inst, p.name, value
                        elseif special == "tags" then
                            if type(value) == "string" then
                                local tp, tlen = 1, #value
                                while tp <= tlen do
                                    local z = find(value, "\0", tp, true)
                                    local piece
                                    if z then piece = sub(value, tp, z - 1); tp = z + 1 else piece = sub(value, tp); tp = tlen + 1 end
                                    if piece ~= "" and pcall(inst.AddTag, inst, piece) then ctx.stats.tags = ctx.stats.tags + 1 end
                                end
                            end
                        elseif special == "attrs" then
                            if type(value) == "string" then
                                for _, kv in ipairs(decodeAttributes(value)) do
                                    if pcall(inst.SetAttribute, inst, kv[1], kv[2]) then ctx.stats.attrs = ctx.stats.attrs + 1 end
                                end
                            end
                        elseif special == "source" then
                            if not skipScripts and type(value) == "string" then writeSource(ctx, inst, value) end
                        elseif special == "collision" then
                            if type(value) == "string" then
                                local ok = pcall(setter, inst, "CollisionGroup", value)
                                if not ok and not ctx.groups[value] then
                                    ctx.groups[value] = true
                                    pcall(function() PhysicsService:RegisterCollisionGroup(value) end)
                                    ok = pcall(setter, inst, "CollisionGroup", value)
                                end
                                if ok then ctx.stats.propsSet = ctx.stats.propsSet + 1 else S.noteFail(ctx, className, "CollisionGroup", "grup '" .. value .. "' tidak terdaftar") end
                            end
                        elseif special == "meshid" then
                            local uri = value
                            if typeof(value) == "Content" then
                                local okU, u = pcall(function() return value.Uri end)
                                uri = okU and u or nil
                            end
                            if type(uri) == "string" and uri ~= "" then
                                inst = setMeshId(ctx, inst, uri)
                            end
                        else
                            local name = p.name
                            if value == S.NIL then
                                if kind == "PhysicalProperties" then
                                    if not pcall(setter, inst, name, nil) then S.noteFail(ctx, className, name, "nil tidak diterima") else ctx.stats.propsSet = ctx.stats.propsSet + 1 end
                                end
                            else
                                local ok = true
                                if kind == "Enum" then
                                    local item = enumItem(ctx, inst, className, name, value)
                                    if item == nil then
                                        ok = false
                                        S.noteFail(ctx, className, name, "enum tidak dikenal (" .. tostring(value) .. ")")
                                    else
                                        value = item
                                    end
                                elseif isXml and kind == "Int32" then
                                    local t = propType(ctx, inst, className, name)
                                    if t == "BrickColor" then
                                        local okb, bc = pcall(BrickColor.new, value)
                                        if okb then value = bc end
                                    elseif t == "EnumItem" then
                                        local item = enumItem(ctx, inst, className, name, value)
                                        if item then value = item end
                                    end
                                elseif isXml and kind == "BrickColor" then
                                    local okb, bc = pcall(BrickColor.new, value)
                                    if okb then value = bc end
                                end
                                if ok then
                                    setProp(ctx, inst, className, name, value)
                                end
                            end
                        end
                    end
                end
            end
            return inst
        end
    end

    do
        local pcall, type, ipairs, tostring, typeof = pcall, type, ipairs, tostring, typeof
        local SL_ASSET = {Script = "InsertScriptScript", LocalScript = "InsertLocalScriptLocalScript", ModuleScript = "InsertModuleScriptModuleScript"}

        function S.store()
            return SourceBridge.store()
        end

        function S.slEnv()
            local ok, env = pcall(function()
                local rs = game:GetService("ReplicatedStorage")
                local folder = rs:FindFirstChild("StudioLiteFolder")
                if not folder then return nil end
                local sf = folder:FindFirstChild("ServerFunctions")
                return {rs = rs, folder = folder, serverFuncs = sf}
            end)
            if ok then return env end
            return nil
        end

        local function loadTemplate(ctx, env, className)
            local assetName = SL_ASSET[className]
            if not assetName then return nil end
            local cache = ctx.slTemplates
            if cache[assetName] ~= nil then return cache[assetName] or nil end
            cache[assetName] = false
            if not env.serverFuncs then return nil end
            pcall(function()
                local lp = Players.LocalPlayer
                if not lp then return end
                local pg = lp:WaitForChild("PlayerGui", 5)
                if not pg then return end
                env.serverFuncs:InvokeServer("LoadAssetToPlayerGui", assetName)
                local guiF = pg:WaitForChild(assetName, 3)
                if guiF then
                    local list = {}
                    for _, c in ipairs(guiF:GetChildren()) do list[#list + 1] = c:Clone() end
                    if #list > 0 then cache[assetName] = list end
                end
                env.serverFuncs:InvokeServer("ClearAssetFromPlayerGui", assetName)
            end)
            return cache[assetName] or nil
        end

        local function setTextSafe(obj, text)
            local ok = pcall(function() obj.Text = text end)
            pcall(function() obj.ContentText = text end)
            return ok
        end

        local function injectOne(ctx, env, scr, text)
            local existing = scr:FindFirstChild("SL_CodeTextBox")
            if existing then
                setTextSafe(existing, text)
                if scr.ClassName == "ModuleScript" then
                    local ro = scr:FindFirstChild("SL_1ReadOnly")
                    if ro then setTextSafe(ro, text) end
                end
                return "ok"
            end
            local tpl = loadTemplate(ctx, env, scr.ClassName)
            if tpl then
                for _, c in ipairs(tpl) do
                    pcall(function() c:Clone().Parent = scr end)
                end
                local tb = scr:FindFirstChild("SL_CodeTextBox")
                if tb then
                    setTextSafe(tb, text)
                    if scr.ClassName == "ModuleScript" then
                        local ro = scr:FindFirstChild("SL_1ReadOnly")
                        if ro then setTextSafe(ro, text) end
                    end
                    return "ok"
                end
            end
            local okc, tb = pcall(Instance.new, "TextBox")
            if okc and tb then
                pcall(function()
                    tb.Name = "SL_CodeTextBox"
                    tb.Visible = false
                    tb.MultiLine = true
                    tb.ClearTextOnFocus = false
                    tb.Text = text
                    tb.Parent = scr
                end)
                return "plain"
            end
            return "fail"
        end

        function S.phaseScripts(ctx, progressFn)
            local q = ctx.scriptQ
            local n = #q
            if n == 0 then return end
            local reg = S.store()
            local env = ctx.sl or S.slEnv()
            for i = 1, n do
                local scr = q[i]
                local text = reg[scr]
                if scr and text then
                    local r = injectOne(ctx, env or {}, scr, text)
                    if r == "ok" then ctx.stats.slInjected = (ctx.stats.slInjected or 0) + 1
                    elseif r == "plain" then ctx.stats.slPlain = (ctx.stats.slPlain or 0) + 1
                    else ctx.stats.slFailed = (ctx.stats.slFailed or 0) + 1 end
                end
                if i % 5 == 0 then
                    if progressFn then progressFn(i, n) end
                    S.pace()
                end
            end
            ctx.scriptQ = {}
        end
    end

    do
        local pcall, typeof, ipairs, type = pcall, typeof, ipairs, type
        local clock = os.clock
        local format = string.format
        local CANCEL = {}
        S.CANCEL = CANCEL

        local SCRIPT_CLASSES = {Script = true, LocalScript = true, ModuleScript = true}
        local IGNORE_SERVICES = {
            Players = true, NetworkClient = true, NetworkServer = true, CoreGui = true, CorePackages = true,
            RobloxPluginGuiService = true, Visit = true, DataModel = true, LogService = true, Stats = true,
        }
        local PROTECTED_CLASSES = {Terrain = true, Camera = true}

        local function setterP(i, n, v) i[n] = v end
        local function getterP(i, n) return i[n] end

        local sess = nil
        function S.pace(force)
            local s = sess
            if not s then return end
            local now = clock()
            if force or now - s.sliceStart >= s.budget then
                if s.cancel and s.cancel() then error(CANCEL, 0) end
                if s.report then s.report() end
                if s.yield then s.yield() else task.wait() end
                s.sliceStart = clock()
                if s.cancel and s.cancel() then error(CANCEL, 0) end
            end
        end

        local function progress(stage, pct, detail)
            local s = sess
            if not s then return end
            s.stage, s.pct, s.detail = stage, pct, detail
        end

        local function slContainer(className)
            local key = (className == "ServerScriptService") and "sss" or "ss"
            local okG, v = pcall(function() return _G[key] end)
            if okG and typeof(v) == "Instance" then
                local oka, alive = pcall(function() return v:IsDescendantOf(game) end)
                if oka and alive then return v end
            end
            local okC, kids = pcall(function() return game:GetChildren() end)
            if okC then
                for _, ch in ipairs(kids) do
                    local okN, hit = pcall(function() return ch.Name == className and ch.ClassName ~= className end)
                    if okN and hit then return ch end
                end
            end
            return nil
        end

        local function serviceInstance(className, create)
            if IGNORE_SERVICES[className] then return nil, "ignored" end
            if className == "ServerScriptService" or className == "ServerStorage" then
                local c = slContainer(className)
                if c then return c end
            end
            local okF, found = pcall(function() return game:FindService(className) end)
            if okF and found then return found end
            if create == false then return nil, "absent" end
            local ok, svc = pcall(game.GetService, game, className)
            if ok and svc then return svc end
            return nil, "missing"
        end

        local function makeNode(ctx, className, parentLive)
            local ok, inst = pcall(Instance.new, className)
            if ok and inst then return inst, "new" end
            if parentLive then
                local okf, ex = pcall(parentLive.FindFirstChildOfClass, parentLive, className)
                if okf and ex then return ex, "merged" end
            end
            local okp, ph = pcall(Instance.new, "Folder")
            if okp and ph then
                pcall(ph.SetAttribute, ph, "RBXLImporter_OriginalClass", className)
                ctx.placeholdersByClass[className] = (ctx.placeholdersByClass[className] or 0) + 1
                return ph, "placeholder"
            end
            return nil, "fail"
        end

        local function dropClass(opts, className, parentIsRootWorkspace)
            if opts.Scripts == false and SCRIPT_CLASSES[className] then return true end
            if opts.Terrain == false and className == "Terrain" then return true end
            if className == "Camera" and parentIsRootWorkspace and not opts.ImportCamera then return true end
            return false
        end

        local function postParts(ctx, inst, ci)
            local opts = ctx.opts
            if not ci.part then return end
            if ctx.sl and opts.SLAnchor ~= false then
                local okA, a = pcall(getterP, inst, "Anchored")
                local okC, cc = pcall(getterP, inst, "CanCollide")
                local okg, cur = pcall(inst.GetAttribute, inst, "SL_Anchored")
                if okA and okg and cur == nil then pcall(inst.SetAttribute, inst, "SL_Anchored", a) end
                okg, cur = pcall(inst.GetAttribute, inst, "SL_CanCollide")
                if okC and okg and cur == nil then pcall(inst.SetAttribute, inst, "SL_CanCollide", cc) end
                if pcall(setterP, inst, "Anchored", true) then ctx.stats.slAnchored = (ctx.stats.slAnchored or 0) + 1 end
            elseif opts.AnchorDuringLoad ~= false then
                local okA, a = pcall(getterP, inst, "Anchored")
                if okA and a == false then
                    if pcall(setterP, inst, "Anchored", true) then
                        ctx.unanchored[#ctx.unanchored + 1] = inst
                    end
                end
            end
        end

        local function restoreParts(ctx)
            if ctx.sl then
                local n = 0
                for _, inst in ipairs(ctx.unanchored) do
                    if inst and inst.Parent then
                        local okA, origA = pcall(inst.GetAttribute, inst, "SL_Anchored")
                        local okC, origC = pcall(inst.GetAttribute, inst, "SL_CanCollide")
                        if okA and type(origA) == "boolean" then pcall(setterP, inst, "Anchored", origA) end
                        if okC and type(origC) == "boolean" then pcall(setterP, inst, "CanCollide", origC) end
                        n = n + 1
                        if n % 2000 == 0 then S.pace() end
                    end
                end
                ctx.unanchored = {}
                return n
            end
            if ctx.opts.RestoreAnchored == false then return 0 end
            local n = 0
            for _, inst in ipairs(ctx.unanchored) do
                if inst and inst.Parent then
                    pcall(setterP, inst, "Anchored", false)
                    n = n + 1
                    if n % 2000 == 0 then S.pace() end
                end
            end
            ctx.unanchored = {}
            return n
        end

        local function wireRefsAndShared(ctx)
            for k = 1, ctx.nref do
                local inst, prop, ref = ctx.refI[k], ctx.refN[k], ctx.refK[k]
                local target = ctx.refMap and ctx.refMap[ref]
                if inst and target then
                    pcall(setterP, inst, prop, target)
                end
                if k % 2000 == 0 then S.pace() end
            end
            for k = 1, ctx.nss do
                local inst, prop, md5 = ctx.ssI[k], ctx.ssN[k], ctx.ssK[k]
                local bytes = ctx.sharedStrings and ctx.sharedStrings[md5]
                if inst and bytes then
                    pcall(setterP, inst, prop, bytes)
                end
                if k % 2000 == 0 then S.pace() end
            end
        end

        local function runBin(ctx, model, targetParent, rootOverride, stats)
            local opts = ctx.opts
            local nodeClass, parentOf, kidsOf = model.nodeClass, model.parent, model.kids
            local colsByClass = {}
            for _, cls in ipairs(model.classList) do
                colsByClass[cls.id] = S.binColumns(model, cls)
            end
            local instByNode = {}
            local refMap = {}
            ctx.refMap = refMap

            local function resolveParent(idx)
                local p = parentOf[idx]
                if not p or p == 0 then
                    if rootOverride then return targetParent end
                    local cls = nodeClass[idx]
                    if cls then
                        local svc = serviceInstance(cls.name, true)
                        return svc or targetParent
                    end
                    return targetParent
                end
                return instByNode[p]
            end

            local total = model.count
            local done = 0
            local function visit(idx)
                S.pace()
                local cls = nodeClass[idx]
                if not cls then return end
                local cname = cls.name
                local liveP = resolveParent(idx)
                if not liveP then return end
                if dropClass(opts, cname, liveP == Workspace and rootOverride == nil) then return end
                if PROTECTED_CLASSES[cname] then
                    local existing = serviceInstance(cname, false)
                    if existing then
                        instByNode[idx] = existing
                        refMap[idx - 1] = existing
                        local ks = kidsOf[idx]
                        if ks then for _, c in ipairs(ks) do visit(c) end end
                        return
                    end
                end
                local inst, mode = makeNode(ctx, cname, liveP)
                if not inst then return end
                if mode == "new" then stats.created = stats.created + 1
                elseif mode == "merged" then stats.merged = stats.merged + 1
                elseif mode == "placeholder" then stats.placeholders = stats.placeholders + 1 end
                instByNode[idx] = inst
                refMap[idx - 1] = inst
                local ci = S.classInfo(ctx, cname, inst)
                local localIdx = 0
                for r = 1, cls.count do
                    if cls.refs[r] + 1 == idx then localIdx = r - 1; break end
                end
                local cols = colsByClass[cls.id]
                if cols then
                    local names, kinds, vals, n = {}, {}, {}, 0
                    for _, col in ipairs(cols) do
                        if col.get then
                            local okv, v = pcall(col.get, localIdx)
                            if okv and v ~= nil then
                                n = n + 1
                                names[n] = col.name
                                kinds[n] = S.binTypeNames[col.tid] or "String"
                                vals[n] = v
                            end
                        end
                    end
                    if n > 0 then
                        inst = S.applyProps(ctx, inst, ci, names, kinds, vals, n, false, false)
                        instByNode[idx] = inst
                        refMap[idx - 1] = inst
                    end
                end
                postParts(ctx, inst, ci)
                pcall(function() inst.Parent = liveP end)
                done = done + 1
                if done % 250 == 0 then
                    progress("import", 0.1 + 0.65 * (done / math.max(1, total)), format("Memuat %d / %d", done, total))
                end
                local ks = kidsOf[idx]
                if ks then
                    for _, c in ipairs(ks) do visit(c) end
                end
            end

            for _, r in ipairs(model.roots) do visit(r) end
            return true
        end

        local function runXml(ctx, data, targetParent, rootOverride, stats)
            local opts = ctx.opts
            local nodes = {}
            local refMap = {}
            ctx.refMap = refMap

            local okWalk, errWalk = pcall(S.xmlWalk, data, {
                sharedStrings = function(map) ctx.sharedStrings = map end,
                item = function(className, ref, parentIdx, pn, pk, pv, np)
                    local liveP
                    if parentIdx == 0 then
                        if rootOverride then
                            liveP = targetParent
                        else
                            liveP = serviceInstance(className, true) or targetParent
                        end
                    else
                        local pnNode = nodes[parentIdx]
                        liveP = pnNode and pnNode.inst
                    end
                    if not liveP then return nil end
                    if dropClass(opts, className, liveP == Workspace and rootOverride == nil) then return nil end
                    if PROTECTED_CLASSES[className] then
                        local existing = serviceInstance(className, false)
                        if existing then
                            local rec = {inst = existing, className = className}
                            nodes[#nodes + 1] = rec
                            if ref then refMap[ref] = existing end
                            return #nodes
                        end
                    end
                    local inst, mode = makeNode(ctx, className, liveP)
                    if not inst then return nil end
                    if mode == "new" then stats.created = stats.created + 1
                    elseif mode == "merged" then stats.merged = stats.merged + 1
                    elseif mode == "placeholder" then stats.placeholders = stats.placeholders + 1 end
                    if ref then refMap[ref] = inst end
                    local ci = S.classInfo(ctx, className, inst)
                    if np > 0 then
                        inst = S.applyProps(ctx, inst, ci, pn, pk, pv, np, true, false)
                        if ref then refMap[ref] = inst end
                    end
                    postParts(ctx, inst, ci)
                    pcall(function() inst.Parent = liveP end)
                    local rec = {inst = inst, className = className}
                    nodes[#nodes + 1] = rec
                    if #nodes % 250 == 0 then
                        progress("import", 0.1 + 0.65 * (math.min(#nodes, 5000) / 5000), format("Memuat %d objek", #nodes))
                    end
                    return #nodes
                end,
            })
            if not okWalk then return false, tostring(errWalk) end
            return true
        end

        function S.run(spec, opts, callbacks)
            opts = opts or {}
            callbacks = callbacks or {}
            local ctx = S.newCtx(opts)
            local startClock = clock()
            local state = {
                stage = "init", pct = 0, detail = "",
                stats = ctx.stats, failList = ctx.failList,
                placeholdersByClass = ctx.placeholdersByClass,
                elapsed = 0, cancelled = false, err = nil,
            }
            sess = {
                sliceStart = clock(),
                budget = opts.YieldBudget or 0.025,
                cancel = callbacks.cancel,
                yield = callbacks.yield,
                report = function()
                    state.elapsed = clock() - startClock
                    if callbacks.progress then pcall(callbacks.progress, state) end
                end,
            }

            local function finish(err)
                state.elapsed = clock() - startClock
                state.err = err
                state.cancelled = (err == CANCEL)
                if callbacks.progress then pcall(callbacks.progress, state) end
                sess = nil
                return state
            end

            local okMain, mainErr = pcall(function()
                ctx.sl = (opts.StudioLite ~= false) and S.detectSL() or false
                local targetParent = opts.TargetParent or Workspace
                local rootOverride = opts.RootOverride
                progress("parse", 0.05, "Membaca struktur file")
                local okExec, execErr
                if spec.kind == "binary" then
                    local model = spec.model or S.binLoad(spec.bin)
                    okExec, execErr = runBin(ctx, model, targetParent, rootOverride, ctx.stats)
                elseif spec.kind == "xml" then
                    okExec, execErr = runXml(ctx, spec.data, targetParent, rootOverride, ctx.stats)
                else
                    error("Format file tidak didukung", 0)
                end
                if not okExec then error(execErr or "Gagal memproses file", 0) end
                progress("wire", 0.8, "Menghubungkan referensi")
                wireRefsAndShared(ctx)
                if #ctx.scriptQ > 0 and S.phaseScripts then
                    progress("scripts", 0.92, "Menyiapkan script")
                    pcall(S.phaseScripts, ctx, function(d, t)
                        progress("scripts", 0.92 + 0.05 * (d / math.max(1, t)), format("Script %d / %d", d, t))
                    end)
                end
                progress("restore", 0.98, "Memulihkan part")
                restoreParts(ctx)
                progress("done", 1, "Selesai")
            end)

            if not okMain then
                return finish(mainErr)
            end
            return finish(nil)
        end
    end

    do
        local pcall, type, ipairs, pairs, tostring = pcall, type, ipairs, pairs, tostring
        local sub, lower, find, match, format = string.sub, string.lower, string.find, string.match, string.format
        local sort, concat = table.sort, table.concat

        local function norm(p)
            p = tostring(p or ""):gsub("\\", "/")
            while find(p, "//", 1, true) do p = p:gsub("//", "/") end
            if #p > 1 and sub(p, -1) == "/" then p = sub(p, 1, -2) end
            return p
        end
        local function isAbs(p) return sub(p, 1, 1) == "/" end
        local function join(dir, name)
            dir = norm(dir)
            if dir == "" or dir == "." then return name end
            return dir .. "/" .. name
        end
        local function extOf(path)
            local b = match(path, "([^/]+)$") or path
            local e = match(b, "(%.[^%.]+)$")
            return e and lower(e) or ""
        end
        local function baseOf(path)
            return match(path, "([^/]+)$") or path
        end
        local function isSupported(path)
            local e = extOf(path)
            return e == ".rbxl" or e == ".rbxm" or e == ".rbxlx" or e == ".rbxmx"
        end
        local function safeIsFile(path)
            local fn = safeFn("isfile")
            if type(fn) ~= "function" then return nil end
            local ok, r = pcall(fn, path)
            return ok and (r == true) or false
        end
        local function safeIsFolder(path)
            local fn = safeFn("isfolder")
            if type(fn) ~= "function" then return nil end
            local ok, r = pcall(fn, path)
            return ok and (r == true) or false
        end
        local function safeList(dir)
            local fn = safeFn("listfiles")
            if type(fn) ~= "function" then return nil end
            local ok, r = pcall(fn, dir)
            if ok and type(r) == "table" then return r end
            return nil
        end
        local function safeRead(path)
            local fn = safeFn("readfile")
            if type(fn) ~= "function" then return nil, "readfile tidak tersedia" end
            local ok, r = pcall(fn, path)
            if not ok then return nil, tostring(r) end
            if type(r) ~= "string" then return nil, "hasil readfile bukan string" end
            return r, nil
        end

        local function candidateDirs(extraDirs)
            local out, seen = {}, {}
            local function add(d)
                if type(d) ~= "string" or d == "" then return end
                local n = norm(d)
                local k = lower(n)
                if not seen[k] then
                    seen[k] = true
                    out[#out + 1] = n
                end
            end
            if type(extraDirs) == "table" then
                for _, d in ipairs(extraDirs) do add(d) end
            end
            for _, d in ipairs(OUTPUT_DIRS) do add(d) end
            return out
        end

        function S.scanFiles(extraDirs)
            local dirs = candidateDirs(extraDirs)
            local found, seen = {}, {}
            local queue = {}
            for _, d in ipairs(dirs) do
                if d == "." or safeIsFolder(d) then queue[#queue + 1] = {path = d, depth = 0} end
            end
            local qi, visited = 1, 0
            while queue[qi] and visited < 120 do
                local cur = queue[qi]; qi = qi + 1
                visited = visited + 1
                local entries = safeList(cur.path)
                if entries then
                    for _, raw in ipairs(entries) do
                        local p = norm(raw)
                        if not isAbs(p) and not find(p, "/", 1, true) then
                            p = join(cur.path, p)
                        end
                        local kl = lower(p)
                        if not seen[kl] then
                            if isSupported(p) then
                                seen[kl] = true
                                found[#found + 1] = {path = p, name = baseOf(p), ext = extOf(p)}
                            elseif cur.depth < 2 and safeIsFolder(p) then
                                seen[kl] = true
                                queue[#queue + 1] = {path = p, depth = cur.depth + 1}
                            end
                        end
                    end
                end
                if visited % 15 == 0 then task.wait() end
            end
            sort(found, function(a, b) return lower(a.name) < lower(b.name) end)
            return found
        end

        function S.readFile(path)
            if type(path) ~= "string" or path == "" then return nil, "path kosong" end
            local p = norm(path)
            if safeIsFile(p) == false then
                for _, d in ipairs(candidateDirs()) do
                    local alt = join(d, p)
                    if safeIsFile(alt) then p = alt; break end
                end
            end
            return safeRead(p)
        end

        local function fmtSize(bytes)
            bytes = tonumber(bytes) or 0
            if bytes < 1024 then return format("%d B", bytes) end
            if bytes < 1048576 then return format("%.1f KB", bytes / 1024) end
            if bytes < 1073741824 then return format("%.1f MB", bytes / 1048576) end
            return format("%.2f GB", bytes / 1073741824)
        end

        function S.analyze(pathOrData)
            local data, path, err
            if type(pathOrData) == "table" and type(pathOrData.data) == "string" then
                data = pathOrData.data
                path = pathOrData.path or pathOrData.name or "<memori>"
            elseif type(pathOrData) == "string" then
                if #pathOrData < 512 and (find(pathOrData, "/", 1, true) or find(pathOrData, "\\", 1, true) or isSupported(pathOrData)) then
                    path = pathOrData
                    data, err = S.readFile(path)
                    if not data then return {ok = false, path = path, err = err or "Gagal membaca file"} end
                else
                    data = pathOrData
                    path = "<memori>"
                end
            else
                return {ok = false, err = "Input tidak valid"}
            end
            local size = #data
            if size == 0 then return {ok = false, path = path, size = 0, err = "File kosong (0 byte)"} end
            local head = sub(data, 1, math.min(size, 512))
            local kind = S.detectFormat(head)
            if not kind then
                return {ok = false, path = path, size = size, sizeText = fmtSize(size), err = "Format file bukan .rbxl/.rbxm atau .rbxlx/.rbxmx"}
            end
            if kind == "binary" then
                local fb = buffer.fromstring(data)
                local okOpen, binOrErr = pcall(S.binOpen, fb, size)
                if not okOpen then
                    return {ok = false, path = path, kind = "binary", size = size, sizeText = fmtSize(size), err = tostring(binOrErr)}
                end
                local bin = binOrErr
                local okLoad, modelOrErr = pcall(S.binLoad, bin)
                if not okLoad then
                    return {ok = false, path = path, kind = "binary", compression = bin.compression, size = size, sizeText = fmtSize(size), err = tostring(modelOrErr)}
                end
                local model = modelOrErr
                local classes, scripts, parts, totalInst = {}, 0, 0, 0
                for _, cls in ipairs(model.classList) do
                    classes[cls.name] = (classes[cls.name] or 0) + cls.count
                    totalInst = totalInst + cls.count
                    if cls.name == "Script" or cls.name == "LocalScript" or cls.name == "ModuleScript" then
                        scripts = scripts + cls.count
                    elseif find(cls.name, "Part", 1, true) or cls.name == "UnionOperation" or cls.name == "MeshPart" then
                        parts = parts + cls.count
                    end
                end
                return {
                    ok = true, path = path, name = baseOf(path), kind = "binary",
                    compression = bin.compression, version = bin.version,
                    size = size, sizeText = fmtSize(size),
                    instances = totalInst, scripts = scripts, parts = parts,
                    classes = classes, model = model,
                }
            else
                local okScan, scanOrErr = pcall(S.xmlScan, data)
                if not okScan then
                    return {ok = false, path = path, kind = "xml", size = size, sizeText = fmtSize(size), err = tostring(scanOrErr)}
                end
                local sc = scanOrErr
                local scripts, parts = 0, 0
                for cname, cnt in pairs(sc.classes) do
                    if cname == "Script" or cname == "LocalScript" or cname == "ModuleScript" then scripts = scripts + cnt
                    elseif find(cname, "Part", 1, true) or cname == "UnionOperation" or cname == "MeshPart" then parts = parts + cnt end
                end
                return {
                    ok = true, path = path, name = baseOf(path), kind = "xml",
                    compression = "XML", size = size, sizeText = fmtSize(size),
                    instances = sc.total, scripts = scripts, parts = parts,
                    classes = sc.classes, data = data,
                }
            end
        end

        function S.import(pathOrData, opts, callbacks)
            opts = opts or {}
            callbacks = callbacks or {}
            local info = S.analyze(pathOrData)
            if not info or not info.ok then
                local errMsg = (info and info.err) or "File gagal dianalisis"
                return {ok = false, err = errMsg, info = info}
            end
            local spec
            if info.kind == "binary" then
                spec = {kind = "binary", model = info.model}
            else
                spec = {kind = "xml", data = info.data}
            end
            local res = S.run(spec, opts, callbacks)
            return {
                ok = (res.err == nil and not res.cancelled),
                cancelled = res.cancelled,
                err = res.err,
                elapsed = res.elapsed,
                stats = res.stats,
                failList = res.failList,
                placeholdersByClass = res.placeholdersByClass,
                info = info,
            }
        end

        function S.formatReport(imp)
            if not imp then return "Tidak ada hasil." end
            local lines = {}
            local function add(s) lines[#lines + 1] = s end
            local info = imp.info or {}
            add("=== RBXL/RBXM IMPORT REPORT ===")
            if info.name then
                add(string.format("File: %s (%s, %s)", tostring(info.name), tostring(info.sizeText or ""), tostring(info.compression or info.kind or "")))
            end
            if imp.cancelled then
                add("Status: DIBATALKAN")
            elseif imp.ok then
                add("Status: BERHASIL")
            else
                add("Status: GAGAL - " .. tostring(imp.err or "?"))
            end
            if imp.elapsed then
                add(string.format("Waktu: %.2f detik", imp.elapsed))
            end
            local st = imp.stats
            if st then
                add(string.format("Objek: %d | Digabung: %d | Placeholder: %d", st.created or 0, st.merged or 0, st.placeholders or 0))
                add(string.format("Properti: %d | Gagal: %d | Script: %d", st.propsSet or 0, st.propsFailed or 0, st.scripts or 0))
            end
            return concat(lines, "\n")
        end
    end

    return S
end)()

-- ==========================================
-- UI PANEL (IKYY IMPORTER)
-- ==========================================
local GUI_NAME = "IKYY_Importer_UI"
pcall(function()
    local old1 = CoreGui:FindFirstChild(GUI_NAME)
    if old1 then old1:Destroy() end
end)
pcall(function()
    local pg = Player:FindFirstChild("PlayerGui")
    local old2 = pg and pg:FindFirstChild(GUI_NAME)
    if old2 then old2:Destroy() end
end)

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = GUI_NAME
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local okParent = pcall(function()
    ScreenGui.Parent = CoreGui
end)
if not okParent or not ScreenGui.Parent then
    ScreenGui.Parent = Player:WaitForChild("PlayerGui")
end
SourceBridge.setGui(ScreenGui)

local ToggleBtn = Instance.new("TextButton")
ToggleBtn.Name = "ToggleBtn"
ToggleBtn.Size = UDim2.new(0, 130, 0, 34)
ToggleBtn.Position = UDim2.new(0, 14, 0, 14)
ToggleBtn.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
ToggleBtn.BorderSizePixel = 0
ToggleBtn.Font = Enum.Font.GothamBold
ToggleBtn.Text = "IKYY IMPORTER"
ToggleBtn.TextColor3 = Color3.fromRGB(245, 245, 250)
ToggleBtn.TextSize = 12
ToggleBtn.Parent = ScreenGui
Instance.new("UICorner", ToggleBtn).CornerRadius = UDim.new(0, 8)
local ToggleStroke = Instance.new("UIStroke", ToggleBtn)
ToggleStroke.Color = Color3.fromRGB(60, 60, 72)
ToggleStroke.Thickness = 1

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, 360, 0, 410)
MainFrame.Position = UDim2.new(0.5, -180, 0.5, -205)
MainFrame.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.Draggable = true
MainFrame.Parent = ScreenGui
Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 12)
local MainStroke = Instance.new("UIStroke", MainFrame)
MainStroke.Color = Color3.fromRGB(52, 52, 64)
MainStroke.Thickness = 1

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 38)
Header.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
Header.BorderSizePixel = 0
Header.Parent = MainFrame
Instance.new("UICorner", Header).CornerRadius = UDim.new(0, 12)

local TitleLbl = Instance.new("TextLabel")
TitleLbl.Size = UDim2.new(1, -80, 1, 0)
TitleLbl.Position = UDim2.new(0, 12, 0, 0)
TitleLbl.BackgroundTransparency = 1
TitleLbl.Font = Enum.Font.GothamBold
TitleLbl.Text = "IKYY RBXL/RBXM IMPORTER"
TitleLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
TitleLbl.TextSize = 13
TitleLbl.TextXAlignment = Enum.TextXAlignment.Left
TitleLbl.Parent = Header

local BrandLbl = Instance.new("TextLabel")
BrandLbl.Size = UDim2.new(0, 70, 1, 0)
BrandLbl.Position = UDim2.new(1, -78, 0, 0)
BrandLbl.BackgroundTransparency = 1
BrandLbl.Font = Enum.Font.Gotham
BrandLbl.Text = "by ikyy"
BrandLbl.TextColor3 = Color3.fromRGB(150, 150, 168)
BrandLbl.TextSize = 11
BrandLbl.TextXAlignment = Enum.TextXAlignment.Right
BrandLbl.Parent = Header

local PathBox = Instance.new("TextBox")
PathBox.Size = UDim2.new(1, -24, 0, 34)
PathBox.Position = UDim2.new(0, 12, 0, 48)
PathBox.BackgroundColor3 = Color3.fromRGB(26, 26, 33)
PathBox.BorderSizePixel = 0
PathBox.Font = Enum.Font.Gotham
PathBox.PlaceholderText = "Path file (.rbxl / .rbxm) atau pilih dari daftar..."
PathBox.PlaceholderColor3 = Color3.fromRGB(120, 120, 136)
PathBox.Text = ""
PathBox.TextColor3 = Color3.fromRGB(240, 240, 245)
PathBox.TextSize = 12
PathBox.ClearTextOnFocus = false
PathBox.TextXAlignment = Enum.TextXAlignment.Left
PathBox.Parent = MainFrame
Instance.new("UICorner", PathBox).CornerRadius = UDim.new(0, 8)
local PadPath = Instance.new("UIPadding", PathBox)
PadPath.PaddingLeft = UDim.new(0, 10)
PadPath.PaddingRight = UDim.new(0, 10)

local BtnRow = Instance.new("Frame")
BtnRow.Size = UDim2.new(1, -24, 0, 32)
BtnRow.Position = UDim2.new(0, 12, 0, 90)
BtnRow.BackgroundTransparency = 1
BtnRow.Parent = MainFrame

local function makeBtn(text, xScale, wScale, bgColor)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(wScale, -4, 1, 0)
    b.Position = UDim2.new(xScale, 2, 0, 0)
    b.BackgroundColor3 = bgColor
    b.BorderSizePixel = 0
    b.Font = Enum.Font.GothamBold
    b.Text = text
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.TextSize = 11
    b.Parent = BtnRow
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 7)
    return b
end

local ScanBtn = makeBtn("SCAN", 0, 0.333, Color3.fromRGB(42, 44, 56))
local AnalyzeBtn = makeBtn("ANALYZE", 0.333, 0.333, Color3.fromRGB(48, 72, 118))
local ImportBtn = makeBtn("IMPORT", 0.666, 0.334, Color3.fromRGB(38, 128, 78))

local FileList = Instance.new("ScrollingFrame")
FileList.Size = UDim2.new(1, -24, 0, 125)
FileList.Position = UDim2.new(0, 12, 0, 130)
FileList.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
FileList.BorderSizePixel = 0
FileList.ScrollBarThickness = 4
FileList.CanvasSize = UDim2.new(0, 0, 0, 0)
FileList.AutomaticCanvasSize = Enum.AutomaticSize.Y
FileList.Parent = MainFrame
Instance.new("UICorner", FileList).CornerRadius = UDim.new(0, 8)
local ListLayout = Instance.new("UIListLayout", FileList)
ListLayout.Padding = UDim.new(0, 4)
local ListPad = Instance.new("UIPadding", FileList)
ListPad.PaddingTop = UDim.new(0, 6)
ListPad.PaddingBottom = UDim.new(0, 6)
ListPad.PaddingLeft = UDim.new(0, 6)
ListPad.PaddingRight = UDim.new(0, 6)

local ProgressBg = Instance.new("Frame")
ProgressBg.Size = UDim2.new(1, -24, 0, 8)
ProgressBg.Position = UDim2.new(0, 12, 0, 263)
ProgressBg.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
ProgressBg.BorderSizePixel = 0
ProgressBg.Parent = MainFrame
Instance.new("UICorner", ProgressBg).CornerRadius = UDim.new(1, 0)

local ProgressFill = Instance.new("Frame")
ProgressFill.Size = UDim2.new(0, 0, 1, 0)
ProgressFill.BackgroundColor3 = Color3.fromRGB(64, 175, 112)
ProgressFill.BorderSizePixel = 0
ProgressFill.Parent = ProgressBg
Instance.new("UICorner", ProgressFill).CornerRadius = UDim.new(1, 0)

local StatusBox = Instance.new("TextLabel")
StatusBox.Size = UDim2.new(1, -24, 0, 120)
StatusBox.Position = UDim2.new(0, 12, 0, 278)
StatusBox.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
StatusBox.BorderSizePixel = 0
StatusBox.Font = Enum.Font.Code
StatusBox.Text = "Siap. Klik SCAN untuk mencari file .rbxl/.rbxm."
StatusBox.TextColor3 = Color3.fromRGB(215, 220, 232)
StatusBox.TextSize = 11
StatusBox.TextWrapped = true
StatusBox.TextXAlignment = Enum.TextXAlignment.Left
StatusBox.TextYAlignment = Enum.TextYAlignment.Top
StatusBox.Parent = MainFrame
Instance.new("UICorner", StatusBox).CornerRadius = UDim.new(0, 8)
local StatusPad = Instance.new("UIPadding", StatusBox)
StatusPad.PaddingTop = UDim.new(0, 8)
StatusPad.PaddingBottom = UDim.new(0, 8)
StatusPad.PaddingLeft = UDim.new(0, 8)
StatusPad.PaddingRight = UDim.new(0, 8)

ToggleBtn.MouseButton1Click:Connect(function()
    MainFrame.Visible = not MainFrame.Visible
end)

local function setStatus(text, pct)
    StatusBox.Text = tostring(text or "")
    if type(pct) == "number" then
        local clamped = math.clamp(pct, 0, 1)
        TweenService:Create(ProgressFill, TweenInfo.new(0.12), {
            Size = UDim2.new(clamped, 0, 1, 0)
        }):Play()
    end
end

local function refreshFiles()
    for _, child in ipairs(FileList:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    local files = RBXLImporter.scanFiles()
    if #files == 0 then
        setStatus("Tidak ada file .rbxl/.rbxm ditemukan di folder workspace/Copy Map. Ketik path manual di atas.", 0)
        return
    end
    setStatus("Ditemukan " .. #files .. " file. Pilih file lalu klik ANALYZE atau IMPORT.", 0)
    for _, f in ipairs(files) do
        local item = Instance.new("TextButton")
        item.Size = UDim2.new(1, 0, 0, 26)
        item.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
        item.BorderSizePixel = 0
        item.Font = Enum.Font.Gotham
        item.Text = "  " .. f.name
        item.TextColor3 = Color3.fromRGB(235, 235, 245)
        item.TextSize = 11
        item.TextXAlignment = Enum.TextXAlignment.Left
        item.Parent = FileList
        Instance.new("UICorner", item).CornerRadius = UDim.new(0, 6)
        item.MouseButton1Click:Connect(function()
            PathBox.Text = f.path
            setStatus("Terpilih: " .. f.path, 0)
        end)
    end
end

local busy = false

ScanBtn.MouseButton1Click:Connect(function()
    if busy then return end
    refreshFiles()
end)

AnalyzeBtn.MouseButton1Click:Connect(function()
    if busy then return end
    local target = PathBox.Text
    if target == "" then
        setStatus("Masukkan path file terlebih dahulu.", 0)
        return
    end
    busy = true
    setStatus("Menganalisis file...", 0.25)
    task.spawn(function()
        local info = RBXLImporter.analyze(target)
        if not info.ok then
            setStatus("GAGAL: " .. tostring(info.err), 0)
        else
            setStatus(string.format(
                "File: %s\nFormat: %s (%s) | Ukuran: %s\nTotal Objek: %d | Part: %d | Script: %d",
                tostring(info.name),
                tostring(info.kind),
                tostring(info.compression),
                tostring(info.sizeText),
                info.instances or 0,
                info.parts or 0,
                info.scripts or 0
            ), 1)
        end
        busy = false
    end)
end)

ImportBtn.MouseButton1Click:Connect(function()
    if busy then return end
    local target = PathBox.Text
    if target == "" then
        setStatus("Masukkan path file terlebih dahulu.", 0)
        return
    end
    busy = true
    setStatus("Memulai import...", 0.05)
    task.spawn(function()
        local res = RBXLImporter.import(target, {
            TargetParent = Workspace,
            RootOverride = (target:lower():sub(-5) == ".rbxm" or target:lower():sub(-6) == ".rbxmx") and true or nil,
            StudioLite = true,
        }, {
            progress = function(st)
                setStatus(string.format("[%s] %s (%.1fs)", tostring(st.stage), tostring(st.detail), st.elapsed or 0), st.pct or 0)
            end
        })
        setStatus(RBXLImporter.formatReport(res), res.ok and 1 or 0)
        busy = false
    end)
end)

refreshFiles()
print("IKYY IMPORTER AKTIF BY IKYY")
