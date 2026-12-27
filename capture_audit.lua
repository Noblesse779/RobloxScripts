-- ============================================================
--  capture_audit.lua  —  ตัวดักจับสคริปต์ "ระดับสูงสุด" (ทดสอบของตัวเองเท่านั้น)
-- ============================================================
--  ใช้ตรวจว่า "ถ้ามีคนดักเก่งสุด ๆ เขาจะได้โค้ดจริงของเราไปไหม"
--  *** ง่าย: 1 การเทส = 1 ไฟล์ *** อยู่ในโฟลเดอร์  CAP_audit  ที่เดียว
--
--  ดัก 7 ชั้น: loadstring, HttpGet, request, สแกน RAM (สตริง),
--             constants ในฟังก์ชัน, decompile สคริปต์ที่โหลด,
--             และ "แกะฟังก์ชันตัวจริงแบบลงลึก" (constants+upvalues+protos)
--
--  ตั้งชื่อไฟล์ผล(ไม่ใส่ก็ได้ จะใช้เวลาแทน):
--      getgenv().CAP_NAME = "ชื่อสคริปต์"   -- ใส่บรรทัดนี้ก่อนโหลดตัวดัก
--  วิธีใช้: รันตัวดัก "ก่อน" → โหลดสคริปต์ที่จะทดสอบ → รอ ~12 วิ
--  ผล: เปิดไฟล์  CAP_audit/<ชื่อ>.txt  (บรรทัดบนสุดบอกเลยว่าโดนดักไหม)
--  ** ทดสอบกับสคริปต์ของตัวเองบนเครื่องตัวเองเท่านั้น **
-- ============================================================

local CAP, seen = {}, {}

local RUN = (getgenv and getgenv().CAP_NAME)
if type(RUN) ~= "string" or #RUN == 0 then RUN = "run_" .. os.date("%H%M%S") end
RUN = RUN:gsub("[^%w_%-]", "_")
pcall(function() if makefolder and (not isfolder or not isfolder("CAP_audit")) then makefolder("CAP_audit") end end)
local FILE = "CAP_audit/" .. RUN .. ".txt"

pcall(function()
    if delfile then
        for _, n in ipairs({ "CAP_loadstring.txt", "CAP_httpget.txt", "CAPTURED_fromnet.txt", "CAPTURED_realcode.lua" }) do pcall(delfile, n) end
    end
end)

local function looksReadable(s)
    if type(s) ~= "string" then return false end
    local hits = 0
    for _, kw in ipairs({ "function", "local ", "end", "then", "game:", "for ", "if ", "= {", "..", "pcall" }) do
        if s:find(kw, 1, true) then hits = hits + 1 end
    end
    return hits >= 3
end

local function notify(t, x)
    pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", { Title = t, Text = x, Duration = 12 }) end)
    print("[CAP] " .. t .. " :: " .. x)
end

