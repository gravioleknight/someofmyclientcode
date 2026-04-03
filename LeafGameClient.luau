--[[this is the local client script this actually need 1 more script
 for the server-side to store data correctly, but this should be work even there is an error]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local SoundService = game:GetService("SoundService")

local spawner = Workspace:WaitForChild("LeafSpawner")

local plr = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local Config = require(ReplicatedStorage:WaitForChild("LeafGame"):WaitForChild("Config"))

local Remotes = ReplicatedStorage:WaitForChild("LeafGame"):WaitForChild("Remotes")
local RequestPickupLeaf = Remotes:WaitForChild("RequestPickupLeaf")
local PickupLeafConfirmed = Remotes:WaitForChild("PickupLeafConfirmed")

local lastPick = 0
local PICK_COOLDOWN = 0.08
local CIRCLE_SCALE = 0.3
local LOOK_CIRCLE_MAXDIST = 200

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Blacklist
rayParams.IgnoreWater = true
local spawnerRayParams = RaycastParams.new()
spawnerRayParams.FilterType = Enum.RaycastFilterType.Whitelist
spawnerRayParams.FilterDescendantsInstances = { spawner }
spawnerRayParams.IgnoreWater = true

-- Glowing outline for leaf
local highlight = Instance.new("Highlight")
highlight.Enabled = false
highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
highlight.FillTransparency = 1
highlight.OutlineTransparency = 0.1
highlight.Parent = Workspace

-- Small ring to make leaf area
local ringGui = Instance.new("BillboardGui")
ringGui.Enabled = false
ringGui.Size = UDim2.fromOffset(42, 42)
ringGui.AlwaysOnTop = true
ringGui.StudsOffset = Vector3.new(0, 0.6, 0)
ringGui.Parent = Workspace

local img = Instance.new("ImageLabel")
img.BackgroundTransparency = 1
img.Size = UDim2.fromScale(1, 1)
img.Image = "rbxassetid://266543268"
img.ImageTransparency = 0.2
img.Parent = ringGui

local sfxGroup = SoundService:FindFirstChild("SFXGroup")
local pickupSfx = Instance.new("Sound")
pickupSfx.Name = "LeafPickupSFX"
pickupSfx.SoundId = "rbxassetid://135477087496150"
pickupSfx.Volume = 0.7
pickupSfx.RollOffMode = Enum.RollOffMode.Linear
pickupSfx.RollOffMaxDistance = 35
if sfxGroup then pickupSfx.SoundGroup = sfxGroup end
pickupSfx.Parent = SoundService

local currentTarget: BasePart? = nil

-- Circle for pickup range of leaf
local circle = Instance.new("Part")
circle.Name = "PickupRadiusCircle"
circle.Anchored = true
circle.CanCollide = false
circle.CanTouch = false
circle.CanQuery = false
circle.Transparency = 0.8
circle.Material = Enum.Material.Neon
circle.Shape = Enum.PartType.Cylinder
circle.Size = Vector3.new(10, 0.12, 10)
circle.Parent = Workspace

local function getHRP()
	local char = plr.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function getFastHandsLevel()
	return plr:GetAttribute("Upgrade_FastHands") or 0
end

-- distance check for leaf
local function getPickupRadius()
	local lvl = getFastHandsLevel()
	return (Config.FastHands_RadiusBase or 10) + (Config.FastHands_RadiusPerLevel or 2.5) * lvl
end

local CYLINDER_AXIS = "X"

local function getLookPointOnSpawner()
	local vp = camera.ViewportSize
	local cx, cy = vp.X * 0.5, vp.Y * 0.5
	local ray = camera:ViewportPointToRay(cx, cy)

	local hit = Workspace:Raycast(ray.Origin, ray.Direction * LOOK_CIRCLE_MAXDIST, spawnerRayParams)
	if hit then
		return hit.Position
	end

	return ray.Origin + ray.Direction * math.min(LOOK_CIRCLE_MAXDIST, 80)
end

-- Moves and resizes the radius circle
local function placeCircleOnSpawnerFromWorldPoint(worldPoint: Vector3, radius: number)
	local halfX = spawner.Size.X * 0.5
	local halfZ = spawner.Size.Z * 0.5
	local topY  = spawner.Size.Y * 0.5 + 0.06

	local localPos = spawner.CFrame:PointToObjectSpace(worldPoint)
	local clampedX = math.clamp(localPos.X, -halfX, halfX)
	local clampedZ = math.clamp(localPos.Z, -halfZ, halfZ)

	local worldOnTop = (spawner.CFrame * CFrame.new(clampedX, topY, clampedZ)).Position

	local diameter = radius * 2 * CIRCLE_SCALE

	local baseCF = CFrame.fromMatrix(
		worldOnTop,
		spawner.CFrame.RightVector,
		spawner.CFrame.UpVector,
		-spawner.CFrame.LookVector
	)

	if CYLINDER_AXIS == "X" then
		circle.Size = Vector3.new(0.12, diameter, diameter)
		circle.CFrame = baseCF * CFrame.Angles(0, 0, math.rad(90))
	else
		circle.Size = Vector3.new(diameter, 0.12, diameter)
		circle.CFrame = baseCF
	end
end

local function ensureLeafOutline(leaf: BasePart, enabled: boolean)
	local h = leaf:FindFirstChild("CB_Outline")
	if enabled then
		if not h then
			h = Instance.new("Highlight")
			h.Name = "CB_Outline"
			h.DepthMode = Enum.HighlightDepthMode.Occluded
			h.FillTransparency = 1
			h.OutlineColor = Color3.new(0, 0, 0)
			h.OutlineTransparency = 0
			h.Adornee = leaf
			h.Parent = leaf
		end
		h.Enabled = true
	else
		if h then h:Destroy() end
	end
end

local function cacheOriginal(leaf: BasePart)
	if leaf:GetAttribute("OrigColorR") == nil then
		local c = leaf.Color
		leaf:SetAttribute("OrigColorR", math.floor(c.R * 255 + 0.5))
		leaf:SetAttribute("OrigColorG", math.floor(c.G * 255 + 0.5))
		leaf:SetAttribute("OrigColorB", math.floor(c.B * 255 + 0.5))
		leaf:SetAttribute("OrigMat", leaf.Material.Name)
	end
end

-- Makes leaves bright yellow + outlined when colorblind mode is on, restores original look when off
local function setLeafStyle(leaf: BasePart, colorblindOn: boolean)
	cacheOriginal(leaf)

	if colorblindOn then
		leaf.Color = Color3.fromRGB(255, 230, 80)
		leaf.Material = Enum.Material.Neon
	else
		local r = leaf:GetAttribute("OrigColorR")
		local g = leaf:GetAttribute("OrigColorG")
		local b = leaf:GetAttribute("OrigColorB")
		local matName = leaf:GetAttribute("OrigMat")
		if r and g and b then
			leaf.Color = Color3.fromRGB(r, g, b)
		end
		if matName and Enum.Material[matName] then
			leaf.Material = Enum.Material[matName]
		end
	end

	ensureLeafOutline(leaf, colorblindOn)
end

local function applyColorblindToAll()
	local on = (plr:GetAttribute("Colorblind") == true)

	for _, leaf in ipairs(CollectionService:GetTagged("Leaf")) do
		if leaf:IsA("BasePart") then
			setLeafStyle(leaf, on)
		end
	end

	if on then
		img.ImageTransparency = 0.05
		highlight.OutlineTransparency = 0.02
	else
		img.ImageTransparency = 0.2
		highlight.OutlineTransparency = 0.1
	end
end

plr:GetAttributeChangedSignal("Colorblind"):Connect(applyColorblindToAll)
CollectionService:GetInstanceAddedSignal("Leaf"):Connect(function(inst)
	if inst:IsA("BasePart") then
		setLeafStyle(inst, plr:GetAttribute("Colorblind") == true)
	end
end)
applyColorblindToAll()

local function centerRaycast(maxDist)
	rayParams.FilterDescendantsInstances = { plr.Character }

	local vp = camera.ViewportSize
	local cx, cy = vp.X * 0.5, vp.Y * 0.5
	local ray = camera:ViewportPointToRay(cx, cy)

	return Workspace:Raycast(ray.Origin, ray.Direction * maxDist, rayParams)
end

local function getLeafFromHit(hit)
	if not hit then return nil end
	local inst = hit.Instance
	if not inst or not inst:IsA("BasePart") then return nil end
	if not CollectionService:HasTag(inst, "Leaf") then return nil end
	if inst:GetAttribute("Active") ~= true then return nil end
	return inst
end

-- Every frame: updates the radius circle position and highlights whatever leaf you're aiming at
RunService.RenderStepped:Connect(function()
	if UserInputService.MouseBehavior == Enum.MouseBehavior.Default then
		circle.Transparency = 1
		highlight.Enabled = false
		ringGui.Enabled = false
		currentTarget = nil
		return
	end

	local hrp = getHRP()
	if not hrp then
		circle.Transparency = 1
		return
	end

	local radius = getPickupRadius()
	local lookPoint = getLookPointOnSpawner()
	placeCircleOnSpawnerFromWorldPoint(lookPoint, radius)

	local maxDist = math.max(Config.PickDistance or 18, radius)
	local leaf = getLeafFromHit(centerRaycast(maxDist))
	currentTarget = leaf

	if currentTarget then
		highlight.Adornee = currentTarget
		highlight.Enabled = true

		ringGui.Adornee = currentTarget
		ringGui.Enabled = true

		local dist = (currentTarget.Position - hrp.Position).Magnitude
		if dist <= radius then
			circle.Color = Color3.fromRGB(29, 91, 50)
			circle.Transparency = 0.90
		else
			circle.Color = Color3.fromRGB(220, 80, 80)
			circle.Transparency = 0.90
		end
	else
		highlight.Enabled = false
		highlight.Adornee = nil
		ringGui.Enabled = false
		ringGui.Adornee = nil

		circle.Color = Color3.fromRGB(140, 140, 140)
		circle.Transparency = 0.90
	end
end)

local function tryPick()
	if UserInputService.MouseBehavior == Enum.MouseBehavior.Default then return end

	if tick() - lastPick < PICK_COOLDOWN then return end
	lastPick = tick()

	local function getMaxCarry()
		local lvl = plr:GetAttribute("Upgrade_LeafSack") or 0
		return (Config.MaxCarry or 10) + (Config.LeafSack_ExtraCarryPerLevel or 0) * lvl
	end

	local carry = plr:GetAttribute("Carry") or 0
	if carry >= getMaxCarry() then return end

	if not currentTarget then return end
	RequestPickupLeaf:FireServer(currentTarget)
end

-- Click or tap to pick up the leaf
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		tryPick()
	end
end)

