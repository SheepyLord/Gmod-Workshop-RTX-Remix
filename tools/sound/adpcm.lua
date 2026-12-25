-- MS ADPCM (wave format 2) for the game's sound engine, a quarter of the size of 16-bit samples: mono 44.1 kHz, blocks of 1024
-- bytes, the last one cut to the clip's own length (the engine counts a short last block right), loops from the first sample.
--
-- For each block all seven predictors and four starting steps are tried; then a beam of eight paths walks the block, each taking the
-- nearest code or a neighbour, and the errors are weighed by 1 + 0.5 z^-1, which moves the hiss to where the clip hides it. The file is
-- an ordinary one: any player decodes it. What was written is decoded again by the engine's rule and compared.
--
-- usage: luajit adpcm.lua < jobs      each line: <16-bit mono wave>|<wave to write>|<loop or nothing>
-- prints for each: OK|<wave written>|<samples>|<bytes>|<signal to noise, dB>|<step over a loop's seam against its own steps>
local ffi, bit = require("ffi"), require("bit")
local band, rshift, lshift, bor = bit.band, bit.rshift, bit.lshift, bit.bor
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local ALIGN, RATE = 1024, 44100
local BLOCK = (ALIGN - 7) * 2 + 2 -- samples of a whole block
local SHAPE = 0.5
local WIDTH = 8 -- paths the beam keeps
local COEF = {{256, 0}, {512, -256}, {0, 0}, {192, 64}, {240, 0}, {460, -208}, {392, -232}}
local C1, C2 = ffi.new("int[7]"), ffi.new("int[7]")
for i, c in ipairs(COEF) do C1[i - 1], C2[i - 1] = c[1], c[2] end
local STEP = ffi.new("int[16]", {230, 230, 230, 230, 307, 409, 512, 614, 768, 614, 512, 409, 307, 230, 230, 230})
local function scaled(v) if v >= 0 then return rshift(v, 8) end return -rshift(-v, 8) end
local function clip(v) return v > 32767 and 32767 or v < -32768 and -32768 or v end
local function nearest(d, delta)
    local q = d >= 0 and floor((d + rshift(delta, 1)) / delta) or -floor((-d + rshift(delta, 1)) / delta)
    return q > 7 and 7 or q < -8 and -8 or q
end

-- The error of a block with one predictor and starting step, each code the nearest: to choose where the beam starts.
local function greedy(x, o, n, p, delta, stop)
    local c1, c2, s1, s2, err = C1[p], C2[p], x[o + 1], x[o], 0
    for i = 2, n - 1 do
        local guess = scaled(s1 * c1 + s2 * c2)
        local q = nearest(x[o + i] - guess, delta)
        local r = clip(guess + q * delta)
        local e = x[o + i] - r
        err = err + e * e
        if err > stop then return err end
        s2, s1 = s1, r
        delta = max(16, rshift(STEP[band(q, 15)] * delta, 8))
    end
    return err
end

