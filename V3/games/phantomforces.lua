run_on_actor(getdeletedactors()[1], [==[

--[[ Setup ]]--

local setup = loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/Project-Evolution/Archive/main/V3/modules/setup.lua", true))()
local changelog = setup:getloginfo()
setup:startchecks(changelog)

local LPH_JIT_ULTRA = LPH_JIT_ULTRA or function(...) return ... end

local sharedrequire = getrenv().shared.require

--[[ Variables ]]--

local library = evov3.imports:fetchmodule("library").new({ content = "Phantom Forces", version = changelog.version .. " Premium", storage = { "highlights" } })
evov3.imports:fetchmodule("esp")

local client = {
    drawing = evov3.imports:fetchsystem("drawing"),
    maids = {
        deploy = evov3.imports:fetchsystem("maid"),
        spot = evov3.imports:fetchsystem("maid")
    },
    services = {
        runservice = game:GetService("RunService"),
        userinputservice = game:GetService("UserInputService"),
        players = game:GetService("Players")
    },
    states = {
        isaimkeydown = false,
        isthirdperson = false,
        shooting = false
    }
}

local initstamp = tick()

local player = client.services.players.LocalPlayer
local mouse = player:GetMouse()
local cam = workspace.CurrentCamera
local aimbottarget, silentaimtarget = nil, nil

local aimbotfovcircle = client.drawing:add("Circle", {
    Color = Color3.new(1, 1, 1),
    Filled = false,
    Position = Vector2.new(mouse.X, mouse.Y),
    Thickness = 1,
    Visible = false
})

local silentaimfovcircle = client.drawing:add("Circle", {
    Color = Color3.new(1, 1, 1),
    Filled = false,
    Position = Vector2.new(mouse.X, mouse.Y),
    Thickness = 1,
    Visible = false
})

local crosshair = {
    xleft = client.drawing:add("Line", {
        Color = Color3.new(1, 1, 1),
        Thickness = 1,
        Visible = false
    }),
    xright = client.drawing:add("Line", {
        Color = Color3.new(1, 1, 1),
        Thickness = 1,
        Visible = false
    }),
    ytop = client.drawing:add("Line", {
        Color = Color3.new(1, 1, 1),
        Thickness = 1,
        Visible = false
    }),
    ybottom = client.drawing:add("Line", {
        Color = Color3.new(1, 1, 1),
        Thickness = 1,
        Visible = false
    }),
    image = client.drawing:add("Image", {
        Visible = false
    })
}

local customignores = { cam, workspace:WaitForChild("Ignore"), workspace:WaitForChild("Terrain"), workspace:WaitForChild("Players") }
local gundrops = workspace.Ignore:WaitForChild("GunDrop")

local bullettracers = {}
local highlighted = {}
local uicolours = {}
local silentaimignore = {}
local silenttickets, silentqueue = {}, {}
local tracked, modelplayers = {}, {}

local lastpos = nil

--[[ Modules ]]--

local function fetchmodule(name)
    local success, result = pcall(sharedrequire, name)
    if not success then
        error("Failed to require " .. name .. ": " .. tostring(result))
    end
    return result
end

local modules = {
    network = fetchmodule("NetworkClient"),
    camera = fetchmodule("CameraInterface"),
    maincamera = fetchmodule("MainCameraObject"),
    character = fetchmodule("CharacterInterface"),
    characterobject = fetchmodule("CharacterObject"),
    replication = fetchmodule("ReplicationInterface"),
    weaponcontroller = fetchmodule("WeaponControllerInterface"),
    firearm = fetchmodule("FirearmObject"),
    weaponutils = fetchmodule("WeaponUtils"),
    bulletcheck = fetchmodule("BulletCheck"),
    physics = fetchmodule("PhysicsLib"),
    publicsettings = fetchmodule("PublicSettings"),
    gameclock = fetchmodule("GameClock"),
    menuscreen = fetchmodule("MenuScreenGui"),
    spotting = fetchmodule("HudSpottingInterface"),
    crosshairs = fetchmodule("HudCrosshairsInterface"),
    raycast = fetchmodule("Raycast"),
    hudstatus = fetchmodule("HudStatusInterface"),
    hudscope = fetchmodule("HudScopeInterface"),
    thirdperson = fetchmodule("ThirdPersonObject"),
    vectorlib = fetchmodule("VectorLib")
}

local function unlock(tbl)
    if isreadonly and isreadonly(tbl) then
        setreadonly(tbl, false)
    end
end

local originals = {
    send = modules.network.send,
    setsway = modules.maincamera.setSway,
    setswayspeed = modules.maincamera.setSwaySpeed,
    setsuppression = modules.maincamera.setSuppression,
    applyimpulse = modules.maincamera.applyImpulse,
    camerastep = modules.maincamera.step,
    impulsesprings = modules.firearm.impulseSprings,
    getfirerate = modules.firearm.getFirerate,
    getweaponstat = modules.firearm.getWeaponStat,
    computegunsway = modules.firearm.computeGunSway,
    computewalksway = modules.firearm.computeWalkSway,
    shoot = modules.firearm.shoot,
    updatewalkspeed = modules.characterobject.updateWalkSpeed,
    jump = modules.characterobject.jump,
    canjump = modules.characterobject.canJump,
    setstancenumber = modules.thirdperson.setStanceNumber,
    getsteadysize = modules.hudscope.getSteadySize
}

for i, v in next, originals do
    if type(v) ~= "function" then
        error("Missing original function: " .. i)
    end
end

for i, v in next, { "operateOnAllEntries", "getEntry" } do
    if type(modules.replication[v]) ~= "function" then
        error("Missing ReplicationInterface." .. v)
    end
end

local basewalkspeed = nil

--[[ Functions ]]--

local espgroups = {
    players = evov3.esp.group.new("players", {
        exclusions = { Slot1 = true, Slot2 = true },
        info = {
            equipped = function(container)
                local entry = modules.replication.getEntry(container.player)
                local weapon = entry and entry:getWeaponObject()
                return weapon and weapon.weaponName or "None"
            end
        }
    }),
    dropped = evov3.esp.group.new("items", {})
}

function espgroups.players:getplayerfromcharacter(model)
    return modelplayers[model]
end

function espgroups.players:gethealth(inst)
    local entry = modules.replication.getEntry(inst.player)
    if entry then
        local health, maxhealth = entry:getHealth()
        return math.round((health / maxhealth) * 100) / 100
    end
    return 0
end

local function getweapon()
    local controller = modules.weaponcontroller.getActiveWeaponController()
    local weapon = controller and controller:getActiveWeapon()
    if weapon and weapon:getWeaponType() == "Firearm" then
        return weapon
    end
end

local function getmaincamera()
    return modules.camera.getActiveCamera("MainCamera", true)
end

local function getenemies()
    local list = {}
    modules.replication.operateOnAllEntries(function(plr, entry)
        if entry:isAlive() and entry:isEnemy() then
            local tpo = entry:getThirdPersonObject()
            local hash = tpo and tpo:getCharacterHash()
            if hash and hash.Head and hash.Torso then
                list[#list + 1] = { player = plr, entry = entry, hash = hash }
            end
        end
    end)
    return list
end

local function getclosestpart(hash)
    local retpart, retname, dist = nil, nil, math.huge
    for i, v in next, hash do
        if typeof(v) == "Instance" and v:IsA("BasePart") then
            local pos = cam:WorldToScreenPoint(v.Position)
            local mag = Vector2.new(pos.X - mouse.X, pos.Y - mouse.Y).Magnitude
            if mag < dist then
                retpart, retname, dist = v, i, mag
            end
        end
    end
    return retpart, retname
end

local function getaimbotpart(hash)
    if library.flags.aimbotpart == "Closest Part" then
        return getclosestpart(hash)
    end
    return hash[library.flags.aimbotpart], library.flags.aimbotpart
end

local function shouldignore(part)
    return part.Name == "Window" or part.CanCollide == false or part.Transparency == 1
end

local function gettrajectory(origin, target, weapon)
    local unit, dur = modules.physics.ballisticsTrajectory(origin, Vector3.new(), modules.publicsettings.bulletAcceleration, weapon:getWeaponStat("bulletspeed"), weapon:getWeaponStat("bulletaccel") or 0, target, Vector3.new(), Vector3.new())
    if unit and dur and unit.Magnitude > 0 then
        return unit.Unit, dur
    end
end

local function checkpath(origin, target, unit, weapon)
    local velocity = unit * weapon:getWeaponStat("bulletspeed")
    local acceleration = unit * (weapon:getWeaponStat("bulletaccel") or 0) + modules.publicsettings.bulletAcceleration
    return modules.bulletcheck(origin, target, velocity, acceleration, weapon:getWeaponStat("penetrationdepth") or 0) == true
end

local getaimbottarget = LPH_JIT_ULTRA(function(weapon)
    local retinfo, dist = nil, library.flags.aimbotfov.enabled and aimbotfovcircle.Radius or math.huge
    local camera = getmaincamera()
    if camera then
        local origin = camera:getBaseCFrame().Position
        for i, v in next, getenemies() do
            local part, name = getaimbotpart(v.hash)
            if part and (origin - part.Position).Magnitude <= library.flags.aimbotrange then
                local partpos = part.Position
                local viewpos, onscreen = cam:WorldToScreenPoint(partpos)
                if onscreen and not (library.flags.aimbotwallcheck and modules.raycast.raycast(origin, partpos - origin, customignores, shouldignore) ~= nil) then
                    local unit, dur = gettrajectory(origin, partpos, weapon)
                    if unit and checkpath(origin, partpos, unit, weapon) then
                        local mag = Vector2.new(viewpos.X - mouse.X, viewpos.Y - mouse.Y).Magnitude
                        if mag < dist then
                            retinfo, dist = {
                                part = part,
                                pos = partpos,
                                unit = unit,
                                dur = dur,
                                player = v.player,
                                entry = v.entry
                            }, mag
                        end
                    end
                end
            end
        end
    end
    return retinfo
end)

local function getsilentaimpart(hash)
    if library.flags.alwaysheadshot or math.random(1, 100) <= library.flags.headshotchance then
        return hash.Head, "Head"
    elseif library.flags.silentaimpart == "Closest Part" then
        return getclosestpart(hash)
    end
    return hash[library.flags.silentaimpart], library.flags.silentaimpart
end

local function calcdamage(startpos, targetpos, partname, weapon)
    local dmg = modules.weaponutils.interpolateDamageGraph(weapon:getWeaponStat("damageGraph"), (targetpos - startpos).Magnitude) or 0
    if partname == "Head" then
        return dmg * weapon:getWeaponStat("multhead")
    elseif partname == "Torso" then
        return dmg * weapon:getWeaponStat("multtorso")
    end
    return dmg * (weapon:getWeaponStat("multlimb") or 1)
end

local function calcdamagepercent(startpos, targetpos, weapon)
    local graph = weapon:getWeaponStat("damageGraph")
    local full = modules.weaponutils.interpolateDamageGraph(graph, 0) or 0
    local current = modules.weaponutils.interpolateDamageGraph(graph, (targetpos - startpos).Magnitude) or 0
    return full > 0 and current / full or 0
end

local function getorigin(weapon)
    local origin = lastpos
    if library.flags.targetorigin == "Barrel" then
        origin = weapon:getBarrelCFrame().Position
    elseif library.flags.targetorigin == "Camera" then
        local camera = getmaincamera()
        origin = camera and camera:getBaseCFrame().Position
    end
    return origin
end

local function getoffsets(pos, flag)
    if flag.enabled then
        local offsets = { pos }
        for i = 1, library.flags.concurrentscans do
            table.insert(offsets, pos + Vector3.new(math.random(-1000, 1000), math.random(-1000, 1000), math.random(-1000, 1000)).Unit * math.random(math.floor(flag.value * 50), math.floor(flag.value * 100)) / 100)
        end
        return offsets
    end
    return { pos }
end

local function scantargets(origin, targets, weapon)
    for i = 1, #targets do
        local target = targets[i]
        if calcdamagepercent(origin, target, weapon) >= library.flags.damagecalc / 100 then
            local iswallbetween = modules.raycast.raycast(origin, target - origin, customignores, shouldignore) ~= nil
            if not (iswallbetween and library.flags.silentaimwallcheck) then
                local unit, dur = gettrajectory(origin, target, weapon)
                if unit and checkpath(origin, target, unit, weapon) then
                    return target, iswallbetween, unit, dur
                end
            end
        end
    end
end

local getsilentaimtarget = LPH_JIT_ULTRA(function(weapon)
    local retinfo, dist = nil, library.flags.silentaimfov.enabled and silentaimfovcircle.Radius or math.huge
    local baseorigin = getorigin(weapon)
    if baseorigin then
        local origins = getoffsets(baseorigin, library.flags.originscanning)
        for i, v in next, getenemies() do
            if silentaimignore[v.player] == nil then
                local part, name = getsilentaimpart(v.hash)
                if part then
                    local viewpos, onscreen = cam:WorldToScreenPoint(part.Position)
                    if onscreen or not library.flags.silentaimscreencheck then
                        local targets = getoffsets(part.Position, library.flags.targetscanning)
                        for idx = 1, #origins do
                            local origin = origins[idx]
                            local enemypos, iswallbetween, unit, dur = scantargets(origin, targets, weapon)
                            if enemypos then
                                local mag = Vector2.new(viewpos.X - mouse.X, viewpos.Y - mouse.Y).Magnitude
                                if mag < dist then
                                    retinfo, dist = {
                                        origin = origin,
                                        part = part,
                                        partname = name,
                                        pos = enemypos,
                                        unit = unit,
                                        iswallbetween = iswallbetween,
                                        dur = dur,
                                        player = v.player,
                                        entry = v.entry
                                    }, mag
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return retinfo
end)

local function shoot(weapon)
    if client.states.shooting or not weapon:isEquipped() or weapon:getMagCount() <= 0 then
        return
    end
    if weapon:isReloading() and not library.flags.interruptreload then
        return
    end
    client.states.shooting = true
    task.spawn(function()
        weapon:shoot(true)
        task.wait()
        weapon:shoot(false)
        client.states.shooting = false
    end)
end

local function marksilentticket(ticket)
    silenttickets[ticket] = true
    table.insert(silentqueue, ticket)
    if #silentqueue > 256 then
        silenttickets[table.remove(silentqueue, 1)] = nil
    end
end

local function tracepath(pos, vel)
    local part1 = Instance.new("Part", workspace.Ignore)
    part1.Anchored = true
    part1.CanCollide = false
    part1.CFrame = CFrame.new(pos)
    part1.Size = Vector3.new(0.1, 0.1, 0.1)
    part1.Transparency = 1

    local part2 = Instance.new("Part", workspace.Ignore)
    part2.Anchored = true
    part2.CanCollide = false
    part2.CFrame = CFrame.new(pos + vel)
    part2.Size = Vector3.new(0.1, 0.1, 0.1)
    part2.Transparency = 1

    local attach1 = Instance.new("Attachment", part1)
    local attach2 = Instance.new("Attachment", part2)

    local beam = Instance.new("Beam", part1)
    beam.Attachment0 = attach1
    beam.Attachment1 = attach2
    beam.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, uicolours.tracers0),
        ColorSequenceKeypoint.new(1, uicolours.tracers1)
    })
    beam.FaceCamera = true
    beam.LightEmission = 1
    beam.LightInfluence = 1
    beam.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, library.flags.tracertransparency0),
        NumberSequenceKeypoint.new(1, library.flags.tracertransparency1)
    })
    beam.Width0 = library.flags.tracerwidth0
    beam.Width1 = library.flags.tracerwidth1

    table.insert(bullettracers, beam)

    task.spawn(function()
        task.wait(library.flags.tracerduration)
        for i = 0.3, 1, 0.02 do
            task.wait(0.02)
            beam.Transparency = NumberSequence.new(i)
        end
        part1:Destroy()
        part2:Destroy()
        local idx = table.find(bullettracers, beam)
        if idx then
            table.remove(bullettracers, idx)
        end
    end)
