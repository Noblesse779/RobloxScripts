-- ============================================================
--  capture_audit.lua  —  ตัวดักจับสคริปต์ (ทดสอบของตัวเองเท่านั้น)
-- ============================================================
--  ใช้ตรวจว่า "ถ้ามีคนดักเก่งสุด ๆ เขาจะได้โค้ดจริงของเราไปไหม"
--  *** ง่าย: 1 การเทส = 1 ไฟล์ *** อยู่ในโฟลเดอร์  CAP_audit  ที่เดียว
--
--  ตั้งชื่อไฟล์ผล(ไม่ใส่ก็ได้ จะใช้เวลาแทน):
--      getgenv().CAP_NAME = "ชื่อสคริปต์"   -- ใส่บรรทัดนี้ก่อนโหลดตัวดัก
--  วิธีใช้: รันตัวดัก "ก่อน" → โหลดสคริปต์ที่จะทดสอบ → รอ ~12 วิ
--  ผล: เปิดไฟล์  CAP_audit/<ชื่อ>.txt  (บรรทัดบนสุดบอกเลยว่าโดนดักไหม)
--  ** ทดสอบกับสคริปต์ของตัวเองบนเครื่องตัวเองเท่านั้น **
-- ============================================================

local CAP, seen = {}, {}

-- ชื่อไฟล์ผล + เตรียมโฟลเดอร์เดียว
local RUN = (getgenv and getgenv().CAP_NAME)
if type(RUN) ~= "string" or #RUN == 0 then RUN = "run_" .. os.date("%H%M%S") end
RUN = RUN:gsub("[^%w_%-]", "_")
pcall(function() if makefolder and (not isfolder or not isfolder("CAP_audit")) then makefolder("CAP_audit") end end)
local FILE = "CAP_audit/" .. RUN .. ".txt"

-- ลบไฟล์เก่า ๆ ที่รก (เฉพาะที่ตัวดักรุ่นก่อนสร้างไว้)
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

-- เขียนทุกอย่างลงไฟล์เดียว (เรียกใหม่ทุกครั้งที่ดักได้เพิ่ม)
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

-- (1) loadstring
do
    local old = loadstring
    local new = function(src, ...)
        if type(src) == "string" and #src > 40 then record("loadstring", src) end
        return old(src, ...)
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

-- (4)(5)(6) สแกน RAM + constants + decompile หลังรอให้โหลดเสร็จ
task.spawn(function()
    task.wait(10)
    if getgc then
        pcall(function()
            for _, v in ipairs(getgc(true)) do
                local tv = type(v)
                if tv == "string" and #v > 500 and looksReadable(v) then
                    record("ramstring", v)
                elseif tv == "function" then
                    pcall(function()
                        local getc = getconstants or (debug and debug.getconstants)
                        if getc then
                            for _, c in ipairs(getc(v)) do
                                if type(c) == "string" and #c > 500 and looksReadable(c) then record("ramconst", c) end
                            end
                        end
                    end)
                end
            end
        end)
    end
    if decompile then
        local targets = {}
        local function collect(root)
            pcall(function()
                for _, s in ipairs(root:GetDescendants()) do
                    if s:IsA("LocalScript") or s:IsA("ModuleScript") then targets[#targets + 1] = s end
                end
            end)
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
    task.wait(1)
    flush(true)
    local leak, big = false, 0
    for _, c in ipairs(CAP) do if c.readable then leak = true; if c.size > big then big = c.size end end end
    notify(leak and "สรุป: โดนดักได้ ⚠️" or "สรุป: กันได้ 🔒",
        "เปิดไฟล์ CAP_audit/" .. RUN .. ".txt")
end)

notify("ตัวดักพร้อม ✓", "โหลดสคริปต์ที่จะทดสอบ → รอ ~12 วิ → เปิด CAP_audit/" .. RUN .. ".txt")
