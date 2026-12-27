-- ============================================================
--  capture_audit.lua  —  ตัวดักจับสคริปต์ขั้นสูง (สำหรับทดสอบของตัวเองเท่านั้น)
-- ============================================================
--  ใช้ตรวจว่า "ถ้ามีคนดักเก่ง ๆ พยายามดักสคริปต์ของเรา เขาจะได้โค้ดจริงไปไหม"
--  วิธีใช้: รันไฟล์นี้ "ก่อน" แล้วค่อยโหลดสคริปต์ที่จะทดสอบ ในเซสชันเดียวกัน
--          จากนั้นรอ ~12 วินาที มันจะเซฟไฟล์ CAP_*.txt และสรุปให้ว่าโดนดักไหม
--  ** ทดสอบกับสคริปต์ของตัวเองบนเครื่องตัวเองเท่านั้น **
-- ============================================================

local CAP = {}

-- เดาว่าสตริงนี้เป็น "โค้ดที่อ่านออก" ไหม
local function looksReadable(s)
    if type(s) ~= "string" then return false end
    local hits = 0
    for _, kw in ipairs({ "function", "local ", "end", "then", "game:", "for ", "if " }) do
        if s:find(kw, 1, true) then hits = hits + 1 end
    end
    return hits >= 3
end

local function save(name, data)
    data = tostring(data)
    if writefile then pcall(writefile, name, data) end
    return #data, looksReadable(data)
end

local function notify(title, text)
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", { Title = title, Text = text, Duration = 12 })
    end)
    print("[CAP] " .. title .. " :: " .. text)
end

local function record(tag, data)
    local file = "CAP_" .. tag .. ".txt"
    local n, readable = save(file, data)
    CAP[#CAP + 1] = { tag = tag, size = n, readable = readable, file = file }
    notify((readable and "⚠️ อ่านออก! " or "🔒 อ่านไม่ออก ") .. "[" .. tag .. "]", n .. " ตัวอักษร → " .. file)
end

-- (1) ดัก loadstring = โค้ดตัวจริงตอนกำลังจะรัน (หลังถอดรหัสแล้ว)
do
    local old = loadstring
    local new = function(src, ...)
        if type(src) == "string" and #src > 200 then record("loadstring", src) end
        return old(src, ...)
    end
    pcall(function() if hookfunction then hookfunction(loadstring, new) end end)
    if getgenv then getgenv().loadstring = new else loadstring = new end
end

-- (2) ดัก HttpGet / HttpGetAsync (ผ่าน __namecall)
pcall(function()
    local oldNC
    oldNC = hookmetamethod(game, "__namecall", function(self, ...)
        local m = getnamecallmethod()
        local res = oldNC(self, ...)
        if (m == "HttpGet" or m == "HttpGetAsync") and type(res) == "string" then
            record("httpget", res)
        end
        return res
    end)
end)

-- (3) ดักฟังก์ชัน request ของ executor (request / http_request / syn.request)
do
    local function wrap(nm)
        local g = (getgenv and getgenv()) or _G
        local f = g[nm]
        if type(f) == "function" then
            g[nm] = function(opt)
                local r = f(opt)
                if type(r) == "table" and type(r.Body) == "string" then record("req_" .. nm, r.Body) end
                return r
            end
        end
    end
    pcall(wrap, "request")
    pcall(wrap, "http_request")
    pcall(function()
        if syn and type(syn.request) == "function" then
            local f = syn.request
            syn.request = function(opt)
                local r = f(opt)
                if type(r) == "table" and type(r.Body) == "string" then record("req_syn", r.Body) end
                return r
            end
        end
    end)
end

-- (4) สแกนหน่วยความจำด้วย getgc — วิธีที่คนดักเก่ง ๆ ใช้ดึงโค้ดที่ถอดรหัสแล้วออกจาก RAM
task.spawn(function()
    task.wait(10) -- รอให้สคริปต์เป้าหมายโหลด+ถอดรหัสเสร็จก่อน
    if not getgc then notify("getgc ไม่มี", "ข้ามการสแกนหน่วยความจำ") else
        local best, bestlen, found = nil, 0, 0
        pcall(function()
            for _, v in ipairs(getgc(true)) do
                if type(v) == "string" and #v > 1000 and looksReadable(v) then
                    found = found + 1
                    if #v > bestlen then best, bestlen = v, #v end
                end
            end
        end)
        if best then
            record("memoryscan_biggest", best)
            notify("สแกน RAM เจอโค้ด", found .. " ชิ้น, ใหญ่สุด " .. bestlen .. " ตัวอักษร")
        else
            notify("สแกน RAM", "ไม่เจอสตริงโค้ดอ่านออก (ดีสำหรับคุณ)")
        end
    end

    -- สรุปผล
    task.wait(1)
    local leak = false
    for _, c in ipairs(CAP) do if c.readable then leak = true end end
    notify(leak and "สรุป: โดนดักได้ ⚠️" or "สรุป: ปลอดภัย 🔒",
        leak and "มีโค้ดอ่านออกถูกดักได้ — ดูไฟล์ CAP_*.txt" or "ทุกชิ้นที่ดักได้อ่านไม่ออก")
end)

notify("ตัวดักขั้นสูงพร้อม ✓", "โหลดสคริปต์ที่จะทดสอบได้เลย แล้วรอ ~12 วิ")