end

local function getcrosshairimages()
    if not isfolder("Evo V3\\Crosshairs") then
        makefolder("Evo V3\\Crosshairs")
    end
    local images = {}
    local files = listfiles("Evo V3\\Crosshairs")
    for i = 1, #files do
        local filename = string.gsub(files[i], ".*\\", "")
        local ext = string.gsub(filename, ".*%.", "")
        if filename and (ext == "png" or ext == "bmp" or ext == "jpeg" or ext == "webp" or ext == "gif") then
            table.insert(images, filename)
        end
    end
    return images
end

local function rescalecrosshair()
    local location = client.services.userinputservice:GetMouseLocation()
    crosshair.xleft.From = location - Vector2.new(library.flags.crosshairradius + library.flags.crosshairseparation, 0)
    crosshair.xleft.To = location - Vector2.new(library.flags.crosshairseparation, 0)
    crosshair.xright.From = location + Vector2.new(library.flags.crosshairseparation, 0)
    crosshair.xright.To = location + Vector2.new(library.flags.crosshairradius + library.flags.crosshairseparation, 0)
    crosshair.ytop.From = location - Vector2.new(0, library.flags.crosshairradius + library.flags.crosshairseparation)
    crosshair.ytop.To = location - Vector2.new(0, library.flags.crosshairseparation)
    crosshair.ybottom.From = location + Vector2.new(0, library.flags.crosshairseparation)
    crosshair.ybottom.To = location + Vector2.new(0, library.flags.crosshairradius + library.flags.crosshairseparation)
    crosshair.image.Position = location - Vector2.new(library.flags.crosshairradius, library.flags.crosshairradius)
    crosshair.image.Size = Vector2.new(library.flags.crosshairradius * 2, library.flags.crosshairradius * 2)
    return location
