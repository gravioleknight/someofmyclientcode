--[[this is the local client script this actually need 1 more script
 for the server-side to store data correctly, but this should be work even there is an error

v.2 this is the revision from hiddendevs staff which can be read below [by Dottik]
	✦ The provided example lacks proper comments explaining how the code works.
	✦ The provided example lacks sufficient complexity.
	✦ Too little API usage.
	✦ Too much nesting; reduce your nesting levels.
	✦ Unnecessary runtime creation for instances that can perfectly be created at design time.

what i change here now it use proper commenting, better complexity usage, increase API usage, less nesting level, and using proper runtime
]]

--[[whats the change :
Tone shift reworded from formal doc (Shoots a ray from the center of the screen and returns the result) to be more conversational (Fires a ray straight from the middle of the screen)
Removed the bad task.wait(0) line in tryPick from the previous revision, task.wait(0) it just yields. instead i use os.clock() which is what was already being used correctly everywhere else]]

--more info : game has been updated when this code is updated (9/4/2026)

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local TweenService      = game:GetService("TweenService")
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")
local SoundService      = game:GetService("SoundService")

-- Constant

local PICK_COOLDOWN       = 0.08  -- how fast the player can spam click
local CIRCLE_SCALE        = 0.3   -- shrinks the radius circle so it's rly that big
local LOOK_CIRCLE_MAXDIST = 200   -- how far the camera ray for spawner
local CYLINDER_AXIS       = "X"   -- orientation of the radius cylinder, better not touch this

-- Refrence

local plr     = Players.LocalPlayer
local camera  = workspace.CurrentCamera
local spawner = workspace:WaitForChild("LeafSpawner")

local LeafGame            = ReplicatedStorage:WaitForChild("LeafGame")
local Config              = require(LeafGame:WaitForChild("Config"))
local Remotes             = LeafGame:WaitForChild("Remotes")
local RequestPickupLeaf   = Remotes:WaitForChild("RequestPickupLeaf")   -- this will fire to ask the server for picking up leaf
local PickupLeafConfirmed = Remotes:WaitForChild("PickupLeafConfirmed") -- server fires this back when it get approved

-- These are pre-placed in the explorer
local highlight = workspace:WaitForChild("LeafHighlight")
local ringGui   = workspace:WaitForChild("LeafRingGui")
local img       = ringGui:WaitForChild("RingImage")
local pickupSfx = SoundService:WaitForChild("LeafPickupSFX")

-- The radius circle is the one thing i still make at runtime
-- no need to be exist in the tree whatsoever
local circle          = Instance.new("Part")
circle.Name           = "PickupRadiusCircle"
circle.Anchored       = true
circle.CanCollide     = false
circle.CanTouch       = false
circle.CanQuery       = false
circle.Transparency   = 0.9
circle.Material       = Enum.Material.Neon
circle.Shape          = Enum.PartType.Cylinder
circle.Size           = Vector3.new(0.12, 10, 10)
circle.Parent         = workspace

-- raycast

-- ignores the player's own character
local rayParams = RaycastParams.new()
rayParams.FilterType  = Enum.RaycastFilterType.Blacklist
rayParams.IgnoreWater = true

-- used to figure out where to draw the radius circle
local spawnerRayParams = RaycastParams.new()
spawnerRayParams.FilterType                 = Enum.RaycastFilterType.Whitelist
spawnerRayParams.FilterDescendantsInstances = { spawner }
spawnerRayParams.IgnoreWater                = true

--state

local currentTarget: BasePart? = nil
local lastPickTime             = 0

--sum helper

local function getHRP(): BasePart?
	local char = plr.Character
	return char and char:FindFirstChild("HumanoidRootPart") or nil
end

-- Base radius + bonus from FastHands upgrade level
local function getPickupRadius(): number
	local lvl = plr:GetAttribute("Upgrade_FastHands") or 0
	return (Config.FastHands_RadiusBase or 10) + (Config.FastHands_RadiusPerLevel or 2.5) * lvl
end

-- Base carry limit + bonus from LeafSack upgrade level
local function getMaxCarry(): number
	local lvl = plr:GetAttribute("Upgrade_LeafSack") or 0
	return (Config.MaxCarry or 10) + (Config.LeafSack_ExtraCarryPerLevel or 0) * lvl
end

-- Fires a ray straight from the middle of the screen
local function centerRaycast(maxDist: number): RaycastResult?
	rayParams.FilterDescendantsInstances = { plr.Character }
	local vp  = camera.ViewportSize
	local ray = camera:ViewportPointToRay(vp.X * 0.5, vp.Y * 0.5)
	return workspace:Raycast(ray.Origin, ray.Direction * maxDist, rayParams)