-- The beam: a path is its last two samples, its step, its error so far and its last error (for the weighing).
local int, dbl = "int[?]", "double[?]"
local a1, a2, ad, ae, af = ffi.new(int, WIDTH), ffi.new(int, WIDTH), ffi.new(int, WIDTH), ffi.new(dbl, WIDTH), ffi.new(dbl, WIDTH)
local b1, b2, bd, be, bf = ffi.new(int, WIDTH), ffi.new(int, WIDTH), ffi.new(int, WIDTH), ffi.new(dbl, WIDTH), ffi.new(dbl, WIDTH)
local bn, bp = ffi.new(int, WIDTH), ffi.new(int, WIDTH)
local codes, parents = ffi.new("uint8_t[?]", WIDTH * BLOCK), ffi.new("uint8_t[?]", WIDTH * BLOCK)
local function beam(x, o, n, p, first, out)
    local c1, c2, live = C1[p], C2[p], 1
    a1[0], a2[0], ad[0], ae[0], af[0] = x[o + 1], x[o], first, 0, 0
    for i = 2, n - 1 do
        local want, m = x[o + i], 0
        for k = 0, live - 1 do
            local delta = ad[k]
            local guess = scaled(a1[k] * c1 + a2[k] * c2)
            local q0 = nearest(want - guess, delta)
            for t = -1, 1 do
                local q = q0 + t
                q = q > 7 and 7 or q < -8 and -8 or q
                local r = clip(guess + q * delta)
                local e = want - r
                local w = e + SHAPE * af[k]
                local err = ae[k] + w * w
                if m < WIDTH or err < be[m - 1] then
                    local code = band(q, 15)
                    local step = max(16, rshift(STEP[code] * delta, 8))
                    local known = false
                    for j = 0, m - 1 do -- the same state reached twice is kept once
                        if b1[j] == r and bd[j] == step and b2[j] == a1[k] then
                            known = true
                            if err < be[j] then be[j], bf[j], bn[j], bp[j] = err, e, code, k end
                            break
                        end
                    end
                    if not known then
                        local j = m < WIDTH and m or WIDTH - 1
                        if m < WIDTH then m = m + 1 end
                        while j > 0 and be[j - 1] > err do
                            b1[j], b2[j], bd[j], be[j], bf[j], bn[j], bp[j] = b1[j - 1], b2[j - 1], bd[j - 1], be[j - 1], bf[j - 1], bn[j - 1], bp[j - 1]
                            j = j - 1
                        end
                        b1[j], b2[j], bd[j], be[j], bf[j], bn[j], bp[j] = r, a1[k], step, err, e, code, k
                    end
                end
            end
        end
        live = m
        for k = 0, m - 1 do
            a1[k], a2[k], ad[k], ae[k], af[k] = b1[k], b2[k], bd[k], be[k], bf[k]
            codes[i * WIDTH + k], parents[i * WIDTH + k] = bn[k], bp[k]
        end
    end
    local k = 0
    for j = 1, live - 1 do if ae[j] < ae[k] then k = j end end
    for i = n - 1, 2, -1 do out[i - 2] = codes[i * WIDTH + k] k = parents[i * WIDTH + k] end
end