end

local function getplayercolour(plr)
    return espgroups.players.settings.usecustomcolours and espgroups.players.settings.enemycolour or plr.TeamColor.Color
end

local function sethighlight(slot, plr, colour)
    local previous = highlighted[slot]
    if previous == plr then
        return
    end
    if previous and tracked[previous] then
        espgroups.players:highlight(tracked[previous].model, getplayercolour(previous))
    end
    highlighted[slot] = plr
    if plr and tracked[plr] then
        espgroups.players:highlight(tracked[plr].model, colour)
    end
end

local function highlight(plr, model)
    local item = Instance.new("Highlight", library.storage.highlights)
    item.DepthMode = library.flags.showhiddenchams and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
    item.Enabled = library.flags.chams and (library.flags.chamfriendlies or plr.Team ~= player.Team)
    item.FillColor = library.flags.showhiddenchams and uicolours.visiblechamcolour or uicolours.hiddenchamcolour
    item.FillTransparency = library.flags.chamtransparency
    item.Name = plr.Name
    item.OutlineColor = uicolours.outlinechamcolour
    item.OutlineTransparency = library.flags.outlinechamtransparency
    item.Adornee = model
    local conn; conn = model.AncestryChanged:Connect(function()
        if not model:IsDescendantOf(workspace) then
            setthreadidentity(7)
            conn:Disconnect()
            item:Destroy()
            setthreadidentity(2)
        end
    end)
end

local function trackplayer(plr, entry, tpo, model)
    local hash = tpo:getCharacterHash()
    if not hash then
        return
    end
    tracked[plr] = { model = model, entry = entry, hash = hash }
    modelplayers[model] = plr
    espgroups.players:add(model, { name = plr.Name, colour = plr.TeamColor.Color, alwaysremove = true })
    highlight(plr, model)
    local conn; conn = model.AncestryChanged:Connect(function()
        if not model:IsDescendantOf(workspace) then
            conn:Disconnect()
            modelplayers[model] = nil
            if tracked[plr] and tracked[plr].model == model then
                tracked[plr] = nil
            end
        end
    end)
end

local function updatetracked()
    modules.replication.operateOnAllEntries(function(plr, entry)
        if plr ~= player and entry:isAlive() then
            local tpo = entry:getThirdPersonObject()
            local model = tpo and tpo:getCharacterModel()
            if model and model:IsDescendantOf(workspace) and not (tracked[plr] and tracked[plr].model == model) then
                trackplayer(plr, entry, tpo, model)
            end
        end
    end)
end

local function adddrop(child)
    if child:IsA("Model") then
        task.wait(0.1)
        local root = child.PrimaryPart or child:FindFirstChild("Trigger") or child:FindFirstChildWhichIsA("BasePart", true)
        if root then
            espgroups.dropped:add(child, { name = child.Name, root = root.Name, alwaysremove = true })
        end
    end
end

--[[ Gun Mods / Stances / Third Person ]]--

local realstances = setmetatable({}, { __mode = "k" })
local firemodecache = setmetatable({}, { __mode = "k" })
local extrafiremodes = { true, 1, 2, 3 }
local stancenumbers = { Stand = 0, Crouch = 1, Prone = 2 }

