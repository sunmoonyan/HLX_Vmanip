local PLUGIN = PLUGIN

PLUGIN.name = "VManip Integration"
PLUGIN.author = "Sunshi"
PLUGIN.description = "Plays VManip's manual pickup animation when a player picks up a Helix item or money, without modifying Helix's logic."

ix.vmanip = ix.vmanip or {}

--- Returns whether the visual bridge to VManip's manual pickup animation is active.
-- @realm client
function ix.vmanip.IsActive()
	return ix.vmanip.bridged == true
end

include("compatibility/vmanip.lua")

if (SERVER) then
	AddCSLuaFile("compatibility/vmanip.lua")
end
