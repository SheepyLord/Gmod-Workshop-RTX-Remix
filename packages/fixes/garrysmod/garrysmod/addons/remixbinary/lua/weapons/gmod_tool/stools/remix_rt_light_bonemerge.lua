-- Native loader (ADR 0395): in a start without RTX this tool is left out (the companion drops what is marked) and nothing here runs.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then TOOL.NativeLoaderStandDown = true return end
-- Localized by the native-loader companion when bundled; standalone use keeps the English.
local bundle_i18n = CLIENT and file.Exists("nativeloader/i18n.lua", "LUA")
    and include("nativeloader/i18n.lua") or nil
local NL = bundle_i18n and bundle_i18n.A or function(text) return text end
local NP = bundle_i18n and bundle_i18n.P or function(text) return text end
local function NN(text) return text end
local function NLP(key, text)
    if bundle_i18n then bundle_i18n.RegisterPhrase(key, text)
    elseif CLIENT then language.Add(key, text) end
end
TOOL.Category = "RTX Remix"
TOOL.Name = "#tool.remix_rt_light_bonemerge.name"
TOOL.Command = nil
TOOL.ConfigName = ""

-- Add language strings
if CLIENT then
    NLP("tool.remix_rt_light_bonemerge.name", NN("API Light - Bonemerged"))
    NLP("tool.remix_rt_light_bonemerge.desc", NN("Attach RTX lights to entity bones"))
    NLP("tool.remix_rt_light_bonemerge.0", NN("Left-click to attach light, Right-click entity to grab bones, Reload to detach"))
end

-- Client ConVars for bonemerge settings
TOOL.ClientConVar["light_type"] = "sphere"
TOOL.ClientConVar["bone_id"] = "0"
TOOL.ClientConVar["offset_x"] = "0"
TOOL.ClientConVar["offset_y"] = "0"
TOOL.ClientConVar["offset_z"] = "0"
TOOL.ClientConVar["angle_p"] = "0"
TOOL.ClientConVar["angle_y"] = "0"
TOOL.ClientConVar["angle_r"] = "0"

-- Standard light properties
TOOL.ClientConVar["radius"] = "20"
TOOL.ClientConVar["brightness"] = "1"
TOOL.ClientConVar["volumetric"] = "1"
TOOL.ClientConVar["color_r"] = "255"
TOOL.ClientConVar["color_g"] = "220"
TOOL.ClientConVar["color_b"] = "180"

-- Shaping parameters
TOOL.ClientConVar["shape_enabled"] = "0"
TOOL.ClientConVar["cone"] = "90"
TOOL.ClientConVar["softness"] = "0.1"
TOOL.ClientConVar["focus"] = "1.0"

-- Shape-specific parameters
TOOL.ClientConVar["xsize"] = "40"
TOOL.ClientConVar["ysize"] = "40"
TOOL.ClientConVar["xradius"] = "20"
TOOL.ClientConVar["yradius"] = "20"
TOOL.ClientConVar["axislen"] = "40"
TOOL.ClientConVar["distantang"] = "0.5"