local function getfirearms()
    local list = {}
    local controller = modules.weaponcontroller.getActiveWeaponController()
    local weapons = controller and controller:getWeapons()
    if weapons then
        for _, weapon in next, weapons do
            if weapon:getWeaponType() == "Firearm" then
                list[#list + 1] = weapon
            end
        end
    end
    return list
end

-- Mag Stack: _magCount / _spareCount are the real ammo counters of FirearmObject (HudStatusInterface.updateAmmo reads them through getMagCount / getSpareCount)
local function setmagstack(weapon, state)
    local magsize = originals.getweaponstat(weapon, "magsize")
    local mag, spare = weapon._magCount, weapon._spareCount
    if type(magsize) ~= "number" or type(mag) ~= "number" or type(spare) ~= "number" then
        return
    end
    local total = mag + spare
    local capacity = magsize + (originals.getweaponstat(weapon, "chamber") and 1 or 0)
    local newmag, newspare
    if state then
        if spare == 0 then
            return
        end
        newmag, newspare = total, 0
    else
        if mag <= capacity then
            return
        end
        newmag = capacity
        newspare = total - capacity
    end
    weapon._magCount, weapon._spareCount = newmag, newspare
    if weapon == getweapon() then
        modules.hudstatus.updateAmmo(weapon)
    end
end

local function stackallweapons(state)
    local list = getfirearms()
    for i = 1, #list do
        setmagstack(list[i], state)
    end
end

-- All Fire Modes: weaponData is a shared base table when the gun has no attachments, so the list is never edited in place, a cached copy is returned instead
local function getextendedfiremodes(weapon, base)
    if type(base) ~= "table" then
        return base
    end
    local data = weapon._weaponData
    local aim = weapon._activeAimStats and weapon._activeAimStats[weapon._activeAimStatIndex]
    if data.doublebarrel or data.burstcam or data.autoburst or (aim and aim.variablefirerate) then
        return base
    end
    for i = 1, #base do
        local mode = base[i]
        if mode ~= true and type(mode) ~= "number" then
            return base
        end
    end
    local cached = firemodecache[base]
    if not cached then
        cached = table.clone(base)
        for i = 1, #extrafiremodes do
            if not table.find(cached, extrafiremodes[i]) then
                table.insert(cached, extrafiremodes[i])
            end
        end
        firemodecache[base] = cached
    end
    return cached
end

local function clampfiremodes()
    local list = getfirearms()
    for i = 1, #list do
        local weapon = list[i]
        local base = originals.getweaponstat(weapon, "firemodes")
        if type(base) == "table" and type(weapon._firemodeIndex) == "number" and weapon._firemodeIndex > #base then
            weapon._firemodeIndex = 1
        end
    end
end

local statoverrides = {}

statoverrides.spread = function(weapon, value)
    local reduction = library.flags.spreadreduction or 0
    if type(value) == "number" and reduction > 0 then
        return value * (1 - reduction / 100)
    end
    return value
end
statoverrides.centerspread = statoverrides.spread

statoverrides.equiptime = function(weapon, value)
    local mult = library.flags.equiptime or 100
    if mult < 100 then
        local base = value
        if base == nil then
            base = weapon:getAnimation("equipping") and (weapon:getAnimLength("equipping") or 0.2) or 0.2
        end
        return math.max(base * mult / 100, 0.01)
    end
    return value
end

statoverrides.firemodes = function(weapon, value)
    if library.flags.allfiremodes then
        return getextendedfiremodes(weapon, value)
    end
    return value
end

-- Resolve Stances: ThirdPersonObject:setStanceNumber (0 stand, 1 crouch, 2 prone) is what the replication packet calls for every other player
local function resolvestance(real)
    local flag = library.flags.resolvestances
    if flag and flag.enabled then
        return stancenumbers[flag.selected] or real
    end
    return real
end

local function refreshstances()
    modules.replication.operateOnAllEntries(function(plr, entry)
        local tpo = entry:getThirdPersonObject()
        if tpo then
            local real = realstances[tpo]
            if real == nil then
                real = tpo:getStanceCode()
                realstances[tpo] = real
            end
            originals.setstancenumber(tpo, resolvestance(real))
        end
    end)
end

-- Third Person: a ThirdPersonObject is built for the local player with a small stand-in for the ReplicationObject (only the methods ThirdPersonObject calls on it), fed from the real local character every frame
local thirdperson = {
    object = nil,
    proxy = nil,
    charobj = nil,
    signature = nil,
    activeindex = nil,
    stance = nil,
    offsetactive = false,
    hidden = setmetatable({}, { __mode = "k" }),
    nextbuild = 0,
    nexthide = 0
}

local function camignore(part)
    return not part.CanCollide or part.Transparency == 1
end

local function getweaponsignature(controller)
    local parts = {}
    for index, object in next, controller:getWeapons() do
        parts[#parts + 1] = tostring(index) .. ":" .. tostring(object.weaponName)
    end
    table.sort(parts)
    return table.concat(parts, "|")
end

local function destroypuppet()
    local object = thirdperson.object
    thirdperson.object, thirdperson.proxy, thirdperson.charobj = nil, nil, nil
    thirdperson.signature, thirdperson.activeindex, thirdperson.stance = nil, nil, nil
    if object then
        pcall(object.Destroy, object)
    end
end

local function buildpuppet(charobj, controller, root, signature)
    local registry = {}
    for index, object in next, controller:getWeapons() do
        if type(object.weaponData) == "table" and object.weaponName then
            registry[index] = {
                weaponName = object.weaponName,
                weaponData = object.weaponData,
                weaponAttachments = object.weaponAttachments,
                weaponCamo = object.weaponCamo
            }
        end
    end
    local proxy = { _posspring = { p = root.Position }, activeindex = controller:getActiveWeaponIndex() }
    function proxy:getActiveWeaponIndex()
        return self.activeindex
    end
    function proxy:getWeaponObjects()
        return registry
    end
    function proxy:getWeaponObject(index)
        return registry[index or self.activeindex]
    end
    function proxy:isEnemy()
        return false
    end
    function proxy:getImmunity()
        return nil
    end
    local success, object = pcall(modules.thirdperson.new, player, root.Position, proxy)
    if not success or type(object) ~= "table" then
        warn("Third person: failed to build the character - " .. tostring(object))
        return false
    end
    object:setReady()
    for _, foot in next, { object._leftFoot, object._rightFoot } do
        if type(foot) == "table" then
            foot.makesound = false
        end
    end
    thirdperson.object, thirdperson.proxy, thirdperson.charobj, thirdperson.signature = object, proxy, charobj, signature
    thirdperson.activeindex, thirdperson.stance = nil, nil
    return true
end

local function syncpuppetweapon(index)
    if thirdperson.activeindex == index then
        return
    end
    thirdperson.activeindex = index
    thirdperson.proxy.activeindex = index
    local entry = thirdperson.proxy:getWeaponObject(index)
    if entry and entry.weaponData.type ~= "Grenade" then
        local object = thirdperson.object
        task.spawn(function()
            local success, err = pcall(object.equip, object, index, true)
            if not success then
                warn("Third person: equip failed - " .. tostring(err))
            end
        end)
    end
end

local function sethiddenviewmodel(state, charobj, weapon)
    local hidden = thirdperson.hidden
    if state then
        local models = {}
        if charobj then
            local left, right = charobj:getArmModels()
            models[#models + 1] = left
            models[#models + 1] = right
        end
        if weapon and weapon.getWeaponModel then
            models[#models + 1] = weapon:getWeaponModel()
        end
        for i = 1, #models do
            local model = models[i]
            if typeof(model) == "Instance" then
                local descendants = model:GetDescendants()
                for j = 1, #descendants do
                    local item = descendants[j]
                    if item:IsA("BasePart") or item:IsA("Decal") or item:IsA("Texture") then
                        if hidden[item] == nil then
                            hidden[item] = item.Transparency
                        end
                        item.Transparency = 1
                    end
                end
            end
        end
    else
        for item, original in next, hidden do
            if item.Parent then
                item.Transparency = original
            end
            hidden[item] = nil
        end
    end
end

local function stopthirdperson()
    thirdperson.offsetactive = false
    if thirdperson.object then
        destroypuppet()
    end
    if next(thirdperson.hidden) ~= nil then
        sethiddenviewmodel(false)
    end
end

local function updatethirdperson()
    local charobj = client.states.isthirdperson and modules.character.isAlive() and modules.character.getCharacterObject()
    local controller = charobj and modules.weaponcontroller.getActiveWeaponController()
    local camera = controller and getmaincamera()
    local root = camera and charobj:getRealRootPart()
    if not root then
        stopthirdperson()
        return
    end

    local weapon = controller:getActiveWeapon()
    local isfirearm = weapon ~= nil and weapon:getWeaponType() == "Firearm"
    local aiming = isfirearm and weapon:isAiming() or false
    thirdperson.offsetactive = not aiming

    local now = tick()
    if now >= thirdperson.nextbuild then
        thirdperson.nextbuild = now + 0.25
        local signature = getweaponsignature(controller)
        if thirdperson.object and (thirdperson.charobj ~= charobj or thirdperson.signature ~= signature) then
            destroypuppet()
        end
        if not thirdperson.object then
            buildpuppet(charobj, controller, root, signature)
        end
    end

    if now >= thirdperson.nexthide then
        thirdperson.nexthide = now + 0.1
        sethiddenviewmodel(thirdperson.offsetactive, charobj, weapon)
        if not thirdperson.offsetactive then
            sethiddenviewmodel(false)
        end
    end

    local object = thirdperson.object
    if not object then
        return
    end

    syncpuppetweapon(controller:getActiveWeaponIndex())

    local _, _, velocity = charobj:getWalkValues()
    if typeof(velocity) ~= "Vector3" then
        velocity = root.AssemblyLinearVelocity
    end
    if velocity.Magnitude > 200 then
        velocity = velocity.Unit * 200
    end
    local angles = camera:getAngles() * Vector3.new(1, 1, 0)
    local barrel = angles
    if isfirearm then
        barrel = Vector3.new(modules.vectorlib.toLookAnglesYX(weapon:getBarrelCFrame().LookVector))
    end

    local mode = charobj:getMovementMode()
    if mode ~= thirdperson.stance then
        thirdperson.stance = mode
        object:setStance(mode)
    end
    object:setAim(aiming)
    object:setSprint(charobj:isSprinting() == true)
    thirdperson.proxy._posspring.p = root.Position
    object:setCharacterRender(true)

    local success, err = pcall(object.step, object, true, CFrame.Angles(0, object:getBaseAngle(), 0) + root.Position, velocity, angles, barrel, velocity)
    if not success then
        warn("Third person: step failed, disabling - " .. tostring(err))
        client.states.isthirdperson = false
        stopthirdperson()
    end
end

--[[ Setup ]]--

for i, v in next, gundrops:GetChildren() do
    task.spawn(adddrop, v)
end

task.spawn(function()
    while task.wait(0.25) do
        updatetracked()
    end
end)

task.spawn(function()
    while task.wait(0.1) do
        for i, v in next, silentaimignore do
            if v >= 10 then
                silentaimignore[i] = nil
            else
                silentaimignore[i] = v + 1
            end
        end
    end
end)

task.spawn(function()
    while task.wait(0.1) do
        if library.flags.magstack and modules.character.isAlive() then
            pcall(stackallweapons, true)
        end
    end
end)

--[[ GUI ]]--

local aimassistcat = library:addcategory({ content = "Aim Assist" })
local aimbottab = aimassistcat:addtab({ content = "Aimbot" })

local aimbotmain = aimbottab:addsection({ content = "Main" })
aimbotmain:addtoggle({ content = "Enabled", flag = "aimbotenabled", callback = function(state)
    if aimbottarget and not state then
        aimbottarget = nil
        sethighlight("aimbot", nil)
    end
end })
aimbotmain:addbind({ content = "Aim Key", default = "MouseButton2", flag = "aimkey", onchanged = function()
    client.states.isaimkeydown = false
end })
aimbotmain:addtoggle({ content = "Ignore Key", flag = "ignorekey" })
aimbotmain:addtoggle({ content = "Wall Check", flag = "aimbotwallcheck" })
aimbotmain:addtogglepicker({ content = "Highlight Target", flag = "aimbothighlight", default = Color3.fromRGB(230, 33, 237), onstatechanged = function(state)
    if not state then
        sethighlight("aimbot", nil)
    end
end, oncolourchanged = function(colour)
    uicolours.aimbothighlight = colour
    local plr = highlighted.aimbot
    if plr and tracked[plr] then
        espgroups.players:highlight(tracked[plr].model, colour)
    end
end })
aimbotmain:adddropdown({ content = "Aim Part", flag = "aimbotpart", default = "Torso", items = { "Head", "Torso", "Closest Part" } })
aimbotmain:addslider({ content = "Smoothness", min = 1, max = 25, flag = "smoothness" })

local precision = aimbottab:addsection({ content = "Precision", right = true })
precision:addtoggle({ content = "Drop Compensation", flag = "compensatedrop" })
precision:addtoggle({ content = "Movement Prediction", flag = "predictmovement" })
precision:addslider({ content = "Max Range", max = 1500, default = 1500, flag = "aimbotrange" })

local aimbotfov = aimbottab:addsection({ content = "FOV", right = true })
aimbotfov:addtoggleslider({ content = "Value", max = 800, default = 100, flag = "aimbotfov" })
aimbotfov:addtoggle({ content = "Dynamic", flag = "aimbotfovdynamic" })
aimbotfov:addtoggle({ content = "Visible", flag = "aimbotfovvis", callback = function(state)
    aimbotfovcircle.Visible = state
end })
aimbotfov:addtoggle({ content = "Filled", flag = "aimbotfovfill", callback = function(state)
    aimbotfovcircle.Filled = state
end })
aimbotfov:addpicker({ content = "Colour", flag = "aimbotfovcolour", default = Color3.fromRGB(230, 33, 237), callback = function(colour)
    aimbotfovcircle.Color = colour
end })
aimbotfov:addslider({ content = "Transparency", max = 1, float = 0.01, flag = "aimbotfovtrans", callback = function(value)
    aimbotfovcircle.Transparency = 1 - value
end })

local silentaimtab = aimassistcat:addtab({ content = "Silent Aim" })

local silentmain = silentaimtab:addsection({ content = "Main" })
silentmain:addtoggle({ content = "Enabled", flag = "silentaimenabled", callback = function(state)
    if silentaimtarget and not state then
        silentaimtarget = nil
        sethighlight("silentaim", nil)
    end
end })
silentmain:addtoggle({ content = "On Screen Check", flag = "silentaimscreencheck" })
silentmain:addtoggle({ content = "Wall Check", flag = "silentaimwallcheck" })
silentmain:addtoggle({ content = "Conserve Ammo", flag = "conserveammo" })
silentmain:addtogglepicker({ content = "Highlight Target", flag = "silentaimhighlight", default = Color3.fromRGB(45, 180, 45), onstatechanged = function(state)
    if not state then
        sethighlight("silentaim", nil)
    end
end, oncolourchanged = function(colour)
    uicolours.silentaimhighlight = colour
    local plr = highlighted.silentaim
    if plr and tracked[plr] then
        espgroups.players:highlight(tracked[plr].model, colour)
    end
end })
silentmain:adddropdown({ content = "Aim Part", flag = "silentaimpart", default = "Torso", items = { "Head", "Torso", "Closest Part" } })

local silentprecision = silentaimtab:addsection({ content = "Precision", right = true })
silentprecision:addslider({ content = "Hit Chance", default = 100, flag = "hitchance" })
silentprecision:addslider({ content = "Headshot Chance", flag = "headshotchance" })
silentprecision:addslider({ content = "Minimum Damage Dropoff", flag = "damagecalc" })
silentprecision:adddropdown({ content = "Targeting Origin", flag = "targetorigin", default = "Server Position", items = { "Barrel", "Camera", "Server Position" } })

local hitscanning = silentaimtab:addsection({ content = "Hit Scanning" })
hitscanning:addtoggleslider({ content = "Origin Scanning", min = 1, max = 10, float = 0.1, flag = "originscanning" })
hitscanning:addtoggleslider({ content = "Target Scanning", min = 1, max = 5, float = 0.1, flag = "targetscanning" })
hitscanning:addslider({ content = "Concurrent Scans [Lowers FPS]", min = 1, max = 10, flag = "concurrentscans" })

local silentaimfov = silentaimtab:addsection({ content = "FOV", right = true })
silentaimfov:addtoggleslider({ content = "Value", max = 1000, default = 100, flag = "silentaimfov" })
silentaimfov:addtoggle({ content = "Dynamic", flag = "silentaimfovdynamic" })
silentaimfov:addtoggle({ content = "Visible", flag = "silentaimfovvis", callback = function(state)
    silentaimfovcircle.Visible = state
end })
silentaimfov:addtoggle({ content = "Filled", flag = "silentaimfovfill", callback = function(state)
    silentaimfovcircle.Filled = state
end })
silentaimfov:addpicker({ content = "Colour", flag = "silentaimfovcolour", default = Color3.fromRGB(45, 180, 45), callback = function(colour)
    silentaimfovcircle.Color = colour
end })
silentaimfov:addslider({ content = "Transparency", max = 1, float = 0.01, flag = "silentaimfovtrans", callback = function(value)
    silentaimfovcircle.Transparency = 1 - value
end })

local aimassistother = aimassistcat:addtab({ content = "Other" })
local autofiring = aimassistother:addsection({ content = "Auto Firing" })
autofiring:addtoggledropdown({ content = "Fire Mode", flag = "autofire", items = { "Triggerbot", "Auto Shoot", "Auto Wallbang" } })
autofiring:addtoggle({ content = "Interrupt Reloading", flag = "interruptreload" })

local visualscat = library:addcategory({ content = "Visuals" })
local esptab = visualscat:addtab({ content = "Player ESP" })

local espmain = esptab:addsection({ content = "Main" })
espmain:addtoggle({ content = "Master Switch", flag = "espenabled", callback = function(state)
    espgroups.players.settings.enabled = state
end })
espmain:addtoggle({ content = "Show Names", flag = "espnames", callback = function(state)
    espgroups.players.settings.names = state
end })
espmain:addtoggle({ content = "Show Boxes", flag = "espboxes", callback = function(state)
    espgroups.players.settings.boxes = state
end })
espmain:addtoggle({ content = "Show Skeletons", flag = "espskeletons", callback = function(state)
    espgroups.players.settings.skeletons = state
end })
espmain:addtoggle({ content = "Show Health Bars", flag = "espbars", callback = function(state)
    espgroups.players.settings.bars = state
end })
espmain:addtoggle({ content = "Show Distances", flag = "espdistances", callback = function(state)
    espgroups.players.settings.distances = state
end })
espmain:addtoggle({ content = "Show Equipped", flag = "espequipped", callback = function(state)
    espgroups.players.settings.equipped = state
end })
espmain:addtoggle({ content = "Show Tracers", flag = "esptracers", callback = function(state)
    espgroups.players.settings.tracers = state
end })
espmain:addtoggle({ content = "Show Offscreen Arrows", flag = "esparrows", callback = function(state)
    espgroups.players.settings.offscreenarrows = state
end })

local espsettings = esptab:addsection({ content = "Settings", right = true })
espsettings:addtoggle({ content = "Show Teammates", flag = "espteam", callback = function(state)
    espgroups.players.settings.teammates = state
end })
espsettings:addtoggle({ content = "Include Weapons In Boxes", flag = "espscandescendants", callback = function(state)
    espgroups.players.settings.scandescendants = state
end })
espsettings:addtoggle({ content = "Use Display Names", flag = "espdisplay", callback = function(state)
    espgroups.players:updatenames(state)
end })
espsettings:addslider({ content = "Thickness", min = 1, max = 10, default = 1, flag = "espthickness", callback = function(value)
    espgroups.players:updatethickness(value)
end })
espsettings:addslider({ content = "Text Size", min = 8, max = 32, default = 14, flag = "espsize", callback = function(value)
    espgroups.players:updatetextsize(value)
end })

if Drawing.Fonts then
    espsettings:adddropdown({ content = "Font", flag = "espfont", items = evov3.utils:keytoarray(Drawing.Fonts), default = "System", callback = function(value)
        espgroups.players:updatefont(Drawing.Fonts[value])
    end })
end

local esparrows = esptab:addsection({ content = "Arrows", right = true })
esparrows:addslider({ content = "Arrow Height", min = 1, max = 50, default = 18, flag = "arrowheight", callback = function(value)
    espgroups.players.settings.arrowheight = value
end })
esparrows:addslider({ content = "Arrow Width", min = 8, max = 50, default = 12, flag = "arrowwidth", callback = function(value)
    espgroups.players.settings.arrowwidth = value
end })
esparrows:addslider({ content = "Arrow Center Offset", min = 0, max = 250, default = 120, flag = "arrowoffset", callback = function(value)
    espgroups.players.settings.arrowoffset = value
end })

local espcolours = esptab:addsection({ content = "Colours" })
espcolours:addtoggle({ content = "Custom Colours", flag = "espcolours", callback = function(state)
    espgroups.players:togglecustomcolours(state)
end })
espcolours:addpicker({ content = "Friendly Colour", flag = "espfriendlycolour", default = espgroups.players.settings.friendlycolour, callback = function(colour)
    espgroups.players:updatecustomcolour(colour, true)
end })
espcolours:addpicker({ content = "Enemy Colour", flag = "espenemycolour", default = espgroups.players.settings.enemycolour, callback = function(colour)
    espgroups.players:updatecustomcolour(colour, false)
end })

local itemesptab = visualscat:addtab({ content = "Item ESP" })
local dropsettings = itemesptab:addsection({ content = "Dropped Guns" })
dropsettings:addtoggle({ content = "Master Switch", flag = "droppedenabled", callback = function(state)
    espgroups.dropped.settings.enabled = state
end })
dropsettings:addtoggle({ content = "Show Names", flag = "droppednames", callback = function(state)
    espgroups.dropped.settings.names = state
end })
dropsettings:addtoggle({ content = "Show Distances", flag = "droppeddistances", callback = function(state)
    espgroups.dropped.settings.distances = state
end })
dropsettings:addpicker({ content = "Colour", flag = "droppedcolour", default = Color3.new(1, 1, 1), callback = function(colour)
    espgroups.dropped:updatecustomcolour(colour)
end })

local chamstab = visualscat:addtab({ content = "Chams" })
local chamsmain = chamstab:addsection({ content = "Main" })
chamsmain:addtoggle({ content = "Enabled", flag = "chams", callback = function(state)
    local items = library.storage.highlights:GetChildren()
    for i = 1, #items do
        local v = items[i]
        local plr = client.services.players:FindFirstChild(v.Name)
        v.Enabled = state and plr ~= nil and (library.flags.chamfriendlies or plr.Team ~= player.Team)
    end
end })
chamsmain:addtoggle({ content = "Show Teammates", flag = "chamfriendlies", callback = function(state)
    local items = library.storage.highlights:GetChildren()
    for i = 1, #items do
        local v = items[i]
        local plr = client.services.players:FindFirstChild(v.Name)
        v.Enabled = library.flags.chams and plr ~= nil and (state or plr.Team ~= player.Team)
    end
end })
chamsmain:addtoggle({ content = "Show Hidden", flag = "showhiddenchams", callback = function(state)
    local items = library.storage.highlights:GetChildren()
    for i = 1, #items do
        local v = items[i]
        v.DepthMode = state and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
        if state == false then
            v.FillColor = uicolours.visiblechamcolour
        end
    end
end })
chamsmain:adddropdown({ content = "Visibility Check Part", flag = "chamvisiblecheck", items = { "Head", "Torso" }, default = "Torso" })

local chamsfill = chamstab:addsection({ content = "Fill Settings", right = true })
chamsfill:addpicker({ content = "Hidden Colour", flag = "hiddenchamcolour", default = Color3.new(1, 0, 0), callback = function(colour)
    uicolours.hiddenchamcolour = colour
end })
chamsfill:addpicker({ content = "Visible Colour", flag = "visiblechamcolour", default = Color3.new(0, 1, 0), callback = function(colour)
    uicolours.visiblechamcolour = colour
end })
chamsfill:addslider({ content = "Transparency", flag = "chamtransparency", max = 1, float = 0.01, callback = function(value)
    local items = library.storage.highlights:GetChildren()
    for i = 1, #items do
        items[i].FillTransparency = value
    end
end })

local chamsoutline = chamstab:addsection({ content = "Outline Settings", right = true })
chamsoutline:addpicker({ content = "Colour", flag = "outlinechamcolour", default = Color3.new(), callback = function(colour)
    uicolours.outlinechamcolour = colour
end })
chamsoutline:addslider({ content = "Transparency", flag = "outlinechamtransparency", max = 1, float = 0.01, callback = function(value)
    local items = library.storage.highlights:GetChildren()
    for i = 1, #items do
        items[i].OutlineTransparency = value
    end
end })

local cameravisualstab = visualscat:addtab({ content = "Camera" })
local cammods = cameravisualstab:addsection({ content = "Main" })
cammods:addtoggle({ content = "No Camera Sway", flag = "nosway" })
cammods:addtoggle({ content = "No Camera Shake", flag = "nocamshake" })

local tracerstab = visualscat:addtab({ content = "Bullet Tracers" })
local tracers = tracerstab:addsection({ content = "Main" })
tracers:addtoggle({ content = "Enabled", flag = "bullettracers" })
tracers:addslider({ content = "Duration", flag = "tracerduration", max = 10, float = 0.05, default = 1.5 })

local tracercolour = tracerstab:addsection({ content = "Colour", right = true })
tracercolour:addpicker({ content = "Start Colour", flag = "tracercolour0", default = Color3.new(1, 0, 0), callback = function(colour)
    uicolours.tracers0 = colour
    for i = 1, #bullettracers do
        bullettracers[i].Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, colour),
            ColorSequenceKeypoint.new(1, uicolours.tracers1)
        })
    end
end })
tracercolour:addpicker({ content = "End Colour", flag = "tracercolour1", default = Color3.new(1, 0, 0), callback = function(colour)
    uicolours.tracers1 = colour
    for i = 1, #bullettracers do
        bullettracers[i].Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, uicolours.tracers0),
            ColorSequenceKeypoint.new(1, colour)
        })
    end
end })