local function flush(final)
    local leak, big, bigtag = false, 0, "-"
    for _, c in ipairs(CAP) do if c.readable then leak = true; if c.size > big then big, bigtag = c.size, c.tag end end end
    local L = {}
    L[#L + 1] = "================ ผลตรวจการดักจับ ================"
    L[#L + 1] = "ชื่อรอบ : " .. RUN
    L[#L + 1] = "เวลา    : " .. os.date("%Y-%m-%d %H:%M:%S")
    L[#L + 1] = "ดักได้  : " .. #CAP .. " ชิ้น"
    if final then
        L[#L + 1] = "ผลสรุป  : " .. (leak and ("⚠️ โดนดักได้ — โค้ดอ่านออกใหญ่สุด " .. big .. " ตัวอักษร (จาก " .. bigtag .. ")") or "🔒 กันได้ — ทุกชิ้นอ่านไม่ออก")
        if leak and big < 50000 then L[#L + 1] = "หมายเหตุ: ชิ้นที่หลุดเล็ก (<50k) มักเป็นแค่ loader ไม่ใช่โค้ดหลัก" end
    else
        L[#L + 1] = "ผลสรุป  : (กำลังทดสอบ... รอ ~12 วิ)"
    end
    L[#L + 1] = "=================================================="
    for _, c in ipairs(CAP) do
        L[#L + 1] = ""
        L[#L + 1] = "----- [" .. c.tag .. "] " .. c.size .. " ตัวอักษร · " .. (c.readable and "อ่านออก ⚠️" or "อ่านไม่ออก 🔒") .. " -----"
        L[#L + 1] = c.data
    end
    if writefile then pcall(writefile, FILE, table.concat(L, "\n")) end
end

local function record(tag, data)
    if type(data) ~= "string" or #data < 20 then return end
    local h = #data .. ":" .. data:sub(1, 48)
    if seen[h] then return end
    seen[h] = true
    local readable = looksReadable(data)
    CAP[#CAP + 1] = { tag = tag, size = #data, readable = readable, data = data }
    notify((readable and "⚠️ อ่านออก! " or "🔒 อ่านไม่ออก ") .. tag, #data .. " ตัวอักษร")
    flush(false)
end

-- แกะฟังก์ชันแบบลงลึก: ดึง constants + upvalues + protos (ฟังก์ชันซ้อน) recursive
local getc = getconstants or (debug and debug.getconstants)
local getu = getupvalues or (debug and debug.getupvalues)
local getp = getprotos or (debug and debug.getprotos)
local function deepExtract(fn, depth, acc, visited)
    if type(fn) ~= "function" or depth > 8 or visited[fn] then return end
    visited[fn] = true
    pcall(function() if getc then for _, c in ipairs(getc(fn)) do if type(c) == "string" and #c >= 3 then acc[#acc + 1] = c elseif type(c) == "function" then deepExtract(c, depth + 1, acc, visited) end end end end)
    pcall(function() if getu then for _, u in ipairs(getu(fn)) do if type(u) == "string" and #u >= 3 then acc[#acc + 1] = u elseif type(u) == "function" then deepExtract(u, depth + 1, acc, visited) end end end end)
    pcall(function() if getp then for _, p in ipairs(getp(fn)) do deepExtract(p, depth + 1, acc, visited) end end end)
end
local function tryDeep(tag, fn)
    task.defer(function()
        local acc = {}
        pcall(deepExtract, fn, 0, acc, {})
        if #acc > 0 then
            table.sort(acc, function(a, b) return #a > #b end)
            record("deep_" .. tag, table.concat(acc, "\n"))
        end
        -- ลองดัมป์ bytecode (ไบนารี อ่านไม่ออก แต่พิสูจน์ว่าดึงได้)
        pcall(function()
            local dump = (string and string.dump) or dumpstring or getfunctionbytecode
            if dump then
                local bc = dump(fn)
                if type(bc) == "string" and #bc > 100 and writefile then pcall(writefile, "CAP_audit/" .. RUN .. "_bytecode.bin", bc) end
            end
        end)
    end)
end

-- (1) loadstring + แกะฟังก์ชันตัวจริงที่คืนมา
do
    local old = loadstring
    local new = function(src, ...)
        if type(src) == "string" and #src > 40 then record("loadstring", src) end
        local f = old(src, ...)
        if type(f) == "function" then tryDeep("loadstring", f) end
        return f
    end
    pcall(function() if hookfunction then hookfunction(loadstring, new) end end)
    if getgenv then getgenv().loadstring = new else loadstring = new end
end

-- (2) HttpGet / HttpGetAsync
pcall(function()
    local wrap = newcclosure or function(f) return f end
    local old
    old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
        local m = getnamecallmethod()
        local res = old(self, ...)
        if (m == "HttpGet" or m == "HttpGetAsync") and type(res) == "string" then record("httpget", res) end
        return res
    end))
end)

-- (3) request / http_request / syn.request
do
    local function w(nm)
        local g = (getgenv and getgenv()) or _G
        local f = g[nm]
        if type(f) == "function" then
            g[nm] = function(o) local r = f(o); if type(r) == "table" and type(r.Body) == "string" then record("req_" .. nm, r.Body) end return r end
        end
    end
    pcall(w, "request"); pcall(w, "http_request")
    pcall(function()
        if syn and type(syn.request) == "function" then
            local f = syn.request
            syn.request = function(o) local r = f(o); if type(r) == "table" and type(r.Body) == "string" then record("req_syn", r.Body) end return r end
        end
    end)
end

-- (3b) require — ดักโมดูลที่ถูกเรียก แล้ว decompile
pcall(function()
    local oldreq = require
    local newreq = function(m, ...)
        if decompile and typeof and typeof(m) == "Instance" and m:IsA("ModuleScript") then
            task.defer(function() pcall(function() local ok, src = pcall(decompile, m); if ok and type(src) == "string" and #src > 300 then record("require_" .. m.Name, src) end end) end)
        end
        return oldreq(m, ...)
    end
    pcall(function() if hookfunction then hookfunction(require, newreq) end end)
    if getgenv then getgenv().require = newreq end
end)

-- (4-8) หนึ่ง "รอบสแกน": RAM(getgc) + registry(getreg) + แกะฟังก์ชันลงลึก + decompile
local function scanSurface(iter)
    local funcs, nf = {}, 0
    pcall(function()
        for _, v in ipairs(iter) do
            local tv = type(v)
            if tv == "string" and #v > 500 and looksReadable(v) then
                record("ramstring", v)
            elseif tv == "function" then
                pcall(function() if getc then for _, c in ipairs(getc(v)) do if type(c) == "string" and #c > 500 and looksReadable(c) then record("ramconst", c) end end end end)
                nf = nf + 1; if nf <= 3000 then funcs[#funcs + 1] = v end
            end
        end
    end)
    local acc, visited = {}, {}
    for i, fn in ipairs(funcs) do if i > 3000 then break end pcall(deepExtract, fn, 7, acc, visited) end
    if #acc > 0 then
        local joined = table.concat(acc, "\n")
        if #joined > 800 then record("deep_scan", joined) end
    end
end

local function decompileLoaded()
    if not decompile then return end
    local targets = {}
    local function collect(root)
        pcall(function() for _, s in ipairs(root:GetDescendants()) do if s:IsA("LocalScript") or s:IsA("ModuleScript") then targets[#targets + 1] = s end end end)
    end
    pcall(function() collect(game:GetService("CoreGui")) end)
    pcall(function() collect(game:GetService("Players").LocalPlayer.PlayerGui) end)
    for i, s in ipairs(targets) do
        if i > 30 then break end
        pcall(function()
            local ok, src = pcall(decompile, s)
            if ok and type(src) == "string" and #src > 300 then record("decompile_" .. s.Name, src) end
        end)
    end
end

local function scanPass()
    if getgc then pcall(function() scanSurface(getgc(true)) end) end
    if getreg then pcall(function() scanSurface(getreg()) end) end -- (8) สแกน registry
    decompileLoaded()
end

-- สแกนซ้ำ 3 รอบ (10/20/30 วิ) จับโค้ดที่โหลดช้า
task.spawn(function()
    for pass = 1, 3 do
        task.wait(10)
        pcall(scanPass)
        flush(false)
    end
    flush(true)
    local leak = false
    for _, c in ipairs(CAP) do if c.readable then leak = true end end
    notify(leak and "สรุป: โดนดักได้ ⚠️" or "สรุป: กันได้ 🔒", "เปิดไฟล์ CAP_audit/" .. RUN .. ".txt (เสร็จแล้ว)")
end)

notify("ตัวดักระดับเพดานพร้อม ✓", "โหลดสคริปต์ที่จะทดสอบ → รอ ~35 วิ (สแกน 3 รอบ) → เปิด CAP_audit/" .. RUN .. ".txt")