-- 16-bit samples -> the data of the wave, and how many samples it holds (up to three of the last may go: codes come in pairs).
local chosen = ffi.new("uint8_t[?]", BLOCK)
local function encode(x, count)
    local whole, rest = floor(count / BLOCK), count % BLOCK
    if rest < 4 then rest = 0 elseif rest % 2 == 1 then rest = rest - 1 end
    local parts = {}
    for b = 0, whole - (rest == 0 and 1 or 0) do
        local o, n = b * BLOCK, b < whole and BLOCK or rest
        local best, bestP, bestD = math.huge, 0, 16
        for p = 0, 6 do
            local sum, m = 0, 0
            for i = 2, min(n - 1, 9) do
                sum = sum + abs(x[o + i] - scaled(x[o + i - 1] * C1[p] + x[o + i - 2] * C2[p]))
                m = m + 1
            end
            local base = max(16, floor(sum / max(1, m) / 3))
            for f = -1, 2 do
                local d = max(16, min(32767, floor(base * 2 ^ f)))
                local err = greedy(x, o, n, p, d, best)
                if err < best then best, bestP, bestD = err, p, d end
            end
        end
        beam(x, o, n, bestP, bestD, chosen)
        local bytes = 7 + (n - 2) / 2
        local out = ffi.new("uint8_t[?]", bytes)
        local s1, s2 = band(x[o + 1], 65535), band(x[o], 65535)
        out[0], out[1], out[2], out[3], out[4], out[5], out[6] = bestP, band(bestD, 255), rshift(bestD, 8), band(s1, 255), rshift(s1, 8), band(s2, 255), rshift(s2, 8)
        for i = 0, n - 3, 2 do out[7 + i / 2] = bor(lshift(chosen[i], 4), chosen[i + 1]) end
        parts[#parts + 1] = ffi.string(out, bytes)
    end
    return table.concat(parts), whole * BLOCK + rest
end

-- As the engine decodes: whole blocks, and a last one as long as its bytes.
local function decode(data)
    local out, at, n, size = ffi.new("int16_t[?]", floor(#data / ALIGN + 1) * BLOCK), 0, 0, #data
    while at < size do
        local bytes = min(ALIGN, size - at)
        local function u16(k) local a, b = data:byte(at + k + 1, at + k + 2) return a + b * 256 end
        local function s16(k) local v = u16(k) return v > 32767 and v - 65536 or v end
        local p, delta, s1, s2 = data:byte(at + 1), s16(1), s16(3), s16(5)
        out[n], out[n + 1], n = s2, s1, n + 2
        for k = 7, bytes - 1 do
            local byte = data:byte(at + k + 1)
            for half = 1, 2 do
                local code = half == 1 and rshift(byte, 4) or band(byte, 15)
                local r = clip(scaled(s1 * C1[p] + s2 * C2[p]) + (code > 7 and code - 16 or code) * delta)
                out[n], n, s2, s1 = r, n + 1, s1, r
                delta = max(16, rshift(STEP[code] * delta, 8))
            end
        end
        at = at + bytes
    end
    return out, n
end

local function u16(v) return string.char(band(v, 255), band(rshift(v, 8), 255)) end
local function u32(v) return u16(v % 65536) .. u16(floor(v / 65536)) end
local function chunk(name, body) return name .. u32(#body) .. body .. (#body % 2 == 1 and "\0" or "") end
local function wave(data, count, loop)
    local coef = {}
    for i, c in ipairs(COEF) do coef[i] = u16(c[1]) .. u16(c[2]) end
    local fmt = u16(2) .. u16(1) .. u32(RATE) .. u32(floor(RATE * ALIGN / BLOCK)) .. u16(ALIGN) .. u16(4) .. u16(32) .. u16(BLOCK) .. u16(7) .. table.concat(coef)
    local body = chunk("fmt ", fmt) .. chunk("fact", u32(count)) .. chunk("data", data)
    if loop then
        body = body .. chunk("cue ", u32(1) .. u32(1) .. u32(0) .. "data" .. u32(0) .. u32(0) .. u32(0))
            .. chunk("smpl", u32(0) .. u32(0) .. u32(floor(1e9 / RATE)) .. u32(60) .. u32(0) .. u32(0) .. u32(0) .. u32(1) .. u32(0) .. u32(0) .. u32(0) .. u32(0) .. u32(count - 1) .. u32(0) .. u32(0))
    end
    return "RIFF" .. u32(4 + #body) .. "WAVE" .. body
end
-- A wave's samples; only what this tool is for is taken.
local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a") f:close()
    assert(s:sub(1, 4) == "RIFF" and s:sub(9, 12) == "WAVE", path .. " is no wave")
    local function n(at, bytes) local v = 0 for i = bytes, 1, -1 do v = v * 256 + s:byte(at + i - 1) end return v end
    local at, good = 13, false
    while at + 8 <= #s do
        local name, size = s:sub(at, at + 3), n(at + 4, 4)
        if name == "fmt " then good = n(at + 8, 2) == 1 and n(at + 10, 2) == 1 and n(at + 12, 4) == RATE and n(at + 22, 2) == 16
        elseif name == "data" then
            assert(good, path .. " is not 16-bit mono at 44100")
            local count = floor(min(size, #s - at - 7) / 2)
            local x = ffi.new("int16_t[?]", count + 1)
            ffi.copy(x, s:sub(at + 8, at + 7 + count * 2), count * 2)
            return x, count
        end
        at = at + 8 + size + size % 2
    end
    error(path .. " has no samples")
end

for line in io.lines() do
    local from, to, loop = line:gsub("\r$", ""):match("^(.-)|(.-)|(.*)$")
    if from then
        local x, count = read(from)
        local data, kept = encode(x, count)
        local y, n = decode(data)
        assert(n == kept and count - kept <= 3, from .. ": " .. count .. " samples became " .. n)
        local signal, noise, steps = 0, 1e-9, {}
        for i = 0, n - 1 do signal, noise = signal + x[i] * x[i], noise + (x[i] - y[i]) ^ 2 if i > 0 then steps[i] = abs(y[i] - y[i - 1]) end end
        table.sort(steps)
        local seam = loop ~= "" and abs(y[0] - y[n - 1]) / max(1, steps[floor(#steps * .99)] or 1) or 0
        local out = wave(data, kept, loop ~= "")
        local f = assert(io.open(to, "wb")) f:write(out) f:close()
        io.write(string.format("OK|%s|%d|%d|%.1f|%.2f\n", to, kept, #out, 10 * math.log10(max(1e-9, signal) / noise), seam))
        io.flush()
    end
end