local tracerwidth = tracerstab:addsection({ content = "Width", right = true })
tracerwidth:addslider({ content = "Start Width", flag = "tracerwidth0", max = 2.5, float = 0.01, default = 0.15, callback = function(value)
    for i = 1, #bullettracers do
        bullettracers[i].Width0 = value
    end
end })
tracerwidth:addslider({ content = "End Width", flag = "tracerwidth1", max = 2.5, float = 0.01, default = 0.15, callback = function(value)
    for i = 1, #bullettracers do
        bullettracers[i].Width1 = value
    end
end })

local tracertransparency = tracerstab:addsection({ content = "Transparency", right = true })
tracertransparency:addslider({ content = "Start Transparency", flag = "tracertransparency0", max = 1, float = 0.01, default = 0.3, callback = function(value)
    for i = 1, #bullettracers do
        bullettracers[i].Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, value),
            NumberSequenceKeypoint.new(1, library.flags.tracertransparency1)
        })
    end
end })
tracertransparency:addslider({ content = "End Transparency", flag = "tracertransparency1", max = 1, float = 0.01, default = 0.3, callback = function(value)
    for i = 1, #bullettracers do
        bullettracers[i].Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, library.flags.tracertransparency0),
            NumberSequenceKeypoint.new(1, value)
        })
    end