-- Plays leaf animation
local function animateToPlayer(leaf: BasePart, delaySeconds: number)
	task.delay(delaySeconds, function()
		if not leaf then return end

		local visual = leaf:Clone()
		visual.Anchored = true
		visual.CanCollide = false
		visual.CanTouch = false
		visual.CanQuery = false
		visual.Parent = Workspace
		visual.Transparency = 0
		visual.CFrame = leaf.CFrame

		setLeafStyle(visual, plr:GetAttribute("Colorblind") == true)

		local startPos = visual.Position
		local endPos = camera.CFrame.Position + camera.CFrame.LookVector * 1.6 + Vector3.new(0, -0.2, 0)
		local midPos = (startPos + endPos) * 0.5 + Vector3.new(0, 1.2, 0)

		local t0 = tick()
		local duration = 0.22

		local fadeTween = TweenService:Create(
			visual,
			TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Transparency = 1, Size = visual.Size * 0.65 }
		)
		fadeTween:Play()

		local conn
		conn = RunService.RenderStepped:Connect(function()
			local alpha = math.clamp((tick() - t0) / duration, 0, 1)

			local a = startPos:Lerp(midPos, alpha)
			local b = midPos:Lerp(endPos, alpha)
			local pos = a:Lerp(b, alpha)

			visual.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.rad(180 * alpha), 0)

			if alpha >= 1 then
				conn:Disconnect()
				visual:Destroy()
			end
		end)
	end)
end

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