-- Left Click: Spawn bonemerged light on target entity
function TOOL:LeftClick(trace)
    if CLIENT then return true end
    if not IsValid(trace.Entity) then return false end
    
    local parent = trace.Entity
    local ply = self:GetOwner()
    
    -- Don't attach to other lights
    if parent:GetClass() == "remix_rt_light" then return false end
    if not IsValid(ply) or not RemixRTLight then return false end

    -- Get bone from hit position (closest bone); a convar that is not a finite number means bone 0
    local boneID = self:GetClientNumber("bone_id", 0)
    boneID = RemixRTLight.Finite(boneID) and math.floor(boneID) or 0
    if boneID < 0 then boneID = 0 end
    
    -- If entity has bones, ensure bone ID is valid
    if parent:GetBoneCount() > 0 then
        if boneID >= parent:GetBoneCount() then
            boneID = 0
        end
    else
        boneID = -1 -- No bones, attach to entity origin
    end
    
    -- Calculate spawn position based on bone or hit position
    local spawnPos = trace.HitPos
    if boneID >= 0 and parent:GetBoneCount() > 0 then
        local boneMatrix = parent:GetBoneMatrix(boneID)
        if boneMatrix then
            spawnPos = boneMatrix:GetTranslation()
        end
    end
    
    -- Create the light entity: sbox_maxsents, creator, prop-protection owner, cleanup and undo, as the
    -- spawn menu gives a SENT
    local ent = RemixRTLight.Spawn(ply, spawnPos, parent:GetAngles(), "Remix Bonemerged Light")
    if not IsValid(ent) then return false end

    -- The light's type, properties and attachment from this tool's convars. A client can put anything in
    -- its convars, so they go through RemixRTLight.Apply (remix_rt_light), which keeps each within the
    -- light's limits (an unknown type leaves the light a sphere).
    RemixRTLight.Apply(ent, {
        rtx_light_type = self:GetClientInfo("light_type"),
        rtx_light_radius = self:GetClientNumber("radius", 20),
        rtx_light_brightness = self:GetClientNumber("brightness", 1),
        rtx_light_volumetric = self:GetClientNumber("volumetric", 1),
        rtx_light_color_r = self:GetClientNumber("color_r", 255),
        rtx_light_color_g = self:GetClientNumber("color_g", 220),
        rtx_light_color_b = self:GetClientNumber("color_b", 180),
        rtx_light_shape_enabled = self:GetClientNumber("shape_enabled", 0) ~= 0,
        rtx_light_shape_cone = self:GetClientNumber("cone", 90),
        rtx_light_shape_softness = self:GetClientNumber("softness", 0.1),
        rtx_light_shape_focus = self:GetClientNumber("focus", 1),
        rtx_light_xsize = self:GetClientNumber("xsize", 40),
        rtx_light_ysize = self:GetClientNumber("ysize", 40),
        rtx_light_xradius = self:GetClientNumber("xradius", 20),
        rtx_light_yradius = self:GetClientNumber("yradius", 20),
        rtx_light_axis_len = self:GetClientNumber("axislen", 40),
        rtx_light_distant_angle = self:GetClientNumber("distantang", 0.5),
        rtx_light_is_bonemerged = true,
        rtx_light_parent_id = parent:EntIndex(),
        rtx_light_bone_id = boneID,
        rtx_light_offset_pos = Vector(self:GetClientNumber("offset_x", 0), self:GetClientNumber("offset_y", 0),
            self:GetClientNumber("offset_z", 0)),
        rtx_light_offset_ang = Angle(self:GetClientNumber("angle_p", 0), self:GetClientNumber("angle_y", 0),
            self:GetClientNumber("angle_r", 0)),
    })

    -- Disable physics (bonemerged lights don't need physics)
    local phys = ent:GetPhysicsObject()
    if IsValid(phys) then
        phys:EnableMotion(false)
    end

    return true
end

-- Network string for sending bone list
if SERVER then
    util.AddNetworkString("remix_rt_light_bonemerge_bones")
end

-- Right Click: Grab bone names from target entity
function TOOL:RightClick(trace)
    if not IsValid(trace.Entity) then return false end
    local ent = trace.Entity
    
    -- Don't grab bones from lights
    if ent:GetClass() == "remix_rt_light" then return false end
    
    if SERVER then
        local ply = self:GetOwner()
        if not IsValid(ply) then return false end
        
        local boneCount = ent:GetBoneCount()
        
        -- Send bone list to client
        net.Start("remix_rt_light_bonemerge_bones")
        net.WriteUInt(boneCount, 16)
        
        if boneCount > 0 then
            for i = 0, boneCount - 1 do
                local boneName = ent:GetBoneName(i) or "Bone_" .. i
                net.WriteString(boneName)
            end
        end
        
        net.Send(ply)
        return true
    end
    
    return true
end

-- Reload: Detach bonemerged light (convert to static)
function TOOL:Reload(trace)
    if CLIENT then return true end
    if not IsValid(trace.Entity) then return false end
    local ent = trace.Entity
    if ent:GetClass() ~= "remix_rt_light" then return false end
    if not ent:GetNWBool("rtx_light_is_bonemerged", false) then return false end
    
    -- Convert to static light
    ent:SetNWBool("rtx_light_is_bonemerged", false)
    ent:SetNWInt("rtx_light_parent_id", -1)
    ent:SetNWInt("rtx_light_bone_id", -1)
    
    -- Enable physics for the now-static light
    local phys = ent:GetPhysicsObject()
    if IsValid(phys) then
        phys:EnableMotion(true)
        phys:Wake()
    end
    
    return true
end

function TOOL:Think()
end

-- Client-side bone list storage
if CLIENT then
    TOOL.BoneList = TOOL.BoneList or {}
    
    -- Receive bone list from server
    net.Receive("remix_rt_light_bonemerge_bones", function()
        local boneCount = net.ReadUInt(16)
        local tool = LocalPlayer():GetTool("remix_rt_light_bonemerge")
        if not tool then return end
        
        tool.BoneList = {}
        
        if boneCount > 0 then
            for i = 0, boneCount - 1 do
                local boneName = net.ReadString()
                table.insert(tool.BoneList, {id = i, name = boneName})
            end
            
            -- Notify user
            chat.AddText(Color(100, 255, 100), "[Bonemerge] ", Color(255, 255, 255), string.format(NL("Grabbed %d bones. Check tool menu to select."), boneCount))
        else
            chat.AddText(Color(255, 200, 100), "[Bonemerge] ", Color(255, 255, 255), NL("Entity has no bones (will attach to origin)"))
        end
        
        -- Refresh the tool panel
        if tool.BoneListPanel and IsValid(tool.BoneListPanel) then
            tool.BoneListPanel:Clear()
            tool:PopulateBoneList(tool.BoneListPanel)
        end
    end)
end

-- Draw HUD to show prompt and info when aiming at entity
if CLIENT then
    function TOOL:DrawHUD()
        local trace = LocalPlayer():GetEyeTrace()
        if not IsValid(trace.Entity) then return end
        local ent = trace.Entity
        
        -- Don't show for lights
        if ent:GetClass() == "remix_rt_light" then return end
        
        local screenPos = ent:GetPos():ToScreen()
        if not screenPos.visible then return end
        
        local boneCount = ent:GetBoneCount()
        
        -- Show right-click prompt
        draw.SimpleText(NL("Right-Click to grab bones"), "DermaDefaultBold", screenPos.x, screenPos.y - 30, Color(255, 255, 100, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
        
        if boneCount == 0 then
            -- No bones, show entity info
            draw.SimpleText(NL("Entity: ") .. ent:GetClass(), "DermaDefault", screenPos.x, screenPos.y - 15, Color(255, 255, 255, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
            draw.SimpleText(NL("(No bones - will attach to origin)"), "DermaDefault", screenPos.x, screenPos.y, Color(200, 200, 200, 200), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        else
            -- Has bones
            draw.SimpleText(string.format(NL("Entity: %s (%d bones)"), ent:GetClass(), boneCount), "DermaDefault", screenPos.x, screenPos.y - 15, Color(255, 255, 255, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
            
            -- Show selected bone preview if valid
            local selectedBoneID = self:GetClientNumber("bone_id") or 0
            if selectedBoneID < boneCount then
                local boneName = ent:GetBoneName(selectedBoneID) or "unknown"
                local boneMatrix = ent:GetBoneMatrix(selectedBoneID)
                
                if boneMatrix then
                    local bonePos = boneMatrix:GetTranslation()
                    local boneScreen = bonePos:ToScreen()
                    
                    if boneScreen.visible then
                        -- Draw small crosshair at selected bone
                        local size = 6
                        surface.SetDrawColor(100, 255, 100, 150)
                        surface.DrawLine(boneScreen.x - size, boneScreen.y, boneScreen.x + size, boneScreen.y)
                        surface.DrawLine(boneScreen.x, boneScreen.y - size, boneScreen.x, boneScreen.y + size)
                        
                        -- Show selected bone name
                        draw.SimpleText(string.format(NL("Selected: %s (#%d)"), boneName, selectedBoneID), "DermaDefault", screenPos.x, screenPos.y, Color(100, 255, 100, 200), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
                    end
                end
            end
        end
        
        -- Show attached lights count
        local attachedLights = 0
        for _, light in ipairs(ents.FindByClass("remix_rt_light")) do
            if light:GetNWBool("rtx_light_is_bonemerged", false) and light:GetNWInt("rtx_light_parent_id", -1) == ent:EntIndex() then
                attachedLights = attachedLights + 1
            end
        end
        
        if attachedLights > 0 then
            draw.SimpleText(string.format(NL("🔗 %d light(s) attached"), attachedLights), "DermaDefault", screenPos.x, screenPos.y + 20, Color(100, 255, 100, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        end
    end
end

-- Build the tool panel
function TOOL.BuildCPanel(panel)
    -- Light type selection
    local typeCombo = panel:ComboBox(NL("Light Type"), "remix_rt_light_bonemerge_light_type")
    typeCombo:AddChoice(NL("Sphere"), "sphere")
    typeCombo:AddChoice(NL("Rectangle"), "rect")
    typeCombo:AddChoice(NL("Disk"), "disk")
    typeCombo:AddChoice(NL("Cylinder"), "cylinder")
    typeCombo:AddChoice(NL("Distant"), "distant")
    
    -- Bone selection section
    panel:Help(NL("Bone Selection"))
    panel:Help(NL("Right-click an entity to grab its bones:"))
    
    -- Create bone list panel
    local boneListContainer = vgui.Create("DPanel", panel)
    boneListContainer:SetTall(150)
    boneListContainer:Dock(TOP)
    boneListContainer:DockMargin(10, 5, 10, 5)
    boneListContainer.Paint = function(self, w, h)
        draw.RoundedBox(4, 0, 0, w, h, Color(50, 50, 50, 255))
    end
    
    local boneList = vgui.Create("DListView", boneListContainer)
    boneList:Dock(FILL)
    boneList:SetMultiSelect(false)
    boneList:AddColumn("ID"):SetFixedWidth(40)
    boneList:AddColumn(NL("Bone Name"))
    
    -- Store reference for updating
    local tool = LocalPlayer():GetTool("remix_rt_light_bonemerge")
    if tool then
        tool.BoneListPanel = boneList
        
        -- Function to populate bone list
        function tool:PopulateBoneList(listPanel)
            if not self.BoneList or #self.BoneList == 0 then
                local line = listPanel:AddLine("--", NL("No bones grabbed yet"))
                line:SetSelectable(false)
                return
            end
            
            for _, bone in ipairs(self.BoneList) do
                local line = listPanel:AddLine(bone.id, bone.name)
                line.OnSelect = function()
                    RunConsoleCommand("remix_rt_light_bonemerge_bone_id", tostring(bone.id))
                end
            end
        end
        
        -- Initial population
        tool:PopulateBoneList(boneList)
    end
    
    -- Position offset
    panel:Help(NL("Position Offset (Local Space)"))
    panel:NumSlider(NL("X (Forward/Back)"), "remix_rt_light_bonemerge_offset_x", -100, 100, 1)
    panel:NumSlider(NL("Y (Left/Right)"), "remix_rt_light_bonemerge_offset_y", -100, 100, 1)
    panel:NumSlider(NL("Z (Up/Down)"), "remix_rt_light_bonemerge_offset_z", -100, 100, 1)
    
    -- Angle offset
    panel:Help(NL("Angle Offset"))
    panel:NumSlider(NL("Pitch"), "remix_rt_light_bonemerge_angle_p", -180, 180, 0)
    panel:NumSlider(NL("Yaw"), "remix_rt_light_bonemerge_angle_y", -180, 180, 0)
    panel:NumSlider(NL("Roll"), "remix_rt_light_bonemerge_angle_r", -180, 180, 0)
    
    -- Standard light properties
    panel:Help(NL("Light Properties"))
    panel:NumSlider(NL("Radius"), "remix_rt_light_bonemerge_radius", 1, 2000, 0)
    panel:NumSlider(NL("Brightness"), "remix_rt_light_bonemerge_brightness", 0, 10000, 2)
    panel:NumSlider(NL("Volumetrics"), "remix_rt_light_bonemerge_volumetric", 0, 5, 2)
    
    -- Color picker
    panel:AddControl("Color", {
        Label = NL("Color"),
        Red = "remix_rt_light_bonemerge_color_r",
        Green = "remix_rt_light_bonemerge_color_g",
        Blue = "remix_rt_light_bonemerge_color_b",
        ShowAlpha = 0,
        ShowHSV = 1,
        ShowRGB = 1,
        Multiplier = 255
    })
    
    -- Shaping (for sphere lights)
    panel:CheckBox(NL("Enable Light Shaping"), "remix_rt_light_bonemerge_shape_enabled")
    panel:NumSlider(NL("Cone Angle"), "remix_rt_light_bonemerge_cone", 0, 180, 0)
    panel:NumSlider(NL("Cone Softness"), "remix_rt_light_bonemerge_softness", 0, 1, 2)
    panel:NumSlider(NL("Focus Exponent"), "remix_rt_light_bonemerge_focus", 0, 10, 2)
    
    -- Shape-specific parameters
    panel:Help(NL("Shape-Specific Parameters"))
    panel:NumSlider(NL("X Size/Radius"), "remix_rt_light_bonemerge_xsize", 1, 2000, 0)
    panel:NumSlider(NL("Y Size/Radius"), "remix_rt_light_bonemerge_ysize", 1, 2000, 0)
    panel:NumSlider(NL("Axis Length"), "remix_rt_light_bonemerge_axislen", 1, 2000, 0)
    panel:NumSlider(NL("Angular Diameter"), "remix_rt_light_bonemerge_distantang", 0, 10, 2)
end

if bundle_i18n then
    bundle_i18n.RegisterPhrase("Remix Bonemerged Light", NN("Remix Bonemerged Light"))
end