end })

local visualcosmeticstab = visualscat:addtab({ content = "Cosmetics" })
local crosshairs = visualcosmeticstab:addsection({ content = "Crosshair" })
crosshairs:addtogglepicker({ content = "Enabled", flag = "crosshairenabled", default = Color3.new(1, 0, 0), onstatechanged = function(state)
    crosshair.xleft.Visible = state and not library.flags.crosshairimage.enabled
    crosshair.xright.Visible = state and not library.flags.crosshairimage.enabled
    crosshair.ytop.Visible = state and not library.flags.crosshairimage.enabled
    crosshair.ybottom.Visible = state and not library.flags.crosshairimage.enabled
    crosshair.image.Visible = state and library.flags.crosshairimage.enabled
end, oncolourchanged = function(colour)
    crosshair.xleft.Color = colour
    crosshair.xright.Color = colour
    crosshair.ytop.Color = colour
    crosshair.ybottom.Color = colour
end })
crosshairs:addslider({ content = "Radius", min = 10, flag = "crosshairradius", callback = rescalecrosshair })
crosshairs:addslider({ content = "Separation", flag = "crosshairseparation", callback = rescalecrosshair })
crosshairs:addslider({ content = "Thickness", min = 1, max = 10, flag = "crosshairthickness", callback = function(value)
    crosshair.xleft.Thickness = value
    crosshair.xright.Thickness = value
    crosshair.ytop.Thickness = value
    crosshair.ybottom.Thickness = value
end })
crosshairs:addslider({ content = "Transparency", max = 1, float = 0.01, flag = "crosshairtransparency", callback = function(value)
    crosshair.xleft.Transparency = 1 - value
    crosshair.xright.Transparency = 1 - value
    crosshair.ytop.Transparency = 1 - value
    crosshair.ybottom.Transparency = 1 - value
    crosshair.image.Transparency = 1 - value
end })
crosshairs:addtoggledropdown({ content = "Crosshair Image", flag = "crosshairimage", items = getcrosshairimages(), onstatechanged = function(state)
    crosshair.xleft.Visible = library.flags.crosshairenabled.enabled and not state
    crosshair.xright.Visible = library.flags.crosshairenabled.enabled and not state
    crosshair.ytop.Visible = library.flags.crosshairenabled.enabled and not state
    crosshair.ybottom.Visible = library.flags.crosshairenabled.enabled and not state
    crosshair.image.Visible = library.flags.crosshairenabled.enabled and state
end, onvaluechanged = function(value)
    crosshair.image.Data = readfile("Evo V3\\Crosshairs\\" .. value)
end })

local reticles = visualcosmeticstab:addsection({ content = "Reticles", right = true })
reticles:addtoggle({ content = "No Crosshair", flag = "nocrosshair", callback = function(state)
    if state then
        modules.crosshairs.disable()
    else
        modules.crosshairs.enable()
    end
end })

local weaponscat = library:addcategory({ content = "Weapons" })
local guntab = weaponscat:addtab({ content = "Guns" })

