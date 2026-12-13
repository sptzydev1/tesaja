if not game:IsLoaded() then
    game.Loaded:Wait()
end
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local Player = Players.LocalPlayer or Players.PlayerAdded:Wait()
do
    local FIREBASE_API_KEY = "AIzaSyDMmfvDNCXCRm6kxoALt-kIrJA_bFFHvWQ"
    local FIREBASE_PROJECT_ID = "cr-community-31ae1"
    local FIREBASE_AUTH_URL = "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=" .. FIREBASE_API_KEY
    local FIREBASE_TOKEN_URL = "https://securetoken.googleapis.com/v1/token?key=" .. FIREBASE_API_KEY
    local FIRESTORE_PRESENCE_URL = "https://firestore.googleapis.com/v1/projects/"
        .. FIREBASE_PROJECT_ID .. "/databases/(default)/documents/copy_map_presence/"
    local GENERATOR_VERSION = "r2.1.10"
    local HEARTBEAT_SECONDS = 20
    local PresenceHttpService = game:GetService("HttpService")
    local presenceEnv = (getgenv and getgenv()) or _G
    local presenceToken = {}
    presenceEnv.RBXMGeneratorPresenceToken = presenceToken
    local function fbNow()
        return os.time()
    end
    local function fbHttp(options)
        local genv = (getgenv and getgenv()) or _G
        local req = rawget(genv, "request") or rawget(genv, "http_request")
        if type(req) ~= "function" then
            local synTable = rawget(genv, "syn")
            if type(synTable) == "table" then req = synTable.request end
        end
        if type(req) ~= "function" then return nil, "HTTP request API tidak tersedia" end
        local ok, result = pcall(req, options)
        if not ok or type(result) ~= "table" then return nil, tostring(result or "HTTP request gagal") end
        local code = tonumber(result.StatusCode or result.status_code or result.Status) or 0
        local body = tostring(result.Body or result.body or "")
        if code < 200 or code >= 300 then
            return nil, "HTTP " .. tostring(code) .. (body ~= "" and (" | " .. body:sub(1, 300)) or "")
        end
        return result
    end
    local function fbString(v) return {stringValue = tostring(v or "")} end
    local function fbInt(v) return {integerValue = tostring(math.floor(tonumber(v) or 0))} end
    local auth = {idToken = "", refreshToken = "", expiresAt = 0}
    local function fbSignIn()
        local res, err = fbHttp({
            Url = FIREBASE_AUTH_URL,
            Method = "POST",
            Headers = {["Content-Type"] = "application/json"},
            Body = PresenceHttpService:JSONEncode({returnSecureToken = true}),
        })
        if not res then return false, err end
        local ok, data = pcall(function() return PresenceHttpService:JSONDecode(res.Body or res.body or "") end)
        if not ok or type(data) ~= "table" or not data.idToken then return false, "Firebase Auth response tidak valid" end
        auth.idToken = tostring(data.idToken)
        auth.refreshToken = tostring(data.refreshToken or "")
        auth.expiresAt = fbNow() + (tonumber(data.expiresIn) or 3600) - 60
        return true
    end
    local function fbRefresh()
        if auth.refreshToken == "" then return fbSignIn() end
        local res = fbHttp({
            Url = FIREBASE_TOKEN_URL,
            Method = "POST",
            Headers = {["Content-Type"] = "application/x-www-form-urlencoded"},
            Body = "grant_type=refresh_token&refresh_token=" .. PresenceHttpService:UrlEncode(auth.refreshToken),
        })
        if not res then return fbSignIn() end
        local ok, data = pcall(function() return PresenceHttpService:JSONDecode(res.Body or res.body or "") end)
        if not ok or type(data) ~= "table" or not data.id_token then return fbSignIn() end
        auth.idToken = tostring(data.id_token)
        auth.refreshToken = tostring(data.refresh_token or auth.refreshToken)
        auth.expiresAt = fbNow() + (tonumber(data.expires_in) or 3600) - 60
        return true
    end
    local function fbEnsureAuth()
        if auth.idToken ~= "" and auth.expiresAt > fbNow() then return true end
        return fbRefresh()
    end
    local function fbWrite(status)
        local lp = game:GetService("Players").LocalPlayer
        if not lp then return false end
        if not fbEnsureAuth() then return false end
        local uid = tostring(lp.UserId)
        local fields = {
            userId = fbString(uid),
            username = fbString(lp.Name),
            displayName = fbString(lp.DisplayName),
            status = fbString(status),
            lastSeen = fbInt(fbNow()),
            copyMapVersion = fbString(GENERATOR_VERSION),
        }
        local function send()
            return fbHttp({
                Url = FIRESTORE_PRESENCE_URL .. uid .. "?key=" .. FIREBASE_API_KEY,
                Method = "PATCH",
                Headers = {
                    ["Content-Type"] = "application/json",
                    ["Authorization"] = "Bearer " .. auth.idToken,
                },
                Body = PresenceHttpService:JSONEncode({fields = fields}),
            })
        end
        local res = send()
        if res then return true end
        if fbRefresh() then
            res = send()
        end
        return res ~= nil
    end
    task.spawn(function()
        pcall(function()
            fbWrite("online")
            while presenceEnv.RBXMGeneratorPresenceToken == presenceToken do
                task.wait(HEARTBEAT_SECONDS)
                if presenceEnv.RBXMGeneratorPresenceToken ~= presenceToken then break end
                if not game:GetService("Players").LocalPlayer then break end
                fbWrite("online")
            end
        end)
    end)
end
local PlayerGui = Player:WaitForChild("PlayerGui")
local ENV = _G
pcall(function()
    if type(getgenv) == "function" then
        local e = getgenv()
        if type(e) == "table" then ENV = e end
    end
end)
local function getFn(name)
    local f
    pcall(function() f = ENV[name] end)
    if type(f) == "function" then return f end
    pcall(function() f = _G[name] end)
    if type(f) == "function" then return f end
    return nil
end
local makefolder = getFn("makefolder")
local isfolder   = getFn("isfolder")
local isfile     = getFn("isfile")
local listfiles  = getFn("listfiles")
local readfile   = getFn("readfile")
local writefile  = getFn("writefile")
local gethui     = getFn("gethui")
local loadstringFn = getFn("loadstring") or loadstring
local PREFERRED_OUTPUT_DIR = "ZADataStorage/Copy Map"
local OUTPUT_DIRS = {
    "Delta/Workspace",
    "delta/workspace",
    "workspace",
    "Workspace",
    "RBXM_Generator",
    "/sdcard/Delta/Workspace",
    "/sdcard/delta/workspace",
    "/sdcard/Android/Delta/Workspace",
}
local function normPath(p)
    p = tostring(p or ""):gsub("\\", "/")
    while p:find("//", 1, true) do p = p:gsub("//", "/") end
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
    if not isfolder then return nil end
    local ok, result = pcall(isfolder, path)
    return ok and result == true or nil
end
local function tryMakeFolder(path)
    if not makefolder then return false end
    return pcall(makefolder, path)
end
local function ensureOutputDir(path)
    path = normPath(path)
    if tryIsFolder(path) == true then return true end
    local current = ""
    for part in path:gmatch("[^/]+") do
        current = (current == "" and path:sub(1,1) == "/" and "/" or current)
            .. (current == "/" and "" or (current ~= "" and "/" or ""))
            .. part
        if tryIsFolder(current) ~= true then
            pcall(tryMakeFolder, current)
        end
    end
    return tryIsFolder(path) == true
end
local function chooseOutputDir()
    if ensureOutputDir(PREFERRED_OUTPUT_DIR) then return normPath(PREFERRED_OUTPUT_DIR) end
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
    if not isfile then return path end
    local ok, exists = pcall(isfile, path)
    if ok and exists then
        for i = 2, 9999 do
            local candidate = root .. "/" .. safe .. "_" .. i .. ext
            local e = false
            pcall(function() e = isfile(candidate) == true end)
            if not e then return candidate end
        end
    end
    return path
