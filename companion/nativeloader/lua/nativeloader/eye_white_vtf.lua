-- The hotloader emits single-frame RGBA8888 VTF 7.2 atlases. Give only the selected material a
-- distinct image hash by toggling one RGB low bit in the top mip; alpha and every other mip stay exact.
-- Prefer a transparent corner pixel. This is an identity tag, never an emissive UV mask.
local function uint(bytes, start, count)
    local out = 0
    for i = count - 1, 0, -1 do out = out * 256 + bytes:byte(start + i) end
    return out
end
local MAX = 128 * 1024 * 1024 -- a 4096-square RGBA atlas with mips is ~85 MiB
local HEADER, SPAN = 80, 4096 -- the bytes in front of the image, and those of the top mip the tag is looked for in
-- Where the top mip begins (bytes in front of it), from the header and the file's size. Or nothing and why.
local function layout(header, size)
    if type(header) ~= "string" or #header < HEADER or size < 84 or size > MAX then return nil, "size" end
    if header:sub(1, 4) ~= "VTF\0" or uint(header, 5, 4) ~= 7 or uint(header, 9, 4) ~= 2 or
        uint(header, 13, 4) ~= 80 or uint(header, 25, 2) ~= 1 or uint(header, 64, 2) ~= 1 or
        uint(header, 53, 4) ~= 0 or uint(header, 58, 4) ~= 4294967295 or
        header:byte(62) ~= 0 or header:byte(63) ~= 0 then return nil, "unsupported VTF layout" end
    local width, height, mips = uint(header, 17, 2), uint(header, 19, 2), header:byte(57)
    if width == 0 or height == 0 or width > 8192 or height > 8192 or mips == 0 or mips > 14 or
        math.floor(uint(header, 21, 4) / 16384) % 2 ~= 0 then return nil, "dimensions/frames" end
    local expected, w, h = HEADER, width, height
    for _ = 1, mips do expected, w, h = expected + w * h * 4, math.max(1, math.floor(w / 2)), math.max(1, math.floor(h / 2)) end
    if expected ~= size then return nil, "truncated/extra image data" end
    return size - width * height * 4
end
-- The tag for a top mip that begins with these bytes: how many bytes of it lie in front, and the byte to put there.
local function tag(top)
    local pixel = 1
    for p = 1, math.min(SPAN, #top) - 3, 4 do
        if top:byte(p + 3) == 0 then pixel = p break end
    end
    local value = top:byte(pixel)
    return pixel - 1, string.char(value % 2 == 0 and value + 1 or value - 1)
end
-- A piece of the file with the tag in it, if it lies there. from and at are bytes in front of the piece and the tag.
local function put(piece, from, at, byte)
    local i = at - from
    if i < 0 or i >= #piece then return piece end
    return piece:sub(1, i) .. byte .. piece:sub(i + 2)
end
local function proxy(bytes)
    if type(bytes) ~= "string" then return nil, "size" end
    local start, reason = layout(bytes, #bytes)
    if not start then return nil, reason end
    local at, byte = tag(bytes:sub(start + 1, start + SPAN))
    return put(bytes, 0, start + at, byte), start + at + 1
end
return {proxy = proxy, layout = layout, tag = tag, put = put, maxBytes = MAX, header = HEADER, span = SPAN}