local gunmods = guntab:addsection({ content = "Gun Mods" })
gunmods:addtoggle({ content = "Always Headshot", flag = "alwaysheadshot" })
gunmods:addtoggle({ content = "No Suppression", flag = "nosuppression" })
gunmods:addtoggle({ content = "Mag Stack", flag = "magstack", callback = function(state)
    if not state and modules.character.isAlive() then
        pcall(stackallweapons, false)
    end
end })
gunmods:addtoggle({ content = "All Fire Modes", flag = "allfiremodes", callback = function(state)
    if not state then
        pcall(clampfiremodes)
    end
end })
gunmods:addtoggle({ content = "Run And Gun", flag = "runandgun" })
gunmods:addtoggle({ content = "No Gun Sway", flag = "nogunsway" })
gunmods:addtoggle({ content = "No Gun Bob", flag = "nogunbob" })
gunmods:addtoggle({ content = "No Steady Scope Limit", flag = "nosteadylimit" })
gunmods:addslider({ content = "Equip Time", default = 100, flag = "equiptime" })

local recoil = guntab:addsection({ content = "Recoil", right = true })
recoil:addslider({ content = "Recoil Reduction", flag = "recoilreduction" })

local spread = guntab:addsection({ content = "Spread", right = true })
spread:addslider({ content = "Spread Reduction", flag = "spreadreduction" })

local firerate = guntab:addsection({ content = "Rapid Fire", right = true })
firerate:addtoggle({ content = "Enabled", flag = "rapidfire" })
firerate:addtoggle({ content = "Add To Default Rate", flag = "firerateadditive" })
firerate:addslider({ content = "Value", min = 1, max = 2500, default = 600, flag = "firerate" })

local playercat = library:addcategory({ content = "Players" })
local charactertab = playercat:addtab({ content = "Character" })

local charvalues = charactertab:addsection({ content = "Values" })
charvalues:addtoggleslider({ content = "WalkSpeed", flag = "walkspeed", min = 16, max = 36, onstatechanged = function(state)
    local charobj = modules.character.getCharacterObject()
    if charobj then
        if not state and basewalkspeed then
            charobj._baseWalkSpeed = basewalkspeed
        end
        charobj:updateWalkSpeed()
    end
end, onvaluechanged = function(value)
    local charobj = modules.character.getCharacterObject()
    if charobj and library.flags.walkspeed.enabled then
        charobj:updateWalkSpeed()
    end
end })
charvalues:addtoggleslider({ content = "Jump Height", flag = "jumpheight", min = 1, max = 50 })

local movement = charactertab:addsection({ content = "Movement", right = true })
movement:addtoggle({ content = "No Jump Cooldown", flag = "nojumpcooldown" })
movement:addslider({ content = "Fall Damage Reduction", flag = "falldamage" })

local thirdpersonsection = charactertab:addsection({ content = "Third Person" })
thirdpersonsection:addbind({ content = "Enabled", flag = "thirdpersonbind", onkeydown = function()
    client.states.isthirdperson = not client.states.isthirdperson
end })
thirdpersonsection:addslider({ content = "Distance", min = 1, max = 30, default = 8, float = 0.5, flag = "thirdpersondistance" })
thirdpersonsection:addslider({ content = "Side Offset", min = -10, max = 10, default = 0, float = 0.5, flag = "thirdpersonx" })
thirdpersonsection:addslider({ content = "Height Offset", min = -10, max = 10, default = 1, float = 0.5, flag = "thirdpersony" })

local playermods = charactertab:addsection({ content = "Other", right = true })
playermods:addtoggle({ content = "Auto Deploy", flag = "autodeploy", callback = function(state)
    if state then
        local debounce = false
        client.maids.deploy:givetask(client.services.runservice.Heartbeat:Connect(function()
            if modules.menuscreen.isEnabled() and not modules.character.isAlive() and debounce == false then
                debounce = true
                pcall(modules.character.spawn)
                task.wait(1)
                debounce = false
            end
        end))
    else
        client.maids.deploy:dispose()
    end
end })
playermods:addtoggle({ content = "Auto Spot Players", flag = "autospot", callback = function(state)
    if state then
        local last = 0
        client.maids.spot:givetask(client.services.runservice.Heartbeat:Connect(function()
            if tick() - last >= 0.5 and modules.character.isAlive() then
                last = tick()
                modules.spotting.spot()
            end
        end))
    else
        client.maids.spot:dispose()
    end
end })

local otherplayers = playercat:addtab({ content = "Other Players" })
local resolver = otherplayers:addsection({ content = "Resolve Stances" })
resolver:addtoggledropdown({ content = "Enabled", flag = "resolvestances", items = { "Stand", "Crouch", "Prone" }, default = "Stand", onstatechanged = function(state)
    refreshstances()
end, onvaluechanged = function(selected)
    refreshstances()
end })

--[[ Hooks ]]--

modules.network.send = newcclosure(function(self, key, ...)
    local args = { ... }
    local count = select("#", ...)
    if key == "newbullets" then
        local data = args[2]
        if type(data) == "table" and type(data.bullets) == "table" then
            local target = silentaimtarget
            if target and math.random(1, 100) <= library.flags.hitchance then
                local weapon = getweapon()
                if weapon and library.flags.conserveammo then
                    local health = target.entry:getHealth()
                    if calcdamage(target.origin, target.pos, target.partname, weapon) >= health then
                        silentaimignore[target.player] = 0
                    end
                end
                data.firepos = target.origin
                data.camerapos = lastpos or data.camerapos
                local tickets = {}
                for i = 1, #data.bullets do
                    local bullet = data.bullets[i]
                    bullet[1] = target.unit
                    tickets[i] = bullet[2]
                    marksilentticket(bullet[2])
                end
                if library.flags.bullettracers then
                    tracepath(target.origin, target.unit * 500)
                end
                originals.send(self, key, unpack(args, 1, count))
                local uniqueid = args[1]
                task.delay(target.dur, function()
                    for i = 1, #tickets do
                        originals.send(modules.network, "bullethit", uniqueid, target.player, target.pos, target.partname, tickets[i], modules.gameclock.getTime())
                    end
                end)
                return
            elseif library.flags.bullettracers then
                for i = 1, #data.bullets do
                    tracepath(data.firepos, data.bullets[i][1] * 500)
                end
            end
        end
    elseif key == "bullethit" then
        if silenttickets[args[5]] then
            return
        elseif library.flags.alwaysheadshot then
            args[4] = "Head"
        end
    elseif key == "repupdate" then
        if typeof(args[1]) == "Vector3" then
            lastpos = args[1]
        end
    elseif key == "falldamage" then
        if library.flags.falldamage == 100 then
            return
        end
        args[1] = math.max(args[1] * (1 - library.flags.falldamage / 100), 16.001)
    end
    return originals.send(self, key, unpack(args, 1, count))
end)

unlock(modules.maincamera)
modules.maincamera.setSway = newcclosure(function(self, ...)
    if library.flags.nosway or (aimbottarget and (client.states.isaimkeydown or library.flags.ignorekey)) then
        return originals.setsway(self, 0)
    end
    return originals.setsway(self, ...)
end)

modules.maincamera.setSwaySpeed = newcclosure(function(self, ...)
    if library.flags.nosway or (aimbottarget and (client.states.isaimkeydown or library.flags.ignorekey)) then
        return originals.setswayspeed(self, 0)
    end
    return originals.setswayspeed(self, ...)
end)

modules.maincamera.setSuppression = newcclosure(function(self, ...)
    if library.flags.nosuppression then
        return originals.setsuppression(self, 0)
    end
    return originals.setsuppression(self, ...)
end)

modules.maincamera.applyImpulse = newcclosure(function(self, ...)
    if library.flags.nocamshake then
        return
    end
    return originals.applyimpulse(self, ...)
end)

-- Third person camera: MainCameraObject.step writes the final CFrame to the camera, so the offset is applied right after it
modules.maincamera.step = newcclosure(function(self, ...)
    originals.camerastep(self, ...)
    if thirdperson.offsetactive then
        local base = cam.CFrame
        local direction = base:VectorToWorldSpace(Vector3.new(library.flags.thirdpersonx, library.flags.thirdpersony, library.flags.thirdpersondistance))
        local length = direction.Magnitude
        if length > 0.001 then
            local unit = direction.Unit
            local hit = modules.raycast.raycast(base.Position, unit * (length + 0.3), customignores, camignore, false)
            local distance = length
            if hit then
                distance = math.clamp(hit.Distance - 0.3, 0.3, length)
            end
            cam.CFrame = base + unit * distance
        end
    end
end)