end

-- Returns the leaf if the raycast hit something valid and active
local function getLeafFromHit(hit: RaycastResult?): BasePart?
	if not hit then return nil end
	local inst = hit.Instance
	if not inst or not inst:IsA("BasePart") then return nil end
	if not CollectionService:HasTag(inst, "Leaf") then return nil end
	if inst:GetAttribute("Active") ~= true then return nil end
	return inst
end

-- Where is the center of the screen pointing on the spawner surface?
local function getLookPointOnSpawner(): Vector3
	local vp  = camera.ViewportSize
	local ray = camera:ViewportPointToRay(vp.X * 0.5, vp.Y * 0.5)
	local hit = workspace:Raycast(ray.Origin, ray.Direction * LOOK_CIRCLE_MAXDIST, spawnerRayParams)
	if hit then return hit.Position end
	return ray.Origin + ray.Direction * math.min(LOOK_CIRCLE_MAXDIST, 80)
end

--circle radius

-- Moves and sizes the circle to sit on top of the spawner under your cursor
local function placeCircleOnSpawner(worldPoint: Vector3, radius: number)
	local halfX     = spawner.Size.X * 0.5
	local halfZ     = spawner.Size.Z * 0.5
	local topY      = spawner.Size.Y * 0.5 + 0.06
	local localPos  = spawner.CFrame:PointToObjectSpace(worldPoint)
	local clampedX  = math.clamp(localPos.X, -halfX, halfX)
	local clampedZ  = math.clamp(localPos.Z, -halfZ, halfZ)
	local worldOnTop = (spawner.CFrame * CFrame.new(clampedX, topY, clampedZ)).Position
	local diameter  = radius * 2 * CIRCLE_SCALE

	local baseCF = CFrame.fromMatrix(
		worldOnTop,
		spawner.CFrame.RightVector,
		spawner.CFrame.UpVector,
		-spawner.CFrame.LookVector
	)

	if CYLINDER_AXIS == "X" then
		circle.Size  = Vector3.new(0.12, diameter, diameter)
		circle.CFrame = baseCF * CFrame.Angles(0, 0, math.rad(90))
	else
		circle.Size  = Vector3.new(diameter, 0.12, diameter)
		circle.CFrame = baseCF
	end
end

-- colorblind mode

-- Saves the leaf's original look so i can restore it later
local function cacheOriginalStyle(leaf: BasePart)
	if leaf:GetAttribute("OrigColorR") ~= nil then return end
	local c = leaf.Color
	leaf:SetAttribute("OrigColorR", math.floor(c.R * 255 + 0.5))
	leaf:SetAttribute("OrigColorG", math.floor(c.G * 255 + 0.5))
	leaf:SetAttribute("OrigColorB", math.floor(c.B * 255 + 0.5))
	leaf:SetAttribute("OrigMat",    leaf.Material.Name)
end

-- Adds a black outline to the leaf, or removes it
local function setLeafOutline(leaf: BasePart, enabled: boolean)
	local existing = leaf:FindFirstChild("CB_Outline")
	if not enabled then
		if existing then existing:Destroy() end
		return
	end
	if existing then existing.Enabled = true return end

	local outline               = Instance.new("Highlight")
	outline.Name                = "CB_Outline"
	outline.DepthMode           = Enum.HighlightDepthMode.Occluded
	outline.FillTransparency    = 1
	outline.OutlineColor        = Color3.new(0, 0, 0)
	outline.OutlineTransparency = 0
	outline.Adornee             = leaf
	outline.Parent              = leaf
end

-- Switches a leaf to bright yellow neon (colorblind on) or back to its original look
local function setLeafStyle(leaf: BasePart, colorblindOn: boolean)
	cacheOriginalStyle(leaf)

	if colorblindOn then
		leaf.Color    = Color3.fromRGB(255, 230, 80)
		leaf.Material = Enum.Material.Neon
		setLeafOutline(leaf, true)
		return
	end

	local r       = leaf:GetAttribute("OrigColorR")
	local g       = leaf:GetAttribute("OrigColorG")
	local b       = leaf:GetAttribute("OrigColorB")
	local matName = leaf:GetAttribute("OrigMat")

	if r and g and b then leaf.Color = Color3.fromRGB(r, g, b) end
	if matName and Enum.Material[matName] then leaf.Material = Enum.Material[matName] end
	setLeafOutline(leaf, false)
end

