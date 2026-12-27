-- ============================================================
--  capture_audit.lua  —  ตัวดักจับสคริปต์ "ระดับสูงสุด" (ทดสอบของตัวเองเท่านั้น)
-- ============================================================
--  ใช้ตรวจว่า "ถ้ามีคนดักเก่งสุด ๆ เขาจะได้โค้ดจริงของเราไปไหม"
--  ดัก 6 ช่องทาง: loadstring, HttpGet, request, สแกน RAM (สตริง),
--                 สแกน constants ในฟังก์ชัน, และ decompile สคริปต์ที่โหลดอยู่
--  วิธีใช้: รัน "ก่อน" → โหลดสคริปต์ที่จะทดสอบ → รอ ~12 วิ → ดูไฟล์ CAP_*.txt
--  ** ทดสอบกับสคริปต์ของตัวเองบนเครื่องตัวเองเท่านั้น **
-- ============================================================

local CAP, seen = {}, {}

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
    if writefile then pcall(writefile, name, data) end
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
    CAP[#CAP + 1] = { readable = readable, size = n }
    notify((readable and "⚠️ อ่านออก! " or "🔒 อ่านไม่ออก ") .. tag, n .. " ตัวอักษร → " .. file)
end

-- (1) loadstring — ลด threshold เหลือ 40 (จับทั้ง loader เล็กและโค้ดใหญ่)
do
    local old = loadstring
    local new = function(src, ...)
        if type(src) == "string" and #src > 40 then record("loadstring", src) end
        return old(src, ...)
    end
    pcall(function() if hookfunction then hookfunction(loadstring, new) end end)
    if getgenv then getgenv().loadstring = new else loadstring = new end
end

-- (2) HttpGet / HttpGetAsync — แบบแน่นขึ้น (hookmetamethod + newcclosure)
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

    -- (4) สแกน RAM: หาสตริงโค้ดที่ถอดรหัสแล้ว  +  (5) ดึง constants จากฟังก์ชัน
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

    -- (6) decompile สคริปต์ที่โหลดอยู่ (CoreGui + PlayerGui) ถ้า executor รองรับ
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

    -- สรุป
    task.wait(1)
    local leak, big = false, 0
    for _, c in ipairs(CAP) do if c.readable then leak = true; if c.size > big then big = c.size end end end
    notify(leak and "สรุป: โดนดักได้ ⚠️" or "สรุป: กันได้ 🔒",
        leak and ("โค้ดอ่านออกถูกดัก ใหญ่สุด " .. big .. " ตัวอักษร — ดู CAP_*.txt") or "ทุกชิ้นที่ดักได้อ่านไม่ออก")
end)

notify("ตัวดักระดับสูงสุดพร้อม ✓", "โหลดสคริปต์ที่จะทดสอบ แล้วรอ ~12 วิ")
