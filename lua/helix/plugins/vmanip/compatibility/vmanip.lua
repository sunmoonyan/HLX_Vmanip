--[[--
Compatibility bridge between Helix's item/money pickup (ix_item, ix_money)
and the third-party "VManip" addon's manual pickup animation.

This file does not touch Helix's pickup logic: the progress ring,
PerformInteraction and PerformInventoryAction all keep deciding on their own
whether a pickup actually succeeds. It only plays a purely cosmetic,
clientside VManip animation (and a floating copy of the picked up item's
model in the player's hand), right after Helix actually adds the item to
the inventory -- i.e. once the progress ring has finished, not when "use"
is first pressed.

"ix_item" ground pickups are caught by extending ix.item.PerformInventoryAction
(the original function is always called first and its return value is kept,
per this project's rule of never rewriting third-party/Helix functions).
"ix_money" pickups are caught through Helix's own public "OnPickupMoney"
hook, so nothing needs to be extended for those.

Requires "VManip (Base)" and its "Manual Pickup" module (which registers the
"interactslower" animation) to be installed. If either is missing, nothing
below runs and Helix's pickup behaves exactly as if this plugin were not
installed.
]]

if (SERVER) then
	util.AddNetworkString("ixVmanipPickup")

	local function NotifyPickup(client, model)
		if (!IsValid(client) or !model or model == "") then
			return
		end

		net.Start("ixVmanipPickup")
			net.WriteString(model)
		net.Send(client)
	end

	-- ix_money.lua's ENT:Use runs this hook right before removing the money
	-- entity, so it already tells us the pickup happened.
	hook.Add("OnPickupMoney", "ixVmanipPickup", function(client, entity)
		NotifyPickup(client, IsValid(entity) and entity:GetModel())
	end)

	-- ix_item.lua's ENT:Use routes every ground item pickup through this
	-- function once the progress ring finishes; it returns whether the
	-- "take" action actually succeeded (false if the inventory couldn't fit
	-- the item, etc), which is exactly when the animation should play.
	local oldPerformInventoryAction = ix.item.PerformInventoryAction

	function ix.item.PerformInventoryAction(client, action, item, invID, data)
		local pickupModel = (action == "take" and isentity(item) and IsValid(item)) and item:GetModel() or nil

		local result = oldPerformInventoryAction(client, action, item, invID, data)

		if (result and pickupModel) then
			NotifyPickup(client, pickupModel)
		end

		return result
	end

	return
end

local PICKUP_ANIM = "interactslower"

if (!VManip) then
	MsgC(Color(255, 80, 80), "[ixVmanip] La dependance \"VManip (Base)\" n'a pas ete trouvee.\n")

	return
end

-- Floating copy of the picked up item's model, held in the player's hand
-- for the duration of the animation -- same technique as VManip's own
-- "Manual Pickup" module (lua/vmanip/anims/pickup_anim.lua and
-- cl_vmanippickup.lua): parented to the view model, following the gesture
-- model's hand bone, drawn manually and shrunk away shortly after it
-- appears.
local floatingItemModel
local floatingItemScale = 0.7
local drawFloatingItem = false

local function SpawnFloatingItemModel(client, model)
	local viewModel = client:GetViewModel()

	if (!IsValid(viewModel)) then
		return
	end

	floatingItemModel = ClientsideModel(model, RENDERGROUP_BOTH)
	floatingItemModel:SetPos(viewModel:GetPos() + viewModel:GetAngles():Right() * 3 + viewModel:GetAngles():Forward() * 4)
	floatingItemModel:SetAngles(viewModel:GetAngles())
	floatingItemModel:SetParent(viewModel)
	floatingItemModel:SetModelScale(0.7, 0)
	floatingItemModel:SetPredictable(false)
	floatingItemModel:SetNoDraw(true)

	local vmGesture = VManip:GetVMGesture()

	if (IsValid(vmGesture)) then
		floatingItemModel:FollowBone(vmGesture, vmGesture:LookupBone("ValveBiped.Bip01_L_Hand"))
	end

	drawFloatingItem = false
	floatingItemScale = 0.7

	timer.Simple(0.2, function()
		if (IsValid(floatingItemModel)) then
			drawFloatingItem = true
		end
	end)
end

hook.Add("PostDrawViewModel", "ixVmanipPickupFloatingItem", function()
	if (VManip:GetCurrentAnim() != PICKUP_ANIM or !IsValid(floatingItemModel) or !drawFloatingItem) then
		return
	end

	floatingItemModel:DrawModel()

	floatingItemScale = Lerp(FrameTime(), floatingItemScale, 0)

	if (floatingItemScale < 0.35) then
		floatingItemScale = 0
	end

	floatingItemModel:SetModelScale(math.Truncate(floatingItemScale, 4), 0)
end)

hook.Add("Think", "ixVmanipPickupFloatingItemCleanup", function()
	if (!VManip:IsActive() and IsValid(floatingItemModel)) then
		floatingItemModel:Remove()
		floatingItemModel = nil
		drawFloatingItem = false
	end
end)

-- The player can be mid-way through another VManip animation (idle sway,
-- vaulting, sprint pump, the "use" gesture some other VManip module plays
-- on the same keypress that opened the pickup interaction, ...) when a
-- pickup completes, and VManip:PlayAnim refuses to start a new animation
-- while one is already active. VManip:QueueAnim is the mechanism it
-- exposes for exactly this case ("event related animations that you want
-- to make sure will play no matter what"): it plays on the very next view
-- model frame if nothing is active, or right after the current animation
-- finishes otherwise.
--
-- VManip.QueuedAnim is a single slot shared with every other VManip
-- module, so another module can overwrite it with its own queued
-- animation before ours gets a chance to run (this is what was happening:
-- a "use" gesture from another installed VManip module kept winning that
-- slot). Re-asserting VManip:QueueAnim every frame while a pickup is
-- pending reclaims that slot back as soon as it's free, instead of giving
-- up after a single attempt. VManipPostPlayAnim fires once ours actually
-- starts playing, which is when the floating item model should appear and
-- when to stop reclaiming the slot.
local pendingItemModel
local pendingItemModelExpiry = 0

hook.Add("VManipPostPlayAnim", "ixVmanipPickupFloatingItem", function(name)
	if (name != PICKUP_ANIM or !pendingItemModel) then
		return
	end

	SpawnFloatingItemModel(LocalPlayer(), pendingItemModel)
	pendingItemModel = nil
end)

-- Give up reclaiming the queue slot after a few seconds instead of
-- retrying forever, in case something else keeps it forever (e.g. a
-- looping animation from another module).
hook.Add("Think", "ixVmanipPickupKeepQueued", function()
	if (!pendingItemModel) then
		return
	end

	if (CurTime() > pendingItemModelExpiry) then
		pendingItemModel = nil

		return
	end

	VManip:QueueAnim(PICKUP_ANIM)
end)

local warnedMissingAnim = false

net.Receive("ixVmanipPickup", function()
	local model = net.ReadString()

	if (!VManip:GetAnim(PICKUP_ANIM)) then
		if (!warnedMissingAnim) then
			warnedMissingAnim = true

			MsgC(Color(255, 80, 80), "[ixVmanip] La dependance \"VManip - Manual Pickup\" n'a pas ete trouvee.\n")
		end

		return
	end

	pendingItemModel = model
	pendingItemModelExpiry = CurTime() + 5

	VManip:QueueAnim(PICKUP_ANIM)
end)

--[[--
"VManip - Contextual Animations" plays its generic "use" gesture on
*every* used entity (lua/autorun/sh_contextualanims.lua's "PlayerUse" hook
only excludes LFS entities), which fights over the same VManip gesture
slot as our own pickup animation. VManipPrePlayAnim is the extension point
VManip itself exposes to veto a specific animation by name without
touching any other addon's file: returning false here only stops VManip
from starting "use" when the player's crosshair is on a Helix entity that
shows the pickup progress ring (entity.ShowPlayerInteraction -- ix_item,
ix_money, ix_shipment); the "use" gesture still plays normally on every
other entity (doors, buttons, vendors, ...), and Helix's own pickup is
untouched either way since this never returns anything from "PlayerUse"
itself.
]]
hook.Add("VManipPrePlayAnim", "ixVmanipBlockUseAnim", function(name)
	if (name != "use") then
		return
	end

	local entity = LocalPlayer():GetEyeTrace().Entity

	if (IsValid(entity) and entity.ShowPlayerInteraction) then
		return false
	end
end)

ix.vmanip.bridged = true

MsgC(Color(120, 200, 120), "[ixVmanip] Animation de ramassage manuel de VManip active pour les items d'Helix.\n")
