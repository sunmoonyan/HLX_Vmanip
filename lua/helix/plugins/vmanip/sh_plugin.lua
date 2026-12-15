local PLUGIN = PLUGIN

PLUGIN.name = "VManip Integration"
PLUGIN.author = "Sunshi"
PLUGIN.description = "Joue l'animation de ramassage manuel de VManip quand un joueur ramasse un item, de l'argent ou une cargaison Helix, sans modifier la logique d'Helix."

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