end
local EXACT_SOURCE_ONLY = true
local SourceBridge = (function()
local B = {}
local CFG = {
    UseGC = true,
    UseUpvalues = true,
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
    GcMaxObjects = 700000,
    GcTimeBudget = 4,
    GcYieldEvery = 3000,
    KeyedScanMax = 8000,
    UpvalueMaxFunctions = 40000,
    UpvalueTimeBudget = 2,
    GuiMaxNodes = 80000,
    GuiTimeBudget = 3,
    DmMaxNodes = 150000,
    DmTimeBudget = 3,
    TitleMaxLevel = 4,
    TitlePaneMaxNodes = 1500,
}
B.cfg = CFG
local ScriptEditorService
pcall(function() ScriptEditorService = game:GetService("ScriptEditorService") end)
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
        gc = nil, gui = nil, dm = nil,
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
local function pathIsUnique(scr)
    ensureUniverse()
    local ok, f = pcall(function() return scr:GetFullName():lower() end)
    if not ok then return false end
    return (Session.pathCount[f] or 0) <= 1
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
    local ghp = getFn("gethiddenproperty")
    if ghp then
        local ok2, t2 = pcall(ghp, scr, "Source")
        if ok2 and usableSource(t2) and #t2 > 0 then
            info.prop = "FOUND (hidden property)"
            return t2, "SOURCE_HIDDEN"
        end
    end
    if ok and type(text) == "string" then
        info.prop = "NOT AVAILABLE (kosong / tidak terbaca)"
    else
        info.prop = "NOT AVAILABLE"
    end
    return nil
end
function B.store()
    local t = B._store
    if t then return t end
    local host = (type(ENV) == "table" and ENV) or _G
    local ok, cur = pcall(rawget, host, "ScriptStore")
    if ok and type(cur) == "table" then
        t = cur
    else
        t = setmetatable({}, {__mode = "k"})
        pcall(rawset, host, "ScriptStore", t)
    end
    B._store = t
    return t
end
local function providerStore(scr, info)
    local v = B.store()[scr]
    if usableSource(v) and #v > 0 then return v, "STORE" end
    return nil
end
local function providerCaptured(scr, info)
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
                    text, how = content, cls .. ".ContentText (RichText)"
                else
                    text, how = stripRichText(raw), cls .. ".Text (RichText dibersihkan)"
                end
            else
                text, how = raw, cls .. ".Text"
            end
        end
    end
    if (text == nil or #text == 0) then
        local okA, attrs = pcall(function() return node:GetAttributes() end)
        if okA and type(attrs) == "table" then
            for key, value in pairs(attrs) do
                if sourceNames[tostring(key):lower()] and type(value) == "string" and #value > 0 then
                    return value, cls .. ".Attribute:" .. tostring(key)
                end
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
    if not CFG.UseLinkedText then info.link = "DISABLED" return nil end
    local cands, visited = gatherLinked(scr)
    info.linkNodes = #cands
    if #cands == 0 then
        info.link = string.format("NOT FOUND (tidak ada TextBox/StringValue di dalam script; %d node dicek)", visited)
        return nil
    end
    local byRank, ranks = {}, {}
    for _, c in ipairs(cands) do
        if not byRank[c.rank] then byRank[c.rank] = {}; ranks[#ranks + 1] = c.rank end
        table.insert(byRank[c.rank], c.node)
    end
    table.sort(ranks)
    local notes = {}
    for _, rank in ipairs(ranks) do
        local first, firstHow, firstNode
        local conflict, emptyN = false, 0
        for _, node in ipairs(byRank[rank]) do
            local text, how = readTextCarrier(node)
            if type(text) == "string" then
                if #text == 0 then
                    emptyN += 1
                elseif plausibleSource(text, false) then
                    if not first then
                        first, firstHow, firstNode = text, how, node
                    elseif first ~= text then
                        conflict = true
                    end
                else
                    notes[#notes + 1] = node.Name .. ": teks tidak valid sebagai source"
                end
            end
        end
        if first and not conflict then
            info.link = string.format("FOUND (%s, %s, %d byte)", firstNode.Name, firstHow, #first)
            return first, "LINKED_TEXT"
        elseif conflict then
            notes[#notes + 1] = "AMBIGUOUS: beberapa node peringkat sama berisi teks berbeda"
        elseif emptyN > 0 then
            notes[#notes + 1] = string.format("%d node kosong (script belum pernah dibuka di editor?)", emptyN)
        end
    end
    info.link = "NOT FOUND (" .. #cands .. " node teks: " .. table.concat(notes, "; "):sub(1, 140) .. ")"
    return nil
end
local function recVisible(rec)
    if rec.vis == nil then
        local vis = true
        local cur = rec.node
        for _ = 1, 40 do
            if not cur then break end
            local ok, hidden = pcall(function()
                if cur:IsA("GuiObject") then return cur.Visible == false end
                if cur:IsA("LayerCollector") then return cur.Enabled == false end
                return false
            end)
            if ok and hidden then vis = false break end
            cur = cur.Parent
        end
        rec.vis = vis
    end
    return rec.vis
end
local function normalizeTitle(text, rich)
    local s = rich and stripRichText(text) or text
    s = s:gsub("^%s+", "")
    s = s:gsub("%s+$", "")
    s = s:gsub("%s*%*$", "")
    return s
end
local function buildGuiSnapshot()
    local S = Session
    if S.gui then return S.gui end
    local snap = {
        nodes = {}, tb = 0, tl = 0, rich = 0, byParent = {},
        titleIndex = {}, stitchFail = {}, truncated = false,
    }
    S.gui = snap
    local roots, seenRoot = {}, {}
    local function addRoot(r)
        if r and not seenRoot[r] then seenRoot[r] = true; roots[#roots + 1] = r end
    end
    pcall(function() addRoot(game:GetService("Players").LocalPlayer:FindFirstChild("PlayerGui")) end)
    pcall(function() addRoot(game:GetService("CoreGui")) end)
    local hui = getFn("gethui")
    if hui then
        local okh, holder = pcall(hui)
        if okh then addRoot(holder) end
    end
    local t0, n, stop = os.clock(), 0, false
    for _, root in ipairs(roots) do
        if stop then break end
        local ok, desc = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, node in ipairs(desc) do
                n += 1
                if n > CFG.GuiMaxNodes then snap.truncated = true; stop = true; break end
                if n % 3000 == 0 then
                    if os.clock() - t0 > CFG.GuiTimeBudget then snap.truncated = true; stop = true; break end
                    task.wait()
                end
                local cls = node.ClassName
                if cls == "TextBox" or cls == "TextLabel" or cls == "TextButton" then
                    local skip = false
                    if generatorGui then
                        local okd, inside = pcall(function() return node:IsDescendantOf(generatorGui) end)
                        skip = okd and inside
                    end
                    if not skip then
                        local okT, text = pcall(function() return node.Text end)
                        if okT and type(text) == "string" then
                            local rich = false
                            pcall(function() rich = node.RichText == true end)
                            local rec = {node = node, text = text, rich = rich, class = cls}
                            snap.nodes[#snap.nodes + 1] = rec
                            if cls == "TextBox" then snap.tb += 1 else snap.tl += 1 end
                            if rich then snap.rich += 1 end
                            local p = node.Parent
                            if p then
                                local l = snap.byParent[p]
                                if not l then l = {}; snap.byParent[p] = l end
                                l[#l + 1] = rec
                            end
                            if #text > 0 and #text <= 160 and not text:find("\n", 1, true) then
                                local key = normalizeTitle(text, rich):lower()
                                if key ~= "" then
                                    local tl = snap.titleIndex[key]
                                    if not tl then tl = {}; snap.titleIndex[key] = tl end
                                    tl[#tl + 1] = rec
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return snap
end
local function parseGutter(text)
    if type(text) ~= "string" or #text < 3 then return nil end
    local expect = 1
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local n = line:match("^%s*(%d+)%s*$")
        if n then
            if tonumber(n) ~= expect then return nil end
            expect += 1
        elseif line ~= "" or expect == 1 then
            return nil
        end
    end
    if expect - 1 >= 2 then return expect - 1 end
    return nil
end
local function findGutterNear(snap, parent)
    local holders = {parent, parent and parent.Parent}
    for _, h in ipairs(holders) do
        local list = h and snap.byParent[h]
        if list then
            for _, r in ipairs(list) do
                local n = parseGutter(r.text)
                if n then return n end
            end
        end
    end
    return nil
end
local function canvasProof(parent, rowCount, rowH)
    local cur = parent
    for _ = 1, 6 do
        if not cur then break end
        if cur.ClassName == "ScrollingFrame" then
            local ok, cy = pcall(function() return cur.CanvasSize.Y.Offset end)
            if ok and rowH > 0 and cy > 0 then
                return cy <= rowH * (rowCount + 3)
            end
        end
        cur = cur.Parent
    end
    return false
end
local function stitchLines(parent, recs, snap)
    local rows = {}
    for _, r in ipairs(recs) do
        if r.class ~= "TextBox" and not r.text:find("\n", 1, true) then
            local ok, pos = pcall(function() return r.node.AbsolutePosition end)
            if ok and pos then
                rows[#rows + 1] = {
                    rec = r, y = pos.Y, x = pos.X,
                    text = r.rich and stripRichText(r.text) or r.text,
                }
            end
        end
    end
    if #rows < 3 then return nil, "FEW_ROWS" end
    table.sort(rows, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    local groups = {}
    for _, r in ipairs(rows) do
        local g = groups[#groups]
        if g and math.abs(g.y - r.y) <= 1 then
            g.items[#g.items + 1] = r
        else
            groups[#groups + 1] = {y = r.y, items = {r}}
        end
    end
    local twoCol = 0
    for _, g in ipairs(groups) do
        if #g.items >= 2 and g.items[1].text:match("^%s*%d+%s*$") then twoCol += 1 end
    end
    local deltas = {}
    for i = 2, #groups do deltas[#deltas + 1] = groups[i].y - groups[i - 1].y end
    table.sort(deltas)
    local rowH = deltas[math.max(1, math.floor(#deltas / 2))] or 0
    local lines, proof = {}, nil
    if twoCol >= math.ceil(#groups * 0.6) then
        for i, g in ipairs(groups) do
            local num = g.items[1].text:match("^%s*(%d+)%s*$")
            if not num or tonumber(num) ~= i then return nil, "GUTTER_NOT_CONTIGUOUS" end
            if #g.items > 2 then return nil, "TOKEN_ROWS" end
            lines[i] = g.items[2] and g.items[2].text or ""
        end
        if canvasProof(parent, #groups, rowH) then proof = "CANVAS" end
    else
        for i, g in ipairs(groups) do
            if #g.items ~= 1 then return nil, "TOKEN_ROWS" end
            lines[i] = g.items[1].text
        end
        local n = findGutterNear(snap, parent)
        if n and n == #groups then
            proof = "GUTTER_COUNT"
        elseif canvasProof(parent, #groups, rowH) then
            proof = "CANVAS"
        end
    end
    if not proof and not CFG.AllowUnverifiedLineStitch then
        return nil, "UNPROVEN_COMPLETE (kemungkinan hanya baris yang terlihat)"
    end
    return table.concat(lines, "\n"), {mode = twoCol >= math.ceil(#groups * 0.6) and "GUTTER_ROW" or "PLAIN_ROWS", lines = #lines, proof = proof or "NONE"}
end
local function areaOf(node)
    local a = 0
    pcall(function()
        local s = node.AbsoluteSize
        a = math.max(0, s.X) * math.max(0, s.Y)
    end)
    return a
end
local function getBuffers(snap)
    if snap.buffers then return snap.buffers end
    local list = {}
    snap.buffers = list
    for _, rec in ipairs(snap.nodes) do
        if #list >= 200 then break end
        local text = rec.text
        local lines = 0
        if #text >= 2 then
            for _ in text:gmatch("\n") do
                lines += 1
                if lines >= 3 then break end
            end
        end
        if (rec.class == "TextBox" and #text >= 1) or lines >= 2 or #text >= 300 then
            local plain = rec.rich and stripRichText(text) or text
            if plausibleSource(plain, true) and not parseGutter(plain) then
                list[#list + 1] = {
                    rec = rec, node = rec.node, plain = plain, len = #plain,
                    area = areaOf(rec.node),
                    kind = rec.rich and "EDITOR_RICHTEXT"
                        or (rec.class == "TextBox" and "EDITOR_TEXTBOX" or "EDITOR_LABEL"),
                }
            end
        end
    end
    if CFG.AllowStitchedLines then
        local attempts = 0
        for parent, recs in pairs(snap.byParent) do
            if #recs >= 3 and #recs <= 6000 and attempts < 300 then
                attempts += 1
                local ok, text, meta = pcall(stitchLines, parent, recs, snap)
                if ok and type(text) == "string" then
                    list[#list + 1] = {
                        rec = recs[1], node = parent, plain = text, len = #text,
                        area = areaOf(parent), kind = "EDITOR_LINES", stitched = true, meta = meta,
                    }
                else
                    local reason = ok and tostring(meta) or tostring(text)
                    if reason ~= "FEW_ROWS" and #snap.stitchFail < 30 then
                        snap.stitchFail[#snap.stitchFail + 1] = reason
                    end
                end
            end
        end
    end
    return list
end
local function lookupTitles(snap, scr)
    local keys = {}
    local okf, full = pcall(function() return scr:GetFullName():lower() end)
    if okf then
        keys[#keys + 1] = full
        keys[#keys + 1] = "game." .. full
    end
    if nameIsUnique(scr) then
        local n = scr.Name:lower()
        keys[#keys + 1] = n
        keys[#keys + 1] = n .. ".lua"
        keys[#keys + 1] = n .. ".luau"
    end
    local out, seen = {}, {}
    for _, k in ipairs(keys) do
        local list = snap.titleIndex[k]
        if list then
            for _, r in ipairs(list) do
                if not seen[r] and recVisible(r) then
                    seen[r] = true
                    out[#out + 1] = r
                end
            end
        end
    end
    return out
end
local paneSizeCache = setmetatable({}, {__mode = "k"})
local function paneSize(a)
    local c = paneSizeCache[a]
    if c == nil then
        local ok, d = pcall(function() return #a:GetDescendants() end)
        c = ok and d or math.huge
        paneSizeCache[a] = c
    end
    return c
end
local function commonLevel(bufNode, titleNode)
    local a = bufNode.Parent
    for lvl = 1, CFG.TitleMaxLevel do
        if not a then return nil end
        local ok, inside = pcall(function() return titleNode:IsDescendantOf(a) end)
        if ok and inside then
            if paneSize(a) <= CFG.TitlePaneMaxNodes then return lvl, a end
            return nil
        end
        a = a.Parent
    end
    return nil
end
local function tabStripAmbiguous(snap, titleRec)
    ensureUniverse()
    local p = titleRec.node.Parent
    local gp = p and p.Parent
    local ourKey = normalizeTitle(titleRec.text, titleRec.rich):lower()
    for key, list in pairs(snap.titleIndex) do
        if key ~= ourKey and Session.universeLower[key] then
            for _, r in ipairs(list) do
                local rp = r.node.Parent
                if (rp == p or (gp and rp and rp.Parent == gp)) and recVisible(r) then
                    return true
                end
            end
        end
    end
    return false
end
local function providerGui(scr, info)
    if not CFG.UseGuiProviders then info.open = "DISABLED" return nil end
    local snap = buildGuiSnapshot()
    local bufs = getBuffers(snap)
    info.tb, info.tl, info.rich = snap.tb, snap.tl, snap.rich > 0
    if #bufs == 0 then
        info.open = "NOT FOUND (tidak ada buffer editor)"
        return nil
    end
    local titles = lookupTitles(snap, scr)
    if #titles == 0 then
        info.open = string.format("NOT FOUND (buffer=%d, judul untuk '%s' tidak terlihat)", #bufs, scr.Name)
        return nil
    end
    local bestLevel, bestBuf, bestTitle, ambiguous = math.huge, nil, nil, false
    for _, t in ipairs(titles) do
        for _, b in ipairs(bufs) do
            local lvl = commonLevel(b.node, t.node)
            if lvl then
                if lvl < bestLevel then
                    bestLevel, bestBuf, bestTitle, ambiguous = lvl, b, t, false
                elseif lvl == bestLevel and b.plain ~= bestBuf.plain then
                    ambiguous = true
                end
            end
        end
    end
    if not bestBuf then
        info.open = "NOT FOUND (judul ada, tapi tidak satu pane dengan buffer)"
        return nil
    end
    if ambiguous then
        info.open = "AMBIGUOUS (beberapa buffer berbeda pada level sama)"
        return nil
    end
    if tabStripAmbiguous(snap, bestTitle) then
        info.open = "AMBIGUOUS (banyak tab script; gunakan tombol CAPTURE)"
        return nil
    end
    info.open = string.format("FOUND (%s, level %d)", bestBuf.kind, bestLevel)
    return bestBuf.plain, bestBuf.kind
end
local IDENT_KEYS = {
    "Script", "script", "Instance", "instance", "Object", "object",
    "SourceContainer", "sourceContainer", "LuaSourceContainer",
    "Target", "target", "Owner", "owner", "Ref", "ref", "Container", "container",
}
local PATH_KEYS = {"FullName", "fullName", "Path", "path", "ScriptPath", "scriptPath", "Id", "id"}
local NAME_KEYS = {"Name", "name", "ScriptName", "scriptName"}
local NEST_KEYS = {
    "Document", "document", "ScriptDocument", "scriptDocument", "Doc", "doc",
    "Editor", "editor", "Info", "info", "Data", "data", "Meta", "meta",
    "scriptInfo", "ScriptInfo", "metadata", "Metadata",
}
local SRC_KEYS = {
    "Source", "source", "SourceCode", "sourceCode", "Code", "code",
    "EditorSource", "editorSource", "SourceText", "sourceText", "CodeText", "codeText",
    "Buffer", "buffer", "Content", "content", "Text", "text", "Body", "body",
}
local GENERIC_RANK = 13
local function newIndex()
    return {
        byInst = {}, byPath = {}, byName = {},
        tables = 0, cands = 0, funcs = nil, nfuncs = 0,
        truncated = false, state = "NOT BUILT", note = "", inUp = false, upDone = false,
    }
end
local function addCandidate(idx, inst, pathLower, nameLower, src, via, rank, cat)
    if not inst and not pathLower and rank >= GENERIC_RANK then return end
    local c = {src = src, via = via, rank = rank, cat = idx.inUp and "deep" or cat, up = idx.inUp}
    if inst then
        local l = idx.byInst[inst]; if not l then l = {}; idx.byInst[inst] = l end
        l[#l + 1] = c
    end
    if pathLower then
        local l = idx.byPath[pathLower]; if not l then l = {}; idx.byPath[pathLower] = l end
        l[#l + 1] = c
    end
    if nameLower and not inst and not pathLower then
        local l = idx.byName[nameLower]; if not l then l = {}; idx.byName[nameLower] = l end
        l[#l + 1] = c
    end
    idx.cands += 1
end
local function pickIdentity(t)
    local inst, path, name
    for i = 1, #IDENT_KEYS do
        local v = rawget(t, IDENT_KEYS[i])
        if v ~= nil and typeof(v) == "Instance" and isLuaSource(v) then inst = v break end
    end
    for i = 1, #PATH_KEYS do
        local v = rawget(t, PATH_KEYS[i])
        if type(v) == "string" and #v > 2 and #v < 400 and v:find(".", 1, true) then
            path = v:lower() break
        end
    end
    for i = 1, #NAME_KEYS do
        local v = rawget(t, NAME_KEYS[i])
        if type(v) == "string" and #v > 0 and #v < 200 then
            if v:find(".", 1, true) and not path then path = v:lower()
            else name = v:lower() end
            break
        end
    end
    return inst, path, name
end
local function pickSources(t, out)
    for i = 1, #SRC_KEYS do
        local v = rawget(t, SRC_KEYS[i])
        if type(v) == "string" and plausibleSource(v, i >= GENERIC_RANK) then
            out[#out + 1] = {v, SRC_KEYS[i], i}
        end
    end
end
local function keyedScan(idx, t)
    local k, v = next(t)
    local probe, hit = 0, false
    while k ~= nil and probe < 8 do
        probe += 1
        local tk = typeof(k)
        if tk == "Instance" then
            hit = true break
        elseif tk == "string" and #k < 300 and k:find("^[%w_ ]+%.[%w_%. %-]+$") then
            hit = true break
        end
        k, v = next(t, k)
    end
    if not hit then return end
    local n = 0
    for key, val in next, t do
        n += 1
        if n > CFG.KeyedScanMax then break end
        local inst, pathLower
        local tk = typeof(key)
        if tk == "Instance" then
            if isLuaSource(key) then inst = key end
        elseif tk == "string" and #key < 400 then
            pathLower = key:lower()
        end
        if inst or pathLower then
            if type(val) == "string" then
                if plausibleSource(val, true) then
                    addCandidate(idx, inst, pathLower, nil, val, "KEYED_MAP", 0, "deep")
                end
            elseif type(val) == "table" then
                local srcs = {}
                pickSources(val, srcs)
                if #srcs == 0 then
                    for i = 1, #NEST_KEYS do
                        local sub = rawget(val, NEST_KEYS[i])
                        if type(sub) == "table" then pickSources(sub, srcs) end
                    end
                end
                for _, s in ipairs(srcs) do
                    addCandidate(idx, inst, pathLower, nil, s[1], "KEYED_MAP." .. s[2], s[3], "deep")
                end
            end
        end
    end
end
local function inspectRegistryTable(idx, t)
    local inst, path, name = pickIdentity(t)
    local srcs = {}
    pickSources(t, srcs)
    if #srcs == 0 or not (inst or path or name) then
        for i = 1, #NEST_KEYS do
            local sub = rawget(t, NEST_KEYS[i])
            if type(sub) == "table" then
                if not (inst or path or name) then
                    local i2, p2, n2 = pickIdentity(sub)
                    inst, path, name = inst or i2, path or p2, name or n2
                end
                if #srcs == 0 then pickSources(sub, srcs) end
            end
        end
    end
    if #srcs > 0 and (inst or path or name) then
        for _, s in ipairs(srcs) do
            addCandidate(idx, inst, path, name, s[1], s[2], s[3], "registry")
        end
    end
    keyedScan(idx, t)
end
local function buildGcIndex()
    local S = Session
    if S.gc then return S.gc end
    local idx = newIndex()
    S.gc = idx
    if not CFG.UseGC then idx.state = "DISABLED" return idx end
    local getgcFn = getFn("getgc")
    if not getgcFn then idx.state = "NOT AVAILABLE" return idx end
    local ok, objects = pcall(getgcFn, true)
    if not ok or type(objects) ~= "table" then
        idx.state = "FAILED"
        idx.note = tostring(objects):sub(1, 80)
        return idx
    end
    idx.state = "OK"
    local keepFuncs = CFG.UseUpvalues and getFn("getupvalues") or (CFG.UseUpvalues and type(debug) == "table" and debug.getupvalues) or nil
    if keepFuncs then idx.funcs = {} end
    local t0 = os.clock()
    local total = math.min(#objects, CFG.GcMaxObjects)
    for i = 1, total do
        local v = objects[i]
        local tv = type(v)
        if tv == "table" then
            idx.tables += 1
            pcall(inspectRegistryTable, idx, v)
        elseif tv == "function" and idx.funcs and idx.nfuncs < CFG.UpvalueMaxFunctions then
            idx.nfuncs += 1
            idx.funcs[idx.nfuncs] = v
        end
        if i % CFG.GcYieldEvery == 0 then
            if os.clock() - t0 > CFG.GcTimeBudget then idx.truncated = true break end
            task.wait()
        end
    end
    if #objects > CFG.GcMaxObjects then idx.truncated = true end
    objects = nil
    return idx
end
local function scanUpvalues(idx)
    if idx.upDone then return end
    idx.upDone = true
    if not idx.funcs then return end
    local gu = getFn("getupvalues") or (type(debug) == "table" and debug.getupvalues)
    if type(gu) ~= "function" then return end
    local iscc = getFn("iscclosure")
    local t0 = os.clock()
    idx.inUp = true
    for i = 1, #idx.funcs do
        local f = idx.funcs[i]
        local skip = false
        if iscc then
            local okc, isC = pcall(iscc, f)
            skip = okc and isC == true
        end
        if not skip then
            local ok, ups = pcall(gu, f)
            if ok and type(ups) == "table" then
                local n = 0
                for _, up in pairs(ups) do
                    n += 1
                    if n > 200 then break end
                    if type(up) == "table" then pcall(inspectRegistryTable, idx, up) end
                end
            end
        end
        if i % 1500 == 0 then
            if os.clock() - t0 > CFG.UpvalueTimeBudget then break end
            task.wait()
        end
    end
    idx.inUp = false
    idx.funcs = nil
end
local function resolveFromIndex(idx, scr, cat)
    local okf, fullLower = pcall(function() return scr:GetFullName():lower() end)
    if not okf then return nil, 0 end
    local best, bestScore, count = nil, nil, 0
    local function consider(list, base)
        if not list then return end
        for _, c in ipairs(list) do
            if c.cat == cat then
                count += 1
                local score = base - c.rank * 10 + math.min(#c.src, 100000) / 1000
                if not best or score > bestScore then best, bestScore = c, score end
            end
        end
    end
    consider(idx.byInst[scr], 3000)
    if pathIsUnique(scr) then
        consider(idx.byPath[fullLower], 2000)
        consider(idx.byPath["game." .. fullLower], 2000)
    end
    if not best then
        local list = idx.byName[scr.Name:lower()]
        if list and nameIsUnique(scr) then
            local first, consistent = nil, true
            for _, c in ipairs(list) do
                if c.cat == cat and c.rank < GENERIC_RANK then
                    count += 1
                    if not first then first = c
                    elseif first.src ~= c.src then consistent = false end
                end
            end
            if first and consistent then best = first end
        end
    end
    return best, count
end
local function providerRegistry(scr, info)
    local idx = buildGcIndex()
    local best, count = resolveFromIndex(idx, scr, "registry")
    info.reg = count
    if best then return best.src, "RUNTIME_REGISTRY" end
    return nil
end
local function providerDeep(scr, info)
    local idx = buildGcIndex()
    local best, count = resolveFromIndex(idx, scr, "deep")
    if not best then
        scanUpvalues(idx)
        best, count = resolveFromIndex(idx, scr, "deep")
    end
    info.deep = count
    if best then return best.src, best.up and "CLOSURE_UPVALUE" or "DEEP_RUNTIME_STORE" end
    return nil
end
local function buildDmIndex()
    local S = Session
    if S.dm then return S.dm end
    local idx = {byName = {}, n = 0, state = "OK", truncated = false}
    S.dm = idx
    if not CFG.UseDataModelScan then idx.state = "DISABLED" return idx end
    local ok, nodes = pcall(function() return game:GetDescendants() end)
    if not ok then idx.state = "FAILED" return idx end
    local t0 = os.clock()
    for i, d in ipairs(nodes) do
        if i > CFG.DmMaxNodes then idx.truncated = true break end
        if i % 5000 == 0 then
            if os.clock() - t0 > CFG.DmTimeBudget then idx.truncated = true break end
            task.wait()
        end
        if d.ClassName == "StringValue" then
            local okv, v = pcall(function() return d.Value end)
            if okv and type(v) == "string" and plausibleSource(v, true) then
                local nm = d.Name:lower()
                local l = idx.byName[nm]; if not l then l = {}; idx.byName[nm] = l end
                l[#l + 1] = v
                idx.n += 1
            end
        end
    end
    return idx
end
local function providerDataModel(scr, info)
    local idx = buildDmIndex()
    if not nameIsUnique(scr) then info.dm = 0 return nil end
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
    {"OPEN_EDITOR_GUI", providerGui},
    {"RUNTIME_REGISTRY", providerRegistry},
    {"DEEP_RUNTIME", providerDeep},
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
        elseif not ok then
            info.errors = info.errors or {}
            info.errors[#info.errors + 1] = p[1] .. ": " .. tostring(text):sub(1, 80)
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
local DECOMPILE_TIMEOUT = 6
local function decompileOne(scr)
    local dec = getFn("decompile")
    if not dec then return nil end
    local done, ok, res = false, false, nil
    local th = task.spawn(function()
        ok, res = pcall(dec, scr)
        done = true
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < DECOMPILE_TIMEOUT do task.wait() end
    if not done then
        pcall(task.cancel, th)
        return nil
    end
    if not ok or type(res) ~= "string" then return nil end
    res = res:gsub("\0", "\\0")
    local head = res:gsub("^%s+", ""):sub(1, 60)
    if head == "" then return nil end
    if head:find("-- Your Executor does NOT have a Decompiler", 1, true) == 1
        or head:find("-- Decompiling is disabled", 1, true) == 1
        or head:find("-- Not found in already decompiled", 1, true) == 1
        or head:find("-- The Script is Empty", 1, true) == 1
        or head:find("--[[ Failed to decompile", 1, true) == 1
        or head:find("-- Failed to decompile", 1, true) == 1
        or head:find("-- Decompiler timed out", 1, true) == 1 then
        return nil
    end
    if #res > CFG.MaxSourceBytes then return nil end
    return res
end
function B.prefetch(root, progress, allowDecompile)
    local scripts, skipped = B.collectScripts(root)
    local stats = {total = #scripts, exact = 0, decompiled = 0, unavailable = 0, kinds = {}, internal = skipped}
    local missing = {}
    local pending = {}
    for i, s in ipairs(scripts) do
        local text, kind = readBest(s, false)
        if text then
            stats.exact += 1
            stats.kinds[kind] = (stats.kinds[kind] or 0) + 1
        else
            pending[#pending + 1] = s
        end
        if progress and (i % 3 == 0 or i == #scripts) then pcall(progress, i, #scripts) end
        if i % 8 == 0 then task.wait() end
    end
    local canDecompile = allowDecompile == true and getFn("decompile") ~= nil
    for i, s in ipairs(pending) do
        local got = false
        if canDecompile then
            local cancelled = false
            pcall(function() cancelled = (ENV.CMR_cancel == true) end)
            if cancelled then canDecompile = false end
        end
        if canDecompile then
            if progress then pcall(progress, #scripts, #scripts, "Decompile " .. i .. " / " .. #pending .. "  -  " .. tostring(s.Name)) end
            local text = decompileOne(s)
            if text then
                Session.cache[s], Session.kind[s] = text, "DECOMPILE"
                stats.decompiled += 1
                got = true
            end
        end
        if not got then
            stats.unavailable += 1
            local okN, full = pcall(function() return s:GetFullName() end)
            missing[#missing + 1] = okN and full or tostring(s.Name)
        end
        if canDecompile or i % 20 == 0 then task.wait() end
    end
    return stats, missing
end
function B.dumpTree(scr, add)
    add("")
    add("[SourceDebug:TREE] isi script (tanpa konten):")
    local count = 0
    local function walk(node, depth)
        if count >= CFG.TreeMaxNodes then return end
        count += 1
        local cls = node.ClassName
        local line = string.rep("  ", depth) .. "- [" .. cls .. "] " .. node.Name
        if cls == "TextBox" or cls == "TextLabel" or cls == "TextButton" then
            local rich, t, c = false, nil, nil
            pcall(function() rich = node.RichText == true end)
            pcall(function() t = node.Text end)
            pcall(function() c = node.ContentText end)
            local nl = 0
            if type(t) == "string" then nl = select(2, t:gsub("\n", "\n")) end
            line = line .. string.format("  Text=%s Content=%s RichText=%s newline=%d",
                type(t) == "string" and (#t .. "B") or "?",
                type(c) == "string" and (#c .. "B") or "?",
                tostring(rich), nl)
        elseif cls == "StringValue" then
            local v
            pcall(function() v = node.Value end)
            line = line .. "  Value=" .. (type(v) == "string" and (#v .. "B") or "?")
        end
        local okA, attrs = pcall(function() return node:GetAttributes() end)
        if okA and type(attrs) == "table" then
            local names = {}
            for k, v in pairs(attrs) do
                if #names < 6 then
                    names[#names + 1] = tostring(k) .. (type(v) == "string" and ("(" .. #v .. "B)") or "")
                end
            end
            if #names > 0 then line = line .. "  attrs=" .. table.concat(names, ",") end
        end
        add(line)
        if depth < 3 then
            local okc, ch = pcall(function() return node:GetChildren() end)
            if okc then
                for _, c in ipairs(ch) do walk(c, depth + 1) end
            end
        end
    end
    local okc, ch = pcall(function() return scr:GetChildren() end)
    if okc then
        for _, c in ipairs(ch) do walk(c, 1) end
    end
    if count == 0 then add("  (script tidak punya child)") end
end
function B.diagnose(root, maxScripts)
    B.newSession()
    maxScripts = maxScripts or 25
    local scripts, skippedInternal = B.collectScripts(root)
    local out = {}
    local function add(s) out[#out + 1] = s end
    local foundCount = 0
    for i, scr in ipairs(scripts) do
        if i > maxScripts then
            add(string.format("... +%d script lain tidak ditampilkan", #scripts - maxScripts))
            break
        end
        local text, kind = readBest(scr, true)
        local info = getInfo(scr)
        add("[SourceDebug]")
        add("Target:")
        add(scr:GetFullName())
        add("")
        add("ScriptEditorService:")
        add(info.ses)
        add("")
        add("Script.Source:")
        add(info.prop)
        add("")
        add("Linked child text (mis. SL_CodeTextBox):")
        add(info.link)
        add("")
        add("Open Editor:")
        add(info.open)
        add("")
        add("TextBox:")
        add(tostring(info.tb))
        add("")
        add("TextLabel:")
        add(tostring(info.tl))
        add("")
        add("RichText:")
        add(info.rich and "FOUND" or "NOT FOUND")
        add("")
        add("Runtime Registry:")
        add(tostring(info.reg))
        add("")
        add("Deep Runtime:")
        add(tostring(info.deep))
        add("")
        add("DataModel Registry:")
        add(tostring(info.dm))
        add("")
        add("Storage:")
        add(tostring(info.storage))
        add("")
        if text then
            foundCount += 1
            add("Provider:")
            add(tostring(kind))
            add("")
            add("Length:")
            add(tostring(#text))
            add("")
            add("Target:")
            add(scr:GetFullName())
            add("")
            add("Candidate:")
            add("FOUND")
        else
            add("Candidate:")
            add("NOT FOUND -> Exact source unavailable")
        end
        if not text then
            pcall(B.dumpTree, scr, add)
        end
        if info.errors then
            add("")
            add("ProviderErrors:")
            for _, e in ipairs(info.errors) do add("  " .. e) end
        end
        add("--------------------------------")
    end
    local S = Session
    add("[SourceDebug:SYSTEM]")
    add(string.format("Scripts di target: %d | source ditemukan: %d (dari %d yang dicek) | helper SL_ dilewati: %d",
        #scripts, foundCount, math.min(#scripts, maxScripts), skippedInternal or 0))
    do
        local roots = B.collectInternalRoots(root)
        local seen = {}
        for _, r in ipairs(roots) do
            local k = r.ClassName .. ":" .. r.Name
            seen[k] = (seen[k] or 0) + 1
        end
        local parts = {}
        for k, c in pairs(seen) do
            if #parts < 8 then parts[#parts + 1] = k .. " x" .. c end
        end
        add("SL_ akar internal: " .. (#parts > 0 and table.concat(parts, ", ") or "tidak ada"))
    end
    add("ScriptEditorService: " .. (ScriptEditorService and "tersedia" or "TIDAK tersedia"))
    add("getgc: " .. (getFn("getgc") and "ada" or "tidak ada")
        .. " | getupvalues: " .. ((getFn("getupvalues") or (type(debug) == "table" and debug.getupvalues)) and "ada" or "tidak ada")
        .. " | gethiddenproperty: " .. (getFn("gethiddenproperty") and "ada" or "tidak ada"))
    if S.gc then
        add(string.format("GC index: state=%s tables=%d candidates=%d funcs=%d truncated=%s %s",
            S.gc.state, S.gc.tables, S.gc.cands, S.gc.nfuncs, tostring(S.gc.truncated), S.gc.note))
    end
    if S.dm then
        add(string.format("DataModel index: state=%s stringvalue-kandidat=%d truncated=%s",
            S.dm.state, S.dm.n, tostring(S.dm.truncated)))
    end
    local snap = S.gui
    if snap then
        add(string.format("GUI snapshot: TextBox=%d TextLabel/Button=%d RichText=%d buffers=%d truncated=%s",
            snap.tb, snap.tl, snap.rich, snap.buffers and #snap.buffers or 0, tostring(snap.truncated)))
        if snap.buffers then
            local shown = 0
            for _, b in ipairs(snap.buffers) do
                shown += 1
                if shown > 15 then break end
                local path = ""
                pcall(function() path = b.node:GetFullName() end)
                local lines = select(2, b.plain:gsub("\n", "\n")) + 1
                add(string.format("  buffer[%d] kind=%s len=%d lines=%d area=%d visible=%s path=%s",
                    shown, b.kind, b.len, lines, b.area, tostring(recVisible(b.rec)), path:sub(-120)))
                if b.meta then
                    add(string.format("      stitch: mode=%s lines=%d proof=%s", b.meta.mode, b.meta.lines, b.meta.proof))
                end
            end
        end
        if #snap.stitchFail > 0 then
            local counts = {}
            for _, r in ipairs(snap.stitchFail) do counts[r] = (counts[r] or 0) + 1 end
            for r, c in pairs(counts) do add(string.format("  stitch-ditolak x%d: %s", c, r)) end
        end
    else
        add("GUI snapshot: belum dibangun (provider GUI tidak dijalankan)")
    end
    add("Catatan: source TIDAK dicetak penuh. Tidak ada decompile / source palsu.")
    return out, {total = #scripts, found = foundCount}
end
function B.resolveByText(text, root)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil, "teks kosong" end
    local scripts = B.collectScripts(root or game)
    local lower = text:lower()
    local exact = {}
    for _, s in ipairs(scripts) do
        local okf, full = pcall(function() return s:GetFullName():lower() end)
        if okf and (full == lower or full == "game." .. lower) then return s end
        if s.Name:lower() == lower then exact[#exact + 1] = s end
    end
    if #exact == 1 then return exact[1] end
    if #exact > 1 then return nil, "nama '" .. text .. "' dipakai " .. #exact .. " script; ketik full path" end
    return nil, "script '" .. text .. "' tidak ditemukan"
end
function B.capture(scr)
    if not isLuaSource(scr) then return false, "Target bukan Script/LocalScript/ModuleScript." end
    B.newSession()
    local snap = buildGuiSnapshot()
    local bufs = getBuffers(snap)
    local vis = {}
    for _, b in ipairs(bufs) do
        if recVisible(b.rec) then vis[#vis + 1] = b end
    end
    if #vis == 0 then
        return false, "Tidak ada buffer editor yang terlihat. Buka script di editor dulu."
    end
    table.sort(vis, function(a, b)
        if a.area ~= b.area then return a.area > b.area end
        return a.len > b.len
    end)
    local best, second = vis[1], vis[2]
    if second and second.plain ~= best.plain and second.len >= 40 and second.area >= best.area * 0.8 then
        return false, "Ambigu: ada lebih dari satu buffer editor terlihat dengan ukuran serupa. Tutup panel lain lalu ulangi."
    end
    captured[scr] = best.plain
    return true, string.format("%s <- %s (%d byte)", scr:GetFullName(), best.kind, #best.plain)
end
return B
end)()
local readBestScriptSource = SourceBridge.read
local ENGINE_SOURCE = ...
local engineExport = nil
local engineLoading = false
local function findEngine()
    return engineExport
end
local function loadEngine()
    if type(engineExport) == "function" then return engineExport end
    if engineLoading then return nil, "Engine sedang dimuat." end
    if type(loadstringFn) ~= "function" then
        return nil, "loadstring() tidak tersedia."
    end
    engineLoading = true
    pcall(function()
        local env = getgenv and getgenv() or _G or shared
        env.CMR_readBestScriptSource = readBestScriptSource
        env.CMR_exactSourceOnly = EXACT_SOURCE_ONLY
    end)
    local okCompile, loader, compileErr = pcall(loadstringFn, ENGINE_SOURCE, "Embedded_RBXM_Serializer")
    if not okCompile or type(loader) ~= "function" then
        engineLoading = false
        return nil, "Engine RBXM gagal di-compile: " .. tostring(compileErr or loader)
    end
    local okRun, result = pcall(loader)
    if not okRun or type(result) ~= "function" then
        engineLoading = false
        return nil, "Engine RBXM gagal diinisialisasi: " .. tostring(result)
    end
    engineExport = result
    engineLoading = false
    return result
end
local PlaceKit = {}
PlaceKit.YIELD_SLICE = 0.02
PlaceKit.CATALOG = {
    {"Workspace",           "Map, Terrain, Camera",                             false},
    {"Players",             "Pengaturan Players",                               false},
    {"Lighting",            "Cahaya, Sky, Atmosphere",                          false},
    {"MaterialService",     "Material dan variant",                             false},
    {"ReplicatedFirst",     "Dimuat paling awal",                               false},
    {"ReplicatedStorage",   "Modul dan remote bersama",                         false},
    {"ServerScriptService", "Script server",                                    true},
    {"ServerStorage",       "Penyimpanan server",                               true},
    {"StarterGui",          "GUI awal pemain",                                  false},
    {"StarterPack",         "Tool awal pemain",                                 false},
    {"StarterPlayer",       "StarterPlayerScripts dan StarterCharacterScripts", false},
    {"Teams",               "Tim",                                              false},
    {"SoundService",        "Suara dan efek audio",                             false},
    {"Chat",                "Chat klasik",                                      false},
    {"TextChatService",     "Chat baru",                                        false},
    {"LocalizationService", "Tabel lokalisasi",                                 false},
    {"TestService",         "Pengujian",                                        false},
    {"VoiceChatService",    "Voice chat",                                       false},
}
PlaceKit.INTERNAL_PATTERNS = {"^SL_", "^SLVM", "^StudioLite", "^Studio_Lite"}
local SCRIPT_CLASS = {Script = true, LocalScript = true, ModuleScript = true}
local MIRROR_CLASS = {Folder = true, Model = true, Configuration = true}
local SCAN_SKIP = {CoreGui = true, CorePackages = true, RobloxPluginGuiService = true, PluginGuiService = true}
local REMOTE_CLASS = {RemoteEvent = true, RemoteFunction = true, UnreliableRemoteEvent = true, BindableEvent = true, BindableFunction = true}
local function normName(s)
    return (tostring(s):lower():gsub("[^%w]", ""))
end
function PlaceKit.isInternalName(name)
    local n = tostring(name)
    for _, pat in ipairs(PlaceKit.INTERNAL_PATTERNS) do
        if n:find(pat) then return true end
    end
    return false
end
function PlaceKit.findServices()
    local list = {}
    for _, def in ipairs(PlaceKit.CATALOG) do
        local ok, svc = pcall(function() return game:FindService(def[1]) end)
        if not (ok and typeof(svc) == "Instance") then svc = nil end
        if svc or def[3] == true then
            list[#list + 1] = {
                name = def[1], desc = def[2], serverSide = (def[3] == true),
                instance = svc,
                mirrors = {}, useMirror = false, mirrorOff = false, manualInst = nil,
                kids = {}, excluded = {},
                items = nil, scripts = nil,
            }
        end
    end
    return list
end
function PlaceKit.studioLiteContainer(className)
    local key = (className == "ServerScriptService") and "sss" or "ss"
    local function try(tbl)
        if type(tbl) ~= "table" then return nil end
        local okv, v = pcall(function() return tbl[key] end)
        if okv and typeof(v) == "Instance" then
            local oka, alive = pcall(function() return v:IsDescendantOf(game) end)
            if oka and alive then return v end
        end
        return nil
    end
    local okR, renv = pcall(function() return getrenv() end)
    if okR and type(renv) == "table" then
        local c = try(renv._G)
        if c then return c end
    end
    local c2 = try(_G)
    if c2 then return c2 end
    local okK, kids = pcall(function() return game:GetChildren() end)
    if okK then
        for _, ch in ipairs(kids) do
            local okN, hit = pcall(function() return ch.Name == className and ch.ClassName ~= className end)
            if okN and hit then return ch end
        end
    end
    return nil
end
function PlaceKit.discoverMirrors(list)
    local targets = {}
    for _, e in ipairs(list) do
        e.mirrors = {}
        e.useMirror = false
        if e.serverSide then targets[#targets + 1] = {key = normName(e.name), entry = e} end
    end
    if #targets == 0 then return end
    local found = {}
    local function consider(d)
        local key = normName(d.Name)
        for _, t in ipairs(targets) do
            local exact = (key == t.key)
            if exact or key:find(t.key, 1, true) then
                local e = t.entry
                local inside = false
                if e.instance then
                    local okI, r = pcall(function() return d:IsDescendantOf(e.instance) end)
                    inside = okI and r == true
                end
                if not inside then
                    local arr = found[e]
                    if not arr then
                        arr = {}
                        found[e] = arr
                    end
                    arr[#arr + 1] = {inst = d, exact = exact}
                end
            end
        end
    end
    local steps = 0
    local okR, roots = pcall(function() return game:GetChildren() end)
    if okR then
        for _, root in ipairs(roots) do
            if not SCAN_SKIP[root.ClassName] then
                local okD, desc = pcall(function() return root:GetDescendants() end)
                if okD then
                    for i = 1, #desc do
                        local d = desc[i]
                        if MIRROR_CLASS[d.ClassName] then consider(d) end
                        steps += 1
                        if steps % 4000 == 0 then task.wait() end
                    end
                end
            end
        end
    end
    local nilFn = getFn("getnilinstances")
    if nilFn then
        local okN, nils = pcall(nilFn)
        if okN and type(nils) == "table" then
            for i = 1, math.min(#nils, 30000) do
                local d = nils[i]
                if typeof(d) == "Instance" and MIRROR_CLASS[d.ClassName] then consider(d) end
                if i % 4000 == 0 then task.wait() end
            end
        end
    end
    for _, t in ipairs(targets) do
        local e = t.entry
        local okS, cont = pcall(PlaceKit.studioLiteContainer, e.name)
        if okS and cont then
            local inside = false
            if e.instance then
                local okI, r = pcall(function() return cont:IsDescendantOf(e.instance) end)
                inside = okI and r == true
            end
            if not inside then
                local arr = found[e]
                if not arr then
                    arr = {}
                    found[e] = arr
                end
                local dup = false
                for _, x in ipairs(arr) do
                    if x.inst == cont then
                        x.exact = true
                        dup = true
                        break
                    end
                end
                if not dup then arr[#arr + 1] = {inst = cont, exact = true} end
            end
        end
    end
    for _, t in ipairs(targets) do
        local e = t.entry
        local arr = found[e] or {}
        for _, c in ipairs(arr) do
            local okC, desc = pcall(function() return c.inst:GetDescendants() end)
            c.count = (okC and type(desc) == "table") and #desc or 0
            c.path = c.inst:GetFullName()
        end
        table.sort(arr, function(a, b)
            if a.exact ~= b.exact then return a.exact end
            return a.count > b.count
        end)
        local kept = {}
        for _, c in ipairs(arr) do
            if c.count > 0 then
                local nested = false
                for _, k in ipairs(kept) do
                    local okI, r = pcall(function() return c.inst:IsDescendantOf(k.inst) end)
                    if okI and r == true then
                        nested = true
                        break
                    end
                end
                if not nested then kept[#kept + 1] = c end
            end
        end
        e.mirrors = kept
        e.useMirror = (#kept > 0) and (not e.mirrorOff)
        if e.manualInst and not e.mirrorOff then
            PlaceKit.setManual(e, e.manualInst)
        end
    end
end
function PlaceKit.resolvePath(text)
    local cur = game
    local steps = 0
    for part in tostring(text):gmatch("[^%./\\]+") do
        part = part:match("^%s*(.-)%s*$")
        if part ~= "" and not (steps == 0 and part:lower() == "game") then
            local nxt = nil
            pcall(function() nxt = cur:FindFirstChild(part) end)
            if not nxt then return nil, "tidak ketemu: " .. part end
            cur = nxt
        end
        steps += 1
    end
    if cur == game then return nil, "path kosong" end
    return cur
end
function PlaceKit.setManual(e, inst)
    local okC, desc = pcall(function() return inst:GetDescendants() end)
    local count = (okC and type(desc) == "table") and #desc or 0
    e.manualInst = inst
    e.mirrorOff = false
    local kept = {{inst = inst, exact = true, count = count, path = inst:GetFullName(), manual = true}}
    for _, c in ipairs(e.mirrors) do
        if not c.manual and c.inst ~= inst then kept[#kept + 1] = c end
    end
    e.mirrors = kept
    e.useMirror = true
end
function PlaceKit.recount(e)
    local items, scripts = 0, 0
    for _, k in ipairs(e.kids) do
        if e.excluded[k.inst] ~= true then
            items += k.n
            scripts += k.scripts
        end
    end
    e.items, e.scripts = items, scripts
end
function PlaceKit.scanEntry(e)
    local kids = {}
    local budget = 0
    local function addFrom(container, fromMirror)
        local okC, children = pcall(function() return container:GetChildren() end)
        if not okC or type(children) ~= "table" then return end
        for _, k in ipairs(children) do
            local n, sc = 1, 0
            local okD, desc = pcall(function() return k:GetDescendants() end)
            if okD and type(desc) == "table" then
                n += #desc
                for i = 1, #desc do
                    local d = desc[i]
                    if SCRIPT_CLASS[d.ClassName] and not SourceBridge.isSLInternal(d) then sc += 1 end
                end
                budget += #desc
            end
            if SCRIPT_CLASS[k.ClassName] and not SourceBridge.isSLInternal(k) then sc += 1 end
            kids[#kids + 1] = {inst = k, name = k.Name, class = k.ClassName, n = n, scripts = sc, mirror = fromMirror}
            budget += 1
            if budget >= 3000 then
                budget = 0
                task.wait()
            end
        end
    end
    if e.instance then addFrom(e.instance, false) end
    if e.useMirror then
        for _, m in ipairs(e.mirrors) do addFrom(m.inst, true) end
    end
    for _, k in ipairs(kids) do
        if e.excluded[k.inst] == nil then
            local isChar = false
            if e.name == "Workspace" and k.class == "Model" then
                local okP, pl = pcall(function() return game:GetService("Players"):GetPlayerFromCharacter(k.inst) end)
                isChar = (okP and pl ~= nil)
            end
            e.excluded[k.inst] = isChar or (k.class == "Player") or PlaceKit.isInternalName(k.name)
        end
    end
    e.kids = kids
    PlaceKit.recount(e)
end
function PlaceKit.setSourceMode(strict, bag, recovered)
    pcall(function()
        ENV.CMR_readBestScriptSource = readBestScriptSource
        ENV.CMR_exactSourceOnly = (strict == true)
        ENV.CMR_blankUnreadable = (strict ~= true)
        ENV.CMR_decompileFallback = false
        ENV.CMR_unreadableScripts = bag
        ENV.CMR_recoveredScripts = recovered
        ENV.CMR_cancel = false
    end)
end
function PlaceKit.cancel()
    pcall(function() ENV.CMR_cancel = true end)
end
function PlaceKit.buildIgnore(list)
    local ignore, seen = {}, {}
    local function add(inst)
        if inst and not seen[inst] then
            seen[inst] = true
            ignore[#ignore + 1] = inst
        end
    end
    for _, entry in ipairs(list) do
        if entry.instance then
            for _, inst in ipairs(SourceBridge.collectInternalRoots(entry.instance)) do add(inst) end
        end
        if entry.useMirror then
            for _, m in ipairs(entry.mirrors) do
                for _, inst in ipairs(SourceBridge.collectInternalRoots(m.inst)) do add(inst) end
            end
        end
        for inst, ex in pairs(entry.excluded) do
            if ex == true then add(inst) end
        end
    end
    pcall(function()
        for _, child in ipairs(Workspace:GetChildren()) do
            local n = tostring(child.Name):lower()
            if n == "rbxmworkspacegenerator" or n:find("flycamera", 1, true) then add(child) end
        end
    end)
    return ignore
end
PlaceKit.mapName = nil
local GENERIC_MAP_NAMES = {
    ["ugc"] = true, ["game"] = true, ["place"] = true, ["baseplate"] = true,
    ["untitled game"] = true, ["untitled"] = true, ["unnamed"] = true, ["roblox"] = true,
}
PlaceKit.mapSource = nil
function PlaceKit.fetchMapName()
    local cands = {}
    local function add(src, n)
        if type(n) ~= "string" then return end
        local clean = PlaceKit.cleanName(n)
        if clean ~= "" then cands[#cands + 1] = {name = n, clean = clean, src = src} end
    end
    local universeId = tonumber(game.GameId) or 0
    if universeId > 0 then
        local req = getFn("request") or getFn("http_request")
        if not req then
            pcall(function() if syn and type(syn.request) == "function" then req = syn.request end end)
        end
        if req then
            local hosts = {"https://games.roblox.com", "https://games.roproxy.com"}
            for _, host in ipairs(hosts) do
                local got = false
                pcall(function()
                    local res = req({Url = host .. "/v1/games?universeIds=" .. tostring(universeId), Method = "GET"})
                    if type(res) == "table" and type(res.Body) == "string" and (res.StatusCode == nil or res.StatusCode == 200) then
                        local data = game:GetService("HttpService"):JSONDecode(res.Body)
                        local first = type(data) == "table" and type(data.data) == "table" and data.data[1]
                        if type(first) == "table" and type(first.name) == "string" and first.name ~= "" then
                            add("experience", first.name)
                            got = true
                        end
                    end
                end)
                if got then break end
            end
        end
    end
    pcall(function()
        local info = game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
        if type(info) == "table" then add("place", info.Name) end
    end)
    pcall(function() add("game", game.Name) end)
    local pick
    for _, c in ipairs(cands) do
        if not GENERIC_MAP_NAMES[string.lower(c.clean)] then pick = c break end
    end
    pick = pick or cands[1]
    if pick then
        PlaceKit.mapName = pick.name
        PlaceKit.mapSource = pick.src
    else
        PlaceKit.mapName = "Place"
        PlaceKit.mapSource = "bawaan"
    end
    return PlaceKit.mapName
end
function PlaceKit.getMapName()
    return PlaceKit.mapName or PlaceKit.fetchMapName()
end
function PlaceKit.cleanName(text)
    local s = tostring(text or "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    local lower = s:lower()
    if lower:sub(-6) == ".rbxlx" then
        s = s:sub(1, -7)
    elseif lower:sub(-5) == ".rbxl" then
        s = s:sub(1, -6)
    end
    s = s:gsub('[<>:"/\\|%?%*]', "_"):gsub("%c", "_")
    s = s:gsub("^[%s%.]+", ""):gsub("[%s%.]+$", "")
    local okLen, len = pcall(utf8.len, s)
    if okLen and len and len > 80 then
        local okOff, off = pcall(utf8.offset, s, 81)
        if okOff and off then s = s:sub(1, off - 1) end
    elseif not okLen or not len then
        if #s > 80 then s = s:sub(1, 80) end
    end
    s = s:gsub("[%s%.]+$", "")
    return s
end
function PlaceKit.resolveFileName(custom)
    local s = PlaceKit.cleanName(custom)
    if s == "" then s = PlaceKit.cleanName(PlaceKit.getMapName()) end
    if s == "" then s = "Place" end
    return s
end
function PlaceKit.writeDiagnostics(dir, failures)
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    add("COPY MAP BY RIZA r2.1.10 - DIAGNOSTIK EXPORT")
    pcall(function() add("waktu: " .. os.date("%Y-%m-%d %H:%M:%S")) end)
    local exName, exVer = "?", ""
    pcall(function()
        local idf = getFn("identifyexecutor") or getFn("getexecutorname")
        if idf then
            local n, v = idf()
            exName = tostring(n or "?")
            exVer = v and (" " .. tostring(v)) or ""
        end
    end)
    add("executor: " .. exName .. exVer)
    local rbx = "?"
    pcall(function() rbx = tostring(version()) end)
    add("roblox: " .. rbx)
    pcall(function()
        local uis = game:GetService("UserInputService")
        add("perangkat: touch=" .. tostring(uis.TouchEnabled) .. " keyboard=" .. tostring(uis.KeyboardEnabled))
    end)
    local names = {"writefile", "appendfile", "readfile", "isfile", "makefolder", "listfiles", "loadstring", "request", "gethiddenproperty", "getscriptbytecode", "decompile", "getnilinstances", "saveinstance", "getgenv", "gethui", "cloneref", "lz4compress"}
    local have = {}
    for _, n in ipairs(names) do
        have[#have + 1] = n .. "=" .. (getFn(n) and "ada" or "TIDAK ADA")
    end
    add("fungsi: " .. table.concat(have, ", "))
    add("engine: tertanam di script (tanpa unduhan kode dari luar)")
    add("")
    add("percobaan export:")
    for i, f in ipairs(failures) do
        add(i .. ". [" .. tostring(f.tag) .. "] " .. tostring(f.msg):sub(1, 1500))
    end
    local out = table.concat(lines, "\n")
    local logPath = (dir or "ZADataStorage") .. "/diagnostik.txt"
    local wf = getFn("writefile")
    if wf and pcall(wf, logPath, out) then return logPath end
    return nil
end
function PlaceKit.export(selected, hooks)
    hooks = hooks or {}
    local function isVirtual(e)
        return e.useMirror == true and type(e.mirrors) == "table" and #e.mirrors > 0
    end
    local processing = {}
    for _, e in ipairs(selected) do
        if e.instance and not isVirtual(e) then processing[#processing + 1] = e end
    end
    for _, e in ipairs(selected) do
        if isVirtual(e) then processing[#processing + 1] = e end
    end
    local count = #processing
    if count == 0 then return false, "tidak ada service dipilih", {} end
    if type(hooks.order) == "function" then pcall(hooks.order, processing) end
    local S = {
        fraction = 0, stage = "engine", title = "Memuat engine", detail = "",
        row = nil, rowState = nil, rowFraction = 0,
        items = 0, scripts = 0, unreadable = 0, recovered = 0, services = count, bytes = 0,
    }
    local lastPush = 0
    local function push(force)
        if type(hooks.update) ~= "function" then return end
        local now = os.clock()
        if force or now - lastPush >= 0.05 then
            lastPush = now
            pcall(hooks.update, S)
        end
    end
    push(true)
    local saver = findEngine()
    local loadErr = nil
    if type(saver) ~= "function" then
        local loaded, err = loadEngine()
        if loaded then
            saver = loaded
        else
            saver = nil
            loadErr = tostring(err or "engine tidak tersedia")
        end
    end
    local dir = "ZADataStorage/Copy Map"
    if not ensureOutputDir(dir) then dir = OUTPUT_DIR end
    local baseName = PlaceKit.resolveFileName(hooks.fileName)
    local path = nextFilePath(baseName, dir, ".rbxl")
    local instances, virtualSpecs, idxOf, weights, sumW = {}, {}, {}, {}, 0
    for i, entry in ipairs(processing) do
        local w = (tonumber(entry.items) or 0) + 25
        weights[i] = w
        sumW += w
        if isVirtual(entry) then
            local children = {}
            for _, k in ipairs(entry.kids) do
                if entry.excluded[k.inst] ~= true then children[#children + 1] = k.inst end
            end
            virtualSpecs[#virtualSpecs + 1] = {Name = entry.name, ClassName = entry.name, Children = children, index = i}
        else
            instances[#instances + 1] = entry.instance
            idxOf[entry.instance] = i
        end
    end
    local SERVICES_SHARE, ENCODE_SHARE = 0.55, 0.35
    local function baseFraction(i)
        local acc = 0
        for k = 1, i - 1 do acc += weights[k] end
        return acc / sumW
    end
    local function svcFraction(i, sub)
        return SERVICES_SHARE * (baseFraction(i) + (weights[i] / sumW) * sub)
    end
    local function indexFor(root)
        local i = idxOf[root]
        if i then return i end
        for _, spec in ipairs(virtualSpecs) do
            if spec.Node == root then
                idxOf[root] = spec.index
                return spec.index
            end
        end
        return nil
    end
    local unreadable, recovered = {}, {}
    SourceBridge.newSession()
    local ignore = PlaceKit.buildIgnore(processing)
    local currentIdx, baseCount = 0, 0
    local function onProgress(info)
        local ph = info.phase
        if ph == "collect" then
            local i = indexFor(info.root)
            if not i then return end
            local entry = processing[i]
            if info.state == "start" then
                currentIdx = i
                baseCount = info.count or 0
                S.stage = "services"
                S.row, S.rowState, S.rowFraction = i, "script", 0
                S.title = "Membaca script " .. entry.name
                S.detail = "Service " .. i .. " dari " .. count
                S.fraction = svcFraction(i, 0)
                push(true)
                local roots = {}
                if entry.instance then roots[#roots + 1] = entry.instance end
                if isVirtual(entry) then
                    for _, m in ipairs(entry.mirrors) do roots[#roots + 1] = m.inst end
                end
                for ti, root in ipairs(roots) do
                    local okP, stats = pcall(SourceBridge.prefetch, root, function(done, total, note)
                        local part = (total > 0) and (done / total) or 1
                        local sub = ((ti - 1) + part) / #roots
                        S.rowFraction = 0.25 * sub
                        S.fraction = svcFraction(i, 0.25 * sub)
                        if note then S.detail = note end
                        push(note ~= nil)
                    end, true)
                    if okP and type(stats) == "table" then
                        S.scripts += stats.total
                        S.unreadable += stats.unavailable
                        S.recovered = (S.recovered or 0) + (stats.decompiled or 0)
                    end
                end
                S.rowState, S.rowFraction = "item", 0.25
                S.title = "Mengumpulkan " .. entry.name
                S.fraction = svcFraction(i, 0.25)
                push(true)
            elseif info.state == "tick" then
                local got = (info.count or 0) - baseCount
                local est = math.max(1, tonumber(entry.items) or 1)
                local sub = math.min(0.98, got / est)
                S.items = info.count or 0
                S.rowFraction = 0.25 + 0.75 * sub
                S.detail = entry.name .. "  -  " .. math.floor(got) .. " item"
                S.fraction = svcFraction(i, 0.25 + 0.75 * sub)
                push(false)
            elseif info.state == "done" then
                local got = (info.count or 0) - baseCount
                S.items = info.count or 0
                S.row, S.rowState, S.rowFraction = i, "done", 1
                S.detail = entry.name .. "  -  " .. math.floor(got) .. " item"
                S.fraction = svcFraction(i, 1)
                if i == count then
                    S.title = "Menyiapkan file RBXL"
                end
                push(true)
                if type(hooks.rowDone) == "function" then pcall(hooks.rowDone, i, got) end
            end
        elseif ph == "encode" then
            local idx = info.index or 0
            local tot = math.max(1, info.total or 1)
            S.stage = "encode"
            S.row = nil
            S.title = "Menyusun file RBXL"
            S.detail = tostring(info.class) .. "  -  " .. math.floor(info.n or 0) .. " objek  (" .. idx .. "/" .. tot .. ")"
            S.fraction = SERVICES_SHARE + ENCODE_SHARE * (idx / tot)
            push(true)
        elseif ph == "write" then
            local written = info.written or 0
            local tot = math.max(1, info.total or 1)
            S.stage = "write"
            S.row = nil
            S.title = "Menulis file"
            S.detail = string.format("%.1f / %.1f MB", written / 1048576, tot / 1048576)
            S.bytes = tot
            S.fraction = SERVICES_SHARE + ENCODE_SHARE + (1 - SERVICES_SHARE - ENCODE_SHARE) * math.min(1, written / tot)
            push(true)
        end
    end
    local options = {
        mode = "invalid",
        ExtraInstances = instances,
        VirtualRoots = virtualSpecs,
        IsModel = false,
        Binary = true,
        XML = false,
        FilePath = path,
        IgnoreList = ignore,
        OnProgress = onProgress,
        YieldSlice = PlaceKit.YIELD_SLICE,
        AvoidFileOverwrite = false,
        IgnoreDefaultProperties = true,
        IgnoreNotArchivable = false,
        NilInstances = false,
        SavePlayers = false,
        SavePlayerCharacters = false,
        RemovePlayerCharacters = true,
        ShowStatus = false,
        ReadMe = false,
        Decompile = false,
        DecompileTimeout = 8,
        BytecodeTimeout = 4,
        DecompileJobless = false,
        scriptcache = true,
        SaveBytecode = false,
        AlternativeWritefile = true,
        IgnoreDefaultPlayerScripts = true,
        SafeMode = false,
    }
    local started = os.clock()
    local finalPath = nil
    local usedEngine = nil
    local userCancelled = false
    local failures = {}
    local function note(tag, msg)
        msg = tostring(msg or "penyebab tidak diketahui")
        failures[#failures + 1] = {tag = tag, msg = msg, short = msg:match("^[^\n]*") or msg}
    end
    local function cancelledText(text)
        return type(text) == "string" and text:find("CMR_CANCELLED", 1, true) ~= nil
    end
    local function fileExists(p)
        if type(isfile) ~= "function" then return true end
        local e = false
        pcall(function() e = (isfile(p) == true) end)
        return e
    end
    local function locateOutput(result)
        local cand = {}
        if type(result) == "string" and result ~= "" then cand[#cand + 1] = result end
        cand[#cand + 1] = path
        cand[#cand + 1] = path .. ".rbxl"
        for _, p in ipairs(cand) do
            if fileExists(p) then return p end
        end
        return nil
    end
    local function resetFlags()
        pcall(function() ENV[path] = nil end)
        pcall(function() ENV.CMR_BUSY = nil end)
        pcall(function() ENV.CMR_lastError = nil end)
    end
    local function fallbackOptions()
        local o = {}
        for k, v in pairs(options) do o[k] = v end
        o.VirtualRoots = nil
        o.OnProgress = nil
        o.YieldSlice = nil
        o.ShowStatus = true
        o.Decompile = false
        return o
    end
    local function fallbackStatus(title, detail, fraction)
        S.stage, S.row = "write", nil
        S.title, S.detail, S.fraction = title, detail, fraction
        push(true)
    end

    local function attemptEmbedded()
        if type(saver) ~= "function" then
            return false, nil, loadErr or "engine bawaan tidak termuat"
        end
        resetFlags()
        PlaceKit.setSourceMode(false, unreadable, recovered)
        local ok, result = pcall(saver, options)
        local lastErr = nil
        pcall(function() lastErr = ENV.CMR_lastError end)
        pcall(function() userCancelled = (ENV.CMR_cancel == true) end)
        PlaceKit.setSourceMode(true, nil)
        resetFlags()
        if not ok then return false, nil, tostring(result) end
        if lastErr then return false, nil, tostring(lastErr) end
        local found = locateOutput(result)
        if not found then
            return false, nil, "engine selesai tanpa error tetapi file tidak muncul"
        end
        return true, found, nil
    end

    local function attemptNative()
        if #instances == 0 then
            return false, nil, "engine cadangan tidak mendukung service virtual Studio Lite"
        end
        local native = getFn("saveinstance")
        if type(native) ~= "function" then
            return false, nil, "executor ini tidak punya saveinstance"
        end
        fallbackStatus("Engine cadangan (saveinstance executor)", "Menyalin map, tunggu sampai selesai...", 0.6)
        resetFlags()
        local ok, result = pcall(native, fallbackOptions())
        resetFlags()
        if not ok then return false, nil, tostring(result) end
        local found = locateOutput(result)
        if not found then
            return false, nil, "saveinstance executor selesai tetapi file tidak muncul"
        end
        return true, found, nil
    end

    local engines = {
        {tag = "engine bawaan", run = attemptEmbedded},
        {tag = "saveinstance executor", run = attemptNative},
    }
    local wasCancelled = false
    for i, eng in ipairs(engines) do
        local callOK, ok, found, err = pcall(eng.run)
        if not callOK then
            if cancelledText(ok) then
                wasCancelled = true
                break
            end
            note(eng.tag, ok)
        elseif ok then
            finalPath = found
            if i > 1 then usedEngine = eng.tag end
            break
        else
            if cancelledText(err) then
                wasCancelled = true
                break
            end
            note(eng.tag, err)
        end
        if userCancelled then
            wasCancelled = true
            break
        end
    end
    resetFlags()
    PlaceKit.setSourceMode(true, nil)

    if wasCancelled then
        return false, "dibatalkan", {cancelled = true, row = currentIdx}
    end
    if not finalPath then
        local logPath = nil
        local okLog, res = pcall(PlaceKit.writeDiagnostics, dir, failures)
        if okLog then logPath = res end
        local first = failures[1]
        local msg = first and ("[" .. tostring(first.tag) .. "] " .. first.short) or "export gagal tanpa penyebab yang terbaca"
        if #failures > 1 then
            msg = msg .. "  (+" .. (#failures - 1) .. " cadangan juga gagal)"
        end
        return false, msg, {row = currentIdx, log = logPath}
    end
    S.fraction, S.stage, S.row = 1, "done", nil
    S.title, S.detail = "Selesai", ""
    push(true)
    return true, finalPath, {
        name = tostring(finalPath):match("[^/\\]+$") or tostring(finalPath),
        services = count,
        items = S.items,
        scripts = S.scripts,
        unreadable = math.max(#unreadable, S.unreadable),
        recovered = S.recovered or 0,
        bytes = S.bytes,
        seconds = os.clock() - started,
        engine = usedEngine,
    }
end
local RBXLImporter = (function()
if type(buffer) ~= "table" or type(buffer.create) ~= "function" or type(bit32) ~= "table" then
    return {unsupported = "Client Roblox ini tidak mendukung library buffer/bit32 (update Roblox).",
        analyze = function() return {err = "buffer tidak tersedia"} end,
        import = function() return {ok = false, err = "buffer tidak tersedia"} end,
        scanFiles = function() return {} end, readFile = function() return nil end, setEnv = function() end}
end
local S = {}
do
local floor = math.floor
local band, rshift, lshift = bit32.band, bit32.rshift, bit32.lshift
local readu8, readu16, readu32 = buffer.readu8, buffer.readu16, buffer.readu32
local writeu8 = buffer.writeu8
local bcopy, bfill, bcreate = buffer.copy, buffer.fill, buffer.create
S.X = S.X or {}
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
    if dp ~= dLen and not (stopAt and dp >= cap) then error("LZ4: ukuran hasil tidak cocok (" .. dp .. " dari " .. dLen .. ")", 0) end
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
            local st = rankStart[w]
            local nb = maxBits + 1 - w
            for u = st, st + len - 1 do
                hsym[u + 1] = i
                hnb[u + 1] = nb
            end
            rankStart[w] = st + len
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
    local full = dLen
    if stopAt and stopAt + 131072 < dLen then dLen = stopAt + 131072 end
    local dst = bcreate(dLen > 0 and dLen or 1)
    local pos, dp = 0, 0
    while pos + 4 <= sLen and dp < dLen do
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
                    if dp + bsize > dLen then error("ZSTD: blok raw melewati batas", 0) end
                    bcopy(dst, dp, buf, pos, bsize)
                    dp = dp + bsize
                    pos = pos + bsize
                elseif btype == 1 then
                    if dp + bsize > dLen then error("ZSTD: blok RLE melewati batas", 0) end
                    if bsize > 0 then bfill(dst, dp, readu8(buf, pos), bsize) end
                    dp = dp + bsize
                    pos = pos + 1
                elseif btype == 2 then
                    dp = decodeBlock(buf, pos, pos + bsize, dst, dp, dLen, ctx)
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
    if dp ~= dLen and not (stopAt and dp >= stopAt) then error("ZSTD: ukuran hasil tidak cocok (" .. dp .. " dari " .. dLen .. ")", 0) end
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
local floor = math.floor
local band, rshift, rrotate = bit32.band, bit32.rshift, bit32.rrotate
local readu8, readu16, readi16, readu32, readi32 = buffer.readu8, buffer.readu16, buffer.readi16, buffer.readu32, buffer.readi32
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
G[0x10] = function(cb, p0, pEnd, n)
    local get = cframeColumn(cb, p0, n)
    return get
end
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
    for _, it in ipairs(Enum.FontWeight:GetEnumItems()) do if it.Value == weight then w = it break end end
    for _, it in ipairs(Enum.FontStyle:GetEnumItems()) do if it.Value == style then st = it break end end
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
    S.contentCode = uriCode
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
    if flen < 32 then error("File terlalu kecil untuk .rbxl", 0) end
    if readstring(fb, 0, 14) ~= SIG then error("Header .rbxl tidak valid", 0) end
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
        if dataOff + dataLen > flen then error("Chunk " .. name .. " terpotong (file rusak/tidak lengkap)", 0) end
        chunks[#chunks + 1] = {name = name, comp = comp, unc = unc, off = dataOff, len = dataLen}
        if comp ~= 0 and bin.compression == "TANPA" and dataLen >= 4 then
            bin.compression = (readu32(fb, dataOff) == 4247762216) and "ZSTD" or "LZ4"
        end
        pos = dataOff + dataLen
        if name == "END" then break end
    end
    if #chunks == 0 or chunks[#chunks].name ~= "END" then error("Chunk END tidak ditemukan (file terpotong)", 0) end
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
            local b, o, l = S.binChunk(bin, ch)
            local p = o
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
            local b, o, l = S.binChunk(bin, ch)
            local p = o + 4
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
            local b, o, l = S.binChunk(bin, ch)
            local p = o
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
                cols[#cols + 1] = {name = pr.name, tid = pr.tid, get = getter, cb = b, p0 = o + pr.head, pEnd = o + l, n = cls.count}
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
local readu8, readu32, readstring, writeu8 = buffer.readu8, buffer.readu32, buffer.readstring, buffer.writeu8
local band, rshift = bit32.band, bit32.rshift
local concat, pack, rep, char = table.concat, string.pack, string.rep, string.char
local ARR = {
    [0x02] = {1}, [0x09] = {1}, [0x0a] = {1}, [0x1a] = {1, 1, 1},
    [0x03] = {4}, [0x04] = {4}, [0x12] = {4}, [0x0b] = {4},
    [0x06] = {4, 4}, [0x07] = {4, 4, 4, 4}, [0x0d] = {4, 4}, [0x0e] = {4, 4, 4},
    [0x0c] = {4, 4, 4}, [0x18] = {4, 4, 4, 4}, [0x1b] = {8},
}
local SEQ = {[0x05] = 8, [0x08] = 24, [0x14] = 6, [0x17] = 8}
local function sliceArrays(cb, p0, n, widths, sel)
    local m = #sel
    local total = 0
    for _, w in ipairs(widths) do total = total + w * m end
    local ob = buffer.create(total > 0 and total or 1)
    local op, base = 0, p0
    for _, w in ipairs(widths) do
        for k = 0, w - 1 do
            local rowBase = base + k * n
            for j = 1, m do
                writeu8(ob, op, readu8(cb, rowBase + sel[j]))
                op = op + 1
            end
        end
        base = base + w * n
    end
    return buffer.tostring(ob)
end
local function recSlicer(cb, offs, lens)
    return function(sel)
        local parts = {}
        for j = 1, #sel do
            local i = sel[j] + 1
            parts[j] = readstring(cb, offs[i], lens[i])
        end
        return concat(parts)
    end
end
local function cframeParts(cb, p0, n)
    local offs, lens = {}, {}
    local p = p0
    for i = 1, n do
        local id = readu8(cb, p)
        offs[i] = p
        if id == 0 then lens[i] = 37; p = p + 37 else lens[i] = 1; p = p + 1 end
    end
    return offs, lens, p
end
function S.makeSlicer(c)
    local tid, cb, p0, n = c.tid, c.cb, c.p0, c.n
    if not cb then return nil end
    local widths = ARR[tid]
    if widths then
        return function(sel) return sliceArrays(cb, p0, n, widths, sel) end
    end
    local sw = SEQ[tid]
    if sw then
        return function(sel)
            local parts = {}
            for j = 1, #sel do parts[j] = readstring(cb, p0 + sw * sel[j], sw) end
            return concat(parts)
        end
    end
    if tid == 0x01 then
        local offs, lens = {}, {}
        local p = p0
        for i = 1, n do
            local len = readu32(cb, p)
            offs[i] = p; lens[i] = 4 + len
            p = p + 4 + len
        end
        return recSlicer(cb, offs, lens)
    elseif tid == 0x15 or tid == 0x16 then
        local rw = (tid == 0x15) and 12 or 20
        local offs, lens = {}, {}
        local p = p0
        for i = 1, n do
            local cnt = readu32(cb, p)
            offs[i] = p; lens[i] = 4 + cnt * rw
            p = p + 4 + cnt * rw
        end
        return recSlicer(cb, offs, lens)
    elseif tid == 0x19 then
        local offs, lens = {}, {}
        local p = p0
        for i = 1, n do
            local f = readu8(cb, p)
            local len = 1
            if band(f, 1) ~= 0 then len = len + 20; if band(f, 2) ~= 0 then len = len + 4 end end
            offs[i] = p; lens[i] = len
            p = p + len
        end
        return recSlicer(cb, offs, lens)
    elseif tid == 0x20 then
        local offs, lens = {}, {}
        local p = p0
        for i = 1, n do
            local start = p
            local l = readu32(cb, p); p = p + 4 + l
            p = p + 3
            local l2 = readu32(cb, p); p = p + 4 + l2
            offs[i] = start; lens[i] = p - start
        end
        return recSlicer(cb, offs, lens)
    elseif tid == 0x10 then
        local offs, lens, pos = cframeParts(cb, p0, n)
        return function(sel)
            local parts = {}
            for j = 1, #sel do
                local i = sel[j] + 1
                parts[j] = readstring(cb, offs[i], lens[i])
            end
            parts[#parts + 1] = sliceArrays(cb, pos, n, {4, 4, 4}, sel)
            return concat(parts)
        end
    elseif tid == 0x1e then
        if readu8(cb, p0) ~= 0x10 then return nil end
        local offs, lens, pos = cframeParts(cb, p0 + 1, n)
        local flagBase = pos + 12 * n + 1
        if readu8(cb, flagBase - 1) ~= 0x02 then return nil end
        return function(sel)
            local parts = {"\16"}
            for j = 1, #sel do
                local i = sel[j] + 1
                parts[#parts + 1] = readstring(cb, offs[i], lens[i])
            end
            parts[#parts + 1] = sliceArrays(cb, pos, n, {4, 4, 4}, sel)
            parts[#parts + 1] = "\2"
            for j = 1, #sel do parts[#parts + 1] = char(readu8(cb, flagBase + sel[j])) end
            return concat(parts)
        end
    elseif tid == 0x1c then
        return function(sel, remap)
            if not remap then return nil end
            local m = #sel
            local ob = buffer.create(m * 4 > 0 and m * 4 or 1)
            for j = 1, m do
                local i = sel[j]
                local v = ((readu8(cb, p0 + i) * 256 + readu8(cb, p0 + n + i)) * 256 + readu8(cb, p0 + 2 * n + i)) * 256 + readu8(cb, p0 + 3 * n + i)
                local nv = remap(v)
                writeu8(ob, j - 1, rshift(nv, 24))
                writeu8(ob, m + j - 1, band(rshift(nv, 16), 255))
                writeu8(ob, 2 * m + j - 1, band(rshift(nv, 8), 255))
                writeu8(ob, 3 * m + j - 1, band(nv, 255))
            end
            return buffer.tostring(ob)
        end
    end
    if tid == 0x22 then
        local okS, fn = pcall(function()
            local blen = buffer.len(cb)
            local q = p0 + 4 * n
            if q + 4 > blen then return nil end
            local uriCount = readu32(cb, q)
            q = q + 4
            local uOff, uLen = {}, {}
            for k = 1, uriCount do
                if q + 4 > blen then return nil end
                local l = readu32(cb, q)
                uOff[k] = q
                uLen[k] = 4 + l
                q = q + 4 + l
            end
            if q > blen then return nil end
            local uIdx = {}
            local c2 = 0
            local tArr, n1, n2 = {}, 0, 0
            for i = 0, n - 1 do
                local t = ((readu8(cb, p0 + i) * 256 + readu8(cb, p0 + n + i)) * 256 + readu8(cb, p0 + 2 * n + i)) * 256 + readu8(cb, p0 + 3 * n + i)
                tArr[i] = t
                if t == 1 then n1 = n1 + 1 elseif t == 2 then n2 = n2 + 1 end
            end
            local uriCode = 1
            if n1 ~= uriCount and n2 == uriCount and uriCount > 0 then uriCode = 2 end
            local uriByte = char(uriCode)
            for i = 0, n - 1 do
                local t = tArr[i]
                if t == uriCode and c2 < uriCount then
                    c2 = c2 + 1
                    uIdx[i] = c2
                else
                    uIdx[i] = 0
                end
            end
            return function(sel)
                local m = #sel
                local types, recs = {}, {}
                for j = 1, m do
                    local u = uIdx[sel[j]]
                    if u and u > 0 then
                        types[j] = uriByte
                        recs[#recs + 1] = readstring(cb, uOff[u], uLen[u])
                    else
                        types[j] = "\0"
                    end
                end
                return rep("\0", 3 * m) .. concat(types) .. pack("<I4", #recs) .. concat(recs) .. "\0\0\0\0" .. "\0\0\0\0"
            end
        end)
        if okS and fn then return fn end
        return nil
    end
    return nil
end
local function u32(x) return pack("<I4", x) end
local function lstr(s) return u32(#s) .. s end
local function chunk(name, data)
    return name .. rep("\0", 4 - #name) .. u32(0) .. u32(#data) .. u32(0) .. data
end
local function seqRefs(m)
    if m == 1 then return rep("\0", 4) end
    return rep("\0", 3 * m) .. "\0" .. rep("\2", m - 1)
end
local function nullRefs(m)
    return rep("\0", 3 * m) .. "\1" .. rep("\0", m - 1)
end
function S.buildMini(className, m, columns, sstr)
    local out = {}
    out[#out + 1] = "<roblox!\137\255\r\n\26\n" .. pack("<I2i4i4", 0, 1, m) .. rep("\0", 8)
    if sstr and #sstr > 0 then
        local parts = {u32(0), u32(#sstr)}
        for _, e in ipairs(sstr) do
            parts[#parts + 1] = e.hash or rep("\0", 16)
            parts[#parts + 1] = lstr(e.str)
        end
        out[#out + 1] = chunk("SSTR", concat(parts))
    end
    out[#out + 1] = chunk("INST", u32(0) .. lstr(className) .. "\0" .. u32(m) .. seqRefs(m))
    for _, c in ipairs(columns) do
        out[#out + 1] = chunk("PROP", u32(0) .. lstr(c.name) .. char(c.tid) .. c.bytes)
    end
    out[#out + 1] = chunk("PRNT", "\0" .. u32(m) .. seqRefs(m) .. nullRefs(m))
    out[#out + 1] = chunk("END", "</roblox>")
    return concat(out)
end
local tmpCounter = 0
function S.nativeLoad(ctx, str, ext)
    local opts = ctx.opts
    ext = ext or "rbxm"
    if not ctx.tier1Dead then
        local ok, res = pcall(function()
            local svc = game:GetService("SerializationService")
            return svc:DeserializeInstancesAsync(buffer.fromstring(str))
        end)
        if ok and type(res) == "table" and #res > 0 then
            ctx.nativeTier = ctx.nativeTier or "SerializationService"
            return res
        end
        if not ctx.nativeTier then ctx.tier1Dead = true end
    end
    local wf = S.fn("writefile")
    local gca = S.fn("getcustomasset") or S.fn("getsynasset")
    if not (wf and gca) then return nil, "writefile/getcustomasset tidak tersedia" end
    tmpCounter = tmpCounter + 1
    local dir = opts.TempDir or "ZADataStorage/RBXM"
    local path = dir .. "/_native_" .. tostring(os.time()) .. "_" .. tostring(tmpCounter) .. "." .. ext
    local okw = pcall(wf, path, str)
    if not okw then return nil, "writefile gagal" end
    local result
    local oku, url = pcall(gca, path)
    if oku and url then
        local okg, objs = pcall(function() return game:GetObjects(url) end)
        if okg and type(objs) == "table" and #objs > 0 then result = objs end
    end
    if not result then
        local okg2, objs2 = pcall(function() return game:GetObjects("rbxasset://" .. path) end)
        if okg2 and type(objs2) == "table" and #objs2 > 0 then result = objs2 end
    end
    local df = S.fn("delfile")
    if df then pcall(df, path) end
    if result then
        ctx.nativeTier = ctx.nativeTier or "GetObjects"
        return result
    end
    return nil, "engine menolak mini-rbxm"
end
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
S.xmlUnescape = unescape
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
S.xmlDecoders = XD
local function attr(tagText, name)
    return match(tagText, "%f[%w]" .. name .. '%s*=%s*"([^"]*)"')
end
local function readText(data, p, tag)
    local text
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
    local function resolve(entry, np, raw, rawBad)
        local parentIdx = 0
        if depth > 1 then parentIdx = stack[depth - 1].idx or 0 end
        entry.idx = handlers.item(entry.class, entry.ref, parentIdx, pn, pk, pv, np, pos, raw, rawBad)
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
            local _, tagEnd, tag = find(data, "^([%w_:%.%-]+)", lt + 1)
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
                    local rawp, rawBad = nil, false
                    if top and handlers.wantRaw and handlers.wantRaw(top.class) then rawp = {} end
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
                                if rawp then
                                    if ptag == "SharedString" then rawBad = true
                                    elseif ptag ~= "Ref" and pname ~= "Name" and pname ~= "Source" then rawp[#rawp + 1] = sub(data, plt, pgt) end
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
                                if rawp then
                                    if ptag == "SharedString" then rawBad = true
                                    elseif ptag ~= "Ref" and pname ~= "Name" and pname ~= "Source" then rawp[#rawp + 1] = sub(data, plt, after - 1) end
                                end
                                p = after
                            end
                        end
                        pos = p
                    else
                        pos = gt + 1
                    end
                    if top and top.idx == nil then resolve(top, np, rawp and concat(rawp) or nil, rawBad) end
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
local pcall, typeof, ipairs, pairs, type = pcall, typeof, ipairs, pairs, type
local sub, find, gmatch = string.sub, string.find, string.gmatch
local readu8, readu32, readi32, readf32, readf64, readstring = buffer.readu8, buffer.readu32, buffer.readi32, buffer.readf32, buffer.readf64, buffer.readstring
local function setter(i, n, v) i[n] = v end
local function hset() return S.X.sethiddenproperty or sethiddenproperty end
local function hget() return S.X.gethiddenproperty or gethiddenproperty end
S.hset, S.hget = hset, hget
local function getter(i, n) return i[n] end
local SKIP = {
    UniqueId = true, HistoryId = true, SourceAssetId = true, ScriptGuid = true,
    Capabilities = true, DefinesCapabilities = true, SecurityCapabilities = true,
    formFactorRaw = true, FormFactor = true, NeedsPivotMigration = true,
    ModelMeshCFrame = true, ModelMeshData = true, ModelMeshSize = true, ModelInPrimary = true,
    CollisionGroupId = true, PhysicalConfigData = true, LinkedSource = true,
    Attributes = true, AttributesReplicate = true, DefinesCapabilities2 = true,
}
S.SKIP = SKIP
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
S.decodeAttributes = decodeAttributes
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
        scriptQ = {}, slTemplates = {}, assets = {}, sl = nil, fallbackServices = {},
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
local function currentValue(ctx, inst, name)
    local ok, cur = pcall(getter, inst, name)
    if ok then return true, cur end
    local gh = hget()
    if gh then
        local ok2, v = pcall(gh, inst, name)
        if ok2 then return true, v end
    end
    return false
end
local function enumItem(ctx, inst, className, name, num)
    local key = className .. "." .. name
    local info = ctx.enumCache[key]
    if info == nil then
        info = false
        local ok, cur = currentValue(ctx, inst, name)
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
        local ok, cur = currentValue(ctx, inst, name)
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
local function srcFn(name)
    local f = S.X[name]
    if type(f) == "function" then return f end
    if S.fn then return S.fn(name) end
    return nil
end
local function srcReadBack(inst, src)
    local okr, got = pcall(function() return inst.Source end)
    if not okr then
        local gh = hget()
        if gh then okr, got = pcall(gh, inst, "Source") end
    end
    if okr and type(got) == "string" then return got == src end
    return nil
end
local function srcAssignOnce(inst, src)
    if pcall(setter, inst, "Source", src) then return "langsung" end
    local shs = hset()
    if shs and pcall(shs, inst, "Source", src) then return "sethiddenproperty" end
    local ssc = srcFn("setscriptable")
    if ssc then
        local okS, was = pcall(ssc, inst, "Source", true)
        if okS then
            local okA = pcall(setter, inst, "Source", src)
            if was == false then pcall(ssc, inst, "Source", false) end
            if okA then return "setscriptable" end
        end
    end
    return nil
end
local function forceSource(inst, src, memo)
    local firstHow
    local how = srcAssignOnce(inst, src)
    if how then
        local v = srcReadBack(inst, src)
        if v ~= false then return how, v end
        firstHow = how
    end
    if memo and memo.fails >= 8 then
        if firstHow then return firstHow, false end
        return nil, nil
    end
    local gi = srcFn("getthreadidentity") or srcFn("get_thread_identity") or srcFn("getidentity")
    local si = srcFn("setthreadidentity") or srcFn("set_thread_identity") or srcFn("setidentity")
    if si then
        local okG, old = false, nil
        if gi then okG, old = pcall(gi) end
        local ids, seen = {}, {}
        if memo and memo.id then ids[1] = memo.id; seen[memo.id] = true end
        for _, id in ipairs({8, 7, 6, 5, 4}) do
            if not seen[id] then ids[#ids + 1] = id; seen[id] = true end
        end
        local picked, pickedV, pickedId
        for _, id in ipairs(ids) do
            if pcall(si, id) then
                local h = srcAssignOnce(inst, src)
                if h then
                    local v = srcReadBack(inst, src)
                    if v ~= false then
                        picked, pickedV, pickedId = h .. "+identity" .. id, v, id
                        break
                    end
                    firstHow = firstHow or (h .. "+identity" .. id)
                end
            end
        end
        if okG and type(old) == "number" then pcall(si, old) end
        if picked then
            if memo then memo.id = pickedId end
            return picked, pickedV
        end
    end
    if firstHow then return firstHow, false end
    return nil, nil
end
S.forceSource = forceSource
local function writeSource(ctx, inst, src)
    S.store()[inst] = src
    ctx.stats.srcBytes = (ctx.stats.srcBytes or 0) + #src
    local okk, key = pcall(function() return inst.ClassName .. "\0" .. inst.Name end)
    if okk then
        ctx.srcKeys = ctx.srcKeys or {}
        local cnt = (ctx.srcKeys[key] or 0) + 1
        ctx.srcKeys[key] = cnt
        if cnt == 2 then ctx.stats.dupKeys = (ctx.stats.dupKeys or 0) + 1 end
    end
    ctx.srcMemo = ctx.srcMemo or {fails = 0}
    local how, verified = forceSource(inst, src, ctx.srcMemo)
    if how == nil or verified == false then
        ctx.srcMemo.fails = ctx.srcMemo.fails + 1
    else
        ctx.srcMemo.fails = 0
    end
    local direct = how ~= nil
    ctx.stats.scripts = ctx.stats.scripts + 1
    if direct then
        ctx.stats.scriptsDirect = (ctx.stats.scriptsDirect or 0) + 1
        ctx.srcHow = ctx.srcHow or {}
        ctx.srcHow[how] = (ctx.srcHow[how] or 0) + 1
        if verified == true then
            ctx.stats.srcVerified = (ctx.stats.srcVerified or 0) + 1
        elseif verified == false then
            ctx.stats.srcMismatch = (ctx.stats.srcMismatch or 0) + 1
        end
    end
    ctx.scriptQ[#ctx.scriptQ + 1] = inst
    if not direct and not ctx.sl then
        S.noteFail(ctx, inst.ClassName, "Source", "Script.Source tidak bisa ditulis di executor ini (source tetap tersimpan di ScriptStore)")
    end
end
local function setMeshId(ctx, inst, value)
    if value == nil or value == "" then return inst end
    if ctx.meshDirect ~= false then
        if pcall(setter, inst, "MeshId", value) then ctx.meshDirect = true; ctx.stats.meshes = ctx.stats.meshes + 1; return inst end
        if ctx.meshDirect == nil then ctx.meshDirect = false end
    end
    local sh0 = hset()
    if ctx.meshHidden ~= false and sh0 then
        if pcall(sh0, inst, "MeshId", value) then ctx.meshHidden = true; ctx.stats.meshes = ctx.stats.meshes + 1; return inst end
        ctx.meshHidden = false
    end
    local tpl = ctx.meshTemplates[value]
    if tpl == nil then
        tpl = false
        local okS, svc = pcall(game.GetService, game, "AssetService")
        if okS and svc then
            local ok, mp = pcall(svc.CreateMeshPartAsync, svc, value)
            if not ok and Content and Content.fromUri then
                local okc, ct = pcall(Content.fromUri, value)
                if okc then ok, mp = pcall(svc.CreateMeshPartAsync, svc, ct) end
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
    S.noteFail(ctx, "MeshPart", "MeshId", "tidak bisa diatur (executor tanpa akses tulis & AssetService gagal)")
    return inst
end
S.setMeshId = setMeshId
local function setProp(ctx, inst, className, name, value)
    local ok, err = pcall(setter, inst, name, value)
    if ok then
        ctx.stats.propsSet = ctx.stats.propsSet + 1
        return true
    end
    local tv = typeof(value)
    if tv == "string" and Content and Content.fromUri then
        local okc, ct = pcall(Content.fromUri, value)
        if okc and pcall(setter, inst, name, ct) then ctx.stats.propsSet = ctx.stats.propsSet + 1; return true end
    elseif tv == "Content" then
        local okc, uri = pcall(function() return value.Uri end)
        if okc and type(uri) == "string" and pcall(setter, inst, name, uri) then ctx.stats.propsSet = ctx.stats.propsSet + 1; return true end
    end
    local sh = hset()
    local herr
    if sh then
        local okh, e2 = pcall(sh, inst, name, value)
        if okh then
            ctx.stats.propsSet = ctx.stats.propsSet + 1
            return true
        end
        herr = e2
    end
    S.noteFail(ctx, className, name, tostring(err) .. (sh and (" | sethiddenproperty: " .. tostring(herr)) or " | executor ini tidak punya sethiddenproperty"))
    return false
end
local plansTmp = {}
function S.applyProps(ctx, inst, ci, names, kinds, vals, n, isXml, skipName)
    local className = ci.class
    local opts = ctx.opts
    local skipScripts = (opts.Scripts == false)
    if ci.script then ctx.stats.scriptNodes = (ctx.stats.scriptNodes or 0) + 1 end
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
                            pcall(function() game:GetService("PhysicsService"):RegisterCollisionGroup(value) end)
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
                        if ctx.sl then S.collectAsset(ctx, "MeshPart", "MeshId", uri) end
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
                                S.noteFail(ctx, className, name, "enum tidak dikenal (nilai " .. tostring(value) .. ")")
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
                            local rawV = value
                            if setProp(ctx, inst, className, name, value) and ctx.sl then
                                S.collectAsset(ctx, className, name, rawV)
                            end
                            if ctx.repair and S.repairAsset then
                                inst = S.repairAsset(ctx, inst, className, name, rawV, kind)
                            end
                        end
                    end
                end
            end
        end
    end
    return inst
end
S.setProp = setProp
end
do
local pcall, type, ipairs, pairs, tostring, typeof = pcall, type, ipairs, pairs, tostring, typeof
local sub = string.sub
local SL_ASSET = {Script = "InsertScriptScript", LocalScript = "InsertLocalScriptLocalScript", ModuleScript = "InsertModuleScriptModuleScript"}
local HOOK_VERSION = "9.7"
function S.truncSet()
    S._trunc = S._trunc or setmetatable({}, {__mode = "k"})
    return S._trunc
end
local function checkFull(ctx, scr, obj, text)
    local okr, got = pcall(function() return obj.Text end)
    if not okr or type(got) ~= "string" then return end
    if #got >= #text then return end
    local _, cr = string.gsub(text, "\r", "")
    if #got + cr >= #text then return end
    ctx.stats.slShort = (ctx.stats.slShort or 0) + 1
    S.truncSet()[scr] = true
    ctx.shortList = ctx.shortList or {}
    if #ctx.shortList < 20 then
        local okn, nm = pcall(function() return scr:GetFullName() end)
        ctx.shortList[#ctx.shortList + 1] = (okn and nm or "?") .. " (" .. #got .. "/" .. #text .. ")"
    end
end
function S.fn(name)
    local f = S.X[name]
    if type(f) == "function" then return f end
    local okg, g = pcall(function() return getgenv and getgenv() end)
    if okg and type(g) == "table" then
        local v = g[name]
        if type(v) == "function" then return v end
    end
    local okG, v2 = pcall(function() return _G[name] end)
    if okG and type(v2) == "function" then return v2 end
    return nil
end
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
        local lp = game:GetService("Players").LocalPlayer
        local pg = lp:WaitForChild("PlayerGui", 5)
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
    local uiText = text
    local existing = scr:FindFirstChild("SL_CodeTextBox")
    if existing then
        setTextSafe(existing, uiText)
        checkFull(ctx, scr, existing, text)
        if scr.ClassName == "ModuleScript" then
            local ro = scr:FindFirstChild("SL_1ReadOnly")
            if ro then setTextSafe(ro, uiText) end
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
            setTextSafe(tb, uiText)
            checkFull(ctx, scr, tb, text)
            if scr.ClassName == "ModuleScript" then
                local ro = scr:FindFirstChild("SL_1ReadOnly")
                if ro then setTextSafe(ro, uiText) end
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
            tb.Text = uiText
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
    local env = ctx.sl
    for i = 1, n do
        local scr = q[i]
        local text = reg[scr]
        if scr and text then
            if env then
                local r = injectOne(ctx, env, scr, text)
                if r == "ok" then ctx.stats.slInjected = (ctx.stats.slInjected or 0) + 1
                elseif r == "plain" then ctx.stats.slPlain = (ctx.stats.slPlain or 0) + 1
                else ctx.stats.slFailed = (ctx.stats.slFailed or 0) + 1 end
            end
        end
        if i % 5 == 0 then
            if progressFn then progressFn(i, n) end
            S.pace()
        end
    end
    ctx.scriptQ = {}
end
local function ownerOf(reg, caller)
    local cur = caller
    for _ = 1, 8 do
        if typeof(cur) ~= "Instance" then return nil end
        local src = reg[cur]
        if type(src) == "string" then return cur, src end
        local okp, par = pcall(function() return cur.Parent end)
        if not okp then return nil end
        cur = par
    end
    return nil
end
local function candidates(reg, target)
    local list = {}
    for obj, src in pairs(reg) do
        if typeof(obj) == "Instance" then
            local okk, key = pcall(function() return obj.ClassName .. obj.Name end)
            if okk and key == target and type(src) == "string" then list[#list + 1] = obj end
        end
    end
    if #list > 1 then
        table.sort(list, function(a, b)
            local oka, na = pcall(a.GetFullName, a)
            local okb, nb = pcall(b.GetFullName, b)
            return (oka and na or "") < (okb and nb or "")
        end)
    end
    return list
end
function S.lookupSource(target, caller)
    local reg = S.store()
    local obj, src = ownerOf(reg, caller)
    if obj then return src end
    for _, o in ipairs(candidates(reg, target)) do
        local s2 = reg[o]
        if type(s2) == "string" and s2 ~= "" then return s2 end
    end
    return nil
end
function S.saveSource(target, newSource, caller)
    local reg = S.store()
    local obj, cur = ownerOf(reg, caller)
    if not obj then
        obj = candidates(reg, target)[1]
        cur = obj and reg[obj]
    end
    if not obj then return false end
    if S.truncSet()[obj] and type(cur) == "string" and #newSource < #cur and string.sub(cur, 1, #newSource) == newSource then
        return true
    end
    reg[obj] = newSource
    return true
end
local moduleCache = setmetatable({}, {__mode = "k"})
function S.requireModule(module)
    local src = S.store()[module]
    if type(src) ~= "string" or src == "" then return false end
    local st = moduleCache[module]
    if st then
        if st.loading then error("Requested module was required recursively", 2) end
        return true, st.value
    end
    local ls = loadstring
    if not ls then return false end
    local f = ls(src, "@" .. tostring(module.Name))
    if not f then return false end
    pcall(function()
        local base = (getfenv and getfenv(f)) or _G
        setfenv(f, setmetatable({script = module}, {__index = base}))
    end)
    st = {loading = true}
    moduleCache[module] = st
    local okR, res = pcall(f)
    if not okR then
        moduleCache[module] = nil
        error(tostring(res), 0)
    end
    st.loading = false
    st.value = res
    return true, res
end
function S.installHooks()
    local status = {namecall = false, require = false, skipped = false}
    local genv
    local okg, g = pcall(function() return getgenv and getgenv() end)
    if okg and type(g) == "table" then genv = g end
    if genv and (genv.__RIZA_IMPORTER_HOOKED or genv.__RBXM_GEN_SL_HOOKED == HOOK_VERSION) then
        status.skipped = true
        return status
    end
    if genv then genv.__RBXM_GEN_SL_HOOKED = HOOK_VERSION end
    local hookmeta, getnm, checkc, newcc = S.fn("hookmetamethod"), S.fn("getnamecallmethod"), S.fn("checkcaller"), S.fn("newcclosure")
    local getcs = S.fn("getcallingscript")
    if hookmeta and getnm then
        local old
        local function handler(self, ...)
            local method = getnm()
            if method == "InvokeServer" and (not checkc or not checkc()) then
                local okn, nm = pcall(function() return self.Name end)
                if okn then
                    if nm == "GetScriptSourceServerFunction" or nm == "SaveScriptSourceServerFunction" then
                        local args = {...}
                        local caller
                        if getcs then
                            local okc2, cs = pcall(getcs)
                            if okc2 then caller = cs end
                        end
                        if nm == "GetScriptSourceServerFunction" then
                            local src = S.lookupSource(tostring(args[1]), caller)
                            if src then return src end
                        else
                            S.saveSource(tostring(args[1]), tostring(args[2]), caller)
                        end
                    end
                end
            end
            return old(self, ...)
        end
        local wrapped = handler
        if newcc then
            local okw, w = pcall(newcc, handler)
            if okw and w then wrapped = w end
        end
        local okh, res = pcall(hookmeta, game, "__namecall", wrapped)
        if okh then
            old = res
            status.namecall = true
        end
    end
    local hookfn = S.fn("hookfunction")
    if hookfn then
        local getrenv = S.fn("getrenv")
        local okr = pcall(function()
            local target = (getrenv and getrenv() or {}).require or require
            local oldRequire
            oldRequire = hookfn(target, function(module, ...)
                if typeof(module) == "Instance" and module:IsA("ModuleScript") then
                    local handled, result = S.requireModule(module)
                    if handled then return result end
                end
                return oldRequire(module, ...)
            end)
        end)
        status.require = okr
    end
    return status
end
local ASSET_RULES = {
    MeshPart = {MeshId = true, TextureID = true, MeshContent = true, TextureContent = true},
    Decal = {Texture = true, TextureContent = true}, Texture = {Texture = true, TextureContent = true},
    SpecialMesh = {MeshId = true, TextureId = true},
    Shirt = {ShirtTemplate = true, ShirtTemplateContent = true},
    Pants = {PantsTemplate = true, PantsTemplateContent = true},
    ShirtGraphic = {Graphic = true, TextureContent = true},
    CharacterMesh = {OverlayTextureId = true, OverlayTextureContent = true},
    UnionOperation = {AssetId = true, Content = true}, PartOperation = {AssetId = true, Content = true},
    NegateOperation = {AssetId = true, Content = true}, IntersectOperation = {AssetId = true, Content = true},
}
function S.assetRule(className) return ASSET_RULES[className] end
function S.collectAsset(ctx, className, propName, value)
    if not ctx.sl then return end
    if typeof(value) == "Content" then
        local okU, u = pcall(function() return value.Uri end)
        value = okU and u or nil
    end
    if type(value) ~= "string" then return end
    local rule = ASSET_RULES[className]
    if rule and rule[propName] then
        local id = string.match(value, "%d+")
        if id and #id >= 3 then ctx.assets[id] = true end
    end
end
function S.phaseAssets(ctx, progressFn)
    local env = ctx.sl
    if not env or not env.serverFuncs then return end
    local ids = {}
    for id in pairs(ctx.assets) do ids[#ids + 1] = id end
    table.sort(ids)
    local n = #ids
    if n == 0 then return end
    local BATCH = 6
    local i = 1
    while i <= n do
        local pending = 0
        local last = math.min(i + BATCH - 1, n)
        for k = i, last do
            pending = pending + 1
            task.spawn(function()
                pcall(function() env.serverFuncs:InvokeServer("LoadMeshToRuntimeMeshes", tonumber(ids[k])) end)
                pending = pending - 1
                ctx.stats.assetsLoaded = (ctx.stats.assetsLoaded or 0) + 1
            end)
        end
        local t0 = os.clock()
        while pending > 0 and os.clock() - t0 < 6 do
            S.pace(true)
        end
        i = last + 1
        if progressFn then progressFn(math.min(i - 1, n), n) end
    end
    ctx.assets = {}
end
end
do
local pcall, type, ipairs, pairs, tostring = pcall, type, ipairs, pairs, tostring
local clock = os.clock
local sub, format = string.sub, string.format
local concat, sort = table.concat, table.sort
local CANCEL = {}
S.CANCEL = CANCEL
local SCRIPT_CLASSES = {Script = true, LocalScript = true, ModuleScript = true}
local PART_CLASSES = {Part = true, MeshPart = true, UnionOperation = true, WedgePart = true, CornerWedgePart = true,
    TrussPart = true, SpawnLocation = true, Seat = true, VehicleSeat = true, NegateOperation = true, Terrain = false}
local IGNORE_SERVICES = {Players = true, NetworkClient = true, NetworkServer = true, CoreGui = true, CorePackages = true,
    RobloxPluginGuiService = true, Visit = true, DataModel = true, LogService = true, Stats = true}
local PROTECTED_CLASSES = {Terrain = true, Camera = true}
S.IGNORE_SERVICES = IGNORE_SERVICES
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
    local function try(tbl)
        if type(tbl) ~= "table" then return nil end
        local okv, v = pcall(function() return tbl[key] end)
        if okv and typeof(v) == "Instance" then
            local oka, alive = pcall(function() return v:IsDescendantOf(game) end)
            if oka and alive then return v end
        end
        return nil
    end
    local okR, renv = pcall(function() return getrenv() end)
    if okR and type(renv) == "table" then
        local c = try(renv._G)
        if c then return c end
    end
    local c2 = try(_G)
    if c2 then return c2 end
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
        if okA and a == false and pcall(setterP, inst, "Anchored", true) then
            ctx.unanchored[#ctx.unanchored + 1] = inst
        end
    end
end
local function realize(ctx, g, idx, className, names, kinds, vals, n, isXml)
    local opts = ctx.opts
    local parentIdx = g.parent[idx]
    local mapped = g.inst[idx] ~= nil and g.live[idx] == true
    local inst, mode
    if mapped then
        inst, mode = g.inst[idx], "mapped"
        local okc, cn = pcall(function() return inst.ClassName end)
        if okc and cn ~= className then
            ctx.mappedAlt = ctx.mappedAlt or {}
            ctx.mappedAlt[className] = cn
            return
        end
    else
        local parentLive = (parentIdx ~= 0 and g.live[parentIdx]) and g.inst[parentIdx] or nil
        inst, mode = makeNode(ctx, className, parentLive)
        if not inst then
            ctx.stats.failedCreate = (ctx.stats.failedCreate or 0) + 1
            g.inst[idx] = nil
            return
        end
        if mode == "merged" then
            g.live[idx] = true
            ctx.stats.merged = ctx.stats.merged + 1
            if opts.Mode == "replace" and className == "Terrain" then pcall(function() inst:Clear() end) end
        elseif mode == "placeholder" then
            ctx.stats.placeholders = ctx.stats.placeholders + 1
        else
            ctx.stats.created = ctx.stats.created + 1
        end
        g.inst[idx] = inst
    end
    local ci = S.classInfo(ctx, className, inst)
    local newInst = S.applyProps(ctx, inst, ci, names, kinds, vals, n, isXml, mode == "mapped" or mode == "merged")
    if newInst ~= inst then
        inst = newInst
        g.inst[idx] = inst
    end
    if mode == "new" then postParts(ctx, inst, ci) end
    ctx.classCounts[className] = (ctx.classCounts[className] or 0) + 1
end
local UNIT_MAX = 250
local function computeSizes(g, roots)
    local size, order, n = {}, {}, 0
    local stack, sp = {}, 0
    for _, r in ipairs(roots) do sp = sp + 1; stack[sp] = r end
    while sp > 0 do
        local x = stack[sp]; stack[sp] = nil; sp = sp - 1
        n = n + 1
        order[n] = x
        local kids = g.kids[x]
        if kids then
            for _, c in ipairs(kids) do
                if g.inst[c] and g.included[c] then sp = sp + 1; stack[sp] = c end
            end
        end
        if n % 20000 == 0 then S.pace() end
    end
    for i = n, 1, -1 do
        local x = order[i]
        local total = 1
        local kids = g.kids[x]
        if kids then
            for _, c in ipairs(kids) do
                local sc = size[c]
                if sc then total = total + sc end
            end
        end
        size[x] = total
        if i % 20000 == 0 then S.pace() end
    end
    return size, n
end
local function isProtected(ch)
    local okc, cls = pcall(function() return ch.ClassName end)
    if okc and PROTECTED_CLASSES[cls] then return true end
    local okn, nm = pcall(function() return ch.Name end)
    if okn and type(nm) == "string" and sub(nm, 1, 3) == "SL_" then return true end
    local okp, isPlayerLike = pcall(function() return ch:FindFirstChildOfClass("Humanoid") ~= nil end)
    if okp and isPlayerLike then return true end
    return false
end
local function replaceExisting(par, node)
    local okn, nm = pcall(function() return node.Name end)
    local okc, cls = pcall(function() return node.ClassName end)
    if not (okn and okc) then return end
    local okk, kids = pcall(par.GetChildren, par)
    if not okk then return end
    for _, ch in ipairs(kids) do
        if ch ~= node then
            local a, b = pcall(function() return ch.Name == nm and ch.ClassName == cls end)
            if a and b and not isProtected(ch) then pcall(ch.Destroy, ch) end
        end
    end
end
local function phaseAttach(ctx, g)
    local opts = ctx.opts
    local tasks, tpar, ttop = {}, {}, {}
    local tp = 0
    local function push(idx, par, top)
        tp = tp + 1
        tasks[tp], tpar[tp], ttop[tp] = idx, par, top
    end
    local startList = {}
    local rootsForSize = {}
    local looseTarget = opts.Target
    if not looseTarget then
        local okw, w = pcall(game.GetService, game, "Workspace")
        looseTarget = okw and w or workspace
    end
    for _, r in ipairs(g.roots) do
        if g.included[r] and g.inst[r] then
            if g.live[r] then
                startList[#startList + 1] = {r, true}
                rootsForSize[#rootsForSize + 1] = r
            else
                startList[#startList + 1] = {r, false}
                rootsForSize[#rootsForSize + 1] = r
            end
        end
    end
    local size, totalNodes = computeSizes(g, rootsForSize)
    local liveCount = 0
    for _, e in ipairs(startList) do if g.live[e[1]] then liveCount = liveCount + 1 end end
    local total = totalNodes - liveCount
    if total < 1 then total = 1 end
    local done = 0
    local function pushChildren(idx, node, top)
        local kids = g.kids[idx]
        if not kids then return end
        for i = #kids, 1, -1 do
            local c = kids[i]
            if g.included[c] and g.inst[c] then push(c, node, top) end
        end
    end
    for i = #startList, 1, -1 do
        local r, isLive = startList[i][1], startList[i][2]
        if isLive then
            pushChildren(r, g.inst[r], true)
        else
            push(r, looseTarget, true)
        end
    end
    local function assemble(idx)
        local stack, sp = {idx}, 1
        while sp > 0 do
            local x = stack[sp]; stack[sp] = nil; sp = sp - 1
            local px = g.inst[x]
            local kids = g.kids[x]
            if kids then
                for _, c in ipairs(kids) do
                    local ci = g.inst[c]
                    if ci and g.included[c] and not g.live[c] then
                        if not pcall(setterP, ci, "Parent", px) then ctx.stats.parentFail = (ctx.stats.parentFail or 0) + 1 end
                        sp = sp + 1; stack[sp] = c
                    end
                end
            end
        end
    end
    local counter = 0
    while tp > 0 do
        local idx, par, top = tasks[tp], tpar[tp], ttop[tp]
        tasks[tp], tpar[tp], ttop[tp] = nil, nil, nil
        tp = tp - 1
        local node = g.inst[idx]
        if node then
            if g.live[idx] then
                pushChildren(idx, node, false)
            else
                local sz = size[idx] or 1
                if sz <= UNIT_MAX then assemble(idx) end
                if opts.Mode == "replace" and top then replaceExisting(par, node) end
                if not pcall(setterP, node, "Parent", par) then
                    ctx.stats.parentFail = (ctx.stats.parentFail or 0) + 1
                end
                if sz <= UNIT_MAX then
                    done = done + sz
                else
                    done = done + 1
                    pushChildren(idx, node, false)
                end
                local nm = ""
                if top then
                    local okn, v = pcall(function() return node.Name end)
                    if okn then nm = tostring(v) end
                end
                progress("PASANG", 60 + 30 * (done / total), nm)
            end
        end
        counter = counter + 1
        if counter % 4 == 0 then S.pace() end
    end
    ctx.stats.attached = done
end
local function phaseRefs(ctx, g, resolve)
    local n = ctx.nref
    for k = 1, n do
        local inst, name, key = ctx.refI[k], ctx.refN[k], ctx.refK[k]
        local target = resolve(key)
        if target then
            local ok, err = pcall(setterP, inst, name, target)
            if not ok then
                local okc, cn = pcall(function() return inst.ClassName end)
                local cls = okc and cn or "?"
                local done = false
                local shr = S.hset()
                if shr then done = pcall(shr, inst, name, target) end
                if not done then S.noteFail(ctx, cls, name, err) end
            else
                ctx.stats.refsSet = (ctx.stats.refsSet or 0) + 1
            end
        else
            ctx.stats.refsMissing = (ctx.stats.refsMissing or 0) + 1
        end
        if k % 500 == 0 then
            progress("REF", 90 + 3 * (k / n), "")
            S.pace()
        end
    end
    ctx.refI, ctx.refN, ctx.refK = {}, {}, {}
    ctx.nref = 0
end
local function phaseSharedStrings(ctx, ssMap)
    for k = 1, ctx.nss do
        local inst, name, key = ctx.ssI[k], ctx.ssN[k], ctx.ssK[k]
        local bytes = ssMap and ssMap[key]
        if bytes then
            local okc, cn = pcall(function() return inst.ClassName end)
            S.setProp(ctx, inst, okc and cn or "?", name, bytes)
        end
        if k % 200 == 0 then S.pace() end
    end
    ctx.ssI, ctx.ssN, ctx.ssK, ctx.nss = {}, {}, {}, 0
end
local function restoreAnchors(ctx)
    local list = ctx.unanchored
    local n = #list
    local i = ctx.anchorPos or 0
    while i < n do
        i = i + 1
        ctx.anchorPos = i
        pcall(setterP, list[i], "Anchored", false)
        if i % 1000 == 0 and sess and not sess.finishing then
            progress("PULIH", 98 + 2 * (i / n), "")
            S.pace()
        end
    end
end
local NATIVE_SKIP_CLASS = {Terrain = true, StarterPlayerScripts = true, StarterCharacterScripts = true}
local NATIVE_SKIP_PROP = {UniqueId = true, HistoryId = true, ScriptGuid = true, SourceAssetId = true, CollisionGroupId = true,
    Capabilities = true, DefinesCapabilities = true, SecurityCapabilities = true}

local ASSET_NAMES = {}
for _, nm in ipairs({"MeshId", "MeshContent", "TextureID", "TextureId", "TextureContent", "Texture", "ColorMap", "NormalMap",
    "MetalnessMap", "RoughnessMap", "ShirtTemplate", "PantsTemplate", "Graphic", "Image", "ImageContent", "HoverImage", "PressedImage",
    "SoundId", "AnimationId", "OverlayTextureId", "BaseTextureId", "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt",
    "SkyboxUp", "SunTextureId", "MoonTextureId", "CageMeshId", "ReferenceMeshId", "Video", "SoundGroupId"}) do
    ASSET_NAMES[nm] = true
end
local function assetUri(v)
    if typeof(v) == "Content" then
        local okU, u = pcall(function() return v.Uri end)
        v = okU and u or nil
    end
    if type(v) ~= "string" or v == "" then return nil end
    return v
end
local function assetLooksValid(u)
    return string.find(u, "^rbxassetid://") or string.find(u, "^rbxasset://") or string.find(u, "^rbxthumb://")
        or string.find(u, "^https?://") or string.find(u, "^rbxhttp://") or string.find(u, "^%d+$")
end
local function assetKey(u)
    local id = string.match(u, "rbxassetid://(%d+)") or string.match(u, "[%?&]id=(%d+)") or string.match(u, "^(%d+)$")
    return id and ("id:" .. id) or u
end
function S.isAssetProp(name, kindName)
    if ASSET_NAMES[name] then return true end
    if kindName == "Content" then return true end
    local n = #name
    if n > 7 and string.sub(name, -7) == "Content" then return true end
    return false
end
local function assetCandidates(name)
    local t = {name}
    if name == "MeshContent" then t[#t + 1] = "MeshId" end
    if name == "TextureID" then t[#t + 1] = "TextureContent" end
    if string.sub(name, -7) == "Content" and #name > 7 then
        local b = string.sub(name, 1, -8)
        t[#t + 1] = b .. "ID"; t[#t + 1] = b .. "Id"; t[#t + 1] = b
    end
    return t
end
local function assetTry(inst, name, want)
    if pcall(setterP, inst, name, want) then return true end
    if Content and Content.fromUri then
        local okc, ct = pcall(Content.fromUri, want)
        if okc and pcall(setterP, inst, name, ct) then return true end
    end
    local sh = S.hset and S.hset()
    if sh and pcall(sh, inst, name, want) then return true end
    local ssc = S.fn("setscriptable")
    if ssc then
        local okS, was = pcall(ssc, inst, name, true)
        if okS then
            local ok2 = pcall(setterP, inst, name, want)
            if was == false then pcall(ssc, inst, name, false) end
            if ok2 then return true end
        end
    end
    return false
end
local function assetRead(inst, name)
    local ok, cur = pcall(getterP, inst, name)
    if ok then return true, assetUri(cur) end
    local gh = S.hget and S.hget()
    if gh then
        local ok2, v = pcall(gh, inst, name)
        if ok2 then return true, assetUri(v) end
    end
    return false, nil
end
local function assetForceWrite(inst, name, want)
    local wantKey = assetKey(want)
    local function verified()
        local okR, cu = assetRead(inst, name)
        if okR then return cu ~= nil and assetKey(cu) == wantKey end
        return true
    end
    if assetTry(inst, name, want) and verified() then return true end
    local si = S.fn("setthreadidentity") or S.fn("set_thread_identity") or S.fn("setidentity")
    if not si then return false end
    local gi = S.fn("getthreadidentity") or S.fn("get_thread_identity") or S.fn("getidentity")
    local okG, old = false, nil
    if gi then okG, old = pcall(gi) end
    local res = false
    for _, id in ipairs({8, 7, 6, 5, 4}) do
        if pcall(si, id) and assetTry(inst, name, want) and verified() then res = true; break end
    end
    if okG and type(old) == "number" then pcall(si, old) end
    return res
end
local COPY_PROPS = {"Name", "Size", "CFrame", "Color", "Material", "MaterialVariant", "Transparency", "Reflectance", "Anchored",
    "CanCollide", "CanTouch", "CanQuery", "CastShadow", "Massless", "Locked", "RootPriority", "CollisionFidelity", "RenderFidelity",
    "DoubleSided", "TextureID", "CustomPhysicalProperties", "CollisionGroup", "PivotOffset", "EnableFluidForces"}
function S.copyPartProps(old, new)
    for _, pn in ipairs(COPY_PROPS) do
        local ok, v = pcall(getterP, old, pn)
        if ok then pcall(setterP, new, pn, v) end
    end
    pcall(function()
        for _, tg in ipairs(old:GetTags()) do new:AddTag(tg) end
        for k, v in pairs(old:GetAttributes()) do new:SetAttribute(k, v) end
    end)
end
-- Samakan properti aset (MeshId/TextureID/Image/Decal/Texture/SoundId/dll) dengan isi file.
function S.repairAsset(ctx, inst, className, name, value, kindName)
    if not ctx.repair then return inst end
    if not S.isAssetProp(name, kindName) then return inst end
    local want = assetUri(value)
    if not want or not assetLooksValid(want) then return inst end
    local st = ctx.stats
    st.assetsChecked = (st.assetsChecked or 0) + 1
    local wantKey = assetKey(want)
    do
        local smp = ctx.assetSample
        if not smp then smp = {}; ctx.assetSample = smp end
        if #smp < 12 then smp[#smp + 1] = className .. "." .. name .. " = " .. string.sub(want, 1, 60) end
    end
    local function queue(prop)
        local q = ctx.assetQ
        if not q then q = {}; ctx.assetQ = q end
        q[#q + 1] = {inst, className, prop, want}
    end
    if className == "MeshPart" and (name == "MeshId" or name == "MeshContent") then
        local okM, cu = assetRead(inst, "MeshId")
        if okM and cu and assetKey(cu) == wantKey then return inst end
        st.assetsFixed = (st.assetsFixed or 0) + 1
        local oldInst = inst
        local newInst = S.setMeshId(ctx, inst, want)
        if newInst ~= oldInst then S.copyPartProps(oldInst, newInst) end
        inst = newInst
        local okM2, cu2 = assetRead(inst, "MeshId")
        if not (okM2 and cu2 and assetKey(cu2) == wantKey) then
            if not assetForceWrite(inst, "MeshId", want) then queue("MeshId") end
        end
        return inst
    end
    local lastReadable
    for _, cand in ipairs(assetCandidates(name)) do
        local okR, cu = assetRead(inst, cand)
        if okR then
            lastReadable = cand
            if cu and assetKey(cu) == wantKey then return inst end
            if assetForceWrite(inst, cand, want) then
                st.assetsFixed = (st.assetsFixed or 0) + 1
                ctx.stats.propsSet = ctx.stats.propsSet + 1
                return inst
            end
        end
    end
    if not lastReadable then
        if assetForceWrite(inst, name, want) then
            st.assetsFixed = (st.assetsFixed or 0) + 1
            return inst
        end
    end
    queue(lastReadable or name)
    return inst
end
-- Cek ulang setelah semua objek terpasang; yang masih beda dipaksa lagi.
function S.phaseAssetVerify(ctx, progressFn)
    local q = ctx.assetQ
    if not q then return end
    local n = #q
    for k = 1, n do
        local it = q[k]
        local inst, prop, want = it[1], it[3], it[4]
        local okR, cu = assetRead(inst, prop)
        if okR and cu and assetKey(cu) == assetKey(want) then
            ctx.stats.assetsLate = (ctx.stats.assetsLate or 0) + 1
        elseif assetForceWrite(inst, prop, want) then
            ctx.stats.assetsFixed = (ctx.stats.assetsFixed or 0) + 1
        else
            ctx.stats.assetsStill = (ctx.stats.assetsStill or 0) + 1
            S.noteFail(ctx, it[2], prop, "aset tidak bisa dipasang (executor menolak tulis)")
        end
        if k % 100 == 0 then
            if progressFn then progressFn(k, n) end
            S.pace(true)
        end
    end
    ctx.assetQ = nil
end
local function realizeNative(ctx, g, idx, className, inst, i, nameCol, lateCols, assetCols, an, ak, av)
    g.inst[idx] = inst
    ctx.stats.created = ctx.stats.created + 1
    ctx.stats.native = (ctx.stats.native or 0) + 1
    local ci = S.classInfo(ctx, className, inst)
    local n = 0
    if nameCol then n = 1; an[1], ak[1], av[1] = nameCol.name, nameCol.kname, nameCol.get(i) end
    for k = 1, #lateCols do
        local c = lateCols[k]
        n = n + 1
        an[n], ak[n], av[n] = c.name, c.kname, c.get(i)
    end
    if n > 0 then inst = S.applyProps(ctx, inst, ci, an, ak, av, n, false, false) end
    if ctx.repair and #assetCols > 0 then
        for k = 1, #assetCols do
            local c = assetCols[k]
            local v = c.get(i)
            if v ~= S.NIL and v ~= nil then
                local before = inst
                inst = S.repairAsset(ctx, inst, className, c.name, v, c.kname)
                if inst ~= before then ctx.stats.meshRepaired = (ctx.stats.meshRepaired or 0) + 1 end
            end
        end
    elseif className == "MeshPart" and #assetCols > 0 then
        local okM, curMesh = pcall(getterP, inst, "MeshId")
        if okM and curMesh == "" then
            for k = 1, #assetCols do
                local c = assetCols[k]
                if c.name == "MeshId" or c.name == "MeshContent" then
                    local v = c.get(i)
                    if typeof(v) == "Content" then
                        local okU, u = pcall(function() return v.Uri end)
                        v = okU and u or nil
                    end
                    if type(v) == "string" and v ~= "" then
                        ctx.stats.meshRepaired = (ctx.stats.meshRepaired or 0) + 1
                        inst = S.setMeshId(ctx, inst, v)
                        break
                    end
                end
            end
        end
    end
    g.inst[idx] = inst
    if ctx.sl then
        for k = 1, #assetCols do
            local c = assetCols[k]
            S.collectAsset(ctx, className, c.name, c.get(i))
        end
    end
    postParts(ctx, inst, ci)
    ctx.classCounts[className] = (ctx.classCounts[className] or 0) + 1
end
local function nativeBatch(ctx, model, cls, sel, nativeCols)
    local m = #sel
    local columns = {}
    local nameParts = {}
    for j = 1, m do
        local sj = tostring(j)
        nameParts[j] = string.pack("<I4", #sj) .. sj
    end
    columns[1] = {name = "Name", tid = 0x01, bytes = concat(nameParts)}
    local sstrList, sstrMap = {}, {}
    local function remap(old)
        local nv = sstrMap[old]
        if nv == nil then
            nv = #sstrList
            sstrList[#sstrList + 1] = {hash = model.sstrHash and model.sstrHash[old + 1], str = model.sstr[old + 1] or ""}
            sstrMap[old] = nv
        end
        return nv
    end
    for _, c in ipairs(nativeCols) do
        local bytes = c.slicer(sel, remap)
        if bytes then columns[#columns + 1] = {name = c.name, tid = c.tid, bytes = bytes} end
        S.pace()
    end
    local str = S.buildMini(cls.name, m, columns, sstrList)
    local objs, why = S.nativeLoad(ctx, str)
    if not objs then return nil, why end
    local map, matched = {}, 0
    for _, o in ipairs(objs) do
        local okn, nm = pcall(function() return o.Name end)
        local okc, cn = pcall(function() return o.ClassName end)
        local k = okn and tonumber(nm) or nil
        if k and okc and cn == cls.name and not map[k] then
            map[k] = o
            matched = matched + 1
        else
            pcall(o.Destroy, o)
        end
    end
    if matched == 0 then return nil, "hasil engine tidak cocok" end
    return map
end
local function fallbackContainer(ctx, className)
    local okr, rs = pcall(game.GetService, game, "ReplicatedStorage")
    if not okr or not rs then return nil end
    local okf, ex = pcall(rs.FindFirstChild, rs, className)
    if okf and ex and ex.ClassName == "Folder" then return ex end
    local okn, f = pcall(Instance.new, "Folder")
    if not okn or not f then return nil end
    pcall(function() f.Name = className end)
    pcall(f.SetAttribute, f, "RBXLImporter_Service", className)
    if not pcall(function() f.Parent = rs end) then return nil end
    ctx.fallbackServices[className] = true
    return f
end
local function rootName(cls)
    if cls.isService then return cls.name end
    local ok = serviceInstance(cls.name, false)
    if ok then return cls.name end
    return nil
end
local function runBinary(ctx, model)
    local opts = ctx.opts
    local g = {parent = model.parent, kids = model.kids, roots = model.roots, inst = {}, live = {}, included = {}}
    ctx.classCounts = {}
    local serviceCounts = {}
    local ignored, missing = {}, {}
    local emptySkipped = {}
    ctx.emptySkipped = emptySkipped
    for _, r in ipairs(model.roots) do
        local cls = model.nodeClass[r]
        local svcName = rootName(cls)
        local selectName, svcInst, skipRoot
        if svcName then
            svcInst, _ = serviceInstance(svcName, false)
            if not svcInst and not IGNORE_SERVICES[svcName] then
                local rk = model.kids[r]
                if rk and #rk > 0 then
                    if opts.Services == nil or opts.Services[svcName] then
                        svcInst, _ = serviceInstance(svcName, true)
                    else
                        skipRoot = true
                    end
                else
                    skipRoot = true
                    emptySkipped[#emptySkipped + 1] = svcName
                end
            end
            if svcInst then
                selectName = svcName
            elseif IGNORE_SERVICES[svcName] then
                ignored[svcName] = true
            elseif not skipRoot then
                if opts.Services == nil or opts.Services[svcName] then svcInst = fallbackContainer(ctx, svcName) end
                if svcInst then selectName = svcName else missing[svcName] = true end
            end
        else
            selectName = "Workspace"
        end
        if selectName and (opts.Services == nil or opts.Services[selectName]) then
            if svcInst then
                g.inst[r] = svcInst
                g.live[r] = true
            end
            local stack, sp = {r}, 1
            local isWs = (selectName == "Workspace")
            local count = 0
            while sp > 0 do
                local x = stack[sp]; stack[sp] = nil; sp = sp - 1
                g.included[x] = true
                count = count + 1
                local kids = model.kids[x]
                if kids then
                    for _, c in ipairs(kids) do
                        local cn = model.nodeClass[c].name
                        if not dropClass(opts, cn, x == r and isWs and svcInst ~= nil) then
                            sp = sp + 1; stack[sp] = c
                        end
                    end
                end
                if count % 20000 == 0 then S.pace() end
            end
            serviceCounts[selectName] = (serviceCounts[selectName] or 0) + count - ((svcInst and 1) or 0)
        end
    end
    ctx.serviceCounts, ctx.ignoredServices, ctx.missingServices = serviceCounts, ignored, missing
    local an, ak, av = {}, {}, {}
    local totalIncluded = 0
    for idx in pairs(g.included) do totalIncluded = totalIncluded + 1 end
    local made = 0
    local kindNames = S.binTypeNames
    local BATCH = opts.NativeBatch or 150
    ctx.nativeClassFail = ctx.nativeClassFail or {}
    ctx.nativeAttempts, ctx.nativeSuccess = 0, 0
    for _, cls in ipairs(model.classList) do
        local refs = cls.refs
        local inc = {}
        for i = 0, cls.count - 1 do
            if g.included[refs[i + 1] + 1] then inc[#inc + 1] = i end
        end
        if #inc > 0 then
            local cols = S.binColumns(model, cls)
            local use = {}
            for _, c in ipairs(cols) do
                if c.get then
                    c.kname = kindNames[c.tid]
                    use[#use + 1] = c
                elseif not S.SKIP[c.name] then
                    local key = cls.name .. "." .. c.name
                    ctx.skippedProps = ctx.skippedProps or {}
                    ctx.skippedProps[key] = c.unsupported and ("tipe 0x" .. format("%02x", c.tid) .. " tidak didukung") or ("rusak: " .. tostring(c.bad))
                end
            end
            local nuse = #use
            local pos = 1
            local tryNative = (opts.Native ~= false) and not ctx.nativeDead and not cls.isService
                and not NATIVE_SKIP_CLASS[cls.name] and not ctx.nativeClassFail[cls.name]
            local nativeCols, lateCols, nameCol, assetCols = {}, {}, nil, {}
            if tryNative then
                local rule = S.assetRule and S.assetRule(cls.name)
                for _, c in ipairs(use) do
                    if c.name == "Name" then
                        nameCol = c
                    elseif c.tid == 0x13 or c.name == "Source" then
                        lateCols[#lateCols + 1] = c
                    elseif NATIVE_SKIP_PROP[c.name] then
                    else
                        local sl = c.slicer
                        if sl == nil then sl = S.makeSlicer(c) or false; c.slicer = sl end
                        if sl then
                            nativeCols[#nativeCols + 1] = c
                            if (rule and rule[c.name]) or (ctx.repair and S.isAssetProp(c.name, c.kname)) then assetCols[#assetCols + 1] = c end
                        else
                            lateCols[#lateCols + 1] = c
                        end
                    end
                end
                if #nativeCols == 0 then tryNative = false end
            end
            if tryNative then
                while pos <= #inc and tryNative do
                    local last = math.min(pos + BATCH - 1, #inc)
                    local sel = {}
                    for p = pos, last do sel[#sel + 1] = inc[p] end
                    ctx.nativeAttempts = ctx.nativeAttempts + 1
                    local map, why = nativeBatch(ctx, model, cls, sel, nativeCols)
                    if map then
                        ctx.nativeSuccess = ctx.nativeSuccess + 1
                        ctx.stats.nativeBatches = (ctx.stats.nativeBatches or 0) + 1
                        for j = 1, #sel do
                            local i = sel[j]
                            local idx = refs[i + 1] + 1
                            local inst = map[j]
                            if inst then
                                realizeNative(ctx, g, idx, cls.name, inst, i, nameCol, lateCols, assetCols, an, ak, av)
                            else
                                ctx.stats.nativeFallback = (ctx.stats.nativeFallback or 0) + 1
                                local n = 0
                                for k = 1, nuse do
                                    local c = use[k]
                                    n = n + 1
                                    an[n], ak[n], av[n] = c.name, c.kname, c.get(i)
                                end
                                realize(ctx, g, idx, cls.name, an, ak, av, n, false)
                            end
                            made = made + 1
                        end
                        progress("BUAT", 10 + 50 * (made / (totalIncluded > 0 and totalIncluded or 1)), cls.name)
                        S.pace()
                        pos = last + 1
                    else
                        ctx.nativeClassFail[cls.name] = true
                        ctx.nativeWhy = why
                        tryNative = false
                        if ctx.nativeSuccess == 0 and (why == "writefile/getcustomasset tidak tersedia" or ctx.nativeAttempts >= 3) then
                            ctx.nativeDead = true
                        end
                    end
                end
            end
            for p = pos, #inc do
                local i = inc[p]
                local idx = refs[i + 1] + 1
                local n = 0
                for k = 1, nuse do
                    local c = use[k]
                    n = n + 1
                    an[n] = c.name
                    ak[n] = c.kname
                    av[n] = c.get(i)
                end
                local isRootMapped = g.live[idx] and g.inst[idx] ~= nil and model.parent[idx] == 0
                if not (isRootMapped and opts.ApplyServiceProps == false) then
                    realize(ctx, g, idx, cls.name, an, ak, av, n, false)
                end
                made = made + 1
                if made % 8 == 0 then
                    progress("BUAT", 10 + 50 * (made / (totalIncluded > 0 and totalIncluded or 1)), cls.name)
                    S.pace()
                end
            end
        end
        cls.refs_done = true
    end
    ctx.nativeTierName = ctx.nativeTier
    progress("PASANG", 60, "")
    S.pace(true)
    phaseAttach(ctx, g)
    progress("REF", 90, "")
    phaseRefs(ctx, g, function(key)
        if key < 0 then return nil end
        local idx = key + 1
        if g.included[idx] then return g.inst[idx] end
        return nil
    end)
    return g
end
local XML_HEADER = '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">'
local function runXml(ctx, data)
    local opts = ctx.opts
    local g = {parent = {}, kids = {}, roots = {}, inst = {}, live = {}, included = {}}
    ctx.classCounts = {}
    local refMap = {}
    local rootSel = {}
    local serviceCounts, ignored, missing = {}, {}, {}
    local count = 0
    local ssMap
    local BATCH = opts.NativeBatch or 150
    ctx.nativeClassFail = ctx.nativeClassFail or {}
    ctx.nativeAttempts, ctx.nativeSuccess = 0, 0
    local pending = {}
    local an, ak, av = {}, {}, {}
    local function nativeOk(class)
        return (opts.Native ~= false) and not ctx.nativeDead and not NATIVE_SKIP_CLASS[class] and not ctx.nativeClassFail[class]
    end
    local function flushPending()
        if #pending == 0 then return end
        local groups, order = {}, {}
        for _, it in ipairs(pending) do
            local gr = groups[it.class]
            if not gr then gr = {}; groups[it.class] = gr; order[#order + 1] = it.class end
            gr[#gr + 1] = it
        end
        pending = {}
        for _, cname in ipairs(order) do
            local items = groups[cname]
            local done = false
            if nativeOk(cname) then
                ctx.nativeAttempts = ctx.nativeAttempts + 1
                local parts = {XML_HEADER}
                for j, it in ipairs(items) do
                    parts[#parts + 1] = '<Item class="' .. cname .. '" referent="RBX' .. j .. '"><Properties><string name="Name">' .. j .. '</string>' .. it.raw .. '</Properties></Item>'
                end
                parts[#parts + 1] = "</roblox>"
                local objs, why = S.nativeLoad(ctx, concat(parts), "rbxmx")
                if objs then
                    local map, matched = {}, 0
                    for _, o in ipairs(objs) do
                        local okn, nm = pcall(function() return o.Name end)
                        local okc, cn = pcall(function() return o.ClassName end)
                        local k = okn and tonumber(nm) or nil
                        if k and okc and cn == cname and not map[k] then map[k] = o; matched = matched + 1 else pcall(o.Destroy, o) end
                    end
                    if matched > 0 then
                        done = true
                        ctx.nativeSuccess = ctx.nativeSuccess + 1
                        ctx.stats.nativeBatches = (ctx.stats.nativeBatches or 0) + 1
                        for j, it in ipairs(items) do
                            local inst = map[j]
                            if inst then
                                g.inst[it.idx] = inst
                                ctx.stats.created = ctx.stats.created + 1
                                ctx.stats.native = (ctx.stats.native or 0) + 1
                                local ci = S.classInfo(ctx, cname, inst)
                                local n = 0
                                for k = 1, it.n do
                                    local nm = it.names[k]
                                    if nm == "Name" or nm == "Source" or it.kinds[k] == "Referent" then
                                        n = n + 1
                                        an[n], ak[n], av[n] = nm, it.kinds[k], it.vals[k]
                                    else
                                        if ctx.repair then
                                            inst = S.repairAsset(ctx, inst, cname, nm, it.vals[k], it.kinds[k])
                                        end
                                        if ctx.sl then S.collectAsset(ctx, cname, nm, it.vals[k]) end
                                    end
                                end
                                g.inst[it.idx] = inst
                                if n > 0 then g.inst[it.idx] = S.applyProps(ctx, inst, ci, an, ak, av, n, true, false) end
                                postParts(ctx, g.inst[it.idx], ci)
                                ctx.classCounts[cname] = (ctx.classCounts[cname] or 0) + 1
                            else
                                ctx.stats.nativeFallback = (ctx.stats.nativeFallback or 0) + 1
                                realize(ctx, g, it.idx, cname, it.names, it.kinds, it.vals, it.n, true)
                            end
                        end
                    else
                        why = "hasil engine tidak cocok"
                    end
                end
                if not done then
                    ctx.nativeClassFail[cname] = true
                    ctx.nativeWhy = why
                    if ctx.nativeSuccess == 0 and (why == "writefile/getcustomasset tidak tersedia" or ctx.nativeAttempts >= 3) then ctx.nativeDead = true end
                end
            end
            if not done then
                for _, it in ipairs(items) do realize(ctx, g, it.idx, cname, it.names, it.kinds, it.vals, it.n, true) end
            end
            S.pace()
        end
    end
    local handlers = {}
    local dataLen = #data
    handlers.wantRaw = nativeOk
    handlers.item = function(class, ref, parentIdx, pn, pk, pv, np, pos, raw, rawBad)
        count = count + 1
        local idx = count
        g.parent[idx] = parentIdx
        if parentIdx == 0 then
            g.roots[#g.roots + 1] = idx
        else
            local k = g.kids[parentIdx]
            if not k then k = {}; g.kids[parentIdx] = k end
            k[#k + 1] = idx
        end
        local incl, selectName
        if parentIdx == 0 then
            local svcInst, why = serviceInstance(class)
            if svcInst then
                selectName = class
                if opts.Services == nil or opts.Services[selectName] then
                    g.inst[idx] = svcInst
                    g.live[idx] = true
                    incl = true
                end
            elseif why == "ignored" then
                ignored[class] = true
            elseif why == "missing" and not SCRIPT_CLASSES[class] and class ~= "Model" and class ~= "Folder" and not pcall(Instance.new, class) then
                local fb = (opts.Services == nil or opts.Services[class]) and fallbackContainer(ctx, class) or nil
                if fb then
                    selectName = class
                    g.inst[idx] = fb
                    g.live[idx] = true
                    incl = true
                else
                    missing[class] = true
                end
            else
                selectName = "Workspace"
                if (opts.Services == nil or opts.Services["Workspace"]) and not dropClass(opts, class, false) then incl = true end
            end
            rootSel[idx] = selectName
        else
            local pRoot = g.parent[parentIdx] == 0
            local isWs = pRoot and rootSel[parentIdx] == "Workspace" and g.live[parentIdx] == true
            incl = g.included[parentIdx] and not dropClass(opts, class, isWs)
            rootSel[idx] = rootSel[parentIdx]
        end
        g.included[idx] = incl and true or false
        if incl then
            if ref then refMap[ref] = idx end
            if g.live[idx] and parentIdx == 0 then
                if opts.ApplyServiceProps ~= false then realize(ctx, g, idx, class, pn, pk, pv, np, true) end
            elseif raw and not rawBad and nativeOk(class) then
                local cn, ck, cv = {}, {}, {}
                for i = 1, np do cn[i], ck[i], cv[i] = pn[i], pk[i], pv[i] end
                pending[#pending + 1] = {idx = idx, class = class, raw = raw, n = np, names = cn, kinds = ck, vals = cv}
                if #pending >= BATCH then flushPending() end
            else
                realize(ctx, g, idx, class, pn, pk, pv, np, true)
            end
            if rootSel[idx] then
                local isMappedRoot = g.live[idx] and parentIdx == 0
                serviceCounts[rootSel[idx]] = (serviceCounts[rootSel[idx]] or 0) + (isMappedRoot and 0 or 1)
            end
        end
        if count % 8 == 0 then
            progress("BUAT", 5 + 55 * ((pos or 0) / dataLen), class)
            S.pace()
        end
        return idx
    end
    handlers.sharedStrings = function(map) ssMap = map end
    S.xmlWalk(data, handlers)
    flushPending()
    ctx.serviceCounts, ctx.ignoredServices, ctx.missingServices = serviceCounts, ignored, missing
    progress("PASANG", 60, "")
    S.pace(true)
    phaseAttach(ctx, g)
    progress("REF", 90, "")
    phaseSharedStrings(ctx, ssMap)
    phaseRefs(ctx, g, function(key)
        local idx = refMap[key]
        if idx and g.included[idx] then return g.inst[idx] end
        return nil
    end)
    return g
end
local function sortedServiceList(counts)
    local list = {}
    for name, c in pairs(counts or {}) do list[#list + 1] = {name = name, count = c} end
    sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    return list
end
S.sortedServiceList = sortedServiceList
function S.buildReport(res)
    local L = {}
    local function add(s) L[#L + 1] = s end
    add("RBXL IMPORT REPORT")
    add(string.rep("=", 44))
    add("File       : " .. tostring(res.fileName or "?"))
    add("Format     : " .. tostring(res.format or "?") .. (res.compression and (" / " .. res.compression) or ""))
    add("Status     : " .. (res.cancelled and "DIBATALKAN" or (res.ok and "SELESAI" or ("GAGAL - " .. tostring(res.err)))))
    add(format("Durasi     : %.1f detik", res.seconds or 0))
    add("")
    add(format("Instance dibuat      : %d", res.created or 0))
    add(format("Digabung ke existing : %d  (Terrain/StarterPlayerScripts/dll)", res.merged or 0))
    add(format("Placeholder (Folder) : %d  (class tidak ada di client ini)", res.placeholders or 0))
    add(format("Terpasang ke game    : %d", res.attached or 0))
    add(format("Properti terpasang   : %d", res.propsSet or 0))
    add(format("Properti gagal       : %d", res.propsFailed or 0))
    add(format("Script / Tags / Attr : %d / %d / %d", res.scripts or 0, res.tags or 0, res.attrs or 0))
    add(format("Ref terpasang/hilang : %d / %d", res.refsSet or 0, res.refsMissing or 0))
    if (res.native or 0) > 0 then
        add(format("Jalur engine (native): %d instance, %d batch via %s | cadangan Lua %d", res.native, res.nativeBatches or 0, tostring(res.nativeTier), res.nativeFallback or 0))
    elseif res.nativeDead then
        add("Jalur engine (native): TIDAK TERSEDIA di executor ini (" .. tostring(res.nativeWhy) .. ") -> semua lewat jalur Lua")
    end
    if res.sl then
        add(format("Studio Lite          : terdeteksi | UI script %d (polos %d, gagal %d) | Source langsung %d", res.slInjected or 0, res.slPlain or 0, res.slFailed or 0, res.scriptsDirect or 0))
        local h = res.hooks
        add(format("Hook editor          : %s", h and (h.skipped and "sudah terpasang sebelumnya" or ("namecall=" .. tostring(h.namecall) .. " require=" .. tostring(h.require))) or "tidak terpasang"))
        add(format("Aset ke server SL    : %d  | Part di-Anchor (SL_Anchored): %d", res.assetsLoaded or 0, res.slAnchored or 0))
    else
        add("Studio Lite          : tidak terdeteksi (StudioLiteFolder tidak ada) - source hanya via Script.Source")
    end
    if res.emptySkipped and #res.emptySkipped > 0 then
        add(format("Service kosong dilewati (belum ada di client, tidak ada isi untuk dipasang): %d", #res.emptySkipped))
    end
    add(format("Isi script           : %d script | %d byte source dibaca utuh dari file | class+nama kembar: %d", res.scripts or 0, res.srcBytes or 0, res.dupKeys or 0))
    if (res.scriptNodes or 0) > 0 then
        add(format("Audit script         : di file %d | Source tertulis %d | terbaca-balik SAMA PERSIS %d | beda %d | tanpa properti Source di file %d",
            res.scriptNodes or 0, res.scripts or 0, res.srcVerified or 0, res.srcMismatch or 0, math.max(0, (res.scriptNodes or 0) - (res.scripts or 0))))
        if res.srcHow and next(res.srcHow) then
            local hows = {}
            for k, v in pairs(res.srcHow) do hows[#hows + 1] = k .. "=" .. v end
            table.sort(hows)
            add("  cara tulis Source   : " .. concat(hows, ", "))
        end
        if (res.srcMismatch or 0) > 0 then
            add(format("  PERHATIAN: %d script isinya BEDA saat dibaca balik dari Script.Source (source utuh dari file tetap ada di registri / editor Studio Lite)", res.srcMismatch))
        end
    end
    if (res.slShort or 0) > 0 then
        add(format("  PERHATIAN: %d TextBox editor menampilkan source lebih pendek dari aslinya (source utuh tetap di registri):", res.slShort))
        for _, sline in ipairs(res.shortList or {}) do add("    " .. sline) end
    end
    if (res.meshRepaired or 0) > 0 then add(format("Mesh dipasang ulang via Lua : %d", res.meshRepaired)) end
    if (res.assetsChecked or 0) > 0 then add(format("Aset (Mesh/Texture/Decal/Sound) dicek/diperbaiki/masih gagal : %d / %d / %d", res.assetsChecked, res.assetsFixed or 0, res.assetsStill or 0)) end
    if res.mappedAlt and next(res.mappedAlt) then
        for k, v in pairs(res.mappedAlt) do add("  catatan: service " .. k .. " dipetakan ke " .. v .. " (properti service dilewati)") end
    end
    add("")
    add("PER SERVICE")
    for _, e in ipairs(res.services or {}) do add(format("  %-24s %d", e.name, e.count)) end
    if res.ignoredList and #res.ignoredList > 0 then add("  dilewati (tidak relevan): " .. concat(res.ignoredList, ", ")) end
    if res.fallbackList and #res.fallbackList > 0 then add("  service tidak ada di client -> dipindah ke ReplicatedStorage.<nama>: " .. concat(res.fallbackList, ", ")) end
    if res.missingList and #res.missingList > 0 then add("  TIDAK ADA di client ini : " .. concat(res.missingList, ", ")) end
    if res.failList and #res.failList > 0 then
        add("")
        add("PROPERTI GAGAL (terbanyak)")
        for i, f in ipairs(res.failList) do
            if i > 40 then add("  ... +" .. (#res.failList - 40) .. " lainnya"); break end
            add(format("  %5dx %s  -> %s", f.n, f.key, f.err))
        end
    end
    if res.skipped and next(res.skipped) then
        add("")
        add("KOLOM DILEWATI")
        local keys = {}
        for k in pairs(res.skipped) do keys[#keys + 1] = k end
        sort(keys)
        for i, k in ipairs(keys) do
            if i > 30 then break end
            add("  " .. k .. " : " .. res.skipped[k])
        end
    end
    if res.placeholderClasses and next(res.placeholderClasses) then
        add("")
        add("CLASS TIDAK DIKENAL (diganti Folder)")
        for k, v in pairs(res.placeholderClasses) do add(format("  %-28s %d", k, v)) end
    end
    return concat(L, "\n")
end
function S.runImport(data, opts)
    opts = opts or {}
    if type(data) == "table" then
        local holder = data
        data = holder.data
        holder.data = nil
    end
    local t0 = clock()
    local ctx = S.newCtx(opts)
    local result = {ok = false, fileName = opts.FileName}
    sess = {
        budget = opts.Budget or 0.010,
        cancel = opts.Cancel,
        yield = opts.Yield,
        sliceStart = clock(),
        stage = "BACA", pct = 0, detail = "",
    }
    sess.report = function()
        if opts.OnProgress then pcall(opts.OnProgress, sess.stage, sess.pct, sess.detail) end
    end
    ctx.repair = (opts.RepairAssets ~= false)
    if opts.StudioLite ~= false then ctx.sl = S.slEnv() end
    if ctx.sl then
        local okh, hs = pcall(S.installHooks)
        ctx.hooks = okh and hs or nil
    end
    local g
    local ok, err = pcall(function()
        progress("BACA", 0, "")
        local fmt = S.detectFormat(sub(data, 1, 600))
        if not fmt then error("Format file tidak dikenali (bukan .rbxl/.rbxlx/.rbxm/.rbxmx)", 0) end
        result.format = fmt
        if fmt == "binary" then
            local fb = buffer.fromstring(data)
            local flen = #data
            data = nil
            local bin = S.binOpen(fb, flen)
            result.compression = bin.compression
            progress("BACA", 2, "struktur")
            S.pace(true)
            local model = S.binLoad(bin)
            progress("BACA", 10, "")
            S.pace(true)
            g = runBinary(ctx, model)
            result.skipped = ctx.skippedProps
        else
            result.compression = "XML"
            g = runXml(ctx, data)
        end
        progress("SCRIPT", 93, "")
        S.phaseScripts(ctx, function(i, n) progress("SCRIPT", 93 + 3 * (i / n), tostring(i) .. "/" .. tostring(n)) end)
        progress("ASET", 95, "")
        S.phaseAssetVerify(ctx, function(i, n) progress("ASET", 95 + (i / n), tostring(i) .. "/" .. tostring(n)) end)
        progress("ASET", 96, "")
        S.phaseAssets(ctx, function(i, n) progress("ASET", 96 + 2 * (i / n), tostring(i) .. "/" .. tostring(n)) end)
        progress("PULIH", 98, "")
        restoreAnchors(ctx)
        progress("SELESAI", 100, "")
    end)
    local cancelled = (not ok) and err == CANCEL
    if sess then sess.finishing = true end
    pcall(restoreAnchors, ctx)
    result.ok = ok
    result.cancelled = cancelled
    if not ok and not cancelled then result.err = tostring(err) end
    result.seconds = clock() - t0
    local st = ctx.stats
    result.created, result.merged, result.placeholders = st.created, st.merged, st.placeholders
    result.attached, result.propsSet, result.propsFailed = st.attached or 0, st.propsSet, st.propsFailed
    result.scripts, result.tags, result.attrs = st.scripts, st.tags, st.attrs
    result.refsSet, result.refsMissing = st.refsSet or 0, st.refsMissing or 0
    result.parentFail = st.parentFail or 0
    result.sl = ctx.sl ~= nil
    result.slInjected, result.slPlain, result.slFailed = st.slInjected or 0, st.slPlain or 0, st.slFailed or 0
    result.scriptsDirect, result.assetsLoaded, result.slAnchored = st.scriptsDirect or 0, st.assetsLoaded or 0, st.slAnchored or 0
    result.srcBytes, result.dupKeys, result.slShort = st.srcBytes or 0, st.dupKeys or 0, st.slShort or 0
    result.scriptNodes, result.srcVerified, result.srcMismatch = st.scriptNodes or 0, st.srcVerified or 0, st.srcMismatch or 0
    result.srcHow = ctx.srcHow
    result.shortList, result.meshRepaired = ctx.shortList, st.meshRepaired or 0
    result.assetsChecked, result.assetsFixed, result.assetsStill = st.assetsChecked or 0, st.assetsFixed or 0, st.assetsStill or 0
    result.assetSample, result.contentCode = ctx.assetSample, S.contentCode
    result.emptySkipped = ctx.emptySkipped
    result.hooks = ctx.hooks
    result.fallbackList = {}
    for k in pairs(ctx.fallbackServices or {}) do result.fallbackList[#result.fallbackList + 1] = k end
    sort(result.fallbackList)
    result.native, result.nativeBatches, result.nativeFallback = st.native or 0, st.nativeBatches or 0, st.nativeFallback or 0
    result.nativeTier, result.nativeWhy, result.nativeDead = ctx.nativeTier, ctx.nativeWhy, ctx.nativeDead
    result.mappedAlt = ctx.mappedAlt
    result.services = sortedServiceList(ctx.serviceCounts)
    result.ignoredList, result.missingList = {}, {}
    for k in pairs(ctx.ignoredServices or {}) do result.ignoredList[#result.ignoredList + 1] = k end
    for k in pairs(ctx.missingServices or {}) do result.missingList[#result.missingList + 1] = k end
    sort(result.ignoredList); sort(result.missingList)
    result.failList = ctx.failList
    sort(result.failList, function(a, b) return a.n > b.n end)
    result.placeholderClasses = ctx.placeholdersByClass
    result.classCounts = ctx.classCounts
    result.report = S.buildReport(result)
    sess = nil
    return result
end
function S.runAnalyze(data, opts)
    opts = opts or {}
    if type(data) == "table" then
        local holder = data
        data = holder.data
        holder.data = nil
    end
    sess = {budget = opts.Budget or 0.010, cancel = opts.Cancel, yield = opts.Yield, sliceStart = clock(), stage = "ANALISA", pct = 0, detail = ""}
    sess.report = function() if opts.OnProgress then pcall(opts.OnProgress, "ANALISA", sess.pct, "") end end
    local info = {size = #data}
    local ok, err = pcall(function()
        local fmt = S.detectFormat(sub(data, 1, 600))
        if not fmt then error("Format file tidak dikenali", 0) end
        info.format = fmt
        if fmt == "binary" then
            local fb = buffer.fromstring(data)
            local flen = #data
            data = nil
            local bin = S.binOpen(fb, flen)
            info.compression = bin.compression
            info.version = bin.version
            info.instCount = bin.instCount
            info.classCount = bin.classCount
            local model = S.binLoad(bin)
            info.isPlace = false
            local svc, classCounts = {}, {}
            local scripts, parts = 0, 0
            for _, cls in ipairs(model.classList) do
                classCounts[cls.name] = (classCounts[cls.name] or 0) + cls.count
                if SCRIPT_CLASSES[cls.name] then scripts = scripts + cls.count end
                if PART_CLASSES[cls.name] then parts = parts + cls.count end
            end
            local rootOf = {}
            local parent = model.parent
            local ignoredList = {}
            for idx in pairs(model.nodeClass) do
                if not rootOf[idx] then
                    local path, x = {}, idx
                    while x ~= 0 and not rootOf[x] and parent[x] ~= 0 and parent[x] ~= nil do
                        path[#path + 1] = x
                        x = parent[x]
                    end
                    local r = rootOf[x] or x
                    rootOf[x] = r
                    for _, p in ipairs(path) do rootOf[p] = r end
                end
            end
            local perRoot = {}
            for idx, r in pairs(rootOf) do perRoot[r] = (perRoot[r] or 0) + 1 end
            for r, c in pairs(perRoot) do
                local cls = model.nodeClass[r]
                if cls then
                    local name = cls.name
                    local isSvc = cls.isService or (serviceInstance(name, false) ~= nil)
                    if isSvc then info.isPlace = true end
                    local entry = svc[name]
                    if not entry then
                        entry = {name = name, count = 0, service = isSvc, ignored = IGNORE_SERVICES[name] == true}
                        svc[name] = entry
                    end
                    entry.count = entry.count + c - (isSvc and 1 or 0)
                    if not isSvc then entry.loose = true end
                end
            end
            info.services = {}
            for _, e in pairs(svc) do info.services[#info.services + 1] = e end
            sort(info.services, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
            info.scripts, info.parts, info.classCounts = scripts, parts, classCounts
            info.meta = model.meta
            info.total = model.count
        else
            info.compression = "XML"
            local sc = S.xmlScan(data)
            info.total = sc.total
            info.classCount = 0
            for _ in pairs(sc.classes) do info.classCount = info.classCount + 1 end
            info.instCount = sc.total
            local scripts, parts = 0, 0
            for cn, c in pairs(sc.classes) do
                if SCRIPT_CLASSES[cn] then scripts = scripts + c end
                if PART_CLASSES[cn] then parts = parts + c end
            end
            info.scripts, info.parts, info.classCounts = scripts, parts, sc.classes
            local svc = {}
            info.isPlace = false
            for _, r in ipairs(sc.roots) do
                local isSvc = serviceInstance(r.class) ~= nil
                if isSvc then info.isPlace = true end
                local e = svc[r.class]
                if not e then
                    e = {name = r.class, count = 0, service = isSvc, ignored = IGNORE_SERVICES[r.class] == true}
                    svc[r.class] = e
                end
                e.count = e.count + r.count - (isSvc and 1 or 0)
                if not isSvc then e.loose = true end
            end
            info.services = {}
            for _, e in pairs(svc) do info.services[#info.services + 1] = e end
            sort(info.services, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
        end
    end)
    sess = nil
    if not ok then
        info.err = (err == CANCEL) and "dibatalkan" or tostring(err)
    end
    return info
end
end
local M = {}
M.version = "1.0"
M.EXT = {rbxl = true, rbxlx = true}
M.EXT_MODEL = {rbxm = true, rbxmx = true}
M.BLOCKED = {rbxm = true, rbxmx = true}
function M.analyze(data, opts) return S.runAnalyze(data, opts) end
function M.import(data, opts)
    local fname = opts and opts.FileName
    if fname then
        local ext = string.match(tostring(fname), "%.(%w+)$")
        if opts.AllowModel then
            if ext and not M.EXT_MODEL[string.lower(ext)] then
                return {ok = false, err = "format ." .. string.lower(ext) .. " bukan model (hanya .rbxm / .rbxmx)"}
            end
        elseif ext and M.BLOCKED[string.lower(ext)] then
            return {ok = false, err = "format ." .. string.lower(ext) .. " diblokir (hanya .rbxl / .rbxlx)"}
        end
    end
    return S.runImport(data, opts)
end
M.buildReport = S.buildReport
function M.scanFiles(dirs, maxDepth, extSet)
    maxDepth = maxDepth or 2
    local exts = extSet or M.EXT
    local out, seen = {}, {}
    local function visit(dir, depth)
        local lf = S.X.listfiles or listfiles
        if not lf then return end
        local ok, list = pcall(lf, dir)
        if not ok or type(list) ~= "table" then return end
        for _, p in ipairs(list) do
            local isFolder = false
            local isf = S.X.isfolder or isfolder
            if isf then
                local okf, f = pcall(isf, p)
                if okf and f then isFolder = true end
            end
            if isFolder then
                if depth < maxDepth then visit(p, depth + 1) end
            else
                local ext = string.match(p, "%.(%w+)$")
                if ext and exts[string.lower(ext)] and not seen[p] then
                    seen[p] = true
                    out[#out + 1] = {path = p, name = string.match(p, "([^/\\]+)$") or p, ext = string.lower(ext)}
                end
            end
        end
    end
    for _, d in ipairs(dirs) do visit(d, 0) end
    table.sort(out, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    return out
end
function M.readFile(path)
    local rf = S.X.readfile or readfile
    if not rf then return nil, "readfile tidak tersedia di executor ini" end
    local ok, data = pcall(rf, path)
    if ok and type(data) == "string" then return data end
    return nil, tostring(data)
end
function M.setEnv(t)
    for k, v in pairs(t or {}) do
        if type(v) == "function" then S.X[k] = v end
    end
end
M.S = S
return M
end)()
pcall(function()
    RBXLImporter.setEnv({
        listfiles = listfiles,
        isfolder = isfolder,
        readfile = readfile,
        sethiddenproperty = getFn("sethiddenproperty"),
        gethiddenproperty = getFn("gethiddenproperty"),
        hookmetamethod = getFn("hookmetamethod"),
        getnamecallmethod = getFn("getnamecallmethod"),
        checkcaller = getFn("checkcaller"),
        newcclosure = getFn("newcclosure"),
        hookfunction = getFn("hookfunction"),
        getrenv = getFn("getrenv"),
        getgenv = getFn("getgenv"),
        writefile = writefile,
        getcustomasset = getFn("getcustomasset") or getFn("getsynasset"),
        delfile = getFn("delfile"),
        setscriptable = getFn("setscriptable"),
        isscriptable = getFn("isscriptable"),
        setthreadidentity = getFn("setthreadidentity") or getFn("set_thread_identity") or getFn("setidentity") or getFn("setthreadcontext") or getFn("set_thread_context"),
        getthreadidentity = getFn("getthreadidentity") or getFn("get_thread_identity") or getFn("getidentity") or getFn("getthreadcontext") or getFn("get_thread_context"),
    })
end)
PlaceKit.Access = (function()
    local A = {}
    local HttpService = game:GetService("HttpService")
    local Players = game:GetService("Players")
    local LP = Players.LocalPlayer
    local API_KEY = "AIzaSyDMmfvDNCXCRm6kxoALt-kIrJA_bFFHvWQ"
    local PROJECT = "cr-community-31ae1"
    local AUTH_URL = "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=" .. API_KEY
    local TOKEN_URL = "https://securetoken.googleapis.com/v1/token?key=" .. API_KEY
    local DOCS = "https://firestore.googleapis.com/v1/projects/" .. PROJECT .. "/databases/(default)/documents/"
    local USERS_URL = DOCS .. "rbxl_users/"
    local DEVICES_URL = DOCS .. "rbxl_device_limits/"
    local DEFAULT_LIMIT = 3
    local WINDOW = 24 * 60 * 60
    local POLL_USER = 10
    local POLL_DEVICE = 40
    local POLL_FAST = 2
    local POLL_DEVICE_FAST = 10
    local DATA_DIR = "ZADataStorage/CopyMapData"
    local AUTH_FILE = DATA_DIR .. "/cm_auth.json"
    local DEV_FILE = DATA_DIR .. "/cm_device.json"
    local U = { windowStarted = 0, importCount = 0, dailyLimit = DEFAULT_LIMIT, premium = false, premiumUntil = 0,
                blacklisted = false, blacklistUntil = 0, blacklistReason = "" }
    local D = { windowStarted = 0, importCount = 0 }
    local S = { cloudReady = false, userLoaded = false, error = nil }
    local auth = { idToken = "", refreshToken = "", expiresAt = 0 }
    local serverOffset = 0
    local listeners = {}
    local started = false
    local busyLock = false
    local writeGen = 0
    local function fileRead(path)
        local rf = getFn("readfile")
        if not rf then return nil end
        local ok, data = pcall(rf, path)
        if ok and type(data) == "string" and data ~= "" then return data end
        return nil
    end
    local function ensureDir()
        local mf, isf = getFn("makefolder"), getFn("isfolder")
        if not mf then return end
        for _, d in ipairs({ "ZADataStorage", DATA_DIR }) do
            local exists = false
            if isf then pcall(function() exists = isf(d) == true end) end
            if not exists then pcall(mf, d) end
        end
    end
    local function fileWrite(path, data)
        local wf = getFn("writefile")
        if not wf then return false end
        ensureDir()
        return pcall(wf, path, data)
    end
    local MONTHS = { Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12 }
    local function parseHttpDate(s)
        local d, mon, y, h, mi, sc = tostring(s or ""):match("%a+, (%d+) (%a+) (%d+) (%d+):(%d+):(%d+)")
        if not d then return nil end
        local m = MONTHS[mon]
        if not m then return nil end
        d, y, h, mi, sc = tonumber(d), tonumber(y), tonumber(h), tonumber(mi), tonumber(sc)
        if m <= 2 then y = y - 1 end
        local era = math.floor(y / 400)
        local yoe = y - era * 400
        local mp = (m + 9) % 12
        local doy = math.floor((153 * mp + 2) / 5) + d - 1
        local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
        local days = era * 146097 + doe - 719468
        return days * 86400 + h * 3600 + mi * 60 + sc
    end
    local function nowS() return os.time() + serverOffset end
    A.now = nowS
    local function noteServerTime(res)
        local hd = res and (res.Headers or res.headers)
        if type(hd) ~= "table" then return end
        for k, v in pairs(hd) do
            if tostring(k):lower() == "date" then
                local t = parseHttpDate(v)
                if t then serverOffset = t - os.time() end
                return
            end
        end
    end
    local function httpRaw(options)
        local req = getFn("request") or getFn("http_request")
        if not req then
            local synT
            pcall(function() synT = ENV.syn end)
            if type(synT) == "table" then req = synT.request end
        end
        if type(req) ~= "function" then return nil, "HTTP request API tidak tersedia", 0 end
        local ok, res = pcall(req, options)
        if not ok or type(res) ~= "table" then return nil, tostring(res or "HTTP gagal"), 0 end
        noteServerTime(res)
        local code = tonumber(res.StatusCode or res.status_code or res.Status) or 0
        if code < 200 or code >= 300 then
            local body = tostring(res.Body or res.body or ""):gsub("[%s\n]+", " ")
            return nil, "HTTP " .. code .. " " .. body:sub(1, 200), code
        end
        return res, nil, code
    end
    local function jdecode(body)
        local ok, d = pcall(function() return HttpService:JSONDecode(body) end)
        if ok and type(d) == "table" then return d end
        return nil
    end
    local function saveAuth()
        fileWrite(AUTH_FILE, HttpService:JSONEncode({ idToken = auth.idToken, refreshToken = auth.refreshToken, expiresAt = auth.expiresAt }))
    end
    local function loadAuth()
        local raw = fileRead(AUTH_FILE)
        local d = raw and jdecode(raw)
        if d then
            auth.idToken = tostring(d.idToken or "")
            auth.refreshToken = tostring(d.refreshToken or "")
            auth.expiresAt = tonumber(d.expiresAt) or 0
        end
    end
    local function signIn()
        local res, err = httpRaw({ Url = AUTH_URL, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode({ returnSecureToken = true }) })
        if not res then return false, err end
        local d = jdecode(res.Body or res.body or "")
        if not d or not d.idToken then return false, "auth tidak valid" end
        auth.idToken = tostring(d.idToken)
        auth.refreshToken = tostring(d.refreshToken or "")
        auth.expiresAt = nowS() + (tonumber(d.expiresIn) or 3600) - 60
        saveAuth()
        return true
    end
    local function refreshAuth()
        if auth.refreshToken == "" then return signIn() end
        local res = httpRaw({ Url = TOKEN_URL, Method = "POST", Headers = { ["Content-Type"] = "application/x-www-form-urlencoded" },
            Body = "grant_type=refresh_token&refresh_token=" .. HttpService:UrlEncode(auth.refreshToken) })
        local d = res and jdecode(res.Body or res.body or "")
        if not d or not d.id_token then return signIn() end
        auth.idToken = tostring(d.id_token)
        auth.refreshToken = tostring(d.refresh_token or auth.refreshToken)
        auth.expiresAt = nowS() + (tonumber(d.expires_in) or 3600) - 60
        saveAuth()
        return true
    end
    local function ensureAuth(force)
        if not force and auth.idToken ~= "" and auth.expiresAt > nowS() then return true end
        return refreshAuth()
    end
    local function fsRequest(method, url, body)
        local ok, aerr = ensureAuth(false)
        if not ok then return nil, aerr or "auth gagal", 0 end
        local function go()
            return httpRaw({ Url = url, Method = method,
                Headers = { ["Content-Type"] = "application/json", ["Authorization"] = "Bearer " .. auth.idToken },
                Body = body })
        end
        local res, err, code = go()
        if not res and code == 401 then
            if ensureAuth(true) then res, err, code = go() end
        end
        return res, err, code
    end
    local function fRead(fields, key, kind)
        local f = fields and fields[key]
        if type(f) ~= "table" then return nil end
        if kind == "string" then return f.stringValue end
        if kind == "bool" then return f.booleanValue == true end
        return tonumber(f.integerValue or f.doubleValue)
    end
    local function fEnc(v)
        if type(v) == "boolean" then return { booleanValue = v } end
        if type(v) == "number" then return { integerValue = tostring(math.floor(v)) } end
        return { stringValue = tostring(v) }
    end
    local function patch(baseUrl, id, values)
        local fields, keys = {}, {}
        for k, v in pairs(values) do fields[k] = fEnc(v); keys[#keys + 1] = k end
        table.sort(keys)
        local url = baseUrl .. id .. "?key=" .. API_KEY
        for _, k in ipairs(keys) do url = url .. "&updateMask.fieldPaths=" .. k end
        local res, err = fsRequest("PATCH", url, HttpService:JSONEncode({ fields = fields }))
        return res ~= nil, err
    end
    local function getDoc(baseUrl, id)
        local res, err, code = fsRequest("GET", baseUrl .. id .. "?key=" .. API_KEY)
        if not res then
            if code == 404 then return nil, "NOT_FOUND" end
            return nil, err or "gagal"
        end
        local d = jdecode(res.Body or res.body or "")
        if not d then return nil, "respons tidak valid" end
        return d.fields or {}
    end
    local devIdCache, devWeak = nil, false
    local function mul32(a, b)
        local hi = math.floor(b / 65536)
        local lo = b % 65536
        return (((a * hi) % 4294967296) * 65536 + a * lo) % 4294967296
    end
    local function hash32(s, seed)
        local h = seed
        for i = 1, #s do
            h = bit32.bxor(h, string.byte(s, i))
            h = mul32(h, 16777619)
        end
        return h
    end
    local function hashHex(s)
        local seeds = { 2166136261, 84696351, 3735928559, 305419896 }
        local out = {}
        for _, sd in ipairs(seeds) do out[#out + 1] = string.format("%08x", hash32(s .. "|cm", sd)) end
        return table.concat(out)
    end
    function A.deviceId()
        if devIdCache then return devIdCache end
        local parts = {}
        local gh = getFn("gethwid")
        if gh then
            local ok, v = pcall(gh)
            if ok and type(v) == "string" and v ~= "" then parts[#parts + 1] = "hw:" .. v end
        end
        pcall(function()
            local v = game:GetService("RbxAnalyticsService"):GetClientId()
            if type(v) == "string" and v ~= "" then parts[#parts + 1] = "cl:" .. v end
        end)
        local raw
        if #parts > 0 then
            raw = table.concat(parts, "|")
        else
            devWeak = true
            raw = fileRead(DEV_FILE)
            if not raw then
                raw = HttpService:GenerateGUID(false) .. tostring(os.time())
                fileWrite(DEV_FILE, raw)
            end
        end
        devIdCache = hashHex(raw)
        return devIdCache
    end
    function A.deviceWeak() A.deviceId(); return devWeak end
    local function premiumActive()
        if not U.premium then return false end
        if U.premiumUntil > 0 and U.premiumUntil <= nowS() then return false end
        return true
    end
    local function blacklistActive()
        if not U.blacklisted then return false end
        if U.blacklistUntil > 0 and U.blacklistUntil <= nowS() then return false end
        return true
    end
    local function windowRemaining(ws)
        if ws <= 0 then return 0 end
        return math.max(0, ws + WINDOW - nowS())
    end
    local function usedIn(ws, cnt)
        if ws > 0 and windowRemaining(ws) > 0 then return cnt end
        return 0
    end
    local function limitNow() return math.max(1, math.floor(U.dailyLimit or DEFAULT_LIMIT)) end
    function A.snapshot()
        local premium, bl = premiumActive(), blacklistActive()
        local limit = limitNow()
        local uUsed = usedIn(U.windowStarted, U.importCount)
        local dUsed = usedIn(D.windowStarted, D.importCount)
        local used = math.max(uUsed, dUsed)
        local locked = (not premium) and (not bl) and used >= limit
        local remaining = 0
        if locked then
            if uUsed >= limit then remaining = math.max(remaining, windowRemaining(U.windowStarted)) end
            if dUsed >= limit then remaining = math.max(remaining, windowRemaining(D.windowStarted)) end
        end
        return {
            status = bl and "blacklist" or (premium and "premium" or "free"),
            premium = premium, blacklisted = bl, locked = locked,
            used = math.min(used, limit), limit = limit, left = math.max(0, limit - used),
            remaining = remaining,
            premiumUntil = U.premiumUntil, blacklistUntil = U.blacklistUntil,
            blacklistRemaining = (bl and U.blacklistUntil > 0) and math.max(0, U.blacklistUntil - nowS()) or 0,
            blacklistReason = tostring(U.blacklistReason or ""),
            premiumRemaining = (premium and U.premiumUntil > 0) and math.max(0, U.premiumUntil - nowS()) or 0,
            cloudReady = S.cloudReady, error = S.error,
        }
    end
    function A.clock(sec)
        sec = math.max(0, math.floor(tonumber(sec) or 0))
        return string.format("%02d:%02d:%02d", math.floor(sec / 3600), math.floor((sec % 3600) / 60), sec % 60)
    end
    function A.onChange(fn) listeners[#listeners + 1] = fn end
    local function fire()
        for _, fn in ipairs(listeners) do task.spawn(function() pcall(fn) end) end
    end
    local evListeners, fastCheck, needDevice = {}, nil, false
    function A.onEvent(fn) evListeners[#evListeners + 1] = fn end
    function A.setFastCheck(fn) fastCheck = fn end
    local function emit(ev)
        for _, fn in ipairs(evListeners) do task.spawn(function() pcall(fn, ev) end) end
    end
    local function userBase()
        return {
            userId = tostring(LP.UserId), username = tostring(LP.Name), displayName = tostring(LP.DisplayName),
            lastSeen = nowS(), deviceId = A.deviceId(),
        }
    end
    local function applyUser(f)
        local prevLimit, prevCount = U.dailyLimit, U.importCount
        local prevBl, prevPremium = blacklistActive(), premiumActive()
        U.windowStarted = math.max(0, fRead(f, "windowStarted") or 0)
        U.importCount = math.max(0, fRead(f, "importCount") or 0)
        U.dailyLimit = math.max(1, fRead(f, "dailyLimit") or DEFAULT_LIMIT)
        U.premium = fRead(f, "premium", "bool") == true
        U.premiumUntil = fRead(f, "premiumUntil") or 0
        U.blacklisted = fRead(f, "blacklisted", "bool") == true
        U.blacklistUntil = fRead(f, "blacklistUntil") or 0
        U.blacklistReason = fRead(f, "blacklistReason", "string") or ""
        if S.userLoaded then
            if U.dailyLimit > prevLimit then
                emit({kind = "limit", added = U.dailyLimit - prevLimit, total = U.dailyLimit})
            elseif U.dailyLimit < prevLimit or U.importCount < prevCount then
                needDevice = true
                emit({kind = "reset", total = U.dailyLimit})
            end
            if prevBl and not blacklistActive() then emit({kind = "unblacklist"}) end
            if (not prevPremium) and premiumActive() then emit({kind = "premium"}) end
        end
    end
    local function syncUser()
        local id = tostring(LP.UserId)
        local g = writeGen
        local f, err = getDoc(USERS_URL, id)
        if f and g ~= writeGen then return true end
        if not f then
            if err ~= "NOT_FOUND" then return false, err end
            local ok, cerr = patch(USERS_URL, id, userBase())
            if not ok then return false, cerr end
            U.windowStarted, U.importCount = 0, 0
            return true
        end
        applyUser(f)
        return true
    end
    local function syncDevice()
        local id = A.deviceId()
        local g = writeGen
        local f, err = getDoc(DEVICES_URL, id)
        if f and g ~= writeGen then return true end
        if not f then
            if err ~= "NOT_FOUND" then return false, err end
            local ok, cerr = patch(DEVICES_URL, id, { deviceId = id, userId = tostring(LP.UserId), username = tostring(LP.Name), lastSeen = nowS(), windowStarted = 0, importCount = 0 })
            if not ok then return false, cerr end
            D.windowStarted, D.importCount = 0, 0
            return true
        end
        D.windowStarted = math.max(0, fRead(f, "windowStarted") or 0)
        D.importCount = math.max(0, fRead(f, "importCount") or 0)
        return true
    end
    function A.sync(includeDevice)
        local ok, err = syncUser()
        if needDevice then includeDevice, needDevice = true, false end
        if ok and includeDevice ~= false then ok, err = syncDevice() end
        if ok then
            S.cloudReady, S.userLoaded, S.error = true, true, nil
        else
            S.cloudReady, S.error = false, tostring(err or "gagal")
        end
        fire()
        return ok, err
    end
    local function reserveInner()
        if busyLock then return false, "offline", "sibuk" end
        busyLock = true
        writeGen += 1
        local function done(...) busyLock = false; writeGen += 1; return ... end
        local ok, err = A.sync(true)
        if not ok then return done(false, "offline", err) end
        if blacklistActive() then return done(false, "blacklist") end
        if premiumActive() then
            task.spawn(function() patch(USERS_URL, tostring(LP.UserId), { lastSeen = nowS(), deviceId = A.deviceId() }) end)
            return done(true)
        end
        local uid, did = tostring(LP.UserId), A.deviceId()
        if U.windowStarted > 0 and windowRemaining(U.windowStarted) <= 0 then
            local okR = patch(USERS_URL, uid, { windowStarted = 0, importCount = 0 })
            if not okR then return done(false, "offline", "reset user gagal") end
            U.windowStarted, U.importCount = 0, 0
        end
        if D.windowStarted > 0 and windowRemaining(D.windowStarted) <= 0 then
            local okR = patch(DEVICES_URL, did, { windowStarted = 0, importCount = 0 })
            if not okR then return done(false, "offline", "reset device gagal") end
            D.windowStarted, D.importCount = 0, 0
        end
        local limit = limitNow()
        if math.max(U.importCount, D.importCount) >= limit then
            fire()
            return done(false, "locked")
        end
        local now = nowS()
        local uWs = (U.windowStarted > 0) and U.windowStarted or now
        local dWs = (D.windowStarted > 0) and D.windowStarted or now
        local uCnt, dCnt = U.importCount + 1, D.importCount + 1
        local okD, eD = patch(DEVICES_URL, did, { deviceId = did, userId = uid, username = tostring(LP.Name), lastSeen = now, windowStarted = dWs, importCount = dCnt })
        if not okD then return done(false, "offline", eD) end
        local vals = userBase()
        vals.windowStarted, vals.importCount, vals.lastSeen = uWs, uCnt, now
        local okU, eU = patch(USERS_URL, uid, vals)
        if not okU then
            patch(DEVICES_URL, did, { importCount = D.importCount, lastSeen = now })
            return done(false, "offline", eU)
        end
        U.windowStarted, U.importCount = uWs, uCnt
        D.windowStarted, D.importCount = dWs, dCnt
        fire()
        return done(true)
    end
    function A.reserve()
        local ok, r1, r2, r3 = pcall(reserveInner)
        if not ok then
            busyLock = false
            return false, "offline", tostring(r1)
        end
        return r1, r2, r3
    end
    function A.refund()
        if premiumActive() then return true end
        writeGen += 1
        local uid, did = tostring(LP.UserId), A.deviceId()
        if U.importCount > 0 then
            if patch(USERS_URL, uid, { importCount = U.importCount - 1, lastSeen = nowS() }) then U.importCount = U.importCount - 1 end
        end
        if D.importCount > 0 then
            if patch(DEVICES_URL, did, { importCount = D.importCount - 1, lastSeen = nowS() }) then D.importCount = D.importCount - 1 end
        end
        writeGen += 1
        fire()
        return true
    end
    function A.start()
        if started then return end
        started = true
        loadAuth()
        task.spawn(function()
            A.sync(true)
            local lastUser, lastDev = os.clock(), os.clock()
            while true do
                task.wait(0.5)
                local fast = false
                if fastCheck then
                    local okf, v = pcall(fastCheck)
                    fast = (okf and v == true)
                end
                local now = os.clock()
                if now - lastUser >= (fast and POLL_FAST or POLL_USER) then
                    lastUser = now
                    local withDev = (now - lastDev) >= (fast and POLL_DEVICE_FAST or POLL_DEVICE)
                    if withDev then lastDev = now end
                    if not busyLock then pcall(A.sync, withDev) end
                end
            end
        end)
    end
    return A
end)()
return {
    Players = Players,
    CoreGui = CoreGui,
    Workspace = Workspace,
    TweenService = TweenService,
    Player = Player,
    PlayerGui = PlayerGui,
    PlaceKit = PlaceKit,
    RBXLImporter = RBXLImporter,
    SourceBridge = SourceBridge,
    OUTPUT_DIR = OUTPUT_DIR,
    OUTPUT_DIRS = OUTPUT_DIRS,
}