-- Applies the current colorblind setting to every leaf in the game
local function applyColorblindToAll()
	local on = plr:GetAttribute("Colorblind") == true
	for _, leaf in ipairs(CollectionService:GetTagged("Leaf")) do
		if leaf:IsA("BasePart") then setLeafStyle(leaf, on) end
	end
	img.ImageTransparency         = on and 0.05 or 0.2
	highlight.OutlineTransparency = on and 0.02 or 0.1
end

plr:GetAttributeChangedSignal("Colorblind"):Connect(applyColorblindToAll)
CollectionService:GetInstanceAddedSignal("Leaf"):Connect(function(inst)
	if not inst:IsA("BasePart") then return end
	setLeafStyle(inst, plr:GetAttribute("Colorblind") == true)
end)
applyColorblindToAll()

--render loop

-- Runs every frame, keeps the circle and highlight in sync with where you're looking
RunService.RenderStepped:Connect(function()
	if UserInputService.MouseBehavior == Enum.MouseBehavior.Default then
		circle.Transparency = 1
		highlight.Enabled   = false
		ringGui.Enabled     = false
		currentTarget       = nil
		return
	end

	local hrp = getHRP()
	if not hrp then circle.Transparency = 1 return end

	local radius    = getPickupRadius()
	local lookPoint = getLookPointOnSpawner()
	placeCircleOnSpawner(lookPoint, radius)

	local maxDist = math.max(Config.PickDistance or 18, radius)
	currentTarget = getLeafFromHit(centerRaycast(maxDist))

	if not currentTarget then
		highlight.Enabled = false
		highlight.Adornee = nil
		ringGui.Enabled   = false
		ringGui.Adornee   = nil
		circle.Color      = Color3.fromRGB(140, 140, 140)
		return
	end

	highlight.Adornee = currentTarget
	highlight.Enabled = true
	ringGui.Adornee   = currentTarget
	ringGui.Enabled   = true

	-- Circle turns green if the leaf is in range, red if it's too far
	local inRange       = (currentTarget.Position - hrp.Position).Magnitude <= radius
	circle.Color        = inRange and Color3.fromRGB(29, 91, 50) or Color3.fromRGB(220, 80, 80)
	circle.Transparency = 0.90
end)

--input

-- Click or tap to request a pickup, server decides if it's valid or no
local function tryPick()
	if UserInputService.MouseBehavior == Enum.MouseBehavior.Default then return end
	if not currentTarget then return end
	if (os.clock() - lastPickTime) < PICK_COOLDOWN then return end
	lastPickTime = os.clock()

	local carry = plr:GetAttribute("Carry") or 0
	if carry >= getMaxCarry() then return end

	RequestPickupLeaf:FireServer(currentTarget)
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		tryPick()
	end
end)

-- animation for picking up leafs

-- Spawns a fake copy of the leaf and flies it toward the camera, then cleans it up
local function animateToPlayer(leaf: BasePart, delaySeconds: number)
	task.delay(delaySeconds, function()
		if not leaf then return end

		local visual        = leaf:Clone()
		visual.Anchored     = true
		visual.CanCollide   = false
		visual.CanTouch     = false
		visual.CanQuery     = false
		visual.Transparency = 0
		visual.CFrame       = leaf.CFrame
		visual.Parent       = workspace

		setLeafStyle(visual, plr:GetAttribute("Colorblind") == true)

		local startPos = visual.Position
		local endPos   = camera.CFrame.Position + camera.CFrame.LookVector * 1.6 + Vector3.new(0, -0.2, 0)
		local midPos   = (startPos + endPos) * 0.5 + Vector3.new(0, 1.2, 0)
		local t0       = os.clock()
		local duration = 0.22

		TweenService:Create(visual,
			TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Transparency = 1, Size = visual.Size * 0.65 }
		):Play()

		local conn
		conn = RunService.RenderStepped:Connect(function()
			local alpha = math.clamp((os.clock() - t0) / duration, 0, 1)
			local pos   = (startPos:Lerp(midPos, alpha)):Lerp(endPos:Lerp(midPos, 1 - alpha), alpha)
			visual.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(180 * alpha), 0)
			if alpha >= 1 then conn:Disconnect() visual:Destroy() end
		end)
	end)
end

-- Server confirmed the pickup, play the sound and animate whichever leaves were picked
PickupLeafConfirmed.OnClientEvent:Connect(function(payload)
	if not payload then return end
	pickupSfx:Play()

	if typeof(payload) == "Instance" then
		animateToPlayer(payload, 0)
		return
	end

	if typeof(payload) == "table" then
		for i, leaf in ipairs(payload) do
			if typeof(leaf) == "Instance" and leaf:IsA("BasePart") then
				animateToPlayer(leaf, (i - 1) * 0.05)
			end
		end
	end
end)
