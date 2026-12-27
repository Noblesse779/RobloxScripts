-- ============================================================
--  capture_audit.lua  —  ตัวดักจับสคริปต์ "ระดับสูงสุด" (ทดสอบของตัวเองเท่านั้น)
-- ============================================================
--  ใช้ตรวจว่า "ถ้ามีคนดักเก่งสุด ๆ เขาจะได้โค้ดจริงของเราไปไหม"
--  ดัก 6 ช่องทาง: loadstring, HttpGet, request, สแกน RAM (สตริง),
--                 สแกน constants ในฟังก์ชัน, และ decompile สคริปต์ที่โหลดอยู่
--
--  *** เทสหลายตัวได้ *** แต่ละรอบเก็บแยกโฟลเดอร์ ไม่ทับกัน
--  ตั้งชื่อรอบ (ไม่ใส่ก็ได้ จะใช้เวลาแทน):
--      getgenv().CAP_NAME = "ชื่อสคริปต์"   -- ใส่บรรทัดนี้ก่อนโหลดตัวดัก
--  วิธีใช้: รันตัวดัก "ก่อน" → โหลดสคริปต์ที่จะทดสอบ → รอ ~12 วิ
--  ผลอยู่ในโฟลเดอร์ CAP_audit/<ชื่อรอบ>/  (มีไฟล์ _SUMMARY.txt สรุปให้)
--  ** ทดสอบกับสคริปต์ของตัวเองบนเครื่องตัวเองเท่านั้น **
-- ============================================================

local CAP, seen = {}, {}

-- ตั้งชื่อรอบ + เตรียมโฟลเดอร์
local RUN = (getgenv and getgenv().CAP_NAME)
if type(RUN) ~= "string" or #RUN == 0 then RUN = "run_" .. os.date("%H%M%S") end
RUN = RUN:gsub("[^%w_%-]", "_")
local useFolder = false
pcall(function()
    if makefolder then
        if not isfolder or not isfolder("CAP_audit") then makefolder("CAP_audit") end
        makefolder("CAP_audit/" .. RUN)
        useFolder = true
    end
end)
local function pathOf(name) return useFolder and ("CAP_audit/" .. RUN .. "/" .. name) or (RUN .. "_" .. name) end

local function looksReadable(s)
    if type(s) ~= "string" then return false end
    local hits = 0
    for _, kw in ipairs({ "function", "local ", "end", "then", "game:", "for ", "if ", "= {", "..", "pcall" }) do
        if s:find(kw, 1, true) then hits = hits + 1 end
    end
    return hits >= 3
end

local function save(name, data)
    data = tostring(data)
    if writefile then pcall(writefile, pathOf(name), data) end
    return #data, looksReadable(data)
end

local function notify(t, x)
    pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", { Title = t, Text = x, Duration = 12 }) end)
    print("[CAP] " .. t .. " :: " .. x)
end

local function record(tag, data)
    if type(data) ~= "string" or #data < 20 then return end
    local h = #data .. ":" .. data:sub(1, 48)
    if seen[h] then return end
    seen[h] = true
    local file = "CAP_" .. tag .. "_" .. (#CAP + 1) .. ".txt"
    local n, readable = save(file, data)
    CAP[#CAP + 1] = { readable = readable, size = n, tag = tag, file = file }
    notify((readable and "⚠️ อ่านออก! " or "🔒 อ่านไม่ออก ") .. tag, n .. " ตัวอักษร → " .. file)
end

-- (1) loadstring — threshold 40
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
        if m == "HttpGet" or m == "HttpGetAsync" then
            print("[CAP] HttpGet: " .. tostring((...)))
            if type(res) == "string" then record("httpget", res) end
        end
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

-- (4)(5)(6) หลังรอให้สคริปต์เป้าหมายโหลด+ถอดรหัสเสร็จ
task.spawn(function()
    task.wait(10)

    if getgc then
        local found = 0
        pcall(function()
            for _, v in ipairs(getgc(true)) do
                local tv = type(v)
                if tv == "string" and #v > 500 and looksReadable(v) then
                    record("ramstring", v); found = found + 1
                elseif tv == "function" then
                    pcall(function()
                        local getc = getconstants or (debug and debug.getconstants)
                        if getc then
                            for _, c in ipairs(getc(v)) do
                                if type(c) == "string" and #c > 500 and looksReadable(c) then record("ramconst", c); found = found + 1 end
                            end
                        end
                    end)
                end
            end
        end)
        notify("สแกน RAM/constants", found .. " ชิ้นที่อ่านออก")
    end

    if decompile then
        local targets, dc = {}, 0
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
                if ok and type(src) == "string" and #src > 300 then record("decompile_" .. s.Name, src); dc = dc + 1 end
            end)
        end
        if dc > 0 then notify("decompile", dc .. " สคริปต์แปลงกลับได้") end
    end

    -- สรุป + เขียนไฟล์ _SUMMARY.txt
    task.wait(1)
    local leak, big, bigtag = false, 0, "-"
    local lines = { "=== CAP AUDIT SUMMARY ===", "รอบ: " .. RUN, "เวลา: " .. os.date("%Y-%m-%d %H:%M:%S"), "จำนวนที่ดักได้: " .. #CAP, "" }
    for _, c in ipairs(CAP) do
        if c.readable then leak = true; if c.size > big then big = c.size; bigtag = c.tag end end
        lines[#lines + 1] = (c.readable and "[อ่านออก] " or "[อ่านไม่ออก] ") .. c.tag .. " · " .. c.size .. " ตัวอักษร · " .. c.file
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "ผลสรุป: " .. (leak and ("โดนดักได้ (โค้ดอ่านออกใหญ่สุด " .. big .. " ตัวอักษร, จาก " .. bigtag .. ")") or "กันได้ (ทุกชิ้นอ่านไม่ออก)")
    if writefile then pcall(writefile, pathOf("_SUMMARY.txt"), table.concat(lines, "\n")) end

    notify(leak and "สรุป: โดนดักได้ ⚠️" or "สรุป: กันได้ 🔒",
        (leak and ("ใหญ่สุด " .. big .. " ตัวอักษร") or "ทุกชิ้นอ่านไม่ออก") .. " → โฟลเดอร์ " .. RUN)
end)

notify("ตัวดักพร้อม ✓ [รอบ: " .. RUN .. "]", "โหลดสคริปต์ที่จะทดสอบ แล้วรอ ~12 วิ")