unlock(modules.firearm)
modules.firearm.impulseSprings = newcclosure(function(self, ...)
    local reduction = library.flags.recoilreduction
    if reduction > 0 then
        local stability = self._firemodeStability
        self._firemodeStability = 1 - (1 - stability) * (1 - reduction / 100)
        local success, err = pcall(originals.impulsesprings, self, ...)
        self._firemodeStability = stability
        if not success then
            error(err, 0)
        end
        return
    end
    return originals.impulsesprings(self, ...)
end)

modules.firearm.getWeaponStat = newcclosure(function(self, stat)
    local value = originals.getweaponstat(self, stat)
    local override = statoverrides[stat]
    if override then
        return override(self, value)
    end
    return value
end)

modules.firearm.getFirerate = newcclosure(function(self, ...)
    local rate = originals.getfirerate(self, ...)
    if library.flags.rapidfire and type(rate) == "number" then
        return library.flags.firerateadditive and rate + library.flags.firerate or library.flags.firerate
    end
    return rate
end)

modules.firearm.computeGunSway = newcclosure(function(self, ...)
    if library.flags.nogunsway then
        return CFrame.identity
    end
    return originals.computegunsway(self, ...)
end)

modules.firearm.computeWalkSway = newcclosure(function(self, ...)
    if library.flags.nogunbob then
        return CFrame.identity
    end
    return originals.computewalksway(self, ...)
end)

-- FirearmObject.shoot(true) calls characterObject:setSprint(false); an instance-level override on the character object makes that one call a no-op
local function nosprintcancel() end
modules.firearm.shoot = newcclosure(function(self, state, ...)
    if state and library.flags.runandgun and self._characterObject then
        local charobj = self._characterObject
        rawset(charobj, "setSprint", nosprintcancel)
        local results = table.pack(pcall(originals.shoot, self, state, ...))
        rawset(charobj, "setSprint", nil)
        if not results[1] then
            error(results[2], 0)
        end
        return table.unpack(results, 2, results.n)
    end
    return originals.shoot(self, state, ...)
end)

unlock(modules.hudscope)
modules.hudscope.getSteadySize = newcclosure(function(...)
    if library.flags.nosteadylimit then
        return 0
    end
    return originals.getsteadysize(...)
end)

unlock(modules.thirdperson)
modules.thirdperson.setStanceNumber = newcclosure(function(self, number, ...)
    realstances[self] = number
    return originals.setstancenumber(self, resolvestance(number), ...)
end)

unlock(modules.characterobject)
modules.characterobject.updateWalkSpeed = newcclosure(function(self, ...)
    if library.flags.walkspeed.enabled then
        if basewalkspeed == nil then
            basewalkspeed = self._baseWalkSpeed
        end
        self._baseWalkSpeed = library.flags.walkspeed.value
    else
        basewalkspeed = self._baseWalkSpeed
    end
    return originals.updatewalkspeed(self, ...)
end)

modules.characterobject.jump = newcclosure(function(self, height, ...)
    if library.flags.jumpheight.enabled then
        height = library.flags.jumpheight.value
    end
    return originals.jump(self, height, ...)
end)

modules.characterobject.canJump = newcclosure(function(self, ...)
    if library.flags.nojumpcooldown then
        self._lastJumpTime = 0
        self._lastLandTime = 0
    end
    return originals.canjump(self, ...)
end)

--[[ Connections ]]--

client.services.players.PlayerRemoving:Connect(function(plr)
    silentaimignore[plr] = nil
    if tracked[plr] then
        modelplayers[tracked[plr].model] = nil
        tracked[plr] = nil
    end
    for slot, target in next, highlighted do
        if target == plr then
            highlighted[slot] = nil
        end
    end
end)

mouse.Move:Connect(function()
    local location = rescalecrosshair()
    aimbotfovcircle.Position = location
    silentaimfovcircle.Position = location
end)

gundrops.ChildAdded:Connect(function(child)
    adddrop(child)
end)

client.services.userinputservice.InputBegan:Connect(function(input, isrbx)
    if not isrbx then
        if input.UserInputType.Name == library.flags.aimkey or input.KeyCode.Name == library.flags.aimkey then
            client.states.isaimkeydown = true
        end
    end
end)

client.services.userinputservice.InputEnded:Connect(function(input, isrbx)
    if not isrbx then
        if input.UserInputType.Name == library.flags.aimkey or input.KeyCode.Name == library.flags.aimkey then
            client.states.isaimkeydown = false
        end
    end
end)

client.services.runservice:BindToRenderStep("xxxx", Enum.RenderPriority.Camera.Value + 2, LPH_JIT_ULTRA(function()
    if library.flags.chams and library.flags.showhiddenchams then
        local origin = cam.CFrame.Position
        local items = library.storage.highlights:GetChildren()
        for i = 1, #items do
            local v = items[i]
            local plr = client.services.players:FindFirstChild(v.Name)
            local info = plr and tracked[plr]
            local part = info and info.hash[library.flags.chamvisiblecheck]
            if part then
                v.FillColor = workspace:FindPartOnRayWithIgnoreList(Ray.new(origin, part.Position - origin), { cam, workspace.Terrain, workspace.Ignore, workspace.Players }, false, true) == nil and uicolours.visiblechamcolour or uicolours.hiddenchamcolour
            end
        end
    end
end))

client.services.runservice:BindToRenderStep("xxxxx", Enum.RenderPriority.Camera.Value + 1, LPH_JIT_ULTRA(function()
    aimbotfovcircle.Radius = library.flags.aimbotfov.value * (library.flags.aimbotfovdynamic and (80 / cam.FieldOfView) or 1)
    silentaimfovcircle.Radius = library.flags.silentaimfov.value * (library.flags.silentaimfovdynamic and (80 / cam.FieldOfView) or 1)
    local weapon = modules.character.isAlive() and getweapon()
    if not weapon then
        aimbottarget, silentaimtarget = nil, nil
        sethighlight("aimbot", nil)
        sethighlight("silentaim", nil)
        return
    end
    local hasshot = false
    if lastpos and library.flags.silentaimenabled then
        silentaimtarget = getsilentaimtarget(weapon)
        if silentaimtarget then
            if library.flags.autofire.enabled and (library.flags.autofire.selected == "Auto Wallbang" or (library.flags.autofire.selected == "Auto Shoot" and not silentaimtarget.iswallbetween)) then
                hasshot = true
                shoot(weapon)
            end
            if library.flags.silentaimhighlight.enabled then
                sethighlight("silentaim", silentaimtarget.player, uicolours.silentaimhighlight)
            end
        else
            sethighlight("silentaim", nil)
        end
    else
        silentaimtarget = nil
    end
    if library.flags.aimbotenabled then
        aimbottarget = getaimbottarget(weapon)
        if aimbottarget then
            if client.states.isaimkeydown or library.flags.ignorekey then
                local camera = getmaincamera()
                if camera then
                    local origin = camera:getBaseCFrame().Position
                    local pos = aimbottarget.pos
                    local unit = aimbottarget.unit
                    if library.flags.predictmovement then
                        local spring = aimbottarget.entry._posspring
                        if spring and typeof(spring.v) == "Vector3" then
                            local predicted = pos + spring.v * aimbottarget.dur
                            local punit = gettrajectory(origin, predicted, weapon)
                            if punit then
                                pos, unit = predicted, punit
                            end
                        end
                    end
                    local direction = library.flags.compensatedrop and unit or (pos - origin).Unit
                    local look = camera:getLookVector()
                    local blended = look:Lerp(direction, 1 / library.flags.smoothness)
                    if blended.Magnitude > 0.001 then
                        camera:setLookVector(blended.Unit)
                    end
                end
            end
            if library.flags.aimbothighlight.enabled then
                sethighlight("aimbot", aimbottarget.player, uicolours.aimbothighlight)
            end
        else
            sethighlight("aimbot", nil)
        end
    else
        aimbottarget = nil
    end
    if hasshot == false and library.flags.autofire.enabled and library.flags.autofire.selected == "Triggerbot" then
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = { cam, workspace.Terrain, workspace.Ignore }
        local result = workspace:Raycast(cam.CFrame.Position, cam.CFrame.LookVector * 1000, params)
        local model = result and result.Instance:FindFirstAncestorOfClass("Model")
        local plr = model and modelplayers[model]
        if plr and tracked[plr] and tracked[plr].entry:isEnemy() then
            shoot(weapon)
        end
    end
end))

client.services.runservice:BindToRenderStep("xxxxxx", Enum.RenderPriority.Camera.Value + 4, function()
    updatethirdperson()
end)

--[[ End ]]--

updatetracked()

library:addsettings()
print(string.format("Evo V3 Loaded! Time Taken: %dms", math.round((tick() - initstamp) * 1000)))

]==]);
